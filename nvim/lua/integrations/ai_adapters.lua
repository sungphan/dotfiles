-- HTTP model providers and one picker for every AI backend.
--
-- Keys are never stored in this repository. Each HTTP provider reads its key
-- from the environment variable if set, otherwise from the macOS Keychain:
--
--   security add-generic-password -U -s codecompanion-openrouter -a "$USER" -w
--
-- (`-w` with no value prompts for the key, so it never lands in shell history.)
-- Providers without a key are hidden from the adapter list.
local M = {}

---@type table<string, { env: string, formatted_name: string }>
M.providers = {
    openrouter = { env = "OPENROUTER_API_KEY", formatted_name = "OpenRouter" },
    anthropic = { env = "ANTHROPIC_API_KEY", formatted_name = "Anthropic" },
    openai = { env = "OPENAI_API_KEY", formatted_name = "OpenAI" },
    gemini = { env = "GEMINI_API_KEY", formatted_name = "Gemini" },
}

-- Backends offered by the picker. ACP and CLI names match the config in
-- plugins/ai.lua; `kind` is what the user sees.
M.acp = {
    { name = "codex", label = "Codex" },
    { name = "claude_personal", label = "Claude (personal)" },
    { name = "antigravity", label = "Antigravity" },
    { name = "qwen", label = "Qwen (local, Ollama)" },
}
M.cli = {
    { name = "claude_personal", label = "Claude Code CLI (personal)", cmd = "claude" },
    { name = "claude_code", label = "Claude Code CLI", cmd = "claude" },
    { name = "codex", label = "Codex CLI" },
    { name = "pi", label = "Pi CLI" },
}

function M.keychain_service(name)
    return "codecompanion-" .. name
end

local availability = {}

---True when the provider's key is in the environment or the Keychain.
---Only the item's presence is checked; the secret itself is never read here.
---@param name string
---@return boolean
function M.has_key(name)
    local provider = M.providers[name]
    if not provider then
        return false
    end
    if (vim.env[provider.env] or "") ~= "" then
        return true
    end
    if availability[name] == nil then
        availability[name] = false
        if vim.fn.has("mac") == 1 and vim.fn.executable("security") == 1 then
            local result = vim.system(
                { "security", "find-generic-password", "-s", M.keychain_service(name) },
                { text = true }
            )
                :wait(2000)
            availability[name] = result.code == 0
        end
    end
    return availability[name]
end

---Value for the adapter's `env.api_key`: the variable name when it is set,
---otherwise a `cmd:` that CodeCompanion runs only when a request is made.
---@param name string
---@return string
function M.api_key(name)
    local provider = M.providers[name]
    if (vim.env[provider.env] or "") ~= "" or vim.fn.has("mac") == 0 then
        return provider.env
    end
    return "cmd:security find-generic-password -s " .. M.keychain_service(name) .. " -w"
end

---Adapter factories for `adapters.http`.
---@return table<string, fun(): table>
function M.http_adapters()
    local adapters = {
        copilot = function()
            return require("codecompanion.adapters").extend("copilot", {})
        end,
    }
    for name, provider in pairs(M.providers) do
        adapters[name] = function()
            return require("codecompanion.adapters").extend(name, {
                formatted_name = provider.formatted_name,
                env = { api_key = M.api_key(name) },
            })
        end
    end
    return adapters
end

---HTTP presets to hide in CodeCompanion's adapter list: every preset except
---Copilot and the providers that have a key.
---@return table<string, boolean>
function M.hidden_http()
    local hidden = { duckduckgo = true, jina = true, markitdown = true, tavily = true }
    local ok, config = pcall(require, "codecompanion.config")
    local presets = ok and config.adapters and config.adapters.http or {}
    for name, value in pairs(presets) do
        if type(value) == "string" then
            hidden[name] = true
        end
    end
    hidden.copilot = nil
    for name in pairs(M.providers) do
        hidden[name] = not M.has_key(name) or nil
    end
    return hidden
end

---Every backend with its integration kind, for the picker.
---@return { kind: string, name: string, label: string, available: boolean, note?: string }[]
function M.catalog()
    local items = {}
    for _, item in ipairs(M.acp) do
        table.insert(items, { kind = "ACP", name = item.name, label = item.label, available = true })
    end
    table.insert(items, { kind = "HTTP", name = "copilot", label = "GitHub Copilot", available = true })
    for name, provider in pairs(M.providers) do
        local available = M.has_key(name)
        table.insert(items, {
            kind = "HTTP",
            name = name,
            label = provider.formatted_name,
            available = available,
            note = not available and ("no key: set " .. provider.env .. " or Keychain " .. M.keychain_service(name))
                or nil,
        })
    end
    for _, item in ipairs(M.cli) do
        local cmd = item.cmd or item.name
        table.insert(items, {
            kind = "CLI",
            name = item.name,
            label = item.label,
            available = vim.fn.executable(cmd) == 1,
            note = vim.fn.executable(cmd) == 0 and (cmd .. " is not installed") or nil,
        })
    end
    local order = { ACP = 1, HTTP = 2, CLI = 3 }
    table.sort(items, function(a, b)
        if a.kind ~= b.kind then
            return order[a.kind] < order[b.kind]
        end
        return a.label < b.label
    end)
    return items
end

---Open the chosen backend: a new chat for ACP/HTTP, a terminal for CLI.
---@param item { kind: string, name: string, available: boolean, note?: string }
function M.open(item, root)
    if not item.available then
        vim.notify(item.label .. ": " .. (item.note or "unavailable"), vim.log.levels.WARN)
        return
    end
    if item.kind == "CLI" then
        require("integrations.ai_cli").open(item.name, root)
        return
    end
    local preferences = require("integrations.ai_chat_preferences")
    local chat = require("codecompanion").chat({
        params = { adapter = item.name, model = item.kind == "HTTP" and preferences.model(item.name) or nil },
    })
    if chat then
        preferences.remember(item.name)
    end
end

---Pick an agent or model provider and open it.
function M.pick()
    local root = require("integrations.ai_project").root()
    local items = M.catalog()
    local preferences = require("integrations.ai_chat_preferences")
    for _, item in ipairs(items) do
        if item.kind ~= "CLI" and item.available then
            local detail = preferences.label(item.name)
            if detail ~= "" then
                item.note = detail
            end
        end
    end
    local ok, snacks = pcall(require, "snacks")
    if not (ok and snacks.picker) then
        vim.ui.select(items, {
            prompt = "AI backend",
            format_item = function(item)
                return string.format("[%s] %s%s", item.kind, item.label, item.note and (" · " .. item.note) or "")
            end,
        }, function(item)
            if item then
                M.open(item, root)
            end
        end)
        return
    end

    local kind_hl = { ACP = "DiagnosticInfo", HTTP = "DiagnosticHint", CLI = "DiagnosticWarn" }
    local entries = {}
    for _, item in ipairs(items) do
        table.insert(entries, { text = item.kind .. " " .. item.label .. " " .. item.name, backend = item })
    end
    snacks.picker({
        title = "AI: agent / provider",
        items = entries,
        layout = { preset = "select" },
        format = function(entry)
            local item = entry.backend
            return {
                { string.format("%-5s", item.kind), kind_hl[item.kind] },
                { item.label, item.available and "SnacksPickerLabel" or "Comment" },
                { item.note and ("  " .. item.note) or "", "Comment" },
            }
        end,
        confirm = function(picker, entry)
            picker:close()
            if entry then
                vim.schedule(function()
                    M.open(entry.backend, root)
                end)
            end
        end,
    })
end

---Chat winbar: title on the left; mode, provider/model, context and tools on the right.
---@param metadata table
---@return string
function M.winbar(metadata)
    local title = (metadata.title or "CodeCompanion"):gsub("%%", "%%%%")
    local adapter = metadata.adapter or {}
    local mode = adapter.type == "acp" and "ACP" or (adapter.type == "http" and "HTTP" or "?")
    local name = adapter.name or "?"
    if adapter.model and adapter.model ~= "" then
        name = name .. " · " .. adapter.model
    end
    local extras = {}
    if (metadata.context_items or 0) > 0 then
        table.insert(extras, "󰈙 " .. metadata.context_items)
    end
    if (metadata.tools or 0) > 0 then
        table.insert(extras, " " .. metadata.tools)
    end
    if (metadata.tokens or 0) > 0 then
        table.insert(extras, "󰊄 " .. metadata.tokens)
    end
    return string.format(
        "%%#CodeCompanionChatHeader# %s%%*%%=%%#Special#[%s]%%* %%#Comment#%s%s ",
        title,
        mode,
        name:gsub("%%", "%%%%"),
        #extras > 0 and ("  " .. table.concat(extras, "  ")) or ""
    )
end

return M
