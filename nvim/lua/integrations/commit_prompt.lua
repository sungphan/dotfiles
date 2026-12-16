local M = { empty = "No staged changes." }

function M.command(summary)
    return {
        "git",
        "diff",
        "--no-ext-diff",
        "--no-relative",
        "--ignore-submodules=none",
        "--no-color",
        "--staged",
        "--raw",
        summary and "--stat=100,70,50" or "--patch",
    }
end

-- Git puts raw status records before the patch or stat.
function M.render(result, summary)
    if result.code ~= 0 then
        return nil, "Could not read staged changes."
    end
    local stdout = result.stdout or ""
    local start = 1
    while stdout:sub(start, start) == ":" do
        local last = stdout:find("\n", start, true) or #stdout
        if stdout:sub(start, last):match("^[^\t]* U\t") then
            return nil, "Resolve and stage Git conflicts before generating a commit message."
        end
        start = last + 1
    end
    local content = stdout:sub(start):gsub("^\n", "")
    if vim.trim(content) == "" then
        return nil, M.empty
    end
    if #content > 24 * 1024 then
        return nil, "Staged changes are too large.", not summary
    end
    return "Write a concise Conventional Commit message for these staged changes. "
        .. "Output only a subject under 72 characters and an optional short body after a blank line. "
        .. "Omit AI co-author trailers, signatures, generation footers, and watermarks.\n\n"
        .. (summary and "File summary:\n````\n" or "````diff\n")
        .. content
        .. "\n````"
end

return M
