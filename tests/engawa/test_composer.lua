local T = MiniTest.new_set()
local api = vim.api
local eq = MiniTest.expect.equality

T["composer input, layout and prompt lifecycle"] = function()
  local client = require("engawa.client")
  local start = client.start
  local columns, lines = vim.o.columns, vim.o.lines
  local room = { id = "a", name = "Room", owned = true, history = true }
  local state = { room = room.id, rooms = { room }, messages = {} }
  local sent, renamed = {}, {}
  client.start = function(_, ready)
    vim.schedule(ready)
    return {
      close = function() end,
      request = function(op, data, callback)
        if op == "state" then
          callback(nil, vim.deepcopy(state))
        elseif op == "send" then
          sent[#sent + 1] = data.text
          callback()
        elseif op == "rename" then
          renamed[#renamed + 1] = data.name
          callback()
        else
          error("unexpected operation: " .. op)
        end
      end,
    }
  end
  local dashboard, draft
  local function keys(text)
    api.nvim_feedkeys(api.nvim_replace_termcodes(text, true, false, true), "mx", false)
    -- feedkeys() runs synchronously, before the main loop delivers TextChanged.
    if draft and api.nvim_buf_is_valid(draft) then
      api.nvim_exec_autocmds("TextChanged", { buffer = draft })
    end
  end
  local function resize(width, height)
    vim.o.columns, vim.o.lines = width, height
    api.nvim_exec_autocmds("VimResized", {})
  end
  local ok, err = xpcall(function()
    resize(100, 40)
    require("engawa").open()
    dashboard = api.nvim_get_current_buf()
    assert(vim.wait(1000, function()
      return vim.fn.search("Room", "nw") > 0
    end))
    keys("i")
    draft = api.nvim_get_current_buf()
    local win = api.nvim_get_current_win()
    eq(draft ~= dashboard, true)
    eq(api.nvim_win_get_height(win), 4)
    vim.cmd("stopinsert")
    keys("i一行目<CR>second<Esc>")
    eq(api.nvim_buf_get_lines(draft, 0, -1, false), { "一行目", "second" })
    eq(sent, {})
    keys("Go3<CR>4<CR>5<CR>6<Esc>")
    eq(api.nvim_win_get_height(win), 6)
    keys("ggVGc" .. string.rep("あ", 220) .. "<Esc>")
    local wrapped = api.nvim_win_text_height(win, {}).all
    eq(wrapped > 4, true)
    eq(api.nvim_win_get_height(win), wrapped)
    keys("Go" .. string.rep("<CR>x", 30) .. "<Esc>")
    local cap = api.nvim_win_get_height(win)
    eq(cap, math.floor((vim.o.lines - math.max(1, vim.o.cmdheight) - 2) * 0.4))
    eq(cap < api.nvim_win_text_height(win, {}).all, true)
    keys("G")
    eq(vim.fn.line("w$"), api.nvim_buf_line_count(draft))
    eq(vim.fn.line("w0") > 1, true)
    local content = api.nvim_buf_get_lines(draft, 0, -1, false)
    local cursor = api.nvim_win_get_cursor(win)
    resize(32, 12)
    local config = api.nvim_win_get_config(win)
    eq(config.row + config.height + 2 <= vim.o.lines - math.max(1, vim.o.cmdheight), true)
    eq(config.col + config.width + 2 <= vim.o.columns, true)
    eq(api.nvim_get_current_win(), win)
    eq(api.nvim_win_get_cursor(win), cursor)
    eq(api.nvim_buf_get_lines(draft, 0, -1, false), content)
    resize(100, 40)
    keys("ggVGcfirst<CR>second<Esc>")
    eq(api.nvim_win_get_height(win), 4)
    keys("<CR>")
    eq(sent, { "first\nsecond" })
    eq(api.nvim_get_current_buf(), dashboard)
    keys("i")
    draft = api.nvim_get_current_buf()
    vim.cmd("stopinsert")
    keys("idiscard<Esc>q")
    eq(sent, { "first\nsecond" })
    eq(api.nvim_get_current_buf(), dashboard)
    keys("R")
    draft = api.nvim_get_current_buf()
    vim.cmd("stopinsert")
    keys("ggInew<CR>")
    eq(renamed, { "new" })
    eq(api.nvim_get_current_buf(), dashboard)
    keys("R")
    draft = api.nvim_get_current_buf()
    vim.cmd("stopinsert")
    keys("iagain<Esc><CR>")
    eq(renamed, { "new", "again" })
    eq(api.nvim_get_current_buf(), dashboard)
  end, debug.traceback)
  vim.cmd("stopinsert")
  if draft and api.nvim_buf_is_valid(draft) then
    api.nvim_buf_delete(draft, { force = true })
  end
  if dashboard and api.nvim_buf_is_valid(dashboard) then
    api.nvim_buf_delete(dashboard, { force = true })
  end
  client.start = start
  resize(columns, lines)
  assert(ok, err)
end

return T
