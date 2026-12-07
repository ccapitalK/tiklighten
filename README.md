# TikLighten

A tiktoken based highlighting plugin for identifiers in source code. Can be easily extended to cover pretty
much every programming language that is supported by tree-sitter. Currently supports D, Java, Dart, Python, Rust, C, Lua
and C++. Requires a rust toolchain (`cargo`, `rustc`) to run (.

TikLighten higlights frequently occuring tokens inside identifiers (usually variables, methods, typenames) by color.
It also highlights indentation blocks by type of enclosing block (blue for classes, purple for functions, brown for
loops, yellow for if/else).

## Requirements

- Neovim 0.10+ (tested on 0.12) with tree-sitter enabled
- Rust toolchain (to build the worker, needs `cargo`, `rustc`, precompiled binaries may be added later)
- A tree-sitter parser for each language you use.

## Installation

Add this repo to your runtimepath and build the worker.

With [packer.nvim](https://github.com/wbthomason/packer.nvim):

```lua
use {
  "ccapitalK/tiklighten",
  run = "cargo build --release --manifest-path tl_backend_process/Cargo.toml",
  config = function()
    require("tiklighten").setup()
  end,
}
```

With [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
  "ccapitalK/tiklighten",
  build = "cargo build --release --manifest-path tl_backend_process/Cargo.toml",
  config = function()
    require("tiklighten").setup()
  end,
}
```

Or clone manually and build the worker after install:

```vim
:TiklightenBuild " Runs cargo build
```

## Configuration

```lua
require("tiklighten").setup({
  indent_width = 4, -- spaces per indent level; tabs always count as one
  scope_colors = {
    ["function"] = "#331452", -- purple
    ["if"] = "#57450f",       -- yellow
    loop = "#572d0f",         -- orange
    class = "#142952",        -- blue
    exception = "#4f172a",    -- rose (try/except/catch/finally)
    other = "#333333",        -- gray
  },
  keyword_color = nil,       -- optional override; default follows lightness
  min_count = 5,             -- sub-token frequency threshold
  encoding = "cl100k_base",  -- tiktoken encoding
  palette_size = 16,         -- number of sub-token tints
  lightness = 0.15,          -- reference lightness of sub-token tints (0..1)
  max_lightness = 0.4,       -- cap: tints stay dark even if lightness is higher
  saturation = 0.55,         -- chroma scaling of sub-token tints (0..1)
  debounce_ms = 150,         -- re-highlight delay after typing
  auto_enable = true,        -- enable automatically for supported buffers
  worker_bin = nil,          -- defaults to target/release/tiklighten-worker
})
```

## AI Disclosure

The initial plan was to rapidly prototype this project with an LLM, then write the clean version. On auditing the code,
it seems like doing so would broadly be a waste of time, the code was mostly good, just terribly structured/designed.
Since AI usage is becoming more normalized and dealing with AI codebases is becoming a required skill, I figured that
it would be a good idea to use a hobby project like this one to experiment with new ways of steering AI developed
codebases.

The main things I want to solve here are:

- I want this plugin to work really well, I like having the highlights in my code reading/editing flow, it boosts my
  productivity
- I want this plugin to run fast, with little resources, and cause no observable latency
- I want the codebase to be structured in such a way that I can follow the structure, so that I can find and remove
  some of the stupid issues that frontier LLMs still introduce into the code they generate
- I want the codebase to be auditable, in such a way that broad classes of bugs would be solvable, to avoid playing
  whack-a-mole with issues/code churn. I want to be able to depend on this code without being aware of its presence
- I want this codebase to approach zero bugs over time (excluding tree-sitter grammar drift).
- I want to leverage most of the development time speedup that vibe coding would give me.

The approach I've taken is to try the whole 'Agency one level above' approach. I'm mostly focused on macro structure for
now, over time I might add more structure to how this thing is built. I've mostly intervened only by reading the code
and having the agent refactor it into something more sensibly organized, and poking it towards writing better tests.

## Design

- Uses LDoc style docstrings
- Rust worker that calculates tiktoken coloring on spans, run through stdin/stdout NDJSON, plugin makes queries
- Lua core, that uses tree-sitter to identify identifiers
- Coloring is done using a color palette, chosen to have perceptually uniform lightness (in OKLab space). Some
  over-engineered slop here
- Lua code visits ts spans, extracts identifiers, manages stable coloring using extmarks
- Some attempts at optimization were made

## Areas under construction

- This plugin has mostly been stable in my experience, most issues I find are edge cases in tree sitter grammars not
  being handled properly. I expect this to churn for a while until all edge cases are ironed out, with occasional
  regressions as grammars get updated. I'm perfectly happy deferring this work to a statistical model.

## Testing

The test suite assumes all supported treesitter grammars are installed.

```sh
tests/run.sh
```

