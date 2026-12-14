vim.opt.rtp:prepend(vim.fn.getcwd())
vim.opt.rtp:append((vim.env.SUNGP_TEST_PLUGIN_ROOT or (vim.fn.stdpath("data") .. "/lazy")) .. "/codecompanion.nvim")
local fixture = vim.fn.tempname()
local a, b = fixture .. "/a", fixture .. "/a/nested"
vim.fn.mkdir(a .. "/.git", "p")
vim.fn.mkdir(b .. "/.git", "p")
local last, sent, resumed, submit
local cli = {}
local agents = { codex = { resume_args = {} }, claude_personal = { resume_args = {} } }
package.loaded["codecompanion.config"] = {
    can_send_code = function() return true end,
    interactions = { cli = { agents = agents } },
}
package.loaded["codecompanion.utils.context"] = {
    get = function(bufnr)
        return { bufnr = bufnr, path = vim.api.nvim_buf_get_name(bufnr) }
    end,
}
package.loaded["codecompanion.interactions.cli"] = cli
package.loaded["codecompanion.interactions.shared.input"] = {
    is_visible = function() return false end,
    open = function(opts) submit = opts.on_submit end,
}
cli.last_cli = function() return last end
cli.resolve_editor_context = function(text, context)
    if context.is_visual then
        return assert(context.code)
    end
    return text:gsub("#{[a-z]+}", function()
        return require("codecompanion.interactions.shared.editor_context.buffer")
            .new({ buffer_context = context }):cli_render().inline
    end)
end
cli.create = function(opts)
    opts = opts or {}
    local cwd = vim.fn.getcwd()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_name(buf, ("term://%s//%d:fixture"):format(opts.term_cwd or cwd, buf))
    last = {
        bufnr = buf,
        agent_name = opts.agent or "claude_personal",
        ui = { is_visible = function() return false end, open = function() end },
        send = function(_, text) sent = { cwd = cwd, text = text } end,
        focus = function() end,
    }
    if opts.resume then
        resumed = { cwd = cwd, agent = opts.agent }
    end
    vim.api.nvim_exec_autocmds("User", { pattern = "CodeCompanionCLICreated" })
    return last
end

local ok, err = xpcall(function()
    local router = require("integrations.ai_cli")
    router.setup()
    a, b = assert(vim.uv.fs_realpath(a)), assert(vim.uv.fs_realpath(b))
    vim.env.HOME = assert(vim.uv.fs_realpath(fixture))
    local home = cli.create({ term_cwd = "~" })
    assert(router.find(vim.env.HOME) == home, "missing home CLI session")
    assert(not router.find(a), "home session leaked into project")
    vim.fn.mkdir(a .. "/src", "p")
    vim.cmd.cd({ args = { a .. "/src" } })
    assert(require("integrations.ai_project").root() == a, "unnamed buffer missed project root")
    vim.cmd.cd({ args = { a } })
    vim.cmd.edit({ args = { a .. "/source.lua" } })
    local codex = cli.create({ agent = "codex", term_cwd = "~/a" })
    assert(router.find(a) == codex, "missing project CLI session under home")
    router.prompt()
    vim.cmd.edit({ args = { b .. "/source.lua" } })
    router.add_context()
    assert(sent.cwd == b and sent.text:find(b .. "/source.lua", 1, true))
    assert(router.find(a) == codex, "project lookup followed the globally last nested agent")
    submit("Captured in repo A", { bang = true })
    assert(sent.cwd == a and sent.text == "Captured in repo A")
    vim.cmd.edit({ args = { a .. "/source.lua" } })
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "abc", "def" })
    vim.cmd.normal({ args = { "gg0\22jl" }, bang = true })
    assert(vim.fn.mode() == "\22")
    router.add_context()
    assert(sent.cwd == a and sent.text == "ab\nde\n", "CLI did not send the selected rectangle")
    vim.cmd.lcd({ args = { a .. "/src" } })
    vim.cmd.edit({ args = { a .. "/src/config.lua" } })
    router.prompt()
    submit("Read #{buffer}", { bang = true })
    assert(sent.cwd == a and sent.text == "Read @" .. a .. "/src/config.lua")
    cli.create({ agent = "claude_personal" })
    vim.api.nvim_set_current_buf(codex.bufnr)
    vim.cmd.edit({ args = { a .. "/other.lua" } })
    router.resume()
    assert(resumed.cwd == a and resumed.agent == "codex")
    vim.cmd.edit({ args = { b .. "/source.lua" } })
    router.open("codex")
    assert(last.agent_name == "codex" and vim.fn.getcwd() == b, "explicit launch used the editor cwd")
end, debug.traceback)
vim.fn.delete(fixture, "rf")
assert(ok, err)
