-- Run in nvim/ with nvim --headless -u NONE -i NONE -l tests/ai-output.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
local sharing = false
package.loaded["codecompanion.config"] = {
    can_send_code = function()
        return sharing
    end,
}
local ctx = require("integrations.ai_context")
local quick = require("integrations.ai_quick")
local prompt = require("integrations.codecompanion").prompt_library()["Commit message"].prompts[1]
assert(prompt.opts.contains_code)
local calls = 0
vim.system = function(argv)
    calls = calls + 1
    local text = argv[#argv] == "--patch" and string.rep("x", 24577) or "demo | 1 +"
    return {
        wait = function()
            return { code = 0, stdout = text }
        end,
    }
end
quick.commit_message()
assert(not prompt.content():find("demo") and calls == 0)
sharing = true
assert(prompt.content():find("File summary") and calls == 2)
local render = require("integrations.commit_prompt").render
assert(render({ code = 0, stdout = string.rep("x", 24576) }))
assert(not render({ code = 0, stdout = ":123 U\tfile\n\ncontent" }))
assert(not render({ code = 1, stdout = "failed" }))

local root = vim.fn.tempname()
vim.fn.mkdir(root .. "/.git", "p")
root = vim.uv.fs_realpath(root)
local buf = vim.api.nvim_get_current_buf()
local task = {
    name = "private-name",
    cmd = { "run", "private-argument" },
    cwd = root,
    time_start = 1,
    status = "FAILURE",
    get_bufnr = function()
        return buf
    end,
}
package.loaded.overseer = {
    list_tasks = function()
        return { task }
    end,
}
local function output(lines)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    return ctx.latest_task(root)
end
local text = assert(output({ string.rep("x", 100000), "last line" }))
assert(#text < 24576 and text:find("last line") and not text:find("private"))
assert(not output({ string.rep("x", 100000) }))
for _, line in ipairs({
    "-----BEGIN RSA PRIVATE KEY-----",
    "TOKEN=example",
    "Authorization: Bearer example",
    "postgres://user:pass@db",
    "--api-key example",
}) do
    local blocked, warning = output({ line })
    assert(not blocked and warning:find("credentials"), line)
end

local results = {}
local file = root .. "/sample.py"
package.loaded.neotest = { state = {
    adapter_ids = function()
        return { "demo" }
    end,
} }
ctx.neotest_consumer({
    get_results = function()
        return results
    end,
})
vim.fn.writefile({ string.rep("x", 100000), "last failure" }, file)
results[file] = { status = "failed", short = "parent failure" }
results[file .. "::a"] = { status = "failed", output = file }
local one = assert(ctx.failed_tests(root))
assert(one:find("last failure") and not one:find("parent failure") and #one < 24576)
for i = 1, 1000 do
    results[file .. "::case" .. i] = { status = "failed", short = string.rep("x", 1024) }
end
local start = vim.uv.hrtime()
local many = assert(ctx.failed_tests(root))
assert(#many <= 24576 and many:find("failures omitted") and many:find("1001 failing"))
print("1001 failures", #many, "bytes", math.floor((vim.uv.hrtime() - start) / 1e6), "ms")

vim.api.nvim_buf_set_name(buf, file)
vim.bo.filetype = "python"
ctx.capture = function()
    return { bufnr = buf, path = file, start_line = 1 }
end
vim.ui.input = function(_, cb)
    cb("test")
end
package.loaded["integrations.ai_quick_config"] = {
    get = function()
        return { kind = "HTTP", name = "mock" }
    end,
}
local sent = false
package.loaded.codecompanion = {
    chat = function()
        assert(require("integrations.ai_skills").rules()[2] == "project_tooling")
        sent = true
    end,
}
quick.ask()
assert(sent and vim.fn.getcwd() == root)
vim.cmd.tabclose()
vim.fn.delete(root, "rf")
