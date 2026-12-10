vim.opt.rtp:prepend(vim.fn.getcwd())
vim.opt.rtp:append(vim.fn.stdpath("data") .. "/lazy/codecompanion.nvim")

local async = require("codecompanion.utils.async")
local notified, select, complete_load, deadline_callback, submitted, restored, next_page
local list_cwds = {}
local draft_buf = vim.api.nvim_create_buf(false, true)
local config = { interactions = { chat = { slash_commands = { resume = {} } } } }
local connection_class = {
    start_agent_process = function(self)
        self._state.handle = self.methods and self.methods.job({}, { cwd = vim.fn.getcwd() }) or self.fixture_process
        return true
    end,
    handle_process_exit = function() end,
    can_close_session = function() return true end,
    disconnect = function(self) assert(self._state.handle):kill("sigterm") end,
    send_rpc_request = function(_, opts)
        if opts.method == "session/list" then
            list_cwds[#list_cwds + 1] = opts.params.cwd
        elseif opts.method == "session/new" or opts.method == "session/load" then
            return opts.params.cwd
        end
    end,
}
local chat_class = {
    submit = function() submitted = true end,
    change_adapter = function() return true end,
}
package.loaded["codecompanion.acp"] = connection_class
package.loaded["codecompanion.config"] = config
package.loaded["codecompanion.interactions.chat"] = chat_class
package.loaded["integrations.ai_project"] = { chat_root = function(chat) return chat and chat.root end }
package.loaded["codecompanion.interactions.chat.slash_commands.builtin.resume"] = {
    enabled = function() return true end,
}
package.loaded["codecompanion.utils"] = {
    notify = function(message) notified = message end,
    fire = function(event) restored = event end,
}
package.loaded["codecompanion.interactions.chat.acp.commands"] = { link_buffer_to_session = function() end }
package.loaded["codecompanion.interactions.chat.acp.render"] = { restore_session = function(chat)
    vim.api.nvim_buf_set_lines(draft_buf, 0, -1, false, {})
    if not chat.prompt.input then
        vim.api.nvim_buf_set_lines(chat.bufnr, 0, -1, false, { "## Agent", "Restored turn", "## Me", "" })
        chat.header_line = 3
    end
end }

local acp = require("integrations.ai_acp")
acp.setup()
local old_timer = vim.defer_fn
vim.defer_fn = function(callback)
    deadline_callback = callback
end
local signals = {}
local process = {
    kill = function(_, signal) signals[#signals + 1] = signal end,
    is_closing = function() return false end,
}
local conn = setmetatable({ adapter = { name = "codex" }, _state = { handle = process } }, {
    __index = connection_class,
})
conn:send_rpc_request({ method = "initialize" })
assert(signals[1] == "sigterm" and not conn:start_agent_process())
deadline_callback()
assert(signals[2] == "sigkill")
conn:handle_process_exit(0, 9)
conn:disconnect()
conn.fixture_process = process
assert(conn:start_agent_process())
vim.api.nvim_exec_autocmds("VimLeavePre", { group = "SungpACPStartup" })
assert(signals[3] == "sigkill", "shutdown missed a process still initializing")
conn:send_rpc_request({ method = "initialize" })
conn._state.handle = {}
deadline_callback()
assert(#signals == 4, "cleanup signalled a replacement process")
vim.defer_fn = old_timer

conn.session_id = "previous"
conn.session_list = function(self)
    self:send_rpc_request({ method = "session/list", params = { cwd = vim.fn.getcwd() } })
    if not next_page then
        async.wait(function(callback) next_page = callback end)
    end
    self:send_rpc_request({ method = "session/list", params = { cwd = vim.fn.getcwd(), cursor = "page-2" } })
    return { { sessionId = "selected", title = "Saved" } }
end
conn.is_ready = function() return true end
conn.use_session = function(self, id) self.session_id = id end
conn.load_session = function(self, id)
    assert(coroutine.running(), "resume blocked the main thread")
    local loaded = async.wait(function(callback) complete_load = callback end)
    self.session_id = loaded and id or nil
    return loaded
end
local chat = setmetatable({
    adapter = conn.adapter, acp_connection = conn, bufnr = vim.api.nvim_get_current_buf(), cycle = 1,
    set_title = function() end,
    prompt = {
        input = { bufnr = draft_buf, _get_context_length = function() return 1 end },
        add = function(_, args)
            vim.api.nvim_buf_set_lines(draft_buf, 0, -1, false, vim.split(args.content, "\n", { plain = true }))
        end,
    },
}, { __index = chat_class })
vim.notify = function(message) notified = message end
vim.ui.select = function(items, _, callback) select = function() callback(items[1]) end end
acp.resume(chat)
local cwd = vim.fn.getcwd()
vim.cmd.cd({ args = { vim.fs.dirname(cwd) } })
next_page()
vim.cmd.cd({ args = { cwd } })
assert(list_cwds[1] == cwd and list_cwds[2] == cwd, "history pagination changed repo mid-request")
select()
assert(complete_load and not restored)
chat:submit()
assert(not submitted and not chat:change_adapter({}))
acp.resume(chat)
assert(notified == "Resume requires a new, idle chat")
complete_load(false)
assert(conn.session_id == "previous" and notified == "Failed to load session")
acp.resume(chat)
select()
vim.api.nvim_buf_set_lines(draft_buf, 0, -1, false, { "> context", "  draft", "second line", "" })
complete_load(true)
assert(vim.deep_equal(vim.api.nvim_buf_get_lines(draft_buf, 0, -1, false), { "  draft", "second line", "" }))
chat:submit()
assert(submitted and restored == "ACPChatRestored" and conn.session_id == "selected")
chat.prompt.input = nil
chat.header_line = 2
chat.context_items = {}
local original_draft = { "", "    indented draft", "trailing space ", "", "" }
local chat_lines = { "Earlier content", "## Me" }
vim.api.nvim_buf_set_lines(chat.bufnr, 0, -1, false, vim.list_extend(chat_lines, original_draft))
package.loaded["codecompanion.interactions.chat.parser"] = {
    messages = function() return { content = "indented draft\ntrailing space" } end,
}
acp.resume(chat)
select()
complete_load(true)
assert(vim.deep_equal(vim.api.nvim_buf_get_lines(chat.bufnr, 3, -1, false), original_draft),
    "resume changed the spacing of the inline draft")
local launched_in
local job = function(_, opts) launched_in = opts.cwd; return process end
local agent = setmetatable({
    adapter = { name = "codex" }, chat = { root = cwd }, _state = {}, methods = { job = job },
}, { __index = connection_class })
vim.cmd.cd({ args = { vim.fs.dirname(cwd) } })
assert(agent:start_agent_process() and launched_in == cwd and agent.methods.job == job)
assert(agent:send_rpc_request({ method = "session/new", params = { cwd = vim.fn.getcwd() } }) == cwd)
assert(agent:send_rpc_request({ method = "session/load", params = { cwd = vim.fn.getcwd() } }) == cwd)
vim.cmd.cd({ args = { cwd } })
print("PASS Codex async resume, project scope, failure recovery and timed-out process cleanup")
