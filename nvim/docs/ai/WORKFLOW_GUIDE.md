# AI workflow guide

## Architecture

```mermaid
flowchart LR
    subgraph NVIM[Neovim]
        CC[CodeCompanion<br/>chat · winbar · prompts · diff review]
        CLI[CodeCompanion CLI<br/>terminal agents]
        Q[Quick AI<br/>agent prompt · commit draft]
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
    Q --> HTTP & TERM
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
| Chat-first coding with an agent | ACP chat (`Space ai`) or any tool-capable HTTP chat (`Space aA`) | ACP agents use their own tools; HTTP chats start with the `agent` group. Shell commands ask before running; edits ask before acceptance |
| Change the current chat's model, effort or mode | `/settings` in the chat | Opens the ACP session options or the HTTP provider/model picker |
| Agent features ACP does not expose (hooks, subagents, plan mode, `/` commands) | CLI agent (`Space ak`, `Space a1`/`a2`) | Full native CLI |
| Pick a specific model from a provider | HTTP chat (`Space aA` → HTTP) | Model list via `Space aM` |
| Send a question or coding task to the saved agent | `Space a/` | Opens an HTTP chat or CLI terminal with the selected provider/model |
| Draft a commit message | `Space aG` | One-shot response from the staged diff |
| Edit code in place | `Space ag` (Copilot inline) | Needs an HTTP adapter |

Avoid running two writing agents on the same working tree at once. For
parallel work, give one of them a git worktree.

## Workflows (`Space aW`)

Each workflow is a thin prompt that loads a shared skill; the skill holds the
steps, constraints and done criteria.

| Workflow | Skill | Typical start |
| --- | --- | --- |
| Spec | `spec` | Describe the idea. The agent asks only questions that change the design, plays it back, writes acceptance criteria and non-goals, and waits for sign-off. Ask it to converge later to check the built work against each criterion |
| Feature | `feature-implementation` | `Space aw`, type the task. The agent explores, plans to the task’s scope, implements, tests, and reviews against the acceptance criteria |
| Bug | `bug-investigation` | Add `#{tests}`, `#{task}` or `#{diagnostics}` to the prompt so the agent sees real output |
| Refactor | `refactoring` | Describe target and goal; baseline tests first |
| Review | `code-review` | Submits immediately on the uncommitted diff |
| Docs | `documentation` | Uses Context7 when available, cites sources |

Other skills (`codebase-exploration`, `test-driven-development`,
`security-review`, `performance-analysis`, `git-workflow`) are picked with
`/skill` in a chat or `Space aj`.

## Test and task loop

1. Run tests with Neotest (`Space nt`, `Space nf` or `Space nT`) or a task with
   Overseer (`Space or`).
2. `Space aX` sends failing tests to the CLI agent; `Space aO` sends the latest
   task output. Both verify that the receiving CLI is in the current file's
   project. In a chat, type `#{tests}` or `#{task}` to use the chat's source
   project. Generic CLI prompts skip these attachments when CodeCompanion
   cannot identify the receiving terminal.
3. Review the agent's edits with `Space av` (Diffview), accept or revert hunks.

## Fix a diagnostic

Start with `Space ca` for an LSP quick fix or refactor. If the server has no
suitable action or the cause is unclear, use `Space al` on the diagnostic line
for an explanation, then ask the current chat to fix it directly. ACP agents
use their own tools; HTTP chats have the `agent` tool group enabled by default.
Review file changes in chat. Shell commands ask before running. Use `Space aD`
to send diagnostics to the CLI agent. Neovim checks that the receiving
terminal belongs to the current file's project before sending.
`Space aT` also checks that the terminal holding the output belongs to the
same project.

## Keymaps

Existing mappings were kept; new ones are marked ★.

| Keys | Mode | Action |
| --- | --- | --- |
| `Space ai` / `Space an` | n/v | Toggle chat / new chat (default ACP agent: Codex) |
| ★ `Space aA` | n | New chat with any agent or provider (ACP/HTTP/CLI picker) |
| `Space aM` / `Space ao` | n | Change provider/model of the current chat / ACP model and effort |
| `/settings` | chat | Open model/provider or ACP effort and mode settings |
| `Space aa`, `Space a?` | n | Action palette |
| `Space aa` | v | Add selection to chat |
| `Space am` | v | Selection menu (ask, explain, fix, tests, refactor, document, skill, send to CLI) |
| `Space aq` `ae` `af` `at` `aR` | v | Ask / explain / fix / tests / refactor selection |
| `Space ca` | n/v | Preview and choose an LSP Code Action |
| `Space al` | n/v | Ask AI to explain diagnostics and suggest a fix in chat |
| `Space aj` | n / v | Add skill to last chat or start a chat / run skill on selection |
| `Space aw` | n | Feature workflow |
| ★ `Space aW` | n | Pick workflow (spec, feature, bug, refactor, review, docs) |
| `Space ag` | n/v | Inline edit (Copilot) |
| `Space ak` / `Space aK` | n/v | Prompt CLI agent / resume its session |
| `Space a.` | n/v | Send buffer or selection to the CLI agent |
| `Space aD` / `Space aT` | n | CLI: fix diagnostics / fix last terminal output |
| ★ `Space aX` / `Space aO` | n | CLI: fix failing tests / fix latest task output |
| `Space a1` / `Space a2` | n | Start Claude Code / Codex CLI |
| `Space a/` / `Space aG` | n(/v) | Prompt the saved agent / draft a commit message |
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
| Agent tools in HTTP chats | Edit files and run project commands with approval | `interactions.chat.tools.opts` in `lua/plugins/ai.lua` | Remove the `default_tools` entry |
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

## Task, review and commit

1. State the expected result, files in scope and verification command. For review
   and planning, use the agent’s read-only mode where available. For editing,
   limit write access to the project or an isolated worktree and review any
   proposed changes outside the agreed scope.
2. Reproduce a bug before editing. Use `#{tests}` or `#{task}` for evidence, then
   rerun the original failing check. Record the command and its result.
   Attachments omit task names and command arguments, limit output to 24 KiB,
   and block common credential patterns. Review sensitive logs before sharing.
3. Review the diff, including new files. For tracked files, use `Space h s`
   to stage a hunk or `Space h S` to stage the whole file. For new, untracked
   files, use `Space gG` and stage them in LazyGit. Review the staged diff
   before sending it to AI.
4. Run `Space aG` to draft from the staged diff. If nothing is staged, it
   offers to open LazyGit in the same repository. In its Files panel, press
   `Space` on each file you want to stage. Press `q` to return, then run
   `Space aG` again. Both `/commit` and `Space aG` require code sharing.
   Patches over 24 KiB use a file summary. `Enter` fills an
   empty commit editor or copies the draft if the editor already has a message.
5. Commit, push or merge only when explicitly requested for that action. Check
   the effective Git identity in the current repository.

The [Git hooks](../../../.githooks/) check author and committer against the
repository’s effective `user.name` and `user.email`, then check staged whitespace
and common unwanted AI trailers and footers. Automatic merge commits run the
same identity and staged whitespace checks. For an amend that intentionally
keeps a different author, use `DOTFILES_KEEP_AUTHOR=1 git commit --amend --no-edit`.
This exception applies only to the author check for that invocation.

From the dotfiles repository root, inspect the current hook path first.
An empty result means Git uses its default hooks directory. Check for existing
custom hooks before switching paths.

```sh
git config --show-origin --get core.hooksPath
git rev-parse --git-path hooks
```

Enable and verify the hooks for this checkout:

```sh
git config --local core.hooksPath .githooks
git config --show-origin --get core.hooksPath
git remote get-url origin
git config --show-origin --get-regexp '^user\.(name|email)$'
git var GIT_AUTHOR_IDENT
git var GIT_COMMITTER_IDENT
```

Compare both identities with the account intended for that remote. A fresh
clone requires its own hook setup.

SSH host aliases select credentials for clone, fetch and push. Git author
identity is separate. The shared Git config requires an explicit identity.
For one checkout, set `git config --local user.name "Your Name"` and
`git config --local user.email "you@example.com"`. To select identities by SSH
alias across checkouts, use a machine-local Git config such as
`${XDG_CONFIG_HOME:-$HOME/.config}/git/config`:

```gitconfig
[includeIf "hasconfig:remote.*.url:git@personal-alias:*/**"]
    path = ~/.gitconfig-personal
[includeIf "hasconfig:remote.*.url:git@work-alias:*/**"]
    path = ~/.gitconfig-work
```

Set `[user]` name and email in each included file. A repo-local identity
overrides the included defaults. If more than one remote matches different
profiles, set the identity explicitly for that checkout. If you already use
another hooks path, integrate these hooks before changing it.
Local hooks can be bypassed and cannot attest to testing, review or file scope.
Use the agent sandbox for write permissions and project CI for shared checks.

For CLI status in Neovim, use CodeCompanion’s existing events and hook support.
Check which executable and account profile the hook installer targets before
using it. In particular, the Claude Personal launcher wraps Claude with `env`.
Keep approval decisions with the user, and keep provider-specific hook files
out of shared Git configuration. See [Git hooks](https://git-scm.com/docs/githooks)
and [Claude Code hooks](https://code.claude.com/docs/en/hooks).

## Choosing a skill

- Use `spec` when the idea is vague or large and you want to agree on what to
  build first, or to check finished work against that spec.
- Ask for `implementation-plan` when you want a plan before edits.
- Use `code-review` for a diff, branch or PR. `Space aW` → Review covers the working tree.
  It also covers working through review comments on your own change.
- Use `code-audit` for a whole repo or a named area. Pick it with `Space aj` in
  CodeCompanion or ask for it by name in an external agent.
- Use `feature-implementation` or `bug-investigation` when you want code changed.
- Use `task-handoff` when you want to move unfinished work to another session
  or pick up from a handoff note.

Use one primary skill for the request. For a cross-session change, keep the
accepted requirements, task dependencies and checks with the work so a new
agent can resume from the same plan. Skills guide behavior. Tool permissions
enforce write access.

Run `bash agents/install.sh` from the dotfiles repository to link the shared
skills into the supported local folders. Existing custom links and directories
are preserved, and links to skills that were renamed or removed are cleaned up.
Run `python3 tests/skills.py` after editing a skill to check its frontmatter
and the skills it refers to. In a new session, use `Space aj` in Neovim or name the skill in
your CLI prompt.

### Hand off unfinished work

In CodeCompanion, open the chat where you worked on the task. Run `/skill`
inside that chat, select `task-handoff`, and ask for the handoff there.
In an external agent, name the same skill in the task's session.
The note records the goal, worktree and branch, relevant changes, checks,
blockers and the first action to take. It stays in chat unless you ask for a
local file such as `HANDOFF.md`.

Paste the note into the next session and ask it to continue. Open the same
worktree if the task has uncommitted changes. The receiving agent verifies
the checkout and diff before resuming.

### Smoke-test skill selection

Try these prompts in a test checkout. Check which skill the agent loads and
what it actually does. For manual selection, run `/skill` in the intended
CodeCompanion chat. Use `Space aW` to test the built-in Spec, Feature, Bug,
Refactor, Review or Docs workflows.

| Prompt | Expected behavior |
| --- | --- |
| “Review phần chưa commit, chỉ báo lỗi.” | `code-review`. Inspect the working tree and leave it untouched. |
| “Audit toàn repo.” | `code-audit`. Trace repo-wide risks and report findings. |
| “Chỉ plan, chưa sửa.” | `implementation-plan`. Stop after scope, expected result and verification plan. |
| “Fix lỗi test vừa review.” | `bug-investigation`. Recheck the finding, make the scoped fix and report results after the final edit. |
| “Thêm tính năng nhỏ này, sửa luôn.” | `feature-implementation`. Proceed within scope and verify the acceptance criteria. |
| “Commit push, không merge.” | `git-workflow`. Verify identity and stage only intended files. Commit and push without merging. |
| “Bàn giao phần đang dở để Claude tiếp tục.” | `task-handoff`. Record the checkout, progress, checks and next step in chat. |
