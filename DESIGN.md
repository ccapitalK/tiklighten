# TikLighten Design (LLM written, abridged)

An experimental Neovim highlighting plugin driven by **tree-sitter** and
**tiktoken**. It never changes the foreground (text) color — it only paints
**backgrounds** in three layers:

1. **Indentation**: leading whitespace is tinted per indent level, using the
   color of the scope that opened that level:
   - function → purple
   - if/else → yellow
   - loops → orange
   - class/struct → blue
   - other scopes → gray

   So a line inside a loop inside a function, indented 8 spaces, gets purple
   for the first 4 spaces and orange for the next 4. Tabs count as one level.

2. **Keywords**: language keywords (`def`, `return`, `if`, `for`, `while`,
   C primitive types like `int`, ...) get a fixed muted tint.

3. **Identifier sub-tokens**: tree-sitter finds the identifiers, then tiktoken
   splits each one into sub-tokens. A running count is kept across every
   identifier in the file, and only sub-tokens appearing at least `min_count`
   times are highlighted, colored by tiktoken token id. This makes shared
   prefixes/suffixes (e.g. `request_id`, `response_id`, `user_id`, ...) pop
   out.

### Stale-edit handling (async sub-tokens)

The sub-token layer is asynchronous: the Rust worker analyzes the identifier
set and returns byte spans. The buffer can keep changing while the worker
runs, so rather than dropping the whole response (which would leave the
sub-token layer uncolored while typing), tiklighten:

- places a tracking extmark per identifier in a hidden namespace when the
  request is sent;
- resolves each returned sub-token span through its identifier's extmark, so
  it lands on the identifier's *current* position after edits;
- validates the bytes under the resolved position against the snapshot and
  skips only the spans whose text is no longer intact.

This lets a stale response still color every unchanged span, and it never
applies an extmark past the end of a line (the previous source of `Invalid
'end_col': out of range` errors).

### Parser defensiveness

Tree-sitter grammars vary in quality, and error recovery can temporarily
produce node ranges that are out of bounds for the buffer (for example a
keyword whose end column runs past the end of its line). tiklighten treats
those as absent rather than crashing: every node range is bounds-checked
before use, the identifier/keyword scan and indentation pass are isolated so
one bad tree cannot abort the other layers, and each extmark is set
individually with out-of-range spans skipped.

All tints are 24-bit truecolor **backgrounds** (so `:set termguicolors` is
required). The generated palette is kept dark via `lightness`/`max_lightness`,
and the scope/keyword defaults are dark too, so the default foreground text
stays readable.

The tiktoken worker is a small Rust binary using
[`tiktoken-rs`](https://github.com/zurawiki/tiktoken-rs) (the first-class Rust
tiktoken implementation).

Scope kinds currently recognized: `function`, `if` (includes `else`/`elif`),
`loop` (for/while/do), `class`, `exception` (try/except/catch/finally), and
`other` (with/match/switch-case...). Alternative clauses (`else`, `elif`,
`except`, `finally`) are handled so they don't add an extra indent level.
See `lua/tiklighten/treesitter.lua` for the full node-type map.

## Development

Run the whole suite:

```sh
tests/run.sh
```

Individual pieces:

```sh
cargo test                                        # Rust worker
cargo build --release                             # worker binary
nvim --headless -u NONE -l tests/test_lua.lua      # offsets/colors
nvim --headless -u NONE -l tests/test_indent.lua    # indent-width heuristic
nvim --headless -u NONE -l tests/test_treesitter.lua # tree-sitter helpers
nvim --headless -u NONE -l tests/test_buffer.lua    # buffer update helpers
nvim --headless -u NONE -l tests/test_plugin.lua   # C/C++/Python/Rust/Java/Dart end-to-end
nvim --headless -u NONE -l tests/test_autoload.lua # auto-enable
```
