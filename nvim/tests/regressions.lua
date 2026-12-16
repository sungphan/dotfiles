vim.env.XDG_STATE_HOME = vim.fn.getcwd() .. "/.nvim-data/test-state"
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.o.hidden = true
local function check(name, fn)
    fn()
    print("PASS " .. name)
end
check("restart preserves unsaved buffers and original attachments after window switch", function()
    local source = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_set_current_buf(source)
    vim.api.nvim_buf_set_lines(source, 0, -1, false, { "unsaved" })
    local other = vim.api.nvim_create_buf(true, false)
    local restarted = {}
    local client = { id = 999, name = "test", config = { name = "test" }, attached_buffers = { [source] = true } }
    function client:stop()
        self.stopped = true
    end
    function client:is_stopped()
        return self.stopped
    end
    local get, start = vim.lsp.get_clients, vim.lsp.start
    vim.lsp.get_clients = function()
        return { client }
    end
    vim.lsp.start = function(_, opts)
        restarted[#restarted + 1] = opts.bufnr
    end
    require("helper.lsp").restart()
    require("helper.lsp").restart()
    vim.api.nvim_set_current_buf(other)
    assert(vim.wait(1000, function()
        return #restarted > 0
    end))
    vim.lsp.get_clients, vim.lsp.start = get, start
    assert(#restarted == 1 and restarted[1] == source)
    assert(vim.api.nvim_get_current_buf() == other)
    assert(vim.api.nvim_buf_get_lines(source, 0, -1, false)[1] == "unsaved" and vim.bo[source].modified)
end)
check("terminal setup leaves global shell unchanged", function()
    local names = { "shell", "shellcmdflag", "shellredir", "shellpipe", "shellquote", "shellxquote", "shelltemp" }
    local before = {}
    for _, name in ipairs(names) do
        before[name] = vim.o[name]
    end
    local config, executed
    package.loaded.toggleterm = {
        exec = function(command)
            executed = command
        end,
        setup = function(opts)
            config = opts
        end,
    }
    package.loaded["toggleterm.terminal"] =
        { Terminal = {
            new = function(_, opts)
                return opts
            end,
        } }
    require("integrations.toggleterm")
    for _, name in ipairs(names) do
        assert(vim.o[name] == before[name], name)
    end
    assert(config.size({ direction = "vertical" }) % 1 == 0)
    vim.cmd.TermGitPushF()
    assert(executed == "git push --force-with-lease")
end)
check("Tab accepts what is highlighted: selected item, then Copilot, then first item", function()
    local tab = require("plugins.completion")[1].opts.keymap["<Tab>"]
    local inline = vim.lsp.inline_completion
    local ghost, taken
    vim.lsp.inline_completion = {
        is_enabled = function()
            return true
        end,
        get = function()
            taken = ghost and "copilot" or taken
            return ghost
        end,
    }
    local function press(menu, selected)
        taken = nil
        local cmp = {
            is_visible = function()
                return menu
            end,
            get_selected_item = function()
                return selected and {} or nil
            end,
            accept = function()
                taken = "selected"
                return true
            end,
            select_and_accept = function()
                taken = "first"
                return true
            end,
            hide = function() end,
        }
        for _, step in ipairs(tab) do
            if type(step) == "function" and step(cmp) then
                return taken
            end
        end
        return taken
    end
    ghost = true
    assert(press(true, true) == "selected", "a selected menu item must win over Copilot")
    assert(press(true, false) == "copilot", "unselected menu must not hide the Copilot suggestion")
    assert(press(false, false) == "copilot")
    ghost = false
    assert(press(true, false) == "first", "without Copilot Tab still accepts the first item")
    assert(press(false, false) == nil)
    vim.lsp.inline_completion = inline
end)
check("test debug lazy keys belong to Neotest", function()
    local specs = require("plugins.debug")
    for _, spec in ipairs(specs) do
        for _, key in ipairs(spec.keys or {}) do
            if key[1] == "<leader>nd" or key[1] == "<leader>nD" then
                assert(spec[1] == "nvim-neotest/neotest")
            end
        end
    end
end)
check("Go filetype does not schedule imports on InsertLeave", function()
    local buf = vim.api.nvim_get_current_buf()
    local before = #vim.api.nvim_get_autocmds({ event = "InsertLeave", buffer = buf })
    dofile("after/ftplugin/go.lua")
    assert(#vim.api.nvim_get_autocmds({ event = "InsertLeave", buffer = buf }) == before)
end)
check("saving a new file creates missing parent folders", function()
    require("config.autocmds")
    local dir = vim.fn.tempname()
    local file = dir .. "/cmd/api/main.go"
    vim.cmd.edit(vim.fn.fnameescape(file))
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "package main" })
    vim.cmd.write()
    assert(vim.fn.readfile(file)[1] == "package main")
    vim.cmd.bwipeout({ bang = true })
    vim.fn.delete(dir, "rf")
end)
