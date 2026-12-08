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
results = { ["/project/main_test.go"] = { status = "failed", short = "build failed: syntax error" } }
local text = context.failed_tests()
assert(text:find("syntax error", 1, true) and not text:find("passed.", 1, true), "file failure reported as passed")
results["/project"] = { status = "failed" }
results["/project/main_test.go::TestA"] = { status = "failed", short = "assertion failed" }
text = context.failed_tests()
assert(text:find("1 failing", 1, true) and text:find("assertion failed", 1, true), "child failure missing")
assert(not text:find("### /project/main_test.go\n", 1, true), "file failure duplicates child")
results = { skipped = { status = "skipped" }, running = { status = "running" }, passed = { status = "passed" } }
text = context.failed_tests()
assert(
    text:find("1 passed", 1, true) and text:find("1 skipped", 1, true) and text:find("1 pending/other", 1, true),
    "non-passing results reported as success"
)
results = { passed = { status = "passed" } }
assert(context.failed_tests():find("1 passed", 1, true))
results = {}
assert(context.failed_tests() == nil, "missing results reported as success")
print("PASS file-level failures, child deduplication, skipped/running and passed results")

local tasks = {}
package.loaded["overseer"] = {
    list_tasks = function()
        return tasks
    end,
}
local buf = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "rerun failed" })
tasks = {
    {
        id = 1,
        time_start = 200,
        name = "rerun build",
        status = "FAILURE",
        get_bufnr = function()
            return buf
        end,
    },
    {
        id = 2,
        time_start = 100,
        name = "old lint",
        status = "SUCCESS",
        get_bufnr = function()
            return nil
        end,
    },
    { id = 3, name = "never started", status = "PENDING" },
}
text = context.latest_task()
assert(
    text:find("rerun build", 1, true) and text:find("rerun failed", 1, true),
    "task creation order overrides latest run"
)
tasks[2].time_start = 200
assert(context.latest_task() == nil, "ambiguous timestamps silently choose a task")
tasks = { tasks[3] }
assert(context.latest_task() == nil, "unstarted task returned as latest output")
vim.api.nvim_buf_delete(buf, { force = true })
print("PASS restarted tasks, pending tasks and ambiguous run times")
