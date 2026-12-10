local M = {}
local chat_roots = setmetatable({}, { __mode = "k" })

local function bind_chat_root(chat, root)
    local runner = require("codecompanion.interactions.chat.tools.runtime.runner")
    if not runner._sungp_project_guard then
        local orchestrator = require("codecompanion.interactions.chat.tools.orchestrator")
        local check_permissions = orchestrator._check_permissions
        local run_tool = runner.run_tool
        local function wrong_root(tools)
            local expected = chat_roots[tools.chat]
            if expected == false then
                return "The restored chat has no available saved project. Open a new chat from the intended project."
            end
            if expected and M.cwd() ~= expected then
                return "Switch back to the project or run :lcd " .. vim.fn.fnameescape(expected)
            end
        end
        orchestrator._check_permissions = function(self)
            local reason = wrong_root(self.tools)
            if reason then
                return { decision = "deny", reason = reason }
            end
            return check_permissions(self)
        end
        -- Check again after approval, immediately before each tool command.
        runner.run_tool = function(self, cmd, action, args)
            local reason = wrong_root(self.orchestrator.tools)
            if reason then
                return self.orchestrator:error({ action = action, error = reason })
            end
            return run_tool(self, cmd, action, args)
        end
        runner._sungp_project_guard = true
    end
    chat_roots[chat] = root
    if root and chat.ui then
        local function set_cwd(win)
            if win and vim.api.nvim_win_is_valid(win) and vim.fn.getcwd(win) ~= root then
                vim.api.nvim_win_call(win, function()
                    vim.cmd.lcd({ args = { root } })
                end)
            end
        end
        set_cwd(chat.ui.winnr)
        set_cwd(chat.ui.input and chat.ui.input.winnr)
    end
end

function M.root(bufnr)
    local root = require("helper.project").root(bufnr)
    return vim.uv.fs_realpath(root) or root
end

function M.cwd()
    local cwd = vim.fn.getcwd()
    return vim.uv.fs_realpath(cwd) or cwd
end

function M.setup()
    local serializer = require("codecompanion.interactions.chat.sessions.serializer")
    local to_session = serializer.to_session
    serializer.to_session = function(chat, opts)
        local session = to_session(chat, opts)
        if chat_roots[chat] ~= nil then
            session.meta.cwd = chat_roots[chat] or nil
        end
        return session
    end
    vim.api.nvim_create_autocmd("User", {
        group = vim.api.nvim_create_augroup("SungpAIProject", { clear = true }),
        pattern = { "CodeCompanionChatCreated", "CodeCompanionChatSessionRestored" },
        callback = function(event)
            local chat = require("codecompanion.interactions.chat").buf_get_chat(event.data.bufnr)
            if not chat then
                return
            end
            if event.match == "CodeCompanionChatSessionRestored" then
                local saved = require("codecompanion.interactions.chat.sessions.storage").read(event.data.stem)
                local cwd = saved and saved.meta.cwd
                local saved_root = type(cwd) == "string" and vim.uv.fs_realpath(cwd)
                bind_chat_root(chat, saved_root and vim.fn.isdirectory(saved_root) == 1 and saved_root or false)
            else
                bind_chat_root(chat, M.root(chat.buffer_context.bufnr))
            end
        end,
    })
end

return M
