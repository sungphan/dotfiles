local M = {}

local approval_labels = { ask = "Ask", auto = "Auto", yolo = "YOLO" }

local attachments = {
    buf = true,
    file = true,
    viewport = true,
    selection = true,
    diagnostics = true,
    quickfix = true,
    symbols = true,
}

local function user_controlled(id)
    return id ~= "<group>agent</group>"
        and (vim.startswith(id, "<tool>") or vim.startswith(id, "<group>") or vim.startswith(id, "<url>"))
end

local function is_hidden(id)
    return not attachments[id:match("^<(%w+)>")] and not user_controlled(id)
end

local function restore_context(lines, chat, header, hidden, restored)
    local source = table.concat(lines, "\n")
    local parser = vim.treesitter.get_string_parser(source, "markdown")
    local query = vim.treesitter.query.parse("markdown", "(atx_heading) @heading")
    local user_header = chat.ui:format_header(chat.ui.roles.user)
    local first
    for _, node in query:iter_captures(parser:parse()[1]:root(), source) do
        local row = node:start()
        if lines[row + 1] == user_header then
            first = row + 2
        end
    end
    if not first then
        return
    end
    while lines[first] == "" do
        first = first + 1
    end

    local last = first - 1
    local visible = {}
    if lines[first] == header then
        -- A quote in the draft is editable text unless it matches registered context.
        local known = {}
        for _, item in ipairs(chat.context_items) do
            if item.id then
                known[item.id] = true
            end
        end
        local row = first + 1
        while lines[row] do
            local id = lines[row]:match("^> %- [^<]*(<.+)$")
            if not id or not known[id] then
                break
            end
            if not hidden[id] then
                visible[#visible + 1] = lines[row]
            end
            row = row + 1
        end
        if row > first + 1 and (lines[row] == nil or lines[row] == "") then
            last = row - 1
        else
            visible = {}
        end
    end

    for _, id in ipairs(restored) do
        visible[#visible + 1] = "> - " .. id
    end
    if last < first and #visible == 0 then
        return
    end
    for _ = first, last do
        table.remove(lines, first)
    end
    if #visible > 0 then
        if last < first then
            table.insert(lines, first, "")
        end
        table.insert(lines, first, header)
        for index, line in ipairs(visible) do
            table.insert(lines, first + index, line)
        end
    end
end

function M.setup()
    local Context = require("codecompanion.interactions.chat.context")
    local BufferPrompt = require("codecompanion.interactions.chat.prompt.buffer")
    local SplitPrompt = require("codecompanion.interactions.chat.prompt.split")
    local Title = require("codecompanion.interactions.chat.ui.title")
    local Approvals = require("codecompanion.interactions.chat.tools.approvals")
    local ToolRegistry = require("codecompanion.interactions.chat.tool_registry")
    local Chat = require("codecompanion.interactions.chat")

    local add = Context.add
    function Context:add(item)
        if item and item.id and is_hidden(item.id) then
            item.opts = item.opts or {}
            item.opts.visible = false
        end
        return add(self, item)
    end

    local get_from_chat = Context.get_from_chat
    function Context:get_from_chat()
        local ids = get_from_chat(self)
        -- Submission reconciles registered context against the visible prompt.
        for _, item in ipairs(self.Chat.context_items) do
            if item.id and is_hidden(item.id) then
                ids[#ids + 1] = item.id
            end
        end
        return ids
    end

    local add_context = BufferPrompt.add_context
    function BufferPrompt:add_context(args)
        -- The upstream buffer layout counts hidden items when inserting its first header.
        local items = self.chat.context_items
        if #items > 1 then
            local has_visible_item = false
            for index = 1, #items - 1 do
                local opts = items[index].opts
                if not opts or opts.visible ~= false then
                    has_visible_item = true
                    break
                end
            end
            if not has_visible_item then
                return self:render_context({ lines = { Context.HEADER, args.line } })
            end
        end
        return add_context(self, args)
    end

    for _, Prompt in ipairs({ BufferPrompt, SplitPrompt }) do
        local restore_lines = Prompt.restore_lines
        function Prompt:restore_lines(args)
            local hidden, restored, grouped_tools = {}, {}, {}
            for _, members in pairs(self.chat.tool_registry.groups) do
                for _, name in ipairs(members) do
                    grouped_tools[ToolRegistry.tool_id(name)] = true
                end
            end
            for _, item in ipairs(self.chat.context_items) do
                item.opts = item.opts or {}
                if item.id and is_hidden(item.id) then
                    if item.opts.visible ~= false then
                        hidden[item.id] = true
                    end
                    item.opts.visible = false
                elseif
                    item.id
                    and item.opts.visible == false
                    and user_controlled(item.id)
                    and not grouped_tools[item.id]
                then
                    item.opts.visible = true
                    restored[#restored + 1] = item.id
                end
            end
            if args.lines and (next(hidden) or #restored > 0) then
                restore_context(args.lines, self.chat, Context.HEADER, hidden, restored)
            end
            return restore_lines(self, args)
        end
    end

    local render = Title.render
    function Title.render(bufnr)
        local metadata = _G.codecompanion_chat_metadata[bufnr]
        if metadata then
            local chat = Chat.buf_get_chat(bufnr)
            if metadata.adapter.type == "acp" then
                local mode = metadata.config_options and metadata.config_options.mode
                metadata.agent_badge = mode and ("Agent · " .. (mode.name or mode.current)) or "Agent"
            elseif chat and chat.tool_registry:loaded() then
                local label = approval_labels[Approvals:get_mode(bufnr)]
                metadata.agent_badge = label and ("Agent tools · " .. label) or "Agent tools"
            else
                metadata.agent_badge = nil
            end
        end
        return render(bufnr)
    end

    -- Coalesce registry changes into one redraw of the affected winbar.
    local pending = {}
    local function refresh(bufnr)
        if pending[bufnr] then
            return
        end
        pending[bufnr] = true
        vim.schedule(function()
            pending[bufnr] = nil
            if vim.api.nvim_buf_is_valid(bufnr) then
                local chat = Chat.buf_get_chat(bufnr)
                if chat then
                    Title.refresh(chat.ui)
                end
            end
        end)
    end

    for _, method in ipairs({ "set_mode", "reset" }) do
        local original = Approvals[method]
        Approvals[method] = function(self, bufnr, ...)
            original(self, bufnr, ...)
            refresh(bufnr)
        end
    end

    for _, method in ipairs({ "remove_group", "clear" }) do
        local original = ToolRegistry[method]
        ToolRegistry[method] = function(self, ...)
            original(self, ...)
            refresh(self.chat.bufnr)
        end
    end

    vim.api.nvim_create_autocmd("User", {
        pattern = "CodeCompanionChatToolAdded",
        callback = function(event)
            refresh(event.data.bufnr)
        end,
    })
end

return M
