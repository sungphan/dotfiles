vim.opt.rtp:prepend(vim.fn.getcwd())
local has = vim.fn.has
local key = vim.env.EXA_API_KEY
local function specs(value, windows)
    vim.env.EXA_API_KEY = value
    vim.fn.has = function(name)
        if name == "win32" then
            return windows and 1 or 0
        end
        return has(name)
    end
    package.loaded["plugins.ai"] = nil
    local result = require("plugins.ai")
    vim.fn.has = has
    return result
end
local missing = specs(nil, false)
assert(#missing[1].opts.mcp.opts.default_servers == 0, "Exa started without credentials")
local configured = specs("test-fixture", true)
assert(configured[1].opts.mcp.opts.default_servers[1] == "exa")
assert(configured[1].opts.mcp.servers.exa.cmd[1] == "cmd.exe", "Windows cannot execute npx.cmd directly")
local saved_adapters = package.loaded["codecompanion.adapters"]
package.loaded["codecompanion.adapters"] = {
    extend = function(name, opts)
        assert(name == "gemini_cli")
        return vim.tbl_deep_extend("force", {
            defaults = { auth_method = "oauth-personal" },
            commands = { yolo = { "gemini", "--yolo", "--experimental-acp" } },
        }, opts)
    end,
}
for name, command in pairs({ gemini_cli = { "agy", "acp" }, antigravity = { "agy", "acp" } }) do
    local adapter = configured[1].opts.adapters.acp[name]()
    assert(vim.deep_equal(adapter.commands, { default = command }), "inherited unsafe or obsolete command")
    assert(adapter.defaults.auth_method == "oauth-personal")
    assert(adapter.defaults.mcpServers == "inherit_from_config")
    assert(adapter.name == "antigravity" and adapter.formatted_name == "Antigravity")
end
package.loaded["codecompanion.adapters"] = saved_adapters
assert(configured[1].opts.interactions.chat.adapter == "codex")
print("PASS Gemini and Antigravity commands, authentication and MCP inheritance")
require("config.copilot")
assert(
    #vim.api.nvim_get_autocmds({ group = "SungpCopilot", event = "InsertEnter" }) == 1,
    "Copilot is not deferred to Insert"
)
assert(#vim.lsp.get_clients({ name = "copilot" }) == 0, "Copilot starts before typing")
vim.env.EXA_API_KEY = key
print("PASS optional Exa credentials, Windows launch and deferred Copilot")

local source = vim.api.nvim_create_buf(true, false)
local created, connected, submitted, stopped = 0, false, 0, 0
local share_code = true
local chat_args
local previous_config = package.loaded["codecompanion.config"]
package.loaded["codecompanion.config"] = { can_send_code = function() return share_code end }
local chat = {
    bufnr = source,
    adapter = { type = "acp" },
    acp_connection = {
        is_connected = function()
            return connected
        end,
    },
    submit = function()
        submitted = submitted + 1
    end,
    stop = function()
        stopped = stopped + 1
    end,
}
package.loaded["codecompanion"] = {
    chat = function(opts)
        chat_args = opts
        created = created + 1
        opts.callbacks.on_created(chat)
        return chat
    end,
    last_chat = function()
        return chat
    end,
}
package.loaded["codecompanion.utils.context"] = {
    get = function()
        return { is_visual = true, code = "print(1)", filetype = "lua" }
    end,
}
package.loaded["nui.utils.autocmd"] = { event = { BufLeave = "BufLeave" } }
package.loaded["nui.input"] = function(_, opts)
    return {
        map = function() end,
        on = function() end,
        unmount = function() end,
        mount = function()
            opts.on_submit("explain")
        end,
    }
end
local actions = require("integrations.codecompanion")
actions.ask_selection()
assert(vim.wait(1000, function()
    return created == 1
end))
for _, mapping in ipairs(configured[1].keys) do
    if mapping[1] == "<leader>aS" then
        mapping[2]()
    end
end
connected = true
vim.wait(100)
assert(stopped == 1 and submitted == 0, "stopped chat still submitted when ACP connected")
actions.ask_selection()
assert(vim.wait(1000, function()
    return submitted == 1
end))
assert(created == 2)
share_code = false
actions.ask_selection()
assert(vim.wait(1000, function()
    return submitted == 2
end))
assert(chat_args.user_prompt == "explain" and chat_args.stop_context_insertion)
assert(not chat_args.context.code and not chat_args.context.is_visual)
local selection_actions = actions.prompt_library()
local selection = { mode = "v", is_visual = true, code = "print(1)" }
for _, name in ipairs({
    "Explain selection", "Fix selection", "Generate tests (chat)", "Refactor selection",
    "Document selection", "Selection code workflow",
}) do
    local item = selection_actions[name]
    assert(not item.condition(selection), name .. " is still available in the action palette")
    for _, step in ipairs(item.opts.is_workflow and item.prompts or { item.prompts }) do
        for _, prompt in ipairs(step) do
            if prompt.role == "user" then
                assert(prompt.opts.contains_code, name .. " can bypass the action palette check")
            end
        end
    end
end
actions.run_selection_prompt("explain")
assert(created == 3, "selection shortcut created another chat when code sharing was disabled")
local previous_interactions = package.loaded["codecompanion.interactions"]
local launched = false
local interactions = { start = function() launched = true end }
package.loaded["codecompanion.interactions"] = interactions
actions.setup()
share_code = true
local workflow = selection_actions["Selection code workflow"]
assert(workflow.condition(selection))
assert(not workflow.condition({ mode = "n", is_visual = false, code = "print(1)" }))
share_code = false
interactions.start({ selected = vim.deepcopy(workflow), buffer_context = selection }, "workflow")
assert(not launched, "workflow started after code sharing was disabled")
share_code = true
interactions.start({ selected = workflow, buffer_context = selection }, "workflow")
assert(launched, "workflow was blocked even with sharing enabled")
local before_submit = workflow.opts.callbacks.on_before_submit
assert(before_submit(), "workflow cannot submit while code sharing is enabled")
share_code = false
assert(before_submit() == false, "workflow follow-up can submit after code sharing was disabled")
print("PASS selection workflow checks code sharing between turns")
package.loaded["codecompanion.interactions"] = previous_interactions
package.loaded["codecompanion.config"] = previous_config
print("PASS Stop cancels a queued ACP prompt; a new prompt still submits")

local saved_context = package.loaded["codecompanion.utils.context"]
local buf = vim.api.nvim_get_current_buf()
vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "NEARBY_CODE", "DIAGNOSTIC_LINE" })
local context = { bufnr = buf, start_line = 2, end_line = 2, filetype = "lua", mode = "n" }
package.loaded["codecompanion.utils.context"] = {
    get = function()
        return context
    end,
}
package.loaded["codecompanion.helpers.code"] = {
    get_diagnostics = function(first, last, source)
        assert(first == 2 and last == 2 and source == buf)
        return { { line_number = 2, severity = "ERROR", message = "FIXTURE_ERROR" } }
    end,
}
local plugins = vim.env.SUNGP_TEST_PLUGIN_ROOT or (vim.fn.stdpath("data") .. "/lazy")
vim.opt.rtp:prepend(plugins .. "/codecompanion.nvim")
local validate_actions = require("codecompanion.action_palette").validate
local build_messages = require("codecompanion.adapters.acp.helpers").build_messages
local sent
local prompt = actions.prompt_library()["Explain diagnostics"]
package.loaded["codecompanion.action_palette"] = {
    resolve_from_alias = function(alias)
        assert(alias == "lsp")
        return prompt
    end,
    resolve = function(item, source)
        local message = item.prompts[1]
        assert(message.opts.contains_code and message.condition(source))
        local payload = build_messages({ roles = { user = "user" } }, {
            messages = { { role = message.role, content = message.content(source), _meta = {} } },
        })
        assert(#payload == 1)
        sent = payload[1].text
    end,
}
local explain = assert(vim.iter(configured[1].keys):find(function(mapping)
    return mapping[1] == "<leader>al"
end))
assert(vim.deep_equal(explain.mode, { "n", "v" }))
explain[2]()
assert(not sent, "started an AI request on a line without a diagnostic")
assert(#validate_actions({ prompt }, context) == 0 and not prompt.prompts[1].condition(context))
local namespace = vim.api.nvim_create_namespace("test-ai-code-action")
vim.diagnostic.set(namespace, buf, { { lnum = 1, col = 0, message = "FIXTURE_ERROR" } })
assert(#validate_actions({ prompt }, context) == 1)
explain[2]()
assert(sent:find("Do not edit files or run commands.", 1, true), "ACP dropped the chat-only instruction")
assert(sent:find("DIAGNOSTIC_LINE", 1, true) and sent:find("FIXTURE_ERROR", 1, true))
assert(not sent:find("NEARBY_CODE", 1, true), "included code outside the diagnostic line")
vim.diagnostic.reset(namespace, buf)
context.is_visual, context.code, context.mode = true, "SELECTED_CODE", "v"
assert(#validate_actions({ prompt }, context) == 1)
explain[2]()
assert(sent:find("SELECTED_CODE", 1, true), "ignored selected code")
package.loaded["codecompanion.utils.context"] = saved_context
package.loaded["codecompanion.helpers.code"] = nil
package.loaded["codecompanion.action_palette"] = nil
print("PASS AI Code Action fallback scopes diagnostics and code")

local quick = require("integrations.ai_quick")
local quick_settings = require("integrations.ai_quick_config")
local get_settings = quick_settings.get
quick_settings.get = function() return { kind = "CLI", name = "codex" } end

local stream = { streamed = false }
assert(quick.parse_claude_line('{"type":"system","subtype":"api_retry","attempt":2,"max_retries":10,"error_status":429}', stream) == nil)
assert(stream.status == "retrying (429) 2/10", "retry status is not surfaced")
assert(quick.parse_claude_line('{"type":"stream_event","event":{"delta":{"type":"text_delta","text":"PO"}}}', stream) == "PO")
assert(quick.parse_claude_line('{"type":"result","result":"PONG"}', stream) == nil, "final result duplicated after streaming")
assert(quick.parse_claude_line('{"type":"result","is_error":true,"result":"boom"}', {}):find("boom"))
assert(quick.parse_claude_line("not json", {}) == nil)
vim.g.sungp_ai_quick_model = nil
assert(not vim.tbl_contains(quick.command("claude"), "--model"), "quick CLI forces a model the gateway may reject")
assert(vim.tbl_contains(quick.command("codex"), "read-only"), "codex quick answers must not write files")
print("PASS quick CLI stream parsing, retry status and safe commands")

local ai_skills = require("integrations.ai_skills")
local instruction = ai_skills.instruction({ name = "demo", path = vim.fn.expand("~/.codex/skills/demo/SKILL.md") })
assert(instruction:find("`demo`") and instruction:find("~/.codex/skills/demo/SKILL.md", 1, true))
assert(vim.tbl_contains(ai_skills.dirs(), "~/.codex/skills"), "Codex skills are not discoverable")
assert(ai_skills.dirs()[#ai_skills.dirs()] == ".claude/skills", "project skills must override personal ones")
local added
ai_skills.add_to_chat({
    adapter = { type = "acp" },
    prompt = {
        add = function(_, args)
            added = args.content
        end,
    },
}, { name = "demo", path = "/tmp/demo/SKILL.md" })
assert(added and added:find("demo"), "ACP chats do not receive the skill instruction")
print("PASS skills reach ACP agents through an instruction")

local configured_cli = configured[1].opts.interactions.cli
assert(configured_cli.agents.claude_code.cmd == "claude", "Claude CLI hooks match on cmd = claude")
assert(configured[1].opts.rules.opts.chat.enabled({ adapter = { type = "acp" } }) == false)
assert(configured[1].opts.rules.opts.chat.enabled({ adapter = { type = "http" } }) == true)
print("PASS CLI agents and HTTP-only rules")

local saved_system, saved_backend = vim.system, quick.backend
for _, backend in ipairs({ "claude", "codex" }) do
    quick.backend = function() return backend end
    vim.system = function(_, opts, callback)
        local output = backend == "claude"
            and '{"type":"stream_event","event":{"delta":{"type":"text_delta","text":"Partial answer"}}}\n'
            or "Partial answer"
        opts.stdout(nil, output)
        opts.stderr(nil, "request failed")
        callback({ code = 1, signal = 0 })
        return {}
    end
    local view = quick.run("test", { cwd = vim.fn.getcwd() })
    assert(vim.wait(1000, function()
        local text = table.concat(vim.api.nvim_buf_get_lines(view.buf, 0, -1, false), "\n")
        return text:find("Partial answer", 1, true)
            and text:find("[" .. backend .. " exited 1]", 1, true)
            and text:find("request failed", 1, true)
    end), backend .. " hides errors after partial output")
    vim.api.nvim_win_close(view.win, true)
end
vim.system, quick.backend = saved_system, saved_backend
print("PASS quick CLI failures remain visible after partial output")

local status = require("integrations.ai_status")
local function status_event(pattern, data)
    vim.api.nvim_exec_autocmds("User", { pattern = "CodeCompanion" .. pattern, data = data })
end
status_event("ChatModel", { bufnr = 1, adapter = { name = "codex" }, model = "old" })
status_event("ChatModel", { bufnr = 2, adapter = { name = "claude" }, model = "other" })
status_event("ChatModel", { bufnr = 1, model = "new" })
assert(status._state.label == "codex·new", "model-only event loses its chat's adapter")
status_event("ChatModel", { bufnr = 1, model = "default" })
assert(status._state.label == "codex", "default model retains the old model label")
status_event("ChatCreated", { bufnr = 1 })
assert(status._state.label == "codex", "chat creation clears the model label")
print("PASS model-only events update the correct chat's status label")

-- The agent label only shows while a chat window is open in this tab.
local chat_buf = vim.api.nvim_create_buf(false, true)
vim.bo[chat_buf].filetype = "codecompanion"
status_event("ChatCreated", { bufnr = chat_buf, adapter = { name = "Codex" }, model = "gpt" })
assert(not status.visible() and status.component() == "", "closed chat window still shows its agent")
local editor_win = vim.api.nvim_get_current_win()
vim.cmd("vsplit")
local chat_win = vim.api.nvim_get_current_win()
vim.api.nvim_win_set_buf(chat_win, chat_buf)
vim.api.nvim_set_current_win(editor_win)
assert(status.visible() and status.component():find("Codex·gpt", 1, true), "open chat window hides its agent")
vim.api.nvim_win_close(chat_win, true)
assert(not status.visible(), "hidden chat still shows its agent")
status_event("RequestStarted", { id = "hidden", bufnr = chat_buf })
assert(status.visible() and status.component():find("Codex·gpt", 1, true), "running request in a hidden chat is not shown")
status_event("RequestFinished", { id = "hidden", bufnr = chat_buf })
local claude_buf = vim.api.nvim_create_buf(false, true)
status_event("ChatAdapter", { bufnr = claude_buf, adapter = { name = "Claude" } })
status_event("ChatClosed", { bufnr = claude_buf })
status_event("RequestStarted", { id = "codex", bufnr = chat_buf })
assert(
    status.component():find("Codex·gpt", 1, true) and not status.component():find("Claude", 1, true),
    "spinner names another chat's agent"
)
status_event("RequestFinished", { id = "codex", bufnr = chat_buf })
vim.api.nvim_buf_delete(claude_buf, { force = true })
for _, buf in ipairs({ 1, 2, chat_buf }) do
    status_event("ChatClosed", { bufnr = buf })
end
assert(status._state.label == nil, "closed chats leave a stale agent label")
vim.api.nvim_buf_delete(chat_buf, { force = true })
print("PASS statusline shows the agent only for open chats or running work")

-- HTTP providers, picker catalog and winbar
local ai_adapters = require("integrations.ai_adapters")
local saved_env = vim.env.OPENROUTER_API_KEY
vim.env.OPENROUTER_API_KEY = "test-fixture"
assert(ai_adapters.has_key("openrouter"))
assert(ai_adapters.api_key("openrouter") == "OPENROUTER_API_KEY", "env key must win over Keychain")
vim.env.OPENROUTER_API_KEY = saved_env
local kinds = {}
for _, item in ipairs(ai_adapters.catalog()) do
    kinds[item.kind] = true
    assert(item.available or item.note, "unavailable backend without a reason: " .. item.name)
end
assert(kinds.ACP and kinds.HTTP and kinds.CLI, "picker must list ACP, HTTP and CLI backends")
local bar = ai_adapters.winbar({
    title = "50% done",
    adapter = { name = "Codex", model = "gpt", type = "acp" },
    context_items = 2,
    tools = 0,
    tokens = 0,
})
assert(bar:find("[ACP]", 1, true) and bar:find("Codex · gpt", 1, true) and bar:find("50%% done", 1, true))
assert(configured[1].opts.display.chat.title.position == "winbar")
assert(configured[1].opts.adapters.http.copilot and configured[1].opts.adapters.http.openrouter)
assert(configured[1].opts.mcp.servers.context7, "Context7 MCP server missing")
print("PASS HTTP providers, backend picker catalog and chat winbar")

-- #{tests} and #{task} editor context
local ai_context = require("integrations.ai_context")
local test_root = require("helper.project").root_from_directory(vim.fn.getcwd()) or vim.fn.getcwd()
local test_path = test_root .. "/test_a.py"
local output_file = vim.fn.tempname()
vim.fn.writefile({ "\27[31mAssertionError: 1 != 2\27[0m" }, output_file)
package.loaded["neotest"] = { state = { adapter_ids = function() return { "python" } end } }
ai_context.neotest_consumer({
    get_results = function()
        return {
            [test_path] = { status = "failed" },
            [test_path .. "::TestX"] = { status = "failed" },
            [test_path .. "::TestX::test_one"] = { status = "failed", output = output_file, errors = { { message = "boom", line = 4 } } },
            [test_path .. "::TestX::test_two"] = { status = "passed" },
        }
    end,
})
local text = ai_context.failed_tests(test_root)
assert(text:find("1 failing test", 1, true), text)
assert(text:find("test_one", 1, true) and not text:find("### test_a.py::TestX\n", 1, true), "namespace reported as a leaf")
assert(text:find("line 5: boom", 1, true) and text:find("AssertionError: 1 != 2", 1, true) and not text:find("\27", 1, true))
local Module = require("integrations.ai_context.tests")
local test_buf = vim.api.nvim_create_buf(false, false)
vim.api.nvim_buf_set_name(test_buf, test_path)
local terminal = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_name(terminal, "term://" .. test_root .. "//123:agent")
local rendered = Module.new({ buffer_context = { bufnr = test_buf } }):cli_render({ bufnr = terminal })
vim.api.nvim_buf_delete(terminal, { force = true })
assert(rendered.inline == "the failing tests" and rendered.block:find("test_one", 1, true))
vim.api.nvim_buf_delete(test_buf, { force = true })
package.loaded["neotest"] = nil
print("PASS #{tests} reports leaf failures with errors and clean output")

local prompts = actions.prompt_library()
for _, alias in ipairs({ "spec", "feature", "bug", "refactor", "review", "docs" }) do
    local found
    for _, prompt in pairs(prompts) do
        if prompt.opts and prompt.opts.alias == alias then
            found = prompt
        end
    end
    assert(found, "missing workflow " .. alias)
    assert(found.skills and found.prompts[1].content:find("SKILL.md", 1, true), alias .. " does not load its skill")
end
print("PASS six workflows load their shared skills")

quick_settings.get = get_settings
