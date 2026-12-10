local M = {}
local state_file = vim.fn.stdpath("state") .. "/sungp-ai-chat.json"
local preferences = {}
local selected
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
    local connection = require("codecompanion.acp")
    local apply_defaults = defaults.apply
    local set_config_option = connection.set_config_option
    local applying_defaults = {}
    local choice_order = 0
    local confirmed_choices = {}
    defaults.apply = function(adapter, conn)
        local thread = coroutine.running() or defaults
        applying_defaults[thread] = true
        local ok, err = pcall(function()
            apply_defaults(adapter, conn)
            local saved = preferences[adapter.name]
            if saved and not saved.model and saved.effort then
                local models = conn:get_models()
                local effort = models and saved.effort[models.currentModelId]
                if effort then
                    apply_defaults({ defaults = { session_config_options = { thought_level = effort } } }, conn)
                end
            end
        end)
        applying_defaults[thread] = nil
        if not ok then
            error(err, 0)
        end
    end
    connection.set_config_option = function(self, id, value)
        -- The native picker and model selector send a request; metadata updates can also come from the agent.
        if applying_defaults[coroutine.running() or defaults] then
            return set_config_option(self, id, value)
        end
        local category, model
        for _, option in ipairs(self:get_config_options()) do
            if option.id == id then
                category = option.category
            end
            if option.category == "model" then
                model = option.currentValue
            end
        end
        local session = self.session_id
        choice_order = choice_order + 1
        local order = choice_order
        local ok = set_config_option(self, id, value)
        if ok and session == self.session_id and (category == "model" or category == "thought_level") then
            local confirmed, current_model
            for _, option in ipairs(self:get_config_options()) do
                if option.id == id then
                    confirmed = option.currentValue
                end
                if option.category == "model" then
                    current_model = option.currentValue
                end
            end
            if confirmed ~= value then
                return ok
            end
            local name = self.adapter.name
            local choices = confirmed_choices[name] or { model = 0, effort = {} }
            confirmed_choices[name] = choices
            if category == "model" then
                if order > choices.model then
                    choices.model = order
                    M.remember(name, { model = value })
                end
            elseif model and model == current_model and order > (choices.effort[model] or 0) then
                choices.effort[model] = order
                M.remember(name, { effort_model = model, thought_level = value })
            end
        end
        return ok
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
end

return M
