-- Isolated Neovim demo harness for capturing engawa.nvim.
-- Launches ephemeral loopback-only synthetic peers using temporary configs and
-- data directories; never touches user config, real rooms, or public networks.
--
-- Usage:
--   nvim --clean -u scripts/demo/init.lua
--
-- Optional environment variables:
--   ENGAWA_BIN              Path to the engawa executable (defaults to PATH lookup)
--   ENGAWA_DEMO_STATE_FILE  Path where JSON UI state snapshots are written for automation
--   ENGAWA_DEMO_REPLY_TEXT  Trigger text sent by the demo user that prompts a loopback reply

local api = vim.api

local script_path = vim.fs.normalize(debug.getinfo(1, "S").source:sub(2))
local repo_root = vim.fs.dirname(vim.fs.dirname(vim.fs.dirname(script_path)))

-- Enforce strict Neovim isolation: load only this checkout and built-in runtime.
vim.o.loadplugins = false
vim.o.packpath = ""
vim.o.runtimepath = repo_root .. "," .. vim.env.VIMRUNTIME
vim.o.swapfile = false
vim.o.backup = false
vim.o.writebackup = false
vim.o.undofile = false
vim.o.shadafile = "NONE"

-- Readable dark UI using built-in theme without overriding any Engawa* highlights.
vim.o.termguicolors = true
vim.o.background = "dark"
vim.cmd("syntax enable")
vim.cmd("colorscheme retrobox")
vim.o.number = true
vim.o.relativenumber = false
vim.o.cursorline = true
vim.o.signcolumn = "no"
vim.o.laststatus = 2
vim.o.cmdheight = 1
vim.o.showmode = true
vim.o.showcmd = true
vim.o.ruler = false
vim.o.shortmess = vim.o.shortmess .. "I"
vim.o.splitright = true
vim.o.fillchars = "eob: ,vert:│"

vim.g.engawa_position = "right"
vim.g.engawa_language = "en"

local engawa_bin = vim.env.ENGAWA_BIN or vim.fn.exepath("engawa")
if not engawa_bin or engawa_bin == "" or vim.fn.executable(engawa_bin) ~= 1 then
  error("engawa executable not found; install engawa-chat or set ENGAWA_BIN")
end
if vim.fn.executable("curl") ~= 1 then
  error("curl executable not found on PATH")
end
vim.g.engawa_command = engawa_bin

local root = vim.fs.normalize(vim.fn.tempname())
local peers = {}
local state_timer
local reply_timer
local cleaned = false

local function stop_child_jobs()
  local jobs = {}
  for _, chan in ipairs(api.nvim_list_chans()) do
    if chan.argv and chan.argv[#chan.argv] == "--stdio" then
      jobs[#jobs + 1] = chan.id
    end
  end
  if #jobs > 0 then
    for index, status in ipairs(vim.fn.jobwait(jobs, 4000)) do
      if status == -1 then
        pcall(vim.fn.jobstop, jobs[index])
        pcall(vim.fn.jobwait, { jobs[index] }, 1500)
      end
    end
  end
end

local function cleanup()
  if cleaned then
    return
  end
  cleaned = true
  if state_timer then
    pcall(vim.fn.timer_stop, state_timer)
    state_timer = nil
  end
  if reply_timer then
    pcall(vim.fn.timer_stop, reply_timer)
    reply_timer = nil
  end
  for i = #peers, 1, -1 do
    pcall(peers[i].close)
  end
  peers = {}
  stop_child_jobs()
  if root ~= "" and vim.fn.isdirectory(root) == 1 then
    pcall(vim.fn.delete, root, "rf")
  end
end

local function until_true(description, predicate, timeout)
  assert(vim.wait(timeout or 12000, predicate, 40), description)
end

local function start_node(scope)
  local client = require("engawa.client")
  local ready, failure
  local handle, err = client.start(scope, function()
    ready = true
  end, function(e)
    failure = e
  end)
  assert(handle, err or "failed to start isolated engawa node")
  peers[#peers + 1] = handle
  until_true("isolated engawa node did not start", function()
    return ready or failure ~= nil
  end)
  assert(not failure, tostring(failure))
  local function request(op, data)
    local done, req_err, result
    handle.request(op, data, function(e, state)
      done, req_err, result = true, e, state
    end)
    until_true("isolated node API timed out: " .. op, function()
      return done
    end)
    assert(not req_err, op .. ": " .. tostring(req_err))
    return result
  end
  return handle, request
end

local function write_state(payload)
  local path = vim.env.ENGAWA_DEMO_STATE_FILE
  if not path or path == "" then
    return
  end
  local tmp = path .. ".tmp"
  pcall(vim.fn.writefile, { vim.json.encode(payload) }, tmp)
  pcall(vim.uv.fs_rename, tmp, path)
end

local function setup_sample_buffer()
  local buf = api.nvim_get_current_buf()
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].swapfile = false
  vim.bo[buf].syntax = "lua"
  pcall(api.nvim_buf_set_name, buf, "veranda.lua")
  api.nvim_buf_set_lines(buf, 0, -1, false, {
    "-- engawa.nvim configuration",
    'vim.g.engawa_position = "right"',
    'vim.g.engawa_language = "en"',
    "",
    "vim.g.engawa_verandas = {",
    '  friends = vim.fn.expand("~/friends-veranda.toml"),',
    "}",
    "",
    "-- Highlight groups link to your colorscheme",
    "-- and re-apply automatically on :colorscheme.",
    "local function open_veranda()",
    '  vim.cmd("Engawa")',
    "end",
    "",
    'vim.keymap.set("n", "<leader>ec", open_veranda, {',
    '  desc = "Open Engawa veranda",',
    "})",
  })
  vim.bo[buf].modified = false
  api.nvim_win_set_cursor(0, { 12, 2 })
end

local function find_engawa_buf()
  for _, win in ipairs(api.nvim_list_wins()) do
    local buf = api.nvim_win_get_buf(win)
    local first = api.nvim_buf_get_lines(buf, 0, 1, false)[1] or ""
    if first:find("engawa · ", 1, true) then
      return buf, win
    end
  end
end

local function has_floating_composer()
  for _, win in ipairs(api.nvim_list_wins()) do
    local cfg = api.nvim_win_get_config(win)
    if cfg and cfg.relative and cfg.relative ~= "" then
      return true
    end
  end
  return false
end

local function setup_isolated_demo()
  assert(vim.fn.mkdir(root, "p") == 1, "failed to create temporary demo directory")

  -- Explicitly prevent external discovery, relays, or auto-updates.
  vim.env.ENGAWA_INVITE_RELAY = nil
  vim.env.ENGAWA_NO_AUTOUPDATE = "1"
  vim.env.ENGAWA_LANGUAGE = "en"
  vim.env.NO_PROXY = "*"
  vim.env.no_proxy = "*"

  local base_cfg = root .. "/base-veranda.toml"
  local gen = vim.system({ engawa_bin, "veranda", "new", "demo", "--out", base_cfg }):wait(5000)
  assert(gen.code == 0, "failed to generate ephemeral veranda config: " .. (gen.stderr or ""))
  local base_lines = vim.fn.readfile(base_cfg)

  local function write_profile_config(display_name)
    local path = root .. "/" .. display_name .. ".toml"
    local lines = { "auto_update = false", "" }
    vim.list_extend(lines, base_lines)
    vim.list_extend(lines, {
      "",
      "[identity]",
      string.format('name = "%s"', display_name),
      "trip = false",
    })
    assert(vim.fn.writefile(lines, path) == 0, "failed to write demo config: " .. path)
    return path
  end

  local cfg_hana = write_profile_config("hana")
  local cfg_ren = write_profile_config("ren")
  local cfg_yuki = write_profile_config("yuki")

  -- 1. Start seed peer (hana) bound strictly to loopback.
  vim.env.ENGAWA_PEER = "loopback"
  vim.env.ENGAWA_DATA_DIR = root .. "/data-hana"
  vim.env.ENGAWA_CONFIG = cfg_hana
  local _, req_hana = start_node({ name = "demo", config = cfg_hana })

  local seed
  until_true("seed peer did not report a loopback address", function()
    local st = req_hana("state")
    seed = st.status and st.status:match("^local peer (%x+@127%.0%.0%.1:%d+)$")
    return seed ~= nil
  end)
  assert(seed and seed:find("@127.0.0.1:", 1, true), "isolation check failed: non-loopback peer seed")

  -- Pin all subsequent nodes exclusively to the loopback seed peer.
  vim.env.ENGAWA_PEER = seed

  -- 2. Start second synthetic peer (ren).
  vim.env.ENGAWA_DATA_DIR = root .. "/data-ren"
  vim.env.ENGAWA_CONFIG = cfg_ren
  local _, req_ren = start_node({ name = "demo", config = cfg_ren })

  -- 3. Seed synthetic room and stacked conversation history.
  req_hana("rooms", { name = "engawa-dev", history = true })
  local room_id = assert(req_hana("state").room, "failed to create demo room")
  req_hana("send", { text = "Pushed the stacked layout and self-message rail update." })
  req_hana("send", { text = "Consecutive posts now share a heading to keep chats compact." })

  -- Bootstrap yuki's isolated profile with one earlier own message, then close
  -- the bootstrap client so :Engawa opens cleanly on the room list.
  vim.env.ENGAWA_DATA_DIR = root .. "/data-yuki"
  vim.env.ENGAWA_CONFIG = cfg_yuki
  local client_yuki, req_yuki = start_node({})
  local function discover(request, name)
    until_true(name .. " did not discover #engawa-dev", function()
      for _, room in ipairs(request("state").rooms or {}) do
        if room.id == room_id then
          return true
        end
      end
      return false
    end)
  end
  discover(req_yuki, "editor bootstrap")
  req_yuki("join", { id = room_id })
  req_yuki("send", { text = "Nice! Checking it right from Neovim with @hana." })
  until_true("seed peer did not sync yuki's seeded message", function()
    return #(req_hana("state").messages or {}) >= 3
  end)
  req_yuki("leave", vim.empty_dict())
  client_yuki.close()
  table.remove(peers) -- The bootstrap client was started last.
  vim.wait(300)

  -- Peer ren joins and sends a follow-up message.
  discover(req_ren, "peer ren")
  req_ren("join", { id = room_id })
  req_ren("send", { text = "Works cleanly in a side split too — try multiline compose." })
  until_true("seed peer did not sync ren's seeded message", function()
    return #(req_hana("state").messages or {}) >= 4
  end)

  -- Confirm the interactive :Engawa session will inherit only isolated paths.
  assert(vim.env.ENGAWA_PEER == seed, "isolation check failed: ENGAWA_PEER changed")
  assert(vim.env.ENGAWA_DATA_DIR == root .. "/data-yuki", "isolation check failed: ENGAWA_DATA_DIR")
  assert(vim.env.ENGAWA_CONFIG == cfg_yuki, "isolation check failed: ENGAWA_CONFIG")
  assert(vim.env.ENGAWA_NO_AUTOUPDATE == "1", "isolation check failed: ENGAWA_NO_AUTOUPDATE")

  -- Watch for the demo user's live post on the loopback peer and trigger a reply.
  local reply_trigger = vim.env.ENGAWA_DEMO_REPLY_TEXT or "Just joined from :Engawa!"
  local reply_text = "Welcome @yuki! Looks sharp from here."
  local replied = false
  local checking_reply = false

  reply_timer = vim.fn.timer_start(300, function()
    if replied or checking_reply or cleaned then
      return
    end
    checking_reply = true
    local hana = peers[1]
    if not hana then
      checking_reply = false
      return
    end
    hana.request("state", nil, function(err, st)
      checking_reply = false
      if err or not st or replied then
        return
      end
      for _, msg in ipairs(st.messages or {}) do
        if type(msg.text) == "string" and msg.text:find(reply_trigger, 1, true) then
          replied = true
          vim.defer_fn(function()
            if not cleaned and peers[1] then
              peers[1].request("send", { text = reply_text }, function() end)
            end
          end, 450)
          return
        end
      end
    end)
  end, { ["repeat"] = -1 })

  -- Emit lightweight UI state snapshots for deterministic state-based recording.
  local sized_win
  state_timer = vim.fn.timer_start(100, function()
    if cleaned then
      return
    end
    local buf, win = find_engawa_buf()
    if win and win ~= sized_win then
      api.nvim_win_set_width(win, math.floor(vim.o.columns * 0.72))
      sized_win = win
    end
    local snapshot = {
      ready = true,
      mode = api.nvim_get_mode().mode,
      dashboard_open = buf ~= nil,
      composer_open = has_floating_composer(),
      target_room_row = nil,
      cursor_row = nil,
      room_list_active = false,
      in_room = false,
      own_message_visible = false,
      reply_visible = false,
    }
    if buf and win then
      local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
      local text = table.concat(lines, "\n")
      snapshot.cursor_row = api.nvim_win_get_cursor(win)[1]
      for i, l in ipairs(lines) do
        if l == "  #engawa-dev" then
          snapshot.target_room_row = i
          break
        end
      end
      snapshot.room_list_active = text:find("Choose a room by its history policy.", 1, true) ~= nil
        and snapshot.target_room_row ~= nil
        and text:find("Recently active", 1, true) ~= nil
      snapshot.in_room = text:find("Messages received on this device", 1, true) ~= nil
        and text:find("Works cleanly in a side split", 1, true) ~= nil
      snapshot.own_message_visible = text:find(reply_trigger, 1, true) ~= nil
        and text:find("Multiline compose feels great @ren", 1, true) ~= nil
      snapshot.reply_visible = text:find(reply_text, 1, true) ~= nil
    end
    write_state(snapshot)
  end, { ["repeat"] = -1 })

  setup_sample_buffer()
  vim.cmd("runtime plugin/engawa.lua")
  write_state({ ready = true, dashboard_open = false, composer_open = false })
end

api.nvim_create_autocmd("VimLeavePre", {
  callback = cleanup,
})

local ok, err = xpcall(setup_isolated_demo, debug.traceback)
if not ok then
  pcall(cleanup)
  api.nvim_err_writeln(err)
  vim.cmd("cquit!")
end
