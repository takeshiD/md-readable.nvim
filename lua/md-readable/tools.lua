-- Everything outside Neovim that md-readable can use. Nothing here is
-- required: each entry names what it adds and what is shown without it.
-- Health and the image converter read this one list.
local M = {}
---@class MdReadableOptionalTool
---@field id string
---@field names string[] Executables (or Lua modules) in order of preference
---@field purpose string
---@field without string What the reader shows when none is installed

---@type MdReadableOptionalTool[]
M.commands = {
  {
    id = "raster",
    names = { "magick", "convert", "ffmpeg" },
    purpose = "JPEG, WebP, GIF, AVIF and BMP images (PNG needs no tool)",
    without = "the image's alt text",
  },
  {
    id = "svg",
    names = { "rsvg-convert", "magick", "convert", "ffmpeg" },
    purpose = "SVG images",
    without = "the image's alt text",
  },
  { id = "curl", names = { "curl" }, purpose = "web images (images.remote)", without = "the image's alt text" },
  { id = "mmdc", names = { "mmdc" }, purpose = "Mermaid diagrams as images", without = "the diagram's code" },
  { id = "termaid", names = { "termaid" }, purpose = "Mermaid diagrams as text", without = "the diagram's code" },
  { id = "git", names = { "git" }, purpose = "Git signs beside the text (git.enable)", without = "no signs" },
}
---@type MdReadableOptionalTool[]
M.plugins = {
  {
    id = "icons",
    names = { "mini.icons", "nvim-web-devicons" },
    purpose = "code block language icons and Nerd Font alert icons",
    without = "no language icon and Unicode alert symbols",
  },
  { id = "telescope", names = { "telescope" }, purpose = "the Telescope pickers", without = "the built-in panels" },
  { id = "snacks", names = { "snacks" }, purpose = "the Snacks pickers", without = "the built-in panels" },
}

---@param id string
---@return MdReadableOptionalTool
local function entry(id)
  for _, tool in ipairs(M.commands) do
    if tool.id == id then
      return tool
    end
  end
  error("unknown optional tool: " .. id)
end

-- First installed executable of an entry.
---@param id string
---@return string? name
function M.executable(id)
  for _, name in ipairs(entry(id).names) do
    if vim.fn.executable(name) == 1 then
      return name
    end
  end
end

-- First installed Lua module of a plugin entry. Looks the module up on the
-- runtime path without loading it.
---@param tool MdReadableOptionalTool
---@return string? name
function M.plugin(tool)
  for _, name in ipairs(tool.names) do
    local path = name:gsub("%.", "/")
    if
      package.loaded[name]
      or #vim.api.nvim_get_runtime_file("lua/" .. path .. ".lua", false) > 0
      or #vim.api.nvim_get_runtime_file("lua/" .. path .. "/init.lua", false) > 0
    then
      return name
    end
  end
end

return M
