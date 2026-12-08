require("render-markdown").setup({
    file_types = { "markdown", "markdown.mdx", "codecompanion" },
    ignore = function(buf)
        return vim.b[buf].bigfile == true
    end,
    heading = {
        width = "block",
        left_pad = 1,
        right_pad = 1,
        sign = false,
    },
    code = {
        width = "block",
        left_pad = 1,
        right_pad = 1,
        border = "thin",
        sign = false,
    },
    dash = {
        width = 0.8,
        left_margin = 0.1,
    },
    pipe_table = {
        preset = "round",
        padding = 1,
    },
    sign = {
        enabled = false,
    },
    latex = {
        enabled = vim.fn.executable("utftex") == 1 or vim.fn.executable("latex2text") == 1,
    },
})

-- The first FileType event can finish before the lazy-loaded renderer is configured.
local manager = require("render-markdown.core.manager")
for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) then
        manager.attach(buf)
    end
end
