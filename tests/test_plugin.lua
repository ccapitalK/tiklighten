--- End-to-end plugin test (headless).
---
--- Run with: nvim --headless -u NONE -l tests/test_plugin.lua
---
--- Exercises C and Python end to end: indentation scope colors, keyword
--- highlighting, and tiktoken identifier-sub-token frequency highlighting.

local repo = arg[0]:gsub("tests[/\\]test_plugin.lua$", "")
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

--- Return the list of indent-group suffixes ("Function", "If", ...) on a row.
local function indent_groups_on_row(bufnr, row)
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })
  local out = {}
  for _, m in ipairs(marks) do
    local hl = m[4].hl_group or ""
    local suffix = hl:match("^TiklightenIndent(%a+)$")
    if m[2] == row and suffix then
      out[#out + 1] = { col = m[3], kind = suffix }
    end
  end
  table.sort(out, function(a, b) return a.col < b.col end)
  local kinds = {}
  for _, e in ipairs(out) do
    kinds[#kinds + 1] = e.kind
  end
  return kinds
end

--- Reconstruct text for extmarks whose group matches `pattern`.
--- Skips transient extmarks whose tracked positions no longer fit the
--- buffer (e.g. mid-edit), mirroring the plugin's own defensive filtering.
local function texts_by_group(bufnr, pattern)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })
  local out = {}
  for _, m in ipairs(marks) do
    local hl = m[4] and m[4].hl_group or ""
    if hl:match(pattern) then
      local srow, scol, erow, ecol = m[2], m[3], m[4].end_row, m[4].end_col
      local sline, eline = lines[srow + 1], lines[erow + 1]
      if sline and eline and scol <= #sline and ecol <= #eline then
        local text
        if srow == erow then
          text = sline:sub(scol + 1, ecol)
        else
          text = sline:sub(scol + 1) .. "\n" .. eline:sub(1, ecol)
        end
        out[#out + 1] = text
      end
    end
  end
  return out
end

local function wait_until(pred, timeout_ms)
  return vim.wait(timeout_ms, pred, 25)
end

-- ---------------------------------------------------------------------------
-- Indentation + keywords (Python and C). No identifier repeats here, so no
-- sub-token highlights should appear.
-- ---------------------------------------------------------------------------
local function run_scope_case(lang, ft, lines, indent_expect, expect_keywords)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.bo[bufnr].filetype = ft
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  tik.setup({ debounce_ms = 10 })
  vim.api.nvim_set_current_buf(bufnr)
  tik.enable(bufnr)

  ok(wait_until(function()
    return #vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, {}) > 0
  end, 5000), lang .. ": produced extmarks within 5s")

  for row, expect in pairs(indent_expect) do
    local kinds = indent_groups_on_row(bufnr, row)
    eq(table.concat(kinds, ","), table.concat(expect, ","), lang .. ": row " .. row .. " indent scopes")
  end

  local keywords = texts_by_group(bufnr, "^TiklightenKeyword$")
  for _, kw in ipairs(expect_keywords) do
    ok(vim.tbl_contains(keywords, kw), lang .. ": keyword highlighted: " .. kw)
  end

  -- No repeated identifiers -> no sub-token highlights.
  local subtokens = texts_by_group(bufnr, "^Tiklighten%d+$")
  eq(#subtokens, 0, lang .. ": no sub-token highlights without repeats")

  tik.disable(bufnr)
  vim.api.nvim_buf_delete(bufnr, { force = true })
end

run_scope_case("python", "python", {
  "def foo():",
  "    for i in range(3):",
  "        if i:",
  "            print(i)",
  "    return 1",
  '    s = "hello"',
}, {
  [1] = { "Function" },
  [2] = { "Function", "Loop" },
  [3] = { "Function", "Loop", "If" },
  [4] = { "Function" },
  [5] = { "Function" },
}, { "def", "for", "in", "if", "return" })

-- 2-space indentation must be detected, not assumed to be 4.
run_scope_case("python", "python", {
  "def f():",
  "  for i in range(3):",
  "    if i:",
  "      print(i)",
}, {
  [1] = { "Function" },
  [2] = { "Function", "Loop" },
  [3] = { "Function", "Loop", "If" },
}, { "def", "for", "in", "if" })

run_scope_case("c", "c", {
  "int main() {",
  "    if (x) {",
  "        while (y) {",
  "            return 0;",
  "        }",
  "    }",
  "}",
}, {
  [1] = { "Function" },
  [2] = { "Function", "If" },
  [3] = { "Function", "If", "Loop" },
  [4] = { "Function", "If" },
  [5] = { "Function" },
}, { "int", "if", "while", "return" })

-- C `else if` chains must not add a second if scope: a loop nested in the
-- else-if body is still only three indent levels deep.
run_scope_case("c", "c", {
  "int main() {",
  "    if (x) {",
  "        a();",
  "    } else if (y) {",
  "        while (z) {",
  "            b();",
  "        }",
  "    }",
  "}",
}, {
  [1] = { "Function" },
  [2] = { "Function", "If" },
  [3] = { "Function" },
  [4] = { "Function", "If" },
  [5] = { "Function", "If", "Loop" },
  [6] = { "Function", "If" },
  [7] = { "Function" },
}, { "int", "if", "else", "while" })

-- C++: range-based for loops must be classified as loops too.
run_scope_case("cpp", "cpp", {
  "#include <vector>",
  "void f(std::vector<int> v) {",
  "    for (auto x : v) {",
  "        if (x) {",
  "            return;",
  "        }",
  "    }",
  "}",
}, {
  [2] = { "Function" },
  [3] = { "Function", "Loop" },
  [4] = { "Function", "Loop", "If" },
  [5] = { "Function", "Loop" },
  [6] = { "Function" },
}, { "void", "for", "if", "return" })

-- C++: classes use `class_specifier`, which must map to the class scope kind.
run_scope_case("cpp", "cpp", {
  "class Foo {",
  "    void bar(int x) {",
  "        if (x) {",
  "            return;",
  "        }",
  "    }",
  "};",
}, {
  [1] = { "Class" },
  [2] = { "Class", "Function" },
  [3] = { "Class", "Function", "If" },
  [4] = { "Class", "Function" },
  [5] = { "Class" },
}, { "class", "void", "if", "return" })

-- Rust: struct/impl are class spans; fn/if/for are function/choice/loop spans.
run_scope_case("rust", "rust", {
  "struct Point {",
  "    x: i32,",
  "}",
  "impl Point {",
  "    fn area(&self) -> i32 {",
  "        if self.x > 0 {",
  "            for i in 0..3 {",
  "                println!(\"{}\", i);",
  "            }",
  "        }",
  "        0",
  "    }",
  "}",
}, {
  [1] = { "Class" },
  [4] = { "Class" },
  [5] = { "Class", "Function" },
  [6] = { "Class", "Function", "If" },
  [7] = { "Class", "Function", "If", "Loop" },
}, { "struct", "impl", "fn", "if", "for" })

-- Java: class/method/if/for.
run_scope_case("java", "java", {
  "class Point {",
  "    int area() {",
  "        if (true) {",
  "            for (int i = 0; i < 3; i++) {",
  "                System.out.println(i);",
  "            }",
  "        }",
  "        return 0;",
  "    }",
  "}",
}, {
  [1] = { "Class" },
  [2] = { "Class", "Function" },
  [3] = { "Class", "Function", "If" },
  [4] = { "Class", "Function", "If", "Loop" },
}, { "class", "int", "if", "for", "return" })

-- Java `else if` is a nested `if_statement` directly under the parent
-- if_statement (no `else_clause` wrapper); it must not double the if scope.
run_scope_case("java", "java", {
  "class Point {",
  "    int area() {",
  "        if (true) {",
  "            a();",
  "        } else if (false) {",
  "            while (true) {",
  "                b();",
  "            }",
  "        }",
  "        return 0;",
  "    }",
  "}",
}, {
  [1] = { "Class" },
  [2] = { "Class", "Function" },
  [3] = { "Class", "Function", "If" },
  [4] = { "Class", "Function" },
  [5] = { "Class", "Function", "If" },
  [6] = { "Class", "Function", "If", "Loop" },
}, { "class", "int", "if", "else", "while", "return" })

-- Dart: class/method/if/for (4-space indent to match the default indent_width).
run_scope_case("dart", "dart", {
  "class Point {",
  "    int area() {",
  "        if (true) {",
  "            for (var i = 0; i < 3; i++) {",
  "                print(i);",
  "            }",
  "        }",
  "        return 0;",
  "    }",
  "}",
}, {
  [1] = { "Class" },
  [2] = { "Class", "Function" },
  [3] = { "Class", "Function", "If" },
  [4] = { "Class", "Function", "If", "Loop" },
}, { "class", "if", "for", "return" })

-- Lua: function_declaration, if/elseif/else, for/while/repeat.
run_scope_case("lua", "lua", {
  "local function process(items)",
  "    if #items > 0 then",
  "        for i, v in ipairs(items) do",
  "            print(i, v)",
  "        end",
  "    else",
  "        while false do",
  "            break",
  "        end",
  "    end",
  "    return items",
  "end",
}, {
  [1] = { "Function" },
  [2] = { "Function", "If" },
  [3] = { "Function", "If", "Loop" },
  [6] = { "Function", "If" },
  [7] = { "Function", "If", "Loop" },
}, { "local", "function", "if", "for", "while", "return" })

-- Exceptions: try/except/finally get their own rose scope color.
run_scope_case("python", "python", {
  "def f():",
  "    try:",
  "        x = 1",
  "    except:",
  "        y = 2",
  "    finally:",
  "        z = 3",
}, {
  [1] = { "Function" },
  [2] = { "Function", "Exception" },
  [3] = { "Function" },
  [4] = { "Function", "Exception" },
  [5] = { "Function" },
  [6] = { "Function", "Exception" },
}, { "def", "try", "except", "finally" })

-- Alternative clauses (else) must not add an extra scope level: a loop inside
-- an else branch should get the loop color at the right indent level.
run_scope_case("python", "python", {
  "def f():",
  "    if x:",
  "        a = 1",
  "    else:",
  "        for i in y:",
  "            b = 2",
}, {
  [1] = { "Function" },
  [2] = { "Function", "If" },
  [3] = { "Function" },
  [4] = { "Function", "If" },
  [5] = { "Function", "If", "Loop" },
}, { "def", "if", "else", "for", "in" })

-- ---------------------------------------------------------------------------
-- Identifier sub-token frequency: five identifiers share the "_id" suffix.
-- Only "_id" should be highlighted (5 occurrences); the prefixes are unique.
-- ---------------------------------------------------------------------------
local function run_subtoken_case()
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.bo[bufnr].filetype = "python"
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {
    "def f():",
    "    a = request_id",
    "    b = response_id",
    "    c = user_id",
    "    d = order_id",
    "    e = item_id",
  })
  tik.setup({ debounce_ms = 10, min_count = 5 })
  vim.api.nvim_set_current_buf(bufnr)
  tik.enable(bufnr)

  local ok_wait = wait_until(function()
    return #texts_by_group(bufnr, "^Tiklighten%d+$") > 0
  end, 8000)
  ok(ok_wait, "sub-token highlights arrived")

  local subtokens = texts_by_group(bufnr, "^Tiklighten%d+$")
  eq(#subtokens, 5, "exactly 5 _id sub-token highlights")
  for _, text in ipairs(subtokens) do
    eq(text, "_id", "sub-token text is _id")
  end

  tik.disable(bufnr)
  vim.api.nvim_buf_delete(bufnr, { force = true })
end

run_subtoken_case()

-- ---------------------------------------------------------------------------
-- Editing a highlighted buffer (delete a line, shorten a line, insert lines)
-- must not throw and must re-highlight correctly. This guards the async
-- apply path plus the identifier-tracking extmarks created during update().
-- ---------------------------------------------------------------------------
local function run_edit_stability_case()
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.bo[bufnr].filetype = "python"
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {
    "def f():",
    "    a = request_id",
    "    b = response_id",
    "    c = user_id",
    "    d = order_id",
    "    e = item_id",
  })
  tik.setup({ debounce_ms = 10, min_count = 5 })
  vim.api.nvim_set_current_buf(bufnr)
  tik.enable(bufnr)

  -- A count of 5 alone is not enough after edits: the pre-edit sub-token
  -- marks can still be present (and tracked to wrong text) before the
  -- debounced re-highlight runs. Require all five to read "_id".
  local function five_id_marks()
    local st = texts_by_group(bufnr, "^Tiklighten%d+$")
    if #st ~= 5 then
      return false
    end
    for _, t in ipairs(st) do
      if t ~= "_id" then
        return false
      end
    end
    return true
  end

  ok(wait_until(five_id_marks, 8000), "initial 5 _id highlights")

  -- Realistic incremental edits: shorten an identifier, delete a whole
  -- identifier line, and add two more "_id" identifiers so the suffix still
  -- crosses min_count. nvim_buf_set_lines does not fire TextChanged in
  -- headless mode, so trigger the debounce explicitly.
  vim.api.nvim_buf_set_lines(bufnr, 1, 2, false, { "    a = request" })
  vim.api.nvim_buf_set_lines(bufnr, 2, 3, false, {})
  vim.api.nvim_buf_set_lines(bufnr, -1, -1, false, { "    g = item_id", "    h = item_id" })
  vim.api.nvim_exec_autocmds("TextChanged", { buffer = bufnr })

  ok(wait_until(five_id_marks, 8000), "re-highlight after edits")

  local subtokens = texts_by_group(bufnr, "^Tiklighten%d+$")
  for _, text in ipairs(subtokens) do
    eq(text, "_id", "surviving sub-token text is _id")
  end

  -- Indent layer must still be present after the edits: proves update() did
  -- not abort before reaching the indent/keyword layers.
  ok(#texts_by_group(bufnr, "^TiklightenIndent") > 0, "indent layer survives edits")

  tik.disable(bufnr)
  vim.api.nvim_buf_delete(bufnr, { force = true })
end

run_edit_stability_case()

-- Highlight groups must be bg-only.
for _, name in ipairs({ "Tiklighten0", "TiklightenKeyword", "TiklightenIndentFunction", "TiklightenIndentLoop" }) do
  local hl = vim.api.nvim_get_hl(0, { name = name, link = false })
  ok(hl.bg ~= nil, name .. " has a bg")
  ok(hl.fg == nil, name .. " has no fg (bg-only)")
end

print(("\n%d passed, %d failed"):format(passed, failed))
if failed > 0 then
  os.exit(1)
end
vim.cmd("qa!")
