--- Convert tiktoken byte spans into Neovim buffer positions.
---
--- Pure Lua, unit-testable without a live buffer. Neovim columns are
--- byte-indexed, so we can work entirely in bytes.
---
--- A "span" is `{ start = <byte>, end = <byte>, id = <token_id> }` where
--- the range is half-open `[start, end)` into the buffer text.

local M = {}

--- Precompute the byte offset where every line starts.
---
--- `lines` is the result of `nvim_buf_get_lines(buf, 0, -1, false)`: a list
--- of line strings. Reconstructing the buffer text as `table.concat(lines,
--- "\n")` makes line `i` (1-indexed) start at `starts[i]`.
---
--- @param lines string[]
--- @return integer[] `starts[i]` = byte offset of the first byte of line i
function M.line_starts(lines)
  local starts = {}
  local offset = 0
  for i, line in ipairs(lines) do
    starts[i] = offset
    -- +1 for the "\n" separator that follows every line except the last.
    -- Harmless for the last line: nothing ever queries past the text end.
    offset = offset + #line + 1
  end
  return starts
end

--- Map a single byte offset to a zero-indexed `(row, col)`.
---
--- Uses binary search over the precomputed line starts.
---
--- @param starts integer[]
--- @param lines string[]
--- @param offset integer byte offset into the joined text
--- @return integer row zero-indexed line
--- @return integer col zero-indexed byte column within the line
local function offset_to_pos(starts, lines, offset)
  local lo, hi = 1, #starts
  local row = 1
  while lo <= hi do
    local mid = math.floor((lo + hi) / 2)
    if starts[mid] <= offset then
      row = mid
      lo = mid + 1
    else
      hi = mid - 1
    end
  end
  return row - 1, offset - starts[row]
end

--- Convert a list of byte spans to a list of buffer positions.
---
--- Each result element has `srow`, `scol`, `erow`, `ecol` and `id`. The
--- end position is exclusive, matching Neovim extmark semantics.
---
--- @param lines string[] buffer lines (no trailing newline per line)
--- @param spans table[] each `{ start = n, ["end"] = n, id = n }`
--- @return table[]
function M.spans_to_positions(lines, spans)
  local starts = M.line_starts(lines)
  local out = {}
  for _, span in ipairs(spans) do
    local srow, scol = offset_to_pos(starts, lines, span.start)
    local erow, ecol = offset_to_pos(starts, lines, span["end"])
    out[#out + 1] = {
      srow = srow,
      scol = scol,
      erow = erow,
      ecol = ecol,
      id = span.id,
    }
  end
  return out
end

--- Resolve a byte span to the identifier that contains it.
---
--- Identifiers are `{ start = n, ["end"] = n, text = string }` and must be
--- sorted by `start` with non-overlapping ranges (ts.scan emits them in
--- document order). A sub-token span `{ start, ["end"] }` is fully contained
--- in exactly one identifier.
---
--- @param identifiers table[] sorted by start byte
--- @param span table with `start` and `["end"]` byte offsets
--- @return table|nil `{ ident, rel_start, rel_end, expected }`, or nil when the
--- span is empty or not contained in any identifier
function M.containing_identifier(identifiers, span)
  local byte = span.start
  local end_byte = span["end"]
  if not byte or not end_byte or end_byte <= byte then
    return nil
  end

  -- Last identifier with start <= byte is the container (non-overlapping).
  local lo, hi = 1, #identifiers
  local found
  while lo <= hi do
    local mid = math.floor((lo + hi) / 2)
    if identifiers[mid].start <= byte then
      found = identifiers[mid]
      lo = mid + 1
    else
      hi = mid - 1
    end
  end

  if found and byte < found["end"] and end_byte <= found["end"] then
    local rel_start = byte - found.start
    local rel_end = end_byte - found.start
    return {
      ident = found,
      rel_start = rel_start,
      rel_end = rel_end,
      expected = found.text:sub(rel_start + 1, rel_end),
    }
  end
  return nil
end

return M
