return function(t)
  local focus = require("md-readable.reader.focus")
  local theme = require("md-readable.ui.theme")
  local next_id = 1000
  local function session(lines)
    next_id = next_id + 1
    local original = vim.api.nvim_get_current_win()
    local source = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(source, 0, -1, false, lines)
    local read = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(read, 0, -1, false, lines)
    local win = vim.api.nvim_open_win(read, true, { split = "below", win = original })
    local s = {
      id = next_id,
      source_buf = source,
      read_buf = read,
      read_win = win,
      source_win = original,
      config = { focus = {} },
      rendered = { lines = lines },
      map = {
        to_display = function(_, row, col)
          return row, col
        end,
        to_source = function(_, row, col)
          return row, col
        end,
      },
    }
    s.sync = function(self, from)
      self.synced = from
    end
    s.schedule = function(self)
      self.scheduled = (self.scheduled or 0) + 1
    end
    s.jump_source = function(self, row, col)
      self.jumped = { row, col }
      vim.api.nvim_win_set_cursor(self.read_win, { row + 1, col })
    end
    s.cleanup = function()
      focus.close(s)
      theme.close(win)
      if vim.api.nvim_win_is_valid(win) then
        vim.api.nvim_win_close(win, true)
      end
      for _, buf in ipairs({ source, read }) do
        if vim.api.nvim_buf_is_valid(buf) then
          vim.api.nvim_buf_delete(buf, { force = true })
        end
      end
    end
    return s
  end
  t.test("focus bounds match Limelight blank-line and span semantics", function()
    local s = session({ "first", "first continued", "", "second", "", "", "third", "" })
    local expected = { { 0, 3 }, { 0, 3 }, { 0, 5 }, { 4, 5 }, { 4, 6 }, { 6, 8 }, { 7, 8 }, { 7, 0 } }
    for row, bounds in ipairs(expected) do
      vim.api.nvim_win_set_cursor(s.read_win, { row, 0 })
      t.eq(bounds, focus.bounds(s.read_win), "row " .. row)
      t.eq({ row, 0 }, vim.api.nvim_win_get_cursor(s.read_win))
    end
    vim.api.nvim_win_set_cursor(s.read_win, { 4, 0 })
    t.eq({ 0, 6 }, focus.bounds(s.read_win, { span = 1 }))
    vim.api.nvim_win_set_cursor(s.read_win, { 5, 0 })
    t.eq({ 4, 6 }, focus.bounds(s.read_win, { span = 1 }))
    s.cleanup()
  end)

  t.test("focus fixed Visual range is window-local and cleans up", function()
    local s = session({ "one", "", "two", "", "three" })
    focus.set(s, true, { start_row = 2, end_row = 3 })
    local before = vim.fn.getmatches(s.read_win)
    t.eq(2, #before)
    t.eq({}, vim.fn.getmatches(s.source_win))
    vim.api.nvim_win_set_cursor(s.read_win, { 5, 0 })
    focus.update(s)
    local after = vim.fn.getmatches(s.read_win)
    t.eq(before[1].pattern, after[1].pattern)
    t.eq(before[2].pattern, after[2].pattern)
    focus.set(s, false)
    t.eq({}, vim.fn.getmatches(s.read_win))
    s.cleanup()
  end)

  t.test("themes remain local and default clears prior palette", function()
    local s = session({ "hello" })
    theme.setup()
    local global = vim.api.nvim_get_hl(0, { name = "Normal" })
    local original_ns = vim.api.nvim_get_hl_ns({ winid = s.read_win })
    local ns = assert(theme.apply(s.read_win, "dark"))
    t.eq(0x20242c, vim.api.nvim_get_hl(ns, { name = "Normal" }).bg)
    t.eq(global, vim.api.nvim_get_hl(0, { name = "Normal" }))
    t.ok(vim.api.nvim_get_hl_ns({ winid = s.source_win }) ~= ns)
    theme.apply(s.read_win, "light")
    t.eq(0xfaf8f2, vim.api.nvim_get_hl(ns, { name = "Normal" }).bg)
    theme.apply(s.read_win, "default")
    t.eq({}, vim.api.nvim_get_hl(ns, { name = "Normal" }))
    theme.close(s.read_win)
    t.eq(original_ns, vim.api.nvim_get_hl_ns({ winid = s.read_win }))
    s.cleanup()
  end)
end
