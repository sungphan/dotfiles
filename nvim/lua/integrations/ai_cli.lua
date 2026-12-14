local M = {}
local project = require("integrations.ai_project")
local sessions = setmetatable({}, { __mode = "v" })
local by_buffer = setmetatable({}, { __mode = "v" })

local function session_root(session)
    if not session or not vim.api.nvim_buf_is_valid(session.bufnr) then
        return
    end
    local cwd = vim.api.nvim_buf_get_name(session.bufnr):match("^term://(.-)//%d+:")
    local directory = cwd and vim.uv.fs_realpath(vim.fs.normalize(cwd, { expand_env = false }))
    if directory then
        return require("helper.project").root_from_directory(directory) or directory
    end
end

function M.find(root)
    local instance = sessions[root]
    if session_root(instance) == root then
        return instance
    end
    instance = require("codecompanion.interactions.cli").last_cli()
    if session_root(instance) == root then
        return instance
    end
end

local function create(root, opts)
    if project.cwd() ~= root then
        vim.cmd.tabnew()
        vim.cmd.tcd({ args = { root } })
    end
    return require("codecompanion.interactions.cli").create(opts)
end

function M.open(agent, root, resume)
    root = root or project.root()
    local session = create(root, { agent = agent, resume = resume })
    if session_root(session) ~= root then
        vim.notify("No CLI agent available for " .. root, vim.log.levels.WARN)
        return
    end
    session.ui:open()
    session:focus()
end

function M.session(root)
    local session = M.find(root) or create(root)
    if session_root(session) == root then
        return session
    end
    vim.notify("No CLI agent available for " .. root, vim.log.levels.WARN)
end

local function send(root, context, text, opts)
    if not require("codecompanion.config").can_send_code() then
        vim.notify("CodeCompanion is configured to withhold editor context", vim.log.levels.WARN)
        return
    end
    local existing = M.find(root)
    local session = existing or M.session(root)
    if not session then
        return
    end
    if context.path and context.path ~= "" then
        context.relative_path = context.path
    end
    local resolved = require("codecompanion.interactions.cli").resolve_editor_context(text, context)
    if not opts.submit and not resolved:match("\n$") then
        resolved = resolved .. "\n"
    end
    if (opts.open or not existing) and not session.ui:is_visible() then
        session.ui:open()
    end
    sessions[root] = session
    session:send(resolved, { submit = opts.submit })
    if opts.focus then
        session:focus()
    end
end

function M.prompt(text, context)
    local input = require("codecompanion.interactions.shared.input")
    if input.is_visible() then
        return input.hide()
    end
    context = context or require("integrations.ai_context").capture()
    local root = project.root(context.bufnr)
    input.open({
        title = " CLI Agent · " .. vim.fs.basename(root) .. " ",
        initial_content = text,
        on_submit = function(message, opts)
            send(root, context, message, { submit = opts.bang, open = true, focus = not opts.bang })
        end,
    })
end

function M.add_context()
    local context = require("integrations.ai_context").capture()
    send(project.root(context.bufnr), context, "#{this}", {})
end

function M.resume()
    local current = by_buffer[vim.api.nvim_get_current_buf()]
    local root = session_root(current) or project.root()
    local function resume(name)
        M.open(name, root, true)
    end
    local agents = require("codecompanion.config").interactions.cli.agents
    local instance = current or M.find(root)
    if instance and agents[instance.agent_name] and agents[instance.agent_name].resume_args then
        return resume(instance.agent_name)
    end
    local items = vim.tbl_filter(function(item)
        return item.kind == "CLI" and item.available and agents[item.name] and agents[item.name].resume_args
    end, require("integrations.ai_adapters").catalog())
    if #items == 0 then
        vim.notify("No CLI agent is available to resume", vim.log.levels.WARN)
        return
    end
    vim.ui.select(items, { prompt = "Resume CLI agent", format_item = function(item) return item.label end }, function(item)
        if item then
            resume(item.name)
        end
    end)
end

function M.setup()
    local buffer_context = require("codecompanion.interactions.shared.editor_context.buffer")
    local render_buffer = buffer_context.cli_render
    -- Both #{buffer} and the non-visual form of #{this} use this renderer.
    buffer_context.cli_render = function(self)
        local result = render_buffer(self)
        if result and result.inline ~= "@" then
            result.inline = "@" .. vim.fn.fnamemodify(result.inline:sub(2), ":p")
            return result
        end
    end
    local group = vim.api.nvim_create_augroup("SungpAICLI", { clear = true })
    local function remember(session)
        local root = session_root(session)
        if root then
            by_buffer[session.bufnr] = session
            sessions[root] = session
        end
    end
    vim.api.nvim_create_autocmd("User", {
        group = group,
        pattern = "CodeCompanionCLICreated",
        callback = function()
            remember(require("codecompanion.interactions.cli").last_cli())
        end,
    })
    vim.api.nvim_create_autocmd("BufEnter", {
        group = group,
        callback = function(event)
            local session = by_buffer[event.buf]
            if session then
                remember(session)
            end
        end,
    })
end

return M
