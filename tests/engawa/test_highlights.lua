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
  hl.setup()
  eq(api.nvim_get_hl(0, { name = "EngawaRoom" }).fg, 0x123456)
  eq(api.nvim_get_hl(0, { name = "EngawaKey", link = true }).link, "Special")
  vim.o.background = "light"
  vim.cmd("hi clear")
  vim.cmd("doautocmd ColorScheme")
  eq(api.nvim_get_hl(0, { name = "EngawaKey", link = true }).link, "Special")
  eq(api.nvim_get_hl(0, { name = "EngawaBold" }).bold, true)
  api.nvim_set_hl(0, "EngawaRoom", {})
end

T["author colour is stable and hint keys are separated from descriptions"] = function()
  local hl = require("engawa.highlights")
  eq(hl.author({ sender_key = "abc" }), hl.author({ sender_key = "abc", author = "x" }))
  local spans = hl.hint_spans("i Write a message   q Close", 2)
  eq(spans[1], { 2, 3, "EngawaKey" })
  eq(spans[2], { 4, 19, "EngawaHint" })
  eq(spans[3], { 22, 23, "EngawaKey" })
  local m = hl.mention_spans("hi @bob, a@b", 10, {})
  eq(m, { { 13, 17, "EngawaMention" } })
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
