local api = vim.api
local M, current = {}, nil

local function private_buffer()
  local buf = api.nvim_create_buf(false, true)
  local bo = vim.bo[buf]
  bo.buftype, bo.bufhidden = "nofile", "wipe"
  bo.swapfile, bo.undofile, bo.modeline = false, false, false
  bo.undolevels = -1
  return buf
end

local function map(buf, mode, key, callback, desc)
  vim.keymap.set(mode, key, callback, { buffer = buf, silent = true, nowait = true, desc = desc })
end

local function policy(history)
  return history and "あとから読める · 直近7日・最大200件" or "その場だけ · 履歴なし"
end

local function line(text)
  return (text:gsub("%c", " "))
end

local function render(s)
  if s ~= current then
    return
  end
  local rows, targets, keys = {}, {}, {}
  local function add(text, target, key)
    rows[#rows + 1] = text
    if target then
      targets[#rows] = { item = target, key = key }
      keys[key] = #rows
    end
  end
  local state = s.state
  add("  engawa  /  縁側")
  add("  " .. line(s.offline or (state and state.status) or "ローカルノードを起動中…"))
  if s.error then
    add("  ! " .. line(s.error))
  end
  add("")
  if state and state.room then
    local room
    for _, value in ipairs(state.rooms) do
      if value.id == state.room then
        room = value
        break
      end
    end
    add(room and ("  #" .. line(room.name) .. "  /  " .. policy(room.history)) or "  現在の部屋")
    add("  i 発言を書く   x 自分の発言を取り消す   b 退室   q 閉じる")
    add("")
    add("  この端末に届いた発言")
    if #state.messages == 0 then
      add("  まだ発言は届いていません。")
    end
    for _, message in ipairs(state.messages) do
      local author = line(message.author or "名無しさん")
      for i, part in ipairs(vim.split(message.text, "\n", { plain = true })) do
        local prefix = i == 1 and ((message.mine and "自分 │ " or "     │ ") .. author .. " │ ")
          or "       │ "
        add(prefix .. line(part), message, message.id .. ":" .. i)
      end
    end
  else
    add("  公開ロビー  /  履歴の設定を見て部屋を選んでください。")
    add("  <Enter> 入室   c 部屋を作る   q 閉じる")
    add("")
    if state and #state.rooms == 0 then
      add("  まだ部屋は見つかっていません。c で新しく作れます。")
    end
    for _, room in ipairs(state and state.rooms or {}) do
      add(
        "  #" .. line(room.name) .. "  /  " .. policy(room.history) .. (room.active and "  /  最近活動あり" or ""),
        room,
        room.id
      )
    end
  end

  local old = s.rows
  local head, tail = 0, 0
  while head < #old and head < #rows and old[head + 1] == rows[head + 1] do
    head = head + 1
  end
  while tail < #old - head and tail < #rows - head and old[#old - tail] == rows[#rows - tail] do
    tail = tail + 1
  end
  if head < #old or head < #rows then
    local cursors = {}
    for _, win in ipairs(vim.fn.win_findbuf(s.buf)) do
      local pos = api.nvim_win_get_cursor(win)
      local target = s.targets[pos[1]]
      if target and keys[target.key] then
        cursors[win] = { keys[target.key], pos[2] }
      end
    end
    vim.bo[s.buf].modifiable = true
    api.nvim_buf_set_lines(s.buf, head, #old - tail, false, vim.list_slice(rows, head + 1, #rows - tail))
    vim.bo[s.buf].modified, vim.bo[s.buf].modifiable = false, false
    for win, pos in pairs(cursors) do
      if api.nvim_win_get_cursor(win)[1] ~= pos[1] then
        api.nvim_win_set_cursor(win, pos)
      end
    end
  end
  s.rows, s.targets = rows, targets
end

local function close_draft(buf)
  if api.nvim_buf_is_valid(buf) then
    if api.nvim_get_current_buf() == buf then
      vim.cmd("stopinsert")
    end
    api.nvim_buf_delete(buf, { force = true })
  end
end
local function refresh(s)
  if current ~= s or not s.ready or s.reading or s.writing then
    return
  end
  local epoch = s.epoch
  s.reading = true
  s.client.request("state", nil, function(err, state)
    if current ~= s then
      return
    end
    s.reading = false
    if s.epoch ~= epoch then
      refresh(s)
      return
    end
    local changed = err ~= s.offline or (not err and not vim.deep_equal(s.state, state))
    s.synced, s.offline = not err, err
    if not err then
      if s.state and s.state.room ~= state.room and s.draft then
        close_draft(s.draft)
      end
      s.state = state
    end
    if changed then
      render(s)
    end
  end)
end

local function act(s, op, data, done)
  if s ~= current or not s.synced or s.writing then
    return
  end
  s.writing, s.synced, s.epoch, s.error = true, false, s.epoch + 1, nil
  s.client.request(op, data, function(err)
    if current ~= s then
      return
    end
    s.writing, s.error = false, err
    if not err and done then
      done()
    end
    render(s)
    refresh(s)
  end)
end

local function draft(s, title, submit, multiline)
  if current ~= s then
    return
  end
  if s.draft and api.nvim_buf_is_valid(s.draft) then
    local win = vim.fn.bufwinid(s.draft)
    if win ~= -1 then
      api.nvim_set_current_win(win)
    end
    return
  end
  local buf = private_buffer()
  s.draft = buf
  local width = math.max(1, math.min(64, vim.o.columns - 4))
  local height = math.max(1, math.min(multiline and 4 or 1, vim.o.lines - 5))
  api.nvim_open_win(buf, true, {
    relative = "editor",
    style = "minimal",
    border = "rounded",
    title = title,
    width = width,
    height = height,
    row = math.floor((vim.o.lines - height) / 2) - 1,
    col = math.floor((vim.o.columns - width) / 2) - 1,
  })
  local function accept()
    local text = table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), multiline and "\n" or " ")
    if text:find("%S") then
      local tick = api.nvim_buf_get_changedtick(buf)
      submit(text, function()
        if api.nvim_buf_is_valid(buf) and api.nvim_buf_get_changedtick(buf) == tick then
          close_draft(buf)
        end
      end)
    end
  end
  map(buf, { "n", "i" }, "<CR>", accept, "確定する")
  if multiline then
    map(buf, "i", "<C-j>", "<CR>", "改行する")
  end
  map(buf, "n", "q", function()
    close_draft(buf)
  end, "下書きを捨てる")
  vim.cmd("startinsert")
end

local function cleanup(s)
  if current ~= s then
    return
  end
  current = nil
  if s.client then
    s.client.close()
  end
  if s.timer then
    vim.fn.timer_stop(s.timer)
  end
  if s.draft then
    -- BufWipeout disallows switching buffers inside its handler.
    vim.schedule(function()
      close_draft(s.draft)
    end)
  end
  api.nvim_del_augroup_by_id(s.group)
end

function M.open()
  if current then
    local wins = vim.fn.win_findbuf(current.buf)
    if #wins > 0 then
      api.nvim_set_current_win(wins[1])
    end
    return
  end
  local buf = private_buffer()
  vim.cmd("botright split")
  api.nvim_win_set_buf(0, buf)
  local wo = vim.wo
  wo.number, wo.relativenumber, wo.spell = false, false, false
  wo.wrap, wo.linebreak, wo.cursorline = true, true, true
  wo.signcolumn, wo.foldmethod, wo.foldenable = "no", "manual", false
  local s = {
    buf = buf,
    rows = { "" },
    targets = {},
    epoch = 0,
    group = api.nvim_create_augroup("EngawaSession", { clear = true }),
  }
  current = s
  api.nvim_create_autocmd("BufWipeout", {
    group = s.group,
    buffer = buf,
    callback = function()
      cleanup(s)
    end,
  })
  api.nvim_create_autocmd("VimLeavePre", {
    group = s.group,
    callback = function()
      cleanup(s)
    end,
  })
  map(buf, "n", "q", function()
    local ok = pcall(api.nvim_win_close, 0, false)
    if not ok then
      api.nvim_buf_delete(buf, { force = true })
    end
  end, "縁側を閉じる")
  map(buf, "n", "<CR>", function()
    local t = s.targets[api.nvim_win_get_cursor(0)[1]]
    if t and not s.state.room then
      act(s, "join", { id = t.item.id })
    end
  end, "選んだ部屋に入る")
  map(buf, "n", "c", function()
    if not s.synced or s.state.room then
      return
    end
    vim.ui.select(
      { false, true },
      { prompt = "部屋の履歴（変更不可）", format_item = policy },
      function(history)
        if history == nil or current ~= s or s.state.room then
          return
        end
        draft(s, " 部屋の名前 · Enter 作成 ", function(name, accepted)
          if not s.state.room then
            act(s, "rooms", { name = vim.trim(name), history = history }, accepted)
          end
        end, false)
      end
    )
  end, "履歴設定を選んで部屋を作る")
  map(buf, "n", "i", function()
    if not s.synced or not s.state.room then
      return
    end
    local room = s.state.room
    draft(s, " 発言 · Enter 送信 / Ctrl-J 改行 ", function(text, accepted)
      if s.state.room == room then
        act(s, "send", { text = text }, accepted)
      end
    end, true)
  end, "発言を書く")
  map(buf, "n", "b", function()
    if s.state and s.state.room then
      act(s, "leave", vim.empty_dict())
    end
  end, "退室してロビーに戻る")
  map(buf, "n", "x", function()
    local t = s.targets[api.nvim_win_get_cursor(0)[1]]
    if t and s.state.room and t.item.mine then
      act(s, "retract", { id = t.item.id })
    end
  end, "自分の発言を取り消す")
  render(s)
  local function failure(err)
    if current == s then
      s.synced, s.ready, s.offline = false, false, err
      render(s)
    end
  end
  local client, err = require("engawa.client").start(function()
    s.ready = true
    vim.schedule(function()
      refresh(s)
    end)
  end, failure)
  s.client = client
  if err then
    failure(err)
  else
    s.timer = vim.fn.timer_start(1500, function()
      refresh(s)
    end, { ["repeat"] = -1 })
  end
end

return M
