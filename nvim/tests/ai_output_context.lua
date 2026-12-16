vim.opt.rtp:prepend(vim.fn.getcwd())
local context = require("integrations.ai_context")
local results = {}
package.loaded["neotest"] = { state = {
    adapter_ids = function()
        return { "go" }
    end,
} }
context.neotest_consumer({
    get_results = function()
        return results
    end,
})
results = {
    ["/project/main_test.go"] = { status = "failed", short = "build failed: syntax error" },
    ["/project-other/private_test.go::TestAccount"] = { status = "failed", short = "OTHER_PROJECT_LOG" },
}
local text = context.failed_tests("/project")
assert(text:find("syntax error", 1, true) and not text:find("passed.", 1, true), "file failure reported as passed")
assert(not text:find("OTHER_PROJECT_LOG", 1, true), "another repo's failing test leaked into context")
results["/project"] = { status = "failed" }
results["/project/main_test.go::TestA"] = { status = "failed", short = "assertion failed" }
text = context.failed_tests("/project")
assert(text:find("1 failing", 1, true) and text:find("assertion failed", 1, true), "child failure missing")
assert(not text:find("### /project/main_test.go\n", 1, true), "file failure duplicates child")
results = {
    ["/project/test.go::skipped"] = { status = "skipped" },
    ["/project/test.go::running"] = { status = "running" },
    ["/project/test.go::passed"] = { status = "passed" },
}
text = context.failed_tests("/project")
assert(
    text:find("1 passed", 1, true) and text:find("1 skipped", 1, true) and text:find("1 pending/other", 1, true),
    "non-passing results reported as success"
)
results = { ["/project/test.go::passed"] = { status = "passed" } }
assert(context.failed_tests("/project"):find("1 passed", 1, true))
assert(context.failed_tests("/another") == nil, "another project's results reported as success")
print("PASS file-level failures, child deduplication, skipped/running and passed results")

local tasks = {}
-- latest_task resolves task.cwd to a project root, so the fixture needs real repos:
-- the task project and a nested repository whose tasks must stay private.
local task_fixture = vim.fn.tempname()
local task_project, nested_project = task_fixture .. "/project", task_fixture .. "/project/private"
for _, repo in ipairs({ task_project, nested_project }) do
    assert(vim.system({ "git", "init", "-q", repo }):wait(5000).code == 0)
end
package.loaded["overseer"] = {
    list_tasks = function()
        return tasks
    end,
}
local task_buffers = {}
local function task(fields, output)
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { output })
    table.insert(task_buffers, buf)
    fields.get_bufnr = function()
        return buf
    end
    return fields
end
local latest =
    task({ id = 1, time_start = 200, name = "rerun build", cwd = task_project, status = "FAILURE" }, "rerun failed")
local older =
    task({ id = 2, time_start = 100, name = "old lint", cwd = task_project, status = "SUCCESS" }, "OLD_LINT_OUTPUT")
local pending = task({ id = 3, name = "never started", cwd = task_project, status = "PENDING" }, "PENDING_OUTPUT")
local private = task(
    { id = 4, time_start = 300, name = "private build", cwd = nested_project, status = "FAILURE" },
    "PRIVATE_OUTPUT"
)
tasks = { latest, older, pending, private }
results = { ["/project/private/test.go"] = { status = "failed", short = "private" } }
assert(context.failed_tests("/project") == nil, "unmarked child test leaked")
text = context.latest_task(task_project)
assert(
    text and text:find("Latest task (FAILURE)", 1, true) and text:find("rerun failed", 1, true),
    "task creation order overrides latest run"
)
assert(not text:find("rerun build", 1, true), "task name, which can hold the full command, was shared")
for _, other in ipairs({ "OLD_LINT_OUTPUT", "PENDING_OUTPUT", "PRIVATE_OUTPUT" }) do
    assert(not text:find(other, 1, true), "latest task output mixed with " .. other)
end
text = context.latest_task(nested_project)
assert(text and text:find("PRIVATE_OUTPUT", 1, true), "nested project's own task missing")
assert(not text:find("rerun failed", 1, true), "parent project's task leaked into nested project")
older.time_start = 200
local reason
text, reason = context.latest_task(task_project)
assert(text == nil and reason:find("same second", 1, true), "ambiguous timestamps silently choose a task")
tasks = { pending }
text, reason = context.latest_task(task_project)
assert(text == nil and reason:find("No Overseer task", 1, true), "unstarted task returned as latest output")
for _, buf in ipairs(task_buffers) do
    vim.api.nvim_buf_delete(buf, { force = true })
end
vim.fn.delete(task_fixture, "rf")
print("PASS restarted tasks, pending tasks and ambiguous run times")

local fixture = vim.fn.tempname()
local work, personal = fixture .. "/work", fixture .. "/personal"
for _, repo in ipairs({ work, personal }) do
    assert(vim.system({ "git", "init", "-q", repo }):wait(5000).code == 0)
end
local source = vim.api.nvim_create_buf(false, false)
vim.api.nvim_buf_set_name(source, work .. "/app.py")
results = {
    [work .. "/test_app.py::test_work"] = { status = "failed", short = "WORK_FAILURE" },
    [personal .. "/test_app.py::test_personal"] = { status = "failed", short = "PERSONAL_FAILURE" },
}
local sent
local module = require("integrations.ai_context.tests").new({
    buffer_context = { bufnr = source },
    Chat = {
        add_message = function(_, message)
            sent = message.content
        end,
    },
})
module:chat_render()
assert(sent and sent:find("WORK_FAILURE", 1, true) and not sent:find("PERSONAL_FAILURE", 1, true))

local terminal = vim.api.nvim_create_buf(false, true)
local child = fixture .. "/child"
vim.fn.mkdir(child, "p")
vim.api.nvim_buf_set_name(terminal, "term://" .. child .. "//123:shell")
assert(not context.terminal_in_project(fixture, terminal), "unmarked child terminal leaked")
vim.fn.writefile({}, fixture .. "/.project-root")
assert(context.terminal_in_project(fixture, terminal), "same project terminal missing")
local cli_prompt
local session = {
    bufnr = terminal,
    send = function(_, prompt, opts)
        assert(opts.submit)
        cli_prompt = prompt
    end,
}
package.loaded["codecompanion.interactions.cli"] = {
    last_cli = function()
        return session
    end,
}
vim.api.nvim_buf_set_name(terminal, "term://" .. personal .. "//123:agent")
assert(module:cli_render(session) == nil, "test output was shared with another project's CLI")
vim.api.nvim_buf_set_name(terminal, "term://" .. work .. "//123:agent")
assert(module:cli_render() == nil, "test output was shared without a verified CLI recipient")
local other_terminal = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_name(other_terminal, "term://" .. personal .. "//456:agent")
assert(
    module:cli_render({ bufnr = other_terminal }) == nil,
    "test output followed the last CLI instead of the recipient"
)
local scoped = assert(module:cli_render(session))
assert(scoped.block:find("WORK_FAILURE", 1, true) and not scoped.block:find("PERSONAL_FAILURE", 1, true))

package.loaded["codecompanion.config"] = {
    can_send_code = function()
        return true
    end,
}
package.loaded["codecompanion.utils.context"] = {
    get = function()
        return { bufnr = source }
    end,
}
local keymaps = require("plugins.ai")[1].keys
local fix_tests = assert(vim.iter(keymaps):find(function(mapping)
    return mapping[1] == "<leader>aX"
end))[2]
vim.api.nvim_buf_set_name(terminal, "term://" .. personal .. "//123:agent")
fix_tests()
assert(not cli_prompt, "shortcut sent a prompt to another project's CLI")
vim.api.nvim_buf_set_name(terminal, "term://" .. work .. "//123:agent")
fix_tests()
assert(cli_prompt and cli_prompt:find("WORK_FAILURE", 1, true) and not cli_prompt:find("PERSONAL_FAILURE", 1, true))
cli_prompt = nil
results[work .. "/test_app.py::test_work"] = nil
fix_tests()
assert(not cli_prompt, "shortcut asked an agent to fix tests without matching results")
local plugins = vim.env.SUNGP_TEST_PLUGIN_ROOT or (vim.fn.stdpath("data") .. "/lazy")
vim.opt.rtp:prepend(plugins .. "/codecompanion.nvim")
local fix_diagnostics = assert(vim.iter(keymaps):find(function(mapping)
    return mapping[1] == "<leader>aD"
end))[2]
local namespace = vim.api.nvim_create_namespace("test-cli-diagnostics")
vim.diagnostic.set(namespace, source, { { lnum = 0, col = 0, message = "WORK_DIAGNOSTIC" } })
vim.api.nvim_buf_set_name(terminal, "term://" .. personal .. "//123:agent")
fix_diagnostics()
assert(not cli_prompt, "diagnostics were sent to another project's CLI")
vim.api.nvim_buf_set_name(terminal, "term://" .. work .. "//123:agent")
fix_diagnostics()
assert(cli_prompt and cli_prompt:find("WORK_DIAGNOSTIC", 1, true), "same-project CLI missed the diagnostic")
cli_prompt = nil
local config = require("codecompanion.config")
local can_send_code = config.can_send_code
config.can_send_code = function()
    return false
end
fix_diagnostics()
assert(not cli_prompt, "shortcut ignored the editor-context privacy setting")
config.can_send_code = can_send_code
vim.diagnostic.reset(namespace, source)
fix_diagnostics()
assert(not cli_prompt, "shortcut submitted a prompt without diagnostics")
local fix_terminal = assert(vim.iter(keymaps):find(function(mapping)
    return mapping[1] == "<leader>aT"
end))[2]
local shell = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(shell, 0, -1, false, { "WORK_TERMINAL_OUTPUT" })
fix_terminal()
assert(not cli_prompt, "shortcut submitted without a source terminal")
_G.codecompanion_last_terminal = shell
vim.api.nvim_buf_set_name(shell, "term://" .. personal .. "//789:shell")
fix_terminal()
assert(not cli_prompt, "shortcut submitted another project's terminal output")
vim.api.nvim_buf_set_name(shell, "term://" .. work .. "//789:shell")
vim.api.nvim_buf_set_name(terminal, "term://" .. personal .. "//123:agent")
fix_terminal()
assert(not cli_prompt, "terminal output was sent to another project's CLI")
vim.api.nvim_buf_set_name(terminal, "term://" .. work .. "//123:agent")
fix_terminal()
assert(cli_prompt and cli_prompt:find("WORK_TERMINAL_OUTPUT", 1, true), "same-project CLI missed terminal output")
_G.codecompanion_last_terminal = nil
vim.fn.delete(fixture, "rf")
print("PASS chat context follows the source project and CLI context checks the agent's project")
