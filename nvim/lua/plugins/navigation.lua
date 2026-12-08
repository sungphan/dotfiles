return {
    {
        -- One set of keys across Neovim windows and tmux panes. tmux checks the
        -- pane option @pane-is-vim (set by the tmux backend) instead of running
        -- `ps` on every Alt+h/j/k/l. Must not be lazy-loaded: tmux only learns
        -- that a pane runs Neovim once the plugin has loaded.
        "smart-splits-nvim/smart-splits.nvim",
        version = "^3.0.0",
        lazy = false,
        dependencies = {
            { "smart-splits-nvim/backend-tmux", main = "smart-splits-backend-tmux", opts = {} },
        },
        config = function()
            local ss = require("smart-splits")
            ss.setup({
                -- Same as tmux's select-pane: wrap to the far side at the edge.
                move = { at_edge = "wrap" },
                mux = {
                    backend = { "smart-splits-backend-tmux" },
                    warn_if_unusable = false, -- fine outside tmux
                },
                log = { file = false },
            })

            local map = vim.keymap.set
            -- Override the plain <C-w> fallbacks in config/keymaps.lua.
            map({ "n", "t" }, "<A-h>", ss.move_cursor_left, { desc = "Window Left (Neovim / tmux)" })
            map({ "n", "t" }, "<A-j>", ss.move_cursor_down, { desc = "Window Down (Neovim / tmux)" })
            map({ "n", "t" }, "<A-k>", ss.move_cursor_up, { desc = "Window Up (Neovim / tmux)" })
            map({ "n", "t" }, "<A-l>", ss.move_cursor_right, { desc = "Window Right (Neovim / tmux)" })

            -- Resize by direction; at Neovim's outer edge the tmux pane resizes.
            map("n", "<C-Left>", ss.resize_left, { desc = "Resize Left" })
            map("n", "<C-Down>", ss.resize_down, { desc = "Resize Down" })
            map("n", "<C-Up>", ss.resize_up, { desc = "Resize Up" })
            map("n", "<C-Right>", ss.resize_right, { desc = "Resize Right" })

            map("n", "<leader>wh", ss.swap_buf_left, { desc = "Window: Swap Left" })
            map("n", "<leader>wj", ss.swap_buf_down, { desc = "Window: Swap Down" })
            map("n", "<leader>wk", ss.swap_buf_up, { desc = "Window: Swap Up" })
            map("n", "<leader>wl", ss.swap_buf_right, { desc = "Window: Swap Right" })
        end,
    },
    {
        "cbochs/grapple.nvim",
        keys = {
            {
                "<leader>fm",
                function()
                    require("grapple").toggle()
                end,
                desc = "Find: Toggle File Mark",
            },
            {
                "<leader>fM",
                function()
                    require("grapple").toggle_tags()
                end,
                desc = "Find: Marked Files",
            },
            {
                "<leader>f1",
                function()
                    require("grapple").select({ index = 1 })
                end,
                desc = "Find: Mark 1",
            },
            {
                "<leader>f2",
                function()
                    require("grapple").select({ index = 2 })
                end,
                desc = "Find: Mark 2",
            },
            {
                "<leader>f3",
                function()
                    require("grapple").select({ index = 3 })
                end,
                desc = "Find: Mark 3",
            },
            {
                "<leader>f4",
                function()
                    require("grapple").select({ index = 4 })
                end,
                desc = "Find: Mark 4",
            },
        },
        dependencies = {
            "nvim-tree/nvim-web-devicons",
        },
        config = function()
            require("integrations.grapple")
        end,
    },
}
