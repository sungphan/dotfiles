-- Agent skills (SKILL.md folders) for every CodeCompanion adapter.
--
-- CodeCompanion's built-in /skills only works with HTTP adapters, because it
-- loads skills through its own tools. ACP agents (Codex, Claude Code,
-- Antigravity) can read files themselves and usually know their own skills,
-- so for them a short instruction that names the skill and its SKILL.md path
-- is enough, and costs almost no context.
local M = {}

-- HTTP chat skill discovery only advertises a path. Rules include the full text.
local tooling_types = {
    javascript = true, javascriptreact = true, typescript = true, typescriptreact = true,
    python = true, vue = true, svelte = true, astro = true,
}

function M.rules()
    return tooling_types[vim.bo.filetype] and { "default", "project_tooling" } or { "default" }
end

-- Extra skill folders on top of CodeCompanion's defaults
-- (~/.agents/skills, ~/.claude/skills, .claude/skills, ...).
M.extra_dirs = {
    "~/.codex/skills",
    "~/.claude-personal/skills",
    ".codex/skills",
    ".agents/skills",
}

---@return string[]
function M.dirs()
    local dirs = {
        "~/.config/codecompanion/skills",
        "~/.agents/skills",
        "~/.claude/skills",
    }
    vim.list_extend(dirs, M.extra_dirs)
    -- Project folders last: a project skill overrides a personal one.
    vim.list_extend(dirs, { ".codecompanion/skills", ".claude/skills" })
    return dirs
end

---@return { name: string, description: string, path: string }[]
function M.list()
    local ok, skills = pcall(require, "codecompanion.skills")
    if not ok then
        return {}
    end
    return skills.list()
end

---Instruction an agent can act on without CodeCompanion's skill tools.
---@param skill { name: string, path: string }
---@return string
function M.instruction(skill)
    return string.format(
        "Use the `%s` skill: read %s and follow its instructions for this task.",
        skill.name,
        vim.fn.fnamemodify(skill.path, ":~")
    )
end

---Add a skill to a chat in the way its adapter understands.
---@param chat CodeCompanion.Chat
---@param skill { name: string, path: string }
function M.add_to_chat(chat, skill)
    local ok, cc_skills = pcall(require, "codecompanion.skills")
    if ok and cc_skills.available_for(chat) then
        cc_skills.add_to_chat(chat, cc_skills.resolve({ skill.name }))
        return
    end
    chat.prompt:add({ content = M.instruction(skill) })
end

---Pick a skill with a SKILL.md preview.
---@param on_choice fun(skill: { name: string, description: string, path: string })
function M.pick(on_choice)
    local skills = M.list()
    if #skills == 0 then
        vim.notify("No skills found (needs the yaml Treesitter parser and SKILL.md folders)", vim.log.levels.WARN)
        return
    end

    local ok, snacks = pcall(require, "snacks")
    if ok and snacks.picker then
        local items = {}
        for _, skill in ipairs(skills) do
            table.insert(items, {
                text = skill.name .. " " .. skill.description,
                file = skill.path,
                skill = skill,
            })
        end
        snacks.picker({
            title = "Skills",
            items = items,
            preview = "file",
            layout = { preset = "default" },
            format = function(item)
                return {
                    { item.skill.name, "SnacksPickerLabel" },
                    { "  " },
                    { item.skill.description, "Comment" },
                }
            end,
            confirm = function(picker, item)
                picker:close()
                if item then
                    vim.schedule(function()
                        on_choice(item.skill)
                    end)
                end
            end,
        })
        return
    end

    vim.ui.select(skills, {
        prompt = "Skill",
        format_item = function(skill)
            return skill.name .. " — " .. skill.description
        end,
    }, function(skill)
        if skill then
            on_choice(skill)
        end
    end)
end

---Slash command callback: `/skill` in any chat buffer.
---@param chat CodeCompanion.Chat
function M.slash_command(chat)
    M.pick(function(skill)
        M.add_to_chat(chat, skill)
    end)
end

return M
