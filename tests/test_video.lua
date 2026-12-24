return function(t)
  local parse = require("md-readable.document.parser").parse
  local render = require("md-readable.reader.render").render
  local convert = require("md-readable.image.convert")
  local source_map = require("md-readable.reader.source_map")

  t.test("video files are recognized by extension", function()
    for _, path in ipairs({ "a.mp4", "/x/Demo.WEBM", "https://e.org/v/clip.mov?raw=1#t=3", "b.m4v" }) do
      t.ok(convert.video(path), path)
    end
    for _, path in ipairs({ "a.png", "a.svg", "a.gif", "mp4", "a.mp4.png" }) do
      t.ok(not convert.video(path), path)
    end
  end)

  t.test("video links read as [Video: ...] and reserve media rows like images", function()
    local source = {
      "![Demo run](media/demo.mp4)",
      "",
      '<video src="media/tour.webm" controls></video>',
      "",
      '<video src="https://e.org/clip.mp4" title="Clip &amp; notes"></video> and ![pic](a.png)',
    }
    local doc = parse(source)
    t.eq({ "video", "video", "video" }, { doc.links[1].media, doc.links[2].media, doc.links[3].media })
    t.eq(nil, doc.links[4].media)
    t.eq({ "image", "media/tour.webm", "tour.webm" }, { doc.links[2].kind, doc.links[2].target, doc.links[2].text })
    local reserved = {}
    local value = render(doc, {
      width = 80,
      media = {
        reserve = function(descriptor)
          reserved[#reserved + 1] = descriptor.path
          return 1
        end,
      },
    })
    t.eq("[Video: Demo run]", value.lines[1])
    t.ok(vim.tbl_contains(value.lines, "[Video: tour.webm]"), table.concat(value.lines, "|"))
    t.ok(vim.tbl_contains(value.lines, "[Video: Clip & notes] and [Image: pic]"), table.concat(value.lines, "|"))
    t.eq({ "media/demo.mp4", "media/tour.webm", "https://e.org/clip.mp4", "a.png" }, reserved)
    local map = source_map.new(source, value)
    local row = vim.fn.index(value.lines, "[Video: tour.webm]")
    t.eq(source[3], map:copy(row, 0, row, #value.lines[row + 1], "char"), "the label copies the whole tag")
    local _, col = map:to_source(row, #"[Video: ")
    t.eq(source[3]:find("tour.webm", 1, true) - 1, col)
  end)

  t.test("a video needs ffmpeg; an SVG is rasterized at a higher density", function()
    local original = vim.fn.executable
    local present = {}
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.fn.executable = function(name)
      return present[name] and 1 or 0
    end
    local ok, err = pcall(function()
      present = { magick = true }
      local args, message = convert.command("/x/demo.mp4", "/tmp/out.png", {})
      t.eq(nil, args)
      t.eq("install ffmpeg to show the first frame of this video", message)
      local svg = convert.command("/x/logo.svg", "/tmp/out.png", {})
      t.eq({ "magick", "-background", "none", "-density", "384", "/x/logo.svg[0]" }, vim.list_slice(svg, 1, 6))
      t.eq({ "magick", "/x/a.webp[0]" }, vim.list_slice(convert.command("/x/a.webp", "/tmp/out.png", {}), 1, 2))
      present = { magick = true, ffmpeg = true, ["rsvg-convert"] = true }
      local video = convert.command("/x/demo.mp4", "/tmp/out.png", {})
      t.eq("ffmpeg", video[1])
      t.ok(table.concat(video, " "):find("thumbnail=24,scale=", 1, true), table.concat(video, " "))
      t.eq(
        "ffmpeg",
        convert.command("/x/demo.mp4", "/tmp/out.png", { converter = "magick" })[1],
        "magick cannot read video alone"
      )
      t.eq("rsvg-convert", convert.command("/x/logo.svg", "/tmp/out.png", {})[1])
    end)
    vim.fn.executable = original
    t.ok(ok, tostring(err))
  end)

  t.test("a video without ffmpeg reserves no rows and says why", function()
    local api = require("md-readable")
    local sessions = require("md-readable.reader.session")
    local image = require("md-readable.providers.image")
    local dir = t.tempdir()
    t.write(dir .. "/demo.mp4", { "not really a video" })
    t.write(dir .. "/doc.md", { "![Demo](demo.mp4)" })
    api.setup({ images = { enable = true, converter = "md-readable-no-such-ffmpeg" }, debounce = 0 })
    vim.cmd.edit(dir .. "/doc.md")
    local s = api.open("vert")
    local original = vim.fn.executable
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.fn.executable = function(name)
      return name == "ffmpeg" and 0 or original(name)
    end
    local reason = image.unavailable(s, { kind = "image", path = "demo.mp4" })
    local missing = image.unavailable(s, { kind = "image", path = "gone.mp4" })
    vim.fn.executable = original
    t.eq("install ffmpeg to show the first frame of this video", reason)
    t.ok(missing and missing ~= reason, "a missing file is reported as missing")
    local read = vim.api.nvim_buf_get_lines(s.read_buf, 0, -1, false)
    t.eq("[Video: Demo]", read[1])
    sessions.close(s)
    vim.cmd("silent! only!")
    api.setup({})
  end)
end
