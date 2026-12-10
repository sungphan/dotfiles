# AGENTS.md

Personal dotfiles for macOS and Linux: WezTerm/Ghostty → tmux → zsh → Neovim,
sharing the Catppuccin Mocha palette. Each top-level folder is linked into
`$HOME` or `~/.config` (see the table in `README.md`).

## Layout

| Path | What it is |
| --- | --- |
| `nvim/` | Neovim 0.12 config, lazy.nvim. Entry `nvim/init.lua`, core in `lua/config/`, plugin specs in `lua/plugins/`, plugin setup in `lua/integrations/`, helpers in `lua/helper/` |
| `nvim/tests/` | Headless regression tests (one Lua file each) |
| `nvim/docs/ai/` | AI workflow docs: audit, research, MCP setup, workflow guide, validation report |
| `agents/skills/` | Shared Agent Skills (`SKILL.md` folders). `agents/install.sh` links them into `~/.agents/skills` and the Claude Code skill folders |
| `tmux/`, `zsh/`, `wezterm/`, `ghostty/` | Terminal stack |
| `gitconfig/`, `bat/`, `eza/`, `fastfetch/` | CLI tool configs |
| `bootstrap.sh`, `Brewfile` | Idempotent setup: Brewfile tools, Oh My Zsh, stow links with backups, skills, Git hooks |
| `tests/`, `.github/workflows/ci.yml` | Repository checks (`tests/run.sh`) and the CI that runs them |

## Neovim conventions

- 4-space indentation in Lua; format with `stylua` (Mason installs it).
- Plugin spec in `lua/plugins/<area>.lua`; larger setup code goes in
  `lua/integrations/<plugin>.lua` and is required from the spec.
- Keymaps live in the plugin spec `keys` table, with a matching entry in
  `lua/integrations/whichkey.lua`. AI keymaps use the `<leader>a` prefix;
  check for an existing mapping before adding one.
- Machine-specific settings go in `lua/config/local.lua`
  (template: `local.example.lua`). Never put API keys in this repository.

## Testing

Keep tests, generated AI reports, and internal AI instructions on `dev`.

Run every check from the repository root:

```bash
tests/run.sh          # what CI runs
tests/run.sh --all    # also ide, format and autoimport (need the Mason toolchain)
```

A single Neovim test runs from `nvim/` with
`nvim --headless -u NONE -i NONE -l tests/<name>.lua`. After changing AI code, run at
least `tests/ai.lua`, `tests/startup.lua` and `tests/config_validation.lua`.

## Rules for agents

- Keep changes small and in the existing style; do not add plugins without
  saying why an installed one cannot do the job.
- Never write secrets into the repository. API keys are read from the
  environment or the macOS Keychain at runtime.
- Do not commit, push, open PRs or merge unless asked for that action (see the `git-workflow` skill).
- Changes to files outside this repository (`~/.codex`, `~/.claude*`,
  `~/.agents`) need the user's approval.
