-- Heading decoration (the `headings` option): a marker before the text, a rule
-- below it, alignment and colors, each per level h1 .. h6.
local M = {}
---@class MdReadableHeadingStyle
---@field prefix string Marker shown before the heading text ("" for none)
---@field rule string|false Characters repeated below the heading; false for none
---@field rule_width "body"|"text" Rule as wide as the body, or as the heading text
---@field align "left"|"center"
---@field hl? string|vim.api.keyset.highlight Group name to follow, or attributes merged over the theme's heading color
---@class MdReadableUserHeadingStyle
---@field prefix? string
---@field rule? string|false
---@field rule_width? "body"|"text"
---@field align? "left"|"center"
---@field hl? string|vim.api.keyset.highlight
---@alias MdReadableHeadingKey "h1"|"h2"|"h3"|"h4"|"h5"|"h6"

---@param level integer
---@return string
function M.group(level)
  return "MdReadableHeading" .. level
end

-- Style of one level; render options without `headings` use the defaults.
---@param opts? MdReadableRenderOptions
---@param level integer 1-6
---@return MdReadableHeadingStyle
function M.style(opts, level)
  local key = "h" .. level
  local defaults = require("md-readable.config").defaults.headings[key]
  local given = ((opts or {}).headings or {})[key]
  return given and vim.tbl_extend("keep", given, defaults) or defaults
end

-- Left padding that centers `text_width` cells in `width` cells.
---@param style MdReadableHeadingStyle
---@param text_width integer
---@param width integer
---@return integer
function M.padding(style, text_width, width)
  return style.align == "center" and math.max(0, math.floor((width - text_width) / 2)) or 0
end

-- The rule row below a heading whose text was emitted from `first_row` on.
-- It is decoration: it has no source columns.
---@param block MdReadableBlockHeading
---@param ctx MdReadableRenderContext
---@param width integer Body width
---@param first_row integer First display row of the heading text (0-based)
function M.rule(block, ctx, width, first_row)
  local style = M.style(ctx.opts, block.level)
  if not style.rule or style.rule == "" or ctx.opts.heading_rules == false then
    return
  end
  local cells, lead = width, 0
  if style.rule_width == "text" then
    cells, lead = 0, width
    for row = first_row + 1, #ctx.result.lines do
      local line = ctx.result.lines[row]
      local indent = #line:match("^ *")
      cells = math.max(cells, vim.fn.strdisplaywidth((line:sub(indent + 1):gsub("%s+$", ""))))
      lead = math.min(lead, indent)
    end
    cells = math.max(1, math.min(cells, width - lead))
  end
  -- Repeat the pattern to exactly `cells` cells; a wide character that would
  -- overshoot ends the rule one cell short.
  local text, used = "", 0
  local chars = vim.fn.split(style.rule, "\\zs")
  local index = 1
  while used < cells do
    local char = chars[(index - 1) % #chars + 1]
    local size = vim.fn.strdisplaywidth(char)
    if size < 1 or used + size > cells then
      break
    end
    text, used, index = text .. char, used + size, index + 1
  end
  ctx.emit(
    { { text = string.rep(" ", lead) }, { text = text, group = M.group(block.level) } },
    block.end_row - 1,
    false
  )
end

-- Highlight definitions for the levels that set `hl`. `base` returns the
-- theme's definition of a heading group, which a table `hl` is merged over.
---@param headings? table<MdReadableHeadingKey, MdReadableHeadingStyle|MdReadableUserHeadingStyle>
---@param base fun(group:string):table Highlight attributes
---@return table<string, vim.api.keyset.highlight>
function M.highlights(headings, base)
  local result = {}
  for level = 1, 6 do
    local hl = ((headings or {})["h" .. level] or {}).hl
    if type(hl) == "string" then
      result[M.group(level)] = { link = hl }
    elseif type(hl) == "table" then
      local value = vim.tbl_extend("force", base(M.group(level)), hl)
      value.link, value.default = nil, nil
      result[M.group(level)] = value
    end
  end
  return result
end

---@param headings any The `headings` option
---@return string? err
function M.validate(headings)
  if type(headings) ~= "table" then
    return "headings must be a table with h1 .. h6"
  end
  for key, style in pairs(headings) do
    local name = "headings." .. tostring(key)
    if type(key) ~= "string" or not key:match("^h[1-6]$") then
      return name .. " is not a heading level (use h1 .. h6)"
    end
    if type(style) ~= "table" then
      return name .. " must be a table"
    end
    if type(style.prefix) ~= "string" then
      return name .. ".prefix must be a string"
    end
    if style.rule ~= false and (type(style.rule) ~= "string" or vim.fn.strdisplaywidth(style.rule) < 1) then
      return name .. ".rule must be one or more characters, or false"
    end
    if style.rule_width ~= "body" and style.rule_width ~= "text" then
      return name .. '.rule_width must be "body" or "text"'
    end
    if style.align ~= "left" and style.align ~= "center" then
      return name .. '.align must be "left" or "center"'
    end
    if style.hl ~= nil and type(style.hl) ~= "string" and type(style.hl) ~= "table" then
      return name .. ".hl must be a highlight group name or a table of attributes"
    end
    for option in pairs(style) do
      if not ({ prefix = true, rule = true, rule_width = true, align = true, hl = true })[option] then
        return name .. "." .. tostring(option) .. " is not a heading option"
      end
    end
  end
end

return M
