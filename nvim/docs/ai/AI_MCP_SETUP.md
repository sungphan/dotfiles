# MCP setup

One rule: each client runs its own MCP servers. CodeCompanion's native MCP
client serves **HTTP chats**; ACP agents use **their own** MCP config
(`mcpServers = "inherit_from_config"`). No MCPHub, no second manager.

CodeCompanion's MCP client supports stdio only (no Streamable HTTP).

## Servers

The versions below apply to CodeCompanion. Other clients have independent
configuration. Both pinned servers passed a local stdio initialization check.

| Server | Source | Where configured | Permissions | Status |
| --- | --- | --- | --- | --- |
| **Context7** | `npx -y @upstash/context7-mcp@4.9.11` (Upstash, github.com/upstash/context7) | CodeCompanion `mcp.servers.context7` (start per chat with `/mcp`); Codex `~/.codex/config.toml`; Claude user scope in `~/.claude.json` and `~/.claude-personal/.claude.json` | Read-only: `resolve-library-id`, `query-docs`. Optional `CONTEXT7_API_KEY` env for higher rate limits | Connected and tool call tested (direct stdio probe and through CodeCompanion) |
| Exa | `npx -y exa-mcp-server@3.5.2` | CodeCompanion (default only when `EXA_API_KEY` is set); Codex | Web search, read-only | Initialization only, no live search |
| node_repl, chatcut, codex_app | Codex desktop | Codex only | Managed by Codex | Pre-existing, untouched |

Not added, on purpose: GitHub MCP (use `gh`), filesystem/shell MCP servers
(agents already have scoped file and shell tools with approval prompts),
MCPHub.

## Secrets

- No secret is stored in this repository.
- MCP env values in CodeCompanion accept `cmd:` like adapters, for example
  `CONTEXT7_API_KEY = "cmd:security find-generic-password -s context7 -w"`.

## Commands that were run

```bash
codex mcp add context7 -- npx -y @upstash/context7-mcp@4
claude mcp add --scope user context7 -- npx -y @upstash/context7-mcp@4
CLAUDE_CONFIG_DIR=~/.claude-personal claude mcp add --scope user context7 -- npx -y @upstash/context7-mcp@4
```

Backups of `~/.codex/config.toml`, `~/.claude.json` and
`~/.claude-personal/.claude.json` were taken before the change.

## Verify

```bash
codex mcp list | grep context7
CLAUDE_CONFIG_DIR=~/.claude-personal claude mcp list   # run inside a trusted project folder
```

In Neovim: open an HTTP chat (`Space aA` → Copilot), type `/mcp`, enable
`context7`, then pick its tools from the `@` completion menu
(`context7_resolve-library-id`, `context7_query-docs`) or use the Docs
workflow (`Space aW` → Docs).

## Remove

```bash
codex mcp remove context7
claude mcp remove --scope user context7
CLAUDE_CONFIG_DIR=~/.claude-personal claude mcp remove --scope user context7
```

and delete `mcp.servers.context7` in `lua/plugins/ai.lua`.

## Adding another server later

1. Confirm the official source (publisher, repository) and pin a major version.
2. Prefer read-only servers; for anything that writes or posts, set
   `opts = { require_approval_before = true }` on the server in CodeCompanion.
3. Keep keys in env or Keychain (`cmd:`), never in the repo.
4. Test with `tools/list` and one real call before documenting it as working.
