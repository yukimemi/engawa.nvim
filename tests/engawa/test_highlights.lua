local T = MiniTest.new_set()
local api = vim.api
local eq = MiniTest.expect.equality

local function groups_in(buf)
  local found = {}
  for _, mark in ipairs(api.nvim_buf_get_extmarks(buf, require("engawa.highlights").ns, 0, -1, { details = true })) do
    found[mark[4].hl_group] = true
  end
  return found
end

T["named groups link to theme groups, survive ColorScheme and keep user overrides"] = function()
  local hl = require("engawa.highlights")
  api.nvim_set_hl(0, "EngawaRoom", { fg = "#123456" })
  api.nvim_set_hl(0, "EngawaMineMessage", { fg = "#654321" })
  hl.setup()
  eq(api.nvim_get_hl(0, { name = "EngawaRoom" }).fg, 0x123456)
  eq(api.nvim_get_hl(0, { name = "EngawaMineMessage" }).fg, 0x654321)
  eq(api.nvim_get_hl(0, { name = "EngawaMineBar", link = true }).link, "DiagnosticOk")
  eq(api.nvim_get_hl(0, { name = "EngawaKey", link = true }).link, "Special")
  vim.o.background = "light"
  vim.cmd("hi clear")
  vim.cmd("doautocmd ColorScheme")
  eq(api.nvim_get_hl(0, { name = "EngawaKey", link = true }).link, "Special")
  eq(api.nvim_get_hl(0, { name = "EngawaMineBar", link = true }).link, "DiagnosticOk")
  eq(api.nvim_get_hl(0, { name = "EngawaMineMessage", link = true }).link, "String")
  eq(api.nvim_get_hl(0, { name = "EngawaMineMessage", link = false }).bg, nil)
  eq(api.nvim_get_hl(0, { name = "EngawaBold" }).bold, true)
  api.nvim_set_hl(0, "EngawaRoom", {})
  api.nvim_set_hl(0, "EngawaMineMessage", {})
end

T["mention extmarks take precedence over own and other message bodies"] = function()
  local hl = require("engawa.highlights")
  local view = require("engawa.view")
  local i18n = require("engawa.i18n")
  hl.setup()
  local buf = api.nvim_create_buf(false, true)
  local t = i18n.get("ja")
  local room = { id = "r1", name = "茶室", history = true }
  local rows, _, _, spans = view.build({
    scope = {},
    state = {
      room = "r1",
      rooms = { room },
      messages = {
        { id = "m1", author = "花", sender_key = "k1", text = "こんにちは @茶室" },
        { id = "m2", author = "ゆき", mine = true, text = "了解 @花 さん" },
      },
    },
  }, t, room, false, false)
  api.nvim_buf_set_lines(buf, 0, -1, false, rows)
  hl.paint(buf, spans)
  local marks = api.nvim_buf_get_extmarks(buf, hl.ns, 0, -1, { details = true })
  local body_prio, mine_body_prio, mention_prios = nil, nil, {}
  for _, mark in ipairs(marks) do
    local detail = mark[4]
    local line = api.nvim_buf_get_lines(buf, mark[2], mark[2] + 1, false)[1]
    eq(detail.end_col <= #line, true)
    if detail.hl_group == "EngawaMessage" then
      body_prio = detail.priority
    elseif detail.hl_group == "EngawaMineMessage" then
      mine_body_prio = detail.priority
    elseif detail.hl_group == "EngawaMention" then
      mention_prios[line:sub(mark[3] + 1, detail.end_col)] = detail.priority
    end
  end
  eq(body_prio ~= nil, true)
  eq(mine_body_prio ~= nil, true)
  eq(mention_prios["@茶室"] > body_prio, true)
  eq(mention_prios["@花"] > mine_body_prio, true)
  api.nvim_buf_delete(buf, { force = true })
end

T["author colour is stable and mentions use UTF-8 byte ranges"] = function()
  local hl = require("engawa.highlights")
  eq(hl.author({ sender_key = "abc" }), hl.author({ sender_key = "abc", author = "x" }))
  eq(hl.mention_spans("hi @bob, a@b", 10, {}), { { 13, 17, "EngawaMention" } })
  eq(hl.mention_spans("花 @茶室, @élise", 2, {}), {
    { 6, 13, "EngawaMention" },
    { 15, 22, "EngawaMention" },
  })
end

T["dashboard rows are decorated with spans inside the line, including wide text"] = function()
  vim.g.engawa_language = "ja"
  vim.g.engawa_command = vim.fn.tempname()
  vim.cmd("runtime plugin/engawa.lua")
  vim.cmd("Engawa")
  local buf = api.nvim_get_current_buf()
  local found = groups_in(buf)
  eq(found.EngawaBrand, true)
  eq(found.EngawaError, true)
  eq(found.EngawaKey, true)
  eq(api.nvim_get_option_value("winhighlight", { win = 0 }), "CursorLine:EngawaSelected")
  for _, mark in ipairs(api.nvim_buf_get_extmarks(buf, require("engawa.highlights").ns, 0, -1, { details = true })) do
    local len = #api.nvim_buf_get_lines(buf, mark[2], mark[2] + 1, false)[1]
    eq(mark[4].end_col <= len, true)
  end
  vim.cmd("normal q")
  vim.g.engawa_language = nil
end

return T
