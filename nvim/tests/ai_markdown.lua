vim.opt.rtp:prepend(vim.fn.getcwd())
local plugins = vim.env.SUNGP_TEST_PLUGIN_ROOT or (vim.fn.stdpath("data") .. "/lazy")
vim.opt.rtp:prepend(plugins .. "/render-markdown.nvim")
vim.treesitter.language.register("markdown", "codecompanion")
require("integrations.codecompanion")

local buf = vim.api.nvim_create_buf(false, true)
vim.api.nvim_set_current_buf(buf)
vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "# Initial reply", "", "", "" })
vim.api.nvim_win_set_cursor(0, { 4, 0 })
vim.bo[buf].filetype = "codecompanion"
local other_chat = vim.api.nvim_create_buf(false, true)
vim.bo[other_chat].filetype = "codecompanion"
local big = vim.api.nvim_create_buf(true, false)
vim.b[big].bigfile = true
vim.bo[big].filetype = "markdown"
vim.cmd.runtime("plugin/render-markdown.lua")
require("integrations.render-markdown")
local manager = require("render-markdown.core.manager")
assert(manager.attached(other_chat), "renderer missed a chat opened before loading")
assert(not manager.attached(big), "loading the renderer attached it to a protected buffer")
vim.api.nvim_exec_autocmds("FileType", { buffer = big })
assert(not manager.attached(big), "a later FileType event attached to a protected buffer")
local ns = require("render-markdown.core.ui").ns
local config = require("render-markdown.state").get(buf)

local function rendered(row)
    return #vim.api.nvim_buf_get_extmarks(buf, ns, { row, 0 }, { row, -1 }, {}) > 0
end

local function fire(event, data)
    vim.api.nvim_exec_autocmds("User", { pattern = "CodeCompanion" .. event, data = data })
end

assert(
    vim.wait(1500, function()
        return rendered(0)
    end),
    "Markdown renderer did not attach to the chat"
)
fire("RequestStreaming", { bufnr = buf, interaction = "chat" })
assert(config.enabled, "streaming disabled Markdown in the chat")
vim.api.nvim_buf_set_lines(buf, 2, 3, false, { "## Streamed reply" })
vim.api.nvim_exec_autocmds("TextChanged", { buffer = buf })
assert(
    vim.wait(1500, function()
        return rendered(2)
    end),
    "streamed heading was not rendered in the open chat"
)

for i = 1, 8 do
    local latest = i == 8 and "## Latest streamed heading" or ""
    vim.api.nvim_buf_set_lines(buf, 4, -1, false, { "", "## More streamed reply " .. i, "", latest, "" })
    vim.api.nvim_exec_autocmds("TextChanged", { buffer = buf })
    vim.wait(15, function()
        return false
    end, 5)
end
assert(
    vim.wait(400, function()
        return rendered(7)
    end),
    "rapid chunks left the latest streamed heading unrendered"
)

vim.api.nvim_buf_set_lines(buf, 9, -1, false, { "", "## Finished reply", "", "" })
fire("ChatDone", { bufnr = buf })
assert(
    vim.wait(1500, function()
        return rendered(10)
    end),
    "final heading was not rendered at the end of the turn"
)

require("render-markdown").buf_disable()
fire("ChatDone", { bufnr = buf })
assert(not config.enabled, "finishing a turn re-enabled manually disabled Markdown")
print("PASS Markdown renders during streaming and refreshes when the chat turn ends")
