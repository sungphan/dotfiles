#!/usr/bin/env zsh
set -eu
root=${0:A:h:h}
tmp=$(mktemp -d)
trap 'rm -r -- "$tmp"' EXIT
export HOME="$tmp"
mkdir -p "$HOME"/{.codex,.claude-personal,.pi/agent,.local/bin}
ln -s "$root/agents/project-defaults.md" "$HOME/.pi/agent/AGENTS.md"
print keep > "$HOME/.codex/AGENTS.md"
for run in 1 2; do bash "$root/agents/install.sh" >/dev/null; done
[[ $(<"$HOME/.codex/AGENTS.md") == keep ]]
for dir in .agents .claude .claude-personal; do
  [[ "$HOME/$dir/skills/project-tooling" -ef "$root/agents/skills/project-tooling" ]]
done
for file in .claude/CLAUDE.md .claude-personal/CLAUDE.md .pi/agent/AGENTS.md; do
  [[ ! -L "$HOME/$file" ]]
  cmp "$HOME/$file" "$root/agents/project-defaults.md"
done

print private >> "$HOME/.claude/CLAUDE.md"
bash "$root/agents/install.sh" >/dev/null
[[ $(tail -1 "$HOME/.claude/CLAUDE.md") == private ]]
cmp "$HOME/.claude-personal/CLAUDE.md" "$root/agents/project-defaults.md"

cd "$HOME"
git init -q
printf '%s\n' '#!/bin/sh' 'printf "<%s>" "$@"' > "$HOME/.local/bin/go"
chmod +x "$HOME/.local/bin/go"
export PATH="$HOME/.local/bin:$PATH"
source "$root/zsh/.go.zsh"
[[ $(go mod init demo-api) == '<mod><init><github.com/sungphan/demo-api>' ]]
[[ $(go mod init gitlab.com/team/demo) == '<mod><init><gitlab.com/team/demo>' ]]
[[ $(go mod init) == '<mod><init>' ]]
[[ $(go mod init -help) == '<mod><init><-help>' ]]
[[ $(command go mod init local) == '<mod><init><local>' ]]
[[ $(go test -run 'A B') == '<test><-run><A B>' ]]
[[ $(gocheck) == '<vet><./...><test><./...>' ]]
git remote add origin git@gitlab.com:team/demo.git
[[ $(go mod init demo) == '<mod><init><gitlab.com/team/demo>' ]]
git remote set-url origin https://user:token@git.example.org/team/sub/demo.git
[[ $(go mod init demo) == '<mod><init><git.example.org/team/sub/demo>' ]]
if go mod init other 2>/dev/null; then exit 1; fi
git remote set-url origin ../local
if go mod init demo 2>/dev/null; then exit 1; fi
[[ $(go mod init example.org/team/demo) == '<mod><init><example.org/team/demo>' ]]
git remote rename origin upstream
git remote set-url upstream ssh://git@code.example.org:2222/team/demo.git
[[ $(go mod init demo) == '<mod><init><code.example.org/team/demo>' ]]
git remote add secondary git@github.com:company/demo.git
if go mod init demo 2>/dev/null; then exit 1; fi

git remote add origin git@work-alias:company/demo.git
if go mod init demo 2>/dev/null; then exit 1; fi
[[ $(go mod init github.com/company/demo) == '<mod><init><github.com/company/demo>' ]]
git remote set-url origin git@gitlab.com:company/mono.git
mkdir -p services/api
cd services/api
[[ $(go mod init api) == '<mod><init><gitlab.com/company/mono/services/api>' ]]
if go mod init other 2>/dev/null; then exit 1; fi
