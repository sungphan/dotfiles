local M = {}

local markdown_group = vim.api.nvim_create_augroup("SungpCodeCompanionMarkdown", { clear = true })
local pending_refresh = {}

local function chat_renderer(bufnr)
    if
        not package.loaded["render-markdown"]
        or type(bufnr) ~= "number"
        or not vim.api.nvim_buf_is_valid(bufnr)
        or vim.bo[bufnr].filetype ~= "codecompanion"
    then
        return nil
    end
    local manager = require("render-markdown.core.manager")
    if manager.attached(bufnr) and require("render-markdown.state").get(bufnr).enabled then
        return manager
    end
end

local function refresh_chat_markdown(bufnr)
    local manager = chat_renderer(bufnr)
    if manager then
        manager.set_buf(bufnr, true)
    end
end

vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
    group = markdown_group,
    callback = function(args)
        local bufnr = args.buf
        if pending_refresh[bufnr] or not chat_renderer(bufnr) then
            return
        end
        -- Coalesce streamed edits without waiting for the renderer's debounce to go idle.
        local refresh = {}
        pending_refresh[bufnr] = refresh
        vim.defer_fn(function()
            if pending_refresh[bufnr] == refresh then
                pending_refresh[bufnr] = nil
                refresh_chat_markdown(bufnr)
            end
        end, 50)
    end,
})

vim.api.nvim_create_autocmd("User", {
    group = markdown_group,
    pattern = "CodeCompanionChatDone",
    callback = function(args)
        local bufnr = args.data and args.data.bufnr
        if type(bufnr) == "number" then
            pending_refresh[bufnr] = nil
            refresh_chat_markdown(bufnr)
        end
    end,
})

local function code_fence(context)
    return string.format("````%s\n%s\n````", context.filetype, context.code or "")
end

local function notify_missing_selection()
    vim.notify("Select code first, then run a CodeCompanion selection action", vim.log.levels.WARN)
end

local function selection_context()
    local context = require("integrations.ai_context").capture({ range = 1 })

    if not context.is_visual or type(context.code) ~= "string" or vim.trim(context.code) == "" then
        notify_missing_selection()
        return nil
    end

    return context
end

local function code_sharing_enabled()
    return require("codecompanion.config").can_send_code()
end

local function selection_allowed(context)
    return code_sharing_enabled() and context.is_visual and type(context.code) == "string"
        and vim.trim(context.code) ~= ""
end

function M.setup()
    local interactions = require("codecompanion.interactions")
    local start = interactions.start
    interactions.start = function(self, kind)
        -- The palette checks visibility before the user makes a choice.
        if self.selected.condition == selection_allowed and not selection_allowed(self.buffer_context) then
            vim.notify("This action needs a selection and code sharing enabled", vim.log.levels.WARN)
            return
        end
        return start(self, kind)
    end
end

local function resolve_prompt(alias, context)
    if not code_sharing_enabled() then
        vim.notify("Enable code sharing to use this action", vim.log.levels.WARN)
        return
    end
    local action_palette = require("codecompanion.action_palette")
    local prompt = action_palette.resolve_from_alias(alias, context)

    if not prompt then
        vim.notify("CodeCompanion prompt is unavailable: " .. alias, vim.log.levels.ERROR)
        return
    end

    return action_palette.resolve(prompt, context)
end

local function submit_when_ready(chat)
    if chat.adapter.type ~= "acp" then
        chat:submit()
        return
    end

    local attempts = 0
    local max_attempts = 400
    chat._sungp_submit_request = (chat._sungp_submit_request or 0) + 1
    local request = chat._sungp_submit_request

    local function try_submit()
        if chat._sungp_submit_request ~= request then
            return
        end
        if not vim.api.nvim_buf_is_valid(chat.bufnr) or chat.current_request then
            return
        end

        local connection = chat.acp_connection
        if connection and connection:is_connected() then
            chat:submit()
            return
        end

        attempts = attempts + 1
        if attempts >= max_attempts then
            vim.notify(
                "Codex ACP chưa sẵn sàng để gửi câu hỏi. Kiểm tra :messages, rồi nhấn <CR> trong chat.",
                vim.log.levels.ERROR
            )
            return
        end

        vim.defer_fn(try_submit, 50)
    end

    try_submit()
end

local function start_chat(context, prompt)
    local share_code = require("codecompanion.config").can_send_code()
    return require("codecompanion").chat({
        context = share_code and context or require("integrations.ai_context").without_code(context),
        stop_context_insertion = not share_code,
        user_prompt = prompt,
        -- ACP connects asynchronously. Calling auto_submit here can send the
        -- prompt before Codex has created its session, leaving the chat idle.
        auto_submit = false,
        callbacks = {
            on_created = submit_when_ready,
        },
    })
end

local function ask_with_nui(context)
    local Input = require("nui.input")
    local event = require("nui.utils.autocmd").event
    local input

    input = Input({
        relative = "editor",
        position = "50%",
        size = {
            width = math.min(72, math.max(42, math.floor(vim.o.columns * 0.6))),
        },
        border = {
            style = "rounded",
            text = {
                top = " Ask selected code ",
                top_align = "center",
            },
        },
        -- Match the editor surface instead of introducing a separate NUI float
        -- background. The highlight groups follow the active colorscheme.
        win_options = {
            winhighlight = "Normal:Normal,FloatBorder:WinSeparator",
        },
    }, {
        prompt = "󰚩  ",
        default_value = "",
        on_submit = function(value)
            local prompt = vim.trim(value)
            if prompt == "" then
                return
            end

            vim.schedule(function()
                start_chat(context, prompt)
            end)
        end,
    })

    input:map("i", "<Esc>", function()
        input:unmount()
    end, { noremap = true, nowait = true })
    input:map("n", "<Esc>", function()
        input:unmount()
    end, { noremap = true, nowait = true })
    input:on(event.BufLeave, function()
        input:unmount()
    end, { once = true })
    input:mount()
end

local function can_explain_diagnostics(context)
    return context.is_visual
        or (context.mode == "n" and #vim.diagnostic.get(context.bufnr, { lnum = context.start_line - 1 }) > 0)
end

local function diagnostics_prompt(context)
    local diagnostics =
        require("codecompanion.helpers.code").get_diagnostics(context.start_line, context.end_line, context.bufnr)

    local source = context.code
        or vim.api.nvim_buf_get_lines(context.bufnr, context.start_line - 1, context.end_line, false)[1]
    local code = code_fence({ filetype = context.filetype, code = source })
    local instruction = "Suggest a minimal fix in chat. Do not edit files or run commands.\n\n"
    if #diagnostics == 0 then
        return instruction .. "There are no diagnostics in this range. Review the code for likely issues:\n\n" .. code
    end

    local items = {}
    for index, diagnostic in ipairs(diagnostics) do
        table.insert(
            items,
            string.format(
                "%d. Line %s (%s): %s",
                index,
                diagnostic.line_number,
                diagnostic.severity,
                diagnostic.message
            )
        )
    end

    return instruction .. "Explain these diagnostics for this code:\n\n" .. table.concat(items, "\n") .. "\n\n" .. code
end

local function staged_diff()
    -- Prompt content is resolved synchronously by CodeCompanion. Bound the
    -- subprocess and use the project being edited, rather than unrelated CWD.
    local result = vim.system({ "git", "diff", "--no-ext-diff", "--staged" }, {
        text = true,
        cwd = require("helper.project").root(),
    }):wait(1500)
    local diff = result.stdout or ""

    if result.code ~= 0 then
        return "Git could not read the staged diff. Explain the error and ask for the next step:\n\n"
            .. (result.stderr or "")
    end

    if vim.trim(diff) == "" then
        return "There are no staged changes. Ask the user to stage the intended changes before generating a commit message."
    end

    return "Generate a concise Conventional Commit message. Omit AI co-author trailers, signatures, generation footers, and watermarks.\n\n````diff\n"
        .. diff
        .. "\n````"
end

function M.run_selection_prompt(alias)
    local context = selection_context()
    if context then
        return resolve_prompt(alias, context)
    end
end

function M.explain_diagnostics()
    local context = require("codecompanion.utils.context").get(0)
    if not can_explain_diagnostics(context) then
        vim.notify("No diagnostics on this line", vim.log.levels.INFO)
        return
    end
    return resolve_prompt("lsp", context)
end

function M.run_skill_on_selection()
    local context = selection_context()
    if not context then
        return
    end
    local skills = require("integrations.ai_skills")
    skills.pick(function(skill)
        start_chat(context, skills.instruction(skill) .. "\n\nApply it to the selected code.")
    end)
end

function M.skill_to_chat()
    local skills = require("integrations.ai_skills")
    skills.pick(function(skill)
        local codecompanion = require("codecompanion")
        local chat = codecompanion.last_chat() or codecompanion.chat()
        if not chat then
            return
        end
        if chat.ui and not chat.ui:is_visible() then
            chat.ui:open()
        end
        skills.add_to_chat(chat, skill)
    end)
end

function M.ask_selection()
    local context = selection_context()
    if context then
        ask_with_nui(context)
    end
end

function M.selection_menu()
    local context = selection_context()
    if not context then
        return
    end

    local Menu = require("nui.menu")
    local event = require("nui.utils.autocmd").event
    local handlers = {
        ask = function()
            ask_with_nui(context)
        end,
        explain = function()
            resolve_prompt("explain", context)
        end,
        fix = function()
            resolve_prompt("fix", context)
        end,
        diagnostics = function()
            resolve_prompt("lsp", context)
        end,
        tests = function()
            resolve_prompt("tests_chat", context)
        end,
        refactor = function()
            resolve_prompt("refactor_selection", context)
        end,
        document = function()
            resolve_prompt("document_selection", context)
        end,
        workflow = function()
            resolve_prompt("selection_workflow", context)
        end,
        skill = function()
            local skills = require("integrations.ai_skills")
            skills.pick(function(skill)
                start_chat(context, skills.instruction(skill) .. "\n\nApply it to the selected code.")
            end)
        end,
        cli = function()
            require("integrations.ai_cli").prompt("#{this}\n\n", context)
        end,
    }
    local menu

    menu = Menu({
        relative = "editor",
        position = "50%",
        border = {
            style = "rounded",
            text = {
                top = " Selected code ",
                top_align = "center",
            },
        },
        -- Keep the selection colour, while the popup itself inherits the
        -- editor's background and colorscheme-defined separators.
        win_options = {
            winhighlight = "Normal:Normal,FloatBorder:WinSeparator,CursorLine:PmenuSel",
        },
    }, {
        lines = {
            Menu.separator("Ask / understand"),
            Menu.item("Ask…", { action = "ask" }),
            Menu.item("Explain", { action = "explain" }),
            Menu.item("Explain diagnostics", { action = "diagnostics" }),
            Menu.separator("Improve"),
            Menu.item("Fix", { action = "fix" }),
            Menu.item("Refactor", { action = "refactor" }),
            Menu.item("Generate tests", { action = "tests" }),
            Menu.item("Document", { action = "document" }),
            Menu.separator("Multi-step"),
            Menu.item("Code workflow", { action = "workflow" }),
            Menu.item("Run skill…", { action = "skill" }),
            Menu.item("Send to CLI agent…", { action = "cli" }),
        },
        max_width = 42,
        keymap = {
            close = { "<Esc>", "<C-c>" },
            focus_next = { "j", "<Down>", "<Tab>" },
            focus_prev = { "k", "<Up>", "<S-Tab>" },
            submit = { "<CR>", "<Space>" },
        },
        on_submit = function(item)
            local handler = handlers[item.action]
            if handler then
                vim.schedule(handler)
            end
        end,
    })

    menu:on(event.BufLeave, function()
        menu:unmount()
    end, { once = true })
    menu:mount()
end

-- Workflow prompts are thin: the logic lives in the shared Agent Skills
-- (~/.agents/skills). HTTP chats load the skill through CodeCompanion; ACP
-- agents get an instruction naming the skill and its SKILL.md.
local function workflow_prompt(spec)
    local skill_path = vim.fs.joinpath(vim.fn.expand("~/.agents/skills"), spec.skill, "SKILL.md")
    local instruction = require("integrations.ai_skills").instruction({ name = spec.skill, path = skill_path })
    return {
        interaction = "chat",
        description = spec.description,
        opts = {
            alias = spec.alias,
            auto_submit = spec.auto_submit == true,
            index = spec.index,
            modes = { "n" },
            stop_context_insertion = true,
        },
        skills = { spec.skill },
        prompts = {
            {
                role = "user",
                content = instruction .. "\n\n" .. spec.content,
            },
        },
    }
end

function M.workflows()
    return {
        { alias = "spec", label = "Spec: clarify → write → sign-off" },
        { alias = "feature", label = "Feature: plan → implement → verify" },
        { alias = "bug", label = "Bug: reproduce → root cause → fix" },
        { alias = "refactor", label = "Refactor: safe, incremental" },
        { alias = "review", label = "Review: uncommitted changes" },
        { alias = "docs", label = "Docs: research a library" },
    }
end

function M.pick_workflow()
    vim.ui.select(M.workflows(), {
        prompt = "AI workflow",
        format_item = function(item)
            return item.label
        end,
    }, function(item)
        if item then
            require("codecompanion").prompt(item.alias)
        end
    end)
end

function M.prompt_library()
    return {
        ["Explain selection"] = {
            interaction = "chat",
            description = "Explain the selected code",
            condition = selection_allowed,
            opts = {
                alias = "explain",
                auto_submit = true,
                index = 10,
                modes = { "v" },
                stop_context_insertion = true,
            },
            prompts = {
                {
                    role = "system",
                    content = "Explain code clearly, covering its purpose, control flow, inputs, outputs, and notable trade-offs.",
                },
                {
                    role = "user",
                    opts = { contains_code = true },
                    content = function(context)
                        return "Explain this selected code:\n\n" .. code_fence(context)
                    end,
                },
            },
        },
        ["Fix selection"] = {
            interaction = "chat",
            description = "Find and fix issues in the selected code",
            condition = selection_allowed,
            opts = {
                alias = "fix",
                auto_submit = true,
                index = 20,
                modes = { "v" },
                stop_context_insertion = true,
            },
            prompts = {
                {
                    role = "system",
                    content = "Identify the issue and apply a focused fix directly to the selected file using the available editing tools. Preserve intended public behavior. If the file cannot be edited safely, explain why and provide the corrected code instead.",
                },
                {
                    role = "user",
                    opts = { contains_code = true },
                    content = function(context)
                        local path = context.path ~= "" and context.path or "the current unnamed buffer"
                        return string.format(
                            "Fix the selected code in `%s` (lines %d–%d):\n\n%s",
                            path,
                            context.start_line,
                            context.end_line,
                            code_fence(context)
                        )
                    end,
                },
            },
        },
        ["Explain diagnostics"] = {
            interaction = "chat",
            description = "Explain diagnostics on the current line or selection",
            condition = can_explain_diagnostics,
            opts = {
                alias = "lsp",
                auto_submit = true,
                index = 30,
                modes = { "n", "v" },
                stop_context_insertion = true,
            },
            prompts = {
                {
                    role = "user",
                    content = diagnostics_prompt,
                    condition = can_explain_diagnostics,
                    opts = { contains_code = true },
                },
            },
        },
        ["Generate tests (chat)"] = {
            interaction = "chat",
            description = "Generate unit tests for the selected code",
            condition = selection_allowed,
            opts = {
                alias = "tests_chat",
                auto_submit = true,
                index = 40,
                modes = { "v" },
                stop_context_insertion = true,
            },
            prompts = {
                {
                    role = "system",
                    content = "Write practical, maintainable unit tests in the project using the available editing tools. Choose the project-appropriate test framework and cover ordinary, edge, and failure cases. If the project or target cannot be identified safely, explain what is missing and provide the tests instead.",
                },
                {
                    role = "user",
                    opts = { contains_code = true },
                    content = function(context)
                        local path = context.path ~= "" and context.path or "the current unnamed buffer"
                        return string.format(
                            "Add tests for this selected code from `%s` (lines %d–%d). Briefly summarize the tests you add:\n\n%s",
                            path,
                            context.start_line,
                            context.end_line,
                            code_fence(context)
                        )
                    end,
                },
            },
        },
        ["Refactor selection"] = {
            interaction = "chat",
            description = "Apply a focused refactor to the selected code",
            condition = selection_allowed,
            opts = {
                alias = "refactor_selection",
                auto_submit = true,
                index = 50,
                modes = { "v" },
                stop_context_insertion = true,
            },
            prompts = {
                {
                    role = "system",
                    content = "Apply a focused refactor to the selected file using the available editing tools. Improve clarity, correctness, or maintainability without changing intended behavior. Summarize the change and any risk after editing. If the file cannot be edited safely, explain why and provide the refactor instead.",
                },
                {
                    role = "user",
                    opts = { contains_code = true },
                    content = function(context)
                        local path = context.path ~= "" and context.path or "the current unnamed buffer"
                        return string.format(
                            "Refactor the selected code in `%s` (lines %d–%d):\n\n%s",
                            path,
                            context.start_line,
                            context.end_line,
                            code_fence(context)
                        )
                    end,
                },
            },
        },
        ["Document selection"] = {
            interaction = "chat",
            description = "Update documentation for the selected code in its file",
            condition = selection_allowed,
            opts = {
                alias = "document_selection",
                auto_submit = true,
                index = 60,
                modes = { "v" },
                stop_context_insertion = true,
            },
            prompts = {
                {
                    role = "system",
                    content = "Update concise documentation directly in the selected file using the available editing tools. Match the source language and project style. Cover purpose, inputs, outputs, errors, and side effects when relevant. If the file cannot be edited safely, explain why and provide the documentation instead.",
                },
                {
                    role = "user",
                    opts = { contains_code = true },
                    content = function(context)
                        local path = context.path ~= "" and context.path or "the current unnamed buffer"
                        return string.format(
                            "Update documentation for the selected code in `%s` (lines %d–%d):\n\n%s",
                            path,
                            context.start_line,
                            context.end_line,
                            code_fence(context)
                        )
                    end,
                },
            },
        },
        ["Selection code workflow"] = {
            interaction = "workflow",
            description = "Review, improve, and verify the selected code in three chat turns",
            condition = selection_allowed,
            opts = {
                alias = "selection_workflow",
                callbacks = {
                    on_before_submit = code_sharing_enabled,
                },
                index = 70,
                is_workflow = true,
                modes = { "v" },
                stop_context_insertion = true,
            },
            prompts = {
                {
                    {
                        role = "system",
                        content = "You are a careful software engineer. Give precise, actionable feedback and preserve intended behavior.",
                    },
                    {
                        role = "user",
                        content = function(context)
                            return "Review this selected code for correctness, clarity, edge cases, and maintainability:\n\n"
                                .. code_fence(context)
                        end,
                        opts = {
                            auto_submit = true,
                            contains_code = true,
                        },
                    },
                },
                {
                    {
                        role = "user",
                        content = "Now propose a focused implementation plan that addresses the highest-value findings.",
                        opts = {
                            auto_submit = true,
                            contains_code = true,
                        },
                    },
                },
                {
                    {
                        role = "user",
                        content = function(context)
                            local path = context.path ~= "" and context.path or "the current unnamed buffer"
                            return string.format(
                                "Apply the agreed implementation directly in `%s` (lines %d–%d), run the focused project checks, and summarize changed files and results. If the file cannot be edited safely, explain why and provide the revised code instead.",
                                path,
                                context.start_line,
                                context.end_line
                            )
                        end,
                        opts = {
                            auto_submit = true,
                            contains_code = true,
                        },
                    },
                },
            },
        },
        ["Spec: clarify → write → sign-off"] = workflow_prompt({
            alias = "spec",
            index = 74,
            skill = "spec",
            description = "Agree a written spec with acceptance criteria before building",
            content = "Feature idea: ",
        }),
        ["Feature: plan → implement → verify"] = workflow_prompt({
            alias = "feature",
            index = 75,
            skill = "feature-implementation",
            description = "Implement a feature end to end with a plan, tests and self-review",
            content = "Task: ",
        }),
        ["Bug: reproduce → root cause → fix"] = workflow_prompt({
            alias = "bug",
            index = 76,
            skill = "bug-investigation",
            description = "Investigate a bug, add a regression test and fix the root cause",
            content = "Symptom (add #{tests}, #{task} or #{diagnostics} for real output): ",
        }),
        ["Refactor: safe, incremental"] = workflow_prompt({
            alias = "refactor",
            index = 77,
            skill = "refactoring",
            description = "Refactor without behaviour changes, verified by tests",
            content = "What to refactor and why: ",
        }),
        ["Review: uncommitted changes"] = workflow_prompt({
            alias = "review",
            index = 78,
            skill = "code-review",
            description = "Review the working tree diff and report actionable findings",
            content = "Review my uncommitted changes (`git diff HEAD`). Report only verified findings.",
            auto_submit = true,
        }),
        ["Docs: research a library"] = workflow_prompt({
            alias = "docs",
            index = 79,
            skill = "documentation",
            description = "Answer from official docs for the pinned version, with sources",
            content = "Use Context7 if it is available. Library and question: ",
        }),
        ["Commit message"] = {
            interaction = "chat",
            description = "Generate a Conventional Commit message from staged changes",
            opts = {
                alias = "commit",
                auto_submit = false,
                index = 80,
                is_slash_cmd = true,
                modes = { "n" },
                stop_context_insertion = true,
            },
            prompts = {
                {
                    role = "user",
                    content = staged_diff,
                },
            },
        },
    }
end

return M
