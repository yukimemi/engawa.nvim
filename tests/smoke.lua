-- Run from the plugin checkout: nvim --headless -u NONE -l tests/smoke.lua
-- Set ENGAWA_BIN to a built binary. No contact with the public veranda.
local api = vim.api
local dir = vim.fn.tempname()
local function run()
  assert(vim.env.ENGAWA_BIN, "ENGAWA_BIN is required")
  vim.g.engawa_command = vim.env.ENGAWA_BIN
  vim.env.ENGAWA_DATA_DIR = dir
  vim.env.ENGAWA_LANGUAGE = nil
  local identity = arg[1] == "--identity"
  vim.g.engawa_language = identity and "ja" or nil
  vim.fn.mkdir(dir, "p")
  vim.env.ENGAWA_CONFIG = dir .. "/config.toml"
  local config = identity and { "[identity]", 'name = "ゆき"', "trip = true" } or {}
  assert(vim.fn.writefile(config, vim.env.ENGAWA_CONFIG) == 0)
  -- A nonempty, explicitly supplied local seed also enables browser interoperability tests.
  if vim.env.ENGAWA_PEER == nil then
    vim.env.ENGAWA_PEER = vim.fn.has("win32") == 1 and "loopback" or ""
  end
  vim.opt.runtimepath:prepend(vim.fn.getcwd())
  vim.cmd("runtime plugin/engawa.lua")
  vim.cmd("Engawa")
  local chat = api.nvim_get_current_buf()
  local function row(text)
    for i, line in ipairs(api.nvim_buf_get_lines(chat, 0, -1, false)) do
      if line:find(text, 1, true) then
        return i
      end
    end
  end
  local function visible(text)
    assert(
      vim.wait(10000, function()
        return row(text) ~= nil
      end),
      "Missing: " .. text .. "\n" .. table.concat(api.nvim_buf_get_lines(chat, 0, -1, false), "\n")
    )
  end
  visible("local peer ")
  local function keys(s)
    api.nvim_feedkeys(api.nvim_replace_termcodes(s, true, false, true), "mx", false)
  end
  visible("#雑談")
  visible(identity and "<Enter> 入室" or "<Enter> Join")
  assert(vim.fn.maparg("i", "n", false, true).desc == (identity and "発言を書く" or "Write a message"))
  api.nvim_win_set_cursor(0, { row("#雑談"), 0 })
  keys("<CR>")
  visible(identity and "この端末に届いた発言" or "Messages received on this device")
  keys("i")
  local draft = api.nvim_get_current_buf()
  assert(draft ~= chat and not vim.bo[draft].swapfile and not vim.bo[draft].undofile)
  assert(vim.fn.maparg("<CR>", "i", false, true).desc == (identity and "改行する" or "Insert a line break"))
  assert(vim.fn.maparg("<CR>", "n", false, true).desc == (identity and "発言を送信する" or "Send message"))
  api.nvim_buf_set_lines(draft, 0, -1, false, { "こんにちは、縁側", "二行目" })
  -- Let one full polling interval pass with the draft open.
  assert(not vim.wait(1700, function()
    return api.nvim_get_current_buf() ~= draft
  end), "draft lost focus")
  keys("<Esc><CR>")
  visible("二行目")
  visible("こんにちは、縁側")
  if identity then
    visible("│ 自分 · ゆき ◆")
  end
  assert(api.nvim_get_current_buf() == chat)
  api.nvim_win_set_cursor(0, { row("こんにちは、縁側"), 0 })
  keys("x")
  assert(
    vim.wait(5000, function()
      return row("こんにちは、縁側") == nil
    end),
    "withdrawal not rendered"
  )
  keys("b")
  visible("#もくもく")
  local job
  for _, ch in ipairs(api.nvim_list_chans()) do
    if ch.argv and ch.argv[1] == vim.g.engawa_command then
      job = ch.id
    end
  end
  keys("q")
  assert(not api.nvim_buf_is_valid(chat), "dashboard still open")
  if job then
    assert(vim.fn.jobwait({ job }, 6000)[1] ~= -1, "local node still running")
  end
end
local ok, err = xpcall(run, debug.traceback)
if not ok then
  io.stderr:write(err .. "\n")
end
vim.fn.delete(dir, "rf")
if not ok then
  vim.cmd("cquit 1")
end
print("PASS: Neovim dashboard, join, private draft, Unicode multiline send, withdrawal, leave and close")
