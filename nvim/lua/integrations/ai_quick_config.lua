-- Save routing choices only; credentials stay in CodeCompanion/CLI configuration.
local M = {}
M.state_file = vim.fs.joinpath(vim.fn.stdpath("state"), "sungp-ai-quick.json")
local cli_names = { claude_personal = true, claude_code = true, codex = true }

local function valid(choice)
    return type(choice) == "table"
        and type(choice.name) == "string"
        and (choice.kind == "HTTP" or (choice.kind == "CLI" and cli_names[choice.name]))
        and (choice.model == nil or (type(choice.model) == "string" and choice.model ~= ""))
end

function M.get()
    if vim.fn.filereadable(M.state_file) == 1 then
        local ok, choice = pcall(function()
            return vim.json.decode(table.concat(vim.fn.readfile(M.state_file), "\n"))
        end)
        if ok and valid(choice) then
            return { kind = choice.kind, name = choice.name, model = choice.model }
        end
        vim.notify("Invalid Quick AI settings; select a provider again", vim.log.levels.WARN)
        return nil
    end
    local name = vim.g.sungp_ai_quick_cli
    if name then
        local choice =
            { kind = "CLI", name = name == "claude" and "claude_code" or name, model = vim.g.sungp_ai_quick_model }
        if valid(choice) then
            return choice
        end
        vim.notify("Unsupported Quick AI CLI; select a provider again", vim.log.levels.WARN)
    end
end

function M.save(choice)
    assert(valid(choice), "Unsupported Quick AI provider or model")
    local temporary
    local ok, err = pcall(function()
        vim.fn.mkdir(vim.fs.dirname(M.state_file), "p")
        local fd, path = vim.uv.fs_mkstemp(M.state_file .. ".XXXXXX")
        assert(fd, path)
        temporary = path
        assert(vim.uv.fs_close(fd))
        assert(
            vim.fn.writefile(
                { vim.json.encode({ kind = choice.kind, name = choice.name, model = choice.model }) },
                temporary
            ) == 0
        )
        assert(vim.uv.fs_rename(temporary, M.state_file))
    end)
    if not ok then
        if temporary then
            vim.uv.fs_unlink(temporary)
        end
        vim.notify("Could not save Quick AI settings: " .. tostring(err), vim.log.levels.ERROR)
        return false
    end
    return true
end

function M.label(choice)
    local labels = { claude_personal = "Claude Personal", claude_code = "Claude (default profile)", codex = "Codex" }
    return (labels[choice.name] or choice.name) .. " · " .. (choice.model or "CLI/provider default")
end

function M.from_chat(chat)
    local adapter = chat and chat.adapter
    if not adapter then
        return nil, "Open a CodeCompanion chat and run this action there"
    end
    if adapter.type == "http" then
        return {
            kind = "HTTP",
            name = adapter.name,
            model = require("codecompanion.adapters.utils").resolve_model(adapter),
        }
    end
    if not cli_names[adapter.name] then
        return nil, "Quick AI does not support this agent: " .. tostring(adapter.name)
    end
    local models = chat.acp_connection and chat.acp_connection:get_models()
    if not (models and models.currentModelId) then
        return nil, "Wait for the agent to connect and advertise its model"
    end
    return { kind = "CLI", name = adapter.name, model = models.currentModelId }
end

local function choose_model(choice, chat, callback)
    local models = {}
    if choice.kind == "HTTP" then
        local adapter = require("codecompanion.adapters").resolve(choice.name)
        if not adapter or adapter.type ~= "http" then
            vim.notify("HTTP adapter unavailable: " .. choice.name, vim.log.levels.ERROR)
            return
        end
        for _, model in ipairs(require("codecompanion.adapters.ui").list_http_models(adapter) or {}) do
            table.insert(models, { model = type(model) == "table" and model.id or model })
        end
    elseif chat and chat.adapter.name == choice.name and chat.acp_connection then
        local available = chat.acp_connection:get_models()
        for _, model in ipairs(available and available.availableModels or {}) do
            table.insert(models, { model = model.modelId })
        end
    end
    table.insert(models, 1, { label = "CLI/provider default" })
    table.insert(models, { label = "Enter model ID…", custom = true })
    local function finish(model)
        choice.model = model
        if M.save(choice) then
            vim.notify("Quick AI: " .. M.label(choice))
            if callback then
                callback(choice)
            end
        end
    end
    vim.ui.select(models, {
        prompt = "Quick AI model",
        format_item = function(item)
            return item.label or item.model
        end,
    }, function(item)
        if not item then
            return
        end
        if item.custom then
            vim.ui.input({ prompt = "Model ID: " }, function(model)
                if model and vim.trim(model) ~= "" then
                    finish(vim.trim(model))
                end
            end)
        else
            finish(item.model)
        end
    end)
end

function M.pick(callback)
    -- Capture this chat before a picker changes the current buffer; never use last_chat().
    local chat = require("codecompanion.interactions.chat").buf_get_chat(0)
    local items = { { label = "Use this chat's provider/profile/model", chat = true } }
    for _, item in ipairs(require("integrations.ai_adapters").catalog()) do
        if item.available and (item.kind == "HTTP" or (item.kind == "CLI" and cli_names[item.name])) then
            table.insert(items, item)
        end
    end
    vim.ui.select(items, {
        prompt = "Quick AI provider (saved for a/ and aG)",
        format_item = function(item)
            return item.label
        end,
    }, function(item)
        if not item then
            return
        end
        if item.chat then
            local choice, err = M.from_chat(chat)
            if not choice then
                vim.notify(err, vim.log.levels.WARN)
            elseif M.save(choice) then
                vim.notify("Quick AI: " .. M.label(choice))
                if callback then
                    callback(choice)
                end
            end
        else
            local ok, err = pcall(choose_model, { kind = item.kind, name = item.name }, chat, callback)
            if not ok then
                vim.notify("Could not load Quick AI models: " .. tostring(err), vim.log.levels.ERROR)
            end
        end
    end)
end

return M
