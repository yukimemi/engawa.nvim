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
  eq(text:find("Veranda · Choose a room", 1, true) ~= nil, true)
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
  eq(text:find("縁側 · 履歴の設定", 1, true) ~= nil, true)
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
  for _, position in ipairs({ false, "left", "right", "bottom" }) do
    vim.g.engawa_position = position or nil
    vim.cmd("Engawa")
    local dashboard = api.nvim_get_current_win()
    local first, second = original, dashboard
    if position == "left" then
      first, second = dashboard, original
    end
    local axis = (not position or position == "bottom") and "col" or "row"
    eq(vim.fn.winlayout(), { axis, { { "leaf", first }, { "leaf", second } } })
    vim.cmd("normal q")
    eq(api.nvim_get_current_win(), original)
  end
  vim.g.engawa_position = "' | quitall"
  pcall(vim.cmd, "Engawa")
  eq(api.nvim_get_current_win(), original)
  eq(#api.nvim_list_wins(), 1)
  vim.g.engawa_position = nil
end

local function mark_current(layout)
  if layout[1] == "leaf" then
    if layout[2] == api.nvim_get_current_win() then
      layout[2] = "current"
    end
  else
    for _, child in ipairs(layout[2]) do
      mark_current(child)
    end
  end
  return layout
end

T["split modifiers place the dashboard exactly like a native split in a nested layout"] = function()
  vim.g.engawa_command = vim.fn.tempname()
  vim.g.engawa_position = "invalid"
  vim.cmd("runtime plugin/engawa.lua")
  vim.cmd("vsplit")
  vim.cmd("split")
  local anchor = api.nvim_get_current_win()
  local right, below = vim.o.splitright, vim.o.splitbelow
  for _, option in ipairs({ true, false }) do
    vim.o.splitright, vim.o.splitbelow = option, option
    for _, mods in ipairs({
      "botright vertical",
      "topleft vertical",
      "botright",
      "topleft",
      "aboveleft vertical",
      "belowright horizontal",
      "vertical",
      "horizontal",
      "horizontal vertical",
      "vertical horizontal",
    }) do
      vim.cmd(mods .. " split")
      local expected = mark_current(vim.fn.winlayout())
      vim.cmd("close")
      api.nvim_set_current_win(anchor)
      vim.cmd(mods .. " Engawa")
      eq(mark_current(vim.fn.winlayout()), expected)
      vim.cmd("normal q")
      api.nvim_set_current_win(anchor)
    end
  end
  vim.cmd("only")
  vim.o.splitright, vim.o.splitbelow = right, below
  vim.g.engawa_position = nil
end

T["placement overrides last one opening and unrelated modifiers keep the default"] = function()
  vim.g.engawa_command = vim.fn.tempname()
  vim.g.engawa_position = "left"
  vim.cmd("runtime plugin/engawa.lua")
  local original = { "leaf", api.nvim_get_current_win() }
  local right, below = vim.o.splitright, vim.o.splitbelow
  vim.cmd("botright Engawa")
  eq(vim.fn.winlayout(), { "col", { original, { "leaf", api.nvim_get_current_win() } } })
  vim.cmd("normal q")
  for _, cmd in ipairs({ "Engawa", "silent tab Engawa" }) do
    vim.cmd(cmd)
    eq(#api.nvim_list_tabpages(), 1)
    eq(vim.fn.winlayout(), { "row", { { "leaf", api.nvim_get_current_win() }, original } })
    vim.cmd("normal q")
  end
  eq({ vim.g.engawa_position, vim.o.splitright, vim.o.splitbelow }, { "left", right, below })
  vim.g.engawa_position = nil
end

T["lazy command replay preserves placement and destination; reopening focuses the same session"] = function()
  local client = require("engawa.client")
  local start, scopes = client.start, {}
  client.start = function(scope)
    table.insert(scopes, scope)
    return { close = function() end }
  end
  vim.g.loaded_engawa = nil
  api.nvim_create_user_command("Engawa", function(opts)
    api.nvim_del_user_command("Engawa")
    vim.cmd("runtime plugin/engawa.lua")
    vim.cmd({ cmd = "Engawa", args = opts.fargs, mods = opts.smods })
  end, { nargs = "*" })
  local original = api.nvim_get_current_win()
  vim.cmd("botright vertical Engawa public #Tea room")
  local window, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
  local layout = { "row", { { "leaf", original }, { "leaf", window } } }
  eq(vim.fn.winlayout(), layout)
  local text = table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
  eq(text:find("Looking for #Tea room…", 1, true) ~= nil, true)
  api.nvim_set_current_win(original)
  vim.cmd("topleft vertical Engawa")
  eq(api.nvim_get_current_win(), window)
  eq(api.nvim_get_current_buf(), buf)
  eq(vim.fn.winlayout(), layout)
  eq(scopes, { { name = "public" } })
  vim.cmd("normal q")
  client.start = start
end

return T
