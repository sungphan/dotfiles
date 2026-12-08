return function(opts)
    local dooing = require("dooing")
    dooing.setup(opts)

    local state = require("dooing.state")
    local get_git_root = state.get_git_root
    local get_project_todo_path = state.get_project_todo_path
    local requested_root
    local function active_project_path()
        if state.current_context ~= "global" then
            return state.current_save_path
        end
    end

    -- shortcut: Dooing has no project-root option, use it if upstream adds one.
    state.get_git_root = function()
        if requested_root then
            return requested_root
        end
        local path = active_project_path()
        if path then
            return vim.fs.dirname(path)
        end
        return get_git_root()
    end
    state.get_project_todo_path = function()
        local path = active_project_path()
        if path and vim.fs.dirname(path) == state.get_git_root() then
            return path
        end
        return get_project_todo_path()
    end

    local function in_project(root, action, ...)
        local previous_root = requested_root
        requested_root = root
        local ok, result = pcall(action, ...)
        requested_root = previous_root
        if not ok then
            error(result, 0)
        end
        return result
    end

    local create_project_todo = dooing.create_project_todo
    dooing.create_project_todo = function(path, filename)
        -- The filename prompt can outlive a switch to another project.
        return in_project(vim.fs.dirname(path), create_project_todo, path, filename)
    end

    vim.api.nvim_create_user_command("DooingLocal", function()
        local root = vim.fs.root(require("helper.project").directory(), ".git")
        if not root then
            vim.notify(
                "Open a file in a Git repository to view project todos",
                vim.log.levels.WARN,
                { title = "Dooing" }
            )
            return
        end
        in_project(root, dooing.open_project_todo)
    end, { desc = "Open todos for the current file's project" })
end
