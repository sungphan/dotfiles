#!/usr/bin/env bash
# Run every dotfiles check. CI runs the default set.
#
#   tests/run.sh         repository, shell, tmux and Neovim tests
#   tests/run.sh --all   also the Neovim tests that start real language
#                        servers and formatters (needs the Mason toolchain)
#
# Neovim tests use the plugins in Neovim's data folder; open nvim once (or run
# nvim --headless "+Lazy! restore" +qa) before the first run.
set -uo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
all=0
[ "${1:-}" = --all ] && all=1
toolchain="ide.lua format.lua autoimport.lua"
failed=()
log="$(mktemp)"
trap 'rm -f "$log"' EXIT

check() {
    local name="$1"
    shift
    if "$@" >"$log" 2>&1; then
        printf 'ok    %s\n' "$name"
    else
        printf 'FAIL  %s\n' "$name"
        tail -20 "$log" | sed 's/^/      /'
        failed+=("$name")
    fi
}

shell_syntax() {
    local script
    for script in "$repo/bootstrap.sh" "$repo/agents/install.sh" "$repo/tests/run.sh"; do
        bash -n "$script" || return
    done
    for script in "$repo"/.githooks/*; do
        sh -n "$script" || return
    done
    zsh -n "$repo/zsh/.zshrc"
}

check_bootstrap() (
    fixture="$(mktemp -d)" || exit 1
    trap 'rm -rf "$fixture"' EXIT
    checkout="$fixture/repo"
    test_home="$fixture/home"
    mkdir "$checkout" "$test_home" || exit 1
    git -C "$repo" ls-files -z --cached --others --exclude-standard -- \
        bootstrap.sh agents zsh tmux gitconfig nvim wezterm ghostty bat eza fastfetch |
        tar -C "$repo" --null -T - -cf - | tar -C "$checkout" -xf - || exit 1
    git -C "$checkout" init -q || exit 1
    export GIT_CONFIG_GLOBAL="$fixture/gitconfig"
    export GIT_CONFIG_NOSYSTEM=1
    : > "$GIT_CONFIG_GLOBAL"
    if env HOME="$test_home" XDG_CONFIG_HOME="$fixture/custom-config" /bin/bash "$checkout/bootstrap.sh" > "$fixture/xdg" 2>&1; then
        echo 'bootstrap accepted a different XDG_CONFIG_HOME' >&2
        exit 1
    fi
    grep -Fq 'XDG_CONFIG_HOME points to' "$fixture/xdg" &&
        test ! -e "$test_home/.config" || exit 1
    unset XDG_CONFIG_HOME
    mkdir "$fixture/no-stow" || exit 1
    ln -s "$(command -v git)" "$fixture/no-stow/git" || exit 1
    ln -s "$(command -v dirname)" "$fixture/no-stow/dirname" || exit 1
    if ! env HOME="$test_home" PATH="$fixture/no-stow" /bin/bash "$checkout/bootstrap.sh" --dry-run > "$fixture/dry-run" 2>&1; then
        cat "$fixture/dry-run" >&2
        exit 1
    fi
    grep -Fq 'Stow is unavailable' "$fixture/dry-run" &&
        grep -Fq 'would create ~/.config/nvim and link nvim' "$fixture/dry-run" &&
        grep -Fq 'agents/install.sh' "$fixture/dry-run" &&
        grep -Fq 'config --local core.hooksPath .githooks' "$fixture/dry-run" &&
        test -z "$(ls -A "$test_home")" &&
        ! git -C "$checkout" config --local --get core.hooksPath || exit 1
    mkdir "$fixture/bin" || exit 1
    printf '#!/bin/sh\nprintf "20261210-120000\\n"\n' > "$fixture/bin/date"
    chmod +x "$fixture/bin/date" || exit 1
    export PATH="$fixture/bin:$PATH"
    linked_config="$fixture/other-checkout"
    mkdir -p "$linked_config/nvim" || exit 1
    printf 'untouched\n' > "$linked_config/nvim/init.lua"
    ln -s "$linked_config" "$test_home/.config" || exit 1
    if env HOME="$test_home" /bin/bash "$checkout/bootstrap.sh" > "$fixture/refusal" 2>&1; then
        echo 'bootstrap followed a symlinked .config' >&2
        exit 1
    fi
    grep -Fq 'Bootstrap requires a real ~/.config directory' "$fixture/refusal" &&
        test "$(readlink "$test_home/.config")" = "$linked_config" &&
        test ! -L "$linked_config/nvim/init.lua" &&
        test "$(cat "$linked_config/nvim/init.lua")" = untouched &&
        test ! -e "$test_home/.dotfiles-backup" &&
        test ! -e "$test_home/.agents" &&
        ! git -C "$checkout" config --local --get core.hooksPath &&
        unlink "$test_home/.config" || exit 1

    printf 'existing\n' > "$test_home/.zshrc"
    old_nvim="$fixture/old-nvim"
    mkdir "$old_nvim" "$test_home/.config" || exit 1
    printf 'old config\n' > "$old_nvim/init.lua"
    ln -s "$old_nvim" "$test_home/.config/nvim" || exit 1

    env HOME="$test_home" /bin/bash "$checkout/bootstrap.sh" --dry-run &&
        test "$(readlink "$test_home/.config/nvim")" = "$old_nvim" &&
        test ! -e "$test_home/.dotfiles-backup" &&
        env HOME="$test_home" /bin/bash "$checkout/bootstrap.sh" &&
        test -L "$test_home/.zshrc" && test -L "$test_home/.config/nvim/init.lua" &&
        test ! -L "$test_home/.config/nvim" &&
        test ! -L "$old_nvim/init.lua" && test "$(cat "$old_nvim/init.lua")" = "old config" &&
        test "$(readlink "$test_home"/.dotfiles-backup/*/.config/nvim)" = "$old_nvim" &&
        test ! -L "$test_home/.config" && test "$(ls -A "$checkout/tmux/.config")" = tmux &&
        grep -rq existing "$test_home/.dotfiles-backup" &&
        test "$(git -C "$checkout" config --local --get core.hooksPath)" = .githooks &&
        git -C "$checkout" config --local --unset core.hooksPath &&
        git config --file "$GIT_CONFIG_GLOBAL" core.hooksPath "$fixture/existing-hooks" &&
        env HOME="$test_home" /bin/bash "$checkout/bootstrap.sh" &&
        test "$(git -C "$checkout" config --get core.hooksPath)" = "$fixture/existing-hooks" &&
        git config --file "$GIT_CONFIG_GLOBAL" --unset core.hooksPath &&
        printf '#!/bin/sh\nexit 0\n' > "$checkout/.git/hooks/pre-commit" &&
        chmod +x "$checkout/.git/hooks/pre-commit" &&
        env HOME="$test_home" /bin/bash "$checkout/bootstrap.sh" &&
        ! git -C "$checkout" config --get core.hooksPath &&
        test -x "$checkout/.git/hooks/pre-commit" &&
        test "$(ls "$test_home/.dotfiles-backup" | wc -l | tr -d ' ')" = 1 &&
        unlink "$test_home/.zshrc" &&
        printf 'second version\n' > "$test_home/.zshrc" &&
        env HOME="$test_home" /bin/bash "$checkout/bootstrap.sh" &&
        test "$(ls "$test_home/.dotfiles-backup" | wc -l | tr -d ' ')" = 2 &&
        grep -lx existing "$test_home"/.dotfiles-backup/*/.zshrc >/dev/null &&
        grep -lx 'second version' "$test_home"/.dotfiles-backup/*/.zshrc >/dev/null || exit 1

    mkdir "$fixture/file-home" "$fixture/file-home/.config" &&
        printf 'blocking file\n' > "$fixture/file-home/.config/nvim" &&
        env HOME="$fixture/file-home" /bin/bash "$checkout/bootstrap.sh" --dry-run > "$fixture/file-dry-run" &&
        grep -Fq 'would back up ~/.config/nvim' "$fixture/file-dry-run" &&
        test -f "$fixture/file-home/.config/nvim" &&
        env HOME="$fixture/file-home" /bin/bash "$checkout/bootstrap.sh" &&
        test -L "$fixture/file-home/.config/nvim/init.lua" &&
        grep -Fxq 'blocking file' "$fixture/file-home"/.dotfiles-backup/*/.config/nvim
)

check_tmux() (
    fixture="$(mktemp -d)" || exit 1
    trap 'tmux -S "$fixture/socket" kill-server 2>/dev/null || true; rm -rf "$fixture"' EXIT
    export HOME="$fixture"
    mkdir -p "$fixture/.tmux/plugins/tpm" || exit 1
    printf '#!/bin/sh\ntouch "$HOME/tpm-loaded"\n' > "$fixture/.tmux/plugins/tpm/tpm"
    chmod +x "$fixture/.tmux/plugins/tpm/tpm" || exit 1
    tmux -f /dev/null -S "$fixture/socket" start-server \; source-file "$repo/tmux/.tmux.conf" \; kill-server &&
        test -f "$fixture/tpm-loaded"
)

check "shell syntax" shell_syntax
check "skills" python3 "$repo/tests/skills.py"
check "git hooks" python3 "$repo/tests/git_hooks.py"
check "Neovim installer" python3 "$repo/nvim/tests/installer.py"
if command -v stow >/dev/null 2>&1; then
    check "bootstrap" check_bootstrap
fi
if command -v tmux >/dev/null 2>&1; then
    check "tmux config" check_tmux
fi

if command -v nvim >/dev/null 2>&1; then
    cd "$repo/nvim" || exit 1
    for test in tests/*.lua; do
        case " $toolchain " in
        *" $(basename "$test") "*) [ "$all" = 1 ] || continue ;;
        esac
        check "nvim $test" nvim --headless -u NONE -i NONE -l "$test"
    done
else
    printf 'skip  Neovim tests (nvim not found)\n'
fi

if [ "${#failed[@]}" -gt 0 ]; then
    printf '\n%d failed: %s\n' "${#failed[@]}" "${failed[*]}"
    exit 1
fi
printf '\nall checks passed\n'
