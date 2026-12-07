--- Headless Lua tests for tiklighten's buffer update helpers.
---
--- Run with: nvim --headless -u NONE -l tests/test_buffer.lua
---
--- These exercise the internal helpers exposed via `buffer._test`, using a
--- real headless Neovim buffer for the extmark layers.

local repo = arg[0]:gsub("tests[/\\]test_buffer.lua$", "")
package.path = repo .. "lua/?.lua;" .. repo .. "lua/?/init.lua;" .. package.path

local buffer = require("tiklighten.buffer")
local offsets = require("tiklighten.offsets")

local passed, failed = 0, 0

local function ok(cond, msg)
  if cond then
    passed = passed + 1
  else
    failed = failed + 1
    print("FAIL: " .. (msg or "assertion"))
  end
end

local function eq(a, b, msg)
  ok(a == b, (msg or "eq") .. ": got " .. tostring(a) .. ", want " .. tostring(b))
end

local function parse_root(lang, lines)
  vim.treesitter.language.add(lang)
  local parser = vim.treesitter.get_string_parser(table.concat(lines, "\n"), lang)
  return parser:parse()[1]:root()
end

local function new_state()
  return {
    config = { indent_width = 4 },
    ns = vim.api.nvim_create_namespace("tiklighten-test"),
    id_ns = vim.api.nvim_create_namespace("tiklighten-test-id"),
    warned = {},
  }
end

-- ---------------------------------------------------------------------------
-- scan_document
-- ---------------------------------------------------------------------------
do
  local lines = { "def foo():" }
  local root = parse_root("python", lines)
  local idents, kws = buffer._test.scan_document(root, lines, offsets.line_starts(lines), "python")
  eq(#idents, 1, "scan finds one identifier")
  eq(idents[1].text, "foo", "identifier text")
  eq(#kws, 1, "scan finds one keyword")
  eq(kws[1].scol, 0, "keyword scol")
  eq(kws[1].ecol, 3, "keyword ecol")
end

-- ---------------------------------------------------------------------------
-- resolve_indent_width
-- ---------------------------------------------------------------------------
do
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.bo[bufnr].shiftwidth = 0
  vim.bo[bufnr].softtabstop = 0
  vim.bo[bufnr].tabstop = 8
  local state = new_state()

  eq(buffer._test.resolve_indent_width(state, bufnr, { "def f():", "    x = 1" }), 4, "detected width wins")
  eq(buffer._test.resolve_indent_width(state, bufnr, { "def f():", "\tx = 1" }), 8, "tabstop fallback")

  vim.bo[bufnr].shiftwidth = 3
  vim.bo[bufnr].softtabstop = 2
  eq(buffer._test.resolve_indent_width(state, bufnr, { "x" }), 3, "shiftwidth before softtabstop")

  vim.bo[bufnr].shiftwidth = 0
  eq(buffer._test.resolve_indent_width(state, bufnr, { "x" }), 2, "softtabstop before tabstop")

  vim.api.nvim_buf_delete(bufnr, { force = true })
end

-- ---------------------------------------------------------------------------
-- track_identifiers + apply_indent_layer + apply_keyword_layer
-- ---------------------------------------------------------------------------
do
  local lines = { "def foo():", "    x = 1" }
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  local root = parse_root("python", lines)
  local state = new_state()

  local idents, kws = buffer._test.scan_document(root, lines, offsets.line_starts(lines), "python")
  buffer._test.track_identifiers(state, bufnr, lines, idents)
  ok(idents[1].extmark ~= nil, "identifier tracking extmark created")
  local pos = vim.api.nvim_buf_get_extmark_by_id(bufnr, state.id_ns, idents[1].extmark, {})
  eq(pos[1], 0, "tracked identifier row")
  eq(pos[2], 4, "tracked identifier col")

  buffer._test.apply_indent_layer(state, bufnr, root, lines, 4, "python")
  buffer._test.apply_keyword_layer(state, bufnr, lines, kws)

  local groups = {}
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, state.ns, 0, -1, { details = true })
  for _, m in ipairs(marks) do
    local hl = m[4].hl_group or ""
    groups[hl] = (groups[hl] or 0) + 1
  end
  eq(groups["TiklightenIndentFunction"], 1, "one indent extmark")
  eq(groups["TiklightenKeyword"], 1, "one keyword extmark")

  vim.api.nvim_buf_delete(bufnr, { force = true })
end

-- ---------------------------------------------------------------------------
-- resolve_language
-- ---------------------------------------------------------------------------
do
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.bo[bufnr].filetype = "python"
  local state = new_state()
  eq(buffer._test.resolve_language(state, bufnr), "python", "resolves supported filetype")

  local plain = vim.api.nvim_create_buf(false, true)
  vim.bo[plain].filetype = "notareallang"
  -- Mark it already warned so the one-time notify stays quiet in tests.
  state.warned[plain] = vim.treesitter.language.get_lang("notareallang")
  eq(buffer._test.resolve_language(state, plain), nil, "unsupported filetype returns nil")

  vim.api.nvim_buf_delete(bufnr, { force = true })
  vim.api.nvim_buf_delete(plain, { force = true })
end

-- ---------------------------------------------------------------------------
-- parse_tree
-- ---------------------------------------------------------------------------
do
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "x = 1" })
  vim.bo[bufnr].filetype = "python"
  vim.treesitter.language.add("python")

  local tree = buffer._test.parse_tree(bufnr, "python")
  ok(tree ~= nil, "parse_tree returns a tree")
  ok(tree:root() ~= nil, "parsed tree has a root")

  eq(buffer._test.parse_tree(bufnr, "notareallang"), nil, "unknown language parse returns nil")

  vim.api.nvim_buf_delete(bufnr, { force = true })
end

print(("\n%d passed, %d failed"):format(passed, failed))
if failed > 0 then
  os.exit(1)
end
vim.cmd("qa!")
