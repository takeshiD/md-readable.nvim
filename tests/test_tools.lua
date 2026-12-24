return function(t)
  local tools = require("md-readable.tools")
  local convert = require("md-readable.image.convert")
  -- Runs fn with only the named executables "installed".
  local function with_executables(names, fn)
    local original = vim.fn.executable
    local installed = {}
    for _, name in ipairs(names) do
      installed[name] = true
    end
    vim.fn.executable = function(name)
      return installed[name] and 1 or 0
    end
    local ok, err = pcall(fn)
    vim.fn.executable = original
    if not ok then
      error(err, 0)
    end
  end

  t.test("optional tools resolve to the first installed candidate", function()
    with_executables({ "convert", "ffmpeg" }, function()
      t.eq("convert", tools.executable("raster"))
      t.eq("convert", tools.executable("svg"))
      t.eq(nil, tools.executable("mmdc"))
    end)
    with_executables({ "rsvg-convert", "magick" }, function()
      t.eq("rsvg-convert", tools.executable("svg"))
      t.eq("magick", tools.executable("raster"))
    end)
    t.ok(not pcall(tools.executable, "nope"), "unknown ids are programming errors")
  end)

  t.test("image conversion takes its command from the optional tools", function()
    with_executables({ "rsvg-convert", "magick" }, function()
      t.eq("rsvg-convert", convert.command("/a/logo.svg", "/tmp/out.png")[1])
      t.eq("magick", convert.command("/a/photo.jpg", "/tmp/out.png")[1])
    end)
    with_executables({ "ffmpeg" }, function()
      t.eq("ffmpeg", convert.command("/a/photo.webp", "/tmp/out.png")[1])
    end)
    with_executables({}, function()
      local args, err = convert.command("/a/logo.svg", "/tmp/out.png")
      t.eq(nil, args)
      t.ok(err:find("rsvg-convert", 1, true), err)
      args, err = convert.command("/a/photo.jpg", "/tmp/out.png")
      t.eq(nil, args)
      t.ok(err:find("ImageMagick", 1, true), err)
    end)
  end)

  t.test("health treats every missing optional tool as information", function()
    require("md-readable.config").setup({})
    local health, reported = vim.health, { ok = {}, info = {}, warn = {}, error = {} }
    vim.health = setmetatable({}, { __index = health })
    vim.health.start = function() end
    for level, list in pairs(reported) do
      vim.health[level] = function(message)
        list[#list + 1] = message
      end
    end
    local ok, err = pcall(with_executables, {}, require("md-readable.health").check)
    vim.health = health
    t.ok(ok, tostring(err))
    t.eq({}, reported.warn)
    t.eq({}, reported.error)
    local text = table.concat(reported.info, "\n")
    for _, tool in ipairs(tools.commands) do
      t.ok(text:find(tool.names[1], 1, true), tool.id .. " is listed")
      t.ok(text:find(tool.without, 1, true), tool.id .. " names its fallback")
    end
  end)

  t.test("plugins are found on the runtime path without loading them", function()
    t.eq("md-readable.tools", tools.plugin({ id = "x", names = { "md-readable.nope", "md-readable.tools" } }))
    t.eq("md-readable.health", tools.plugin({ id = "x", names = { "md-readable.health" } }))
    t.eq(nil, tools.plugin({ id = "x", names = { "md-readable.nope" } }))
  end)
end
