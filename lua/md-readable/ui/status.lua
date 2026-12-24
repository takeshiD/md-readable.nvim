-- The status line of reading windows and their panels: where you are and how
-- to get help, instead of a scratch buffer name.
local M = {}
---@param text string
---@return string
local function escape(text)
  return (text:gsub("%%", "%%%%"):gsub("[\r\n]", " "))
end

--- Title of the section holding the cursor of the reading window.
---@param session MdReadableSession
---@return string?
function M.heading(session)
  local document, map = session.document, session.map
  if not document or not map or not vim.api.nvim_win_is_valid(session.read_win) then
    return nil
  end
  local cursor = vim.api.nvim_win_get_cursor(session.read_win)
  local ok, row = pcall(map.to_source, map, cursor[1] - 1, cursor[2])
  if not ok or not row then
    return nil
  end
  local title
  for _, heading in ipairs(document.headings or {}) do
    if heading.start_row > row then
      break
    end
    title = heading.title
  end
  return title
end

--- Key that runs `action` in this session's reading buffer.
---@param session MdReadableSession
---@param action string
---@return string?
function M.key(session, action)
  local found
  for lhs, spec in pairs(session.config.keymaps or {}) do
    local map = require("md-readable.keymaps").resolve(lhs, spec)
    if map and map.action == action and (not found or lhs < found) then
      found = lhs
    end
  end
  return found
end

--- 'statusline' text of a reading window: file › section, then state and help.
---@param win? integer Defaults to the window being drawn
---@return string
function M.reader(win)
  win = win or vim.g.statusline_winid or vim.api.nvim_get_current_win()
  local session
  for _, candidate in pairs(require("md-readable.reader.session").sessions) do
    if candidate.read_win == win and not candidate.closed then
      session = candidate
    end
  end
  if not session or not vim.api.nvim_buf_is_valid(session.source_buf) then
    return ""
  end
  local name = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(session.source_buf), ":t")
  local left = " " .. escape(name ~= "" and name or "[No Name]")
  if vim.bo[session.source_buf].modified then
    left = left .. " [+]"
  end
  local heading = M.heading(session)
  if heading and heading ~= "" then
    left = left .. " %<› " .. escape(heading)
  end
  local right = {}
  if session.focus_enabled then
    local unit = rawget(require("md-readable.reader.focus"), "unit")
    local value = type(unit) == "function" and unit(session) or nil
    right[#right + 1] = value and value ~= "paragraph" and "Focus: " .. value or "Focus"
  end
  right[#right + 1] = "%p%%"
  local help = M.key(session, "show_help")
  if help then
    right[#right + 1] = escape(help) .. " keys"
  end
  return left .. " %=" .. table.concat(right, " · ") .. " "
end

--- Names the reading buffer after its source ("md-readable://guide.md"), so
--- status lines, tab lines and :ls say what is being read.
---@param session MdReadableSession
function M.name(session)
  if not vim.api.nvim_buf_is_valid(session.read_buf) or not vim.api.nvim_buf_is_valid(session.source_buf) then
    return
  end
  local tail = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(session.source_buf), ":t")
  local name = "md-readable://" .. (tail ~= "" and tail or tostring(session.id))
  local current = vim.api.nvim_buf_get_name(session.read_buf)
  if current == name or current == name .. "#" .. session.id then
    return
  end
  local taken = vim.fn.bufnr("^" .. vim.fn.escape(name, "\\*?[]{},~$^.") .. "$")
  if taken ~= -1 and taken ~= session.read_buf then
    name = name .. "#" .. session.id
  end
  pcall(vim.api.nvim_buf_set_name, session.read_buf, name)
end

--- Shows the reading status line in `win` (window-local to the reading buffer).
---@param win integer
function M.attach(win)
  vim.wo[win][0].statusline = "%{%v:lua.require'md-readable.ui.status'.reader()%}"
end

--- Names a panel in its status line.
---@param win integer
---@param text string
function M.label(win, text)
  vim.wo[win].statusline = " " .. escape(text)
end
return M
