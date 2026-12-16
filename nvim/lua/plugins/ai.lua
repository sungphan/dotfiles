local plugin_data_home = vim.fs.joinpath(vim.fn.stdpath("data"), "nvim-config")
local codex_sqlite_home = vim.fs.joinpath(plugin_data_home, "codex-sqlite")
local selection_actions = require("integrations.codecompanion")
local ai_skills = require("integrations.ai_skills")
local ai_adapters = require("integrations.ai_adapters")

local function quick()
    return require("integrations.ai_quick")
end

-- Inline edits and :CodeCompanion commands need an HTTP adapter (ACP agents
-- only chat). Copilot reuses the existing sign-in, so it needs no new key.
-- Override with vim.g.sungp_ai_inline_adapter = "anthropic" | "openai" | ...
local function http_adapter()
    if type(vim.g.sungp_ai_inline_adapter) == "string" then
        return vim.g.sungp_ai_inline_adapter
    end
    local copilot_home = vim.fs.joinpath(vim.env.XDG_CONFIG_HOME or vim.fn.expand("~/.config"), "github-copilot")
    if vim.uv.fs_stat(copilot_home) then
        return "copilot"
    end
    if (vim.env.ANTHROPIC_API_KEY or "") ~= "" then
        return "anthropic"
    end
    if (vim.env.OPENAI_API_KEY or "") ~= "" then
        return "openai"
    end
    return "copilot"
end

local function cli_with_output(kind, prompt)
    return function()
        if not require("codecompanion.config").can_send_code() then
            vim.notify("CodeCompanion is configured to withhold editor context", vim.log.levels.WARN)
            return
        end
        local context = require("codecompanion.utils.context").get(vim.api.nvim_get_current_buf())
        local root = require("integrations.ai_project").root(context.bufnr)
        local session = require("integrations.ai_cli").find(root)
        if not session then
            vim.notify("Open a CLI agent in this project before sending its output.", vim.log.levels.WARN)
            return
        end
        local output
        if kind == "diagnostics" or kind == "terminal" then
            local ai_context = require("integrations.ai_context")
            if kind == "terminal" and not ai_context.terminal_in_project(root, _G.codecompanion_last_terminal) then
                vim.notify("Use a terminal in this project before sending its output.", vim.log.levels.WARN)
                return
            end
            local editor_context = require("codecompanion.interactions.shared.editor_context." .. kind)
            output = editor_context.new({ buffer_context = context }):cli_render()
            if not output then
                local message = kind == "terminal" and "No terminal output to send" or "No diagnostics to send"
                vim.notify(message, vim.log.levels.INFO)
            end
        else
            local module = require("integrations.ai_context." .. kind).new({ buffer_context = context })
            output = module:cli_render(session)
        end
        if output then
            session:send(prompt .. "\n\n" .. output.block, { submit = true })
        end
    end
end

local codex_command = vim.fn.has("win32") ~= 0 and { "cmd.exe", "/d", "/s", "/c", "codex-acp" } or { "codex-acp" }

local function antigravity_adapter()
    local adapter = require("codecompanion.adapters").extend("gemini_cli", {
        name = "antigravity",
        formatted_name = "Antigravity",
        defaults = { mcpServers = "inherit_from_config" },
    })
    adapter.commands = {
        default = { "agy", "acp" },
    }
    return adapter
end

local function stop_last_chat()
    local chat = require("codecompanion").last_chat()
    if not chat then
        vim.notify("CodeCompanion has no active chat", vim.log.levels.WARN)
        return
    end

    chat._sungp_submit_request = (chat._sungp_submit_request or 0) + 1
    chat:stop()
end

local function with_chat(callback)
    local codecompanion = require("codecompanion")
    local chat = codecompanion.last_chat() or codecompanion.chat()

    if not chat then
        vim.notify("CodeCompanion could not create a chat", vim.log.levels.ERROR)
        return
    end

    if chat.ui and not chat.ui:is_visible() then
        chat.ui:open()
    end

    callback(chat)
end

local function with_ready_acp_session(chat, callback)
    if chat.adapter.type ~= "acp" then
        callback(chat)
        return
    end

    local attempts = 0
    local max_attempts = 400
    chat._sungp_options_request = (chat._sungp_options_request or 0) + 1
    local request = chat._sungp_options_request

    local function wait_for_session()
        if request ~= chat._sungp_options_request then
            return
        end
        if not vim.api.nvim_buf_is_valid(chat.bufnr) then
            return
        end

        local connection = chat.acp_connection
        if connection and connection:is_connected() then
            callback(chat)
            return
        end

        attempts = attempts + 1
        if attempts >= max_attempts then
            vim.notify("Timed out while preparing the ACP session", vim.log.levels.ERROR)
            return
        end

        vim.defer_fn(wait_for_session, 50)
    end

    wait_for_session()
end

local function change_model_or_provider()
    with_chat(function(chat)
        with_ready_acp_session(chat, function(ready_chat)
            require("codecompanion.interactions.chat.keymaps.change_adapter").callback(ready_chat)
        end)
    end)
end

local function change_acp_session_options()
    with_chat(function(chat)
        with_ready_acp_session(chat, function(ready_chat)
            if ready_chat.adapter.type ~= "acp" then
                vim.notify("Effort is available through an ACP provider such as Codex", vim.log.levels.WARN)
                return
            end

            require("codecompanion.interactions.chat.slash_commands.builtin.acp_session_options")
                .new({ Chat = ready_chat })
                :execute()
        end)
    end)
end

local function open_chat_settings(chat)
    with_ready_acp_session(chat, function(ready_chat)
        if ready_chat.adapter.type == "acp" then
            require("codecompanion.interactions.chat.slash_commands.builtin.acp_session_options")
                .new({ Chat = ready_chat })
                :execute()
        else
            require("codecompanion.interactions.chat.keymaps.change_adapter").callback(ready_chat)
        end
    end)
end

local function open_review_diff(target)
    vim.api.nvim_cmd({
        cmd = "DiffviewOpen",
        args = {
            "-C" .. target.root,
            target.baseline_ref,
            "--",
            target.path,
        },
    }, {})
end

return {
    {
        "olimorris/codecompanion.nvim",
        version = "^20.4.0",
        cmd = {
            "CodeCompanion",
            "CodeCompanionActions",
            "CodeCompanionChat",
            "CodeCompanionCodeReview",
            "CodeCompanionCLI",
            "CodeCompanionCmd",
        },
        keys = {
            {
                "<leader>a?",
                "<cmd>CodeCompanionActions<cr>",
                mode = { "n", "v" },
                desc = "CodeCompanion: Actions",
            },
            {
                "<leader>aa",
                "<cmd>CodeCompanionActions<cr>",
                mode = "n",
                desc = "CodeCompanion: Actions",
            },
            {
                "<leader>aa",
                "<cmd>CodeCompanionChat Add<cr>",
                mode = "v",
                desc = "CodeCompanion: Add Selection",
            },
            {
                "<leader>am",
                selection_actions.selection_menu,
                mode = "v",
                desc = "CodeCompanion: Selection Menu",
            },
            {
                "<leader>aq",
                selection_actions.ask_selection,
                mode = "v",
                desc = "CodeCompanion: Ask Selection",
            },
            {
                "<leader>ae",
                function()
                    selection_actions.run_selection_prompt("explain")
                end,
                mode = "v",
                desc = "CodeCompanion: Explain Selection",
            },
            {
                "<leader>af",
                function()
                    selection_actions.run_selection_prompt("fix")
                end,
                mode = "v",
                desc = "CodeCompanion: Fix Selection",
            },
            {
                "<leader>al",
                selection_actions.explain_diagnostics,
                mode = { "n", "v" },
                desc = "CodeCompanion: Explain Diagnostics",
            },
            {
                "<leader>at",
                function()
                    selection_actions.run_selection_prompt("tests_chat")
                end,
                mode = "v",
                desc = "CodeCompanion: Generate Selection Tests",
            },
            {
                "<leader>aR",
                function()
                    selection_actions.run_selection_prompt("refactor_selection")
                end,
                mode = "v",
                desc = "CodeCompanion: Refactor Selection",
            },
            {
                "<leader>ac",
                "<cmd>CodeCompanionCodeReview Comment<cr>",
                mode = { "n", "v" },
                desc = "CodeCompanion: Review Comment",
            },
            {
                "<leader>ai",
                "<cmd>CodeCompanionChat Toggle<cr>",
                mode = { "n", "v" },
                desc = "CodeCompanion: Toggle Chat",
            },
            {
                "<leader>an",
                "<cmd>CodeCompanionChat<cr>",
                mode = { "n", "v" },
                desc = "CodeCompanion: New Chat",
            },
            {
                "<leader>aH",
                function()
                    require("integrations.ai_project").history()
                end,
                desc = "AI: Project Chat History",
            },
            {
                "<leader>aA",
                function()
                    ai_adapters.pick()
                end,
                desc = "AI: New Chat with Agent / Provider",
            },
            {
                "<leader>aM",
                change_model_or_provider,
                mode = "n",
                desc = "CodeCompanion: Change Provider / Model",
            },
            {
                "<leader>ao",
                change_acp_session_options,
                mode = "n",
                desc = "CodeCompanion: ACP Model / Effort",
            },
            {
                "<leader>ar",
                "<cmd>CodeCompanionChat RefreshCache<cr>",
                desc = "CodeCompanion: Refresh Cache",
            },
            {
                "<leader>aS",
                stop_last_chat,
                desc = "CodeCompanion: Stop",
            },
            {
                "<leader>av",
                "<cmd>CodeCompanionCodeReview<cr>",
                desc = "CodeCompanion: Review Agent Changes",
            },
            {
                "<leader>aV",
                "<cmd>CodeCompanionCodeReview All<cr>",
                desc = "CodeCompanion: Review All Changes",
            },
            {
                "<leader>ax",
                "<cmd>CodeCompanionChat Changes<cr>",
                desc = "CodeCompanion: Changed Files",
            },
            -- Skills
            {
                "<leader>aj",
                selection_actions.skill_to_chat,
                mode = "n",
                desc = "AI: Add Skill to Chat",
            },
            {
                "<leader>aj",
                selection_actions.run_skill_on_selection,
                mode = "v",
                desc = "AI: Run Skill on Selection",
            },
            -- Inline edit through the HTTP adapter
            {
                "<leader>ag",
                ":CodeCompanion ",
                mode = { "n", "v" },
                desc = "AI: Inline Edit",
            },
            -- Native CLI agents (Claude Code / Codex) in a Neovim terminal
            {
                "<leader>ak",
                function()
                    require("integrations.ai_cli").prompt()
                end,
                mode = { "n", "v" },
                desc = "AI CLI: Prompt Agent",
            },
            {
                "<leader>aK",
                function()
                    require("integrations.ai_cli").resume()
                end,
                desc = "AI CLI: Resume Session",
            },
            {
                "<leader>a.",
                function()
                    require("integrations.ai_cli").add_context()
                end,
                mode = { "n", "v" },
                desc = "AI CLI: Add Context",
            },
            {
                "<leader>aD",
                cli_with_output("diagnostics", "Fix these diagnostics."),
                desc = "AI CLI: Fix Diagnostics",
            },
            {
                "<leader>aT",
                cli_with_output("terminal", "Fix the problems shown in this terminal output."),
                desc = "AI CLI: Fix Terminal Output",
            },
            {
                "<leader>a1",
                function()
                    require("integrations.ai_cli").open(vim.fn.has("win32") == 0 and "claude_personal" or "claude_code")
                end,
                desc = "AI CLI: Start Claude Code",
            },
            {
                "<leader>a2",
                function()
                    require("integrations.ai_cli").open("codex")
                end,
                desc = "AI CLI: Start Codex",
            },
            {
                "<leader>a,",
                function() require("integrations.ai_quick_config").pick() end,
                desc = "AI: Quick Provider / Model",
            },
            -- Route questions and coding tasks to the saved chat or CLI agent.
            {
                "<leader>a/",
                function()
                    quick().ask()
                end,
                mode = { "n", "v" },
                desc = "AI Agent: Ask or Act",
            },
            {
                "<leader>aG",
                function()
                    quick().commit_message()
                end,
                desc = "AI: Commit Message (staged)",
            },
            {
                "<leader>aw",
                function()
                    require("codecompanion").prompt("feature")
                end,
                desc = "AI: Feature Workflow",
            },
            {
                "<leader>aW",
                selection_actions.pick_workflow,
                desc = "AI: Pick Workflow (feature/bug/refactor/review/docs)",
            },
            {
                "<leader>aX",
                cli_with_output("tests", "Fix these failing tests. Find the root cause first."),
                desc = "AI CLI: Fix Failing Tests",
            },
            {
                "<leader>aO",
                cli_with_output("task", "Fix the problems shown in this task output."),
                desc = "AI CLI: Fix Task Output",
            },
        },
        dependencies = {
            "nvim-lua/plenary.nvim",
            "nvim-treesitter/nvim-treesitter",
            "MunifTanjim/nui.nvim",
            {
                "HakonHarnes/img-clip.nvim",
                opts = {
                    filetypes = {
                        codecompanion = {
                            prompt_for_file_name = false,
                            template = "[Image]($FILE_PATH)",
                            use_absolute_path = true,
                        },
                    },
                },
            },
        },
        config = function(_, opts)
            vim.fn.mkdir(codex_sqlite_home, "p")
            -- Hide HTTP presets that cannot work here (no key), so the adapter
            -- list only shows Copilot and providers with a key.
            opts.adapters.http.opts = vim.tbl_extend("force", opts.adapters.http.opts or {}, {
                hidden = ai_adapters.hidden_http(),
            })
            require("codecompanion").setup(opts)
            require("integrations.ai_chat_display").setup()
            require("integrations.ai_acp").setup()
            selection_actions.setup()
            require("integrations.ai_cli").setup()
            require("integrations.ai_chat_preferences").setup()
            require("integrations.ai_project").setup()
            vim.api.nvim_create_autocmd("User", {
                pattern = "CodeCompanionChatModel",
                callback = function(event)
                    local data = event.data
                    if not data or not data.bufnr or not vim.api.nvim_buf_is_valid(data.bufnr) then
                        return
                    end

                    local adapter = data.adapter
                        or vim.tbl_get(_G.codecompanion_chat_metadata or {}, data.bufnr, "adapter")
                    local name = adapter and (adapter.formatted_name or adapter.name)
                    if not name or (not data.adapter and not data.model) then
                        return
                    end
                    local current = string.format("%s / %s", name, data.model or "default")
                    local previous = vim.b[data.bufnr].sungp_codecompanion_model
                    vim.b[data.bufnr].sungp_codecompanion_model = current
                    if not previous or previous == current then
                        return
                    end
                    vim.notify("Đã chuyển model: " .. current, vim.log.levels.INFO)
                end,
            })
        end,
        opts = {
            mcp = {
                servers = {
                    exa = {
                        cmd = vim.fn.has("win32") == 1
                                and { "cmd.exe", "/d", "/s", "/c", "npx", "-y", "exa-mcp-server@3.5.2" }
                            or { "npx", "-y", "exa-mcp-server@3.5.2" },
                        env = {
                            EXA_API_KEY = vim.env.EXA_API_KEY,
                        },
                    },
                    -- Library documentation (Upstash, read-only). Start it per chat
                    -- with /mcp; an optional CONTEXT7_API_KEY raises rate limits.
                    context7 = {
                        cmd = vim.fn.has("win32") == 1
                                and { "cmd.exe", "/d", "/s", "/c", "npx", "-y", "@upstash/context7-mcp@4.9.11" }
                            or { "npx", "-y", "@upstash/context7-mcp@4.9.11" },
                        env = {
                            CONTEXT7_API_KEY = vim.env.CONTEXT7_API_KEY,
                        },
                    },
                },
                opts = {
                    default_servers = (vim.env.EXA_API_KEY or "") ~= "" and { "exa" } or {},
                },
            },
            adapters = {
                http = vim.tbl_extend("force", ai_adapters.http_adapters(), {
                    opts = { show_model_choices = true },
                }),
                acp = {
                    -- Keep the legacy name usable after Gemini CLI personal sign-in retired.
                    gemini_cli = antigravity_adapter,
                    antigravity = antigravity_adapter,
                    codex = function()
                        return require("codecompanion.adapters").extend("codex", {
                            commands = {
                                default = codex_command,
                            },
                            defaults = {
                                auth_method = "chat-gpt",
                                mcpServers = "inherit_from_config",
                            },
                            env = {
                                NODE_NO_WARNINGS = "1",
                                CODEX_CONFIG = vim.json.encode({
                                    skills = { max_context_tokens = 10000 },
                                }),
                                -- Keep authentication/configuration in ~/.codex,
                                -- but isolate ACP's live SQLite files from Codex Desktop.
                                CODEX_SQLITE_HOME = codex_sqlite_home,
                            },
                        })
                    end,
                    qwen = function()
                        return require("codecompanion.adapters").extend("codex", {
                            name = "qwen",
                            commands = {
                                default = codex_command,
                            },
                            defaults = {
                                mcpServers = "inherit_from_config",
                            },
                            handlers = {
                                auth = function()
                                    return true
                                end,
                            },
                            env = {
                                NODE_NO_WARNINGS = "1",
                                CODEX_CONFIG = vim.json.encode({
                                    model = "qwen2.5-coder:3b",
                                    model_provider = "ollama-launch",
                                    model_catalog_json = vim.fs.joinpath(
                                        vim.fn.expand("~"),
                                        ".codex",
                                        "qwen-models.json"
                                    ),
                                    web_search = "disabled",
                                    skills = { max_context_tokens = 10000 },
                                }),
                                CODEX_SQLITE_HOME = codex_sqlite_home,
                            },
                        })
                    end,
                    -- shortcut: requires env -u, add a native launcher if Windows needs this profile.
                    claude_personal = vim.fn.has("win32") == 0 and function()
                        local adapter = require("codecompanion.adapters").extend("claude_code", {
                            name = "claude_personal",
                            formatted_name = "Claude Personal",
                        })
                        -- Replace the inherited commands so every launch uses the personal profile.
                        adapter.commands = {
                            default = {
                                "env",
                                "-u", "ANTHROPIC_BASE_URL",
                                "-u", "ANTHROPIC_AUTH_TOKEN",
                                "-u", "ANTHROPIC_API_KEY",
                                "-u", "ANTHROPIC_MODEL",
                                "-u", "CLAUDE_CODE_OAUTH_TOKEN",
                                "CLAUDE_CONFIG_DIR=" .. vim.fn.expand("~/.claude-personal"),
                                "claude-agent-acp",
                            },
                        }
                        return adapter
                    end or nil,
                },
            },
            prompt_library = selection_actions.prompt_library(),
            rules = {
                project_tooling = {
                    parser = "none",
                    files = { "~/.agents/skills/project-tooling/SKILL.md" },
                },
                opts = {
                    inline = { autoload = ai_skills.rules },
                    chat = {
                        autoload = ai_skills.rules,
                        autoload_groups_in_prompt_library = true,
                        -- ACP agents already read AGENTS.md / CLAUDE.md themselves;
                        -- adding them again only spends tokens.
                        enabled = function(chat)
                            return chat.adapter.type == "http"
                        end,
                    },
                },
            },
            skills = {
                dirs = ai_skills.dirs(),
            },
            interactions = {
                inline = {
                    adapter = http_adapter(),
                },
                cmd = {
                    adapter = http_adapter(),
                },
                cli = {
                    -- The default ~/.claude profile is not signed in on this machine;
                    -- the personal profile is. Switch back once `claude` is logged in.
                    agent = vim.fn.has("win32") == 0 and "claude_personal" or "claude_code",
                    agents = {
                        claude_personal = vim.fn.has("win32") == 0 and {
                            -- Same isolation as the ACP adapter. Hooks only match
                            -- cmd = "claude", so this agent has no turn notifications.
                            cmd = "env",
                            args = {
                                "-u", "ANTHROPIC_BASE_URL",
                                "-u", "ANTHROPIC_AUTH_TOKEN",
                                "-u", "ANTHROPIC_API_KEY",
                                "-u", "ANTHROPIC_MODEL",
                                "-u", "CLAUDE_CODE_OAUTH_TOKEN",
                                "CLAUDE_CONFIG_DIR=" .. vim.fn.expand("~/.claude-personal"),
                                "claude",
                            },
                            resume_args = { "--continue" },
                            description = "Claude Code CLI (personal profile)",
                        } or nil,
                        pi = {
                            cmd = "pi",
                            args = {},
                            resume_args = { "--continue" },
                            description = "Pi coding agent CLI",
                        },
                        -- `cmd` must stay "claude" so :CodeCompanionCLI Install hooks match.
                        claude_code = {
                            cmd = "claude",
                            args = {},
                            resume_args = { "--continue" },
                            description = "Claude Code CLI",
                        },
                        codex = {
                            cmd = "codex",
                            args = {},
                            resume_args = { "resume", "--last" },
                            description = "OpenAI Codex CLI",
                        },
                    },
                    opts = {
                        auto_insert = true,
                    },
                },
                chat = {
                    adapter = "codex",
                    sessions = { autosave = vim.g.sungp_ai_chat_autosave ~= false },
                    tools = {
                        opts = {
                            default_tools = { "agent" },
                            approval_mode = "ask",
                        },
                    },
                    slash_commands = {
                        settings = {
                            description = "Open this chat's provider, model or agent session settings",
                            callback = open_chat_settings,
                            opts = { contains_code = false },
                        },
                        skill = {
                            description = "Add a skill (works with ACP agents too)",
                            callback = ai_skills.slash_command,
                            keymaps = {
                                modes = { n = "<leader>aj" },
                            },
                            opts = {
                                contains_code = false,
                            },
                        },
                        acp_session_options = {
                            keymaps = {
                                modes = { n = "<leader>am" },
                            },
                        },
                        buffer = {
                            keymaps = {
                                modes = { n = "<leader>ab" },
                            },
                            opts = {
                                provider = "fzf_lua",
                            },
                        },
                        fetch = {
                            opts = {
                                provider = "fzf_lua",
                            },
                        },
                        file = {
                            keymaps = {
                                modes = { n = { "<leader>af", "<leader>ap" } },
                            },
                            opts = {
                                provider = "fzf_lua",
                            },
                        },
                        help = {
                            keymaps = {
                                modes = { n = "<leader>ah" },
                            },
                            opts = {
                                provider = "fzf_lua",
                            },
                        },
                        mcp = {
                            opts = {
                                provider = "snacks",
                            },
                        },
                        resume = {
                            callback = require("integrations.ai_acp").resume,
                            keymaps = {
                                modes = { n = "<leader>aR" },
                            },
                        },
                        symbols = {
                            keymaps = {
                                modes = { n = "<leader>as" },
                            },
                            opts = {
                                provider = "fzf_lua",
                            },
                        },
                    },
                    keymaps = {
                        -- This default is specific to Copilot and otherwise shadows mini.splitjoin.
                        copilot_stats = false,
                        paste_image = {
                            modes = { n = "<leader>aP" },
                            callback = function()
                                vim.cmd("PasteImage")
                            end,
                            description = "Paste image from clipboard",
                        },
                    },
                    opts = {
                        completion_provider = "blink",
                    },
                },
                code_review = {
                    display = {
                        diff = {
                            provider = open_review_diff,
                        },
                    },
                },
                shared = {
                    -- Real test/task output for chats and CLI agents.
                    editor_context = {
                        tests = {
                            path = "integrations.ai_context.tests",
                            description = "Failing tests from this project's latest Neotest runs",
                            opts = { contains_code = true, interactions = { "chat", "cli" } },
                        },
                        task = {
                            path = "integrations.ai_context.task",
                            description = "Output of this project's latest Overseer task",
                            opts = { contains_code = true, interactions = { "chat", "cli" } },
                        },
                    },
                    keymaps = {
                        -- Keep Vim's `gv` reselect behavior while an approval prompt is active.
                        view_diff = {
                            modes = { n = "<leader>ad" },
                        },
                    },
                },
            },
            display = {
                action_palette = {
                    provider = "snacks",
                    opts = {
                        -- Prefer the custom selection prompts over bundled presets.
                        show_preset_prompts = false,
                    },
                },
                chat = {
                    -- Provider, model, agent controls and tokens at a glance.
                    title = {
                        position = "winbar",
                        text = {
                            winbar = ai_adapters.winbar,
                        },
                    },
                    start_in_insert_mode = true,
                    -- ACP agents can emit a separate reasoning stream. It adds many
                    -- buffer updates without making code generation faster.
                    show_reasoning = false,
                    window = {
                        layout = "vertical",
                        position = "right",
                        width = 0.4,
                        border = "rounded",
                    },
                },
            },
        },
    },
}
