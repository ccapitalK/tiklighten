--- Tree-sitter helpers for tiklighten.
---
--- This module walks a Neovim tree-sitter tree and produces highlight inputs:
---
---   * indent spans: leading-whitespace runs, colored by the enclosing scope
---   * a single scan for identifiers (byte ranges + text) and keyword leaves
---
--- All language-specific knowledge lives in `LANG_DEFS`. A buffer asks for the
--- config of exactly one language via `config_for(lang)`; the result is cached,
--- so no language-specific table is rebuilt on every parse. Languages without
--- a definition still get the language-agnostic behavior (identifiers, generic
--- anonymous keyword tokens, and the common named literal types).

local M = {}

--- Named leaf types that are keyword-like in every grammar that produces them
--- (`true`, `false`, `null`, `this`, C/C++ `primitive_type`, Python `none`, ...).
--- These are harmless for grammars that never emit them.
local COMMON_NAMED_KEYWORDS = {
  primitive_type = true,
  ["true"] = true,
  ["false"] = true,
  nullptr = true,
  this = true,
  none = true,
  null = true,
}

--- tree-sitter-d marks its keywords as *named* leaf nodes, so it needs a much
--- larger set than the other grammars. This is applied only to `d`.
local D_NAMED_KEYWORDS = {
  abstract = true,
  alias = true,
  align = true,
  asm = true,
  assert = true,
  auto = true,
  bool = true,
  ["break"] = true,
  byte = true,
  case = true,
  cast = true,
  catch = true,
  cdouble = true,
  cent = true,
  cfloat = true,
  char = true,
  class = true,
  const = true,
  continue = true,
  creal = true,
  cstring = true,
  dchar = true,
  debug = true,
  default = true,
  delegate = true,
  delete = true,
  deprecated = true,
  ["do"] = true,
  double = true,
  dstring = true,
  ["else"] = true,
  enum = true,
  export = true,
  extern = true,
  final = true,
  finally = true,
  float = true,
  ["for"] = true,
  foreach = true,
  foreach_reverse = true,
  ["function"] = true,
  ["goto"] = true,
  gshared = true,
  idouble = true,
  ["if"] = true,
  ifloat = true,
  immutable = true,
  import = true,
  ["in"] = true,
  inout = true,
  int = true,
  interface = true,
  invariant = true,
  ireal = true,
  is = true,
  lazy = true,
  long = true,
  mixin = true,
  module = true,
  new = true,
  noreturn = true,
  nothrow = true,
  out = true,
  override = true,
  package = true,
  parameters_ = true,
  pragma = true,
  private = true,
  protected = true,
  ptrdiff_t = true,
  public = true,
  pure = true,
  real = true,
  ref = true,
  ["return"] = true,
  scope = true,
  shared = true,
  short = true,
  size_t = true,
  static = true,
  string = true,
  struct = true,
  super = true,
  switch = true,
  synchronized = true,
  template = true,
  throw = true,
  traits = true,
  try = true,
  typeid = true,
  typeof = true,
  ubyte = true,
  ucent = true,
  uint = true,
  ulong = true,
  union = true,
  unittest = true,
  ushort = true,
  vector = true,
  version = true,
  void = true,
  wchar = true,
  ["while"] = true,
  with = true,
  wstring = true,
}

--- Raw per-language definitions. Only the constructs a grammar actually emits
--- are listed, so a buffer never sees another language's node-type mappings.
local LANG_DEFS = {
  c = {
    scope_types = {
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
    },
    alternative_clauses = { else_clause = true },
    alternative_markers = { ["else"] = true },
  },

  cpp = {
    scope_types = {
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
      for_range_loop = "loop",
      class_specifier = "class",
      namespace_definition = "other",
      template_declaration = "class",
      try_statement = "exception",
      catch_clause = "exception",
    },
    alternative_clauses = { else_clause = true, catch_clause = true },
    alternative_markers = { ["else"] = true },
  },

  python = {
    scope_types = {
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
    },
    alternative_clauses = {
      else_clause = true,
      elif_clause = true,
      except_clause = true,
      finally_clause = true,
    },
    alternative_markers = {
      ["else"] = true,
      elif = true,
      except = true,
      finally = true,
    },
  },

  rust = {
    scope_types = {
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
    },
    alternative_clauses = { else_clause = true },
    alternative_markers = { ["else"] = true },
  },

  java = {
    scope_types = {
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
    },
    alternative_clauses = { catch_clause = true, finally_clause = true },
    alternative_markers = { ["else"] = true },
  },

  dart = {
    scope_types = {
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
    },
    alternative_clauses = { catch_clause = true, finally_clause = true },
    alternative_markers = { ["else"] = true },
  },

  d = {
    scope_types = {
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
    },
    alternative_clauses = {
      function_body = true,
      catch_statement = true,
      finally_statement = true,
    },
    alternative_markers = { ["else"] = true },
    named_keywords = D_NAMED_KEYWORDS,
  },

  lua = {
    scope_types = {
      function_declaration = "function",
      if_statement = "if",
      elseif_statement = "if",
      else_statement = "if",
      for_statement = "loop",
      while_statement = "loop",
      repeat_statement = "loop",
    },
    alternative_clauses = { elseif_statement = true, else_statement = true },
    alternative_markers = {},
  },
}

local config_cache = {}

--- Build (and cache) the effective config for one language.
---
--- The cached config flattens the per-language tables and folds in the common
--- named keyword types. Unknown languages get empty language-specific tables,
--- which disables only scope/alternative-clause coloring.
---
--- @param lang string tree-sitter language name (or nil)
--- @return table `{ scope_types, alternative_clauses, alternative_markers, named_keywords }`
function M.config_for(lang)
  local cached = config_cache[lang]
  if cached then
    return cached
  end

  local def = LANG_DEFS[lang]
  local config = {
    scope_types = def and def.scope_types or {},
    alternative_clauses = def and def.alternative_clauses or {},
    alternative_markers = def and def.alternative_markers or {},
    named_keywords = {},
  }
  for keyword in pairs(COMMON_NAMED_KEYWORDS) do
    config.named_keywords[keyword] = true
  end
  if def and def.named_keywords then
    for keyword in pairs(def.named_keywords) do
      config.named_keywords[keyword] = true
    end
  end

  config_cache[lang] = config
  return config
end

--- Classify a node type into a scope kind for a language.
--- @param node_type string
--- @param lang string tree-sitter language name
--- @return string|nil one of "function", "if", "loop", "class", "exception", "other"
function M.classify_scope(node_type, lang)
  return M.config_for(lang).scope_types[node_type]
end

--- Split the leading whitespace of a line into indent units.
---
--- Each tab is one unit. Every complete run of `indent_width` spaces is one
--- unit. Partial space runs (< indent_width) at the end are not emitted, so
--- only full indent levels are colored.
---
--- @param line string one buffer line
--- @param indent_width integer spaces per indent level
--- @return table[] list of `{ start = col, ["end"] = col }` (0-indexed cols)
function M.indent_units(line, indent_width)
  indent_width = indent_width or 4
  local units = {}
  local n = #line
  local i = 1
  while i <= n do
    local b = line:byte(i)
    if b == 9 then -- tab
      units[#units + 1] = { start = i - 1, ["end"] = i }
      i = i + 1
    elseif b == 32 then -- space
      local run_start = i
      while i <= n and line:byte(i) == 32 do
        i = i + 1
      end
      local spaces = i - run_start
      local full = math.floor(spaces / indent_width)
      for k = 0, full - 1 do
        local start_col = (run_start - 1) + k * indent_width
        units[#units + 1] = { start = start_col, ["end"] = start_col + indent_width }
      end
    else
      break
    end
  end
  return units
end

--- True when `a` and `b` are the same tree-sitter node.
local function same_node(a, b)
  if not a or not b then
    return false
  end
  local asr, asc, aer, aec = a:range()
  local bsr, bsc, ber, bec = b:range()
  return a:type() == b:type()
    and asr == bsr and asc == bsc and aer == ber and aec == bec
end

--- D wraps each single statement/declaration body in a `scope_statement`;
--- return the first named child so scope classification sees the real node.
local function unwrap_scope_statement(node)
  while node and node:type() == "scope_statement" do
    local inner
    for candidate in node:iter_children() do
      if candidate:named() then
        inner = candidate
        break
      end
    end
    if not inner then
      return node
    end
    node = inner
  end
  return node
end

--- True when `child` is the alternative branch of `node` and has the same
--- scope kind as `node` (an `else if` chain). Some grammars wrap that branch
--- in an `else_clause` node (C/C++/Rust); others put the nested statement
--- directly under the parent (Java/Dart/D). In all cases the child already
--- contributes the scope color, so `node` must not add a duplicate one.
---
--- @param config table language config from `config_for`
--- @param node TSNode parent scope node
--- @param child TSNode direct child that the current line's ancestry came from
--- @param kind string scope kind of `node`
--- @return boolean
local function alternative_same_kind_child(config, node, child, kind)
  child = unwrap_scope_statement(child)
  if not child or not child:named() or config.scope_types[child:type()] ~= kind then
    return false
  end
  local seen_alternative = false
  for candidate in node:iter_children() do
    if config.alternative_markers[candidate:type()] then
      seen_alternative = true
    elseif seen_alternative and candidate:named() then
      local target = unwrap_scope_statement(candidate)
      if target and config.scope_types[target:type()] == kind and same_node(target, child) then
        return true
      end
    end
  end
  return false
end

--- Scope kinds enclosing a line, outermost first.
---
--- Uses the leading-whitespace column (col 0) as the query position; because
--- whitespace is not inside any node, the innermost named node spanning that
--- column is exactly the innermost block containing the line.
---
--- @param root TSNode parse tree root
--- @param row integer 0-indexed line number
--- @param lang string tree-sitter language name
--- @return string[] scope kinds, outermost first
function M.scopes_for_row(root, row, lang)
  local config = M.config_for(lang)
  local node = root:named_descendant_for_range(row, 0, row, 0)
  local kinds = {}
  local cur = node
  local child = nil
  while cur do
    local cur_type = cur:type()
    local kind = config.scope_types[cur_type]
    if kind then
      -- `else if` chains wrap another statement of the same kind; that
      -- statement already supplies the scope color, so skip the wrapper.
      if not alternative_same_kind_child(config, cur, child, kind) then
        table.insert(kinds, 1, kind)
      end
    end
    if config.alternative_clauses[cur_type] then
      -- Skip the parent statement: its body is a sibling of this clause.
      local parent = cur:parent()
      child = parent -- the skipped parent is the child of the next node
      cur = parent and parent:parent() or nil
    else
      child = cur
      cur = cur:parent()
    end
  end
  return kinds
end

--- True for identifier leaves (named `identifier`, `type_identifier`, ...).
local function is_identifier_node(node)
  if not node:named() then
    return false
  end
  local t = node:type()
  return t == "identifier" or t:sub(-11) == "_identifier"
end

--- True for node types that mean we are inside a string/comment/literal.
local function is_excluded_type(t)
  return t:find("string", 1, true) ~= nil
    or t:find("comment", 1, true) ~= nil
    or t:find("literal", 1, true) ~= nil
end

--- Single DFS over the tree, collecting identifiers and keyword leaves.
---
--- Identifiers get `{ start, end, text }` byte ranges (text extracted with a
--- plain string slice, since identifiers never span lines). Keywords get
--- `{ srow, scol, erow, ecol }`; their text is not needed.
---
--- @param root TSNode parse tree root
--- @param lines string[] buffer lines
--- @param starts integer[] line-start byte offsets from offsets.line_starts
--- @param lang string tree-sitter language name
--- @return table[] identifiers
--- @return table[] keywords
function M.scan(root, lines, starts, lang)
  local config = M.config_for(lang)
  local identifiers = {}
  local keywords = {}
  local excluded_depth = 0

  local function visit(node)
    local t = node:type()
    local excluded = is_excluded_type(t)
    if excluded then
      excluded_depth = excluded_depth + 1
    end

    if node:child_count() == 0 then
      if excluded_depth == 0 then
        local named = node:named()
        local srow, scol, erow, ecol = node:range()
        -- Poorly written parsers (or error recovery) can emit ranges that
        -- are out of bounds for the buffer. Treat those nodes as absent
        -- rather than letting a nil line/offset crash the scan.
        local sline = lines[srow + 1]
        local eline = lines[erow + 1]
        if sline and eline
          and scol >= 0 and scol <= #sline
          and ecol >= 0 and ecol <= #eline
          and srow == erow
          and ecol >= scol
        then
          if named and is_identifier_node(node) then
            identifiers[#identifiers + 1] = {
              start = starts[srow + 1] + scol,
              ["end"] = starts[srow + 1] + ecol,
              text = sline:sub(scol + 1, ecol),
            }
          elseif (not named and t:match("^[%a_][%w_]*$") ~= nil)
              or (named and config.named_keywords[t]) then
            keywords[#keywords + 1] = { srow = srow, scol = scol, erow = erow, ecol = ecol }
          end
        end
      end
    else
      for child in node:iter_children() do
        visit(child)
      end
    end

    if excluded then
      excluded_depth = excluded_depth - 1
    end
  end

  visit(root)
  return identifiers, keywords
end

--- Indent spans for every line, colored by enclosing scope.
---
--- @param root TSNode parse tree root
--- @param lines string[] buffer lines
--- @param indent_width integer spaces per indent level
--- @param lang string tree-sitter language name
--- @return table[] list of `{ srow, scol, ecol, kind }`
function M.indent_spans(root, lines, indent_width, lang)
  local spans = {}
  for row = 0, #lines - 1 do
    local units = M.indent_units(lines[row + 1], indent_width)
    if #units > 0 then
      local kinds = M.scopes_for_row(root, row, lang)
      for i, unit in ipairs(units) do
        local kind = kinds[i]
        if kind then
          spans[#spans + 1] = {
            srow = row,
            scol = unit.start,
            ecol = unit["end"],
            kind = kind,
          }
        end
      end
    end
  end
  return spans
end

return M
