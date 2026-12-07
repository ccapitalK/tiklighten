--- Indent-width detection for tiklighten.
---
--- Pure Lua, unit-testable without a live buffer.

local M = {}

--- Detect the most likely space-indent width for a buffer.
---
--- The heuristic looks at positive indentation changes between consecutive
--- non-blank lines and scores the common widths (2, 4, 8) by how many of
--- those changes are an exact multiple of the width. Ties go to the larger
--- width, so a 4-space file is not mistaken for 2-space just because 2
--- divides every 4-space step.
---
--- @param lines string[] buffer lines
--- @return integer|nil detected width, or nil when the buffer has no usable
--- space-indent signal (for example, tab-indented code)
function M.detect_indent_width(lines)
  local widths = { 2, 4, 8 }

  local function leading_spaces(line)
    local n = 0
    while n < #line and line:byte(n + 1) == 32 do
      n = n + 1
    end
    return n
  end

  local values = {}
  local prev
  for _, line in ipairs(lines) do
    if line:match("^%s*$") == nil then
      local ind = leading_spaces(line)
      if prev and ind > prev then
        values[#values + 1] = ind - prev
      end
      prev = ind
    end
  end

  -- No indentation increases (e.g. flat code): fall back to the first
  -- non-zero indentation amount we saw.
  if #values == 0 then
    for _, line in ipairs(lines) do
      if line:match("^%s*$") == nil then
        local ind = leading_spaces(line)
        if ind > 0 then
          values[#values + 1] = ind
        end
      end
    end
  end

  local best, best_score
  for _, width in ipairs(widths) do
    local score = 0
    for _, value in ipairs(values) do
      if value > 0 and value % width == 0 then
        score = score + 1
      end
    end
    if score > 0 and (best == nil or score > best_score or (score == best_score and width > best)) then
      best, best_score = width, score
    end
  end
  return best
end

return M
