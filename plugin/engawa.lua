if vim.g.loaded_engawa then
  return
end
vim.g.loaded_engawa = true

vim.api.nvim_create_user_command("Engawa", function(opts)
  if vim.fn.has("nvim-0.10") == 0 then
    vim.notify(require("engawa.i18n").get().version, vim.log.levels.ERROR)
    return
  end
  require("engawa").open(opts.args)
end, { nargs = "*", desc = require("engawa.i18n").get().command })
