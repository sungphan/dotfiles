# Validation report

Run on 2026-12-08, macOS, Neovim 0.12.6, CodeCompanion v20.4.0.

Levels: **Configured** (config exists) · **Installed** (binary/plugin present)
· **Connected** (process started and handshake succeeded) · **Tested** (real
call or real output checked).

## Results

| Check | Level | Evidence |
| --- | --- | --- |
| Neovim starts without errors | Tested | Full config, `:messages` empty after start-up |
| Headless test suite (20 files incl. `ide`, `format`) | Tested | All pass; `tests/ai.lua` covers adapters, picker, winbar, `#{tests}`, workflows, skills, CLI agents |
| CodeCompanion loads with new options | Tested | Real config: adapters, prompts, editor context resolved |
| HTTP adapter list | Tested | Only `copilot` visible (no keys present); others hidden until a key exists |
| OpenRouter / Anthropic / OpenAI / Gemini | Configured | No API key in env or Keychain; requests not tested |
| Copilot HTTP (inline) | Installed | Signed in via `~/.config/github-copilot`; inline edit not exercised in this run |
| Codex ACP | Connected | New chat reached `acp_connection:is_connected()`; winbar showed `[ACP] Codex · gpt-6.1-sol` |
| Claude Personal ACP | Connected | Same check; winbar `[ACP] Claude Personal · default` |
| Antigravity, Qwen ACP | Configured | Not started (Qwen needs Ollama, which is not running) |
| CLI agents claude_personal / codex / pi | Configured | Agent definitions validated; terminals not opened headlessly |
| Shared skills in CodeCompanion | Tested | `skills.list()` returns 10/10 |
| Shared skills in Codex | Tested | `codex exec` listed all 10 |
| Shared skills in Claude Code (personal) | Tested | `claude -p` listed all 10 (via `~/.claude-personal/skills` symlinks) |
| Shared skills in Claude Code (default profile) | Configured | Symlinked; profile not signed in. This session's own skill list showed them |
| Shared skills in Pi | Configured | Pi documents `~/.agents/skills`; no model provider signed in to test |
| Five workflow prompts | Tested | Each resolves via `action_palette.resolve_from_alias`; each carries its skill |
| Context7 MCP (server) | Tested | stdio probe: `initialize`, `tools/list` = 2 tools, `resolve-library-id("neovim")` returned `/neovim/neovim` |
| Context7 via CodeCompanion MCP | Connected | `enable_server("context7")` → ready, tools `context7_resolve-library-id`, `context7_query-docs` registered |
| Context7 in Codex | Configured | `codex mcp list` shows it enabled |
| Context7 in Claude (both profiles) | Configured | Added at user scope; `claude mcp list` health check skipped (folder not trusted in the probe directory) |
| `#{task}` (overseer) | Tested | Real failing task; context contained its stderr and `status: FAILURE` |
| `#{tests}` (neotest) | Tested (unit) | Fake client with nested failures; leaf failure, error line and ANSI-free output verified. Not run against a live neotest session |
| Chat winbar | Tested | Rendered from real chat metadata (mode, provider, model, context count) |
| ast-grep | Installed | Mason, `ast-grep 0.51.3` |
| Formatter (conform) / IDE servers | Tested | `tests/format.lua`, `tests/ide.lua` pass |
| Keymap conflicts | Tested | 45 AI mappings, no duplicates within a mode, no `<leader>a` mappings elsewhere |
| Diff review (Diffview) | Configured | Unchanged from before; not exercised headlessly |

## Not verified

- HTTP providers other than Copilot (no keys).
- Pi end to end (no provider signed in).
- Live neotest run feeding `#{tests}` into an agent, and an agent fixing it.
- Interactive UI: pickers, CLI terminals, inline diff acceptance. These need a
  human in a real Neovim window.

## Remaining manual actions

1. **API keys (optional):** `security add-generic-password -U -s codecompanion-openrouter -a "$USER" -w`
   (or `-anthropic`, `-openai`, `-gemini`), then restart Neovim.
2. **Default Claude profile (optional):** run `claude` and `/login` if you want
   the hook-enabled `claude_code` CLI agent; then `:CodeCompanionCLI Install`
   to add CodeCompanion hooks to `~/.claude/settings.json`.
3. **Pi (optional):** `pi` → sign in to a provider, or start Ollama for the
   existing custom provider.
4. **Context7 key (optional):** set `CONTEXT7_API_KEY` for higher rate limits.
5. **Try the UI once:** `Space aA`, `Space aW`, `/skill`, `Space aX` after a
   failing test run.
