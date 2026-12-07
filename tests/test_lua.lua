--- Headless Lua tests for tiklighten's pure Lua modules.
---
--- Run with: nvim --headless -u NONE -l tests/test_lua.lua
---
--- arg[0] is the path to this file, so we can locate the repo without
--- relying on the current working directory.

local repo = arg[0]:gsub("tests[/\\]test_lua.lua$", "")
package.path = repo .. "lua/?.lua;" .. repo .. "lua/?/init.lua;" .. package.path

local colors = require("tiklighten.colors")
local offsets = require("tiklighten.offsets")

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
-- colors.hsl_to_rgb
-- ---------------------------------------------------------------------------
eq(colors.hsl_to_rgb(0, 1, 0.5), "#ff0000", "hsl red")
eq(colors.hsl_to_rgb(120, 1, 0.5), "#00ff00", "hsl green")
eq(colors.hsl_to_rgb(240, 1, 0.5), "#0000ff", "hsl blue")
eq(colors.hsl_to_rgb(0, 0, 0), "#000000", "hsl black")
eq(colors.hsl_to_rgb(0, 0, 1), "#ffffff", "hsl white")
eq(colors.hsl_to_rgb(360, 1, 0.5), "#ff0000", "hsl hue wraps to 0")
eq(colors.hsl_to_rgb(-120, 1, 0.5), "#0000ff", "hsl negative hue wraps")

-- ---------------------------------------------------------------------------
-- colors.build_palette
-- ---------------------------------------------------------------------------
local palette = colors.build_palette(16)
eq(#palette, 16, "palette size")
for i = 1, 16 do
  ok(palette[i]:match("^#%x%x%x%x%x%x$"), "palette entry is hex")
end
-- Distinct hues for a reasonable palette size (no duplicate colors).
local seen = {}
for _, c in ipairs(palette) do
  seen[c] = true
end
eq(vim.tbl_count(seen), 16, "palette colors are distinct")

-- max_lightness clamps an otherwise-bright palette down to dark colors.
local bright = colors.build_palette(8, { lightness = 0.9, max_lightness = 0.3 })
local dark = colors.build_palette(8, { lightness = 0.3 })
eq(table.concat(bright, ","), table.concat(dark, ","), "max_lightness clamps lightness")

-- The sub-token palette should be uniform in *perceived* lightness (OKLab L),
-- not merely in HSL lightness (which makes yellow look brighter than red).
local function hex_to_rgb(hex)
  hex = hex:gsub("#", "")
  return tonumber(hex:sub(1, 2), 16), tonumber(hex:sub(3, 4), 16), tonumber(hex:sub(5, 6), 16)
end
local function srgb_to_linear(c)
  c = c / 255
  if c <= 0.04045 then
    return c / 12.92
  end
  return ((c + 0.055) / 1.055) ^ 2.4
end
local function oklab_L(hex)
  local r, g, b = hex_to_rgb(hex)
  r, g, b = srgb_to_linear(r), srgb_to_linear(g), srgb_to_linear(b)
  local l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
  local m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
  local s = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b
  l = l ^ (1 / 3)
  m = m ^ (1 / 3)
  s = s ^ (1 / 3)
  return 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
end
local perceptual = colors.build_palette(16, { lightness = 0.1, saturation = 0.55 })
local l_min, l_max = math.huge, -math.huge
for _, c in ipairs(perceptual) do
  local L = oklab_L(c)
  if L < l_min then l_min = L end
  if L > l_max then l_max = L end
end
ok(l_max - l_min < 0.01, "palette colors have uniform perceived lightness")

-- ---------------------------------------------------------------------------
-- offsets.spans_to_positions
-- ---------------------------------------------------------------------------
local function positions(lines, spans)
  return offsets.spans_to_positions(lines, spans)
end

-- Single-line token.
do
  local p = positions({ "hello world" }, { { start = 0, ["end"] = 5, id = 1 } })
  eq(p[1].srow, 0, "single line srow")
  eq(p[1].scol, 0, "single line scol")
  eq(p[1].erow, 0, "single line erow")
  eq(p[1].ecol, 5, "single line ecol")
end

-- Multi-line buffer: token entirely on the second line.
do
  local lines = { "abc", "defgh" }
  local p = positions(lines, { { start = 5, ["end"] = 8, id = 2 } })
  -- "abc\n" is 4 bytes, so line 2 starts at byte 4; bytes 5..7 are "efg".
  eq(p[1].srow, 1, "second line srow")
  eq(p[1].scol, 1, "second line scol (byte offset)")
  eq(p[1].erow, 1, "second line erow")
  eq(p[1].ecol, 4, "second line ecol")
end

-- Token spanning a newline: "c\n" from byte 2 to byte 4.
do
  local lines = { "abc", "def" }
  local p = positions(lines, { { start = 2, ["end"] = 4, id = 3 } })
  eq(p[1].srow, 0, "newline token srow")
  eq(p[1].scol, 2, "newline token scol")
  eq(p[1].erow, 1, "newline token erow")
  eq(p[1].ecol, 0, "newline token ecol (exclusive start of next line)")
end

-- Multi-byte content: columns are byte offsets.
do
  local lines = { "aé" } -- "é" is 2 bytes in UTF-8
  local p = positions(lines, { { start = 1, ["end"] = 3, id = 4 } })
  eq(p[1].srow, 0, "multibyte srow")
  eq(p[1].scol, 1, "multibyte scol is byte offset")
  eq(p[1].ecol, 3, "multibyte ecol is byte offset")
end

-- End exactly at the final byte of the buffer.
do
  local lines = { "abc", "def" }
  local p = positions(lines, { { start = 4, ["end"] = 7, id = 5 } })
  eq(p[1].srow, 1, "final token srow")
  eq(p[1].scol, 0, "final token scol")
  eq(p[1].erow, 1, "final token erow")
  eq(p[1].ecol, 3, "final token ecol")
end

-- Empty line in the middle.
do
  local lines = { "a", "", "b" }
  -- Joined text is "a\n\nb". Line starts: 0, 2, 3; "b" is bytes 3..4.
  local p = positions(lines, { { start = 3, ["end"] = 4, id = 6 } })
  eq(p[1].srow, 2, "empty-line srow")
  eq(p[1].scol, 0, "empty-line scol")
  eq(p[1].ecol, 1, "empty-line ecol")
end

-- ---------------------------------------------------------------------------
-- offsets.containing_identifier
-- ---------------------------------------------------------------------------
local function sample_identifiers()
  return {
    { start = 0, ["end"] = 10, text = "request_id" },
    { start = 11, ["end"] = 22, text = "response_id" }, -- one space gap at byte 10
  }
end

-- Sub-token span fully inside the first identifier.
do
  local hit = offsets.containing_identifier(sample_identifiers(), { start = 7, ["end"] = 10 })
  ok(hit ~= nil, "span inside first identifier resolved")
  eq(hit.ident.text, "request_id", "container ident")
  eq(hit.rel_start, 7, "rel_start")
  eq(hit.rel_end, 10, "rel_end")
  eq(hit.expected, "_id", "expected sub-token bytes")
end

-- Whole identifier span.
do
  local hit = offsets.containing_identifier(sample_identifiers(), { start = 0, ["end"] = 10 })
  ok(hit ~= nil, "whole-identifier span resolved")
  eq(hit.rel_start, 0, "whole rel_start")
  eq(hit.expected, "request_id", "whole expected bytes")
end

-- Span inside the second identifier (after the gap).
do
  local hit = offsets.containing_identifier(sample_identifiers(), { start = 11, ["end"] = 14 })
  ok(hit ~= nil, "span inside second identifier resolved")
  eq(hit.ident.text, "response_id", "second container ident")
  eq(hit.expected, "res", "second expected bytes")
end

-- Span in the gap between identifiers resolves to nothing.
do
  local hit = offsets.containing_identifier(sample_identifiers(), { start = 10, ["end"] = 11 })
  eq(hit, nil, "gap span rejected")
end

-- Empty span is rejected.
do
  local hit = offsets.containing_identifier(sample_identifiers(), { start = 5, ["end"] = 5 })
  eq(hit, nil, "empty span rejected")
end

-- Span whose end extends past the identifier is rejected.
do
  local hit = offsets.containing_identifier(sample_identifiers(), { start = 7, ["end"] = 11 })
  eq(hit, nil, "overflowing span rejected")
end

-- Span past the end of the buffer is rejected.
do
  local hit = offsets.containing_identifier(sample_identifiers(), { start = 100, ["end"] = 105 })
  eq(hit, nil, "out-of-range span rejected")
end

-- Multibyte text: expected is the correct UTF-8 byte slice.
do
  local mb = { { start = 0, ["end"] = 5, text = "a\195\169cd" } } -- "a", é (2 bytes), "c", "d"
  local hit = offsets.containing_identifier(mb, { start = 1, ["end"] = 3 })
  ok(hit ~= nil, "multibyte span resolved")
  eq(hit.rel_start, 1, "multibyte rel_start")
  eq(hit.rel_end, 3, "multibyte rel_end")
  eq(hit.expected, "\195\169", "multibyte expected bytes")
end

-- ---------------------------------------------------------------------------
print(("\n%d passed, %d failed"):format(passed, failed))
if failed > 0 then
  os.exit(1)
end
