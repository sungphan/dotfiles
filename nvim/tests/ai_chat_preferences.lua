vim.opt.rtp:prepend(vim.fn.getcwd())

local fixture = vim.fn.tempname()
vim.env.XDG_STATE_HOME = fixture
local config = {
    adapters = { http = { copilot = true }, acp = { codex = true } },
    interactions = { chat = { adapter = "codex" } },
}
local pending = {}
local options = {
    { id = "model", category = "model", currentValue = "model-a" },
    { id = "effort", category = "thought_level", currentValue = "medium" },
    { id = "mode", category = "mode", currentValue = "plan" },
}
local class = {
    get_config_options = function() return options end,
    set_config_option = function(self, id, value)
        if value == "rejected" then return false end
        if self.delayed then
            pending[value] = coroutine.running()
            coroutine.yield()
        end
        for _, option in ipairs(options) do
            if option.id == id then option.currentValue = value end
        end
        if id == "mode" then
            options[1].currentValue = "agent-model"
            options[2].currentValue = "default"
        end
        return true
    end,
}
local connection = setmetatable({ session_id = "chat", adapter = { name = "codex" } }, { __index = class })
local defaults = { apply = function(_, conn)
    conn:set_config_option("model", "agent-default")
    conn:set_config_option("effort", "low")
end }
package.loaded["codecompanion.config"] = config
package.loaded["codecompanion.acp"] = class
package.loaded["codecompanion.interactions.chat.acp.defaults"] = defaults

local function publish()
    vim.api.nvim_exec_autocmds("User", {
        pattern = "CodeCompanionChatACPConfigChanged",
        data = { bufnr = 1, config_options = {
            model = { current = options[1].currentValue },
            thought_level = { current = options[2].currentValue },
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
    assert(connection:set_config_option("model", "model-a"))
    assert(connection:set_config_option("effort", "high"))
    assert(connection:set_config_option("mode", "bypass"))
    publish()
    defaults.apply(connection.adapter, connection)
    publish()
    assert(not connection:set_config_option("model", "rejected"))
    local chosen = state().preferences.codex
    assert(chosen.model == "model-a" and chosen.effort["model-a"] == "high",
        "mode side effects or applied defaults replaced explicit preferences")
    assert(chosen.effort["agent-default"] == nil and chosen.effort["agent-model"] == nil)

    package.loaded[module] = nil
    local second = require(module)
    second.remember("codex", { model = "model-b" })
    second.remember("codex", { effort_model = "model-a", thought_level = "low" })
    second.remember("copilot", { model = "http-model" })
    options[1].currentValue = "model-a"
    assert(connection:set_config_option("effort", "high"))

    local saved = state()
    assert(saved.adapter == "copilot", "effort changed the latest provider")
    assert(saved.preferences.codex.model == "model-b", "effort changed the latest ACP model")
    assert(saved.preferences.codex.effort["model-a"] == "high", "stale cache suppressed the latest effort")

    local other_chat = setmetatable({ session_id = "other", adapter = connection.adapter, delayed = true },
        { __index = class })
    connection.delayed = true
    coroutine.wrap(function() assert(connection:set_config_option("model", "older")) end)()
    coroutine.wrap(function() assert(other_chat:set_config_option("model", "newer")) end)()
    assert(coroutine.resume(pending.newer))
    assert(coroutine.resume(pending.older))
    assert(state().preferences.codex.model == "newer", "older response replaced the newer confirmed choice")
    connection.delayed = false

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
