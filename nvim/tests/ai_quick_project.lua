vim.opt.rtp:prepend(vim.fn.getcwd())
vim.opt.rtp:append(vim.fn.stdpath("data") .. "/lazy/codecompanion.nvim")

local Orchestrator = require("codecompanion.interactions.chat.tools.orchestrator")
local fixture = vim.fn.tempname()
local repo_a, repo_b = fixture .. "/a", fixture .. "/b"
local original_cwd = vim.fn.getcwd()
local chat = {}
local accept
local saved_cwd
package.loaded["codecompanion.interactions.chat.sessions.storage"] = {
    read = function()
        return { meta = { cwd = saved_cwd } }
    end,
}
package.loaded["codecompanion.interactions.chat.helpers.approval_prompt"] = {
    request = function(_, prompt)
        for _, choice in ipairs(prompt.choices) do
            if choice.label == "Accept" then
                accept = choice.callback
            end
        end
    end,
}
package.loaded["codecompanion.interactions.chat"] = {
    buf_get_chat = function()
        return chat
    end,
}
require("integrations.ai_project").setup()

local ok, err = xpcall(function()
    vim.fn.mkdir(repo_a .. "/.git", "p")
    vim.fn.mkdir(repo_b .. "/.git", "p")
    repo_a, repo_b = assert(vim.uv.fs_realpath(repo_a)), assert(vim.uv.fs_realpath(repo_b))
    vim.fn.mkdir(repo_a .. "/src", "p")
    vim.cmd.cd({ args = { repo_a .. "/src" } })
    local alias = fixture .. "/a-link"
    assert(vim.uv.fs_symlink(repo_a, alias))
    vim.cmd.edit({ args = { alias .. "/file.lua" } })
    chat.buffer_context = { bufnr = vim.api.nvim_get_current_buf() }
    chat.bufnr = chat.buffer_context.bufnr
    chat.ui = { winnr = vim.api.nvim_get_current_win() }
    assert(require("integrations.ai_project").root(chat.buffer_context.bufnr) == repo_a)
    vim.api.nvim_exec_autocmds("User", {
        pattern = "CodeCompanionChatCreated",
        data = { bufnr = chat.buffer_context.bufnr },
    })
    assert(vim.fn.getcwd() == repo_a, "chat opened from a subdirectory did not use the project root")

    local blocked
    local orchestrator = Orchestrator.new({ chat = chat, bufnr = vim.api.nvim_get_current_buf() }, 1)
    orchestrator.tool = { name = "run_command", args = {}, opts = {}, function_call = { id = "test" } }
    orchestrator.output = { prompt = function() return "Run the project command?" end }
    orchestrator._write_label_to_chat = function() end
    orchestrator.error = function(_, result)
        blocked = result.error
    end
    local executed = false
    local function command()
        executed = true
    end
    local function request_approval()
        accept = nil
        orchestrator:_prompt_for_approval({ cmd = command })
        assert(accept, "CodeCompanion did not offer an Accept callback")
    end

    request_approval()
    vim.api.nvim_create_autocmd("User", {
        pattern = "CodeCompanionToolStarted",
        once = true,
        callback = function()
            assert(vim.fn.getcwd() == repo_a, "approval did not start in repo A")
            vim.cmd.tabnew()
            vim.cmd.tcd({ args = { repo_b } })
        end,
    })
    accept()
    assert(vim.fn.getcwd() == repo_b, "test did not switch before the runner")
    assert(not executed, "a command approved in repo A ran in repo B")
    assert(blocked and blocked:find(repo_a, 1, true), "missing error pointing back to repo A")

    vim.cmd.tabprevious()
    request_approval()
    accept()
    assert(executed, "the guard also blocked execution in repo A")

    vim.cmd.tabnext()
    vim.cmd.edit({ args = { repo_b .. "/file.lua" } })
    chat.buffer_context = { bufnr = vim.api.nvim_get_current_buf() }
    chat.ui.winnr = vim.api.nvim_get_current_win()
    local function restore(cwd)
        saved_cwd = cwd
        vim.api.nvim_exec_autocmds("User", {
            pattern = "CodeCompanionChatSessionRestored",
            data = { bufnr = chat.buffer_context.bufnr, stem = "fixture" },
        })
    end
    restore(repo_a)
    assert(vim.fn.getcwd() == repo_a, "restoring a chat from repo B did not return it to repo A")
    assert(require("codecompanion.interactions.chat.sessions.serializer").to_session(chat, {}).meta.cwd == repo_a)

    restore(nil)
    executed = false
    request_approval()
    accept()
    assert(not executed and blocked:find("no available saved project", 1, true))
end, debug.traceback)
vim.cmd.cd({ args = { original_cwd } })
vim.fn.delete(fixture, "rf")
assert(ok, err)
