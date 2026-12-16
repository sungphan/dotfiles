local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"

if not vim.uv.fs_stat(lazypath) then
    local lockfile = vim.fn.stdpath("config") .. "/lazy-lock.json"
    local lock = vim.json.decode(table.concat(vim.fn.readfile(lockfile), "\n"))
    local commit = assert(lock["lazy.nvim"] and lock["lazy.nvim"].commit, "lazy.nvim is missing from " .. lockfile)
    vim.fn.mkdir(vim.fs.dirname(lazypath), "p")
    local checkout = assert(vim.uv.fs_mkdtemp(lazypath .. ".XXXXXX"))
    local output = vim.fn.system({
        "git",
        "clone",
        "--filter=blob:none",
        "--no-checkout",
        "https://github.com/folke/lazy.nvim.git",
        checkout,
    })
    if vim.v.shell_error == 0 then
        output = vim.fn.system({ "git", "-C", checkout, "checkout", "--detach", commit })
    end
    if vim.v.shell_error ~= 0 then
        vim.fn.delete(checkout, "rf")
        error("Failed to install lazy.nvim:\n" .. output)
    end
    local installed, err = vim.uv.fs_rename(checkout, lazypath)
    if not installed then
        vim.fn.delete(checkout, "rf")
        if not vim.uv.fs_stat(lazypath) then
            error("Failed to place lazy.nvim: " .. tostring(err))
        end
    end
end

vim.opt.runtimepath:prepend(lazypath)

require("lazy").setup({
    lockfile = vim.g.sungp_install_lockfile,
    spec = {
        { import = "plugins" },
    },
    defaults = {
        lazy = true,
        version = false,
    },
    install = {
        colorscheme = { "kanagawa", "catppuccin", "habamax" },
    },
    checker = {
        enabled = false,
    },
    change_detection = {
        notify = false,
    },
    ui = {
        border = "rounded",
    },
    rocks = {
        enabled = false,
    },
    performance = {
        cache = {
            enabled = true,
        },
        rtp = {
            disabled_plugins = vim.g.sungp_low_spec
                    and {
                        "2html_plugin",
                        "getscript",
                        "getscriptPlugin",
                        "gzip",
                        "logipat",
                        "matchit",
                        "matchparen",
                        "netrwPlugin",
                        "rrhelper",
                        "spellfile_plugin",
                        "tarPlugin",
                        "tohtml",
                        "tutor",
                        "vimball",
                        "vimballPlugin",
                        "zip",
                        "zipPlugin",
                    }
                -- Archive viewers and the remote-plugin host are unused
                -- (no Python/Ruby/Node remote plugins); netrw and matchit stay.
                or { "gzip", "rplugin", "tarPlugin", "tohtml", "tutor", "zipPlugin" },
        },
    },
})

require("config.theme").load()
