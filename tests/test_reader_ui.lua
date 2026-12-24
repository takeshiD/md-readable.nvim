return function(t)
  local parse = require("md-readable.document.parser").parse
  local render = require("md-readable.reader.render").render
  local source_map = require("md-readable.reader.source_map")
  local function draw(lines, width)
    return render(parse(lines), { width = width or 20, links = { icons = "unicode" } })
  end
  local function chars(text)
    local result = {}
    for _, char in ipairs(vim.fn.split(text, "\\zs")) do
      result[#result + 1] = { text = char, width = vim.fn.strdisplaywidth(char) }
    end
    return result
  end
  local function wrapped(text, width, base, by_char)
    local breaks = require("md-readable.reader.wrap").breaks(chars(text), width, base, by_char)
    local lines, line = {}, ""
    for index, char in ipairs(chars(text)) do
      if breaks[index] then
        lines[#lines + 1], line = line, ""
      end
      line = line .. char.text
    end
    lines[#lines + 1] = line
    return lines
  end

  t.test("wrap keeps words whole and never starts a line with a space", function()
    t.eq({ "one two ", "three four" }, wrapped("one two three four", 10))
    local _, skipped = require("md-readable.reader.wrap").breaks(chars("exactly10! next"), 10)
    t.eq({ [11] = true }, skipped, "the space that would overflow is dropped")
    t.eq({ "abcdefghij", "klm no" }, wrapped("abcdefghijklm no", 10), "a word longer than the line still breaks")
    t.eq({ "one two th", "ree four" }, wrapped("one two three four", 10, 0, true), "code breaks anywhere")
    t.eq({ "exactly10!", "next" }, wrapped("exactly10!next", 10))
    t.eq({ "ab ", "cdefghijkl" }, wrapped("ab cdefghijkl", 10))
  end)

  t.test("wrap breaks CJK text anywhere except before closing punctuation", function()
    t.eq({ "日本語の文", "章です。" }, wrapped("日本語の文章です。", 10))
    t.eq({ "日本語の", "文、次" }, wrapped("日本語の文、次", 10), "、 does not start a line")
    t.eq({ "日本語 ", "English" }, wrapped("日本語 English", 12))
  end)

  t.test("paragraphs wrap between words and keep their source", function()
    local source = { "The quick brown fox jumps over the lazy dog near the bank." }
    local value = draw(source)
    t.eq({ "The quick brown fox ", "jumps over the lazy ", "dog near the bank." }, value.lines)
    local map = source_map.new(source, value)
    t.eq(source[1], map:copy(0, 0, 2, #value.lines[3], "char"))
    local row, col = map:to_source(1, 0)
    t.eq({ 0, source[1]:find("jumps", 1, true) - 1 }, { row, col })
  end)

  t.test("wrapped list items and quotes hang under their text", function()
    t.eq({ "• one two three four", "  five six" }, draw({ "- one two three four five six" }).lines)
    t.eq(
      { "  • nested item text ", "    goes on" },
      vim.list_slice(draw({ "- a", "  - nested item text goes on" }, 21).lines, 2)
    )
    t.eq({ "12. numbered steps ", "    wrap too" }, draw({ "12. numbered steps wrap too" }).lines)
    t.eq({ "• ☐ task text that ", "    wraps" }, draw({ "- [ ] task text that wraps" }).lines)
    local quote = draw({ "> quoted words that run on and on" })
    t.eq({ "│ quoted words that ", "│ run on and on" }, quote.lines)
    local bars = 0
    for _, h in ipairs(quote.highlights) do
      bars = bars + (h.group == "MdReadableQuote" and 1 or 0)
    end
    t.eq(2, bars, "the repeated bar is highlighted")
    local map = source_map.new({ "> quoted words that run on and on" }, quote)
    local _, col = map:to_source(1, #"│ ")
    t.eq(#"> quoted words that ", col, "the hanging prefix is decoration")
  end)

  t.test("code still wraps by character", function()
    local value = draw({ "```", "local value = compute(1)", "```" }, 12)
    t.ok(table.concat(value.lines, "\n"):find(" local value\n = compute(1", 1, true), table.concat(value.lines, "|"))
  end)

  t.test("help groups keys by what they do", function()
    local help = require("md-readable.ui.help")
    local keymaps = require("md-readable.keymaps")
    local lines = help.lines(keymaps.merge({
      ["<leader>x"] = { function() end, desc = "My own thing" },
      ["gl"] = { "actions.links", desc = "All links" },
      ["[["] = false,
    }, true))
    local text = {}
    for _, line in ipairs(lines) do
      text[#text + 1] = line.kind == "group" and "# " .. line.text
        or line.kind == "key" and line.keys .. " = " .. line.text
        or ""
    end
    local joined = table.concat(text, "\n")
    t.ok(joined:find("# Move\n]] = Next heading\n]p [p = Next / previous page", 1, true), joined)
    t.ok(joined:find("gl = All links", 1, true), "a description from setup() wins")
    t.ok(joined:find("# Yours\n<leader>x = My own thing", 1, true), joined)
    t.ok(joined:find("# Copy\ny Y = Copy Markdown source", 1, true), joined)
    local groups = vim.tbl_filter(function(line)
      return line:sub(1, 1) == "#"
    end, text)
    t.eq("# Move", groups[1])
    t.eq("# Yours", groups[#groups])
    local focus
    for _, line in ipairs(lines) do
      focus = focus or (line.keys == "gz" and line) or nil
    end
    t.eq("in Normal and Visual", focus.note)
  end)

  t.test("reading buffer is named after its source; the status line is opt-in", function()
    local api = require("md-readable")
    local sessions = require("md-readable.reader.session")
    local status = require("md-readable.ui.status")
    local dir = t.tempdir()
    t.write(dir .. "/guide.md", { "# Guide", "", "intro", "", "## Setup 100%", "", "text" })
    local previous = vim.o.statusline
    vim.o.statusline = "user line"
    local quiet =
      { images = { enable = false }, focus = { enable = false }, minimap = { enable = false }, debounce = 0 }
    api.setup(quiet)
    vim.cmd.edit(dir .. "/guide.md")
    local s = api.open("vert")
    t.eq("md-readable://guide.md", vim.api.nvim_buf_get_name(s.read_buf))
    t.eq("user line", vim.wo[s.read_win].statusline, "default: the user's status line stays")
    local other = api.open("vert")
    t.ok(vim.api.nvim_buf_get_name(other.read_buf) ~= vim.api.nvim_buf_get_name(s.read_buf) or other == s)
    sessions.close(other)
    sessions.close(s)
    vim.cmd("silent! only!")

    api.setup(vim.tbl_extend("force", quiet, { statusline = true }))
    vim.cmd.edit(dir .. "/guide.md")
    s = api.open("vert")
    t.ok(vim.wo[s.read_win].statusline:find("md-readable.ui.status", 1, true))
    t.eq("user line", vim.go.statusline)
    vim.api.nvim_win_set_cursor(s.read_win, { vim.api.nvim_buf_line_count(s.read_buf), 0 })
    local line = status.reader(s.read_win)
    t.ok(line:find(" guide.md %<› Setup 100%%", 1, true), line)
    t.ok(line:find("g? keys", 1, true), line)
    t.ok(not line:find("Focus", 1, true), line)
    t.eq("", status.reader(s.source_win))
    vim.cmd("MdReadable focus on")
    t.ok(status.reader(s.read_win):find("Focus · ", 1, true), status.reader(s.read_win))
    vim.cmd("MdReadable focus off")
    sessions.close(s)
    vim.cmd("silent! only!")
    api.setup({})
    vim.o.statusline = previous
  end)
end
