local M = {}
function M.check()
  local tools = require("md-readable.tools")
  vim.health.start("md-readable.nvim")
  if vim.fn.has("nvim-0.12") == 1 then
    vim.health.ok("Neovim 0.12 or newer")
  else
    vim.health.error("Neovim >= 0.12 is required")
  end
  local capable, reason = require("md-readable.providers.image").capabilities()
  if capable then
    vim.health.ok("Terminal draws images (Kitty graphics with Unicode placeholders)")
  else
    vim.health.info("Images are shown as their alt text: " .. tostring(reason))
  end
  local s = require("md-readable.reader.session").current()
  if s and s.snapshot then
    vim.health.info("Selected adapter: " .. s.snapshot.adapterId)
  end

  -- Nothing below is required, so a missing tool is information, not a warning.
  vim.health.start("md-readable.nvim: optional tools")
  vim.health.info("None is required or installed automatically; without one the reader shows the fallback.")
  for _, tool in ipairs(tools.commands) do
    local found = tools.executable(tool.id)
    if found then
      vim.health.ok(string.format("%s: %s", found, tool.purpose))
    else
      vim.health.info(
        string.format("%s not found: %s; shows %s", table.concat(tool.names, " / "), tool.purpose, tool.without)
      )
    end
  end
  local mermaid = require("md-readable.config").options.mermaid
  if mermaid.command then
    local command = vim.split(vim.trim(mermaid.command), "%s+")[1]
    if vim.fn.executable(vim.fn.expand(command)) == 1 then
      vim.health.ok("mermaid.command: " .. mermaid.command)
    else
      vim.health.warn("mermaid.command is set but not executable: " .. mermaid.command)
    end
  end

  vim.health.start("md-readable.nvim: optional plugins")
  for _, tool in ipairs(tools.plugins) do
    local found = tools.plugin(tool)
    if found then
      vim.health.ok(string.format("%s: %s", found, tool.purpose))
    else
      vim.health.info(
        string.format("%s not installed: %s; uses %s", table.concat(tool.names, " / "), tool.purpose, tool.without)
      )
    end
  end
end
return M
