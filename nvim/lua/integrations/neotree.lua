local neotree = require("neo-tree")

neotree.setup({
    close_if_last_window = true,
    popup_border_style = "rounded",
    event_handlers = {
        {
            event = "neo_tree_window_after_open",
            handler = function(args)
                vim.wo[args.winid][0].cursorcolumn = false
                vim.wo[args.winid][0].cursorline = true
            end,
        },
    },
    default_component_configs = {
        indent = {
            indent_size = 2,
            padding = 1,
            with_markers = true,
            indent_marker = "│",
            last_indent_marker = "╰",
        },
    },
    filesystem = {
        -- The default "auto" still scans synchronously on the initial open.
        async_directory_scan = "always",
        filtered_items = { visible = true, hide_dotfiles = false },
        follow_current_file = { enabled = true },
    },
})
