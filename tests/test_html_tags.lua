return function(t)
  local parse = require("md-readable.document.parser").parse
  local render = require("md-readable.reader.render").render
  local source_map = require("md-readable.reader.source_map")
  local function draw(lines, opts)
    return render(parse(lines), vim.tbl_extend("force", { width = 40, links = { icons = "unicode" } }, opts or {}))
  end
  local function groups(value, row)
    local found = {}
    for _, h in ipairs(value.highlights) do
      if not row or h.row == row then
        found[h.group] = value.lines[h.row + 1]:sub(h.start_col + 1, h.end_col)
      end
    end
    return found
  end

  t.test("html inline styles hide their tags and keep source positions", function()
    local source = { "a <b>bold</b> <em>it</em> <del>gone</del> <u>under</u> <mark>hit</mark> <code>x</code> z" }
    local value = draw(source, { width = 200 })
    t.eq("a bold it gone under hit x z", value.lines[1])
    local found = groups(value)
    t.eq("bold", found.MdReadableBold)
    t.eq("it", found.MdReadableItalic)
    t.eq("gone", found.MdReadableStrike)
    t.eq("under", found.MdReadableUnderline)
    t.eq("hit", found.MdReadableMark)
    t.eq("x", found.MdReadableCode)
    local map = source_map.new(source, value)
    local row, col = map:to_source(0, value.lines[1]:find("bold", 1, true) - 1)
    t.eq(0, row)
    t.eq(source[1]:find("bold", 1, true) - 1, col)
    t.eq("a  b", draw({ "a <b>unclosed b" }).lines[1]:sub(1, 1) .. "  b", "an unclosed tag is only hidden")
    t.eq("a unclosed b", draw({ "a <b>unclosed b" }).lines[1])
  end)

  t.test("html <kbd>, <sub> and <sup>", function()
    local value = draw(
      { "Press <kbd>Ctrl</kbd>+<kbd>C</kbd>: H<sub>2</sub>O, mc<sup>2</sup>, 1<sup>st</sup>, x<sub>q</sub>" },
      { width = 200 }
    )
    t.eq("Press  Ctrl + C : H₂O, mc², 1^st, x_q", value.lines[1])
    t.eq(" C ", groups(value).MdReadableKbd)
    local small = draw({ "<sub>Neovim 0.12+ only</sub>" })
    t.eq("Neovim 0.12+ only", small.lines[1])
    t.eq("Neovim 0.12+ only", groups(small).MdReadableMuted)
    local theme = require("md-readable.ui.theme").highlights()
    t.ok(theme.MdReadableKbd and theme.MdReadableUnderline and theme.MdReadableMark, "highlight groups are defined")
  end)

  t.test("html <br> breaks the line", function()
    t.eq({ "one", "two", "three four" }, draw({ "one<br>two<br/>", "three", "four" }).lines)
    t.eq({ "a", "", "b" }, draw({ "a<br><br>b" }).lines)
    local in_table = draw({ "| a | b |", "|---|---|", "| x<br>y | z |" })
    t.eq(3, #in_table.lines, "a table row stays one display line")
    t.ok(in_table.lines[3]:find("x y", 1, true), in_table.lines[3])
    t.eq({ "a", "", "b" }, draw({ "a", "<br>", "b" }).lines)
  end)

  t.test("html comments are not part of the reading text", function()
    t.eq({ "a  b" }, draw({ "a <!-- hidden --> b" }).lines)
    t.eq({ "before", "", "after" }, draw({ "before", "", "<!-- one", "two -->", "", "after" }).lines)
    t.eq({ "`<!-- kept -->`" }, { "`" .. draw({ "`<!-- kept -->`" }).lines[1] .. "`" })
  end)

  t.test("html headings join the outline", function()
    local source = { '<h1 align="center">Title <code>x</code></h1>', "", "<h3>Third</h3>", "text", "", "## Markdown" }
    local doc = parse(source)
    t.eq(
      { "Title x", "Third", "Markdown" },
      vim.tbl_map(function(h)
        return h.title
      end, doc.headings)
    )
    t.eq(
      { 1, 3, 2 },
      vim.tbl_map(function(h)
        return h.level
      end, doc.headings)
    )
    local value = draw(source)
    t.eq("Title x", vim.trim(value.lines[1]))
    t.eq(16, #value.lines[1]:match("^ *"), "centered in 40 columns")
    t.eq(string.rep("═", 40), value.lines[2])
    t.eq("Third", value.lines[4])
    t.ok(groups(value, 3).MdReadableHeading3)
    local map = source_map.new(source, value)
    local _, col = map:to_source(0, 16)
    t.eq(source[1]:find("Title", 1, true) - 1, col, "padding is decoration")
  end)

  t.test("html align centers or right-aligns blocks", function()
    local value = draw({
      '<div align="center">',
      "",
      "| a | b |",
      "|---|---|",
      "| 1 | 2 |",
      "",
      "Text **here**",
      "",
      "</div>",
      "after",
    })
    local pad = string.rep(" ", 15)
    t.eq({
      pad .. "│ a │ b │",
      pad .. "├───┼───┤",
      pad .. "│ 1 │ 2 │",
      "",
      pad .. "Text here",
      "after",
    }, value.lines)
    t.eq("here", groups(value, 4).MdReadableBold)
    t.eq(value.lines[1]:find("a", 1, true) - 1, value.cells[1].start_col, "cell metadata moves with the table")
    t.eq({ "                                   right" }, draw({ '<p align="right">right</p>' }).lines)
    t.eq({ "                 centre" }, draw({ "<center>centre</center>" }).lines)
    local nested = draw({ '<div align="center">', '<p align="center">x</p>', "</div>" })
    t.eq(19, #nested.lines[1]:match("^ *"), "aligned once")
    local image = draw({ '<p align="center">', '<img src="a.png" alt="A">', "</p>" }, {
      media = {
        reserve = function()
          return 2
        end,
      },
    })
    t.eq("center", image.images[1].align)
    t.eq(11, require("md-readable.image.display").column(image.images[1], 18))
    t.eq(0, require("md-readable.image.display").column({ col = 0 }, 18))
  end)

  t.test("html <table> renders as a table", function()
    local source = {
      "<table>",
      "  <tr><th>Key</th><th>Action</th></tr>",
      "  <tr><td><kbd>gO</kbd></td><td>Outline</td></tr>",
      "  <tr>",
      "    <td>gz</td>",
      "    <td>",
      "      Focus <i>mode</i>",
      "    </td>",
      "  </tr>",
      "</table>",
    }
    local doc = parse(source)
    t.eq(0, #doc.tables, "not a Markdown table: never reformatted")
    local value = draw(source)
    t.eq({
      "│ Key  │ Action     │",
      "├──────┼────────────┤",
      "│  gO  │ Outline    │",
      "│ gz   │ Focus mode │",
    }, value.lines)
    local map = source_map.new(source, value)
    local row, col = map:to_source(3, value.lines[4]:find("Focus", 1, true) - 1)
    t.eq(6, row)
    t.eq(source[7]:find("Focus", 1, true) - 1, col)
    local plain = draw({ "<table>", "<tr><td>a</td><td>b</td></tr>", "<tr><td>c</td></tr>", "</table>" })
    t.eq({ "│ a │ b │", "│ c │   │" }, plain.lines)
    local raw = draw({ "<table>", "<tr><td>a", "b", "c</td></tr>", "</table>" })
    t.ok(table.concat(raw.lines, "\n"):find("<td>", 1, true), "cells over several lines stay as source")
  end)

  t.test("html <details> summaries: inline markup and separate lines", function()
    local source = {
      "<details open>",
      "<summary><b>Install</b> with <code>lazy</code></summary>",
      "",
      "Body",
      "",
      "</details>",
      "after",
    }
    local value = draw(source)
    t.eq({ "▾ Install with lazy", "", "Body", "after" }, value.lines)
    t.eq("Install", groups(value, 0).MdReadableBold)
    local multi = draw(
      { "<details>", "<summary>", "  Title here", "</summary>", "Body", "</details>" },
      { expanded = { [0] = true } }
    )
    t.eq({ "▾ Title here", "Body" }, multi.lines)
    t.eq(
      { "▸ Title here" },
      draw({ "<details>", "<summary>", "  Title here", "</summary>", "Body", "</details>" }).lines
    )
  end)

  t.test("html lists, rules, pictures and links around images", function()
    local value = draw({
      "<ul>",
      "  <li>One</li>",
      "  <li>Two <b>bold</b></li>",
      "</ul>",
      "<hr>",
      "<picture>",
      '  <source srcset="dark.png">',
      '  <img src="light.png" alt="Shot">',
      "</picture>",
      '<a href="https://x.org"><img src="b.svg" alt="build"></a>',
      "",
      '<a name="anchor"></a>end',
    }, { media = { enabled = false } })
    t.eq({ "• One", "• Two bold", string.rep("─", 40), "[Image: Shot]", "build↗", "", "end" }, value.lines)
  end)
end
