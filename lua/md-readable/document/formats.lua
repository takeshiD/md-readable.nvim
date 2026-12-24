-- Blocks that only some formats have (see md-readable.filetypes).
local M = {}
---@class MdReadableBlockHidden : MdReadableBlockBase
---@field type 'esm'|'comment' Kept in the source, absent from the reading text
---@class MdReadableBlockText : MdReadableBlockBase
---@field type 'text' One line of a plain text file

-- MDX: `import` / `export` statements and `{/* ... */}` comments are code for
-- the site generator, not text to read. A statement starts at column 0 after
-- a blank line (or another statement) and runs to the next blank line. The
-- blank lines after a hidden block belong to it, so no empty rows pile up.
---@param lines string[]
---@param row integer 0-based
---@param limit integer Exclusive
---@return MdReadableBlockHidden?
function M.mdx(lines, row, limit)
  local line = lines[row + 1]
  ---@param kind 'esm'|'comment'
  ---@param finish integer Exclusive end row of the code itself
  ---@return MdReadableBlockHidden
  local function hidden(kind, finish)
    while finish < limit and lines[finish + 1]:match("^%s*$") do
      finish = finish + 1
    end
    return { type = kind, start_row = row, end_row = finish }
  end
  if line:match("^%s*{/%*") then
    local finish = row
    while finish < limit and not lines[finish + 1]:find("*/}", 1, true) do
      finish = finish + 1
    end
    if finish < limit and lines[finish + 1]:match("%*/}%s*$") then
      return hidden("comment", finish + 1)
    end
    return nil
  end
  local statement = line:match("^import[%s{*\"']") or line:match("^export%s+[%a{*]")
  if not statement then
    return nil
  end
  local previous = row > 0 and lines[row] or ""
  if not (previous:match("^%s*$") or previous:match("^import[%s{*\"']") or previous:match("^export%s") or row == 0) then
    -- Mid-paragraph "import ..." is prose, unless frontmatter ends just above.
    if previous ~= "---" and previous ~= "+++" then
      return nil
    end
  end
  local finish = row + 1
  while finish < limit and not lines[finish + 1]:match("^%s*$") do
    finish = finish + 1
  end
  return hidden("esm", finish)
end

-- Plain text: one block per line, so nothing is joined or read as markup.
---@param lines string[]
---@return MdReadableBlock[]
function M.text(lines)
  local blocks = {}
  for index, line in ipairs(lines) do
    blocks[index] = { type = line:match("^%s*$") and "blank" or "text", start_row = index - 1, end_row = index }
  end
  return blocks
end

return M
