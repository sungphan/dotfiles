local M = {}
local chat_roots = setmetatable({}, { __mode = "k" })

local function set_chat_cwd(chat)
    local root = chat_roots[chat]
    if not root or not chat.ui then
        return
    end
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
    set_chat_cwd(chat)
end

function M.root(bufnr)
    local root = require("helper.project").root(bufnr)
    return vim.uv.fs_realpath(root) or root
end

function M.chat_root(chat)
    return chat_roots[chat]
end

function M.cwd()
    local cwd = vim.fn.getcwd()
    return vim.uv.fs_realpath(cwd) or cwd
end

function M.history()
    local root = M.root()
    local project = require("helper.project")
    local sessions = require("codecompanion.interactions.chat.sessions")
    local items = vim.tbl_filter(function(session)
        local cwd = session.meta.cwd
        local directory = type(cwd) == "string" and vim.uv.fs_realpath(cwd)
        if not directory or vim.fn.isdirectory(directory) ~= 1 then
            return false
        end
        return (project.root_from_directory(directory) or directory) == root
    end, sessions.list())
    if #items == 0 then
        vim.notify("No saved HTTP chats for " .. root .. ". Use /resume in an ACP chat for agent history.")
        return
    end
    local context = require("codecompanion.utils.context").get(vim.api.nvim_get_current_buf())
    vim.ui.select(items, {
        prompt = "Chat history for " .. vim.fs.basename(root),
        format_item = sessions.format,
    }, function(session)
        if session then
            sessions.load(session.stem, { buffer_context = context })
        end
    end)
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
        pattern = { "CodeCompanionChatCreated", "CodeCompanionChatSessionRestored", "CodeCompanionChatOpened" },
        callback = function(event)
            local chat = require("codecompanion.interactions.chat").buf_get_chat(event.data.bufnr)
            if not chat then
                return
            end
            if event.match == "CodeCompanionChatOpened" then
                set_chat_cwd(chat)
            elseif event.match == "CodeCompanionChatSessionRestored" then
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
