local M = {}
local state_file = vim.fn.stdpath("state") .. "/sungp-ai-chat.json"
local preferences = {}
local selected
local acp_options = setmetatable({}, { __mode = "k" })
local configured_effort = {}

local function apply(config)
    local model = preferences[selected] and preferences[selected].model
    config.interactions.chat.adapter = config.adapters.http[selected] and model
        and { name = selected, model = model } or selected

    for name, saved in pairs(preferences) do
        if config.adapters.acp[name] then
            config.adapters.acp.extend = config.adapters.acp.extend or {}
            local extend = config.adapters.acp.extend
            if configured_effort[name] == nil then
                configured_effort[name] =
                    vim.tbl_get(extend, name, "defaults", "session_config_options", "thought_level") or false
            end
            extend[name] = vim.tbl_deep_extend("force", extend[name] or {}, {
                defaults = { session_config_options = { model = saved.model } },
            })
            extend[name].defaults.session_config_options.thought_level =
                (saved.effort and saved.effort[saved.model]) or configured_effort[name] or nil
        end
    end
end

function M.model(name)
    return preferences[name] and preferences[name].model
end

function M.label(name)
    local saved = preferences[name]
    local model = saved and saved.model
    local effort = model and saved.effort and saved.effort[model]
    local detail = model and (model .. (effort and " · " .. effort or "")) or ""
    if name == selected then
        detail = detail == "" and "default for new chats" or detail .. " · default for new chats"
    end
    return detail
end

local function read_state()
    local stat, err, code = vim.uv.fs_lstat(state_file)
    if not stat then
        if code == "ENOENT" then
            return nil, {}
        end
        return nil, nil, err
    end
    local ok, file = pcall(function()
        return vim.json.decode(table.concat(vim.fn.readfile(state_file), "\n"))
    end)
    if not ok or type(file) ~= "table" or type(file.preferences) ~= "table" then
        return nil, nil, "Cannot read valid preferences from " .. state_file
    end
    local saved = {}
    for name, options in pairs(file.preferences) do
        if type(name) == "string" and type(options) == "table" then
            local model = type(options.model) == "string" and options.model or nil
            local effort = {}
            if type(options.effort) == "table" then
                for key, value in pairs(options.effort) do
                    if type(key) == "string" and type(value) == "string" then
                        effort[key] = value
                    end
                end
            end
            if model and type(options.thought_level) == "string" then
                effort[model] = effort[model] or options.thought_level
            end
            saved[name] = { model = model, effort = effort }
        end
    end
    return file.adapter, saved
end

local function merge_choice(saved, name, options)
    local provider = saved[name] or {}
    saved[name] = provider
    if options then
        provider.model = options.model or provider.model
        if options.effort_model and options.thought_level then
            provider.model = provider.model or options.effort_model
            provider.effort = provider.effort or {}
            provider.effort[options.effort_model] = options.thought_level
        end
    end
end

local function save_choice(name, options)
    vim.fn.mkdir(vim.fs.dirname(state_file), "p")
    local lock_path = state_file .. ".lock"
    -- shortcut: a crash can leave the lock file; add stale-lock recovery if this becomes common.
    local lock, err
    for _ = 1, 20 do
        local code
        lock, err, code = vim.uv.fs_open(lock_path, "wx", 384)
        if lock or code ~= "EEXIST" then
            break
        end
        vim.uv.sleep(10)
    end
    assert(lock, err)
    local temporary = lock_path .. ".tmp"
    local ok, result = pcall(function()
        local choice, latest, read_error = read_state()
        assert(latest, read_error)
        merge_choice(latest, name, options)
        local adapter = (not options or options.model) and name or choice or selected
        local json = vim.json.encode({ adapter = adapter, preferences = latest })
        assert(vim.fn.writefile({ json }, temporary) == 0)
        assert(vim.uv.fs_rename(temporary, state_file))
        return { adapter = adapter, preferences = latest }
    end)
    vim.uv.fs_unlink(temporary)
    vim.uv.fs_close(lock)
    vim.uv.fs_unlink(lock_path)
    if ok then
        return result
    end
    error(result)
end

function M.remember(name, options)
    local config = require("codecompanion.config")
    if not (config.adapters.http[name] or config.adapters.acp[name]) then
        return
    end
    local ok, latest = pcall(save_choice, name, options)
    if ok then
        preferences = latest.preferences
        if config.adapters.http[latest.adapter] or config.adapters.acp[latest.adapter] then
            selected = latest.adapter
        end
    else
        if not options or options.model then
            selected = name
        end
        merge_choice(preferences, name, options)
        vim.notify("Could not save CodeCompanion chat preferences: " .. tostring(latest), vim.log.levels.WARN)
    end
    apply(config)
end

function M.setup()
    local config = require("codecompanion.config")
    local default = config.interactions.chat.adapter
    selected = type(default) == "table" and default.name or default
    local name, saved, err = read_state()
    preferences = saved or {}
    if err then
        vim.notify(err, vim.log.levels.WARN)
    end
    if type(name) == "string" and (config.adapters.http[name] or config.adapters.acp[name]) then
        selected = name
    end
    apply(config)

    local defaults = require("codecompanion.interactions.chat.acp.defaults")
    local apply_defaults = defaults.apply
    defaults.apply = function(adapter, connection)
        apply_defaults(adapter, connection)
        -- CodeCompanion emits its initial metadata before applying these defaults.
        local values = {}
        for _, option in ipairs(connection:get_config_options()) do
            if option.category == "model" or option.category == "thought_level" then
                values[option.category] = option.currentValue
            end
        end
        acp_options[connection] = { session = connection.session_id, values = values }
    end

    local group = vim.api.nvim_create_augroup("SungpAIChatPreferences", { clear = true })
    vim.api.nvim_create_autocmd("User", {
        group = group,
        pattern = { "CodeCompanionChatAdapter", "CodeCompanionChatModel" },
        callback = function(event)
            local data = event.data
            -- Creation and close also emit these events with a chat ID.
            if not data or data.id or not data.adapter then
                return
            end
            if event.match == "CodeCompanionChatAdapter" then
                M.remember(data.adapter.name)
            elseif data.adapter.type == "http" and type(data.model) == "string" then
                M.remember(data.adapter.name, { model = data.model })
            end
        end,
    })
    vim.api.nvim_create_autocmd("User", {
        group = group,
        pattern = "CodeCompanionChatACPConfigChanged",
        callback = function(event)
            local chat = require("codecompanion.interactions.chat").buf_get_chat(event.data.bufnr)
            local connection = chat and chat.acp_connection
            if not connection then
                return
            end
            local options = event.data.config_options
            local current = {
                model = options.model and options.model.current,
                thought_level = options.thought_level and options.thought_level.current,
            }
            local previous = acp_options[connection]
            acp_options[connection] = { session = connection.session_id, values = current }
            if not previous or previous.session ~= connection.session_id then
                return
            end
            local model_changed = current.model and previous.values.model ~= current.model
            local effort_changed = current.model and current.thought_level
                and previous.values.model == current.model
                and previous.values.thought_level ~= current.thought_level
            if model_changed or effort_changed then
                M.remember(chat.adapter.name, {
                    model = model_changed and current.model or nil,
                    effort_model = effort_changed and current.model or nil,
                    thought_level = effort_changed and current.thought_level or nil,
                })
            end
        end,
    })
end

return M
