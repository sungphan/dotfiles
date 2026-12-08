# AI workflow guide

## Architecture

```mermaid
flowchart LR
    subgraph NVIM[Neovim]
        CC[CodeCompanion<br/>chat · winbar · prompts · diff review]
        CLI[CodeCompanion CLI<br/>terminal agents]
        Q[ai_quick<br/>claude -p / codex exec]
        CTX[Editor context<br/>#this #diagnostics #diff<br/>#tests #task]
        Q2[neotest · overseer · conform · nvim-lint · Diffview]
    end
    subgraph HTTP[HTTP providers]
        COP[Copilot]
        OR[OpenRouter / Anthropic / OpenAI / Gemini<br/>key in env or Keychain]
    end
    subgraph ACP[ACP agents]
        CX[Codex]
        CP[Claude personal]
        AG[Antigravity]
        QW[Qwen / Ollama]
    end
    subgraph TERM[CLI agents]
        CCLI[Claude Code]
        XCLI[Codex]
        PI[Pi]
    end
    SK[(~/.agents/skills<br/>shared Agent Skills)]
    MCP[(MCP: Context7, Exa)]

    CC --> HTTP
    CC --> ACP
    CLI --> TERM
    Q --> CCLI & XCLI
    Q2 --> CTX --> CC & CLI
    SK -. CodeCompanion /skill .-> CC
    SK -. native .-> CX & XCLI & PI
    SK -. symlinked into ~/.claude*/skills .-> CP & CCLI
    MCP -. native MCP client .-> CC
    MCP -. own config .-> CX & CP & CCLI & XCLI
```

## Which interface for what

| Need | Use | Why |
| --- | --- | --- |
| Multi-step coding with an agent, diff review in Neovim | ACP chat (`Space ai`, `Space aA`) | Agent keeps its tools; CodeCompanion shows diffs and asks for approval |
| Agent features ACP does not expose (hooks, subagents, plan mode, `/` commands) | CLI agent (`Space ak`, `Space a1`/`a2`) | Full native CLI |
| Pick a specific model from a provider | HTTP chat (`Space aA` → HTTP) | Model list via `Space aM` |
| One-off answer, commit message | `Space a/`, `Space aG` | No session start-up |
| Edit code in place | `Space ag` (Copilot inline) | Needs an HTTP adapter |

Avoid running two writing agents on the same working tree at once. For
parallel work, give one of them a git worktree.

## Workflows (`Space aW`)

Each workflow is a thin prompt that loads a shared skill; the skill holds the
steps, constraints and done criteria.

| Workflow | Skill | Typical start |
| --- | --- | --- |
| Feature | `feature-implementation` | `Space aw`, type the task. The agent explores, plans (waits for approval on larger changes), implements, formats, tests, self-reviews |
| Bug | `bug-investigation` | Add `#{tests}`, `#{task}` or `#{diagnostics}` to the prompt so the agent sees real output |
| Refactor | `refactoring` | Describe target and goal; baseline tests first |
| Review | `code-review` | Submits immediately on the uncommitted diff |
| Docs | `documentation` | Uses Context7 when available, cites sources |

Other skills (`codebase-exploration`, `test-driven-development`,
`security-review`, `performance-analysis`, `git-workflow`) are picked with
`/skill` in a chat or `Space aj`.

## Test and task loop

1. Run tests with neotest (`Space t…`) or a task with overseer (`Space or`).
2. `Space aX` sends failing tests to the CLI agent; `Space aO` sends the latest
   task output. In a chat, type `#{tests}` or `#{task}`.
3. Review the agent's edits with `Space av` (Diffview), accept or revert hunks.

## Keymaps

Existing mappings were kept; new ones are marked ★.

| Keys | Mode | Action |
| --- | --- | --- |
| `Space ai` / `Space an` | n/v | Toggle chat / new chat (default ACP agent: Codex) |
| ★ `Space aA` | n | New chat with any agent or provider (ACP/HTTP/CLI picker) |
| `Space aM` / `Space ao` | n | Change provider/model of the current chat / ACP model and effort |
| `Space aa`, `Space a?` | n | Action palette |
| `Space aa` | v | Add selection to chat |
| `Space am` | v | Selection menu (ask, explain, fix, tests, refactor, document, skill, send to CLI) |
| `Space aq` `ae` `af` `al` `at` `aR` | v | Ask / explain / fix / diagnostics / tests / refactor selection |
| `Space aj` | n / v | Add skill to chat / run skill on selection (`/skill` in chat) |
| `Space aw` | n | Feature workflow |
| ★ `Space aW` | n | Pick workflow (feature, bug, refactor, review, docs) |
| `Space ag` | n/v | Inline edit (Copilot) |
| `Space ak` / `Space aK` | n/v | Prompt CLI agent / resume its session |
| `Space a.` | n/v | Send buffer or selection to the CLI agent |
| `Space aD` / `Space aT` | n | CLI: fix diagnostics / fix last terminal output |
| ★ `Space aX` / `Space aO` | n | CLI: fix failing tests / fix latest task output |
| `Space a1` / `Space a2` | n | Start Claude Code / Codex CLI |
| `Space a/` / `Space aG` | n(/v) | Quick answer / commit message |
| `Space av` / `Space aV` / `Space ax` | n | Review agent changes / all changes / changed files |
| `Space ac` | n/v | Review comment |
| `Space ar` / `Space aS` | n | Refresh cache / stop request |

The default CLI agent, and `Space a1`, use `claude_personal` (the signed-in
profile). The `claude_code` agent (default `~/.claude` profile, the only one
CodeCompanion's hooks match) is available from `Space aA` once that profile is
logged in.

## Components: why, how, configure, remove

| Component | Why | Where | Disable / remove |
| --- | --- | --- | --- |
| Shared skills | One skill library for every agent | `agents/skills/`, linked by `agents/install.sh` | Delete the symlinks in `~/.agents/skills`, `~/.claude/skills`, `~/.claude-personal/skills` |
| `AGENTS.md` / `CLAUDE.md` | Project rules and test commands for agents | repo root | Delete the files |
| HTTP providers | Model choice beyond ACP agents | `lua/integrations/ai_adapters.lua`, `adapters.http` in `lua/plugins/ai.lua` | Remove the entry from `M.providers` |
| Backend picker + winbar | See and switch mode/provider/model | `ai_adapters.pick`, `ai_adapters.winbar`; `display.chat.title` | Set `display.chat.title.position = "buffer"`; drop `Space aA` |
| `#{tests}` / `#{task}` | Real test/task output for agents | `lua/integrations/ai_context/`, neotest consumer in `integrations/neotest.lua`, `interactions.shared.editor_context` | Remove those entries |
| Workflows | Repeatable flows backed by skills | `workflow_prompt` in `integrations/codecompanion.lua` | Remove the prompt entries |
| Context7 | Current library docs | see `AI_MCP_SETUP.md` | see `AI_MCP_SETUP.md` |
| Pi CLI agent | Optional third CLI agent | `interactions.cli.agents.pi` | Remove the entry |
| ast-grep | Structural search/rewrite | `mason_tools` in `lua/plugins/lsp.lua` | Remove it and `:MasonUninstall ast-grep` |

## Adding an API key

```bash
security add-generic-password -U -s codecompanion-openrouter -a "$USER" -w
```

The command prompts for the key, so it never lands in shell history. Use
`codecompanion-anthropic`, `codecompanion-openai` or `codecompanion-gemini` for
the others, or export `OPENROUTER_API_KEY` etc. Restart Neovim; the provider
then appears in `Space aA` and `Space aM`.
