vim.opt.rtp:prepend(vim.fn.getcwd())
local quick = require("integrations.ai_quick")
local quick_settings = require("integrations.ai_quick_config")
local get_settings = quick_settings.get
quick_settings.get = function()
    return { kind = "CLI", name = "codex" }
end

local fixture = vim.fn.tempname() .. "-ai-context"
vim.fn.mkdir(fixture, "p")
fixture = assert(vim.uv.fs_realpath(fixture))
local system, backend, run = vim.system, quick.backend, quick.run
local input, setreg = vim.ui.input, vim.fn.setreg
local a, b = fixture .. "/a", fixture .. "/b"
for _, root in ipairs({ a, b }) do
    vim.fn.mkdir(root, "p")
    assert(system({ "git", "init", "-q", root }):wait(5000).code == 0)
    vim.fn.writefile({ "draft" }, root .. "/.git/COMMIT_EDITMSG")
end
local source = vim.api.nvim_get_current_buf()
vim.api.nvim_buf_set_name(source, b .. "/source.lua")
local cwd
quick.backend = function()
    return "codex"
end
vim.system = function(_, opts)
    cwd = opts.cwd
    return {
        is_closing = function()
            return true
        end,
    }
end
local view = quick.run("test")
assert(cwd == b, "popup loses source project")
vim.api.nvim_win_close(view.win, true)
view = quick.run("test", { cwd = a })
assert(cwd == a, "explicit cwd ignored")
vim.api.nvim_win_close(view.win, true)
local answer
vim.ui.input = function(_, callback)
    answer = callback
end
local cli_settings = quick_settings.get
quick_settings.get = function()
    return { kind = "HTTP", name = "test" }
end
package.loaded["codecompanion.utils.context"] = {
    get = function(bufnr)
        return { bufnr = bufnr, path = vim.api.nvim_buf_get_name(bufnr), start_line = 1 }
    end,
}
local chat_context
local chat_args
local share_code = true
package.loaded["codecompanion.config"] = { can_send_code = function() return share_code end }
package.loaded.codecompanion = {
    chat = function(opts)
        chat_args = opts
        cwd, chat_context = vim.fn.getcwd(), opts.context
    end,
}
quick.ask()
vim.api.nvim_buf_set_name(source, a .. "/source.lua")
answer("test")
assert(cwd == b, "input callback loses source project")
assert(chat_context.path == b .. "/source.lua", "input callback loses source file")
vim.cmd.tabclose()
vim.api.nvim_buf_set_name(source, b .. "/source.lua")
share_code = false
vim.api.nvim_buf_set_lines(source, 0, -1, false, { "private code" })
vim.cmd.normal({ args = { "ggV" }, bang = true })
quick.ask()
answer("A plain question")
assert(chat_args.user_prompt == "A plain question" and chat_args.stop_context_insertion)
assert(not chat_args.context.is_visual and not chat_args.context.code and #chat_args.context.lines == 0)
vim.cmd.tabclose()
vim.api.nvim_buf_set_lines(source, 0, -1, false, {})
local previous_cwd = cwd
quick.commit_message()
assert(cwd == previous_cwd, "commit drafting queried Git with code sharing disabled")
local pick = quick_settings.pick
local choose
share_code = true
quick_settings.get = function() return nil end
quick_settings.pick = function(callback) choose = callback end
vim.api.nvim_buf_set_lines(source, 0, -1, false, { "private selection" })
vim.cmd.normal({ args = { "ggV" }, bang = true })
quick.ask()
answer("Explain the issue")
assert(choose, "Quick AI did not wait for the provider picker")
share_code = false
choose({ kind = "HTTP", name = "test" })
assert(chat_args.user_prompt == "Explain the issue" and chat_args.stop_context_insertion)
assert(not chat_args.context.is_visual and not chat_args.context.code)
vim.cmd.tabclose()
vim.api.nvim_buf_set_lines(source, 0, -1, false, {})
share_code = true
choose = nil
quick.run("private staged diff", { requires_code = true })
assert(choose, "commit draft did not wait for the provider picker")
share_code = false
local mock_backend = quick.backend
quick.backend = function() error("commit draft reached CLI dispatch with sharing disabled") end
choose({ kind = "CLI", name = "codex" })
quick.backend = mock_backend
quick_settings.pick = pick
share_code = true
quick_settings.get = cli_settings
vim.ui.input = input
print("PASS Quick AI preserves source project across UI changes")

local commit_a = vim.fn.bufadd(a .. "/.git/COMMIT_EDITMSG")
vim.fn.bufload(commit_a)
vim.bo[commit_a].filetype = "gitcommit"
vim.cmd.vsplit()
local commit_win = vim.api.nvim_get_current_win()
vim.api.nvim_win_set_buf(commit_win, commit_a)
vim.cmd.wincmd("p")
local accept, copied, prompt
local draft_cwd
quick.run = function(text, opts)
    prompt = text
    draft_cwd = opts.cwd
    accept = opts.on_accept
end
vim.fn.setreg = function(_, value)
    copied = value
end
local staged_diff = "staged diff"
local diff_calls = 0
vim.system = function(cmd, opts, callback)
    if cmd[2] == "rev-parse" or cmd[2] == "stripspace" then
        return system(cmd, opts, callback)
    end
    diff_calls = diff_calls + 1
    local result = { code = 0, stdout = vim.tbl_contains(cmd, "--stat=100,70,50") and "file statistics" or staged_diff }
    if not callback then
        return {
            wait = function()
                return result
            end,
        }
    end
    callback(result)
    return {}
end
local notify = vim.notify
local notice
vim.notify = function(message)
    notice = message
end
local bare = fixture .. "/bare.git"
assert(system({ "git", "init", "--bare", "-q", bare }):wait(5000).code == 0)
for _, path in ipairs({ fixture .. "/outside.lua", bare .. "/config" }) do
    notice = nil
    vim.api.nvim_buf_set_name(source, path)
    quick.commit_message()
    assert(diff_calls == 0 and not accept and notice and notice:find("Git working tree", 1, true), path)
end
vim.fn.mkdir(b .. "/src")
vim.api.nvim_buf_set_name(source, b .. "/src/source.lua")
vim.notify = notify
local select, executable, lazygit = vim.ui.select, vim.fn.executable, package.loaded["integrations.lazygit"]
local choose_stage, staging_cwd
vim.fn.executable = function(name)
    return name == "lazygit" and 1 or executable(name)
end
vim.ui.select = function(items, _, callback)
    choose_stage = function(confirm)
        callback(confirm and items[1] or nil)
    end
end
package.loaded["integrations.lazygit"] = {
    open = function(root)
        staging_cwd = root
    end,
}
staged_diff = ""
quick.commit_message()
assert(vim.wait(1000, function()
    return choose_stage ~= nil
end))
choose_stage(false)
assert(not staging_cwd and not prompt, "cancelled staging launched LazyGit or AI")
choose_stage = nil
quick.commit_message()
assert(vim.wait(1000, function()
    return choose_stage ~= nil
end))
choose_stage(true)
assert(staging_cwd == b and not prompt, "staging must open the source repo without calling AI")
vim.ui.select, vim.fn.executable, package.loaded["integrations.lazygit"] = select, executable, lazygit
staged_diff = "staged diff"
quick.commit_message()
assert(vim.wait(1000, function()
    return accept ~= nil
end))
assert(prompt:find(staged_diff, 1, true), "small staged patch was omitted")
assert(draft_cwd == b, "commit draft did not start from the working-tree root")
accept("message for B")
assert(copied == "message for B", "unmatched message not copied")
assert(vim.api.nvim_buf_get_lines(commit_a, 0, 1, false)[1] == "draft", "another repo's draft changed")
local commit_b = vim.fn.bufadd(b .. "/.git/COMMIT_EDITMSG")
vim.fn.bufload(commit_b)
vim.bo[commit_b].filetype = "NeogitCommitMessage"
vim.api.nvim_win_set_buf(commit_win, commit_b)
vim.bo[commit_b].modifiable = false
accept("copy for B")
assert(copied == "copy for B", "uneditable commit buffer did not copy the message")
assert(vim.api.nvim_buf_get_lines(commit_b, 0, 1, false)[1] == "draft", "uneditable commit draft changed")
vim.bo[commit_b].modifiable = true
accept("copy without replacing draft")
assert(copied == "copy without replacing draft", "existing commit message did not copy the AI draft")
assert(vim.deep_equal(vim.api.nvim_buf_get_lines(commit_b, 0, -1, false), { "draft" }), "existing draft changed")
assert(system({ "git", "config", "core.commentChar", ";" }, { cwd = b }):wait(5000).code == 0)
vim.api.nvim_buf_set_lines(commit_b, 0, -1, false, { "", "; commit instructions" })
accept("message for B")
assert(
    vim.deep_equal(vim.api.nvim_buf_get_lines(commit_b, 0, -1, false), { "message for B", "", "; commit instructions" }),
    "comment-only buffer was skipped or its comments changed"
)
vim.notify = function(message)
    notice = message
end
vim.cmd.lcd({ args = { a } })
local calls_before = diff_calls
notice = nil
quick.commit_message()
assert(diff_calls == calls_before and notice, "mismatched commit buffer read another repo's diff")
vim.notify = notify
vim.cmd.lcd({ args = { b } })
prompt = nil
staged_diff = ("large patch line\n"):rep(2000)
quick.commit_message()
assert(vim.wait(1000, function()
    return prompt ~= nil
end))
assert(prompt:find("file statistics", 1, true), "large staged patch did not use file statistics")
assert(not prompt:find("large patch line", 1, true), "large staged patch leaked into the prompt")
assert(draft_cwd == b, "commit editor did not use its working tree")
vim.api.nvim_buf_set_lines(commit_b, 0, -1, false, { "" })
accept("summary draft")
assert(vim.api.nvim_buf_get_lines(commit_b, 0, 1, false)[1] == "summary draft", "unchanged summary draft was rejected")
vim.system = system
local git_opts = { cwd = b }
assert(system({ "git", "config", "diff.ignoreSubmodules", "all" }, git_opts):wait(5000).code == 0)
local oid = system({ "git", "hash-object", "-w", "--stdin" }, { cwd = b, stdin = "", text = true }):wait(5000)
assert(oid.code == 0, oid.stderr)
local gitlink = "160000," .. vim.trim(oid.stdout) .. ",module"
assert(system({ "git", "update-index", "--add", "--cacheinfo", gitlink }, git_opts):wait(5000).code == 0)
vim.ui.select = function() end
prompt = nil
quick.commit_message()
assert(
    vim.wait(1000, function()
        return prompt and prompt:find("Subproject commit", 1, true)
    end),
    "staged submodule was omitted when diff.ignoreSubmodules was all"
)
assert(not prompt:find("\n:000000", 1, true), "raw Git status leaked into the prompt")
vim.fn.writefile({ "new staged content" }, b .. "/changed.txt")
assert(system({ "git", "add", "changed.txt" }, git_opts):wait(5000).code == 0)
notice = nil
vim.notify = function(message)
    notice = message
end
local before_accept = vim.api.nvim_buf_get_lines(commit_b, 0, -1, false)
copied = nil
accept("stale draft")
assert(not copied and vim.deep_equal(before_accept, vim.api.nvim_buf_get_lines(commit_b, 0, -1, false)))
assert(notice and notice:find("Staged changes changed", 1, true))
local unmerged = ("100644 %s 2\tconflict.txt\n"):format(vim.trim(oid.stdout))
vim.system = function(cmd, opts, callback)
    if cmd[2] == "diff" then
        local index = system({ "git", "update-index", "--index-info" }, { cwd = b, stdin = unmerged }):wait(5000)
        assert(index.code == 0, index.stderr)
    end
    return system(cmd, opts, callback)
end
prompt, notice = nil, nil
quick.commit_message()
vim.wait(1000, function()
    return notice ~= nil or prompt ~= nil
end)
assert(not prompt and notice and notice:find("Resolve and stage", 1, true), "Quick AI accepted an unresolved index")
vim.system = system
vim.fn.writefile({ "resolved content" }, b .. "/conflict.txt")
assert(system({ "git", "add", "conflict.txt" }, git_opts):wait(5000).code == 0)
quick.commit_message()
assert(
    vim.wait(1000, function()
        return prompt and prompt:find("resolved content", 1, true)
    end),
    "Quick AI did not resume after staging the resolution"
)
vim.notify = notify
vim.ui.select = select
vim.system, quick.backend, quick.run = system, backend, run
vim.fn.setreg = setreg
vim.api.nvim_win_close(commit_win, true)
vim.fn.delete(fixture, "rf")
print("PASS commit messages only change the matching repository's buffer")

local status = require("integrations.ai_status")
local function event(name, data)
    vim.api.nvim_exec_autocmds("User", { pattern = "CodeCompanion" .. name, data = data })
end
event("RequestStarted", { id = "a", bufnr = 1 })
event("RequestStarted", { id = "b", bufnr = 2 })
event("ToolApprovalRequested", { bufnr = 1 })
event("ToolApprovalRequested", { bufnr = 2 })
event("ChatStopped", { bufnr = 1 })
assert(status._state.requests == 1 and status._state.approvals == 1, "stop clears another chat")
event("RequestStarted", { id = "a-new", bufnr = 1 })
event("RequestFinished", { id = "a", bufnr = 1 })
event("ToolApprovalFinished", { bufnr = 1 })
assert(status._state.requests == 2 and status._state.approvals == 1, "late event clears another request")
event("RequestFinished", { id = "a-new", bufnr = 1 })
event("RequestFinished", { id = "b", bufnr = 2 })
event("ToolApprovalFinished", { bufnr = 2 })
assert(status._state.requests == 0 and status._state.approvals == 0, "finished requests remain busy")
print("PASS stopping one chat preserves other requests and approvals")

quick_settings.get = get_settings

for _, finish_event in ipairs({ "CLIApprovalFinished", "CLISubmitted", "CLIClosed" }) do
    event("CLIApprovalRequested", { bufnr = 101 })
    event("CLIApprovalRequested", { bufnr = 102 })
    event(finish_event, { bufnr = 101 })
    assert(status._state.cli_waiting, finish_event .. " hides another CLI approval")
    event(finish_event, { bufnr = 999 })
    assert(status._state.cli_waiting, "unrelated CLI clears pending approval")
    event(finish_event, { bufnr = 102 })
    assert(not status._state.cli_waiting, "finished CLI approval remains visible")
end
print("PASS CLI approval state stays isolated across sessions")
