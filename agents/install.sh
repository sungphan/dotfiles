#!/usr/bin/env bash
# Link the shared Agent Skills into every agent's discovery folder.
#   ~/.agents/skills           Codex, Pi, CodeCompanion (Agent Skills standard path)
#   ~/.claude/skills           Claude Code (does not read ~/.agents/skills)
#   ~/.claude-personal/skills  Claude Code, personal profile (CLAUDE_CONFIG_DIR)
# Idempotent. Existing files, directories and custom links are left alone.
set -euo pipefail

src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/skills"
targets=("$HOME/.agents/skills" "$HOME/.claude/skills")
[ -d "$HOME/.claude-personal" ] && targets+=("$HOME/.claude-personal/skills")

for target in "${targets[@]}"; do
    mkdir -p "$target"
    # Drop links into this repository whose skill was renamed or removed.
    for link in "$target"/*; do
        if [[ -L "$link" && ! -e "$link" && "$(readlink "$link")" == "$src"/* ]]; then
            rm "$link"
            echo "removed stale $link"
        fi
    done
    for skill in "$src"/*/; do
        name="$(basename "$skill")"
        link="$target/$name"
        if [[ -L "$link" && "$link" -ef "$skill" ]]; then
            continue
        fi
        if [[ -e "$link" || -L "$link" ]]; then
            echo "skip $link (existing skill)" >&2
            continue
        fi
        ln -s "${skill%/}" "$link"
    done
    echo "linked $(find "$target" -maxdepth 1 -type l | wc -l | tr -d ' ') skills in $target"
done

# Only replace links created by the previous installer. Each profile owns its copy.
defaults="${src%/*}/project-defaults.md"
for file in "$HOME/.codex/AGENTS.md" "$HOME/.claude/CLAUDE.md" \
            "$HOME/.claude-personal/CLAUDE.md" "$HOME/.pi/agent/AGENTS.md"; do
    [[ -d ${file%/*} ]] || continue
    if [[ -L $file && $(readlink "$file") == "$defaults" ]]; then
        tmp=$(mktemp "$file.XXXXXX")
        cat "$defaults" > "$tmp"
        mv -f "$tmp" "$file"
    elif [[ ! -e $file && ! -L $file ]]; then
        cp -n "$defaults" "$file"
    fi
done
