local M = {}
local i18n = require("engawa.i18n")
local max_image_response = 16 * 1024 * 1024

local function quote(value)
  return '"' .. value:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\r", "\\r"):gsub("\n", "\\n"):gsub("\t", "\\t") .. '"'
end

local function loopback(url)
  return type(url) == "string"
    and (
      url:match("^http://127%.0%.0%.1:%d+$")
      or url:match("^http://localhost:%d+$")
      or url:match("^http://%[::1%]:%d+$")
    )
end

function M.start(scope, ready, failure)
  local t = i18n.get()
  local command = vim.g.engawa_command or "engawa"
  if type(command) ~= "string" or vim.fn.executable(command) ~= 1 then
    return nil, t.no_command
  end
  if vim.fn.executable("curl") ~= 1 then
    return nil, t.no_curl
  end

  local client, requests = {}, {}
  local job, url, token
  local partial, closed = "", false
  function client.close()
    if closed then
      return
    end
    closed, url, token, partial = true, nil, nil, ""
    for process in pairs(requests) do
      pcall(process.kill, process, 15)
    end
    if job and job > 0 then
      pcall(vim.fn.chanclose, job, "stdin")
    end
  end

  local function failed(message)
    if not closed then
      client.close()
      failure(message)
    end
  end

  local ok
  local args = { command }
  if scope.config then
    vim.list_extend(args, { "--veranda", "private", "--config", scope.config })
  elseif scope.name == "public" then
    vim.list_extend(args, { "--veranda", "public" })
  end
  vim.list_extend(args, { "serve", "--stdio" })
  ok, job = pcall(vim.fn.jobstart, args, {
    env = vim.g.engawa_language ~= nil and { ENGAWA_LANGUAGE = vim.g.engawa_language == "ja" and "ja" or "en" } or nil,
    on_stdout = function(_, data)
      if closed or url or not data or (#data == 1 and data[1] == "") then
        return
      end
      partial = partial .. data[1]
      if #partial > 8192 then
        failed(t.handshake_length)
      elseif #data > 1 then
        local valid, info = pcall(vim.json.decode, partial)
        partial = ""
        if
          not valid
          or type(info) ~= "table"
          or not loopback(info.url)
          or type(info.token) ~= "string"
          or info.token == ""
          or info.token:find("[%s%c]")
        then
          failed(t.bad_handshake)
          return
        end
        url, token = info.url, info.token
        ready()
      end
    end,
    on_exit = function(_, code)
      local hint = scope.name and t.exit_hint or ""
      failed(t.exited:format(code, hint))
    end,
  })
  if not ok or job <= 0 then
    return nil, t.no_job
  end

  function client.request(op, data, callback)
    if closed or not url then
      callback(t.disconnected)
      return
    end
    -- Keep the token and body out of argv and files. @- consumes the rest of
    -- stdin as raw JSON instead of passing it through curl's config-line limit.
    local config = { "header = " .. quote("Authorization: Bearer " .. token) }
    local upload = op == "send" and data and data.rich and data.rich.image
    if data then
      vim.list_extend(config, {
        'header = "Content-Type: application/json"',
        'data-binary = "@-"',
        vim.json.encode(data),
      })
    end
    local args = {
      "curl",
      "-q",
      "--silent",
      "--max-time",
      op == "image" and "120" or upload and "30" or "5",
      "--noproxy",
      "*",
      "--proto",
      "=http",
      "--config",
      "-",
      "--write-out",
      "\\n%{http_code}",
      url .. "/api/" .. op,
    }
    if op == "image" then
      vim.list_extend(args, { "--max-filesize", tostring(max_image_response) })
    end
    local process
    ok, process = pcall(
      vim.system,
      args,
      { stdin = config, text = true },
      vim.schedule_wrap(function(result)
        requests[process] = nil
        if closed then
          return
        end
        local stdout = result.stdout or ""
        local status = stdout:sub(-3)
        if op == "image" and result.code == 28 then
          callback(t.image_timeout)
        elseif op == "image" and (result.code == 63 or #stdout > max_image_response + 4) then
          callback(t.bad_image)
        elseif result.code ~= 0 or stdout:sub(-4, -4) ~= "\n" or not status:match("^%d%d%d$") then
          callback(t.no_api)
        elseif not status:match("^2") then
          local message = t.http:format(status)
          if #stdout > 4 then
            local detail = vim.trim((stdout:sub(1, math.min(#stdout - 4, 1024)):gsub("%c", " ")))
            if detail ~= "" then
              message = message .. ": " .. vim.fn.strcharpart(detail, 0, 256)
            end
          end
          callback(message)
        elseif data and op ~= "image" then
          callback(nil)
        else
          local decoded, state = pcall(vim.json.decode, stdout:sub(1, -5), { luanil = { object = true } })
          if decoded and type(state) == "table" then
            if op == "state" then
              t = i18n.get(state.language)
            end
            callback(nil, state)
          else
            callback(op == "image" and t.bad_image or t.bad_state)
          end
        end
      end)
    )
    if ok then
      requests[process] = true
    else
      callback(t.curl_failed)
    end
  end
  return client
end

return M
