--- Headless unit tests for tiklighten's tree-sitter helpers.
---
--- Run with: nvim --headless -u NONE -l tests/test_treesitter.lua
---
--- Language-specific behavior is tested per language so a refactor of the
--- per-language configs can be checked before/after against the same cases.

local repo = arg[0]:gsub("tests[/\\]test_treesitter.lua$", "")
package.path = repo .. "lua/?.lua;" .. repo .. "lua/?/init.lua;" .. package.path

local ts = require("tiklighten.treesitter")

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

local function table_eq(a, b, msg)
  local sa, sb = vim.inspect(a), vim.inspect(b)
  ok(sa == sb, (msg or "table_eq") .. ":\n  got " .. sa .. "\n  want " .. sb)
end

--- Assert `classify_scope` for every `node_type -> kind` pair for one language.
local function check_classify(lang, cases)
  local names = {}
  for name in pairs(cases) do
    names[#names + 1] = name
  end
  table.sort(names)
  for _, name in ipairs(names) do
    eq(ts.classify_scope(name, lang), cases[name], lang .. " classify " .. name)
  end
end

-- ---------------------------------------------------------------------------
-- classify_scope, per language
-- ---------------------------------------------------------------------------
check_classify("c", {
  function_definition = "function",
  if_statement = "if",
  else_clause = "if",
  switch_statement = "if",
  case_statement = "other",
  for_statement = "loop",
  while_statement = "loop",
  do_statement = "loop",
  struct_specifier = "class",
  union_specifier = "class",
  enum_specifier = "class",
  compound_statement = nil,
  identifier = nil,
})

check_classify("cpp", {
  function_definition = "function",
  else_clause = "if",
  for_range_loop = "loop",
  class_specifier = "class",
  namespace_definition = "other",
  template_declaration = "class",
  try_statement = "exception",
  catch_clause = "exception",
  -- not a C++ node type; must not leak in from D's config
  function_declaration = nil,
})

check_classify("python", {
  function_definition = "function",
  async_function_definition = "function",
  class_definition = "class",
  if_statement = "if",
  else_clause = "if",
  elif_clause = "if",
  for_statement = "loop",
  while_statement = "loop",
  try_statement = "exception",
  except_clause = "exception",
  finally_clause = "exception",
  with_statement = "other",
  match_statement = "other",
  case_clause = "other",
  block = nil,
  identifier = nil,
})

check_classify("rust", {
  function_item = "function",
  function_signature_item = "function",
  struct_item = "class",
  enum_item = "class",
  union_item = "class",
  trait_item = "class",
  impl_item = "class",
  mod_item = "class",
  if_expression = "if",
  else_clause = "if",
  match_expression = "if",
  match_arm = "other",
  for_expression = "loop",
  while_expression = "loop",
  loop_expression = "loop",
})

check_classify("java", {
  method_declaration = "function",
  constructor_declaration = "function",
  class_declaration = "class",
  interface_declaration = "class",
  enum_declaration = "class",
  record_declaration = "class",
  annotation_type_declaration = "class",
  if_statement = "if",
  switch_expression = "if",
  switch_label = "other",
  for_statement = "loop",
  enhanced_for_statement = "loop",
  while_statement = "loop",
  do_statement = "loop",
  try_statement = "exception",
  catch_clause = "exception",
  finally_clause = "exception",
})

check_classify("dart", {
  function_signature = "function",
  function_body = "function",
  method_signature = "function",
  constructor_signature = "function",
  getter_signature = "function",
  setter_signature = "function",
  class_definition = "class",
  extension_declaration = "class",
  mixin_declaration = "class",
  if_statement = "if",
  for_statement = "loop",
  for_in_statement = "loop",
  while_statement = "loop",
  switch_statement_case = "other",
  switch_statement_default = "other",
  try_statement = "exception",
  catch_clause = "exception",
  finally_clause = "exception",
})

check_classify("d", {
  function_declaration = "function",
  constructor = "function",
  destructor = "function",
  unittest_declaration = "function",
  if_statement = "if",
  switch_statement = "if",
  while_statement = "loop",
  do_statement = "loop",
  for_statement = "loop",
  foreach_statement = "loop",
  class_declaration = "class",
  struct_declaration = "class",
  union_declaration = "class",
  interface_declaration = "class",
  enum_declaration = "class",
  template_declaration = "class",
  try_statement = "exception",
  catch_statement = "exception",
  finally_statement = "exception",
  case_statement = "other",
  with_statement = "other",
  synchronized_statement = "other",
  conditional_declaration = "other",
  conditional_statement = "other",
  -- D's `function_body` is a clause wrapper, not a scope opener.
  function_body = nil,
})

check_classify("lua", {
  function_declaration = "function",
  if_statement = "if",
  elseif_statement = "if",
  else_statement = "if",
  for_statement = "loop",
  while_statement = "loop",
  repeat_statement = "loop",
})

-- Cross-language isolation: a node type from one grammar must not be colored
-- by another grammar's mapping (the original global table conflated these).
eq(ts.classify_scope("class_definition", "dart"), "class", "dart class_definition")
eq(ts.classify_scope("class_definition", "c"), nil, "C does not have class_definition")
eq(ts.classify_scope("function_body", "dart"), "function", "dart function_body is a scope")
eq(ts.classify_scope("function_body", "d"), nil, "D function_body is only a clause wrapper")
eq(ts.classify_scope("constructor", "d"), "function", "D constructor")
eq(ts.classify_scope("constructor", "c"), nil, "C has no constructor node type")
eq(ts.classify_scope("function_declaration", "lua"), "function", "lua function_declaration")
eq(ts.classify_scope("function_declaration", "cpp"), nil, "cpp uses function_definition, not function_declaration")

-- ---------------------------------------------------------------------------
-- indent_units
-- ---------------------------------------------------------------------------
table_eq(ts.indent_units("", 4), {}, "empty line")
table_eq(ts.indent_units("x", 4), {}, "no indent")
table_eq(ts.indent_units("    x", 4), { { start = 0, ["end"] = 4 } }, "one level")
table_eq(ts.indent_units("        x", 4), {
  { start = 0, ["end"] = 4 },
  { start = 4, ["end"] = 8 },
}, "two levels")
table_eq(ts.indent_units("\tx", 4), { { start = 0, ["end"] = 1 } }, "one tab")
table_eq(ts.indent_units("\t    x", 4), {
  { start = 0, ["end"] = 1 },
  { start = 1, ["end"] = 5 },
}, "tab then spaces")
table_eq(ts.indent_units("  x", 4), {}, "partial space run below width")
table_eq(ts.indent_units("     x", 4), { { start = 0, ["end"] = 4 } }, "five spaces -> one unit")
table_eq(ts.indent_units("  x", 2), { { start = 0, ["end"] = 2 } }, "custom width")
table_eq(ts.indent_units("    x", 2), {
  { start = 0, ["end"] = 2 },
  { start = 2, ["end"] = 4 },
}, "custom width two levels")

-- ---------------------------------------------------------------------------
-- scopes_for_row against real parsers, per language
-- ---------------------------------------------------------------------------
local function parse(lang, lines)
  local ok = pcall(vim.treesitter.language.add, lang)
  if not ok then
    return nil
  end
  local parser = vim.treesitter.get_string_parser(table.concat(lines, "\n"), lang)
  return parser:parse()[1]:root()
end

local function row_scopes(lang, lines, row)
  local root = parse(lang, lines)
  if not root then
    return nil
  end
  return ts.scopes_for_row(root, row, lang)
end

local function row_spans(lang, lines, row, width)
  local root = parse(lang, lines)
  local out = {}
  for _, span in ipairs(ts.indent_spans(root, lines, width, lang)) do
    if span.srow == row then
      out[#out + 1] = { span.scol, span.ecol, span.kind }
    end
  end
  return out
end

-- C: `else if` chains must not double the `if` scope.
do
  local lines = {
    "int main() {",
    "    if (x) {",
    "        a();",
    "    } else if (y) {",
    "        while (z) {",
    "            b();",
    "        }",
    "    }",
    "}",
  }
  table_eq(row_scopes("c", lines, 4), { "function", "if" }, "C else-if opening while line")
  table_eq(row_scopes("c", lines, 5), { "function", "if", "loop" }, "C else-if body has no duplicate if")
  table_eq(row_spans("c", lines, 5, 4), {
    { 0, 4, "function" },
    { 4, 8, "if" },
    { 8, 12, "loop" },
  }, "C else-if body indent spans")
end

-- C: a plain `else` body still gets the parent if scope.
do
  local lines = {
    "int main() {",
    "    if (x) {",
    "        a();",
    "    } else {",
    "        b();",
    "    }",
    "}",
  }
  table_eq(row_scopes("c", lines, 4), { "function", "if" }, "C else body keeps parent if scope")
end

-- C++: try and catch bodies both get the exception scope, without a duplicate.
do
  local lines = {
    "void f() {",
    "    try {",
    "        a();",
    "    } catch (...) {",
    "        b();",
    "    }",
    "}",
  }
  table_eq(row_scopes("cpp", lines, 2), { "function", "exception" }, "C++ try body")
  table_eq(row_scopes("cpp", lines, 4), { "function", "exception" }, "C++ catch body")
end

-- Python: try/except/finally all share the exception scope.
do
  local lines = {
    "def f():",
    "    try:",
    "        a = 1",
    "    except:",
    "        b = 2",
    "    finally:",
    "        c = 3",
  }
  table_eq(row_scopes("python", lines, 2), { "function", "exception" }, "Python try body")
  table_eq(row_scopes("python", lines, 4), { "function", "exception" }, "Python except body")
  table_eq(row_scopes("python", lines, 6), { "function", "exception" }, "Python finally body")
end

-- Python: elif is an if-kind clause and must not duplicate the if scope.
do
  local lines = {
    "def f():",
    "    if x:",
    "        a = 1",
    "    elif y:",
    "        b = 2",
  }
  table_eq(row_scopes("python", lines, 4), { "function", "if" }, "Python elif body")
end

-- Rust: else-if chains do not double the if scope.
do
  local lines = {
    "fn f() {",
    "    if x {",
    "        a();",
    "    } else if y {",
    "        b();",
    "    }",
    "}",
  }
  table_eq(row_scopes("rust", lines, 4), { "function", "if" }, "Rust else-if body")
end

-- Java: else-if (nested if_statement) and try/catch/finally.
do
  local lines = {
    "class C {",
    "    int f() {",
    "        if (x) {",
    "            a();",
    "        } else if (y) {",
    "            b();",
    "        }",
    "        try {",
    "            c();",
    "        } catch (E e) {",
    "            d();",
    "        } finally {",
    "            e();",
    "        }",
    "    }",
    "}",
  }
  table_eq(row_scopes("java", lines, 5), { "class", "function", "if" }, "Java else-if body")
  table_eq(row_scopes("java", lines, 8), { "class", "function", "exception" }, "Java try body")
  table_eq(row_scopes("java", lines, 10), { "class", "function", "exception" }, "Java catch body")
  table_eq(row_scopes("java", lines, 12), { "class", "function", "exception" }, "Java finally body")
end

-- Dart: else-if is a nested if_statement.
do
  local lines = {
    "class C {",
    "  int f() {",
    "    if (x) {",
    "      a();",
    "    } else if (y) {",
    "      b();",
    "    }",
    "  }",
    "}",
  }
  table_eq(row_scopes("dart", lines, 5), { "class", "function", "if" }, "Dart else-if body")
end

-- Lua: elseif and else are if-kind clauses.
do
  local lines = {
    "local function f(x)",
    "  if x then",
    "    a()",
    "  elseif y then",
    "    b()",
    "  else",
    "    c()",
    "  end",
    "end",
  }
  table_eq(row_scopes("lua", lines, 4), { "function", "if" }, "Lua elseif body")
  table_eq(row_scopes("lua", lines, 6), { "function", "if" }, "Lua else body")
end

-- Basic regression check on C/D function body highlighting
do
  local lines = {
      "int main() {",
      "    int x = 3;",
      "}",
  }
  table_eq(row_scopes("c", lines, 1), {"function"}, "C function")
  table_eq(row_scopes("d", lines, 1), {"function"}, "D function")
end

print(("\n%d passed, %d failed"):format(passed, failed))
if failed > 0 then
  os.exit(1)
end
vim.cmd("qa!")
