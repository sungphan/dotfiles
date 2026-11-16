local opt = vim.opt

-- The machine-local profile is loaded before this file. Keep the fast profile
-- opt-in so capable machines retain the full UI/LSP experience.
vim.g.sungp_low_spec = vim.g.sungp_low_spec == true
if vim.g.sungp_animations == nil then
    vim.g.sungp_animations = false
end
if vim.g.sungp_breadcrumbs == nil then
    vim.g.sungp_breadcrumbs = not vim.g.sungp_low_spec
end

-- Neovim 0.12's built-in message/cmdline UI (ui2, still experimental upstream)
-- instead of noice.nvim. On by default; set `vim.g.sungp_ui2 = false` in
-- local.lua to go back to noice. The cmdline stays at the bottom (no floating
-- popup), 'cmdheight' is 0 and messages show in a small transient window;
-- `g<` / :messages open the pager. Older Neovim falls back to noice.
vim.g.sungp_ui2 = vim.g.sungp_ui2 ~= false
if vim.g.sungp_ui2 then
    local ok, ui2 = pcall(require, "vim._core.ui2")
    if ok then
        ui2.enable({ msg = { targets = "msg" } })
        vim.o.cmdheight = 0
    else
        vim.g.sungp_ui2 = false -- older Neovim: keep noice
    end
end

-- This configuration does not use the legacy Node, Perl, or Ruby remote
-- providers. Disabling them avoids platform-specific health warnings and
-- does not affect regular Lua plugins or external formatters/LSP servers.
vim.g.loaded_node_provider = 0
vim.g.loaded_perl_provider = 0
vim.g.loaded_ruby_provider = 0

-- Neovim 0.12 supplies modern Lua mappings for Markdown headings. Disable the
-- older Vimscript duplicates to avoid conflicting mappings.
vim.g.no_markdown_maps = 1

local path_separator = vim.fn.has("win32") == 1 and ";" or ":"

local function prepend_path(directory)
    if directory and vim.fn.isdirectory(directory) == 1 then
        local path_entries = vim.split(vim.env.PATH or "", path_separator, { plain = true, trimempty = true })
        local normalized_directory = directory:gsub("\\", "/"):gsub("/+$", "")
        if vim.fn.has("win32") == 1 then
            normalized_directory = normalized_directory:lower()
        end

        local remaining_entries = {}
        for _, entry in ipairs(path_entries) do
            local normalized_entry = entry:gsub("\\", "/"):gsub("/+$", "")
            if vim.fn.has("win32") == 1 then
                normalized_entry = normalized_entry:lower()
            end
            if normalized_entry ~= normalized_directory then
                table.insert(remaining_entries, entry)
            end
        end

        vim.env.PATH = directory
        if #remaining_entries > 0 then
            vim.env.PATH = vim.env.PATH .. path_separator .. table.concat(remaining_entries, path_separator)
        end
    end
end

local function prepend_node_directory()
    local candidates = {}
    if vim.env.NVM_SYMLINK then
        table.insert(candidates, vim.env.NVM_SYMLINK)
    end
    if vim.env.NVM_HOME then
        table.insert(candidates, vim.env.NVM_HOME .. "/current")
    end

    for _, directory in ipairs(candidates) do
        local node = directory .. (vim.fn.has("win32") == 1 and "/node.exe" or "/node")
        if vim.fn.filereadable(node) == 1 then
            prepend_path(directory)
            return
        end
    end
end

-- Mason owns the configured LSP/formatter/linter executables. Put its bin
-- directory on PATH before any lazy plugin event so first-save formatting and
-- linting work even when Mason's UI plugin has not been loaded yet.
local mason_bin = vim.fn.stdpath("data") .. "/mason/bin"
vim.fn.mkdir(mason_bin, "p")
prepend_path(mason_bin)

if vim.fn.has("mac") == 1 then
    -- GUI launches may not inherit the package manager's shell PATH.
    for _, directory in ipairs({ "/usr/local/bin", "/opt/local/bin", "/opt/homebrew/bin" }) do
        prepend_path(directory)
    end
    prepend_path(vim.fn.stdpath("config") .. "/bin")
end

prepend_path(vim.env.UV_PYTHON_BIN_DIR)

if vim.fn.has("win32") == 1 then
    local scoop_home = vim.env.SCOOP or vim.fn.expand("~/scoop")

    -- Prefer the active NVM4W link when it exists. Do not override another
    -- Node manager or a user-selected runtime on machines without NVM4W.
    prepend_node_directory()

    prepend_path(scoop_home .. "/apps/go/current/bin")
    prepend_path(scoop_home .. "/apps/maven/current/bin")
    prepend_path(scoop_home .. "/apps/imagemagick/current")

    -- Volta exposes tree-sitter through a shim that fails when nvim-treesitter
    -- runs it from a downloaded grammar project. Prefer the real executable.
    local volta_tree_sitter = vim.env.LOCALAPPDATA
        and vim.env.LOCALAPPDATA .. "/Volta/tools/image/packages/tree-sitter-cli"
    if volta_tree_sitter and vim.fn.isdirectory(volta_tree_sitter) == 1 then
        prepend_path(volta_tree_sitter)
    end

    if not vim.env.JAVA_HOME then
        for _, name in ipairs({ "temurin25-jdk", "temurin21-jdk" }) do
            local jdk = scoop_home .. "/apps/" .. name .. "/current"
            if vim.fn.isdirectory(jdk) == 1 then
                vim.env.JAVA_HOME = jdk
                break
            end
        end
    end
    if vim.env.JAVA_HOME then
        prepend_path(vim.env.JAVA_HOME .. "/bin")
    end
end

prepend_path(mason_bin)
if vim.fn.has("win32") == 0 then
    prepend_path(vim.env.UV_TOOL_BIN_DIR or vim.fn.expand("~/.local/bin"))
    prepend_path((vim.env.VOLTA_HOME or vim.fn.expand("~/.volta")) .. "/bin")
    prepend_path(vim.fn.stdpath("data") .. "/nvim-config/toolchain/node_modules/tree-sitter-cli")
else
    prepend_path(vim.env.UV_TOOL_BIN_DIR)
end

-- Keep installer-managed runtimes ahead of other package-manager shims.
local toolchain_paths = vim.g.sungp_toolchain_paths or {}
for index = #toolchain_paths, 1, -1 do
    prepend_path(toolchain_paths[index])
end

-- No plugin in this config is a Python remote plugin. Without an explicit
-- host, the first `has('python3')` (run by the built-in Python ftplugin) probes
-- the system interpreter synchronously, which cost ~85 ms when opening the
-- first .py file. Set vim.g.python3_host_prog in config.local to re-enable it.
if vim.g.python3_host_prog == nil then
    vim.g.loaded_python3_provider = 0
end

opt.number = true
opt.relativenumber = true
opt.cursorline = true
opt.cursorcolumn = false
opt.termguicolors = true
opt.winborder = "rounded"
opt.signcolumn = "yes"
opt.laststatus = 3
opt.scrolloff = 4
opt.sidescrolloff = 4
opt.list = false
opt.mouse = "a"
opt.showmode = false
opt.fillchars:append({
    eob = " ",
    fold = " ",
    foldopen = "",
    foldclose = "",
    foldsep = " ",
})

opt.autoindent = true
opt.smartindent = true
opt.expandtab = true
opt.tabstop = 4
opt.shiftwidth = 4
opt.softtabstop = 4
opt.smarttab = true

opt.ignorecase = true
opt.smartcase = true
opt.incsearch = true
opt.hlsearch = true

opt.encoding = "utf-8"
opt.hidden = true
opt.updatetime = 400
opt.timeoutlen = 600
opt.ttimeoutlen = 10
opt.redrawtime = 1500
opt.synmaxcol = 400
opt.confirm = true
opt.completeopt = { "menu", "menuone", "noselect" }
opt.pumheight = 12
opt.winblend = 0
opt.pumblend = 0

if vim.fn.has("win32") == 1 then
    opt.clipboard = "unnamed"
    if vim.fn.executable("pwsh") == 1 then
        opt.shell = "pwsh"
        opt.shellcmdflag = "-NoLogo -NoProfile -Command"
        opt.shellxquote = ""
    end
else
    opt.clipboard = "unnamedplus"
end

opt.backup = false
opt.writebackup = true
opt.swapfile = true
opt.undofile = true

opt.splitright = true
opt.splitbelow = true
opt.splitkeep = "screen"

opt.foldlevel = 99
opt.foldmethod = "manual"

if vim.g.sungp_low_spec then
    opt.relativenumber = false
    opt.updatetime = 800
    opt.timeoutlen = 400
    opt.redrawtime = 800
    opt.synmaxcol = 200
end
