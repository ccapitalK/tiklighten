--- Color helpers for tiklighten.
---
--- Everything here is pure Lua (no Neovim API) so it can be unit-tested
--- in a headless `nvim -l` run without a real buffer.

local M = {}

--- Convert an HSL color to a `#rrggbb` hex string.
---
--- @param h number hue in degrees, any value (wrapped into [0, 360))
--- @param s number saturation in [0, 1]
--- @param l number lightness in [0, 1]
--- @return string `#rrggbb`
function M.hsl_to_rgb(h, s, l)
  h = h % 360
  if h < 0 then h = h + 360 end
  s = math.max(0, math.min(1, s))
  l = math.max(0, math.min(1, l))

  local c = (1 - math.abs(2 * l - 1)) * s
  local hp = h / 60
  local x = c * (1 - math.abs(hp % 2 - 1))

  local r1, g1, b1
  if hp < 1 then
    r1, g1, b1 = c, x, 0
  elseif hp < 2 then
    r1, g1, b1 = x, c, 0
  elseif hp < 3 then
    r1, g1, b1 = 0, c, x
  elseif hp < 4 then
    r1, g1, b1 = 0, x, c
  elseif hp < 5 then
    r1, g1, b1 = x, 0, c
  else
    r1, g1, b1 = c, 0, x
  end

  local m = l - c / 2
  local function to_hex(v)
    return string.format("%02x", math.floor((v + m) * 255 + 0.5))
  end

  return "#" .. to_hex(r1) .. to_hex(g1) .. to_hex(b1)
end

--- Convert a `#rrggbb` hex string to 0-255 RGB channels.
local function hex_to_rgb(hex)
  hex = hex:gsub("#", "")
  return tonumber(hex:sub(1, 2), 16),
    tonumber(hex:sub(3, 4), 16),
    tonumber(hex:sub(5, 6), 16)
end

--- Convert one 0-255 sRGB channel to linear light.
local function srgb_to_linear(c)
  c = c / 255
  if c <= 0.04045 then
    return c / 12.92
  end
  return ((c + 0.055) / 1.055) ^ 2.4
end

--- Perceived lightness (OKLab L) of an sRGB color.
---
--- HSL's `lightness` is not perceptual: equally "light" HSL colors can look
--- very different in brightness. OKLab L is designed to track perceived
--- lightness much more closely.
---
--- @param r integer 0-255 red
--- @param g integer 0-255 green
--- @param b integer 0-255 blue
--- @return number OKLab L in [0, 1]
local function rgb_to_oklab_L(r, g, b)
  r, g, b = srgb_to_linear(r), srgb_to_linear(g), srgb_to_linear(b)
  local l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
  local m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
  local s = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b
  l = l ^ (1 / 3)
  m = m ^ (1 / 3)
  s = s ^ (1 / 3)
  return 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
end

--- Convert OKLab (L, a, b) to linear sRGB channels.
local function oklab_to_linear_rgb(L, a, b)
  local l_ = L + 0.3963377774 * a + 0.2158037573 * b
  local m_ = L - 0.1055613458 * a - 0.0638541728 * b
  local s_ = L - 0.0894841775 * a - 1.2914855480 * b
  local l = l_ ^ 3
  local m = m_ ^ 3
  local s = s_ ^ 3
  return 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
    -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
    -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
end

--- True when every palette hue with this chroma is inside the sRGB gamut.
local function oklab_chroma_in_gamut(L, chroma, n)
  for i = 0, n - 1 do
    local hue = i * (360 / n)
    local a = chroma * math.cos(math.rad(hue))
    local b = chroma * math.sin(math.rad(hue))
    local r, g, bl = oklab_to_linear_rgb(L, a, b)
    if r < 0 or r > 1 or g < 0 or g > 1 or bl < 0 or bl > 1 then
      return false
    end
  end
  return true
end

--- Largest chroma that keeps all `n` palette hues in gamut at lightness `L`.
local function max_oklab_chroma(L, n)
  local lo, hi = 0, 0.4
  for _ = 1, 40 do
    local mid = (lo + hi) / 2
    if oklab_chroma_in_gamut(L, mid, n) then
      lo = mid
    else
      hi = mid
    end
  end
  return lo
end

--- Convert OKLab to a `#rrggbb` hex string, clipping to the sRGB gamut.
local function oklab_to_hex(L, a, b)
  local r, g, bl = oklab_to_linear_rgb(L, a, b)
  local function encode(c)
    if c <= 0.0031308 then
      c = 12.92 * c
    else
      c = 1.055 * (c ^ (1 / 2.4)) - 0.055
    end
    c = math.max(0, math.min(1, c))
    return math.floor(c * 255 + 0.5)
  end
  return string.format("#%02x%02x%02x", encode(r), encode(g), encode(bl))
end

--- Shared OKLab parameters for a palette/text highlight set.
---
--- `lightness` is still expressed the same way it always was: the old HSL
--- red is generated at that lightness/saturation, and its OKLab L becomes
--- the target perceived lightness for every generated color. `chroma` is
--- the largest sRGB-safe radius at that lightness, scaled by `saturation`.
---
--- @param n integer number of hues that must fit in gamut
--- @param opts table lightness/saturation/max_lightness overrides
--- @return number target OKLab L
--- @return number chroma
local function ok_params(n, opts)
  local lightness = opts.lightness or 0.25
  if opts.max_lightness then
    lightness = math.min(lightness, opts.max_lightness)
  end
  local saturation = opts.saturation or 0.55

  local ref_r, ref_g, ref_b = hex_to_rgb(M.hsl_to_rgb(0, saturation, lightness))
  local target_L = rgb_to_oklab_L(ref_r, ref_g, ref_b)
  local max_chroma = max_oklab_chroma(target_L, n)
  local chroma = math.min(saturation * max_chroma / 0.55, max_chroma)
  return target_L, chroma
end

--- Generate one OKLab color at the given hue and return it as `#rrggbb`.
local function oklab_hex_at_hue(L, chroma, hue)
  local a = chroma * math.cos(math.rad(hue))
  local b = chroma * math.sin(math.rad(hue))
  return oklab_to_hex(L, a, b)
end

--- Build a palette of *n* background colors.
---
--- The palette spreads hues evenly around the wheel at a fixed, muted
--- lightness/saturation tuned for terminal background use: the foreground
--- stays untouched and text remains readable on top of the tint.
---
--- Colors are generated in OKLab with equal perceived lightness. The
--- reference lightness is the old HSL red at the configured
--- lightness/saturation, so the red slot keeps its familiar brightness and
--- the other hues are brought to that same perceptual level.
---
--- @param n integer number of colors (must be >= 1)
--- @param opts? table with optional `lightness` and `saturation` overrides
--- @return string[] list of `#rrggbb`
function M.build_palette(n, opts)
  n = math.max(1, n or 0)
  opts = opts or {}
  local target_L, chroma = ok_params(n, opts)

  local palette = {}
  for i = 1, n do
    local hue = (i - 1) * (360 / n)
    palette[i] = oklab_hex_at_hue(target_L, chroma, hue)
  end
  return palette
end

--- Fixed keyword text-background color generated at the same perceived
--- lightness and chroma as the sub-token palette.
---
--- @param opts? table with optional `lightness` and `saturation` overrides
--- @return table `{ keyword = "#rrggbb" }`
function M.text_highlight_colors(opts)
  opts = opts or {}
  local target_L, chroma = ok_params(16, opts)
  return {
    keyword = oklab_hex_at_hue(target_L, chroma, 247.5),
  }
end

return M
