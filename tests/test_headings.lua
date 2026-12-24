return function(t)
  local api = require("md-readable")
  local config = require("md-readable.config")
  local parse = require("md-readable.document.parser").parse
  local render = require("md-readable.reader.render").render
  local sessions = require("md-readable.reader.session")
  local source_map = require("md-readable.reader.source_map")
  local function cleanup()
    for _, s in ipairs(vim.tbl_values(sessions.all())) do
      sessions.close(s)
    end
    vim.cmd("silent! only!")
    vim.cmd("silent! %bwipeout!")
    config.setup({})
  end
  local lines = { "# One", "", "## Two", "", "### Three", "", "#### Four", "", "text" }
  local function headings(value)
    return config.setup({ headings = value }).headings
  end
  local function groups_of(rendered, row)
    local found = {}
    for _, h in ipairs(rendered.highlights) do
      if h.row == row then
        found[#found + 1] = h.group
      end
    end
    return found
  end

  t.test("default heading decoration is unchanged: rules below H1 and H2 only", function()
    config.setup({})
    local rendered = render(parse(lines), { width = 20 })
    t.eq({
      "One",
      string.rep("═", 20),
      "",
      "Two",
      string.rep("─", 20),
      "",
      "Three",
      "",
      "Four",
      "",
      "text",
    }, rendered.lines)
    t.eq(rendered.lines, render(parse(lines), { width = 20, headings = config.defaults.headings }).lines)
  end)

  t.test("prefix, rule, rule width and alignment are set per level", function()
    local rendered = render(parse(lines), {
      width = 20,
      headings = headings({
        h1 = { align = "center", rule = "━", rule_width = "text" },
        h2 = { prefix = "▌ ", rule = false },
        h3 = { prefix = "### ", rule = "·-" },
        h4 = { rule = "~", rule_width = "text" },
      }),
    })
    t.eq({
      "        One",
      "        ━━━",
      "",
      "▌ Two",
      "",
      "### Three",
      "·-·-·-·-·-·-·-·-·-·-",
      "",
      "Four",
      "~~~~",
      "",
      "text",
    }, rendered.lines)
    -- Marker and rule carry the level's group; they are decoration without source.
    t.eq({ "MdReadableHeading2" }, groups_of(rendered, 3))
    t.eq({ "MdReadableHeading3" }, groups_of(rendered, 6))
    local map = source_map.new(lines, rendered)
    t.eq({ 2, 3 }, { map:to_source(3, #"▌ ") }, "the cursor after the marker is the first title byte")
    t.eq({ 0, 2 }, { map:to_source(0, 8) }, "centering padding maps to the title")
    t.eq({ 3, #"▌ " }, { map:to_display(2, 3) })
  end)

  t.test("a wide rule pattern never exceeds the body and long headings wrap under their marker", function()
    local rendered = render(parse({ "# A", "", "## " .. string.rep("word ", 8) }), {
      width = 21,
      headings = headings({ h1 = { rule = "中" }, h2 = { prefix = "§ ", rule = "=", rule_width = "text" } }),
    })
    t.eq(20, vim.fn.strdisplaywidth(rendered.lines[2]), "ten double-width characters fit 21 cells")
    for _, line in ipairs(rendered.lines) do
      t.ok(vim.fn.strdisplaywidth(line) <= 21, line)
    end
    t.eq("§ word word word word", rendered.lines[4])
    t.eq(string.rep("=", 21), rendered.lines[#rendered.lines])
  end)

  t.test("heading_rules = false still removes the rules it used to remove", function()
    t.eq({ "One" }, render(parse({ "# One" }), { heading_rules = false }).lines)
    local value = config.setup({ heading_rules = false, headings = { h2 = { rule = "-" } } })
    t.eq(false, value.headings.h1.rule)
    t.eq("-", value.headings.h2.rule, "an explicit rule wins over the old switch")
    config.setup({})
  end)

  t.test("invalid heading options fail at setup with the option's name", function()
    for option, bad in pairs({
      ["headings.h7"] = { h7 = {} },
      ["headings.1"] = { { rule = "=" } },
      ["headings.h1.rule"] = { h1 = { rule = "" } },
      ["headings.h2.rule_width"] = { h2 = { rule_width = "half" } },
      ["headings.h3.align"] = { h3 = { align = "right" } },
      ["headings.h4.prefix"] = { h4 = { prefix = 1 } },
      ["headings.h5.hl"] = { h5 = { hl = 5 } },
      ["headings.h6.icon"] = { h6 = { icon = "x" } },
    }) do
      local ok, err = pcall(config.setup, { headings = bad })
      t.ok(not ok and tostring(err):find(option, 1, true), option .. ": " .. tostring(err))
    end
    config.setup({})
  end)

  t.test("hl recolors a level in the reading window, on every reading theme", function()
    cleanup()
    api.setup({
      images = { enable = false },
      focus = { enable = false },
      git = { enable = false },
      headings = {
        h1 = { hl = { fg = "#ffcc66", italic = true } },
        h2 = { hl = "DiagnosticWarn" },
      },
    })
    local buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.api.nvim_set_current_buf(buf)
    local s = api.open("current")
    for _, theme in ipairs({ "default", "dark", "light" }) do
      api.action("theme", { theme })
      local ns = vim.api.nvim_get_hl_ns({ winid = s.read_win })
      local h1 = vim.api.nvim_get_hl(ns, { name = "MdReadableHeading1", link = false })
      t.eq(0xffcc66, h1.fg, theme)
      t.eq(true, h1.italic, theme)
      t.eq(true, h1.bold, theme .. ": attributes are merged over the theme's heading")
      t.eq("DiagnosticWarn", vim.api.nvim_get_hl(ns, { name = "MdReadableHeading2" }).link, theme)
      local h3 = vim.api.nvim_get_hl(ns, { name = "MdReadableHeading3", link = false })
      t.ok(h3.fg ~= 0xffcc66, theme .. ": other levels keep the theme")
    end
    -- highlights = {} still has the last word.
    s.config.highlights = { MdReadableHeading1 = { fg = "#112233" } }
    api.action("theme", { "dark" })
    local ns = vim.api.nvim_get_hl_ns({ winid = s.read_win })
    t.eq(0x112233, vim.api.nvim_get_hl(ns, { name = "MdReadableHeading1" }).fg)
    cleanup()
  end)
end
