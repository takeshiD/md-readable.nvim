-- The HTML that GitHub renders inside Markdown. Only the tags listed here are
-- read as markup; anything else (`Vec<T>`, unknown elements) stays as text.
local M = {}
---@alias MdReadableHtmlAlign 'center'|'right'

-- Inline tags that change how their content looks.
---@type table<string, string>
M.styles = {
  b = "MdReadableBold",
  strong = "MdReadableBold",
  dt = "MdReadableBold",
  i = "MdReadableItalic",
  em = "MdReadableItalic",
  var = "MdReadableItalic",
  cite = "MdReadableItalic",
  dfn = "MdReadableItalic",
  s = "MdReadableStrike",
  del = "MdReadableStrike",
  strike = "MdReadableStrike",
  u = "MdReadableUnderline",
  ins = "MdReadableUnderline",
  code = "MdReadableCode",
  samp = "MdReadableCode",
  tt = "MdReadableCode",
  kbd = "MdReadableKbd",
  mark = "MdReadableMark",
}
-- Tags that are hidden while their content reads as ordinary text.
local transparent = {}
for name in
  ([[a abbr article big br center dd div dl figcaption figure font footer header img li main nav nobr ol p
  picture q section small source span sub sup time ul wbr]]):gmatch("%S+")
do
  transparent[name] = true
end

---@class MdReadableHtmlTag
---@field name string Lower-cased
---@field closing boolean
---@field attrs string Text between the name and ">"
---@field first integer 1-based byte of "<"
---@field finish integer 1-based byte of ">"
--- The known tag starting at byte `i`, or nil.
---@param line string
---@param i integer 1-based
---@return MdReadableHtmlTag?
function M.tag(line, i)
  local slash, name, attrs = line:match("^<(/?)([%a][%w]*)([^<>]*)>", i)
  if not name or not (attrs == "" or attrs:match("^[%s/]")) then
    return nil
  end
  name = name:lower()
  if not (M.styles[name] or transparent[name]) then
    return nil
  end
  return { name = name, closing = slash == "/", attrs = attrs, first = i, finish = i + #slash + #name + #attrs + 1 }
end

--- Position of the tag closing `tag`, honoring nested tags of the same name.
---@param line string
---@param tag MdReadableHtmlTag
---@param last? integer Last byte that may be used (inclusive)
---@return integer? first
---@return integer? finish
function M.close(line, tag, last)
  local depth, position = 1, tag.finish + 1
  while true do
    local a, b, slash, name = line:find("<(/?)([%a][%w]*)[^<>]*>", position)
    if not a or b > (last or #line) then
      return nil
    end
    if name:lower() == tag.name then
      depth = depth + (slash == "/" and -1 or 1)
      if depth == 0 then
        return a, b
      end
    end
    position = b + 1
  end
end

---@param attrs string
---@param name string
---@return string?
function M.attribute(attrs, name)
  local lower = " " .. attrs:lower()
  local a, b = lower:find("[%s\"']" .. name .. "%s*=%s*")
  if not a then
    return nil
  end
  ---@cast b integer
  local rest = attrs:sub(b) -- `lower` is one byte longer than attrs.
  return rest:match('^"([^"]*)"') or rest:match("^'([^']*)'") or rest:match("^([^%s\"'>]+)")
end

---@param name string Tag name
---@param attrs string
---@return MdReadableHtmlAlign?
function M.align(name, attrs)
  local value = (M.attribute(attrs, "align") or ""):lower()
  if value == "center" or value == "right" then
    return value
  end
  local style = (M.attribute(attrs, "style") or ""):lower():match("text%-align%s*:%s*(%a+)")
  if style == "center" or style == "right" then
    return style
  end
  return name == "center" and "center" or nil
end

--- End of the comment starting at byte `i` ("<!--"), or nil.
---@param line string
---@param i integer
---@return integer?
function M.comment(line, i)
  if line:sub(i, i + 3) ~= "<!--" then
    return nil
  end
  local _, finish = line:find("-->", i + 4, true)
  return finish
end

local scripts = {
  sup = {
    ["0"] = "⁰",
    ["1"] = "¹",
    ["2"] = "²",
    ["3"] = "³",
    ["4"] = "⁴",
    ["5"] = "⁵",
    ["6"] = "⁶",
    ["7"] = "⁷",
    ["8"] = "⁸",
    ["9"] = "⁹",
    ["+"] = "⁺",
    ["-"] = "⁻",
    ["="] = "⁼",
    ["("] = "⁽",
    [")"] = "⁾",
    n = "ⁿ",
    i = "ⁱ",
  },
  sub = {
    ["0"] = "₀",
    ["1"] = "₁",
    ["2"] = "₂",
    ["3"] = "₃",
    ["4"] = "₄",
    ["5"] = "₅",
    ["6"] = "₆",
    ["7"] = "₇",
    ["8"] = "₈",
    ["9"] = "₉",
    ["+"] = "₊",
    ["-"] = "₋",
    ["="] = "₌",
    ["("] = "₍",
    [")"] = "₎",
    a = "ₐ",
    e = "ₑ",
    o = "ₒ",
    x = "ₓ",
    h = "ₕ",
    k = "ₖ",
    l = "ₗ",
    m = "ₘ",
    n = "ₙ",
    p = "ₚ",
    s = "ₛ",
    t = "ₜ",
  },
}
--- `text` in Unicode superscript or subscript characters; nil when a character has none.
---@param text string
---@param kind 'sub'|'sup'
---@return string?
function M.script(text, kind)
  if text == "" then
    return nil
  end
  local result = {}
  for index = 1, #text do
    local mapped = scripts[kind][text:sub(index, index)]
    if not mapped then
      return nil
    end
    result[#result + 1] = mapped
  end
  return table.concat(result)
end

--- Text with comments and every tag removed.
---@param text string
---@return string
function M.strip(text)
  return (text:gsub("<!%-%-.-%-%->", ""):gsub("</?[%a][^<>]*>", ""))
end

--- True for a line made only of hidden tags (`<p>`, `</div>`, `<picture>`,
--- `<source ...>`, a comment): markup without anything to read.
---@param line string
---@return boolean
function M.only_markup(line)
  local i, seen = 1, false
  while i <= #line do
    local tag = line:sub(i, i) == "<" and M.tag(line, i)
    local comment = M.comment(line, i)
    if comment then
      i, seen = comment + 1, true
    elseif tag and not M.styles[tag.name] and tag.name ~= "br" and tag.name ~= "img" and tag.name ~= "li" then
      i, seen = tag.finish + 1, true
    elseif line:sub(i, i):match("%s") then
      i = i + 1
    else
      return false
    end
  end
  return seen
end

-- A one-line aligned paragraph is a paragraph block that carries `align`;
-- a comment is a block of type "html_comment".
---@class MdReadableBlockPlain
---@field align? MdReadableHtmlAlign
---@class MdReadableBlockHtml : MdReadableBlockBase
---@field type 'html_block'
---@field tag string
---@field align? MdReadableHtmlAlign
---@field level? integer Heading level for <h1>..<h6>
---@field body_start integer
---@field body_end integer Exclusive

-- <table> as a table block. Each cell must sit on one source line so that the
-- cursor, copying and the cell float keep pointing at real source text.
---@param lines string[]
---@param row integer
---@param limit integer
---@return MdReadableBlock?
local function html_table(lines, row, limit)
  local finish
  for index = row, limit - 1 do
    local lower = lines[index + 1]:lower()
    if index > row and lower:find("<table[%s>]") then
      return nil
    end
    if lower:find("</table>", 1, true) then
      finish = index
      break
    end
  end
  if not finish then
    return nil
  end
  local rows, current, header = {}, nil, false
  local index = row
  while index <= finish do
    local line = lines[index + 1]
    local position = 1
    while true do
      local a, b, slash, name = line:find("<(/?)([%a][%w]*)[^<>]*>", position)
      if not a then
        break
      end
      name, position = name:lower(), b + 1
      if name == "tr" and slash == "" then
        current = { source_row = index, cells = {} }
        rows[#rows + 1] = current
      elseif (name == "td" or name == "th") and slash == "" then
        if not current then
          current = { source_row = index, cells = {} }
          rows[#rows + 1] = current
        end
        header = header or (name == "th" and #rows == 1)
        local close = line:lower():find("</t[dh]%s*>", b + 1)
        local cell_row, first, last = index, b + 1, close and close - 1
        if not close then
          -- <td> / one line of content / </td>
          if line:sub(b + 1):match("%S") then
            return nil
          end
          local content = index + 1
          while content < finish and not lines[content + 1]:match("%S") do
            content = content + 1
          end
          local after = content + 1
          while after < finish and not lines[after + 1]:match("%S") do
            after = after + 1
          end
          if
            content >= finish
            or lines[content + 1]:find("<", 1, true) and lines[content + 1]:lower():find("<t[rdh][%s>]")
          then
            return nil
          end
          if not lines[after + 1]:lower():match("^%s*</t[dh]%s*>") then
            return nil
          end
          cell_row, first, last = content, 1, #lines[content + 1]
          index, line, position = after, lines[after + 1], 1
        end
        local source = lines[cell_row + 1]
        local raw = source:sub(first, last)
        local leading = #(raw:match("^%s*") or "")
        local text = raw:match("^%s*(.-)%s*$")
        current.cells[#current.cells + 1] =
          { text = text, start_col = first - 1 + leading, end_col = first - 1 + leading + #text, source_row = cell_row }
        if close then
          position = close
        end
      end
    end
    index = index + 1
  end
  local columns = 0
  for _, item in ipairs(rows) do
    columns = math.max(columns, #item.cells)
  end
  if columns == 0 then
    return nil
  end
  local alignments = {}
  for column = 1, columns do
    alignments[column] = "left"
  end
  for _, item in ipairs(rows) do
    while #item.cells < columns do
      local length = #lines[item.source_row + 1]
      item.cells[#item.cells + 1] = { text = "", start_col = length, end_col = length, source_row = item.source_row }
    end
  end
  return {
    type = "html_table",
    start_row = row,
    end_row = finish + 1,
    rows = rows,
    alignments = alignments,
    prefix = "",
    header = header,
  }
end

--- Block-level HTML starting at `row`; nil means "not mine".
---@param lines string[]
---@param row integer 0-based
---@param limit? integer Exclusive end row
---@return MdReadableBlock?
function M.block(lines, row, limit)
  local line = lines[row + 1]
  limit = math.min(limit or #lines, #lines)
  local indent = line:match("^ ? ? ?<") and #line:match("^ *") or nil
  if not indent then
    return nil
  end
  if line:sub(indent + 1, indent + 4) == "<!--" then
    -- A comment is not part of the reading text. The blank line after it goes
    -- with it, so a hidden comment does not leave a double gap.
    for finish = row, limit - 1 do
      local _, close = lines[finish + 1]:find("-->", finish == row and indent + 5 or 1, true)
      if close then
        if lines[finish + 1]:sub(close + 1):match("%S") then
          return nil
        end
        local last = finish + 1
        if row == 0 or not lines[row]:match("%S") then
          while last < limit and not lines[last + 1]:match("%S") do
            last = last + 1
          end
        end
        return { type = "html_comment", start_row = row, end_row = last }
      end
    end
    return nil
  end
  local name, attrs, rest = line:match("^ *<([%a][%w]*)([^<>]*)>(.*)$")
  if not name or not (attrs == "" or attrs:match("^[%s/]")) then
    return nil
  end
  name = name:lower()
  if name == "hr" and not rest:match("%S") then
    return { type = "rule", start_row = row, end_row = row + 1 }
  elseif name == "br" and not rest:match("%S") then
    return { type = "blank", start_row = row, end_row = row + 1 }
  elseif name == "table" then
    return html_table(lines, row, limit)
  end
  local level = tonumber(name:match("^h([1-6])$"))
  local align = M.align(name, attrs)
  if not level and not (align and (name == "p" or name == "div" or name == "center")) then
    return nil
  end
  local closing = "</" .. name .. "%s*>"
  local inner, tail = rest:lower():find(closing)
  if inner then
    if rest:sub(tail + 1):match("%S") then
      return nil
    end
    local content = rest:sub(1, inner - 1)
    if level then
      local text = content:match("^%s*(.-)%s*$")
      return {
        type = "heading",
        level = level,
        text = text,
        title = M.strip(text):match("^%s*(.-)%s*$"),
        text_col = #line - #rest + #content:match("^%s*"),
        start_row = row,
        end_row = row + 1,
        align = align,
      }
    end
    return { type = "paragraph", start_row = row, end_row = row + 1, align = align }
  elseif rest:match("%S") then
    return nil
  end
  -- <div align="center"> ... </div> around other blocks.
  local depth = 1
  for finish = row + 1, limit - 1 do
    local lower = lines[finish + 1]:lower()
    for _ in lower:gmatch("<" .. name .. "[%s>]") do
      depth = depth + 1
    end
    for _ in lower:gmatch(closing) do
      depth = depth - 1
    end
    if depth <= 0 then
      if not lower:match("^%s*" .. closing .. "%s*$") then
        return nil
      end
      -- Blank lines next to the tags only separate HTML from Markdown.
      local body_start, body_end = row + 1, finish
      while body_start < body_end and not lines[body_start + 1]:match("%S") do
        body_start = body_start + 1
      end
      while body_end > body_start and not lines[body_end]:match("%S") do
        body_end = body_end - 1
      end
      return {
        type = "html_block",
        tag = name,
        align = align,
        level = level,
        start_row = row,
        end_row = finish + 1,
        body_start = body_start,
        body_end = body_end,
      }
    end
  end
end
return M
