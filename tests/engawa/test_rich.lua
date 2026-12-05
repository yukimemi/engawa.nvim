local T = MiniTest.new_set()
local api = vim.api
local eq = MiniTest.expect.equality
local key = string.rep("a", 64)
local id = string.rep("b", 64)
local png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aAioAAAAASUVORK5CYII="
local bytes = vim.base64.decode(png)
local max_bytes = 10 * 1024 * 1024

local function with_room(rich, test)
  local client = require("engawa.client")
  local start, open, notify = client.start, vim.ui.open, vim.notify
  local room = { id = "a", name = "Room", history = true }
  local state = {
    room = room.id,
    rooms = { room },
    rich_messages = rich and true or nil,
    messages = {
      {
        id = id,
        sender_key = key,
        author = "Alice",
        text = "source post https://example.test/a (file:///tmp/not-allowed)",
        rich = rich and { image = { mime = "image/png", size = #bytes, hash = string.rep("c", 64) } } or nil,
      },
    },
  }
  local ctx = { sent = {}, fetched = {}, links = {}, paths = {}, drafts = {}, polls = 0 }
  client.start = function(_, ready)
    vim.schedule(ready)
    return {
      close = function() end,
      request = function(op, data, callback)
        if op == "state" then
          ctx.polls = ctx.polls + 1
          callback(nil, vim.deepcopy(state))
        elseif op == "send" then
          ctx.sent[#ctx.sent + 1] = vim.deepcopy(data)
          if ctx.fail_send then
            ctx.fail_send = false
            callback("send failed")
          else
            callback()
          end
        elseif op == "image" then
          ctx.fetched[#ctx.fetched + 1] = data.id
          if ctx.delay_fetch then
            ctx.complete_fetch = callback
          else
            callback(nil, { mime = "image/png", data = png })
          end
        elseif op == "leave" then
          state.room = nil
          callback()
        else
          error("unexpected operation: " .. op)
        end
      end,
    }
  end
  vim.ui.open = function(url)
    ctx.links[#ctx.links + 1] = url
  end
  vim.notify = function() end
  function ctx.keys(text)
    api.nvim_feedkeys(api.nvim_replace_termcodes(text, true, false, true), "mx", false)
  end
  function ctx.select(needle)
    api.nvim_set_current_win(ctx.win)
    for row, text in ipairs(api.nvim_buf_get_lines(ctx.dashboard, 0, -1, false)) do
      local col = text:find(needle, 1, true)
      if col then
        api.nvim_win_set_cursor(ctx.win, { row, col - 1 })
        return
      end
    end
    error("missing message: " .. needle)
  end
  function ctx.prompt(mapping)
    ctx.select("source post")
    ctx.keys(mapping)
    vim.cmd("stopinsert")
    local buf = api.nvim_get_current_buf()
    assert(buf ~= ctx.dashboard, "expected a draft")
    ctx.drafts[buf] = true
    eq(vim.bo[buf].buftype, "nofile")
    eq(vim.bo[buf].swapfile, false)
    eq(vim.bo[buf].undofile, false)
    return buf
  end
  function ctx.submit(text)
    vim.cmd("stopinsert")
    api.nvim_buf_set_lines(0, 0, -1, false, { text })
    ctx.keys("<CR>")
    local buf = api.nvim_get_current_buf()
    if buf ~= ctx.dashboard then
      ctx.drafts[buf] = true
    end
  end
  function ctx.file(data)
    local path = vim.fn.tempname() .. " image.png"
    ctx.paths[#ctx.paths + 1] = path
    if data then
      local fd = assert(vim.uv.fs_open(path, "wx", 384))
      eq(vim.uv.fs_write(fd, data, 0), #data)
      assert(vim.uv.fs_close(fd))
    end
    return path
  end
  function ctx.read(path)
    local fd = assert(vim.uv.fs_open(path, "r", 0))
    local data = assert(vim.uv.fs_read(fd, max_bytes + 1, 0))
    assert(vim.uv.fs_close(fd))
    return data
  end
  local ok, err = xpcall(function()
    require("engawa").open()
    ctx.dashboard = api.nvim_get_current_buf()
    ctx.win = api.nvim_get_current_win()
    assert(vim.wait(1000, function()
      return vim.fn.search("source post", "nw") > 0
    end))
    test(ctx)
  end, debug.traceback)
  vim.cmd("stopinsert")
  for buf in pairs(ctx.drafts) do
    if api.nvim_buf_is_valid(buf) then
      api.nvim_buf_delete(buf, { force = true })
    end
  end
  if ctx.dashboard and api.nvim_buf_is_valid(ctx.dashboard) then
    api.nvim_buf_delete(ctx.dashboard, { force = true })
  end
  for _, path in ipairs(ctx.paths) do
    vim.uv.fs_unlink(path)
  end
  client.start, vim.ui.open, vim.notify = start, open, notify
  assert(ok, err)
end

T["reply, mention and repost keep IDs separate from text and preserve a failed draft"] = function()
  with_room(true, function(ctx)
    local draft = ctx.prompt("r")
    ctx.fail_send = true
    ctx.submit("reply text")
    eq(api.nvim_get_current_buf(), draft)
    eq(api.nvim_buf_get_lines(draft, 0, -1, false), { "reply text" })
    ctx.keys("<CR>")
    eq(api.nvim_get_current_buf(), ctx.dashboard)
    eq(ctx.sent, {
      { text = "reply text", rich = { reply_to = id } },
      { text = "reply text", rich = { reply_to = id } },
    })
    ctx.prompt("@")
    ctx.submit("hello")
    eq(ctx.sent[3], { text = "hello", rich = { mentions = { key } } })
    ctx.prompt("p")
    ctx.submit("")
    eq(ctx.sent[4], { text = "", rich = { repost_of = id } })
  end)
end

T["a room change makes a rich draft stale instead of sending it elsewhere"] = function()
  with_room(true, function(ctx)
    local draft = ctx.prompt("r")
    api.nvim_buf_set_lines(draft, 0, -1, false, { "keep this" })
    local win = api.nvim_get_current_win()
    require("engawa").open("#different")
    eq(api.nvim_get_current_buf(), draft)
    api.nvim_set_current_win(ctx.win)
    ctx.keys("b")
    api.nvim_set_current_win(win)
    ctx.keys("<CR>")
    eq(ctx.sent, {})
    eq(api.nvim_buf_get_lines(draft, 0, -1, false), { "keep this" })
  end)
end

T["links open explicitly under the cursor and only use HTTP or HTTPS"] = function()
  with_room(true, function(ctx)
    ctx.select("file:///tmp")
    ctx.keys("gl")
    eq(ctx.links, {})
    ctx.select("https://example.test/a")
    ctx.keys("gl")
    eq(ctx.links, { "https://example.test/a" })
  end)
end

T["images are bounded, explicitly attached and saved without overwriting"] = function()
  with_room(true, function(ctx)
    local oversized = ctx.file(bytes .. string.rep("x", max_bytes + 1 - #bytes))
    local wrong_type = ctx.file("<svg/>")
    local source = ctx.file(bytes)
    local output = ctx.file()
    local existing = ctx.file("do not replace")
    local path_prompt = ctx.prompt("A")
    ctx.submit(oversized)
    eq(api.nvim_get_current_buf(), path_prompt)
    ctx.submit(wrong_type)
    eq(api.nvim_get_current_buf(), path_prompt)
    eq(ctx.sent, {})
    ctx.submit(source)
    local caption
    assert(vim.wait(1000, function()
      caption = api.nvim_get_current_buf()
      return caption ~= path_prompt and caption ~= ctx.dashboard
    end))
    ctx.drafts[caption] = true
    ctx.submit("")
    eq(ctx.sent, { { text = "", rich = { image = { mime = "image/png", data = png } } } })
    eq(api.nvim_get_current_buf(), ctx.dashboard)

    local save_prompt = ctx.prompt("S")
    ctx.submit(existing)
    eq(ctx.read(existing), "do not replace")
    eq(api.nvim_get_current_buf(), save_prompt)
    ctx.submit(output)
    eq(ctx.read(output), bytes)
    eq(ctx.fetched, { id, id })
    eq(api.nvim_get_current_buf(), ctx.dashboard)
  end)
end

T["the caption composer opens in Insert mode after the path is confirmed from Insert mode"] = function()
  -- Pending mode changes only take effect when the main loop runs, which a test body
  -- never yields to, so drive a child Neovim the way a user would.
  local child = MiniTest.new_child_neovim()
  local source = vim.fn.tempname() .. ".png"
  local fd = assert(vim.uv.fs_open(source, "wx", 384))
  assert(vim.uv.fs_write(fd, bytes, 0) == #bytes)
  assert(vim.uv.fs_close(fd))
  local ok, err = pcall(function()
    child.restart({ "-u", "NONE" })
    child.lua(
      [[
      local key, id = ...
      vim.opt.runtimepath:prepend(vim.fn.getcwd())
      _G.sent = {}
      local state = {
        room = "a",
        rooms = { { id = "a", name = "Room", history = true } },
        rich_messages = true,
        messages = { { id = id, sender_key = key, author = "Alice", text = "source post" } },
      }
      require("engawa.client").start = function(_, ready)
        vim.schedule(ready)
        return {
          close = function() end,
          request = function(op, data, callback)
            if op == "send" then
              _G.sent[#_G.sent + 1] = data
            end
            callback(nil, op == "state" and vim.deepcopy(state) or nil)
          end,
        }
      end
      require("engawa").open()
      assert(vim.wait(1000, function()
        return vim.fn.search("source post", "w") > 0
      end))
    ]],
      { key, id }
    )
    local dashboard = child.api.nvim_get_current_buf()
    child.type_keys("A")
    eq(child.api.nvim_get_mode().mode, "i")
    child.type_keys(source, "<CR>")
    eq(child.api.nvim_get_current_buf() ~= dashboard, true)
    eq(child.api.nvim_get_mode().mode, "i")
    -- Keystrokes typed into the caption are text, not Normal-mode commands like q or <CR>.
    child.type_keys("q")
    eq(child.api.nvim_buf_get_lines(0, 0, -1, false), { "q" })
    eq(child.lua_get("#_G.sent"), 0)
    child.type_keys(" @Al")
    child.lua([[assert(vim.wait(1000, function()
      return vim.fn.pumvisible() == 1
    end))]])
    child.type_keys("<C-n>", "<CR>")
    eq(child.api.nvim_buf_get_lines(0, 0, -1, false), { "q @Alice" })
    child.type_keys("<Esc>", "<CR>")
    eq(child.lua_get("_G.sent[1]"), {
      text = "q @Alice",
      rich = { image = { mime = "image/png", data = png }, mentions = { key } },
    })
  end)
  child.stop()
  os.remove(source)
  assert(ok, err)
end

T["image files accept exactly 10 MiB and reject larger downloaded images"] = function()
  with_room(true, function(ctx)
    local image = require("engawa.image")
    local full = bytes .. string.rep("x", max_bytes - #bytes)
    local source = ctx.file(full)
    local output = ctx.file()
    local rejected = ctx.file()
    local loaded = assert(image.load(source))
    eq(loaded.mime, "image/png")
    eq(image.save(output, loaded), true)
    assert(ctx.read(output) == full, "image bytes changed on save")
    -- 10 MiB and 10 MiB + 1 have the same encoded length. Check the decoded bound too.
    eq(image.save(rejected, { mime = "image/png", data = vim.base64.encode(full .. "x") }), false)
    eq(vim.uv.fs_stat(rejected), nil)
  end)
end

T["metadata does not fetch images until explicitly requested; delayed failures preserve the save draft"] = function()
  with_room(true, function(ctx)
    local rendered = table.concat(api.nvim_buf_get_lines(ctx.dashboard, 0, -1, false), "\n")
    eq(rendered:find("image/png", 1, true) ~= nil, true)
    eq(rendered:find(png, 1, true), nil)
    eq(ctx.fetched, {})
    ctx.delay_fetch = true
    local output = ctx.file()
    local draft = ctx.prompt("S")
    ctx.submit(output)
    eq(ctx.fetched, { id })
    eq(vim.uv.fs_stat(output), nil)
    eq(api.nvim_get_current_buf(), draft)
    local polls = ctx.polls
    assert(
      vim.wait(2500, function()
        return ctx.polls > polls
      end),
      "state polling stopped during image retrieval"
    )
    ctx.complete_fetch("Image unavailable from room peers")
    eq(api.nvim_get_current_buf(), draft)
    eq(api.nvim_buf_get_lines(draft, 0, -1, false), { output })
    eq(vim.uv.fs_stat(output), nil)

    ctx.keys("<CR>")
    eq(ctx.fetched, { id, id })
    ctx.complete_fetch(nil, { mime = "image/png", data = png })
    eq(ctx.read(output), bytes)
    eq(api.nvim_get_current_buf(), ctx.dashboard)
  end)
end

T["discarding a delayed save draft does not write its previous path"] = function()
  with_room(true, function(ctx)
    ctx.delay_fetch = true
    local output = ctx.file()
    ctx.prompt("S")
    ctx.submit(output)
    ctx.keys("q")
    ctx.complete_fetch(nil, { mime = "image/png", data = png })
    eq(vim.uv.fs_stat(output), nil)
    eq(api.nvim_get_current_buf(), ctx.dashboard)
  end)
end

T["typed mention completion uses unique keys and preserves rich drafts"] = function()
  local child = MiniTest.new_child_neovim()
  local first, second, anonymous = string.rep("d", 64), string.rep("e", 64), string.rep("f", 64)
  local participants = {
    { sender_key = key, author = "Alice", text = "source post" },
    { sender_key = first, author = "日本", text = "earlier post" },
    { sender_key = second, author = "日本", text = "same name" },
    { sender_key = first, author = "日本", text = "latest post" },
    { sender_key = anonymous, text = "unnamed post" },
  }
  for index = 0, 8 do
    participants[#participants + 1] = {
      sender_key = string.rep(tostring(index), 64),
      author = "User " .. index,
      text = "another post",
    }
  end
  for index, message in ipairs(participants) do
    message.id = string.format("%064x", index)
  end
  local ok, err = pcall(function()
    child.restart({ "-u", "NONE" })
    child.lua(
      [[
      vim.opt.runtimepath:prepend(vim.fn.getcwd())
      vim.g.engawa_language = "en"
      vim.notify = function() end
      _G.sent = {}
      _G.state = {
        room = "a",
        rooms = { { id = "a", name = "Room", history = true }, { id = "b", name = "Other" } },
        rich_messages = true,
        messages = ...,
      }
      require("engawa.client").start = function(_, ready)
        vim.schedule(ready)
        return {
          close = function() end,
          request = function(op, data, callback)
            if op == "send" then
              _G.sent[#_G.sent + 1] = vim.deepcopy(data)
            end
            callback(nil, op == "state" and vim.deepcopy(state) or nil)
          end,
        }
      end
      require("engawa").open()
      assert(vim.wait(1000, function()
        return vim.fn.search("source post", "w") > 0
      end))
      ]],
      { participants }
    )
    local function items(count)
      if count then
        child.lua(
          [[local count = ...; assert(vim.wait(1000, function()
          return #vim.fn.complete_info({'items'}).items == count
        end))]],
          { count }
        )
      end
      return child.lua_get("vim.fn.complete_info({'items'}).items")
    end
    local function words(count)
      return vim.tbl_map(function(item)
        return item.word
      end, items(count))
    end
    local function accept()
      child.lua([[assert(vim.wait(1000, function()
        return vim.fn.pumvisible() == 1
      end))]])
      child.type_keys("<C-n>", "<CR>")
    end
    local dashboard = child.api.nvim_get_current_buf()
    child.type_keys("i", "hello @")
    eq(#items(13), 13)
    child.type_keys("日")
    local first_label, second_label = "@日本 (" .. first:sub(1, 12) .. ")", "@日本 (" .. second:sub(1, 12) .. ")"
    eq(words(2), { first_label, second_label })
    eq(child.api.nvim_buf_get_lines(0, 0, -1, false), { "hello @日" })
    accept()
    child.type_keys(" again @dd")
    eq(words(1), { first_label })
    child.type_keys("<C-n>", "<C-y>")
    child.type_keys(" @ff")
    eq(#items(1), 1)
    local unnamed_label = items()[1].word
    assert(unnamed_label:find(anonymous:sub(1, 12), 1, true))
    accept()
    child.type_keys(" @Alice", "<C-n>", "<C-e>", "<Esc>", "<CR>")
    eq(child.api.nvim_get_current_buf(), dashboard)
    eq(child.lua_get("_G.sent[1]"), {
      text = "hello " .. first_label .. " again " .. first_label .. " " .. unnamed_label .. " @Alice",
      rich = { mentions = { first, anonymous } },
    })

    -- The selected-post action can add more participants to its existing key.
    child.lua([[vim.fn.search("source post", "w")]])
    child.type_keys("@", "@ee")
    accept()
    child.type_keys("<Esc>", "<CR>")
    eq(child.lua_get("_G.sent[2]"), {
      text = second_label,
      rich = { mentions = { key, second } },
    })

    child.lua([[vim.fn.search("source post", "w")]])
    child.type_keys("r", "@dd")
    accept()
    child.type_keys("<Esc>", "<CR>")
    eq(child.lua_get("_G.sent[3]"), {
      text = first_label,
      rich = { reply_to = participants[1].id, mentions = { first } },
    })

    child.type_keys("i")
    local expected_keys = {}
    for index = 0, 7 do
      child.type_keys("@" .. index)
      eq(#items(1), 1)
      accept()
      child.type_keys(" ")
      expected_keys[#expected_keys + 1] = string.rep(tostring(index), 64)
    end
    child.type_keys("@8")
    eq(#items(), 0)
    -- Remove one accepted mention from the full draft, then fill its slot.
    child.type_keys("<Esc>", "0", "d2W", "A")
    child.type_keys("<BS>", "<BS>", "@8")
    eq(#items(1), 1)
    accept()
    table.remove(expected_keys, 1)
    expected_keys[#expected_keys + 1] = string.rep("8", 64)
    child.type_keys("<Esc>", "<CR>")
    eq(child.lua_get("_G.sent[4].rich.mentions"), expected_keys)

    child.type_keys("i", "@Alice")
    accept()
    child.type_keys("<Esc>", "0", "D", "i", "plain text", "<Esc>", "<CR>")
    eq(child.lua_get("_G.sent[5]"), { text = "plain text" })

    child.type_keys("i", "keep @ee")
    accept()
    child.type_keys("<Esc>")
    local draft = child.api.nvim_get_current_buf()
    child.lua([[_G.state.room = "b"; _G.state.messages = {}]])
    child.lua(
      [[local dashboard = ...
    assert(vim.wait(2500, function()
      local text = table.concat(vim.api.nvim_buf_get_lines(dashboard, 0, -1, false), "\n")
      return text:find("#Other", 1, true) ~= nil
    end))]],
      { dashboard }
    )
    child.type_keys("<CR>")
    eq(child.api.nvim_get_current_buf(), draft)
    eq(child.api.nvim_buf_get_lines(draft, 0, -1, false), { "keep " .. second_label })
    eq(child.lua_get("#_G.sent"), 5)
  end)
  child.stop()
  assert(ok, err)
end

T["older nodes keep the text composer and do not expose rich mappings"] = function()
  with_room(false, function(ctx)
    local mappings = {}
    for _, mapping in ipairs(api.nvim_buf_get_keymap(ctx.dashboard, "n")) do
      mappings[mapping.lhs] = true
    end
    for _, keycode in ipairs({ "r", "@", "p", "A", "S", "gl" }) do
      eq(mappings[keycode], nil)
    end
    ctx.prompt("i")
    ctx.submit("plain @Alice")
    eq(ctx.sent, { { text = "plain @Alice" } })
  end)
end

return T
