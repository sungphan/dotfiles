local M = {}
local resuming = setmetatable({}, { __mode = "k" })
local listing_cwds = setmetatable({}, { __mode = "k" })
local starting = setmetatable({}, { __mode = "k" })
local managed_exit = { codex = true, claude_code = true, claude_personal = true }

local function draft_lines(chat)
    local input = chat.prompt.input
    if input then
        return vim.api.nvim_buf_get_lines(input.bufnr, input:_get_context_length(), -1, false)
    end
    if next(chat.context_items) then
        chat.prompt:clear_context()
    end
    return vim.api.nvim_buf_get_lines(chat.bufnr, chat.header_line, -1, false)
end

function M.resume(chat)
    local config = require("codecompanion.config").interactions.chat.slash_commands.resume
    local native = require("codecompanion.interactions.chat.slash_commands.builtin.resume")
    local utils = require("codecompanion.utils")
    local conn = chat.acp_connection
    local enabled, reason = native.enabled(chat)
    if not enabled then
        return utils.notify(reason, vim.log.levels.WARN)
    end
    if chat.adapter.name ~= "codex" or not conn then
        return native.new({ Chat = chat, config = config }):execute()
    end
    if resuming[chat] or chat.current_request or chat.cycle > 1 then
        return utils.notify("Resume requires a new, idle chat", vim.log.levels.WARN)
    end

    local async = require("codecompanion.utils.async")
    local cwd = vim.fn.getcwd()
    resuming[chat] = true
    async.sync(function()
        local thread = coroutine.running()
        listing_cwds[thread] = cwd
        local listed = conn:session_list({ max_sessions = (config.opts or {}).max_sessions or 500 })
        listing_cwds[thread] = nil
        if not vim.api.nvim_buf_is_valid(chat.bufnr) or chat.acp_connection ~= conn then
            resuming[chat] = nil
            return
        end
        if not listed or #listed == 0 then
            resuming[chat] = nil
            return utils.notify("No previous sessions found", vim.log.levels.INFO)
        end
        vim.ui.select(listed, {
            prompt = "Resume Session",
            kind = "codecompanion.nvim",
            format_item = function(item)
                local title = item.title or item.sessionId
                return item.updatedAt and (utils.make_relative(item.updatedAt) .. " " .. title) or title
            end,
        }, function(selected)
            if not selected or not vim.api.nvim_buf_is_valid(chat.bufnr) or chat.acp_connection ~= conn then
                resuming[chat] = nil
                return
            end
            if vim.fn.getcwd() ~= cwd then
                resuming[chat] = nil
                return utils.notify("Return to the chat's project before resuming", vim.log.levels.WARN)
            end
            async.sync(function()
                local previous = conn.session_id
                local updates = {}
                local loaded = conn:load_session(selected.sessionId, {
                    on_session_update = function(update, opts)
                        updates[#updates + 1] = { update = update, session_id = opts and opts.session_id }
                    end,
                })
                resuming[chat] = nil
                if not vim.api.nvim_buf_is_valid(chat.bufnr) or chat.acp_connection ~= conn then
                    return
                end
                if not loaded then
                    if conn:is_ready() then
                        conn:use_session(previous)
                    end
                    return utils.notify("Failed to load session", vim.log.levels.ERROR)
                end
                local draft = draft_lines(chat)
                require("codecompanion.interactions.chat.acp.commands").link_buffer_to_session(chat.bufnr, conn.session_id)
                require("codecompanion.interactions.chat.acp.render").restore_session(chat, updates)
                if #draft > 0 then
                    if chat.prompt.input then
                        chat.prompt:add({ content = table.concat(draft, "\n") })
                    else
                        vim.api.nvim_buf_set_lines(chat.bufnr, chat.header_line, -1, false, draft)
                    end
                end
                if selected.title then
                    chat:set_title(selected.title)
                end
                utils.fire("ACPChatRestored", { bufnr = chat.bufnr, id = chat.id, session_id = conn.session_id })
                utils.notify("Resumed session: " .. (selected.title or selected.sessionId), vim.log.levels.INFO)
            end)()
        end)
    end)()
end

function M.setup()
    local connection = require("codecompanion.acp")
    local project = require("integrations.ai_project")
    local methods = require("codecompanion.acp.methods")
    local send_rpc_request = connection.send_rpc_request
    local can_close_session = connection.can_close_session
    local start_agent_process = connection.start_agent_process
    local handle_process_exit = connection.handle_process_exit
    local disconnect = connection.disconnect
    local chat = require("codecompanion.interactions.chat")
    local submit = chat.submit
    local change_adapter = chat.change_adapter

    vim.api.nvim_create_autocmd("VimLeavePre", {
        group = vim.api.nvim_create_augroup("SungpACPStartup", { clear = true }),
        callback = function()
            for conn, process in pairs(starting) do
                if conn._state.handle == process and not process:is_closing() then
                    process:kill("sigkill")
                end
            end
        end,
    })

    chat.submit = function(self, opts)
        if resuming[self] then
            return vim.notify("Wait for the Codex session picker or resume to finish", vim.log.levels.WARN)
        end
        return submit(self, opts)
    end

    chat.change_adapter = function(self, args)
        if resuming[self] then
            vim.notify("Wait for the Codex session picker or resume to finish", vim.log.levels.WARN)
            return false
        end
        return change_adapter(self, args)
    end

    connection.start_agent_process = function(self)
        if managed_exit[self.adapter.name] and self._state.handle then
            return false
        end
        local root = project.chat_root(self.chat)
        local job = self.methods and self.methods.job
        if root and job then
            self.methods.job = function(command, opts, callback)
                return job(command, vim.tbl_extend("force", opts, { cwd = root }), callback)
            end
        end
        local ok, started = pcall(start_agent_process, self)
        if root and job then
            self.methods.job = job
        end
        if not ok then
            error(started, 0)
        end
        if started and managed_exit[self.adapter.name] then
            starting[self] = self._state.handle
        end
        return started
    end

    connection.handle_process_exit = function(self, code, signal)
        starting[self] = nil
        if managed_exit[self.adapter.name] then
            self._state.handle = nil
        end
        return handle_process_exit(self, code, signal)
    end

    connection.disconnect = function(self)
        if managed_exit[self.adapter.name] then
            local process = self._state.handle
            if not process or process:is_closing() then
                return
            end
        end
        return disconnect(self)
    end

    connection.send_rpc_request = function(self, opts)
        local method = opts.method
        if method == methods.SESSION_LIST or method == methods.SESSION_NEW or method == methods.SESSION_LOAD then
            local cwd = project.chat_root(self.chat)
            if not cwd and method == methods.SESSION_LIST then
                cwd = listing_cwds[coroutine.running()]
            end
            if cwd then
                opts = vim.tbl_extend("force", opts, { params = vim.tbl_extend("force", opts.params, { cwd = cwd }) })
            end
        end
        local name = self.adapter.name
        if not managed_exit[name] then
            return send_rpc_request(self, opts)
        end
        local connecting = method == methods.INITIALIZE or method == methods.AUTHENTICATE
        -- A failed resume must reach the existing error handler instead of opening a new session.
        if name == "codex" and method == methods.SESSION_NEW and self._loading_session then
            return nil
        end
        local opening_codex = name == "codex" and (method == methods.SESSION_NEW or method == methods.SESSION_LOAD)
        if not opts.timeout and (connecting or opening_codex) then
            -- CodeCompanion only arms the asynchronous timer for an explicit timeout.
            opts = vim.tbl_extend("keep", opts, { timeout = 60000 })
        end
        local process = self._state.handle
        local response = send_rpc_request(self, opts)
        if method == methods.INITIALIZE and response then
            -- CodeCompanion registers its exit handler after this response.
            starting[self] = nil
        end
        if connecting and not response and process and self._state.handle == process then
            process:kill("sigterm")
            vim.defer_fn(function()
                if self._state.handle == process and not process:is_closing() then
                    process:kill("sigkill")
                end
            end, 2000)
        end
        return response
    end

    connection.can_close_session = function(self)
        -- At editor shutdown CodeCompanion otherwise polls synchronously before sending SIGTERM.
        if type(vim.v.exiting) == "number" and managed_exit[self.adapter.name] then
            return false
        end
        return can_close_session(self)
    end
end

return M
