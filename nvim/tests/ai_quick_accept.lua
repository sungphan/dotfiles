vim.opt.rtp:prepend(vim.fn.getcwd())
local quick = require("integrations.ai_quick")
local notify, system, executable = vim.notify, vim.system, vim.fn.executable
vim.notify = function() end
local function enter()
    vim.fn.maparg("<CR>", "n", false, true).callback()
end
local accepted
local callbacks
local cancelled = 0
package.loaded["codecompanion.adapters"] = {
    resolve = function()
        return { type = "http" }
    end,
}
package.loaded["codecompanion.interactions.background"] = {
    new = function()
        return {
            ask = function(_, _, opts)
                callbacks = opts
                return {
                    cancel = function()
                        cancelled = cancelled + 1
                    end,
                }
            end,
        }
    end,
}
local view = quick.run("test", {
    config = { kind = "HTTP", name = "openai" },
    on_accept = function(text)
        accepted = text
    end,
})
enter()
assert(
    vim.api.nvim_win_is_valid(view.win) and accepted == nil and cancelled == 0,
    "Enter accepts pending HTTP response"
)
callbacks.on_done({ output = { content = "complete answer" } })
assert(vim.wait(1000, function()
    return view.ready
end))
enter()
assert(accepted == "complete answer" and not vim.api.nvim_win_is_valid(view.win))
accepted = nil
view = quick.run("test", {
    config = { kind = "HTTP", name = "openai" },
    on_accept = function(text)
        accepted = text
    end,
})
callbacks.on_error({ message = "failed request" })
vim.wait(20)
enter()
assert(accepted == nil and vim.api.nvim_win_is_valid(view.win), "Enter accepts HTTP error")
vim.fn.maparg("q", "n", false, true).callback()
assert(cancelled == 0 and not vim.api.nvim_win_is_valid(view.win), "finished request cancelled again")
view = quick.run("test", { config = { kind = "HTTP", name = "openai" } })
vim.cmd.quit()
assert(cancelled == 1 and not vim.api.nvim_win_is_valid(view.win), ":quit did not cancel pending HTTP request once")
view = quick.run("test", { config = { kind = "HTTP", name = "openai" } })
vim.api.nvim_win_set_buf(view.win, view.origin_buf)
assert(not vim.api.nvim_buf_is_valid(view.buf) and vim.api.nvim_win_is_valid(view.win))
assert(cancelled == 2, "replacing the answer buffer did not cancel pending HTTP request")
vim.api.nvim_win_close(view.win, true)
assert(cancelled == 2, "closing the window cancelled the request again")
print("PASS Enter waits for a successful HTTP answer; errors stay unaccepted")

vim.fn.executable = function()
    return 1
end
for _, code in ipairs({ 0, 1 }) do
    accepted = nil
    local stdout, done
    vim.system = function(_, opts, callback)
        stdout, done = opts.stdout, callback
        return {
            is_closing = function()
                return false
            end,
            kill = function() end,
        }
    end
    view = quick.run("test", {
        config = { kind = "CLI", name = "codex" },
        on_accept = function(text)
            accepted = text
        end,
    })
    stdout(nil, "partial answer")
    vim.wait(20)
    enter()
    assert(accepted == nil and vim.api.nvim_win_is_valid(view.win), "Enter accepts streaming CLI answer")
    done({ code = code, signal = 0 })
    vim.wait(20)
    enter()
    if code == 0 then
        assert(accepted == "partial answer", "successful CLI answer cannot be accepted")
    else
        assert(accepted == nil and vim.api.nvim_win_is_valid(view.win), "failed CLI answer accepted")
        vim.api.nvim_win_close(view.win, true)
    end
end
local state = {}
quick.parse_claude_line('{"type":"result","is_error":true,"result":"failure"}', state)
assert(state.failed, "Claude error result is not marked failed")
vim.notify, vim.system, vim.fn.executable = notify, system, executable
print("PASS Enter waits for CLI completion and rejects failed requests")
