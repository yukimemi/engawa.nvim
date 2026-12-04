local T = MiniTest.new_set()
local api = vim.api
local eq = MiniTest.expect.equality

local function body_column(line, needle)
  local byte_pos = assert(line:find(needle, 1, true), "missing text: " .. needle .. " in: " .. line)
  return vim.fn.strdisplaywidth(line:sub(1, byte_pos - 1))
end

T["stacked messages align body columns across long, CJK, emoji, multiline and self posts"] = function()
  local view = require("engawa.view")
  local i18n = require("engawa.i18n")
  local original_ambiwidth = vim.o.ambiwidth
  local ok, err = xpcall(function()
    local t = i18n.get("ja")
    local room = { id = "r1", name = "茶室", history = true }
    local messages = {
      { id = "1", author = "a", sender_key = "k1", text = "short author" },
      { id = "2", author = "a", sender_key = "k1", text = "consecutive post" },
      {
        id = "3",
        author = "very-long-participant-name-with-trip ◆deadbeef",
        sender_key = "k2",
        text = "long author\nmultiline continuation",
      },
      { id = "4", author = "🍵 山田太郎・縁側", sender_key = "k3", text = "CJK and emoji 🎉" },
      { id = "5", author = "花", sender_key = "k4", text = "same name other" },
      { id = "6", author = "花", sender_key = "self", mine = true, text = "own reply @花\nown continuation" },
      { id = "7", author = "花", sender_key = "self", mine = true, text = "own second post" },
      { id = "8", text = "anonymous body" },
      { id = "9", author = "花", text = "legacy first" },
      { id = "10", author = "花", text = "legacy second" },
    }
    for _, ambi in ipairs({ "single", "double" }) do
      vim.o.ambiwidth = ambi
      local rows, targets, keys, hl = view.build({
        scope = {},
        state = { room = "r1", rooms = { room }, messages = messages },
      }, t, room, false, false)

      local expected_col = vim.fn.strdisplaywidth("  │ ")
      local needles = {
        { "1:1", "short author" },
        { "2:1", "consecutive post" },
        { "3:1", "long author" },
        { "3:2", "multiline continuation" },
        { "4:1", "CJK and emoji 🎉" },
        { "5:1", "same name other" },
        { "6:1", "own reply @花" },
        { "6:2", "own continuation" },
        { "7:1", "own second post" },
        { "8:1", "anonymous body" },
      }
      for _, entry in ipairs(needles) do
        local row = assert(keys[entry[1]], "missing key: " .. entry[1])
        eq(body_column(rows[row], entry[2]), expected_col)
        eq(targets[row].key, entry[1])
      end

      -- Shared headings retain their cursor key, but separate posts have a blank gap.
      eq(keys["1:author"] ~= nil, true)
      eq(keys["2:author"], keys["2:1"])
      eq(keys["2:1"], keys["1:1"] + 2)
      eq(rows[keys["2:1"] - 1], "")
      eq(targets[keys["2:1"] - 1], nil)
      eq(keys["5:author"] ~= nil, true)
      eq(keys["6:author"] ~= nil, true)
      eq(keys["7:author"], keys["7:1"])
      eq(keys["7:1"], keys["6:2"] + 2)
      eq(rows[keys["7:1"] - 1], "")
      eq(targets[keys["7:1"] - 1], nil)
      eq(keys["9:author"], keys["9:1"] - 1)
      eq(keys["10:author"], keys["10:1"] - 1)
      eq(rows[keys["6:author"] - 1], "")
      eq(targets[keys["6:author"] - 1], nil)

      -- Self message header and body carry rail, localized self marker, and EngawaMineMessage.
      local mine_author_row = keys["6:author"]
      eq(rows[mine_author_row]:find("│ 自分 · 花", 1, true) ~= nil, true)
      eq(targets[mine_author_row].item.id, "6")
      local mine_groups = {}
      for _, span in ipairs(hl[keys["6:1"]]) do
        mine_groups[span[3]] = true
      end
      eq(mine_groups.EngawaMineBar, true)
      eq(mine_groups.EngawaMineMessage, true)
      eq(mine_groups.EngawaMention, true)
      eq(mine_groups.EngawaMessage, nil)

      -- Other message body uses EngawaMessage and no vertical bar.
      eq(rows[keys["4:1"]]:find("│", 1, true), nil)
      local other_groups = {}
      for _, span in ipairs(hl[keys["4:1"]]) do
        other_groups[span[3]] = true
      end
      eq(other_groups.EngawaMessage, true)
      eq(other_groups.EngawaMineMessage, nil)

      for _, r in ipairs(rows) do
        eq(r:find("─", 1, true), nil)
      end
    end
  end, debug.traceback)
  vim.o.ambiwidth = original_ambiwidth
  assert(ok, err)
end

T["stacked room list aligns policy and status across variable room names and keeps targets"] = function()
  local view = require("engawa.view")
  local i18n = require("engawa.i18n")
  local t = i18n.get("en")
  local rooms = {
    { id = "r1", name = "a", history = false },
    { id = "r2", name = "🍵 とても長い日本語ルーム名 with emoji 🎉", history = true, active = true },
  }
  local rows, targets, keys = view.build({
    scope = {},
    state = { rooms = rooms, hidden_rooms = {} },
  }, t, nil, false, true)

  local r1_name, r1_detail = assert(keys["r1"]), assert(keys["r1:detail"])
  local r2_name, r2_detail = assert(keys["r2"]), assert(keys["r2:detail"])
  eq(r1_detail, r1_name + 1)
  eq(r2_detail, r2_name + 1)
  eq(rows[r2_name - 1], "")
  eq(targets[r2_name - 1], nil)
  eq(targets[r1_detail].item.id, "r1")
  eq(targets[r2_detail].item.id, "r2")
  eq(body_column(rows[r1_detail], "Live only"), 4)
  eq(body_column(rows[r2_detail], "Retained"), 4)
  eq(rows[r2_detail]:find("Retained · ● Recently active", 1, true) ~= nil, true)
end

T["dashboard keeps message selection, targets and draft focus through refresh and resize"] = function()
  local client = require("engawa.client")
  local original_start = client.start
  local original_position = vim.g.engawa_position
  local original_language = vim.g.engawa_language
  local original_select = vim.ui.select
  local original_showbreak = vim.go.showbreak
  local state = {
    language = "ja",
    status = "接続しました",
    rooms = { { id = "a", name = "茶室", history = true, active = true } },
    hidden_rooms = { { id = "b", name = "静か", visibility = "muted" } },
    messages = {},
  }
  local retracted = {}
  local select_prompts = {}
  client.start = function(_, ready)
    vim.schedule(ready)
    return {
      close = function() end,
      request = function(op, data, callback)
        if op == "join" then
          state.room = data.id
          callback()
        elseif op == "retract" then
          retracted[#retracted + 1] = data.id
          callback()
        elseif op == "state" then
          callback(nil, vim.deepcopy(state))
        else
          error("unexpected operation: " .. op)
        end
      end,
    }
  end
  vim.ui.select = function(_, opts, callback)
    select_prompts[#select_prompts + 1] = opts.prompt
    callback(nil)
  end
  local dashboard, draft
  local ok, err = xpcall(function()
    vim.g.engawa_position = "right"
    vim.g.engawa_language = "ja"
    vim.go.showbreak = ">>"
    require("engawa").open()
    dashboard = api.nvim_get_current_buf()
    local win = api.nvim_get_current_win()
    eq(vim.wo[win].wrap, true)
    eq(vim.wo[win].linebreak, true)
    eq(vim.wo[win].breakindent, true)
    eq(vim.wo[win].breakindentopt, "list:-1,min:12")
    eq(vim.wo[win].showbreak, "NONE")
    eq(vim.bo[dashboard].formatlistpat, [[^  │ ]])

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
    local detail_row = assert(marked("EngawaPolicyRetained", "あとから読める"))
    eq(marked("EngawaKey", "<Enter>") ~= nil, true)
    -- P works on the stacked room detail row as well as the room name row.
    api.nvim_win_set_cursor(win, { detail_row, 0 })
    vim.cmd("normal P")
    eq(#select_prompts, 1)
    eq(select_prompts[1]:find("茶室", 1, true) ~= nil, true)

    api.nvim_win_set_width(win, 20)
    local narrow = api.nvim_win_text_height(win, {}).all
    api.nvim_win_set_width(win, 60)
    eq(api.nvim_win_text_height(win, {}).all < narrow, true)
    vim.cmd("normal H")
    eq(marked("EngawaMuted", "⊘ ミュート中") ~= nil, true)
    vim.cmd("normal H")
    -- Enter works from the room detail row too.
    api.nvim_win_set_cursor(win, { assert(marked("EngawaPolicyRetained", "あとから読める")), 0 })
    vim.cmd('execute "normal \\<CR>"')
    wait_for("EngawaEmpty", "まだ発言は届いていません。")
    eq(marked("EngawaPolicyRetained", "あとから読める · 直近7日・最大200件") ~= nil, true)
    state.messages = {
      { id = "1", author = "花", sender_key = "first", text = "こんにちは @茶室\n続き" },
      { id = "2", author = "花", sender_key = "self", mine = true, text = "返信" },
    }
    wait_for("EngawaMention", "@茶室")
    local first_body = assert(marked("EngawaMessage", "こんにちは @茶室"))
    local continuation = assert(marked("EngawaMessage", "続き"))
    local own_header = assert(marked("EngawaMineMark", "自分"))
    local own_body = assert(marked("EngawaMineMessage", "返信"))
    local function line_text(row)
      return api.nvim_buf_get_lines(dashboard, row - 1, row, false)[1]
    end
    eq(body_column(line_text(first_body), "こんにちは @茶室"), body_column(line_text(own_body), "返信"))
    eq(body_column(line_text(continuation), "続き"), body_column(line_text(own_body), "返信"))

    -- Retract works when cursor is on the self author header row.
    api.nvim_win_set_cursor(win, { own_header, 0 })
    vim.cmd("normal x")
    eq(retracted, { "2" })
    assert(vim.wait(3500, function()
      return marked("EngawaMineMessage", "返信") ~= nil
    end))

    -- A newly received earlier post can make the selected author heading disappear.
    table.insert(
      state.messages,
      2,
      { id = "prior", author = "花", sender_key = "self", mine = true, text = "先の返信" }
    )
    wait_for("EngawaMineMessage", "先の返信")
    eq(api.nvim_win_get_cursor(win)[1], marked("EngawaMineMessage", "返信"))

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
  vim.ui.select = original_select
  vim.g.engawa_position = original_position
  vim.g.engawa_language = original_language
  vim.go.showbreak = original_showbreak
  assert(ok, err)
end

T["rich references resolve only visible originals and all metadata rows select the enclosing post"] = function()
  local t = require("engawa.i18n").get("en")
  local original = { id = "original-id", author = "Alice", text = "visible original\nsecond line" }
  local rich = {
    id = "rich",
    author = "Bob",
    text = "caption",
    mentioned = true,
    rich = {
      reply_to = original.id,
      repost_of = "missing-id",
      mentions = { string.rep("a", 64) },
      image = { mime = "image/png", size = 68 },
    },
  }
  local state = { room = "r1", rich_messages = true, messages = { original, rich } }
  local room = { id = "r1", name = "Room", history = true }
  local view = require("engawa.view")
  local function build()
    return view.build({ scope = {}, state = state }, t, room, false, false)
  end
  local rows, targets, keys, hl = build()
  local function check(key, needle)
    local row = assert(keys["rich:" .. key])
    eq(rows[row]:find(needle, 1, true) ~= nil, true)
    eq(targets[row].item.id, "rich")
    return row
  end
  check("reply", "visible original second line")
  check("repost", t.unavailable_message)
  check("mentions", string.rep("a", 12))
  check("image", t.image_ref:format("image/png", 68))
  local mention_row = check("mentioned", t.mentioned_you)
  eq(hl[mention_row][1][3], "EngawaMention")

  -- The original has been withdrawn, filtered, or dropped from retained history.
  state.messages = { rich }
  rows, targets, keys = build()
  check("reply", t.unavailable_message)
  eq(table.concat(rows, "\n"):find("visible original", 1, true), nil)
end

return T
