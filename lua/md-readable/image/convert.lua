local M = {}
local cache = require("md-readable.image.cache")
local video_extensions = { mp4 = true, m4v = true, mov = true, webm = true, mkv = true, ogv = true, avi = true }

--- True for a path or URL that names a video file.
---@param path string
---@return boolean
function M.video(path)
  local extension = path:gsub("[?#].*$", ""):lower():match("%.([%w]+)$")
  return video_extensions[extension] == true
end

--- Command writing one frame of a video as PNG. Only ffmpeg extracts it
--- (ImageMagick itself calls ffmpeg for video).
---@param path string
---@param output string
---@param opts? MdReadableConfigImages
---@return string[]? args
---@return string? err
function M.frame(path, output, opts)
  local given = (opts or {}).converter
  local tool = given and vim.fs.basename(given) == "ffmpeg" and given or "ffmpeg"
  if vim.fn.executable(tool) ~= 1 then
    return nil, "install ffmpeg to show the first frame of this video"
  end
  -- A video often opens on a black frame: take a representative early one.
  local filter = "thumbnail=24,scale='min(2048,iw)':-1"
  return { tool, "-nostdin", "-v", "error", "-y", "-i", path, "-frames:v", "1", "-vf", filter, output }
end

---@param path string
---@param output string
---@param opts? MdReadableConfigImages
---@return string[]? args
---@return string? err
function M.command(path, output, opts)
  opts = opts or {}
  if M.video(path) then
    return M.frame(path, output, opts)
  end
  local extension = path:lower():match("%.([%w]+)$")
  local tool = opts.converter
  if not tool then
    for _, candidate in
      ipairs(
        extension == "svg" and { "rsvg-convert", "magick", "convert", "ffmpeg" } or { "magick", "convert", "ffmpeg" }
      )
    do
      if vim.fn.executable(candidate) == 1 then
        tool = candidate
        break
      end
    end
  end
  if not tool or vim.fn.executable(tool) ~= 1 then
    return nil, "install ImageMagick or an image converter to display this format"
  end
  local name = vim.fs.basename(tool)
  if name == "rsvg-convert" then
    return { tool, "--keep-aspect-ratio", "--width", "2048", "--output", output, path }
  end
  if name == "ffmpeg" then
    return {
      tool,
      "-nostdin",
      "-v",
      "error",
      "-y",
      "-i",
      path,
      "-frames:v",
      "1",
      "-vf",
      "scale='min(2048,iw)':-1",
      output,
    }
  end
  if extension == "svg" then
    -- Rasterize the vector at four times its nominal size; at the default
    -- density a small SVG is drawn small and then enlarged into a blur.
    return { tool, "-background", "none", "-density", "384", path .. "[0]", "-resize", "2048x2048>", "PNG:" .. output }
  end
  return { tool, path .. "[0]", "-resize", "2048x2048>", "PNG:" .. output }
end

-- Calls back with a PNG path: the original file, or a cached conversion.
---@param path string
---@param opts? MdReadableConfigImages
---@param callback fun(png:string?,err:string?)
---@return fun() cancel
function M.ensure(path, opts, callback)
  opts = opts or {}
  local identity, stat = cache.identity(path)
  if not identity then
    callback(nil, stat --[[@as string]])
    return function() end
  end
  -- A video is never read into memory: ffmpeg takes the frame from the file.
  local video = M.video(path)
  if not video and stat.size > (opts.max_bytes or 20 * 1024 * 1024) then
    callback(nil, "image exceeds max_bytes")
    return function() end
  end
  local cancelled, process, output = false, nil, nil
  ---@param result? string
  ---@param err? string
  local function finish(result, err)
    if not cancelled then
      callback(result, err)
    end
  end
  ---@param data? string
  ---@param err? string
  local function convert(data, err)
    if not data then
      finish(nil, err)
      return
    end
    if data:sub(1, 8) == "\137PNG\13\10\26\10" then
      finish(path)
      return
    end
    local target, cache_err = cache.path("convert-v2:" .. identity .. ":" .. tostring(opts.converter), ".png", opts)
    if not target then
      finish(nil, cache_err)
      return
    end
    if vim.uv.fs_stat(target) then
      finish(target)
      return
    end
    output = cache.temporary(target)
    local args, command_err = M.command(path, output, opts)
    if not args then
      finish(nil, command_err)
      return
    end
    local ok, result = pcall(vim.system, args, { text = true, timeout = opts.timeout or 30000 }, function(done)
      vim.schedule(function()
        if cancelled then
          cache.remove(output)
          return
        end
        if done.code ~= 0 then
          cache.remove(output)
          finish(nil, done.stderr ~= "" and done.stderr or "image conversion failed")
          return
        end
        local renamed, rename_err = vim.uv.fs_rename(output, target)
        if not renamed then
          cache.remove(output)
          finish(nil, rename_err)
          return
        end
        finish(target)
      end)
    end)
    if ok then
      process = result
    else
      finish(nil, result --[[@as string]])
    end
  end
  local cancel_read = function() end
  if video then
    convert("")
  else
    cancel_read = cache.read(path, opts.max_bytes, convert)
  end
  return function()
    cancelled = true
    cancel_read()
    if process then
      pcall(process.kill, process, 15)
    end
    cache.remove(output)
  end
end

return M
