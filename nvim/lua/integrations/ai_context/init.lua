-- Editor context that feeds real test and task output to AI chats and CLI
-- agents: #{tests} (failed neotest results) and #{task} (latest overseer task).
-- CLI attachments require an explicit recipient terminal.
local M = {}
local project = require("helper.project")

function M.capture(args)
    local mode = vim.fn.mode()
    local is_visual = mode == "v" or mode == "V" or mode == "\22"
    local context
    local bufnr = vim.api.nvim_get_current_buf()
    if is_visual then
        local first, last = vim.fn.getpos("v"), vim.fn.getpos(".")
        local lines = vim.fn.getregion(first, last, { type = mode })
        local positions = vim.fn.getregionpos(first, last, { type = mode })
        vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "nx", false)
        context = require("codecompanion.utils.context").get(bufnr)
        context.mode, context.is_visual, context.is_normal = mode, true, false
        context.lines, context.code = lines, table.concat(lines, "\n")
        local start, finish = positions[1][1], positions[#positions][2]
        context.start_line, context.start_col = start[2], start[3]
        context.end_line, context.end_col = finish[2], finish[3]
    else
        context = require("codecompanion.utils.context").get(bufnr, args)
    end
    return context
end

function M.without_code(context)
    local sanitized = vim.tbl_extend("force", context, { is_visual = false, is_normal = true, lines = {} })
    sanitized.code = nil
    return sanitized
end

M.max_lines = 200

local neotest_client

local function absolute_path(path)
    if type(path) ~= "string" or path == "" then
        return nil
    end
    path = vim.fs.normalize(path, { expand_env = false })
    if path:sub(1, 1) == "/" or path:match("^%a:/") then
        local resolved = vim.uv.fs_realpath(path)
        local parent = not resolved and vim.uv.fs_realpath(vim.fs.dirname(path))
        return resolved or (parent and vim.fs.joinpath(parent, vim.fs.basename(path))) or path
    end
end

local function in_project(root, path, is_test)
    path = absolute_path(path)
    if not path or not vim.fs.relpath(root, path) then
        return false
    end
    if is_test and path ~= root and vim.fn.isdirectory(path) == 0 then
        path = vim.fs.dirname(path)
    end
    return (project.root_from_directory(path) or path) == root
end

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

local max_bytes = 24 * 1024
local log_bytes = 8192

-- Discard a partial first line rather than exposing a fragment of a credential.
local function read_file_lines(path)
    if not path or vim.fn.filereadable(path) == 0 then
        return {}
    end
    local file = io.open(path, "rb")
    if not file then
        return {}
    end
    local size = file:seek("end") or 0
    local offset = math.max(0, size - log_bytes)
    local text = file:seek("set", offset) and file:read(log_bytes) or ""
    file:close()
    if offset > 0 then
        text = "[earlier output omitted]\n" .. (text:match("^[^\n]*\n(.*)") or "")
    end
    return vim.split(strip_ansi(text), "\n", { plain = true, trimempty = true })
end

-- Block common credential formats. This cannot identify every secret in a log.
local credential_patterns = {
    "://[^%s/]+:[^%s/]+@",
    "bearer%s+%S+",
    "begin [^\n]*private key",
    "gh[pousr]_%w+",
    "github_pat_",
    "sk%-%w%w%w%w%w%w%w%w",
}
for _, key in ipairs({ "token", "password", "passwd", "secret", "api[_%-]?key", "authorization" }) do
    table.insert(credential_patterns, key .. "[%s\"']*[:=]")
    table.insert(credential_patterns, "%-%-" .. key .. "%s+%S")
end

local function safe_output(text)
    local lower = text:lower()
    for _, pattern in ipairs(credential_patterns) do
        if lower:find(pattern) then
            return nil, "Output may contain credentials. Review and redact it before sharing."
        end
    end
    return text
end

---Failed tests from the latest neotest runs, with errors and output.
---@return string|nil text, string|nil reason
function M.failed_tests(root)
    root = absolute_path(root)
    if not root then
        return nil, "Open a project file before adding test results."
    end
    if not neotest_client then
        return nil, "Run tests in this project first (Space n t)."
    end
    local ok, neotest = pcall(require, "neotest")
    local adapter_ids = ok and neotest.state and neotest.state.adapter_ids() or {}
    local sections = {}
    local failed, total, remaining = 0, 0, max_bytes - 512
    local passed, skipped, pending = 0, 0, 0
    local matches = {}
    for _, adapter_id in ipairs(adapter_ids) do
        local results = neotest_client:get_results(adapter_id) or {}
        local failing = {}
        for pos_id, result in pairs(results) do
            local position = neotest_client.get_position
                and neotest_client:get_position(pos_id, { adapter = adapter_id })
            local path = position and position:data().path or pos_id:match("^(.-)::") or pos_id
            if matches[path] == nil then
                matches[path] = in_project(root, path, true)
            end
            if not matches[path] then
                goto continue
            end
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
            ::continue::
        end
        local parents = {}
        for id in pairs(failing) do
            for i in id:gmatch("()[:/\\]") do
                if id:sub(i, i) ~= ":" or id:sub(i, i + 1) == "::" then
                    parents[id:sub(1, i - 1)] = true
                end
            end
        end
        local ids = vim.tbl_keys(failing)
        table.sort(ids)
        for _, id in ipairs(ids) do
            if parents[id] then
                goto next_id
            end
            failed = failed + 1
            if remaining < 128 then
                goto next_id
            end
            local result = failing[id]
            local lines = { "### " .. vim.fn.fnamemodify(id, ":.") }
            local used = #lines[1]
            for _, err in ipairs(result.errors or {}) do
                if used + #err.message > log_bytes then
                    table.insert(lines, "[more errors omitted]")
                    break
                end
                local line = string.format("- line %s: %s", err.line and (err.line + 1) or "?", err.message)
                table.insert(lines, line)
                used = used + #line + 1
            end
            local output = read_file_lines(result.output)
            if #output > 0 then
                table.insert(lines, "```")
                vim.list_extend(lines, tail(output, 60))
                table.insert(lines, "```")
            elseif result.short then
                table.insert(
                    lines,
                    #result.short > log_bytes and "[large output omitted]"
                        or "```\n" .. strip_ansi(result.short) .. "\n```"
                )
            end
            local section = table.concat(lines, "\n")
            if #section + 2 > remaining then
                remaining = 0
                goto next_id
            end
            remaining = remaining - #section - 2
            table.insert(sections, section)
            ::next_id::
        end
    end
    if total == 0 then
        return nil, "No test results for this project. Run tests first (Space n t)."
    end
    local summary =
        string.format("Latest neotest results: %d passed, %d skipped, %d pending/other.", passed, skipped, pending)
    if failed == 0 then
        return summary
    end
    if failed > #sections then
        summary = summary .. string.format(" %d failures omitted.", failed - #sections)
    end
    return safe_output(
        string.format("%d failing test/file result(s):\n%s\n\n%s", failed, summary, table.concat(sections, "\n\n"))
    )
end

---Output of the most recent overseer task.
---@return string|nil text, string|nil reason
function M.latest_task(root)
    root = absolute_path(root)
    if not root then
        return nil, "Open a project file before adding task output."
    end
    local ok, overseer = pcall(require, "overseer")
    if not ok then
        return nil, "overseer.nvim is not loaded. Run a task first (Space or)."
    end
    local latest, ambiguous
    for _, task in ipairs(overseer.list_tasks({ include_ephemeral = true })) do
        if task.time_start and in_project(root, task.cwd) then
            if not latest or task.time_start > latest.time_start then
                latest, ambiguous = task, false
            elseif task.time_start == latest.time_start then
                ambiguous = true
            end
        end
    end
    -- Overseer timestamps have one-second precision; do not send an arbitrary task's output.
    if ambiguous then
        return nil, "Multiple tasks started in the same second. Add the intended task's output explicitly."
    end
    if not latest then
        return nil, "No Overseer task has run in this project (Space or)."
    end
    local bufnr = latest:get_bufnr()
    if not bufnr or not vim.api.nvim_buf_is_loaded(bufnr) then
        return nil, "Task output is unavailable."
    end
    local count = vim.api.nvim_buf_line_count(bufnr)
    local first = math.max(0, count - M.max_lines)
    local bytes = vim.api.nvim_buf_get_offset(bufnr, count)
    while first < count and bytes - vim.api.nvim_buf_get_offset(bufnr, first) > max_bytes - 256 do
        first = first + 1
    end
    if first == count then
        return nil, "Last task line is too large. Select a smaller excerpt."
    end
    local lines = vim.api.nvim_buf_get_lines(bufnr, first, count, false)
    while #lines > 0 and vim.trim(lines[#lines]) == "" do
        table.remove(lines)
    end
    -- Task names can repeat the entire command, including its arguments.
    return safe_output(
        string.format(
            "Latest task (%s)\n%s```\n%s\n```",
            latest.status,
            first > 0 and "[earlier output omitted]\n" or "",
            table.concat(vim.tbl_map(strip_ansi, lines), "\n")
        )
    )
end

function M.terminal_in_project(root, bufnr)
    root = absolute_path(root)
    return root ~= nil and project.terminal_root(bufnr) == root
end

function M.verify_cli_project(root, session)
    if M.terminal_in_project(root, session and session.bufnr) then
        return true
    end
    vim.notify("Open a CLI agent in this project before sending its output.", vim.log.levels.WARN)
    return false
end

---Build a CodeCompanion editor-context module around a text producer.
---@param producer fun(root: string|nil): string|nil, string|nil
---@param label string Inline label used in CLI prompts
---@param tag string
function M.module(producer, label, tag)
    local Module = {}

    function Module.new(args)
        local bufnr = args.buffer_context and args.buffer_context.bufnr
        local root = bufnr and vim.api.nvim_buf_is_valid(bufnr) and project.root(bufnr) or nil
        return setmetatable({
            Chat = args.Chat,
            root = root,
        }, { __index = Module })
    end

    function Module:chat_render()
        local text, reason = producer(self.root)
        if not text then
            return vim.notify(reason, vim.log.levels.WARN)
        end
        self.Chat:add_message(
            { role = "user", content = text },
            { _meta = { source = "editor_context", tag = tag }, visible = false }
        )
    end

    function Module:cli_render(session)
        -- CodeCompanion's generic CLI context expansion does not pass the recipient.
        if not session then
            vim.notify("Use Space aX or Space aO to send output to a verified CLI agent.", vim.log.levels.WARN)
            return nil
        end
        if not M.verify_cli_project(self.root, session) then
            return nil
        end
        local text, reason = producer(absolute_path(self.root))
        if not text then
            vim.notify(reason, vim.log.levels.WARN)
            return nil
        end
        return { inline = label, block = "- " .. text .. "\n" }
    end

    return Module
end

return M
