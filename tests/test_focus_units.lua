return function(t)
  local api = require("md-readable")
  local config = require("md-readable.config")
  local focus = require("md-readable.reader.focus")
  local sessions = require("md-readable.reader.session")
  local function cleanup()
    for _, s in ipairs(vim.tbl_values(sessions.all())) do
      sessions.close(s)
    end
    vim.cmd("silent! only!")
    vim.cmd("silent! %bwipeout!")
    config.setup({})
  end
  local function open(lines, opts)
    cleanup()
    api.setup(vim.tbl_deep_extend("force", {
      images = { enable = false },
      git = { enable = false },
      watch = { enable = false },
      debounce = 0,
      width = 40,
    }, opts or {}))
    local buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.api.nvim_set_current_buf(buf)
    return api.open("current")
  end
  -- Display line (1-based) whose text starts with `prefix`.
  local function line_of(s, prefix)
    for index, line in ipairs(vim.api.nvim_buf_get_lines(s.read_buf, 0, -1, false)) do
      if line:sub(1, #prefix) == prefix then
        return index
      end
    end
    error("no display line starts with " .. prefix)
  end
  local function region_at(s, line, col)
    vim.api.nvim_win_set_cursor(s.read_win, { line, col or 0 })
    return focus.region(s, s.read_win, s.config.focus)
  end
  -- The bright text of a region, as the reader would see it.
  local function bright(s, region)
    local lines = vim.api.nvim_buf_get_lines(s.read_buf, 0, -1, false)
    local first, last = math.max(1, region.first), region.last > 0 and region.last or #lines
    local out = {}
    for index = first, last do
      local text = lines[index]
      if index == region.last and region.end_col then
        text = text:sub(1, region.end_col)
      end
      if index == region.first and region.start_col then
        text = string.rep(" ", region.start_col - 1) .. text:sub(region.start_col)
      end
      out[#out + 1] = vim.trim(text)
    end
    return table.concat(out, " ")
  end
  -- Wrapping may break inside a word, so wrapped text is compared without spaces.
  local function squash(text)
    return (text:gsub("%s", ""))
  end

  t.test("sentences end at stops, keep closing quotes, and survive abbreviations and wrapping", function()
    local found = focus.sentences({
      'One here. Two "quoted." Three,',
      "e.g. this, goes on! 日本語の文。次の文です。Last",
    }, 5)
    local text = {}
    local lines =
      { [5] = 'One here. Two "quoted." Three,', [6] = "e.g. this, goes on! 日本語の文。次の文です。Last" }
    for _, sentence in ipairs(found) do
      if sentence[1] == sentence[3] then
        text[#text + 1] = lines[sentence[1]]:sub(sentence[2], sentence[4])
      else
        text[#text + 1] = lines[sentence[1]]:sub(sentence[2]) .. "|" .. lines[sentence[3]]:sub(1, sentence[4])
      end
    end
    t.eq({
      "One here.",
      'Two "quoted."',
      "Three,|e.g. this, goes on!",
      "日本語の文。",
      "次の文です。",
      "Last",
    }, text)
    t.eq({}, focus.sentences({ "", "   " }, 1))
  end)

  local document = {
    "# Title",
    "",
    "Intro one. Intro two is a longer sentence that wraps over lines. Intro three.",
    "",
    "## First",
    "",
    "First body. More first.",
    "",
    "- item one. Still one",
    "- item two",
    "",
    "### Deep",
    "",
    "Deep body.",
    "",
    "## Second",
    "",
    "Second body.",
    "",
    "```lua",
    "local a = 1. b()",
    "```",
  }

  t.test("paragraph stays the default unit and keeps the Limelight bounds", function()
    local s = open(document)
    t.eq("paragraph", focus.unit(s))
    local line = line_of(s, "Intro one.")
    local region = region_at(s, line)
    t.eq(focus.bounds(s.read_win, s.config.focus), { region.first, region.last })
    t.eq(nil, region.start_col)
    cleanup()
  end)

  t.test("sentence focuses the sentence under the cursor, across wrapped lines", function()
    local s = open(document, { focus = { unit = "sentence" } })
    local line = line_of(s, "Intro one.")
    t.eq("Intro one.", bright(s, region_at(s, line, 0)))
    local second = squash("Intro two is a longer sentence that wraps over lines.")
    local region = region_at(s, line, #"Intro one. In")
    t.ok(region.last > region.first, "the sentence continues on the next display line")
    t.eq(second, squash(bright(s, region)))
    -- The wrapped tail of the second sentence still belongs to it.
    t.eq(second, squash(bright(s, region_at(s, line + 1, 0))))
    local last = line_of(s, "Intro one.") + 1
    local text = vim.api.nvim_buf_get_lines(s.read_buf, last - 1, last, false)[1]
    t.eq("Intro three.", bright(s, region_at(s, last, #text - 1)))
    -- List items are separate texts even without a stop between them.
    t.eq("• item one.", bright(s, region_at(s, line_of(s, "• item one"), 0)))
    t.eq("Still one", bright(s, region_at(s, line_of(s, "• item one"), #"• item one. S")))
    t.eq("• item two", bright(s, region_at(s, line_of(s, "• item two"), 0)))
    -- A heading stays bright together with its rule; code rows focus as themselves.
    local heading = region_at(s, line_of(s, "First"), 0)
    t.eq({ line_of(s, "First"), line_of(s, "First") + 1 }, { heading.first, heading.last })
    local code = line_of(s, " local a = 1. b()")
    t.eq({ first = code, last = code }, region_at(s, code, 3))
    cleanup()
  end)

  t.test("line focuses the cursor line, with span lines around it", function()
    local s = open(document, { focus = { unit = "line" } })
    local line = line_of(s, "First body.")
    t.eq({ first = line, last = line }, region_at(s, line))
    s.config.focus.span = 1
    t.eq({ first = line - 1, last = line + 1 }, region_at(s, line))
    cleanup()
  end)

  t.test("section focuses the heading's section with its subsections", function()
    local s = open(document, { focus = { unit = "section" } })
    local first, deep, second = line_of(s, "First"), line_of(s, "Deep"), line_of(s, "Second")
    -- Inside "First" (before its subsection): through "Deep" up to "Second".
    t.eq({ first = first, last = second - 1 }, region_at(s, line_of(s, "First body.")))
    t.eq({ first = first, last = second - 1 }, region_at(s, first))
    -- Inside the subsection: only the subsection.
    t.eq({ first = deep, last = second - 1 }, region_at(s, line_of(s, "Deep body.")))
    -- The last section runs to the end; the title's section is the document.
    t.eq({ first = second, last = 0 }, region_at(s, line_of(s, "Second body.")))
    t.eq({ first = 1, last = 0 }, region_at(s, line_of(s, "Intro one.")))
    cleanup()
    -- Text above the first heading is a section of its own.
    s = open({ "Preface.", "", "# Title", "", "Body." }, { focus = { unit = "section" } })
    t.eq({ first = 0, last = line_of(s, "Title") - 1 }, region_at(s, 1))
    cleanup()
  end)

  t.test("the sentence is dimmed by column on its first and last line", function()
    local s = open(document, { focus = { unit = "sentence", enable = true } })
    local line = line_of(s, "Intro one.")
    vim.api.nvim_win_set_cursor(s.read_win, { line, #"Intro one. In" })
    focus.update(s)
    local patterns = {}
    for _, match in ipairs(vim.fn.getmatches(s.read_win)) do
      patterns[#patterns + 1] = match.pattern
    end
    table.sort(patterns)
    local region = focus.region(s, s.read_win, s.config.focus)
    local expected = {
      "\\%<" .. line .. "l",
      "\\%>" .. region.last .. "l",
      "\\%" .. line .. "l\\%<" .. #"Intro one. I" .. "c",
      "\\%" .. region.last .. "l\\%>" .. region.end_col .. "c",
    }
    table.sort(expected)
    t.eq(expected, patterns)
    cleanup()
  end)

  t.test(":MdReadable focus <unit> switches the unit, cycle walks them, gZ is mapped", function()
    local s = open(document, { focus = { enable = false } })
    t.ok(not s.focus_enabled)
    t.eq("section", api.action("focus", { "section" }))
    t.eq(true, s.focus_enabled, "choosing a unit turns Focus on")
    t.eq("section", focus.unit(s))
    t.eq("sentence", api.action("focus", { "cycle" }))
    t.eq("line", api.action("focus", { "cycle" }))
    t.eq("paragraph", api.action("focus", { "cycle" }))
    api.action("focus", { "off" })
    t.eq(0, #vim.fn.getmatches(s.read_win))
    api.action("focus", { "on" })
    t.eq("paragraph", focus.unit(s), "the unit is kept while Focus is off")
    t.eq("actions.focus_unit", require("md-readable.keymaps").defaults["gZ"])
    vim.api.nvim_set_current_win(s.read_win)
    vim.api.nvim_feedkeys("gZ", "xt", false)
    t.eq("section", focus.unit(s))
    -- The session's choice does not change the configured default.
    t.eq(nil, config.options.focus.unit)
    cleanup()
    local ok, err = pcall(config.setup, { focus = { unit = "word" } })
    t.ok(not ok and tostring(err):find("focus.unit", 1, true), tostring(err))
    config.setup({})
  end)
end
