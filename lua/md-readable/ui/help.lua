-- The key help of reading views: what you can do, grouped by intent, with the
-- keys this session really has (defaults, overrides and custom mappings).
local M = {}
local namespace = vim.api.nvim_create_namespace("md-readable-help")

---@class MdReadableHelpRow
---@field actions string[] Action names; two make a pair shown on one line
---@field text string
---@field pair? string Text when both actions of a pair are mapped
-- Vim's own keys that behave specially in a reading view have `keys`.
---@class MdReadableHelpBuiltin
---@field keys string
---@field text string
---@class MdReadableHelpGroup
---@field title string
---@field rows (MdReadableHelpRow|MdReadableHelpBuiltin)[]
---@type MdReadableHelpGroup[]
M.groups = {
  {
    title = "Move",
    rows = {
      { actions = { "heading_next", "heading_prev" }, text = "heading", pair = "Next / previous heading" },
      { actions = { "next_page", "prev_page" }, text = "page", pair = "Next / previous page" },
      { keys = "<C-o> <C-i>", text = "Back / forward after a jump" },
      { actions = { "source" }, text = "Go to this place in the source" },
    },
  },
  {
    title = "Open",
    rows = {
      { actions = { "open" }, text = "Open the link, table cell, tab or details under the cursor" },
      { actions = { "expand" }, text = "Expand or collapse shortened content" },
      { actions = { "next_tab" }, text = "Show the next tab" },
    },
  },
  {
    title = "Find",
    rows = {
      { keys = "/ ? n N", text = "Search the text on screen" },
      { actions = { "search" }, text = "Search the whole source, collapsed text included" },
      { actions = { "links" }, text = "List the links of this document" },
    },
  },
  {
    title = "Panels",
    rows = {
      { actions = { "toggle_nav" }, text = "Contents: pages of the project" },
      { actions = { "outline" }, text = "Contents with the headings of this page" },
      { actions = { "toggle_minimap" }, text = "Minimap" },
      { actions = { "focus_minimap" }, text = "Move into the minimap" },
      { actions = { "select" }, text = "Choose the project or its contents tree" },
    },
  },
  {
    title = "View",
    rows = {
      { actions = { "toggle_focus" }, text = "Focus: dim everything but the text you read" },
      { actions = { "focus_unit" }, text = "Focus on the sentence, line, paragraph or section" },
      { actions = { "refresh" }, text = "Reload and redraw" },
      { actions = { "diagnostics" }, text = "Show navigation and media problems" },
    },
  },
  {
    title = "Copy",
    rows = {
      { keys = "y Y", text = "Copy Markdown source" },
    },
  },
  {
    title = "Close",
    rows = {
      { actions = { "close" }, text = "Close the reading view" },
      { actions = { "show_help" }, text = "This help" },
    },
  },
}
local pair_words = { heading_next = "Next", heading_prev = "Previous", next_page = "Next", prev_page = "Previous" }

---@class MdReadableHelpLine
---@field kind 'group'|'key'|'blank'
---@field keys? string
---@field text string
---@field note? string Modes other than Normal

--- Help lines for a resolved keymap table (config.keymaps).
---@param keymaps? table<string, MdReadableKeymapSpec>
---@return MdReadableHelpLine[]
function M.lines(keymaps)
  local resolve = require("md-readable.keymaps").resolve
  ---@type table<string, {lhs:string, desc?:string, note?:string}[]>
  local by_action, custom = {}, {}
  local sorted = vim.tbl_keys(keymaps or {})
  table.sort(sorted)
  for _, lhs in ipairs(sorted) do
    local spec = (keymaps or {})[lhs]
    local map = resolve(lhs, spec)
    if map then
      local modes = type(map.mode) == "table" and map.mode or { map.mode }
      ---@cast modes string[]
      local note
      if #modes > 1 or modes[1] ~= "n" then
        local names = { n = "Normal", x = "Visual", v = "Visual", i = "Insert", o = "Operator" }
        local labels = {}
        for _, mode in ipairs(modes) do
          labels[#labels + 1] = names[mode] or mode
        end
        note = "in " .. table.concat(labels, " and ")
      end
      local item = { lhs = lhs, desc = type(spec) == "table" and spec.desc or nil, note = note }
      if map.action then
        by_action[map.action] = by_action[map.action] or {}
        table.insert(by_action[map.action], item)
      else
        item.desc = map.desc
        custom[#custom + 1] = item
      end
    end
  end
  ---@param items {lhs:string}[]
  ---@return string
  local function keys(items)
    return table.concat(
      vim.tbl_map(function(item)
        return item.lhs
      end, items),
      " "
    )
  end
  local result, listed = {}, {}
  ---@param title string
  ---@param rows MdReadableHelpLine[]
  local function section(title, rows)
    if #rows == 0 then
      return
    end
    if #result > 0 then
      result[#result + 1] = { kind = "blank", text = "" }
    end
    result[#result + 1] = { kind = "group", text = title }
    vim.list_extend(result, rows)
  end
  for _, group in ipairs(M.groups) do
    local rows = {}
    for _, row in ipairs(group.rows) do
      if row.keys then
        rows[#rows + 1] = { kind = "key", keys = row.keys, text = row.text }
      else
        local first, second = by_action[row.actions[1]], row.actions[2] and by_action[row.actions[2]]
        for _, name in ipairs(row.actions) do
          listed[name] = true
        end
        -- A description given in setup() replaces ours.
        local described = false
        for _, name in ipairs(row.actions) do
          for _, item in ipairs(by_action[name] or {}) do
            described = described or item.desc ~= nil
          end
        end
        if row.pair and first and second and not described then
          rows[#rows + 1] = { kind = "key", keys = keys(first) .. " " .. keys(second), text = row.pair }
        else
          for _, name in ipairs(row.actions) do
            for _, item in ipairs(by_action[name] or {}) do
              local text = item.desc or (row.pair and pair_words[name] .. " " .. row.text) or row.text
              rows[#rows + 1] = { kind = "key", keys = item.lhs, text = text, note = item.note }
            end
          end
        end
      end
    end
    section(group.title, rows)
  end
  -- Actions this table does not know and functions mapped in setup().
  local other = {}
  for name, items in pairs(by_action) do
    if not listed[name] then
      local action = require("md-readable.actions").get(name)
      for _, item in ipairs(items) do
        other[#other + 1] =
          { kind = "key", keys = item.lhs, text = item.desc or action and action.desc or name, note = item.note }
      end
    end
  end
  for _, item in ipairs(custom) do
    other[#other + 1] = { kind = "key", keys = item.lhs, text = item.desc or "", note = item.note }
  end
  table.sort(other, function(a, b)
    return a.keys < b.keys
  end)
  section("Yours", other)
  return result
end

--- Opens the help float for the current reading view.
---@return integer win
---@return integer buf
function M.open()
  local session = require("md-readable.reader.session").current()
  local items = M.lines(session and session.config.keymaps or require("md-readable.config").get().keymaps)
  local key_width = 0
  for _, item in ipairs(items) do
    if item.kind == "key" then
      key_width = math.max(key_width, vim.fn.strdisplaywidth(item.keys))
    end
  end
  local indent = 3 + key_width + 2 -- " " .. "  " .. keys .. "  "
  local lines, marks, width = {}, {}, 0
  for index, item in ipairs(items) do
    local line = ""
    if item.kind == "group" then
      line = " " .. item.text
      marks[#marks + 1] = { index - 1, 1, #line, "MdReadableHelpGroup" }
    elseif item.kind == "key" then
      local pad = string.rep(" ", key_width - vim.fn.strdisplaywidth(item.keys))
      line = "   " .. item.keys .. pad .. "  " .. item.text
      marks[#marks + 1] = { index - 1, 3, 3 + #item.keys, "MdReadableHelpKey" }
      if item.note then
        marks[#marks + 1] = { index - 1, #line, #line + 2 + #item.note, "MdReadableMuted" }
        line = line .. "  " .. item.note
      end
    end
    lines[index] = line
    width = math.max(width, vim.fn.strdisplaywidth(line) + 1)
  end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable, vim.bo[buf].bufhidden = false, "wipe"
  vim.bo[buf].filetype = "md-readable-help"
  for _, mark in ipairs(marks) do
    vim.api.nvim_buf_set_extmark(buf, namespace, mark[1], mark[2], { end_col = mark[3], hl_group = mark[4] })
  end
  -- A narrow editor wraps descriptions under themselves, not under the keys.
  width = math.max(20, math.min(width, vim.o.columns - 4))
  local needed = 0
  for _, line in ipairs(lines) do
    local cells = vim.fn.strdisplaywidth(line)
    needed = needed + 1 + (cells > width and math.ceil((cells - width) / math.max(1, width - indent)) or 0)
  end
  local height = math.max(1, math.min(needed, vim.o.lines - 4))
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    row = math.max(0, math.floor((vim.o.lines - height) / 2) - 1),
    col = math.max(0, math.floor((vim.o.columns - width) / 2)),
    width = width,
    height = height,
    border = "rounded",
    style = "minimal",
    title = " Reading keys ",
    title_pos = "center",
    footer = needed > height and " j/k scroll · q close " or " q close ",
    footer_pos = "center",
  })
  vim.wo[win].wrap, vim.wo[win].linebreak, vim.wo[win].breakindent = true, true, true
  vim.wo[win].breakindentopt = "shift:" .. (indent - 3)
  vim.wo[win].cursorline = false
  require("md-readable.ui.status").label(win, "Reading keys")
  for _, key in ipairs({ "q", "<Esc>", "g?" }) do
    vim.keymap.set("n", key, function()
      if vim.api.nvim_win_is_valid(win) then
        vim.api.nvim_win_close(win, true)
      end
    end, { buffer = buf, nowait = true })
  end
  return win, buf
end
return M
