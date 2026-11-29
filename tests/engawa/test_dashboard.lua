local T = MiniTest.new_set()
local api = vim.api
local eq = MiniTest.expect.equality

T["an unavailable node leaves one private dashboard that can be closed and reopened"] = function()
  vim.g.engawa_language = nil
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
  eq(text:find("engawa not found. Check PATH or g:engawa_command.", 1, true) ~= nil, true)
  eq(text:find("Veranda  /  Choose a room", 1, true) ~= nil, true)
  eq(vim.fn.maparg("b", "n", false, true).desc, "Leave the room and return to the veranda")
  eq(vim.fn.maparg("M", "n"), "")
  eq(vim.fn.maparg("m", "n"), "")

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

T["Japanese startup errors and shortcuts work before the node is available"] = function()
  vim.g.engawa_language = "ja"
  vim.g.engawa_command = vim.fn.tempname()
  vim.cmd("runtime plugin/engawa.lua")
  vim.cmd("Engawa")
  local text = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n")
  eq(text:find("engawa が見つかりません。", 1, true) ~= nil, true)
  eq(text:find("縁側  /  履歴の設定", 1, true) ~= nil, true)
  eq(vim.fn.maparg("b", "n", false, true).desc, "退室して縁側に戻る")
  vim.cmd("normal q")
  vim.g.engawa_language = nil
end

T["only recognized legacy statuses are translated; diagnostic data is preserved"] = function()
  local i18n = require("engawa.i18n")
  vim.g.engawa_language = nil
  local en, ja = i18n.get(), i18n.get("ja")
  local old = { status = "非公開ロビーに接続" }
  eq(i18n.status(old, en), "Connected to the private veranda")
  eq(i18n.status(old, ja), "非公開の縁側に接続")
  eq(
    i18n.status({ status = "招待用リレーに接続できません: 例: 42%" }, en),
    "Cannot connect to the invitation relay: 例: 42%"
  )
  eq(i18n.status({ status = "unknown diagnostic: %1" }, ja), "unknown diagnostic: %1")
  eq(i18n.status({ language = "ja", status = "招待用リレーに接続中" }, en), "招待用リレーに接続中")
  eq(i18n.get("unsupported").veranda, "Veranda")
  vim.g.engawa_language = "en"
  eq(i18n.get("ja").veranda, "Veranda")
  vim.g.engawa_language = "ja"
  eq(i18n.get("en").veranda, "縁側")
  vim.g.engawa_language = nil
end

T["split position sets the actual dashboard layout without changing split options"] = function()
  vim.g.engawa_command = vim.fn.tempname()
  vim.cmd("runtime plugin/engawa.lua")
  local original = api.nvim_get_current_win()
  for _, position in ipairs({ "left", "right", "bottom" }) do
    vim.g.engawa_position = position
    vim.cmd("Engawa")
    local dashboard = api.nvim_get_current_win()
    local first, second = original, dashboard
    if position == "left" then
      first, second = dashboard, original
    end
    eq(vim.fn.winlayout(), { position == "bottom" and "col" or "row", { { "leaf", first }, { "leaf", second } } })
    vim.cmd("normal q")
    eq(api.nvim_get_current_win(), original)
  end
  vim.g.engawa_position = "' | quitall"
  pcall(vim.cmd, "Engawa")
  eq(api.nvim_get_current_win(), original)
  eq(#api.nvim_list_wins(), 1)
  vim.g.engawa_position = nil
end

return T
