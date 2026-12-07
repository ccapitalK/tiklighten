--- Bootstrap for tiklighten.
---
--- Defines the user commands and, by default, auto-enables highlighting for
--- any supported buffer (one whose filetype has a tree-sitter parser).
--- Set `auto_enable = false` in `require("tiklighten").setup()` to opt out.

local tik = require("tiklighten")

vim.api.nvim_create_user_command("TiklightenEnable", function()
  tik.enable()
end, { desc = "Enable tiktoken background highlighting for the current buffer" })

vim.api.nvim_create_user_command("TiklightenDisable", function()
  tik.disable()
end, { desc = "Disable tiktoken background highlighting for the current buffer" })

vim.api.nvim_create_user_command("TiklightenToggle", function()
  tik.toggle()
end, { desc = "Toggle tiktoken background highlighting for the current buffer" })

vim.api.nvim_create_user_command("TiklightenBuild", function()
  tik.build()
end, { desc = "Build the tiklighten Rust worker (cargo build --release)" })

--- Auto-enable for supported buffers as their filetype becomes known.
local group = vim.api.nvim_create_augroup("TiklightenAuto", { clear = true })

local function maybe_enable(bufnr)
  if tik.should_auto_enable() and tik.is_supported(bufnr) then
    tik.enable(bufnr)
  end
end

vim.api.nvim_create_autocmd({ "FileType", "BufEnter" }, {
  group = group,
  callback = function(args)
    maybe_enable(args.buf)
  end,
})

--- Catch buffers that already had a filetype when this plugin loaded.
vim.schedule(function()
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(bufnr) then
      maybe_enable(bufnr)
    end
  end
end)
