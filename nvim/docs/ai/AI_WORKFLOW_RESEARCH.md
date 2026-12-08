# AI workflow research

All sources checked on **2026-12-08**. Where web results and installed source
disagreed, the installed source won (noted below).

Legend for integration type: **CC** native CodeCompanion · **ACP** Agent
Client Protocol · **CLI** terminal/headless CLI · **MCP** · **Plugin**
independent Neovim plugin.

## Decisions

| Candidate | Type | Decision | Why |
| --- | --- | --- | --- |
| CodeCompanion.nvim v20.4 | CC | **Keep, primary UI** | Chat, ACP, CLI interaction, skills, MCP (stdio), winbar, diff review, prompt library all built in. Installed source (`doc/`, `lua/`) used as reference; web mirrors only listed up to v19.22 |
| CodeCompanion HTTP adapters | CC | **Add** OpenRouter, Anthropic, OpenAI, Gemini (hidden until a key exists); keep Copilot | Built-in adapters with streaming and tools; `env` supports `cmd:` so keys come from Keychain |
| CodeCompanion ACP | ACP | **Keep** Codex, Claude Personal, Antigravity, Qwen | Agents keep their own tools, skills, MCP and permissions |
| CodeCompanion CLI interaction | CLI | **Keep**, add Pi and a Claude personal-profile agent | Replaces claudecode.nvim/sidekick-style terminal wrappers; sends `#{this}`, `#{diagnostics}`, `#{tests}`, `#{task}` |
| Claude Code | ACP + CLI | Keep both | ACP for chat inside CodeCompanion; CLI for hooks, subagents, plan mode |
| Codex CLI | ACP + CLI | Keep both | Same reasoning; reads `~/.agents/skills` |
| Pi CLI | CLI | **Add as CLI agent only** | Pi has text/json/RPC modes but no ACP; no provider signed in here, so it is configured, not functionally tested |
| pi-nvim / pi.nvim | Plugin | Skip | Several unrelated projects share the name; the CodeCompanion CLI interaction already runs Pi in a terminal |
| sidekick.nvim | Plugin | Skip | Its AI CLI terminal duplicates the CLI interaction; its Copilot Next Edit Suggestions would be the only new feature — revisit if wanted |
| agentic.nvim | Plugin (ACP) | Skip | A second ACP chat UI; duplicates CodeCompanion |
| opencode.nvim | Plugin | Skip | OpenCode is not installed; CodeCompanion ships an `opencode` ACP preset if it is added later |
| claudecode.nvim | Plugin | Skip | Duplicates the CLI interaction (selection/context sending, open files); hooks via `:CodeCompanionCLI Install` cover notifications |
| VectorCode | CC extension + Python CLI | **Defer** | Needs a Python backend and a vector DB plus per-repo indexing. ACP agents already search with rg/LSP; CodeCompanion HTTP chats have `grep_search`/`file_search` tools. Reconsider for very large repos |
| ast-grep | CLI (Mason) | **Add** | Structural search/rewrite used by the refactoring and exploration skills; no sudo, managed by Mason |
| mcphub.nvim | Plugin + Node hub | Skip | CodeCompanion v20 has a native MCP client; agents keep their own MCP config. MCPHub would be a second manager |
| Context7 MCP | MCP (stdio) | **Add** to CodeCompanion, Codex, Claude (both profiles) | Official Upstash server, read-only docs lookup, 2 tools. Verified working |
| GitHub MCP | MCP | Skip | `gh` is already signed in and agents use it; fewer moving parts. Externally visible actions are gated by the `git-workflow` skill |
| Fetch / web search MCP | MCP | Keep existing Exa | CodeCompanion also has built-in `fetch_webpage` and `web_search` tools |
| blink.cmp, conform, nvim-lint, neotest, overseer, gitsigns, diffview, nvim-dap | Plugin | Keep | Already installed and configured; integrated through `#{diagnostics}`, `#{tests}`, `#{task}`, `#{diff}` and Diffview review |

## Skill discovery (verified, not assumed)

| Agent | Reads | Verified how |
| --- | --- | --- |
| CodeCompanion | `~/.agents/skills`, `~/.claude/skills`, `~/.codex/skills`, `~/.claude-personal/skills`, project `.agents/.claude/.codex/skills` (configured in `ai_skills.dirs()`) | `skills.list()` returned all 10 shared skills |
| Codex 0.172 | `~/.agents/skills`, `~/.codex/skills`, plugins | `codex exec` listed all 10 shared skills and the `~/.codex/skills` ones, but none that exist only in `~/.claude/skills` |
| Claude Code 2.1 | `~/.claude/skills` (per profile); follows symlinks | `claude -p` on the personal profile listed all 10 |
| Pi 1.3 | `~/.agents/skills`, `.agents/skills` (per Pi docs `docs/skills.md`) | **Not functionally tested**: no model provider signed in |

CodeCompanion's built-in `/skills` only loads skills for HTTP adapters (its
`available_for` checks `adapter.type == "http"`); ACP chats get an instruction
naming the skill and its `SKILL.md` path instead.

## Sources

- CodeCompanion VectorCode extension — https://codecompanion.olimorris.dev/extensions/vectorcode
- VectorCode — https://github.com/davidyz/vectorcode
- CodeCompanion releases (mirror, v19.22.0) — https://newreleases.io/project/github/olimorris/codecompanion.nvim/release/v19.22.0
- CodeCompanion repository — https://github.com/olimorris/codecompanion.nvim
- CodeCompanion installed docs: `doc/configuration/{cli,skills,mcp,rules,prompt-library,chat-buffer}.md`, `doc/model-context-protocol.md` (stdio only, no Streamable HTTP)
- MCPHub CodeCompanion extension — https://ravitemer.github.io/mcphub.nvim/extensions/codecompanion.html
- CodeCompanion MCPHub page — https://codecompanion.olimorris.dev/extensions/mcphub
- Context7 registry entry — https://apitracker.io/mcp-server/registry/io.github.upstash/context7
- Context7 client setup — https://context7.com/docs/resources/all-clients.md
- Context7 npm package `@upstash/context7-mcp` 4.9.7, repository `github.com/upstash/context7` (checked with `npm view`)
- sidekick.nvim — https://github.com/folke/sidekick.nvim
- LazyVim sidekick extra — https://www.lazyvim.org/extras/ai/sidekick
- agentic.nvim — https://erock-neovimcraft.pgs.sh/plugin/carlos-algms/agentic.nvim
- Zed ACP editors list — https://zed.dev/acp/editor/neovim
- opencode.nvim — https://github.com/sudo-tee/opencode.nvim
- pi-nvim — https://cdn.jsdelivr.net/npm/pi-nvim@0.2.4/README.md
- pi.nvim — https://github.com/pablopunk/pi.nvim
- Pi installed docs: `@earendil-works/pi-coding-agent/docs/{skills,mcp,rpc}.md`
- Agent Skills specification — https://agentskills.io/specification.md
- Agent Skills repository — https://cdn.jsdelivr.net/gh/agentskills/agentskills@main/README.md
