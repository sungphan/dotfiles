-- CI runs this with an empty data directory before restoring plugins.
if vim.env.DOTFILES_TEST_FRESH_LAZY ~= "1" then
    return
end

local path = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
assert(not vim.uv.fs_stat(path), "expected a fresh lazy.nvim install")
package.loaded.lazy = { setup = function() end }
package.loaded["config.theme"] = { load = function() end }
dofile(vim.fn.stdpath("config") .. "/lua/config/lazy.lua")

local lockfile = vim.fn.stdpath("config") .. "/lazy-lock.json"
local lock = vim.json.decode(table.concat(vim.fn.readfile(lockfile), "\n"))
local head = vim.fn.system({ "git", "-C", path, "rev-parse", "HEAD" })
assert(vim.v.shell_error == 0 and vim.trim(head) == lock["lazy.nvim"].commit, "fresh checkout differs from lockfile")
