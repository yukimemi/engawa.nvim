-- ENGAWA_BIN=<integrated binary> nvim --headless -u NONE -l tests/navigation.lua
local api = vim.api
local root = vim.fn.tempname()
local fixture, dashboard

local function until_true(description, predicate, timeout)
  assert(vim.wait(timeout or 12000, predicate, 40), description)
end

local function text()
  return table.concat(api.nvim_buf_get_lines(dashboard, 0, -1, false), "\n")
end

local function shows(value)
  return text():find(value, 1, true) ~= nil
end

local function visible(value)
  until_true("dashboard did not show " .. value, function()
    return shows(value)
  end)
end

local function room(name)
  until_true("dashboard did not enter " .. name, function()
    return shows("  #" .. name .. "  /")
      and shows("この端末に届いた発言")
      and not shows("を探しています…")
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
  local pending
  vim.ui.select = function(items, opts, callback)
    assert(not pending, "unexpected second menu")
    pending = { items = items, opts = opts, callback = callback }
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
  local function on_message(body)
    for row, value in ipairs(api.nvim_buf_get_lines(dashboard, 0, -1, false)) do
      if value:find(body, 1, true) then
        api.nvim_win_set_cursor(0, { row, 0 })
        keys("m")
        return
      end
    end
    error("missing message: " .. body)
  end
  local function submit(value)
    assert(api.nvim_get_current_buf() ~= dashboard)
    api.nvim_buf_set_lines(0, 0, -1, false, { value })
    keys("<CR>")
    until_true("draft not accepted", function()
      return api.nvim_get_current_buf() == dashboard
    end)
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
  enter("Engawa #雑談")
  room("雑談")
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
  end
  enter("Engawa")
  visible("local peer ")
  assert(session_with_args({ "serve", "--stdio" }), "bare :Engawa must work with legacy binary argv")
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
    local _, count = text():gsub("#window seat  /", "")
    return count == 2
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
  assert(shows("#雑談  /") and not shows("#window seat  /"), "scopes mixed")

  enter("Engawa home #雑談")
  room("雑談")
  local alias_path = vim.fn.fnamemodify(vim.fs.normalize(config), ":p")
  assert(session_with_args({ "--veranda", "private", "--config", alias_path, "serve", "--stdio" }))
  keys("b")
  visible("縁側  /  履歴の設定")
  visible("<Enter> 入室")
  local function select_index(i)
    vim.ui.select = function(items, _, callback)
      callback(items[i])
    end
  end
  select_index(1)
  keys("c")
  local function submit(value)
    assert(api.nvim_get_current_buf() ~= dashboard, "expected a private scratch input")
    api.nvim_buf_set_lines(0, 0, -1, false, { value })
    keys("<CR>")
    until_true("accepted draft did not close", function()
      return api.nvim_get_current_buf() == dashboard
    end)
  end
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
else
  print("PASS: loopback editor scope isolation, delayed room navigation, draft protection and owner actions")
end
