return function(t)
  local api = require("md-readable")
  local config = require("md-readable.config")
  local filetypes = require("md-readable.filetypes")
  local parser = require("md-readable.document.parser")
  local render = require("md-readable.reader.render").render
  local sessions = require("md-readable.reader.session")
  local dir = t.tempdir()
  local function cleanup()
    for _, s in ipairs(vim.tbl_values(sessions.all())) do
      sessions.close(s)
    end
    vim.cmd("silent! only!")
    vim.cmd("silent! %bwipeout!")
    config.setup({})
  end
  local function open(name, lines, opts)
    cleanup()
    api.setup(vim.tbl_deep_extend("force", {
      images = { enable = false },
      focus = { enable = false },
      git = { enable = false },
      watch = { enable = false },
      debounce = 0,
      width = 60,
    }, opts or {}))
    t.write(dir .. "/" .. name, lines)
    vim.cmd("edit " .. dir .. "/" .. name)
    return api.open("current")
  end
  local function shown(s)
    return vim.api.nvim_buf_get_lines(s.read_buf, 0, -1, false)
  end

  t.test("formats follow the extension, then the Neovim filetype", function()
    config.setup({})
    for name, format in pairs({
      ["a.md"] = "markdown",
      ["A.MARKDOWN"] = "markdown",
      ["a.mdown"] = "markdown",
      ["a.mkd"] = "markdown",
      ["report.Rmd"] = "markdown",
      ["paper.qmd"] = "markdown",
      ["page.mdx"] = "mdx",
      ["notes.txt"] = "text",
      ["notes.text"] = "text",
      ["dir.v2/guide.md?plain=1#top"] = "markdown",
    }) do
      t.eq(format, filetypes.of_path(name), name)
    end
    for _, name in ipairs({ "a.lua", "photo.png", "README", "archive.tar.gz", ".md" }) do
      t.eq(nil, filetypes.of_path(name), name)
    end
    local buf = vim.api.nvim_create_buf(false, true)
    t.eq(nil, filetypes.of_buffer(buf))
    vim.bo[buf].filetype = "markdown"
    t.eq("markdown", filetypes.of_buffer(buf))
    vim.bo[buf].filetype = "text"
    t.eq("text", filetypes.of_buffer(buf))
    vim.api.nvim_buf_delete(buf, { force = true })
  end)

  t.test("the filetypes option adds, changes and removes extensions", function()
    local value = config.setup({ filetypes = { txt = "markdown", rst = "text", mdx = false } })
    t.eq("markdown", value.filetypes.md, "defaults are kept")
    t.eq("markdown", filetypes.of_path("notes.txt"))
    t.eq("text", filetypes.of_path("guide.rst"))
    t.eq(nil, filetypes.of_path("page.mdx"))
    for _, bad in ipairs({ { md = "html" }, { [".md"] = "markdown" }, { MD = "markdown" }, { md = true } }) do
      local ok, err = pcall(config.setup, { filetypes = bad })
      t.ok(not ok and tostring(err):find("filetypes", 1, true), tostring(err))
    end
    config.setup({})
  end)

  t.test("links to readable files are documents, other files stay assets", function()
    config.setup({})
    local doc = parser.parse({ "[a](notes.txt) [b](page.mdx) [c](paper.qmd) [d](data.csv) [e](guide.md#x)" })
    local kinds = {}
    for _, link in ipairs(doc.links) do
      kinds[#kinds + 1] = link.kind
    end
    t.eq({ "document", "document", "document", "asset", "document" }, kinds)
  end)

  t.test("plain text keeps its lines and reads nothing as markup", function()
    local lines = {
      "# not a heading",
      "",
      "    indented, not code",
      "* a _plain_ `line` with [brackets](x)",
      "see https://example.com/a for more",
      "| not | a table |",
    }
    local doc = parser.parse(lines, { format = "text" })
    t.eq({}, doc.headings)
    t.eq(1, #doc.links, "only the written-out address is a link")
    local rendered = render(doc, { width = 60 })
    t.eq(lines, rendered.lines)
    t.eq({ 0, 1, 2, 3, 4, 5 }, rendered.row_map)
    local groups = {}
    for _, h in ipairs(rendered.highlights) do
      groups[#groups + 1] = { h.row, h.group, rendered.lines[h.row + 1]:sub(h.start_col + 1, h.end_col) }
    end
    t.eq({ { 4, "MdReadableLink", "https://example.com/a" } }, groups)
    -- Long lines wrap; the same source row keeps both display rows.
    rendered = render(parser.parse({ string.rep("word ", 20) }, { format = "text" }), { width = 30 })
    t.ok(#rendered.lines > 1)
    t.eq(0, rendered.row_map[#rendered.lines])
  end)

  t.test("a text file opens as text and copies its source", function()
    local s = open("notes.txt", { "TITLE", "=====", "", "*not* emphasis", "second line" })
    t.eq("text", s.document.format)
    t.eq({ "TITLE", "=====", "", "*not* emphasis", "second line" }, shown(s))
    vim.api.nvim_win_set_cursor(s.read_win, { 4, 0 })
    vim.cmd("normal! yy")
    t.eq("*not* emphasis\n", vim.fn.getreg('"'))
    t.eq(3, (s.map:to_source(3, 0)))
    cleanup()
  end)

  t.test("txt can be read as Markdown through the option", function()
    local s = open("notes.txt", { "# Title", "", "*real* emphasis" }, { filetypes = { txt = "markdown" } })
    t.eq("markdown", s.document.format)
    t.eq("Title", shown(s)[1])
    t.eq("real emphasis", shown(s)[#shown(s)])
    cleanup()
  end)

  t.test("MDX hides import/export statements and JSX comments, keeps prose and components", function()
    local lines = {
      "---",
      "title: Page",
      "---",
      "import Tabs from '@theme/Tabs'",
      "import { Card } from './card'",
      "",
      "export const meta = {",
      "  title: 'x',",
      "}",
      "",
      "# Title",
      "",
      "{/* a comment",
      "   over two lines */}",
      "",
      "We import nothing here.",
      "export is also just a word mid paragraph.",
      "",
      '<Card title="x" />',
    }
    local doc = parser.parse(lines, { format = "mdx" })
    local types = {}
    for _, block in ipairs(doc.blocks) do
      if block.type ~= "blank" then
        types[#types + 1] = block.type
      end
    end
    t.eq({ "frontmatter", "esm", "esm", "heading", "comment", "paragraph", "paragraph", "paragraph" }, types)
    local text = table.concat(render(doc, { width = 100, heading_rules = false }).lines, "\n")
    t.ok(not text:find("@theme", 1, true) and not text:find("meta", 1, true), text)
    t.ok(not text:find("a comment", 1, true), text)
    t.ok(text:find("We import nothing here. export is also just a word mid paragraph.", 1, true), text)
    t.ok(text:find('<Card title="x" />', 1, true), text)
    -- The same lines read as Markdown keep everything.
    local markdown = table.concat(render(parser.parse(lines), { width = 60 }).lines, "\n")
    t.ok(markdown:find("@theme", 1, true), markdown)
    local s = open("page.mdx", lines)
    t.eq("mdx", s.document.format)
    t.eq("Title", shown(s)[1])
    cleanup()
  end)

  t.test("R Markdown, Quarto and Pandoc chunk headers name their language", function()
    local function language(info)
      return parser.parse({ "```" .. info, "x", "```" }).blocks[1].language
    end
    t.eq("r", language("{r}"))
    t.eq("r", language("{r setup, include=FALSE}"))
    t.eq("python", language("{python}"))
    t.eq("mermaid", language("{mermaid}"))
    t.eq("haskell", language("{.haskell .numberLines}"))
    t.eq("lua", language('lua title="x"'))
    t.eq("lua", language("lua{1,3}"))
    t.eq("", language(""))
    t.eq("", language("{=html}"))
    local s = open("paper.qmd", { "---", "title: Paper", "---", "", "```{python}", "print(1)", "```" })
    t.eq("markdown", s.document.format)
    t.ok(table.concat(shown(s), "\n"):find(" python", 1, true), table.concat(shown(s), "\n"))
    cleanup()
  end)

  t.test("the reader follows :edit to another readable file and closes for others", function()
    local s = open("a.md", { "# A" })
    t.write(dir .. "/b.txt", { "plain *text*" })
    t.write(dir .. "/c.lua", { "return 1" })
    vim.cmd("edit " .. dir .. "/b.txt")
    vim.wait(100, function()
      return s.document.format == "text"
    end)
    t.ok(not s.closed, "a text file is read in the same view")
    t.eq({ "plain *text*" }, shown(s))
    vim.cmd("edit " .. dir .. "/c.lua")
    vim.wait(100, function()
      return s.closed
    end)
    t.ok(s.closed, "other files end the session")
    cleanup()
  end)
end
