# AI workflow audit

Checked on 2026-12-08, before the changes in this round. Secrets were not read
or printed; only the names of credential stores and whether they are signed in.

## Environment

| Item | Found |
| --- | --- |
| OS / shell | macOS (Darwin 24.6), zsh + Oh My Zsh |
| Neovim | 0.12.6, lazy.nvim, config in `nvim/` linked to `~/.config/nvim` |
| CodeCompanion | v20.4.0 (pinned `^20.4.0`). Newer than any release listed on mirror sites, so local source and `doc/` were used as the reference |
| Completion / LSP | blink.cmp, nvim-lspconfig + Mason, Copilot through native inline completion |
| Treesitter | nvim-treesitter, textobjects; yaml parser present (needed by skills) |
| Quality | conform.nvim, nvim-lint, neotest (python, jest, golang, java), overseer.nvim, nvim-dap (+ui, go) |
| Git | gitsigns, diffview, neogit, fugitive |
| Pickers | fzf-lua, snacks.picker (ui.select) |

## Agents and CLIs

| Tool | Version | Auth |
| --- | --- | --- |
| Claude Code `claude` | 2.1.337 | Personal profile (`~/.claude-personal`): signed in (claude.ai Pro). Default `~/.claude`: **not signed in** |
| claude-agent-acp | 0.106.0 | Used by the `claude_personal` ACP adapter |
| Codex `codex` / `codex-acp` | 0.172.0 / 2.12.1 | Signed in with ChatGPT |
| Antigravity `agy` | 1.5.21 | ACP adapter `antigravity` |
| Gemini CLI | 0.72.0 | Personal sign-in retired; routed to Antigravity |
| Pi `pi` | 1.3.0 | No provider signed in; only a custom Ollama provider (Ollama not running) |
| gh | 2.103.2 | Signed in, scopes include `repo` |
| ripgrep / fd | 15.2 / 10.5 | Installed |
| ast-grep, VectorCode, OpenCode | — | Not installed |

## What already worked

- CodeCompanion chat with ACP agents: Codex (default), Claude Personal,
  Antigravity, Qwen (Codex + local Ollama).
- CLI interaction (Claude Code, Codex in a Neovim terminal), `/skill` for ACP
  agents, quick one-shot answers (`claude -p` / `codex exec`), inline edits
  through Copilot, lualine AI status.
- Selection menu, prompt library, diff review through Diffview, ACP
  model/effort switching.
- MCP: Exa in CodeCompanion (only with `EXA_API_KEY`) and in Codex.

## Gaps found

| Gap | Impact |
| --- | --- |
| No HTTP providers besides Copilot; no API keys in env or Keychain | Cannot use OpenRouter/Anthropic/OpenAI/Gemini in chat |
| Skills scattered (`~/.claude/skills`, `~/.codex/skills`), `~/.agents/skills` empty, `caveman*` folders have no `SKILL.md` | No shared, reusable skills across agents |
| No `AGENTS.md` / `CLAUDE.md` in this repo | Agents had to rediscover layout and test commands |
| No docs MCP (Context7) in any agent | Library answers came from model memory |
| Test and task output could not be sent to agents | Fixing failures meant copy-paste |
| Default Claude CLI profile not signed in | `claude` in the CLI interaction would ask to log in |
| Prompt library had one generic workflow | No bug/refactor/review/docs workflows |
| 20+ CodeCompanion HTTP presets shown, most unusable | Noise in the adapter switcher |

## Redundancy check

No duplicate AI plugins: CodeCompanion is the only chat UI. Exa is configured
both in CodeCompanion and Codex on purpose (each client starts its own MCP
servers). Copilot is used twice by design: inline completion (LSP) and the
HTTP adapter for inline edits.

## Risks

- `gh` token has `repo` and `admin:public_key` scopes; any agent with a shell
  can push or open PRs. Mitigated by the `git-workflow` skill (ask first) and
  the agents' own approval prompts, not by a hard sandbox.
- MCP tools in CodeCompanion run without approval unless
  `require_approval_before` is set; only read-only servers are configured.
- `npx -y` fetches MCP servers at start-up; Context7 is pinned to major `@4`.

## Implementation order chosen

1. Shared skills + `AGENTS.md` (highest value, no new dependencies).
2. HTTP providers with Keychain keys, unified backend picker, chat winbar.
3. Context7 in CodeCompanion, Codex and Claude; Pi as a CLI agent; ast-grep.
4. `#{tests}` / `#{task}` context, five skill-backed workflows, keymaps.
5. Validation and documentation.
