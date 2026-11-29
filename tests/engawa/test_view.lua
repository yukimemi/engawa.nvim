local T = MiniTest.new_set()
local api = vim.api
local eq = MiniTest.expect.equality

T["dashboard keeps message selection and draft focus through refresh and resize"] = function()
  local client = require("engawa.client")
  local original_start = client.start
  local original_position = vim.g.engawa_position
  local original_language = vim.g.engawa_language
  local state = {
    language = "ja",
    status = "接続しました",
    rooms = { { id = "a", name = "茶室", history = true, active = true } },
    hidden_rooms = { { id = "b", name = "静か", visibility = "muted" } },
    messages = {},
  }
  client.start = function(_, ready)
    vim.schedule(ready)
    return {
      close = function() end,
      request = function(op, data, callback)
        if op == "join" then
          state.room = data.id
          callback()
        elseif op == "state" then
          callback(nil, vim.deepcopy(state))
        else
          error("unexpected operation: " .. op)
        end
      end,
    }
  end
  local dashboard, draft
  local ok, err = xpcall(function()
    vim.g.engawa_position = "right"
    vim.g.engawa_language = "ja"
    require("engawa").open()
    dashboard = api.nvim_get_current_buf()
    local win = api.nvim_get_current_win()
    local ns = require("engawa.highlights").ns
    local function marked(group, text)
      for _, mark in ipairs(api.nvim_buf_get_extmarks(dashboard, ns, 0, -1, { details = true })) do
        local detail = mark[4]
        local value = api.nvim_buf_get_lines(dashboard, mark[2], mark[2] + 1, false)[1]
        if detail.hl_group == group and value:sub(mark[3] + 1, detail.end_col) == text then
          return mark[2] + 1
        end
      end
    end
    local function wait_for(group, text)
      assert(
        vim.wait(3500, function()
          return marked(group, text) ~= nil
        end),
        group .. ": " .. text
      )
    end
    wait_for("EngawaActive", "● 最近活動あり")
    eq(marked("EngawaPolicyRetained", "あとから読める") ~= nil, true)
    eq(marked("EngawaKey", "<Enter>") ~= nil, true)
    api.nvim_win_set_width(win, 20)
    local narrow = api.nvim_win_text_height(win, {}).all
    api.nvim_win_set_width(win, 60)
    eq(api.nvim_win_text_height(win, {}).all < narrow, true)
    vim.cmd("normal H")
    eq(marked("EngawaMuted", "⊘ ミュート中") ~= nil, true)
    vim.cmd("normal H")
    api.nvim_win_set_cursor(win, { assert(marked("EngawaRoom", "茶室")), 0 })
    vim.cmd('execute "normal \\<CR>"')
    wait_for("EngawaEmpty", "まだ発言は届いていません。")
    eq(marked("EngawaPolicyRetained", "あとから読める · 直近7日・最大200件") ~= nil, true)
    state.messages = {
      { id = "1", author = "花", sender_key = "first", text = "こんにちは @茶室\n続き" },
      { id = "2", author = "花", mine = true, text = "返信" },
    }
    wait_for("EngawaMention", "@茶室")
    local continuation = assert(marked("EngawaMessage", "続き"))
    local own = assert(marked("EngawaMineMark", "自分"))
    local function gutter_column(row)
      local text = api.nvim_buf_get_lines(dashboard, row - 1, row, false)[1]
      return vim.fn.strdisplaywidth(text:sub(1, assert(text:find("│", 1, true)) - 1))
    end
    eq(gutter_column(continuation), gutter_column(own))
    eq(gutter_column(continuation - 1), gutter_column(own))
    api.nvim_win_set_cursor(win, { continuation, 0 })
    vim.cmd("normal i")
    draft = api.nvim_get_current_buf()
    eq(draft ~= dashboard, true)
    api.nvim_win_set_width(win, 25)
    eq(api.nvim_get_current_buf(), draft)
    table.insert(state.messages, 1, { id = "0", author = "花", text = "新着" })
    wait_for("EngawaMessage", "新着")
    eq(api.nvim_get_current_buf(), draft)
    eq(api.nvim_win_get_cursor(win)[1], marked("EngawaMessage", "続き"))
  end, debug.traceback)
  vim.cmd("stopinsert")
  if draft and api.nvim_buf_is_valid(draft) then
    api.nvim_buf_delete(draft, { force = true })
  end
  if dashboard and api.nvim_buf_is_valid(dashboard) then
    api.nvim_buf_delete(dashboard, { force = true })
  end
  client.start = original_start
  vim.g.engawa_position = original_position
  vim.g.engawa_language = original_language
  assert(ok, err)
end

return T
