--- Buffer management and highlight application for tiklighten.
---
--- This module owns the per-buffer lifecycle: tree-sitter parsing, debounced
--- updates, and the three extmark layers (indentation, keywords, identifier
--- sub-tokens). It also maintains the identifier-tracking extmarks used to
--- resolve async worker results against live buffer text.

local offsets = require("tiklighten.offsets")
local ts = require("tiklighten.treesitter")
local indent = require("tiklighten.indent")
local cfg = require("tiklighten.config")
local worker = require("tiklighten.worker_process")

local M = {}

--- Tree-sitter node ranges are occasionally inconsistent with the buffer
--- (stale tree during error recovery, grammar quirks). Before setting an
--- extmark, verify the half-open byte range still fits inside `lines` (the
--- snapshot the spans were derived from). Out-of-range spans are skipped.
local function range_fits(lines, srow, scol, erow, ecol)
  local sline = lines[srow + 1]
  local eline = lines[erow + 1]
  return sline ~= nil
    and eline ~= nil
    and scol >= 0
    and ecol >= 0
    and scol <= #sline
    and ecol <= #eline
end

--- Apply identifier sub-tokens returned by the worker.
---
--- Spans arrive as absolute byte offsets into the buffer snapshot captured
--- when the request was sent. The buffer may have changed since, so each span
--- is resolved through its containing identifier's tracking extmark, then
--- validated against the live text. Spans whose bytes are no longer present
--- are skipped, so a stale response still colors every span that is intact.
local function apply_subtokens(state, bufnr, tokens, identifiers)
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end

  -- ts.scan returns identifiers in document order, so their start bytes are
  -- ascending; sort defensively so the binary search in
  -- offsets.containing_identifier is valid.
  local sorted = {}
  for _, ident in ipairs(identifiers) do
    sorted[#sorted + 1] = ident
  end
  table.sort(sorted, function(a, b)
    return a.start < b.start
  end)

  local current = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local n = state.config.palette_size

  for _, token in ipairs(tokens) do
    local start_byte, end_byte, token_id = token[1], token[2], token[3]
    local hit = offsets.containing_identifier(sorted, { start = start_byte, ["end"] = end_byte })
    if hit and hit.ident.extmark then
      local ident = hit.ident
      local pos = vim.api.nvim_buf_get_extmark_by_id(bufnr, state.id_ns, ident.extmark, {})
      if pos[1] ~= nil then
        local srow = pos[1]
        local scol = pos[2] + hit.rel_start
        local ecol = pos[2] + hit.rel_end
        local live = current[srow + 1]
        if live and scol >= 0 and ecol <= #live then
          if live:sub(scol + 1, ecol) == hit.expected then
            vim.api.nvim_buf_set_extmark(bufnr, state.ns, srow, scol, {
              end_row = srow,
              end_col = ecol,
              hl_group = "Tiklighten" .. ((token_id * 37 + 17) % n),
              priority = 5,
            })
          end
        end
      end
    end
  end
end

--- Resolve the buffer's tree-sitter language, clearing highlight layers and
--- warning once when the filetype has no available parser.
--- @param state table plugin state
--- @param bufnr integer
--- @return string|nil language name, or nil when unsupported
local function resolve_language(state, bufnr)
  local ft = vim.bo[bufnr].filetype or ""
  local lang = ft ~= "" and vim.treesitter.language.get_lang(ft) or nil
  if not lang or not vim.treesitter.language.add(lang) then
    vim.api.nvim_buf_clear_namespace(bufnr, state.ns, 0, -1)
    vim.api.nvim_buf_clear_namespace(bufnr, state.id_ns, 0, -1)
    local key = lang or "(none)"
    if state.warned[bufnr] ~= key then
      state.warned[bufnr] = key
      vim.notify(
        ("tiklighten: no tree-sitter parser for language %q (filetype %q)"):format(key, ft),
        vim.log.levels.WARN
      )
    end
    return nil
  end
  state.warned[bufnr] = nil
  return lang
end

--- Parse the buffer's tree for `lang`, or nil on parse failure.
--- @param bufnr integer
--- @param lang string
--- @return table|nil tree
local function parse_tree(bufnr, lang)
  local ok, tree = pcall(function()
    local parser = vim.treesitter.get_parser(bufnr, lang)
    return parser:parse()[1]
  end)
  if not ok or not tree then
    return nil
  end
  return tree
end

--- One DFS collects both identifiers and keywords. If a pathological tree
--- makes the scan throw, degrade to "no identifiers/keywords" rather than
--- aborting the whole update.
--- @return table[] identifiers
--- @return table[] keywords
local function scan_document(root, lines, starts, lang)
  local identifiers, keywords = {}, {}
  local ok_scan, idents, kws = pcall(ts.scan, root, lines, starts, lang)
  if ok_scan then
    identifiers, keywords = idents, kws
  end
  return identifiers, keywords
end

--- Create identifier-tracking extmarks (no highlight group) so async
--- sub-token results can be resolved to an identifier's *current* position
--- even if the buffer changed while the worker ran.
local function track_identifiers(state, bufnr, lines, identifiers)
  vim.api.nvim_buf_clear_namespace(bufnr, state.id_ns, 0, -1)
  local id_positions = offsets.spans_to_positions(lines, identifiers)
  for i, ident in ipairs(identifiers) do
    local p = id_positions[i]
    -- Guard each mark individually: a single out-of-range tree-sitter range
    -- must skip only that identifier, never abort the whole update() before
    -- the indent/keyword layers are applied.
    local ok_set, id = pcall(vim.api.nvim_buf_set_extmark, bufnr, state.id_ns, p.srow, p.scol, {
      end_row = p.erow,
      end_col = p.ecol,
    })
    if ok_set then
      ident.extmark = id
    end
  end
end

--- Pick the indent width: detected 2/4/8 first, then shiftwidth/softtabstop/
--- tabstop, then the configured default.
local function resolve_indent_width(state, bufnr, lines)
  local detected = indent.detect_indent_width(lines)
  if detected then
    return detected
  end
  local sw = vim.bo[bufnr].shiftwidth
  if sw and sw > 0 then
    return sw
  end
  local sts = vim.bo[bufnr].softtabstop
  if sts and sts > 0 then
    return sts
  end
  local tabstop = vim.bo[bufnr].tabstop
  return (tabstop and tabstop > 0) and tabstop or state.config.indent_width
end

--- Layer 1: indentation, colored by enclosing scope.
local function apply_indent_layer(state, bufnr, root, lines, indent_width, lang)
  local indent_spans = {}
  do
    local ok_ind, spans = pcall(ts.indent_spans, root, lines, indent_width, lang)
    if ok_ind then
      indent_spans = spans
    end
  end
  for _, span in ipairs(indent_spans) do
    if range_fits(lines, span.srow, span.scol, span.srow, span.ecol) then
      vim.api.nvim_buf_set_extmark(bufnr, state.ns, span.srow, span.scol, {
        end_row = span.srow,
        end_col = span.ecol,
        hl_group = cfg.indent_group(span.kind),
        priority = 10,
      })
    end
  end
end

--- Layer 2: keywords.
local function apply_keyword_layer(state, bufnr, lines, keywords)
  for _, span in ipairs(keywords) do
    if range_fits(lines, span.srow, span.scol, span.erow, span.ecol) then
      vim.api.nvim_buf_set_extmark(bufnr, state.ns, span.srow, span.scol, {
        end_row = span.erow,
        end_col = span.ecol,
        hl_group = "TiklightenKeyword",
        priority = 5,
      })
    end
  end
end

--- Layer 3 (async): request identifier sub-token frequencies from the worker.
local function request_subtokens(state, bufnr, identifiers)
  if #identifiers == 0 or not state.job then
    return
  end
  local gen = (state.gen[bufnr] or 0) + 1
  state.gen[bufnr] = gen
  -- Send a clean payload without the extmark ids we attached locally.
  local req = {}
  for _, ident in ipairs(identifiers) do
    req[#req + 1] = { start = ident.start, ["end"] = ident["end"], text = ident.text }
  end
  worker.request(state, {
    identifiers = req,
    encoding = state.config.encoding,
    min_count = state.config.min_count,
  }, function(tokens, err)
    if state.gen[bufnr] ~= gen then
      return -- stale response; a newer update owns this buffer
    end
    if err then
      vim.notify("tiklighten: " .. err, vim.log.levels.WARN)
      return
    end
    apply_subtokens(state, bufnr, tokens, identifiers)
  end)
end

--- Re-parse the buffer and apply all highlight layers.
--- @param state table plugin state
--- @param bufnr integer
local function update(state, bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end

  local lang = resolve_language(state, bufnr)
  if not lang then
    return
  end

  local tree = parse_tree(bufnr, lang)
  if not tree then
    vim.api.nvim_buf_clear_namespace(bufnr, state.ns, 0, -1)
    vim.api.nvim_buf_clear_namespace(bufnr, state.id_ns, 0, -1)
    return
  end

  local root = tree:root()
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local starts = offsets.line_starts(lines)
  vim.api.nvim_buf_clear_namespace(bufnr, state.ns, 0, -1)

  local identifiers, keywords = scan_document(root, lines, starts, lang)
  track_identifiers(state, bufnr, lines, identifiers)

  local indent_width = resolve_indent_width(state, bufnr, lines)
  apply_indent_layer(state, bufnr, root, lines, indent_width, lang)
  apply_keyword_layer(state, bufnr, lines, keywords)
  request_subtokens(state, bufnr, identifiers)
end

local function schedule(state, bufnr)
  if state.timer[bufnr] then
    vim.fn.timer_stop(state.timer[bufnr])
  end
  state.timer[bufnr] = vim.fn.timer_start(state.config.debounce_ms, function()
    state.timer[bufnr] = nil
    update(state, bufnr)
  end)
end

--- Enable highlighting for a buffer.
--- @param state table plugin state
--- @param bufnr integer
function M.enable(state, bufnr)
  if state.buffers[bufnr] then
    return
  end
  state.buffers[bufnr] = true

  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "InsertLeave", "BufEnter" }, {
    group = "Tiklighten",
    buffer = bufnr,
    callback = function()
      schedule(state, bufnr)
    end,
  })
  schedule(state, bufnr)
end

--- Disable highlighting for a buffer and clear its extmarks.
--- @param state table plugin state
--- @param bufnr integer
function M.disable(state, bufnr)
  state.buffers[bufnr] = nil
  if state.timer[bufnr] then
    vim.fn.timer_stop(state.timer[bufnr])
    state.timer[bufnr] = nil
  end
  pcall(vim.api.nvim_buf_clear_namespace, bufnr, state.ns, 0, -1)
  pcall(vim.api.nvim_buf_clear_namespace, bufnr, state.id_ns, 0, -1)
  pcall(vim.api.nvim_clear_autocmds, { group = "Tiklighten", buffer = bufnr })
end

--- True if the buffer has a filetype with an available tree-sitter parser.
--- @param bufnr integer
--- @return boolean
function M.is_supported(bufnr)
  local ft = vim.bo[bufnr].filetype or ""
  if ft == "" then
    return false
  end
  local lang = vim.treesitter.language.get_lang(ft)
  return lang ~= nil and vim.treesitter.language.add(lang) == true
end

--- Test seam: the internal update() helpers, exposed for unit tests only.
M._test = {
  resolve_language = resolve_language,
  parse_tree = parse_tree,
  scan_document = scan_document,
  track_identifiers = track_identifiers,
  resolve_indent_width = resolve_indent_width,
  apply_indent_layer = apply_indent_layer,
  apply_keyword_layer = apply_keyword_layer,
  request_subtokens = request_subtokens,
}

return M
