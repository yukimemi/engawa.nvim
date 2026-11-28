if vim.g.loaded_engawa then
  return
end
vim.g.loaded_engawa = true

vim.api.nvim_create_user_command("Engawa", function()
  if vim.fn.has("nvim-0.10") == 0 then
    vim.notify("engawa.nvim requires Neovim >= 0.10", vim.log.levels.ERROR)
    return
  end
  require("engawa").open()
end, { desc = "縁側のダッシュボードを開く" })
