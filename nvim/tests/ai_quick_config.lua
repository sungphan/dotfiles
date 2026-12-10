vim.opt.rtp:prepend(vim.fn.getcwd())
local settings = require("integrations.ai_quick_config")
local quick = require("integrations.ai_quick")
local fixture = vim.fn.tempname() .. "-quick-config"
settings.state_file = fixture .. "/choice.json"
local original_input, original_select = vim.ui.input, vim.ui.select
local original_system, original_executable = vim.system, vim.fn.executable
local original_notify = vim.notify
local notifications = {}
vim.notify = function(message)
    notifications[#notifications + 1] = message
end
assert(settings.get() == nil, "first use silently chooses an account")
assert(settings.save({ kind = "CLI", name = "claude_personal", model = "my-model", secret = "do-not-save" }))
assert(not table.concat(vim.fn.readfile(settings.state_file)):find("do-not-save", 1, true))
package.loaded["integrations.ai_quick_config"] = nil
settings = require("integrations.ai_quick_config")
settings.state_file = fixture .. "/choice.json"
assert(settings.get().name == "claude_personal" and settings.get().model == "my-model", "selection not persisted")
local rename = vim.uv.fs_rename
vim.uv.fs_rename = function()
    return nil, "simulated rename failure"
end
local saved = settings.save({ kind = "CLI", name = "codex" })
vim.uv.fs_rename = rename
assert(not saved and settings.get().model == "my-model", "failed save replaced the previous selection")
assert(#vim.fn.readdir(fixture) == 1, "failed save left a temporary file")
vim.fn.writefile({ "broken json" }, settings.state_file)
assert(settings.get() == nil, "invalid saved settings silently choose an account")
assert(not pcall(settings.save, { kind = "CLI", name = "unrelated" }))

package.loaded["codecompanion.config"] = {
    interactions = {
        cli = {
            agents = {
                claude_personal = {
                    cmd = "env",
                    args = { "-u", "ANTHROPIC_API_KEY", "CLAUDE_CONFIG_DIR=/personal", "claude" },
                },
            },
        },
    },
}
local personal = { kind = "CLI", name = "claude_personal", model = "my-model" }
local command = quick.command("claude", personal)
assert(command[1] == "env" and vim.tbl_contains(command, "CLAUDE_CONFIG_DIR=/personal"), "personal launcher lost")
assert(vim.tbl_contains(command, "ANTHROPIC_API_KEY") and vim.tbl_contains(command, "my-model"))
assert(vim.tbl_contains(quick.command("codex", { kind = "CLI", name = "codex", model = "codex-model" }), "codex-model"))
vim.g.sungp_ai_quick_model = "legacy-model"
assert(
    not vim.tbl_contains(quick.command("codex", { kind = "CLI", name = "codex" }), "legacy-model"),
    "default inherits stale override"
)
vim.g.sungp_ai_quick_model = nil

local chat = {
    adapter = { name = "claude_personal", type = "acp" },
    acp_connection = {
        get_models = function()
            return { currentModelId = "selected-model", availableModels = { { modelId = "selected-model" } } }
        end,
    },
}
assert(settings.from_chat(chat).model == "selected-model")
assert(settings.from_chat(nil) == nil)
assert(settings.from_chat({ adapter = { type = "acp", name = "unsupported" } }) == nil)
assert(settings.from_chat({ adapter = { type = "acp", name = "codex" } }) == nil)
package.loaded["codecompanion.interactions.chat"] = {
    buf_get_chat = function(buf)
        assert(buf == 0, "picker reads a different chat")
        return chat
    end,
}
package.loaded["integrations.ai_adapters"] = {
    catalog = function()
        return {
            { kind = "HTTP", name = "anthropic", label = "Missing key", available = false },
            { kind = "CLI", name = "claude_personal", label = "Personal", available = true },
            { kind = "HTTP", name = "openai", label = "OpenAI", available = true },
        }
    end,
}
vim.ui.select = function(items, _, callback)
    assert(#items == 3, "unavailable providers remain in the Quick AI picker")
    callback(items[1])
end
settings.pick()
assert(settings.get().name == "claude_personal" and settings.get().model == "selected-model")
chat.acp_connection.get_models = function()
    return { currentModelId = "later-model" }
end
assert(settings.get().model == "selected-model", "snapshot follows later chat changes")
local cli_step = 0
vim.ui.select = function(items, _, callback)
    cli_step = cli_step + 1
    callback(items[2])
end
vim.ui.input = function(_, callback)
    callback("custom-personal-model")
end
settings.pick()
assert(
    cli_step == 2 and settings.get().name == "claude_personal" and settings.get().model == "custom-personal-model",
    "manual CLI model not saved"
)
local previous = table.concat(vim.fn.readfile(settings.state_file))
vim.ui.select = function(_, _, callback)
    callback(nil)
end
settings.pick()
assert(table.concat(vim.fn.readfile(settings.state_file)) == previous, "cancel changes selection")

package.loaded["codecompanion.adapters"] = {
    resolve = function(choice)
        return {
            name = type(choice) == "table" and choice.name or choice,
            type = "http",
            schema = { model = { default = type(choice) == "table" and choice.model or "default-model" } },
        }
    end,
}
package.loaded["codecompanion.adapters.utils"] = {
    resolve_model = function(adapter)
        return adapter.schema.model.default
    end,
}
package.loaded["codecompanion.adapters.ui"] = {
    list_http_models = function()
        return { { id = "http-model" } }
    end,
}
local step = 0
vim.ui.select = function(items, _, callback)
    step = step + 1
    callback(items[step == 1 and 3 or 2])
end
settings.pick()
assert(settings.get().kind == "HTTP" and settings.get().model == "http-model", "HTTP model picker not reused")
assert(
    settings.from_chat({ adapter = { type = "http", name = "openai", schema = { model = { default = "chat-model" } } } }).model
        == "chat-model"
)

local cancelled, sent = false, 0
package.loaded["codecompanion.interactions.background"] = {
    new = function(args)
        assert(args.adapter.name == "openai" and args.adapter.schema.model.default == "http-model")
        return {
            ask = function(_, messages, opts)
                sent = sent + 1
                assert(messages[1].content == "question" and #messages == 1, "chat history included")
                opts.on_done({ output = { content = "answer" } })
                return {
                    cancel = function()
                        cancelled = true
                    end,
                }
            end,
        }
    end,
}
local view = quick.run("question")
assert(vim.wait(1000, function()
    return vim.api.nvim_buf_get_lines(view.buf, 0, 1, false)[1] == "answer"
end))
assert(vim.api.nvim_win_get_config(view.win).title[1][1]:find("http-model", 1, true), "popup hides model")
vim.fn.maparg("q", "n", false, true).callback()
assert(not cancelled and sent == 1, "completed HTTP request cancelled again")
local source_win = vim.api.nvim_get_current_win()
local source_buf = vim.api.nvim_get_current_buf()
local other = vim.api.nvim_create_buf(true, false)
vim.api.nvim_buf_set_lines(other, 0, -1, false, { "other file" })
local original_setreg, copied = vim.fn.setreg, nil
vim.fn.setreg = function(_, value)
    copied = value
end
view = quick.run("question")
assert(vim.wait(1000, function()
    return vim.api.nvim_buf_get_lines(view.buf, 0, 1, false)[1] == "answer"
end))
vim.api.nvim_win_set_buf(source_win, other)
vim.fn.maparg("<CR>", "n", false, true).callback()
assert(copied == "answer", "answer was not copied after switching files")
assert(
    vim.api.nvim_buf_line_count(other) == 1 and vim.api.nvim_buf_get_lines(other, 0, 1, false)[1] == "other file",
    "answer inserted into wrong file"
)
vim.api.nvim_win_set_buf(source_win, source_buf)
view = quick.run("question")
assert(vim.wait(1000, function()
    return vim.api.nvim_buf_get_lines(view.buf, 0, 1, false)[1] == "answer"
end))
vim.fn.maparg("<CR>", "n", false, true).callback()
assert(
    table.concat(vim.api.nvim_buf_get_lines(source_buf, 0, -1, false), "\n"):find("answer", 1, true),
    "unchanged source no longer accepts answers"
)
vim.bo[source_buf].modifiable = false
copied = nil
view = quick.run("question")
assert(vim.wait(1000, function()
    return view.ready
end))
vim.fn.maparg("<CR>", "n", false, true).callback()
assert(copied == "answer", "answer was not copied when the source buffer was unmodifiable")
vim.bo[source_buf].modifiable = true
vim.fn.setreg = original_setreg
vim.api.nvim_buf_delete(other, { force = true })

package.loaded["codecompanion.interactions.background"].new = function()
    return {
        ask = function(_, _, opts)
            opts.on_error({ message = "authentication failed" })
            return { cancel = function() end }
        end,
    }
end
view = quick.run("question")
assert(
    vim.wait(1000, function()
        return table
            .concat(vim.api.nvim_buf_get_lines(view.buf, 0, -1, false), "\n")
            :find("authentication failed", 1, true)
    end),
    "HTTP authentication error is hidden"
)
vim.api.nvim_win_close(view.win, true)

settings.save(personal)
vim.fn.executable = function()
    return 0
end
vim.system = function()
    error("unavailable provider falls back to another CLI")
end
assert(quick.run("question") == nil)
assert(notifications[#notifications]:find("not installed", 1, true))
vim.system, vim.fn.executable = original_system, original_executable
vim.ui.input, vim.ui.select, vim.notify = original_input, original_select, original_notify
vim.fn.delete(fixture, "rf")
print("PASS Quick AI persistence, exact-chat snapshot, model pickers, profile isolation, HTTP and no fallback")
