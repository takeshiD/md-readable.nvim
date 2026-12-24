-- Paragraph search semantics adapted from limelight.vim:
-- Copyright (c) 2015 Junegunn Choi. MIT License.
-- Permission is hereby granted, free of charge, to any person obtaining a copy
-- of this software and associated documentation files (the "Software"), to deal
-- in the Software without restriction, including without limitation the rights
-- to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
-- copies of the Software, and to permit persons to whom the Software is
-- furnished to do so, subject to the following conditions:
-- The above copyright notice and this permission notice shall be included in
-- all copies or substantial portions of the Software.
-- THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
-- IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
-- FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
-- AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
-- LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
-- OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
-- THE SOFTWARE.
local M = {}
---@class MdReadableFocusRange
---@field start_row integer 0-based display row
---@field end_row integer Exclusive
---@alias MdReadableFocusUnit "sentence"|"line"|"paragraph"|"section"
-- What stays bright. Lines before `first` and after `last` are dimmed (0: no
-- limit on that side); a sentence also dims its first line before byte
-- `start_col` and its last line after byte `end_col` (both 1-based).
---@class MdReadableFocusRegion
---@field first integer
---@field last integer
---@field start_col? integer
---@field end_col? integer
---@class MdReadableFocusState
---@field win integer
---@field range? MdReadableFocusRange Fixed range; nil follows the cursor paragraph
---@field matches integer[] matchadd() ids
---@field group? integer Autocommand group
---@type table<MdReadableSession, MdReadableFocusState>
local states = setmetatable({}, { __mode = "k" })

---@param state MdReadableFocusState
local function clear(state)
  if vim.api.nvim_win_is_valid(state.win) then
    for _, id in ipairs(state.matches or {}) do
      pcall(vim.fn.matchdelete, id, state.win)
    end
  end
  state.matches = {}
end

-- Returns inclusive one-based boundaries, as Limelight does. Zero means the
-- search reached the file boundary. Search restores both cursor and viewport.
---@param win integer
---@param opts? MdReadableConfigFocus|MdReadableUserConfigFocus
---@return integer[] bounds {first, last}
function M.bounds(win, opts)
  opts = opts or {}
  return vim.api.nvim_win_call(win, function()
    local view, position = vim.fn.winsaveview(), vim.fn.getcurpos()
    local span = math.max(0, (opts.span or 0) - (vim.fn.getline("."):match("^%s*$") and 1 or 0))
    local first, last = 0, 0
    local ok, err = pcall(function()
      for i = 0, span do
        first = vim.fn.searchpos(opts.bop or "^\\s*$\\n\\zs", i == 0 and "cbW" or "bW")[1]
      end
      vim.fn.setpos(".", position)
      for _ = 0, span do
        last = vim.fn.searchpos(opts.eop or "^\\s*$", "W")[1]
      end
    end)
    vim.fn.winrestview(view)
    if not ok then
      error(err)
    end
    return { first, last }
  end)
end

-- Units from the smallest to the largest; :MdReadable focus cycle follows this order.
---@type MdReadableFocusUnit[]
M.units = { "sentence", "line", "paragraph", "section" }

---@param session MdReadableSession
---@return MdReadableFocusUnit
function M.unit(session)
  return session.focus_unit or ((session.config or {}).focus or {}).unit or "paragraph"
end

-- Closing quotes and brackets that still belong to the sentence they end.
local closers = { ['"'] = true, ["'"] = true, [")"] = true, ["]"] = true }
for _, char in ipairs({ "”", "’", "」", "』", "）", "】", "〕", "》" }) do
  closers[char] = true
end
local full_stops = {}
for _, char in ipairs({ "。", "！", "？", "．" }) do
  full_stops[char] = true
end

-- Sentences of buffer lines [first, last] (1-based, inclusive), in order. A
-- sentence ends at . ! ? followed by a space and anything but a lower-case
-- letter ("e.g. this" goes on), or at a full-width stop; closing quotes and
-- brackets stay with it. Positions are 1-based lines and byte columns.
---@param lines string[] Buffer lines `first` .. `last`
---@param first integer
---@return {[1]:integer, [2]:integer, [3]:integer, [4]:integer}[] sentences {line, col, end_line, end_col}
function M.sentences(lines, first)
  -- Flatten to characters; a line end counts as one space.
  local chars = {}
  for index, line in ipairs(lines) do
    local col = 1
    for char in line:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
      chars[#chars + 1] = { char, first + index - 1, col, col + #char - 1 }
      col = col + #char
    end
    chars[#chars + 1] = { " ", first + index - 1, col, col, true }
  end
  local result, start, i = {}, nil, 1
  local function close(last)
    if start then
      result[#result + 1] = { chars[start][2], chars[start][3], chars[last][2], chars[last][4] }
    end
    start = nil
  end
  local last_text
  while i <= #chars do
    local char = chars[i][1]
    if not char:match("^%s$") then
      start, last_text = start or i, i
      local stop = full_stops[char]
      if char == "." or char == "!" or char == "?" or stop then
        local j = i
        while chars[j + 1] and (closers[chars[j + 1][1]] or chars[j + 1][1]:match("^[.!?]$")) do
          j = j + 1
        end
        local k = j + 1
        while chars[k] and chars[k][1]:match("^%s$") do
          k = k + 1
        end
        local following = chars[k] and chars[k][1]
        if stop or not following or (k > j + 1 and not following:match("^%l$")) then
          last_text = j
          close(j)
        end
        i = j
      end
    end
    i = i + 1
  end
  if start and last_text then
    close(last_text)
  end
  return result
end

-- The region of the session's unit around the cursor.
---@param session MdReadableSession
---@param win integer
---@param opts MdReadableConfigFocus|MdReadableUserConfigFocus
---@return MdReadableFocusRegion
function M.region(session, win, opts)
  local unit = M.unit(session)
  local buf = vim.api.nvim_win_get_buf(win)
  local cursor = vim.api.nvim_win_get_cursor(win)
  local row, total = cursor[1], vim.api.nvim_buf_line_count(buf)
  local rendered, document, map = session.rendered or {}, session.document, session.map
  if unit == "section" and document and map and document.headings then
    local source_row = map:to_source(row - 1, cursor[2])
    local current
    for _, heading in ipairs(document.headings) do
      if heading.range.start.row > source_row then
        break
      end
      current = heading
    end
    if not current then
      -- Text above the first heading reads as a section of its own.
      local following = document.headings[1]
      return { first = 0, last = following and map:to_display(following.range.start.row, 0) or 0 }
    end
    local finish = current.sectionRange["end"].row
    return {
      first = map:to_display(current.range.start.row, 0) + 1,
      last = finish < #document.lines and map:to_display(finish, 0) or 0,
    }
  end
  if unit == "line" then
    local span = math.max(0, opts.span or 0)
    return { first = row - span, last = row + span <= total and row + span or 0 }
  end
  local bounds = M.bounds(win, unit == "sentence" and vim.tbl_extend("force", opts, { span = 0 }) or opts)
  if unit ~= "sentence" then
    return { first = bounds[1], last = bounds[2] }
  end
  -- Rows without prose (code panels, tables, blank rows) focus as a line.
  local text = vim.api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or ""
  local structural = text:match("^%s*$") ~= nil
  for _, block in ipairs(rendered.code_blocks or {}) do
    structural = structural or (row - 1 >= block.row and row - 1 < block.end_row)
  end
  for _, cell in ipairs(rendered.cells or {}) do
    structural = structural or cell.row == row - 1
  end
  if structural then
    return { first = row, last = row }
  end
  -- Within the paragraph, a list item, quote row or heading is its own text:
  -- a display row that starts another source row of such a block starts anew.
  local types = {}
  for _, block in ipairs(document and document.blocks or {}) do
    for source = block.start_row, block.end_row - 1 do
      types[source] = block.type
    end
  end
  local row_map = rendered.row_map or {}
  ---@param line integer 1-based display line
  ---@return boolean
  local function starts(line)
    local source, above = row_map[line], row_map[line - 1]
    return source ~= nil and source ~= above and types[source] ~= nil and types[source] ~= "paragraph"
  end
  local first = math.max(1, bounds[1])
  local last = bounds[2] > 0 and bounds[2] - 1 or total
  local top, bottom = row, row
  while top > first and not starts(top) do
    top = top - 1
  end
  while bottom < last and not starts(bottom + 1) do
    bottom = bottom + 1
  end
  local sentences = M.sentences(vim.api.nvim_buf_get_lines(buf, top - 1, bottom, false), top)
  local col = cursor[2] + 1
  local found = sentences[#sentences]
  for _, sentence in ipairs(sentences) do
    if sentence[3] > row or (sentence[3] == row and sentence[4] >= col) then
      found = sentence
      break
    end
  end
  if not found then
    return { first = row, last = row }
  end
  return { first = found[1], last = found[3], start_col = found[2], end_col = found[4] }
end

---@param win integer
---@param opts MdReadableConfigFocus|MdReadableUserConfigFocus
---@return string color "#rrggbb"
local function color(win, opts)
  if opts.color then
    return opts.color
  end
  local ns = vim.api.nvim_get_hl_ns and vim.api.nvim_get_hl_ns({ winid = win }) or 0
  local normal = vim.api.nvim_get_hl(math.max(ns, 0), { name = "Normal", link = false })
  local fallback = vim.api.nvim_get_hl(0, { name = "Normal", link = false })
  local light = vim.o.background == "light"
  local fg, bg =
    normal.fg or fallback.fg or (light and 0x303030 or 0xd0d0d0),
    normal.bg or fallback.bg or (light and 0xffffff or 0x101010)
  local coefficient = math.max(0, math.min(1, opts.coefficient or 0.5))
  local result = 0
  for _, shift in ipairs({ 16, 8, 0 }) do
    local f, b = bit.band(bit.rshift(fg, shift), 255), bit.band(bit.rshift(bg, shift), 255)
    result = result + math.floor(f * (1 - coefficient) + b * coefficient) * 2 ^ shift
  end
  return string.format("#%06x", result)
end

---@param session MdReadableSession
function M.update(session)
  local state = states[session]
  if not state then
    return
  end
  if session.closed or not vim.api.nvim_win_is_valid(session.read_win) then
    M.close(session)
    return
  end
  if state.win ~= session.read_win then
    clear(state)
    state.win = session.read_win
  end
  local opts = (session.config or {}).focus or {}
  ---@type MdReadableFocusRegion
  local region = state.range and { first = state.range.start_row + 1, last = state.range.end_row }
    or M.region(session, state.win, opts)
  clear(state)
  local group = "MdReadableFocusDim" .. state.win
  vim.api.nvim_set_hl(0, group, { fg = color(state.win, opts), ctermfg = opts.cterm_color or 8 })
  local patterns = { "\\%<" .. region.first .. "l" }
  if region.last > 0 then
    patterns[#patterns + 1] = "\\%>" .. region.last .. "l"
  end
  if region.start_col and region.start_col > 1 then
    patterns[#patterns + 1] = "\\%" .. region.first .. "l\\%<" .. region.start_col .. "c"
  end
  if region.end_col then
    patterns[#patterns + 1] = "\\%" .. region.last .. "l\\%>" .. region.end_col .. "c"
  end
  vim.api.nvim_win_call(state.win, function()
    for _, pattern in ipairs(patterns) do
      state.matches[#state.matches + 1] = vim.fn.matchadd(group, pattern, opts.priority or 10)
    end
  end)
end

-- Changes the unit of this session; "cycle" moves to the next larger one.
---@param session MdReadableSession
---@param unit MdReadableFocusUnit|"cycle"
---@return MdReadableFocusUnit unit
function M.set_unit(session, unit)
  if unit == "cycle" then
    local current = M.unit(session)
    for index, name in ipairs(M.units) do
      if name == current then
        unit = M.units[index % #M.units + 1]
      end
    end
  end
  ---@cast unit MdReadableFocusUnit
  session.focus_unit = unit
  M.update(session)
  return unit
end

---@param session MdReadableSession
---@param enabled? boolean nil toggles
---@param range? MdReadableFocusRange
---@return boolean enabled
function M.set(session, enabled, range)
  if enabled == nil then
    enabled = states[session] == nil
  end
  if not enabled then
    M.close(session)
    return false
  end
  M.close(session)
  local state = { win = session.read_win, range = range and vim.deepcopy(range), matches = {} }
  states[session] = state
  state.group = vim.api.nvim_create_augroup("MdReadableFocus" .. session.id, { clear = true })
  vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI", "TextChanged" }, {
    group = state.group,
    buffer = session.read_buf,
    callback = function()
      M.update(session)
    end,
  })
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = state.group,
    callback = function()
      vim.schedule(function()
        M.update(session)
      end)
    end,
  })
  vim.api.nvim_create_autocmd("User", {
    group = state.group,
    pattern = "MdReadableThemeChanged",
    callback = function()
      M.update(session)
    end,
  })
  vim.api.nvim_create_autocmd("WinClosed", {
    group = state.group,
    pattern = tostring(state.win),
    callback = function()
      M.close(session)
    end,
  })
  M.update(session)
  return true
end

---@param session MdReadableSession
function M.close(session)
  local state = states[session]
  if not state then
    return
  end
  states[session] = nil
  clear(state)
  if state.group then
    pcall(vim.api.nvim_del_augroup_by_id, state.group)
  end
end

return M
