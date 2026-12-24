local M = {}
--- Shared state handed to block renderers by reader/render.lua.
---@class MdReadableRenderContext
---@field document MdReadableDocument Document being rendered (nested for container bodies)
---@field opts MdReadableRenderOptions
---@field result MdReadableRendered
---@field emit fun(pieces:MdReadableRenderPiece[], source_row:integer, wrap?:boolean):integer Returns the first display row
---@field body fun(start_row:integer, end_row:integer, indent?:integer, strip_quote?:boolean) Renders source rows [start_row, end_row)
---@class MdReadableRenderedControl
---@field row integer Display row
---@field source_row integer Block start row
---@field kind 'tabs'|'details'
---@field labels? string[] Tab titles
---@field active? integer Selected tab (1-based)
---@field expanded? boolean Details state
---@param block MdReadableBlockCallout|MdReadableBlockDetails|MdReadableBlockTabs
---@param ctx MdReadableRenderContext
function M.render(block, ctx)
  if block.type == "tabs" then
    local active = (ctx.opts.tabs or {})[block.start_row] or 1
    if type(active) == "string" then
      for i, tab in ipairs(block.tabs) do
        if tab.id == active then
          active = i
          break
        end
      end
    end
    if type(active) ~= "number" or not block.tabs[active] then
      active = 1
    end
    local pieces, labels = {}, {}
    for i, tab in ipairs(block.tabs) do
      pieces[#pieces + 1] = {
        text = (i == active and "[" or " ") .. tab.title .. (i == active and "] " or "  "),
        group = i == active and "MdReadableTabActive" or "MdReadableMuted",
      }
      labels[#labels + 1] = tab.title
    end
    local row = ctx.emit(pieces, block.start_row, true)
    ctx.result.controls[#ctx.result.controls + 1] =
      { row = row, source_row = block.start_row, kind = "tabs", labels = labels, active = active }
    local selected = block.tabs[active]
    ctx.body(selected.body_start, selected.body_end, selected.indent)
  else
    local open = block.type ~= "details" or (ctx.opts.expanded or {})[block.start_row]
    if block.type == "details" and open == nil then
      open = block.open
    end
    -- A known kind gets its icon, color and, when the source names only the
    -- kind ("> [!NOTE]"), its configured title; others keep the plain marker.
    local style = require("md-readable.ui.alerts").style(
      ctx.opts.alerts or require("md-readable.config").options.alerts,
      block.kind
    )
    local group = style and style.group or "MdReadableCallout"
    local marker = block.type == "details" and (open and "▾ " or "▸ ") or "▌ "
    if style and style.icon and style.icon ~= "" then
      marker = (block.type == "details" and marker or "") .. style.icon .. " "
    end
    local text = block.title
    if style and style.title and block.title:lower() == block.kind:lower() then
      text = style.title
    end
    local title_row = block.summary_row or block.start_row
    local source = ctx.document.lines[title_row + 1]
    local start = source and source:find(block.title, 1, true)
    local title_piece = { text = text, group = group }
    if start then
      title_piece.source_start, title_piece.source_end = start - 1, start - 1 + #block.title
    end
    local title_pieces = { { text = marker, group = group }, title_piece }
    if start and text == block.title and block.type == "details" and not block.kind then
      -- <summary> may hold inline markup: <b>, `code`, links.
      title_pieces = { title_pieces[1] }
      local inline = require("md-readable.renderers.inline")
      for _, item in
        ipairs(inline.parse(source, title_row, ctx.document.links, ctx.opts, start - 1, start - 1 + #block.title))
      do
        item.group = item.group or group
        title_pieces[#title_pieces + 1] = item
      end
    end
    local row = ctx.emit(title_pieces, title_row, true)
    if block.type == "details" then
      ctx.result.controls[#ctx.result.controls + 1] =
        { row = row, source_row = block.start_row, kind = "details", expanded = not not open }
    end
    if open then
      ctx.body(block.body_start, block.body_end, block.indent, block.strip_quote)
    end
  end
end
return M
