vim.opt.rtp:prepend(vim.fn.getcwd())

local fixture = vim.fn.tempname()
vim.env.XDG_STATE_HOME = fixture
local config = {
    adapters = { http = { copilot = true }, acp = { codex = true } },
    interactions = { chat = { adapter = "codex" } },
}
local options
local connection = {
    session_id = "chat",
    get_config_options = function() return options end,
}
local chat = { adapter = { name = "codex" }, acp_connection = connection }
local defaults = {
    apply = function()
        options = {
            { category = "model", currentValue = "model-a" },
            { category = "thought_level", currentValue = "medium" },
        }
    end,
}
package.loaded["codecompanion.config"] = config
package.loaded["codecompanion.interactions.chat"] = { buf_get_chat = function() return chat end }
package.loaded["codecompanion.interactions.chat.acp.defaults"] = defaults

local function publish(model, effort)
    vim.api.nvim_exec_autocmds("User", {
        pattern = "CodeCompanionChatACPConfigChanged",
        data = { bufnr = 1, config_options = {
            model = { current = model },
            thought_level = { current = effort },
        } },
    })
end

local function state()
    return vim.json.decode(table.concat(vim.fn.readfile(vim.fn.stdpath("state") .. "/sungp-ai-chat.json"), "\n"))
end

local ok, err = xpcall(function()
    local module = "integrations.ai_chat_preferences"
    local first = require(module)
    first.setup()
    first.remember("codex", { model = "model-a" })
    publish("agent-default", "low")
    defaults.apply(chat.adapter, connection)
    publish("model-a", "high")
    assert(state().preferences.codex.effort["model-a"] == "high", "first effort change was lost")

    package.loaded[module] = nil
    local second = require(module)
    second.remember("codex", { model = "model-b" })
    second.remember("codex", { effort_model = "model-a", thought_level = "low" })
    second.remember("copilot", { model = "http-model" })
    defaults.apply(chat.adapter, connection)
    publish("model-a", "high")

    local saved = state()
    assert(saved.adapter == "copilot", "effort changed the latest provider")
    assert(saved.preferences.codex.model == "model-b", "effort changed the latest ACP model")
    assert(saved.preferences.codex.effort["model-a"] == "high", "stale cache suppressed the latest effort")

    local state_file = vim.fn.stdpath("state") .. "/sungp-ai-chat.json"
    vim.fn.writefile({ "{invalid" }, state_file)
    local warning
    vim.notify = function(message) warning = message end
    first.remember("copilot", { model = "new-model" })
    assert(vim.fn.readfile(state_file)[1] == "{invalid", "save replaced an unreadable state file")
    assert(warning and warning:find("Cannot read valid preferences", 1, true))
end, debug.traceback)
vim.fn.delete(fixture, "rf")
assert(ok, err)
