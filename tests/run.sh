#!/usr/bin/env bash
# Run the full tiklighten test suite.
set -euo pipefail

cd "$(dirname "$0")/.."

echo "== Rust worker tests =="
(cd tl_backend_process && cargo test --quiet)

echo
echo "== Build release worker =="
(cd tl_backend_process && cargo build --release --quiet)

echo
echo "== Lua unit tests (offsets/colors) =="
nvim --headless -u NONE -l tests/test_lua.lua

echo
echo "== Lua unit tests (indent-width heuristic) =="
nvim --headless -u NONE -l tests/test_indent.lua

echo
echo "== Lua unit tests (tree-sitter helpers) =="
nvim --headless -u NONE -l tests/test_treesitter.lua

echo
echo "== Lua unit tests (buffer update helpers) =="
nvim --headless -u NONE -l tests/test_buffer.lua

echo
echo "== Plugin integration test (C + Python + C++) =="
nvim --headless -u NONE -l tests/test_plugin.lua

echo
echo "== Auto-enable test =="
nvim --headless -u NONE -l tests/test_autoload.lua

echo
echo "All tests passed."
