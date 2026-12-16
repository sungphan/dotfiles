-- Run from nvim/ with nvim --headless -u NONE -i NONE -l tests/project-tooling.lua
local root = vim.fn.tempname()
local shim, fixed = root .. "/shims", root .. "/fixed"
vim.env.MISE_DATA_DIR = root
vim.env.XDG_DATA_HOME = root
vim.g.sungp_toolchain_paths = { fixed }
for _, dir in ipairs({ shim, fixed }) do
    vim.fn.mkdir(dir, "p")
    vim.fn.writefile({ "#!/bin/sh", "exit 0" }, dir .. "/node")
    vim.fn.setfperm(dir .. "/node", "rwx------")
end
local function check_node(installing, expected)
    vim.g.sungp_install_lockfile = installing and "bootstrap" or nil
    dofile("lua/config/options.lua")
    assert(vim.fn.exepath("node") == expected .. "/node")
end
check_node(true, fixed)
check_node(false, shim)
vim.fn.delete(root, "rf")

local skills = dofile("lua/integrations/ai_skills.lua")
for _, ft in ipairs({ "javascript", "typescriptreact", "python", "vue", "svelte", "astro" }) do
    vim.bo.filetype = ft
    assert(vim.deep_equal(skills.rules(), { "default", "project_tooling" }))
end
vim.bo.filetype = "lua"
assert(vim.deep_equal(skills.rules(), { "default" }))
