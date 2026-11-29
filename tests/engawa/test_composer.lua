local T = MiniTest.new_set()
local api = vim.api
local eq = MiniTest.expect.equality

local function with_room(test)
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
    test({
      draft = draft,
      win = win,
      dashboard = dashboard,
      keys = keys,
      resize = resize,
      sent = sent,
      renamed = renamed,
      open_prompt = function(key)
        keys(key)
        draft = api.nvim_get_current_buf()
        vim.cmd("stopinsert")
      end,
    })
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

T["insert Enter breaks the line; normal Enter sends multiline text"] = function()
  vim.keymap.set("i", "<CR>", "<Nop>")
  local ok, err = pcall(with_room, function(ctx)
    local draft, keys, sent = ctx.draft, ctx.keys, ctx.sent
    eq(vim.fn.maparg("<C-j>", "i", false, true), {})
    vim.cmd("stopinsert")
    keys("i一行目<CR>second<Esc>")
    eq(api.nvim_buf_get_lines(draft, 0, -1, false), { "一行目", "second" })
    eq(sent, {})
    keys("<CR>")
    eq(sent, { "一行目\nsecond" })
    eq(api.nvim_get_current_buf(), ctx.dashboard)
  end)
  vim.keymap.del("i", "<CR>")
  assert(ok, err)
end

T["composer grows with lines and wraps, scrolls at cap and shrinks on deletion"] = function()
  with_room(function(ctx)
    local draft, win, keys = ctx.draft, ctx.win, ctx.keys
    eq(api.nvim_win_get_height(win), 4)
    vim.cmd("stopinsert")
    keys("i一行目<CR>second<Esc>")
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
    keys("ggVGcfirst<CR>second<Esc>")
    eq(api.nvim_win_get_height(win), 4)
  end)
end

T["resize preserves draft, cursor and focus and restores height"] = function()
  with_room(function(ctx)
    local draft, win, keys, resize = ctx.draft, ctx.win, ctx.keys, ctx.resize
    vim.cmd("stopinsert")
    keys("i" .. string.rep("あ", 220) .. string.rep("<CR>xyz", 30) .. "<Esc>")
    local height = api.nvim_win_get_height(win)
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
    eq(api.nvim_win_get_height(win), height)
    eq(api.nvim_get_current_win(), win)
    eq(api.nvim_win_get_cursor(win), cursor)
    eq(api.nvim_buf_get_lines(draft, 0, -1, false), content)
  end)
end

T["cancellation and rename prompt confirmation"] = function()
  with_room(function(ctx)
    local keys, sent, renamed, dashboard = ctx.keys, ctx.sent, ctx.renamed, ctx.dashboard
    vim.cmd("stopinsert")
    keys("idiscard<Esc>q")
    eq(sent, {})
    eq(api.nvim_get_current_buf(), dashboard)
    ctx.open_prompt("R")
    keys("ggInew<CR>")
    eq(renamed, { "new" })
    eq(api.nvim_get_current_buf(), dashboard)
    ctx.open_prompt("R")
    keys("iagain<Esc><CR>")
    eq(renamed, { "new", "again" })
    eq(api.nvim_get_current_buf(), dashboard)
  end)
end

return T
