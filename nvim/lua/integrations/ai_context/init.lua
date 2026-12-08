-- Editor context that feeds real test and task output to AI chats and CLI
-- agents: #{tests} (failed neotest results) and #{task} (latest overseer task).
--
-- Both work in the chat buffer and in CLI prompts, which is why they are
-- modules (chat_render + cli_render) rather than plain callbacks: CodeCompanion
-- only sends callback-style context to chats.
local M = {}

M.max_lines = 200

local neotest_client

---neotest consumer: keeps a handle on the client so results can be read later.
---@param client neotest.Client
function M.neotest_consumer(client)
    neotest_client = client
    return {}
end

local function tail(lines, max)
    max = max or M.max_lines
    if #lines <= max then
        return lines
    end
    local out = { string.format("… (%d earlier lines omitted)", #lines - max) }
    vim.list_extend(out, lines, #lines - max + 1, #lines)
    return out
end

local function strip_ansi(line)
    return (line:gsub("\27%[[%d;?]*[%a]", ""):gsub("\r", ""))
end

local function read_file_lines(path)
    if not path or vim.fn.filereadable(path) == 0 then
        return {}
    end
    local ok, lines = pcall(vim.fn.readfile, path)
    if not ok then
        return {}
    end
    return vim.tbl_map(strip_ansi, lines)
end

---Failed tests from the latest neotest runs, with errors and output.
---@return string|nil text, string|nil reason
function M.failed_tests()
    if not neotest_client then
        return nil, "No neotest results yet. Run tests first (Space t…)."
    end
    local ok, neotest = pcall(require, "neotest")
    local adapter_ids = ok and neotest.state and neotest.state.adapter_ids() or {}
    local sections = {}
    local failed, total = 0, 0
    local passed, skipped, pending = 0, 0, 0
    for _, adapter_id in ipairs(adapter_ids) do
        local results = neotest_client:get_results(adapter_id) or {}
        local failing = {}
        for pos_id, result in pairs(results) do
            total = total + 1
            if result.status == "failed" then
                failing[pos_id] = result
            elseif result.status == "passed" then
                passed = passed + 1
            elseif result.status == "skipped" then
                skipped = skipped + 1
            else
                pending = pending + 1
            end
        end
        local ids = vim.tbl_keys(failing)
        table.sort(ids)
        for _, pos_id in ipairs(ids) do
            -- Keep leaf failures only: skip a namespace whose child also failed.
            local has_failing_child = false
            for _, other in ipairs(ids) do
                if
                    other ~= pos_id
                    and (
                        vim.startswith(other, pos_id .. "::")
                        or vim.startswith(other, pos_id .. "/")
                        or vim.startswith(other, pos_id .. "\\")
                    )
                then
                    has_failing_child = true
                    break
                end
            end
            if not has_failing_child then
                local result = failing[pos_id]
                failed = failed + 1
                local lines = { "### " .. vim.fn.fnamemodify(pos_id, ":.") }
                for _, err in ipairs(result.errors or {}) do
                    table.insert(lines, string.format("- line %s: %s", err.line and (err.line + 1) or "?", err.message))
                end
                local output = read_file_lines(result.output)
                if #output > 0 then
                    table.insert(lines, "```")
                    vim.list_extend(lines, tail(output, 60))
                    table.insert(lines, "```")
                elseif result.short then
                    table.insert(lines, "```\n" .. strip_ansi(result.short) .. "\n```")
                end
                table.insert(sections, table.concat(lines, "\n"))
            end
        end
    end
    if total == 0 then
        return nil, "No neotest results yet. Run tests first (Space t…)."
    end
    local summary =
        string.format("Latest neotest results: %d passed, %d skipped, %d pending/other.", passed, skipped, pending)
    if failed == 0 then
        return summary
    end
    return string.format(
        "%d failing test/file result(s) from the latest neotest runs:\n%s\n\n%s",
        failed,
        summary,
        table.concat(sections, "\n\n")
    )
end

---Output of the most recent overseer task.
---@return string|nil text, string|nil reason
function M.latest_task()
    local ok, overseer = pcall(require, "overseer")
    if not ok then
        return nil, "overseer.nvim is not loaded. Run a task first (Space or)."
    end
    local latest, ambiguous
    for _, task in ipairs(overseer.list_tasks({ include_ephemeral = true })) do
        if task.time_start and (not latest or task.time_start > latest.time_start) then
            latest, ambiguous = task, false
        elseif latest and task.time_start == latest.time_start then
            ambiguous = true
        end
    end
    -- Overseer timestamps have one-second precision; do not send an arbitrary task's output.
    if ambiguous then
        return nil, "Multiple tasks started in the same second. Add the intended task's output explicitly."
    end
    if not latest then
        return nil, "No overseer task has run yet (Space or)."
    end
    local bufnr = latest:get_bufnr()
    local lines = bufnr and vim.api.nvim_buf_get_lines(bufnr, 0, -1, false) or {}
    while #lines > 0 and vim.trim(lines[#lines]) == "" do
        table.remove(lines)
    end
    local cmd = type(latest.cmd) == "table" and table.concat(latest.cmd, " ") or tostring(latest.cmd or "")
    return string.format(
        "Overseer task `%s` (status: %s)\nCommand: `%s`\n\n```\n%s\n```",
        latest.name,
        latest.status,
        cmd,
        table.concat(vim.tbl_map(strip_ansi, tail(lines)), "\n")
    )
end

---Build a CodeCompanion editor-context module around a text producer.
---@param producer fun(): string|nil, string|nil
---@param label string Inline label used in CLI prompts
---@param tag string
function M.module(producer, label, tag)
    local Module = {}

    function Module.new(args)
        return setmetatable({
            Chat = args.Chat,
            config = args.config,
            params = args.params,
            target = args.target,
        }, { __index = Module })
    end

    function Module:chat_render()
        local text, reason = producer()
        if not text then
            return vim.notify(reason, vim.log.levels.WARN)
        end
        self.Chat:add_message(
            { role = "user", content = text },
            { _meta = { source = "editor_context", tag = tag }, visible = false }
        )
    end

    function Module:cli_render()
        local text, reason = producer()
        if not text then
            vim.notify(reason, vim.log.levels.WARN)
            return nil
        end
        return { inline = label, block = "- " .. text .. "\n" }
    end

    return Module
end

return M
