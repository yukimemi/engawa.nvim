-- ENGAWA_BIN=<integrated binary> nvim --headless -u NONE -l tests/navigation.lua
local api = vim.api
local root = vim.fn.tempname()
local fixture, dashboard

local function text()
  return table.concat(api.nvim_buf_get_lines(dashboard, 0, -1, false), "\n")
end

local function until_true(description, predicate, timeout)
  if not vim.wait(timeout or 12000, predicate, 40) then
    error(description .. (dashboard and api.nvim_buf_is_valid(dashboard) and ("\n" .. text()) or ""))
  end
end

local function shows(value)
  return text():find(value, 1, true) ~= nil
end

local function visible(value)
  until_true("dashboard did not show " .. value, function()
    return shows(value)
  end)
end

local function has_line(exact)
  for _, value in ipairs(api.nvim_buf_get_lines(dashboard, 0, -1, false)) do
    if value == exact then
      return true
    end
  end
  return false
end

local function count_line(exact)
  local count = 0
  for _, value in ipairs(api.nvim_buf_get_lines(dashboard, 0, -1, false)) do
    if value == exact then
      count = count + 1
    end
  end
  return count
end

local function shows_room(name)
  return has_line("  #" .. name)
end

local function visible_room(name)
  until_true("dashboard did not show room #" .. name, function()
    return shows_room(name)
  end)
end

local function on_room(name)
  for row, value in ipairs(api.nvim_buf_get_lines(dashboard, 0, -1, false)) do
    if value == "  #" .. name then
      api.nvim_win_set_cursor(0, { row, 0 })
      return
    end
  end
  error("missing room row: #" .. name)
end

local function room(name)
  until_true("dashboard did not enter " .. name, function()
    return shows_room(name) and shows("この端末に届いた発言") and not shows("を探しています…")
  end)
end

local function keys(s)
  api.nvim_feedkeys(api.nvim_replace_termcodes(s, true, false, true), "mx", false)
end

local function enter(command)
  vim.cmd(command)
  dashboard = api.nvim_get_current_buf()
end

local function session_with_args(expected)
  local latest
  for _, chan in ipairs(api.nvim_list_chans()) do
    if chan.argv and chan.argv[#chan.argv] == "--stdio" and (not latest or chan.id > latest.id) then
      latest = chan
    end
  end
  return latest and vim.deep_equal(vim.list_slice(latest.argv, 2), expected)
end

local pending

local function capture_menus()
  vim.ui.select = function(items, opts, callback)
    assert(not pending, "unexpected second menu")
    pending = { items = items, opts = opts, callback = callback }
  end
end

local function pick(label)
  local menu = assert(pending, "expected menu for " .. label)
  pending = nil
  for _, item in ipairs(menu.items) do
    if (menu.opts.format_item and menu.opts.format_item(item) or item) == label then
      menu.callback(item)
      return
    end
  end
  error("missing menu action: " .. label)
end

local function on_row(needle)
  for row, value in ipairs(api.nvim_buf_get_lines(dashboard, 0, -1, false)) do
    if value:find(needle, 1, true) then
      api.nvim_win_set_cursor(0, { row, 0 })
      return
    end
  end
  error("missing dashboard row: " .. needle)
end

local function submit(value)
  assert(api.nvim_get_current_buf() ~= dashboard, "expected a private scratch input")
  api.nvim_buf_set_lines(0, 0, -1, false, { value })
  keys("<Esc><CR>")
  until_true("accepted draft did not close", function()
    return api.nvim_get_current_buf() == dashboard
  end)
end

local function moderation(request)
  local name = "moderation fixture"
  local match, other_case, other_char = "subject: A.b", "subject: a.b", "subject: Axb"
  request("rooms", { name = name, history = true })
  for _, body in ipairs({ match, other_case, other_char }) do
    request("send", { text = body })
  end
  local state = request("state")
  local sender = state.messages[1].sender_key
  assert(#sender == 64 and sender:match("^[0-9a-f]+$"))
  local command = "Engawa home #" .. state.room
  enter(command)
  room(name)
  visible(match)
  visible(other_case)
  visible(other_char)
  capture_menus()
  local function on_message(body)
    on_row(body)
    keys("m")
  end
  local function hidden(body)
    until_true("dashboard still showed " .. body, function()
      return not shows(body)
    end)
  end

  keys("i")
  submit("my unrelated post")
  visible("my unrelated post")
  on_message("my unrelated post")
  assert(not pending, "own posting key was selectable")
  on_message(match)
  assert(pending.opts.prompt:find(sender, 1, true))
  pick("ミュート")
  hidden(match)
  assert(shows("my unrelated post") and not shows(other_case), "mute did not target just the fixture key")
  keys("M")
  pick("ミュートを解除: " .. sender)
  visible(match)

  on_message(match)
  pick("ブロック")
  pick("キャンセル")
  assert(shows(match))
  on_message(match)
  pick("ブロック")
  local stale = pending
  pending = nil
  vim.keymap.del("n", "m", { buffer = dashboard })
  vim.keymap.del("n", "c", { buffer = dashboard })
  keys("b")
  visible("<Enter> 入室")
  assert(vim.fn.maparg("c", "n") == "", "leaving the room rebound an unrelated dashboard key")
  assert(vim.fn.maparg("M", "n") == "", "moderation key leaked outside a room")
  enter(command)
  room(name)
  visible(match)
  stale.callback("ブロック")
  on_message(match)
  pick("ブロック")
  assert(pending.opts.prompt:find(sender, 1, true))
  pick("ブロック")
  hidden(match)
  assert(shows("my unrelated post"))
  keys("M")
  pick("ブロックを解除: " .. sender)
  visible(match)

  keys("M")
  pick("フィルターする語句を追加")
  submit("  A.b  ")
  hidden(match)
  assert(shows(other_case) and shows(other_char), "word filter was not literal and case-sensitive")
  assert(#request("state").moderation.words == 0, "word filter reached the other profile")
  local sibling = "other moderation room"
  request("rooms", { name = sibling, history = true })
  enter("Engawa #" .. sibling)
  room(sibling)
  keys("M")
  assert(pending and #pending.items == 1, "word filter leaked into another room")
  pending.callback(nil)
  pending = nil
  enter("Engawa public #雑談")
  room("雑談")
  enter(command)
  room(name)
  visible(other_case)
  assert(not shows(match), "word filter was lost on restart")
  keys("M")
  pick("語句を削除: A.b")
  visible(match)
end

local function preferences(request)
  local name, alias, renamed = "reading room", "作業用", "new official name"
  request("rooms", { name = name, history = false })
  local other = request("state").room
  enter("Engawa home #" .. other)
  room(name)
  keys("b")
  visible("<Enter> 入室")
  request("rooms", { name = name, history = true })
  local id = request("state").room
  assert(other ~= id)
  local post = "preserve this post across a room block"
  request("send", { text = post })

  local function menu(action)
    keys("P")
    assert(pending.opts.prompt:find(id, 1, true), "personal settings targeted the wrong room")
    pick(action)
  end
  capture_menus()
  local command = "Engawa home #" .. id
  enter(command)
  room(name)
  visible(post)
  visible("P 自分の表示設定")
  assert(not shows("R 部屋名を変更"))
  keys("RD")
  assert(api.nvim_get_current_buf() == dashboard and not pending, "non-owner got a management action")
  menu("自分用の別名を設定")
  submit(alias)
  room(alias)
  visible("正式名: " .. name)
  local owner = request("state")
  assert(owner.room == id)
  for _, entry in ipairs(owner.rooms) do
    if entry.id == id then
      assert(entry.name == name and not entry.alias, "private alias reached the owner")
    end
  end
  menu("部屋をミュート")
  visible("ミュート中")
  assert(shows(post) and not shows("R 部屋名を変更"), "mute changed the joined room")
  keys("b")
  visible("<Enter> 入室")
  visible_room(name)
  assert(not shows_room(alias), "muted room visible in ordinary list")
  enter("Engawa #" .. name)
  visible("同名の部屋")
  assert(shows(id) and shows(other), "a hidden match was silently ignored")
  keys("H")
  visible("この縁側で非表示の部屋")
  on_room(alias)
  assert(not shows_room(name) and not shows("最近活動あり"))
  keys("<CR>")
  room(alias)
  visible(post)
  request("rename", { id = id, name = renamed })
  visible("正式名: " .. renamed)
  menu("部屋をブロック")
  local stale = pending
  pending = nil
  keys("b")
  visible("<Enter> 入室")
  request("rename", { id = other, name = alias })
  visible_room(alias)
  enter("Engawa #" .. alias)
  visible("同名の部屋")
  assert(shows(id) and shows(other), "an official name shadowed a local alias")
  request("rename", { id = other, name = name })
  visible_room(name)
  enter("Engawa #" .. alias)
  room(alias)
  stale.callback("部屋をブロック")
  menu("部屋をブロック")
  pick("キャンセル")
  room(alias)
  menu("部屋をブロック")
  pick("部屋をブロック")
  visible("<Enter> 入室")
  assert(not shows(post) and not shows_room(alias), "block did not leave and hide the room")
  enter("Engawa #" .. id)
  visible("ブロック中の部屋です")
  assert(not shows("この端末に届いた発言"), "direct ID bypassed a block")

  fixture.close()
  keys("q")
  enter(command)
  visible("ブロック中の部屋です")
  keys("H")
  visible("この縁側で非表示の部屋")
  on_room(alias)
  assert(shows("ブロック中") and not shows("最近活動あり"))
  keys("<CR>")
  visible("ブロック中の部屋です")
  assert(not shows("この端末に届いた発言"), "hidden list bypassed a block")
  keys("P")
  assert(pending.opts.prompt:find(renamed, 1, true) and pending.opts.prompt:find(id, 1, true))
  pick("通常の一覧に戻す")
  visible("非表示の部屋はありません")
  keys("H")
  visible_room(alias)
  on_room(alias)
  keys("<CR>")
  room(alias)
  visible("正式名: " .. renamed)
  visible(post)
  menu("自分用の別名を設定")
  assert(api.nvim_buf_get_lines(0, 0, 1, false)[1] == alias)
  submit("")
  room(renamed)
  assert(not shows(alias), "empty alias did not restore the official display name")
end

local function run()
  vim.g.engawa_language = "ja"
  vim.opt.runtimepath:prepend(vim.fn.getcwd())
  vim.cmd("runtime plugin/engawa.lua")
  vim.g.engawa_command = assert(vim.env.ENGAWA_BIN, "ENGAWA_BIN required")
  vim.fn.mkdir(root, "p")
  local config = root .. "/private veranda.toml"
  vim.env.ENGAWA_PEER = "loopback"
  vim.env.ENGAWA_INVITE_RELAY = nil
  vim.env.ENGAWA_NO_AUTOUPDATE = "1"
  vim.env.ENGAWA_DATA_DIR = root .. "/fixture"
  vim.env.ENGAWA_CONFIG = config
  assert(vim.system({ vim.g.engawa_command, "veranda", "new", "fixture", "--out", config }):wait(5000).code == 0)
  vim.g.engawa_verandas = { home = config }
  local invalid = root .. "/no-veranda.toml"
  assert(vim.fn.writefile({ "auto_update = false" }, invalid) == 0)

  local ready, failure
  fixture = assert(require("engawa.client").start({ name = "home", config = config }, function()
    ready = true
  end, function(err)
    failure = err
  end))
  until_true("fixture did not start", function()
    return ready or failure ~= nil
  end)
  assert(not failure, failure)
  local function request(op, data)
    local done, error_message, result
    fixture.request(op, data, function(err, state)
      done, error_message, result = true, err, state
    end)
    until_true("fixture API timed out", function()
      return done
    end)
    assert(not error_message, error_message)
    return result
  end
  assert(request("state").language == "ja", "editor override did not reach the native session")
  local rejected
  fixture.request("unknown-action", vim.empty_dict(), function(err)
    rejected = err
  end)
  until_true("missing localized API diagnostic", function()
    return rejected ~= nil
  end)
  assert(rejected:match("^ローカル API: HTTP 404: .+"), rejected)
  local seed
  until_true("private fixture must be a loopback peer", function()
    seed = request("state").status:match("^local peer (%x+@127%.0%.0%.1:%d+)$")
    return seed ~= nil
  end)
  -- Every dashboard, including the explicit public scope, can discover only our fixture.
  vim.env.ENGAWA_PEER = seed
  vim.env.ENGAWA_DATA_DIR = root .. "/editor"
  if arg[1] == "--moderation" then
    moderation(request)
    return
  elseif arg[1] == "--room-prefs" then
    preferences(request)
    return
  end
  enter("Engawa")
  visible("local peer ")
  assert(session_with_args({ "serve", "--stdio" }), "bare :Engawa must launch with default argv")
  local initial_state = request("state")
  assert(type(initial_state.hidden_rooms) == "table", "current node must expose hidden_rooms")
  assert(#initial_state.rooms == 0, "private veranda must start with zero default rooms")
  visible("まだ部屋は見つかっていません")
  assert(vim.fn.maparg("P", "n") ~= "" and vim.fn.maparg("H", "n") ~= "", "personal room settings keys missing")
  enter("Engawa home #window seat")
  visible("local peer ")
  visible("を探しています…")
  request("rooms", { name = "window seat", history = false })
  local first = request("state").room
  room("window seat")
  assert(not shows("R 部屋名を変更"), "another profile's room showed owner controls")
  local private = dashboard
  keys("i")
  local draft = api.nvim_get_current_buf()
  api.nvim_buf_set_lines(draft, 0, -1, false, { "keep this draft" })
  vim.cmd("Engawa public #雑談")
  assert(api.nvim_get_current_buf() == draft and api.nvim_buf_get_lines(draft, 0, 1, false)[1] == "keep this draft")
  keys("<Esc>q")
  keys("b")
  visible("<Enter> 入室")
  assert(not vim.wait(1700, function()
    return shows("この端末に届いた発言")
  end), "completed route kept joining")
  request("rooms", { name = "window seat", history = true })
  until_true("duplicate room advertisement missing", function()
    return count_line("  #window seat") == 2
  end)
  enter("Engawa #window seat")
  visible("同名の部屋")
  assert(shows(first) and dashboard == private)
  enter("Engawa #" .. first)
  room("window seat")
  assert(shows("その場だけ"))
  pcall(vim.cmd, "Engawa unknown #雑談")
  assert(api.nvim_get_current_buf() == private and shows("#window seat"))
  enter("Engawa public #雑談")
  room("雑談")
  assert(dashboard ~= private and session_with_args({ "--veranda", "public", "serve", "--stdio" }))
  enter("Engawa #window seat")
  visible("部屋が見つかりませんでした")
  assert(shows_room("雑談") and not shows_room("window seat"), "scopes mixed")

  request("rooms", { name = "雑談", history = false })
  enter("Engawa home #雑談")
  room("雑談")
  assert(shows("その場だけ"), "expected the private room, not its public namesake")
  local alias_path = vim.fn.fnamemodify(vim.fs.normalize(config), ":p")
  assert(session_with_args({ "--veranda", "private", "--config", alias_path, "serve", "--stdio" }))
  keys("b")
  visible("縁側 · 履歴の設定")
  visible("<Enter> 入室")
  local function select_index(i)
    vim.ui.select = function(items, _, callback)
      callback(items[i])
    end
  end
  select_index(1)
  keys("c")
  submit("owner room")
  room("owner room")
  visible("R 部屋名を変更")
  keys("R")
  submit("renamed room")
  room("renamed room")
  keys("D")
  room("renamed room")
  select_index(2)
  keys("D")
  visible("<Enter> 入室")
  assert(not shows("#renamed room"))
  vim.g.engawa_verandas = { invalid = invalid }
  enter("Engawa invalid #雑談")
  visible("engawa が終了しました")
  assert(not shows("この端末に届いた発言"), "an invalid private profile fell back to public")
end

local ok, err = xpcall(run, debug.traceback)
if dashboard and api.nvim_buf_is_valid(dashboard) then
  api.nvim_buf_delete(dashboard, { force = true })
end
if fixture then
  fixture.close()
end
local jobs = {}
for _, chan in ipairs(api.nvim_list_chans()) do
  if chan.argv and chan.argv[#chan.argv] == "--stdio" then
    jobs[#jobs + 1] = chan.id
  end
end
for index, status in ipairs(vim.fn.jobwait(jobs, 6000)) do
  if status == -1 then
    vim.fn.jobstop(jobs[index])
    vim.fn.jobwait({ jobs[index] }, 2000)
  end
end
vim.fn.delete(root, "rf")
assert(ok, err)
if arg[1] == "--moderation" then
  print("PASS: signed-key mute/block/allow, stale confirmations, literal filters and persistent room isolation")
elseif arg[1] == "--room-prefs" then
  print("PASS: private room alias, mute, block, restore, signed rename, stale confirmation and offline history")
else
  print("PASS: loopback editor scope isolation, delayed room navigation, draft protection and owner actions")
end
