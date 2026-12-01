if vim.g.loaded_engawa then
  return
end
vim.g.loaded_engawa = true

vim.api.nvim_create_user_command("Engawa", function(opts)
  if vim.fn.has("nvim-0.10") == 0 then
    vim.notify(require("engawa.i18n").get().version, vim.log.levels.ERROR)
    return
  end
  local mods = opts.smods
  local placement
  if mods.split ~= "" or mods.vertical or mods.horizontal then
    placement = { split = mods.split, vertical = mods.vertical, horizontal = mods.horizontal }
  end
  require("engawa").open(opts.args, placement)
end, { nargs = "*", desc = require("engawa.i18n").get().command })
