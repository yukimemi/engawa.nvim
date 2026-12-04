local M = {}
local uv = vim.uv
local max_bytes = 10 * 1024 * 1024

local function mime(data)
  if data:sub(1, 8) == "\137PNG\r\n\26\n" then
    return "image/png"
  elseif data:sub(1, 3) == "\255\216\255" then
    return "image/jpeg"
  elseif data:sub(1, 6) == "GIF87a" or data:sub(1, 6) == "GIF89a" then
    return "image/gif"
  elseif data:sub(1, 4) == "RIFF" and data:sub(9, 12) == "WEBP" then
    return "image/webp"
  end
end

function M.load(path)
  if path:find("%c") then
    return
  end
  path = vim.fs.normalize(path)
  local stat = uv.fs_stat(path)
  if not stat or stat.type ~= "file" or stat.size > max_bytes then
    return
  end
  local fd = uv.fs_open(path, "r", 0)
  if not fd then
    return
  end
  local data = uv.fs_read(fd, max_bytes + 1, 0)
  uv.fs_close(fd)
  if not data or #data > max_bytes then
    return
  end
  local kind = mime(data)
  if kind then
    return { mime = kind, data = vim.base64.encode(data) }
  end
end

function M.save(path, image)
  if
    path:find("%c")
    or type(image) ~= "table"
    or type(image.data) ~= "string"
    or #image.data > 4 * math.ceil(max_bytes / 3)
  then
    return false
  end
  local valid, data = pcall(vim.base64.decode, image.data)
  local kind = valid and type(data) == "string" and mime(data)
  if not kind or #data > max_bytes or kind ~= image.mime then
    return false
  end
  -- O_EXCL makes the no-overwrite guarantee atomic, including for symlinks.
  path = vim.fs.normalize(path)
  local fd = uv.fs_open(path, "wx", 384)
  if not fd then
    return false
  end
  local written = uv.fs_write(fd, data, 0)
  local closed = uv.fs_close(fd)
  if written ~= #data or not closed then
    uv.fs_unlink(path)
    return false
  end
  return true
end

return M
