-- Statusline component for CodeCompanion: the active chat's agent/model,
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

local adapter_names = {}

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
        state.label = adapter_label(data) or state.label
    end)
end

---@return string
function M.component()
    local parts = {}
    if state.approvals > 0 or state.cli_waiting then
        table.insert(parts, "󰋗 AI cần duyệt")
    end
    if state.requests > 0 then
        local frame = spinner[math.floor(vim.uv.hrtime() / 1e8) % #spinner + 1]
        table.insert(parts, frame .. " " .. (state.label or "AI"))
    elseif state.label and #parts == 0 then
        table.insert(parts, "󰚩 " .. state.label)
    end
    return table.concat(parts, " ")
end

---Only show once CodeCompanion has been used in this session.
---@return boolean
function M.visible()
    return state.label ~= nil or state.requests > 0 or state.approvals > 0 or state.cli_waiting
end

M._state = state

return M
