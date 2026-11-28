local T = MiniTest.new_set()
local api = vim.api
local eq = MiniTest.expect.equality

T["an unavailable node leaves one private dashboard that can be closed and reopened"] = function()
  vim.g.engawa_command = vim.fn.tempname()
  vim.cmd("runtime plugin/engawa.lua")
  local original = api.nvim_get_current_win()
  vim.cmd("Engawa")
  local dashboard, window = api.nvim_get_current_buf(), api.nvim_get_current_win()
  local options = vim.bo[dashboard]
  eq(options.buftype, "nofile")
  eq(options.swapfile, false)
  eq(options.undofile, false)
  eq(options.modeline, false)
  eq(options.undolevels, -1)
  eq(options.modifiable, false)
  local text = table.concat(api.nvim_buf_get_lines(dashboard, 0, -1, false), "\n")
  eq(text:find("g:engawa_command", 1, true) ~= nil, true)

  api.nvim_set_current_win(original)
  vim.cmd("Engawa")
  eq(api.nvim_get_current_win(), window)
  eq(#api.nvim_list_wins(), 2)
  vim.cmd("normal q")
  eq(api.nvim_buf_is_valid(dashboard), false)
  eq(api.nvim_get_current_win(), original)
  vim.cmd("Engawa")
  eq(api.nvim_get_current_buf() ~= dashboard, true)
  vim.cmd("normal q")
  eq(api.nvim_get_current_win(), original)
end

return T
