-- Quick agent prompts use a saved provider/profile/model; commit drafts stay one-shot.
local M = {}
local cli_sessions = setmetatable({}, { __mode = "v" })
local project = require("integrations.ai_project")

function M.backend(choice)
    choice = choice or require("integrations.ai_quick_config").get()
    if not choice or choice.kind ~= "CLI" then
        return nil
    end
    local name = choice.name == "codex" and "codex" or "claude"
    return vim.fn.executable(name) == 1 and name or nil
end

---Build the headless command for a backend. The prompt always goes on stdin,
---so large diffs never hit argv limits.
---@param backend string
---@return string[]
function M.command(backend, choice)
    local model = vim.g.sungp_ai_quick_model
    if choice then
        model = choice.model
    end
    if backend == "claude" then
        local cmd = { "claude" }
        if choice and choice.name == "claude_personal" then
            local agent = require("codecompanion.config").interactions.cli.agents.claude_personal
            assert(agent and vim.fn.has("win32") == 0, "Claude Personal launcher unavailable on this platform")
            cmd = vim.list_extend({ agent.cmd }, vim.deepcopy(agent.args or {}))
        end
        table.insert(cmd, "-p")
        -- Unset by default: some gateways reject aliases such as "haiku".
        if type(model) == "string" and model ~= "" then
            vim.list_extend(cmd, { "--model", model })
        end
        return vim.list_extend(cmd, {
            "--output-format",
            "stream-json",
            "--include-partial-messages",
            "--verbose",
            -- Text-only answers: no tools, no MCP start-up, no saved session.
            "--tools",
            "",
            "--strict-mcp-config",
            "--no-session-persistence",
        })
    end
    local cmd = { "codex", "exec", "--ephemeral", "--skip-git-repo-check", "--sandbox", "read-only" }
    if type(model) == "string" and model ~= "" then
        vim.list_extend(cmd, { "--model", model })
    end
    table.insert(cmd, "-")
    return cmd
end

---Turn one line of Claude's stream-json output into text to append.
---@param line string
---@param state { streamed: boolean }
---@return string|nil
function M.parse_claude_line(line, state)
    if line == "" then
        return nil
    end
    local ok, event = pcall(vim.json.decode, line)
    if not ok or type(event) ~= "table" then
        return nil
    end

    if event.type == "stream_event" and type(event.event) == "table" then
        local delta = event.event.delta
        if type(delta) == "table" and delta.type == "text_delta" and type(delta.text) == "string" then
            state.streamed = true
            return delta.text
        end
    elseif event.type == "system" and event.subtype == "api_retry" then
        state.status = string.format(
            "retrying (%s) %s/%s",
            tostring(event.error_status or event.error or "?"),
            tostring(event.attempt or "?"),
            tostring(event.max_retries or "?")
        )
    elseif event.type == "result" then
        if event.is_error then
            state.failed = true
            return "\n\n[error] " .. tostring(event.result or event.subtype or "request failed")
        end
        -- Only fall back to the final result when nothing streamed.
        if not state.streamed and type(event.result) == "string" then
            return event.result
        end
    end
    return nil
end

local function open_float(title, origin_win, origin_buf)
    local buf = vim.api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = "wipe"
    vim.bo[buf].filetype = "markdown"
    local width = math.min(100, math.max(50, math.floor(vim.o.columns * 0.6)))
    local height = math.min(30, math.max(8, math.floor(vim.o.lines * 0.5)))
    local win = vim.api.nvim_open_win(buf, true, {
        relative = "editor",
        row = math.floor((vim.o.lines - height) / 2) - 1,
        col = math.floor((vim.o.columns - width) / 2),
        width = width,
        height = height,
        style = "minimal",
        border = "rounded",
        title = " " .. title .. " ",
        title_pos = "center",
        footer = " waiting · q cancel ",
        footer_pos = "center",
    })
    vim.wo[win].wrap = true
    vim.wo[win].linebreak = true
    vim.wo[win].winhighlight = "Normal:Normal,FloatBorder:WinSeparator"
    return { buf = buf, win = win, origin = origin_win, origin_buf = origin_buf }
end

local function text_of(view)
    if not vim.api.nvim_buf_is_valid(view.buf) then
        return ""
    end
    return vim.trim(table.concat(vim.api.nvim_buf_get_lines(view.buf, 0, -1, false), "\n"))
end

local function close(view)
    if vim.api.nvim_win_is_valid(view.win) then
        vim.api.nvim_win_close(view.win, true)
    end
end

local function map_keys(view, job, on_accept)
    local opts = { buffer = view.buf, nowait = true, silent = true }
    vim.api.nvim_create_autocmd("BufWipeout", {
        buffer = view.buf,
        once = true,
        callback = function()
            if view.done or not job then
                return
            end
            if job.cancel then
                job:cancel()
            elseif not job:is_closing() then
                job:kill(15)
            end
        end,
    })
    local function quit()
        close(view)
    end
    vim.keymap.set("n", "q", quit, opts)
    vim.keymap.set("n", "<Esc>", quit, opts)
    vim.keymap.set("n", "y", function()
        vim.fn.setreg("+", text_of(view))
        vim.notify("AI answer copied", vim.log.levels.INFO)
    end, opts)
    vim.keymap.set("n", "<CR>", function()
        if not view.ready then
            vim.notify("No completed successful answer yet", vim.log.levels.INFO)
            return
        end
        local text = text_of(view)
        close(view)
        if on_accept then
            on_accept(text)
        elseif
            vim.api.nvim_win_is_valid(view.origin)
            and vim.api.nvim_win_get_buf(view.origin) == view.origin_buf
            and vim.bo[view.origin_buf].modifiable
        then
            vim.api.nvim_set_current_win(view.origin)
            vim.api.nvim_put(vim.split(text, "\n", { plain = true }), "l", true, true)
        else
            vim.fn.setreg("+", text)
            vim.notify("Source buffer unavailable for editing; AI answer copied", vim.log.levels.INFO)
        end
    end, opts)
end

local function append(view, chunk)
    if chunk == "" or not vim.api.nvim_buf_is_valid(view.buf) then
        return
    end
    if vim.api.nvim_buf_line_count(view.buf) == 1 and view.buf_empty ~= false then
        chunk = chunk:gsub("^%s+", "")
        if chunk == "" then
            return
        end
        view.buf_empty = false
    end
    local last = vim.api.nvim_buf_line_count(view.buf)
    local tail = vim.api.nvim_buf_get_lines(view.buf, last - 1, last, false)[1] or ""
    local pieces = vim.split(tail .. chunk, "\n", { plain = true })
    vim.api.nvim_buf_set_lines(view.buf, last - 1, last, false, pieces)
    if vim.api.nvim_win_is_valid(view.win) and vim.api.nvim_get_current_win() == view.win then
        vim.api.nvim_win_set_cursor(view.win, { vim.api.nvim_buf_line_count(view.buf), 0 })
    end
end

local function finish(view, success)
    view.done = true
    view.ready = success and text_of(view) ~= ""
    if vim.api.nvim_win_is_valid(view.win) then
        vim.api.nvim_win_set_config(view.win, {
            footer = view.ready and (view.ready_footer or " q close · y yank · <CR> insert ")
                or " no answer to accept · q close ",
            footer_pos = "center",
        })
    end
end

---Run a one-shot answer prompt and stream it into a float.
---@param prompt string
---@param opts? { title?: string, cwd?: string, requires_code?: boolean, on_accept?: fun(text: string), ready_footer?: string }
function M.run(prompt, opts)
    opts = opts or {}
    local settings = require("integrations.ai_quick_config")
    local choice = opts.config or settings.get()
    local cwd = opts.cwd or project.root()
    local origin = opts.origin or vim.api.nvim_get_current_win()
    local origin_buf = opts.origin_buf or vim.api.nvim_get_current_buf()
    if not choice then
        opts.cwd, opts.origin, opts.origin_buf = cwd, origin, origin_buf
        settings.pick(function(selected)
            opts.config = selected
            M.run(prompt, opts)
        end)
        return
    end
    if opts.requires_code and not require("codecompanion.config").can_send_code() then
        vim.notify("Commit drafting needs code sharing to send the staged changes", vim.log.levels.WARN)
        return
    end
    local backend = choice.kind == "CLI" and M.backend(choice) or nil
    if choice.kind == "CLI" and not backend then
        vim.notify("Selected Quick AI CLI is not installed: " .. choice.name, vim.log.levels.ERROR)
        return
    end
    local view = open_float((opts.title or "AI") .. " · " .. settings.label(choice), origin, origin_buf)
    view.ready_footer = opts.ready_footer
    vim.api.nvim_buf_set_lines(view.buf, 0, -1, false, { "" })
    if choice.kind == "HTTP" then
        local ok, handle = pcall(function()
            local adapter = require("codecompanion.adapters").resolve({ name = choice.name, model = choice.model })
            assert(adapter and adapter.type == "http", "Selected HTTP adapter unavailable")
            local background = require("codecompanion.interactions.background").new({ adapter = adapter })
            return background:ask({ { role = "user", content = prompt } }, {
                silent = true,
                on_done = function(result)
                    vim.schedule(function()
                        local content = result and result.output and result.output.content
                        append(view, type(content) == "string" and content or "[error] Provider returned no text")
                        finish(view, type(content) == "string")
                    end)
                end,
                on_error = function(err)
                    vim.schedule(function()
                        append(view, "\n\n[error] " .. tostring(err.message or err))
                        finish(view, false)
                    end)
                end,
            })
        end)
        if not ok then
            close(view)
            vim.notify("Quick AI: " .. tostring(handle), vim.log.levels.ERROR)
            return
        end
        map_keys(view, handle, opts.on_accept)
        return view, handle
    end

    local state = { streamed = false }
    local pending = ""
    local function on_stdout(_, data)
        if not data then
            return
        end
        vim.schedule(function()
            if backend ~= "claude" then
                append(view, data)
                return
            end
            pending = pending .. data
            while true do
                local newline = pending:find("\n", 1, true)
                if not newline then
                    break
                end
                local status = state.status
                local text = M.parse_claude_line(pending:sub(1, newline - 1), state)
                pending = pending:sub(newline + 1)
                if state.status ~= status and vim.api.nvim_win_is_valid(view.win) then
                    vim.api.nvim_win_set_config(view.win, {
                        footer = " " .. state.status .. " · q close ",
                        footer_pos = "center",
                    })
                end
                if text then
                    append(view, text)
                end
            end
        end)
    end

    local stderr = {}
    local built, command = pcall(M.command, backend, choice)
    if not built then
        close(view)
        vim.notify(tostring(command), vim.log.levels.ERROR)
        return
    end
    local ok, job = pcall(vim.system, command, {
        cwd = cwd,
        stdin = prompt,
        text = true,
        stdout = on_stdout,
        stderr = function(_, data)
            if data then
                table.insert(stderr, data)
            end
        end,
        env = { NODE_NO_WARNINGS = "1" },
    }, function(result)
        vim.schedule(function()
            if pending ~= "" and backend == "claude" then
                local text = M.parse_claude_line(pending, state)
                if text then
                    append(view, text)
                end
            end
            if result.code ~= 0 and result.signal ~= 15 then
                append(view, "\n\n[" .. backend .. " exited " .. result.code .. "]\n" .. table.concat(stderr))
            end
            finish(view, result.code == 0 and result.signal == 0 and not state.failed)
        end)
    end)

    if not ok then
        close(view)
        vim.notify("Could not start " .. backend .. ": " .. tostring(job), vim.log.levels.ERROR)
        return
    end
    map_keys(view, job, opts.on_accept)
    return view, job
end

---Send a question or task to the saved agent; in visual mode, include the selection.
function M.ask()
    local root = project.root()
    local context = require("integrations.ai_context").capture()
    local file = context.path ~= "" and context.path or "the current buffer"

    vim.ui.input({ prompt = "AI request (question or task): " }, function(question)
        if not question or vim.trim(question) == "" then
            return
        end
        local settings = require("integrations.ai_quick_config")
        local function start_agent(choice)
            local share_code = require("codecompanion.config").can_send_code()
            if not share_code then
                context = require("integrations.ai_context").without_code(context)
            end
            local prompt = share_code and string.format(
                "Project root: `%s`. In `%s` near line %d, handle this request. If it is a question, answer it; if it asks for a change, make the change in the project and summarize what you did.\n\n%s",
                root,
                file,
                context.start_line,
                question
            ) or question

            if choice.kind == "CLI" and not M.backend(choice) then
                vim.notify("Selected Quick AI CLI is not installed: " .. choice.name, vim.log.levels.ERROR)
                return
            end

            if project.cwd() ~= root then
                vim.cmd.tabnew()
                vim.cmd.tcd({ args = { root } })
            end
            context.relative_path = vim.fs.relpath(root, context.path) or context.path

            if choice.kind == "HTTP" then
                require("codecompanion").chat({
                    params = { adapter = choice.name, model = choice.model },
                    context = context,
                    stop_context_insertion = not share_code,
                    user_prompt = prompt,
                    auto_submit = true,
                })
                return
            end

            local cli = require("codecompanion.interactions.cli")
            local resolved = share_code and cli.resolve_editor_context(prompt .. "\n\n#{this}", context) or prompt
            -- The terminal can change models without reporting its selection to Neovim.
            local key = not choice.model and vim.json.encode({ root, choice.name })
            local session = key and cli_sessions[key]
            if not require("integrations.ai_context").terminal_in_project(root, session and session.bufnr) then
                local agent = require("codecompanion.config").interactions.cli.agents[choice.name]
                if not agent then
                    vim.notify("Selected Quick AI CLI is not configured: " .. choice.name, vim.log.levels.ERROR)
                    return
                end
                local args = agent.args
                if choice.model then
                    agent.args = vim.list_extend(vim.deepcopy(args or {}), { "--model", choice.model })
                end
                local ok, instance = pcall(cli.create, { agent = choice.name })
                agent.args = args
                if not ok then
                    vim.notify("Could not start the Quick AI CLI: " .. tostring(instance), vim.log.levels.ERROR)
                    return
                end
                session = instance
                if key then
                    cli_sessions[key] = session
                end
            end
            if not session then
                vim.notify("Could not start the Quick AI CLI", vim.log.levels.ERROR)
                return
            end
            session.ui:open()
            session:send(resolved, { submit = true })
            session:focus()
        end

        local choice = settings.get()
        if choice then
            start_agent(choice)
        else
            settings.pick(start_agent)
        end
    end)
end

---Write a Conventional Commit message for the staged diff. <CR> in the float
---fills an empty commit editor for this repository, otherwise copies the draft.
function M.commit_message()
    local function can_send_diff()
        if require("codecompanion.config").can_send_code() then
            return true
        end
        vim.notify("Commit drafting needs code sharing to send the staged changes", vim.log.levels.WARN)
        return false
    end
    if not can_send_diff() then
        return
    end
    local filetype = vim.bo.filetype
    local commit_buffer = filetype == "gitcommit" or filetype == "NeogitCommitMessage"
    local repository = vim.system({ "git", "rev-parse", "--show-toplevel" }, {
        cwd = commit_buffer and vim.fn.getcwd() or require("helper.project").directory(),
        text = true,
    }):wait(1500)
    if repository.code ~= 0 then
        vim.notify("Open a file in a Git working tree before generating a commit message", vim.log.levels.WARN)
        return
    end
    local root = repository.stdout:gsub("\n$", "")
    local system_opts = { cwd = root, text = true }
    local commit_path =
        vim.system({ "git", "rev-parse", "--path-format=absolute", "--git-path", "COMMIT_EDITMSG" }, system_opts)
            :wait(1500)
    local target = commit_path.code == 0 and vim.uv.fs_realpath((commit_path.stdout:gsub("\n$", ""))) or nil
    if commit_buffer and (not target or vim.uv.fs_realpath(vim.api.nvim_buf_get_name(0)) ~= target) then
        vim.notify("The commit buffer does not belong to the current Git working tree", vim.log.levels.WARN)
        return
    end
    local diff = {
        "git",
        "diff",
        "--no-ext-diff",
        "--no-relative",
        "--ignore-submodules=none",
        "--no-color",
        "--staged",
        "--raw",
    }
    local patch = vim.list_extend(vim.deepcopy(diff), { "--patch" })
    local function draft(result, full_patch_hash)
        vim.schedule(function()
            if not can_send_diff() then
                return
            end
            if result.code ~= 0 then
                vim.notify("git diff failed: " .. (result.stderr or ""), vim.log.levels.ERROR)
                return
            end
            local stdout = result.stdout or ""
            local start = 1
            -- Git writes raw status records before the patch or stat.
            while stdout:sub(start, start) == ":" do
                local next_line = stdout:find("\n", start, true)
                if stdout:sub(start, next_line):match("^[^\t]* U\t") then
                    vim.notify(
                        "Resolve and stage Git conflicts before generating a commit message",
                        vim.log.levels.WARN
                    )
                    return
                end
                start = next_line + 1
            end
            local content = stdout:sub(start):gsub("^\n", "")
            if vim.trim(content) == "" then
                if vim.fn.executable("lazygit") == 1 then
                    vim.ui.select({ "Open LazyGit to stage changes" }, { prompt = "No staged changes" }, function(item)
                        if item then
                            require("integrations.lazygit").open(root)
                        end
                    end)
                else
                    vim.notify("Stage changes first, then run Space aG again", vim.log.levels.WARN)
                end
                return
            end
            local patch_hash = full_patch_hash or vim.fn.sha256(stdout)
            if not full_patch_hash and #content > 24 * 1024 then
                vim.system(vim.list_extend(vim.deepcopy(diff), { "--stat=100,70,50" }), system_opts, function(stat)
                    draft(stat, patch_hash)
                end)
                return
            end
            if full_patch_hash then
                vim.notify("Staged patch is large. Drafting from the file summary.", vim.log.levels.INFO)
            end
            local prompt = "Write a concise Conventional Commit message for these staged changes. "
                .. "Output only the commit message: a subject line under 72 characters, a blank line, "
                .. "then a short body only if it adds information. Omit AI co-author trailers, signatures, generation footers, and watermarks.\n\n"
                .. (full_patch_hash and "File summary:\n````\n" or "````diff\n")
                .. content
                .. "\n````"
            M.run(prompt, {
                title = "Commit message",
                ready_footer = " Enter use draft · y copy · q close ",
                cwd = root,
                requires_code = true,
                on_accept = function(text)
                    local current = vim.system(patch, system_opts):wait(1500)
                    if current.code ~= 0 then
                        vim.notify("Could not verify staged changes. Run Space aG again.", vim.log.levels.WARN)
                        return
                    end
                    if vim.fn.sha256(current.stdout) ~= patch_hash then
                        vim.notify("Staged changes changed. Run Space aG again.", vim.log.levels.WARN)
                        return
                    end
                    local copy_notice = "Commit message copied"
                    for _, win in ipairs(vim.api.nvim_list_wins()) do
                        local buf = vim.api.nvim_win_get_buf(win)
                        if
                            target
                            and vim.bo[buf].modifiable
                            and vim.uv.fs_realpath(vim.api.nvim_buf_get_name(buf)) == target
                            and (vim.bo[buf].filetype == "gitcommit" or vim.bo[buf].filetype == "NeogitCommitMessage")
                        then
                            local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
                            local existing = vim.system({ "git", "stripspace", "--strip-comments" }, {
                                cwd = root,
                                text = true,
                                stdin = table.concat(lines, "\n") .. "\n",
                            }):wait(1500)
                            if existing.code ~= 0 or existing.stdout ~= "" then
                                copy_notice = "Commit draft copied. Review the commit editor before pasting."
                                break
                            end
                            vim.api.nvim_set_current_win(win)
                            vim.api.nvim_buf_set_lines(buf, 0, 0, false, vim.split(text, "\n", { plain = true }))
                            return
                        end
                    end
                    vim.fn.setreg("+", text)
                    vim.notify(copy_notice, vim.log.levels.INFO)
                end,
            })
        end)
    end
    vim.system(patch, system_opts, draft)
end

return M
