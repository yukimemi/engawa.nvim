local T = MiniTest.new_set()
local eq = MiniTest.expect.equality
local uv = vim.uv

T["curl carries a maximum-size image in both directions without truncating JSON"] = function()
  local image = {
    mime = "image/png",
    data = vim.base64.encode("\137PNG\r\n\26\n" .. string.rep("x", 10 * 1024 * 1024 - 8)),
  }
  local upload = { text = 'caption\n"quoted" \\ @file', rich = { image = image } }
  local responses = {
    ["/api/send"] = { status = "204 No Content", body = "" },
    ["/api/image"] = { status = "200 OK", body = vim.json.encode(image) },
  }
  local requests, sockets = {}, {}
  local listener = assert(uv.new_tcp())
  local jobstart, chanclose, command = vim.fn.jobstart, vim.fn.chanclose, vim.g.engawa_command
  local client
  local ok, err = xpcall(function()
    assert(listener:bind("127.0.0.1", 0))
    assert(listener:listen(4, function(accept_error)
      assert(not accept_error, accept_error)
      local socket = assert(uv.new_tcp())
      sockets[#sockets + 1] = socket
      assert(listener:accept(socket))
      local header, path, length = "", nil, nil
      local chunks, size = {}, 0
      socket:read_start(function(read_error, chunk)
        if read_error or not chunk then
          socket:close()
          return
        end
        if not length then
          header = header .. chunk
          local first, last = header:find("\r\n\r\n", 1, true)
          if not first then
            return
          end
          chunk, header = header:sub(last + 1), header:sub(1, first - 1)
          path = header:match("^%S+ (%S+)")
          length = tonumber(header:lower():match("\r\ncontent%-length: (%d+)")) or 0
          if header:lower():find("expect: 100-continue", 1, true) then
            socket:write("HTTP/1.1 100 Continue\r\n\r\n")
          end
        end
        chunks[#chunks + 1] = chunk
        size = size + #chunk
        if size >= length then
          socket:read_stop()
          requests[path] = { header = header, body = table.concat(chunks) }
          local response = responses[path]
          socket:write({
            "HTTP/1.1 "
              .. response.status
              .. "\r\nContent-Length: "
              .. #response.body
              .. "\r\nConnection: close\r\n\r\n",
            response.body,
          }, function()
            if not socket:is_closing() then
              socket:close()
            end
          end)
        end
      end)
    end))
    local info = { url = "http://127.0.0.1:" .. listener:getsockname().port, token = "test-token" }
    vim.g.engawa_command = "curl"
    vim.fn.jobstart = function(_, opts)
      vim.schedule(function()
        opts.on_stdout(1, { vim.json.encode(info), "" })
      end)
      return 1
    end
    vim.fn.chanclose = function() end
    local ready = false
    client = assert(require("engawa.client").start({}, function()
      ready = true
    end, error))
    assert(vim.wait(1000, function()
      return ready
    end))
    local function request(op, data)
      local done, failure, value
      client.request(op, data, function(errmsg, result)
        failure, value, done = errmsg, result, true
      end)
      assert(
        vim.wait(6000, function()
          return done
        end),
        "local curl transfer timed out"
      )
      return failure, value
    end
    eq(request("send", upload), nil)
    local sent = requests["/api/send"]
    assert(sent.header:lower():find("authorization: bearer test-token", 1, true))
    local decoded = vim.json.decode(sent.body)
    eq(decoded.text, upload.text)
    eq(decoded.rich.image.mime, image.mime)
    assert(decoded.rich.image.data == image.data, "large upload data changed")
    local failure, result = request("image", { id = "post" })
    eq(failure, nil)
    eq(result.mime, image.mime)
    assert(result.data == image.data, "large download data changed")
    responses["/api/image"] = { status = "404 Not Found", body = "image unavailable from room peers" }
    failure, result = request("image", { id = "post" })
    eq(result, nil)
    assert(failure:find("404", 1, true) and failure:find("image unavailable from room peers", 1, true))
  end, debug.traceback)
  if client then
    client.close()
  end
  vim.fn.jobstart, vim.fn.chanclose, vim.g.engawa_command = jobstart, chanclose, command
  for _, socket in ipairs(sockets) do
    if not socket:is_closing() then
      socket:close()
    end
  end
  listener:close()
  assert(ok, err)
end

return T
