-- Which files the reader reads, and how. A format decides the parsing:
--   "markdown"  Markdown (also R Markdown and Quarto)
--   "mdx"       Markdown without its import/export lines and JSX comments
--   "text"      Plain text: lines are kept as written and nothing is markup
local M = {}
---@alias MdReadableFormat "markdown"|"mdx"|"text"

-- Neovim filetypes of buffers whose name has no known extension.
---@type table<string, MdReadableFormat>
local by_filetype = {
  markdown = "markdown",
  ["markdown.mdx"] = "mdx",
  mdx = "mdx",
  rmd = "markdown",
  quarto = "markdown",
  text = "text",
}
M.formats = { markdown = true, mdx = true, text = true }

---@param path? string
---@return string? extension Lower-case, without the dot
local function extension(path)
  local name = type(path) == "string" and vim.fs.basename((path:gsub("[?#].*$", ""))) or ""
  local found = name:match("^.+%.([%w_-]+)$")
  return found and found:lower() or nil
end

-- Format of a path by its extension (the `filetypes` option).
---@param path? string
---@return MdReadableFormat?
function M.of_path(path)
  local found = extension(path)
  local format = found and require("md-readable.config").options.filetypes[found]
  return format or nil
end

-- Format of a buffer: its file extension, else its Neovim filetype.
---@param buf integer
---@return MdReadableFormat?
function M.of_buffer(buf)
  if not vim.api.nvim_buf_is_valid(buf) then
    return nil
  end
  local path = vim.api.nvim_buf_get_name(buf)
  -- An extension the user turned off (`mdx = false`) is not read by filetype either.
  if extension(path) and require("md-readable.config").options.filetypes[extension(path)] == false then
    return nil
  end
  return M.of_path(path) or by_filetype[vim.bo[buf].filetype]
end

-- True when a link to `path` opens in the reader rather than as a file.
---@param path? string
---@return boolean
function M.is_document(path)
  return M.of_path(path) ~= nil
end

---@param filetypes any The `filetypes` option
---@return string? err
function M.validate(filetypes)
  if type(filetypes) ~= "table" then
    return "filetypes must be a table of extension = format"
  end
  for key, format in pairs(filetypes) do
    if type(key) ~= "string" or key ~= key:lower() or key:find("[^%w_-]") then
      return "filetypes: " .. tostring(key) .. " must be a lower-case extension without the dot"
    end
    if format ~= false and not M.formats[format] then
      return "filetypes." .. key .. ' must be "markdown", "mdx", "text" or false'
    end
  end
end

return M
