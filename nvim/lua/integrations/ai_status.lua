-- Statusline component for CodeCompanion: the agent/model of an open chat,
-- a spinner while a request runs, and a flag when an agent waits for you.
local M = {}

local state = {
    requests = 0,
    approvals = 0,
    cli_waiting = false,
    label = nil,
}

local spinner = { "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏" }

local function redraw()
    vim.schedule(function()
        vim.cmd.redrawstatus()
    end)
end

local function on(pattern, callback)
    vim.api.nvim_create_autocmd("User", {
        group = vim.api.nvim_create_augroup("SungpAiStatus" .. pattern, { clear = true }),
        pattern = pattern,
        callback = function(args)
            callback(type(args.data) == "table" and args.data or {})
            redraw()
        end,
    })
end

local adapter_names, labels = {}, {}

local function adapter_label(data)
    local adapter = data.adapter or {}
    local bufnr = data.bufnr or 0
    adapter_names[bufnr] = adapter.formatted_name or adapter.name or adapter_names[bufnr]
    local name = adapter_names[bufnr]
    if not data.adapter and data.model == nil then
        return nil
    end
    if not name then
        return nil
    end
    local model = data.model or (type(adapter.model) == "table" and adapter.model.name) or adapter.model
    if type(model) == "string" and model ~= "" and model ~= "default" then
        return name .. "·" .. model
    end
    return name
end

local requests, approvals, cli_approvals = {}, {}, {}

on("CodeCompanionRequestStarted", function(data)
    requests[data.id or data.bufnr or 0] = data.bufnr or 0
    state.requests = vim.tbl_count(requests)
end)
on("CodeCompanionRequestFinished", function(data)
    requests[data.id or data.bufnr or 0] = nil
    state.requests = vim.tbl_count(requests)
end)
on("CodeCompanionChatStopped", function(data)
    local bufnr = data.bufnr or 0
    for id, request_bufnr in pairs(requests) do
        if request_bufnr == bufnr then
            requests[id] = nil
        end
    end
    approvals[bufnr] = nil
    state.requests = vim.tbl_count(requests)
    state.approvals = vim.tbl_count(approvals)
end)
on("CodeCompanionToolApprovalRequested", function(data)
    approvals[data.bufnr or 0] = true
    state.approvals = vim.tbl_count(approvals)
end)
on("CodeCompanionToolApprovalFinished", function(data)
    approvals[data.bufnr or 0] = nil
    state.approvals = vim.tbl_count(approvals)
end)
on("CodeCompanionCLIApprovalRequested", function(data)
    cli_approvals[data.bufnr or 0] = true
    state.cli_waiting = true
end)
for _, pattern in ipairs({ "CodeCompanionCLIApprovalFinished", "CodeCompanionCLISubmitted", "CodeCompanionCLIClosed" }) do
    on(pattern, function(data)
        cli_approvals[data.bufnr or 0] = nil
        state.cli_waiting = next(cli_approvals) ~= nil
    end)
end
for _, pattern in ipairs({ "CodeCompanionChatModel", "CodeCompanionChatAdapter", "CodeCompanionChatCreated" }) do
    on(pattern, function(data)
        local label = adapter_label(data)
        if label then
            labels[data.bufnr or 0] = label
        end
        state.label = label or state.label
    end)
end
on("CodeCompanionChatClosed", function(data)
    local bufnr = data.bufnr or 0
    adapter_names[bufnr], labels[bufnr] = nil, nil
    if next(labels) == nil then
        state.label = nil
    end
end)
-- Hiding or showing a chat window changes what the statusline shows.
for _, pattern in ipairs({ "CodeCompanionChatOpened", "CodeCompanionChatHidden" }) do
    on(pattern, function() end)
end

---Label of a chat shown in the current tab, preferring the current window.
---@return string|nil
local function open_chat_label()
    local windows = vim.api.nvim_tabpage_list_wins(0)
    table.insert(windows, 1, vim.api.nvim_get_current_win())
    for _, win in ipairs(windows) do
        local buf = vim.api.nvim_win_get_buf(win)
        if vim.bo[buf].filetype == "codecompanion" then
            return labels[buf] or state.label
        end
    end
end

---@return string
function M.component()
    local parts = {}
    if state.approvals > 0 or state.cli_waiting then
        table.insert(parts, "󰋗 AI cần duyệt")
    end
    if state.requests > 0 then
        local frame = spinner[math.floor(vim.uv.hrtime() / 1e8) % #spinner + 1]
        local _, bufnr = next(requests)
        table.insert(parts, frame .. " " .. (labels[bufnr] or state.label or "AI"))
    elseif #parts == 0 then
        local label = open_chat_label()
        if label then
            table.insert(parts, "󰚩 " .. label)
        end
    end
    return table.concat(parts, " ")
end

---Show while a chat is open in this tab or an agent is working or waiting.
---@return boolean
function M.visible()
    return state.requests > 0 or state.approvals > 0 or state.cli_waiting or open_chat_label() ~= nil
end

M._state = state

return M
