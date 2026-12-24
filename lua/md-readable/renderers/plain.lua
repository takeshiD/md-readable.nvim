local M = {}
-- A line of a plain text file: shown as written, with web addresses as links.
---@param block MdReadableBlockText
---@param ctx MdReadableRenderContext
function M.render(block, ctx)
  local row = block.start_row
  local line = ctx.document.lines[row + 1]
  local link_group = (ctx.opts.links or {}).enable ~= false and "MdReadableLink" or nil
  local pieces, col = {}, 0
  for _, link in ipairs(ctx.document.links) do
    if link.range.start.row == row and link.range.start.byteColumn >= col then
      local a, b = link.range.start.byteColumn, link.range["end"].byteColumn
      if a > col then
        pieces[#pieces + 1] = { text = line:sub(col + 1, a), source_start = col, source_end = a }
      end
      pieces[#pieces + 1] = {
        text = line:sub(a + 1, b),
        source_start = a,
        source_end = b,
        group = link_group,
        kind = "node",
        full_start = a,
        full_end = b,
      }
      col = b
    end
  end
  if col < #line then
    pieces[#pieces + 1] = { text = line:sub(col + 1), source_start = col, source_end = #line }
  end
  ctx.emit(pieces, row, true)
end
return M
