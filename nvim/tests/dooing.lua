vim.opt.rtp:prepend(vim.fn.getcwd())
vim.opt.rtp:prepend(vim.fs.joinpath(vim.env.SUNGP_TEST_PLUGIN_ROOT or vim.fn.stdpath("data") .. "/lazy", "dooing"))

local fixture = vim.fn.tempname()
vim.fn.mkdir(fixture, "p")
fixture = assert(vim.uv.fs_realpath(fixture))
local a, b, c = fixture .. "/a", fixture .. "/b", fixture .. "/c"
for _, repo in ipairs({ a, b, c }) do
    assert(vim.system({ "git", "init", "-q", repo }):wait(5000).code == 0)
end
for _, repo in ipairs({ a, b }) do
    vim.fn.writefile({ "[]" }, repo .. "/dooing.json")
end

local spec = require("plugins.dooing")[1]
spec.opts.save_path = fixture .. "/global.json"
spec.opts.due_notifications.on_open = false
spec.config(nil, spec.opts)
local state = require("dooing.state")
require("dooing.ui").toggle_todo_window = function() end
local select, input
vim.ui.select = function(_, _, callback)
    select = callback
end
vim.ui.input = function(_, callback)
    input = callback
end

vim.cmd.cd({ args = { a } })
vim.cmd.edit({ args = { b .. "/file.txt" } })
vim.cmd.DooingLocal()
assert(state.current_save_path == b .. "/dooing.json", "project TODO followed cwd instead of the buffer")
assert(vim.fn.getcwd() == a)

vim.cmd.edit({ args = { c .. "/file.txt" } })
vim.cmd.DooingLocal()
select("No")
select = nil
require("dooing").open_project_todo()
assert(not select and state.current_save_path == b .. "/dooing.json", "cancelled creation changed the active project")

vim.cmd.DooingLocal()
select("Yes")
vim.cmd.edit({ args = { a .. "/file.txt" } })
vim.cmd.DooingLocal()
input("my-todos.json")
assert(state.current_save_path == c .. "/my-todos.json", "creation followed the newer project instead of the prompt")
assert(vim.fn.filereadable(c .. "/my-todos.json") == 1)
assert(vim.fn.filereadable(a .. "/my-todos.json") == 0)

select = nil
require("dooing").open_project_todo()
assert(not select and state.current_save_path == c .. "/my-todos.json", "due-item reopen prompted for the default file")
vim.fn.writefile({ "[]" }, c .. "/dooing.json")
vim.cmd.edit({ args = { c .. "/file.txt" } })
vim.cmd.DooingLocal()
assert(state.current_save_path == c .. "/my-todos.json", "reopening the same project switched to the default file")

vim.cmd.cd({ args = { vim.fs.dirname(fixture) } })
vim.fn.delete(fixture, "rf")
print("PASS project TODO follows the buffer and keeps its repo during creation")
