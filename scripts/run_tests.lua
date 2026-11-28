local file = assert(arg[1], "usage: nvim -u NONE -l scripts/run_tests.lua <test file>")
vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.opt.runtimepath:prepend(vim.env.MINI_NVIM or (vim.fn.getcwd() .. "/deps/mini.nvim"))

local test = require("mini.test")
test.setup()
test.run_file(file)
assert(#test.current.all_cases > 0, "no test cases in " .. file)
-- `-l` exits when this script returns; let the scheduled stdout reporter set the exit code.
assert(
  vim.wait(30000, function()
    return not test.is_executing()
  end),
  "MiniTest timed out"
)
