local M = {}

function M.open(cwd)
    local snacks = require("snacks")
    local opts = { cwd = cwd }
    local renderer = vim.api.nvim_get_runtime_file("lua/integrations/lazygit-delta.yml", false)[1]
    if not renderer or vim.fn.executable("delta") ~= 1 then
        return snacks.lazygit(opts)
    end

    local version = vim.fn.system({ "lazygit", "--version" }):match("version=(%d+%.%d+%.%d+)")
    if not version or vim.version.lt(version, "0.66.0") then
        return snacks.lazygit(opts)
    end

    local files = vim.split(vim.env.LG_CONFIG_FILE or "", ",", { plain = true, trimempty = true })
    if #files == 0 then
        local dir = vim.fn.systemlist({ "lazygit", "-cd" })[1]
        if vim.v.shell_error == 0 and dir then
            local config = vim.fs.joinpath(dir, "config.yml")
            if vim.fn.filereadable(config) == 1 then
                files[1] = config
            end
        end
    end
    local theme = vim.fs.joinpath(vim.fn.stdpath("cache"), "lazygit-theme.yml")
    vim.fn.mkdir(vim.fs.dirname(theme), "p")
    -- Personal renderers override the bundled defaults. Snacks supplies the remote editor.
    files = vim.tbl_filter(function(file)
        return file ~= theme and file ~= renderer
    end, files)
    table.insert(files, 1, renderer)
    files[#files + 1] = theme
    opts.theme_path = theme
    opts.env = { LG_CONFIG_FILE = table.concat(files, ",") }
    return snacks.lazygit(opts)
end

return M
