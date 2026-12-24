-- Where display lines break. Words stay whole; CJK text may break between
-- any two characters except before closing punctuation.
local M = {}

---@param char string
---@return boolean
local function cjk(char)
  local cp = vim.fn.char2nr(char)
  return (cp >= 0x2E80 and cp <= 0xA4CF)
    or (cp >= 0xAC00 and cp <= 0xD7AF)
    or (cp >= 0xF900 and cp <= 0xFAFF)
    or (cp >= 0xFE30 and cp <= 0xFE4F)
    or (cp >= 0xFF00 and cp <= 0xFFEF)
    or (cp >= 0x20000 and cp <= 0x323AF)
end
-- Characters that must not start a line.
local closing = {}
for char in
  ("、 。 ， ． ） 」 』 】 〕 ］ ｝ 〉 》 ！ ？ ： ； ー … ‥ ・ ゃ ゅ ょ っ ャ ュ ョ ッ"):gmatch(
    "%S+"
  )
do
  closing[char] = true
end

---@class MdReadableWrapChar
---@field text string One character
---@field width integer Display cells
---@field forced? boolean A line break that is part of the text

--- Indexes of the characters that start a new display line.
---@param chars MdReadableWrapChar[]
---@param width integer Columns of a display line
---@param base? integer Columns already taken on continuation lines (hanging indent)
---@param by_char? boolean Break anywhere (code)
---@return table<integer, boolean> breaks
---@return table<integer, boolean> skipped Spaces that would overflow the line they end
function M.breaks(chars, width, base, by_char)
  base = base or 0
  local result, skipped, col, first = {}, {}, 0, 0
  ---@param index integer
  ---@return boolean
  local function space(index)
    return chars[index] ~= nil and chars[index].text:match("^%s$") ~= nil
  end
  -- Cells of the word (or CJK character with its closing punctuation) at `index`.
  ---@param index integer
  ---@return integer
  local function unit(index)
    local cells, at = chars[index].width, index + 1
    local wide = cjk(chars[index].text)
    while chars[at] and not space(at) and not chars[at].forced do
      local text = chars[at].text
      if not closing[text] and (wide or cjk(text)) then
        break
      end
      cells, at = cells + chars[at].width, at + 1
    end
    return cells
  end
  for index, char in ipairs(chars) do
    if char.forced then
      col, first = 0, 0
    else
      local starts = not by_char
        and not space(index)
        and not closing[char.text]
        and (index == 1 or space(index - 1) or cjk(char.text) or cjk(chars[index - 1].text) or chars[index - 1].forced)
      if starts and col > first then
        local cells = unit(index)
        if col + cells > width and cells <= width - base then
          result[index], col, first = true, base, base
        end
      end
      if not by_char and space(index) and col + char.width > width then
        -- The space after a word that fills the line is not shown.
        skipped[index] = true
      else
        if col > first and col + char.width > width then
          result[index], col, first = true, base, base
        end
        col = col + char.width
      end
    end
  end
  return result, skipped
end
return M
