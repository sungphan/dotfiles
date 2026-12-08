local M = require("helper.utils")
local bufferline = M.safe_require("bufferline")
if bufferline then
    bufferline.setup({
        highlights = function()
            local highlights = {
                background = { bg = "none" },
                fill = { bg = "none" },
            }
            if not vim.api.nvim_get_hl(0, { name = "Normal", link = false }).bg then
                local bg = vim.api.nvim_get_hl(0, { name = "CursorLine", link = false }).bg
                    or vim.api.nvim_get_hl(0, { name = "NormalFloat", link = false }).bg
                local fg = bg and string.format("#%06x", bg) or "#1e1e2e"
                highlights.separator = { fg = fg }
                highlights.separator_visible = { fg = fg }
                highlights.separator_selected = { fg = fg }
            end
            return highlights
        end,
        options = {
            style_preset = {
                bufferline.style_preset.no_italic,
                bufferline.style_preset.no_bold,
            },
            indicator = { icon = "▎", style = "icon" },
            buffer_close_icon = "󰅖",
            modified_icon = "●",
            close_icon = "",
            left_trunc_marker = "",
            right_trunc_marker = "",
            hover = {
                enabled = true,
                delay = 200,
                reveal = { "close" },
            },
            separator_style = "slope",
            always_show_bufferline = true,
            diagnostics = "nvim_lsp",
            numbers = "ordinal",
            diagnostics_indicator = function(count, level, diagnostics_dict, context)
                local s = " "
                for n, c in pairs(diagnostics_dict) do
                    local sym = n == "error" and " " or (n == "warning" and " " or " ")
                    s = s .. c .. sym
                end
                return vim.trim(s)
            end,
            offsets = {
                {
                    filetype = "neo-tree",
                    text = "File Explorer",
                    highlight = "Directory",
                    separator = true,
                    text_align = "center",
                },
            },
            groups = {
                items = {
                    require("bufferline.groups").builtin.pinned:with({ icon = "󰐃 " }),
                },
            },
        },
    })
end
