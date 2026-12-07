--- tiklighten: tree-sitter + tiktoken background highlighting.
---
--- Background-only layers (foreground / text color is never changed):
---
---   1. Indentation: leading whitespace tinted per indent level, using the
---      color of the scope that opened that level (function, if/else, loop,
---      class, ...).
---   2. Keywords: language keywords get a fixed muted tint.
---   3. Identifier sub-tokens: each identifier is split with tiktoken, and
---      sub-tokens are counted across the file; only sub-tokens appearing at
---      least `min_count` times are tinted, colored by tiktoken token id. This
---      reveals shared prefixes/suffixes between variable names.
---
--- Setup::
---
---   require("tiklighten").setup()
---   vim.cmd("TiklightenEnable")
---

local buffer = require("tiklighten.buffer")
local cfg = require("tiklighten.config")
local worker = require("tiklighten.worker_process")

local M = {}

local state

--- Enable highlighting for a buffer.
--- @param bufnr integer|nil defaults to the current buffer
function M.enable(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  if not state then
    M.setup()
  end
  if not state.job and not worker.start_server(state) then
    return
  end
  return buffer.enable(state, bufnr)
end

--- Disable highlighting for a buffer and clear its extmarks.
--- @param bufnr integer|nil defaults to the current buffer
function M.disable(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  if not state or not state.buffers[bufnr] then
    return
  end
  buffer.disable(state, bufnr)
end

function M.toggle(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  if state and state.buffers[bufnr] then
    M.disable(bufnr)
  else
    M.enable(bufnr)
  end
end

--- True if the buffer has a filetype with an available tree-sitter parser.
--- @param bufnr integer
--- @return boolean
function M.is_supported(bufnr)
  return buffer.is_supported(bufnr)
end

--- True if auto-enable is on (default).
--- @return boolean
function M.should_auto_enable()
  if not state then
    return cfg.defaults.auto_enable
  end
  return state.config.auto_enable
end

--- Build the Rust worker binary (release).
function M.build()
  local manifest = cfg.repo_root() .. "/tl_backend_process/Cargo.toml"
  local job = vim.fn.jobstart({ "cargo", "build", "--release", "--manifest-path", manifest }, {
    on_exit = function(_, code)
      if code == 0 then
        vim.notify("tiklighten: worker built", vim.log.levels.INFO)
      else
        vim.notify("tiklighten: build failed (exit " .. tostring(code) .. ")", vim.log.levels.ERROR)
      end
    end,
  })
  if not job or job <= 0 then
    vim.notify("tiklighten: failed to start cargo build", vim.log.levels.ERROR)
  end
end

--- @param opts? table overrides for `defaults`
function M.setup(opts)
  if state then
    for _, timer in pairs(state.timer) do
      vim.fn.timer_stop(timer)
    end
    worker.stop(state)
  end
  state = {
    config = vim.tbl_deep_extend("force", cfg.defaults, opts or {}),
    ns = vim.api.nvim_create_namespace("tiklighten"),
    id_ns = vim.api.nvim_create_namespace("tiklighten-id"),
    timer = {},
    buffers = {},
    job = nil,
    next_id = 1,
    pending = {},
    gen = {},
    warned = {},
    worker_warned = false,
  }
  vim.api.nvim_create_augroup("Tiklighten", { clear = true })
  cfg.create_highlights(state.config)
end

return M
