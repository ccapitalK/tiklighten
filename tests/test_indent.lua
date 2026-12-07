--- Headless Lua tests for tiklighten's indent-width heuristic.
---
--- Run with: nvim --headless -u NONE -l tests/test_indent.lua
---
--- arg[0] is the path to this file, so we can locate the repo without
--- relying on the current working directory.

local repo = arg[0]:gsub("tests[/\\]test_indent.lua$", "")
package.path = repo .. "lua/?.lua;" .. repo .. "lua/?/init.lua;" .. package.path

local indent = require("tiklighten.indent")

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

-- ---------------------------------------------------------------------------
-- indent.detect_indent_width
-- ---------------------------------------------------------------------------
eq(indent.detect_indent_width({ "def f():", "  x = 1", "    y = 2" }), 2, "detect 2-space indent")
eq(indent.detect_indent_width({ "def f():", "    x = 1", "        y = 2" }), 4, "detect 4-space indent")
eq(indent.detect_indent_width({ "def f():", "        x = 1", "                y = 2" }), 8, "detect 8-space indent")
eq(indent.detect_indent_width({ "def f():", "\tx = 1", "\t\ty = 2" }), nil, "tab indent returns nil")

print(("\n%d passed, %d failed"):format(passed, failed))
if failed > 0 then
  os.exit(1)
end
vim.cmd("qa!")
