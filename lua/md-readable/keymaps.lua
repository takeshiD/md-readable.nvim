-- Buffer-local keymaps of reading buffers. A spec is an action name, a
-- function, false, or { action_or_function, mode = ..., desc = ..., <map opts> }.
local M = {}
---@class MdReadableKeymapEntry
---@field [1]? string|function Action name or callback
---@field callback? string|function Overrides [1]
---@field mode? string|string[] Defaults to "n"
---@field desc? string
---@alias MdReadableKeymapSpec string|function|false|MdReadableKeymapEntry
---@class MdReadableKeymap
---@field lhs string
---@field mode string|string[]
---@field callback function
---@field desc string
---@field action? string Normalized action name when given by name
---@field opts table<string, any> Remaining vim.keymap.set options
---@class MdReadableKeymapItem
---@field lhs string
---@field mode string Comma-separated modes
---@field desc string
---@type table<string, MdReadableKeymapSpec>
M.defaults = {
  ["q"] = "actions.close",
  ["<CR>"] = "actions.open",
  ["g?"] = "actions.show_help",
  ["gs"] = "actions.source",
  ["]]"] = "actions.heading_next",
  ["[["] = "actions.heading_prev",
  ["]p"] = "actions.next_page",
  ["[p"] = "actions.prev_page",
  ["gn"] = "actions.toggle_nav",
  ["gO"] = "actions.outline",
  ["gl"] = "actions.links",
  ["g/"] = "actions.search",
  ["gz"] = { "actions.toggle_focus", mode = { "n", "x" } },
  ["go"] = "actions.toggle_minimap",
  ["za"] = "actions.expand",
}
local reserved = { mode = true, desc = true, callback = true, buffer = true }

-- Returns { lhs, mode, callback, desc, opts } or nil plus an error message.
---@param lhs string
---@param spec MdReadableKeymapSpec
---@return MdReadableKeymap? map
---@return string? err
function M.resolve(lhs, spec)
  if spec == false then
    return nil
  end
  local entry = type(spec) == "table" and spec or { spec }
  local target = entry.callback or entry[1]
  local action, name, desc
  if type(target) == "string" then
    action, name = require("md-readable.actions").get(target)
    if not action then
      return nil, string.format("keymaps[%q]: unknown action %q", lhs, target)
    end
    target, desc = action.callback, action.desc
  end
  if type(target) ~= "function" then
    return nil, string.format("keymaps[%q]: expected an action name, a function or false", lhs)
  end
  local opts = {}
  for key, value in pairs(entry) do
    if type(key) == "string" and not reserved[key] then
      opts[key] = value
    end
  end
  return {
    lhs = lhs,
    mode = entry.mode or "n",
    callback = target,
    desc = entry.desc or desc or "md-readable",
    action = name,
    opts = opts,
  }
end

-- Combines defaults with the user's table. false/nil disables a key.
---@param user? boolean|table<string, MdReadableKeymapSpec>
---@param use_defaults? boolean
---@return table<string, MdReadableKeymapSpec>
function M.merge(user, use_defaults)
  local result = {}
  if user == false then
    return result
  end
  if use_defaults ~= false then
    for lhs, spec in pairs(M.defaults) do
      result[lhs] = vim.deepcopy(spec --[[@as table]])
    end
  end
  if type(user) == "table" then
    for lhs, spec in pairs(user) do
      result[lhs] = spec
    end
  end
  for lhs, spec in pairs(result) do
    local resolved, err = M.resolve(lhs, spec)
    if not resolved and err then
      error(err, 0)
    end
    if not resolved then
      result[lhs] = nil
    end
  end
  return result
end

---@param buf integer
---@param keymaps? table<string, MdReadableKeymapSpec>
function M.attach(buf, keymaps)
  for lhs, spec in pairs(keymaps or {}) do
    local map = M.resolve(lhs, spec)
    if map then
      local opts = vim.tbl_extend("force", { silent = true }, map.opts, { buffer = buf, desc = map.desc })
      vim.keymap.set(map.mode, lhs, map.callback, opts)
    end
  end
end

---@param keymaps? table<string, MdReadableKeymapSpec>
---@return MdReadableKeymapItem[]
function M.list(keymaps)
  local items = {}
  for lhs, spec in pairs(keymaps or {}) do
    local map = M.resolve(lhs, spec)
    if map then
      local mode = type(map.mode) == "table" and table.concat(map.mode --[[@as string[] ]], ",") or map.mode
      items[#items + 1] = { lhs = lhs, mode = mode, desc = map.desc }
    end
  end
  for _, item in ipairs({
    { lhs = "y / Y", mode = "n,x", desc = "Copy Markdown source" },
    { lhs = "/ ? n N", mode = "n", desc = "Search displayed text" },
    { lhs = "<C-o> / <C-i>", mode = "n", desc = "Source jumplist" },
  }) do
    items[#items + 1] = item
  end
  table.sort(items, function(a, b)
    return a.desc:lower() < b.desc:lower()
  end)
  return items
end

---@return integer win
---@return integer buf
function M.help()
  return require("md-readable.ui.help").open()
end
return M
