#!/usr/bin/env bash
# Link the shared Agent Skills into every agent's discovery folder.
#   ~/.agents/skills           Codex, Pi, CodeCompanion (Agent Skills standard path)
#   ~/.claude/skills           Claude Code (does not read ~/.agents/skills)
#   ~/.claude-personal/skills  Claude Code, personal profile (CLAUDE_CONFIG_DIR)
# Idempotent. Existing non-symlink folders with the same name are left alone.
set -euo pipefail

src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/skills"
targets=("$HOME/.agents/skills" "$HOME/.claude/skills")
[ -d "$HOME/.claude-personal" ] && targets+=("$HOME/.claude-personal/skills")

for target in "${targets[@]}"; do
    mkdir -p "$target"
    for skill in "$src"/*/; do
        name="$(basename "$skill")"
        link="$target/$name"
        if [ -L "$link" ]; then
            ln -sfn "${skill%/}" "$link"
        elif [ -e "$link" ]; then
            echo "skip $link (exists and is not a symlink)" >&2
            continue
        else
            ln -s "${skill%/}" "$link"
        fi
    done
    echo "linked $(find "$target" -maxdepth 1 -type l | wc -l | tr -d ' ') skills in $target"
done
