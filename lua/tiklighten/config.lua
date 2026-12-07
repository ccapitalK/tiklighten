--- Configuration and highlight-group setup for tiklighten.
---
--- Holds the user-facing defaults, repository-relative paths, and the
--- Neovim highlight groups derived from the active config.

local colors = require("tiklighten.colors")

local M = {}

M.defaults = {
  -- Spaces per indent level. Tabs always count as one level.
  indent_width = 4,
  -- Background colors for indentation, keyed by scope kind.
  scope_colors = {
    ["function"] = "#331452", -- purple
    ["if"] = "#57450f",        -- yellow
    loop = "#572d0f",          -- orange
    class = "#142952",         -- blue
    exception = "#4f172a",     -- rose
    other = "#333333",         -- gray
  },
  -- Optional override. When nil (default), the keyword background is
  -- generated from `lightness`/`saturation` so it stays perceptually
  -- uniform with the sub-token palette.
  keyword_color = nil,
  -- Cap for the segment-palette lightness, so tints stay dark even if
  -- `lightness` is set high.
  max_lightness = 0.4,
  -- Minimum number of times a tiktoken sub-token must appear across
  -- identifiers before it is highlighted.
  min_count = 5,
  -- tiktoken encoding name.
  encoding = "cl100k_base",
  -- Identifier sub-token palette.
  palette_size = 16,
  lightness = 0.25,
  saturation = 0.55,
  -- Debounce in milliseconds before re-highlighting after a change.
  debounce_ms = 150,
  -- Enable automatically for supported buffers on plugin load.
  auto_enable = true,
  -- Path to the compiled Rust worker binary.
  worker_bin = nil, -- defaults to repo_root()/target/release/tiklighten-worker
}

--- Root of the repository, derived from this file's path.
function M.repo_root()
  local src = debug.getinfo(1, "S").source:sub(2) -- strip leading "@"
  -- <root>/lua/tiklighten/config.lua -> <root>
  return vim.fn.fnamemodify(src, ":h:h:h")
end

function M.indent_group(kind)
  return "TiklightenIndent" .. kind:sub(1, 1):upper() .. kind:sub(2)
end

function M.create_highlights(config)
  local palette = colors.build_palette(config.palette_size, {
    lightness = config.lightness,
    saturation = config.saturation,
    max_lightness = config.max_lightness,
  })
  for i = 0, config.palette_size - 1 do
    -- bg only: the foreground stays untouched.
    vim.api.nvim_set_hl(0, "Tiklighten" .. i, { bg = palette[i + 1] })
  end
  for kind, hex in pairs(config.scope_colors) do
    vim.api.nvim_set_hl(0, M.indent_group(kind), { bg = hex })
  end
  local text = colors.text_highlight_colors({
    lightness = config.lightness,
    saturation = config.saturation,
    max_lightness = config.max_lightness,
  })
  vim.api.nvim_set_hl(0, "TiklightenKeyword", { bg = config.keyword_color or text.keyword })
end

return M
