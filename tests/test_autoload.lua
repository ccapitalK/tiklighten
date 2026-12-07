--- Auto-enable test (headless).
---
--- Run with: nvim --headless -u NONE -l tests/test_autoload.lua
---
--- Sources plugin/tiklighten.lua as Neovim would, then checks that supported
--- buffers are enabled automatically without an explicit :TiklightenEnable.

local repo = vim.fn.fnamemodify(arg[0], ":p:h:h")
vim.opt.runtimepath:prepend(repo)
package.path = repo .. "lua/?.lua;" .. repo .. "lua/?/init.lua;" .. package.path

local tik = require("tiklighten")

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

local ns = vim.api.nvim_create_namespace("tiklighten")

-- Simulate plugin load (Neovim sources plugin/*.lua on startup).
dofile(repo .. "/plugin/tiklighten.lua")

-- Case 1: a supported buffer gets enabled via the FileType autocmd.
local buf = vim.api.nvim_get_current_buf()
vim.bo[buf].filetype = "c"
vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
  "int main() {",
  "    return 0;",
  "}",
})
ok(vim.wait(8000, function()
  return #vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, {}) > 0
end, 50), "supported buffer auto-enabled")

-- Case 2: an unsupported buffer is left alone and does not crash.
local plain = vim.api.nvim_create_buf(false, true)
vim.bo[plain].filetype = "plaintex-nothing"
vim.api.nvim_buf_set_lines(plain, 0, -1, false, { "hello" })
vim.wait(500, function() return false end, 25)
eq(#vim.api.nvim_buf_get_extmarks(plain, ns, 0, -1, {}), 0, "unsupported buffer has no extmarks")

print(("\n%d passed, %d failed"):format(passed, failed))
if failed > 0 then
  os.exit(1)
end
vim.cmd("qa!")
