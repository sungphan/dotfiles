#!/usr/bin/env bash
# Set up these dotfiles on a new or existing machine. Safe to run again.
#
#   ./bootstrap.sh              link configs, shared skills and Git hooks
#   ./bootstrap.sh --packages   also install tools from the Brewfile
#   ./bootstrap.sh --shell      also clone Oh My Zsh and its plugins
#   ./bootstrap.sh --dry-run    print what would change and change nothing
#
# A file that is in the way is moved to a unique ~/.dotfiles-backup/ subdirectory,
# never overwritten. Works with the bash 3.2 that ships with macOS.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
dry_run=0
packages=0
shell=0
for arg in "$@"; do
    case "$arg" in
    --dry-run) dry_run=1 ;;
    --packages) packages=1 ;;
    --shell) shell=1 ;;
    -h | --help)
        sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
        exit 0
        ;;
    *)
        echo "unknown option: $arg (see --help)" >&2
        exit 2
        ;;
    esac
done

if [ -L "${HOME%/}" ]; then
    echo 'Bootstrap requires a real home directory. Set HOME to the resolved path.' >&2
    exit 1
fi

config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
if [ "${config_home%/}" != "$HOME/.config" ] && [ ! "$config_home" -ef "$HOME/.config" ]; then
    printf 'Bootstrap links configs under %s, but XDG_CONFIG_HOME points to %s. Unset XDG_CONFIG_HOME to use the standard path, or install into your custom path manually.\n' \
        "$HOME/.config" "$config_home" >&2
    exit 1
fi

if [ -L "$HOME/.config" ]; then
    echo 'Bootstrap requires a real ~/.config directory. Review the symlink and move it aside before retrying.' >&2
    exit 1
fi

tilde="~"
backup=""
notes=()

say() { printf '==> %s\n' "$*"; }
run() {
    if [ "$dry_run" = 1 ]; then
        printf '    would run: %s\n' "$*"
    else
        "$@"
    fi
}

# package:target, relative to $HOME
links=(
    "zsh:."
    "tmux:."
    "gitconfig:."
    "nvim:.config/nvim"
    "wezterm:.config/wezterm"
    "ghostty:.config/ghostty"
    "bat:.config/bat"
    "eza:.config/eza"
    "fastfetch:.config/fastfetch"
)
stow_ignore=(--ignore='\.DS_Store' --ignore='\.log$')

install_packages() {
    if ! command -v brew >/dev/null 2>&1; then
        notes+=("Install Homebrew (https://brew.sh), then run ./bootstrap.sh --packages again.")
        return
    fi
    say "Installing tools from the Brewfile"
    run brew bundle --file "$repo/Brewfile"
}

install_shell() {
    local custom="${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}"
    clone() {
        if [ -d "$2" ]; then
            printf '    ok   %s\n' "${2/#$HOME/$tilde}"
        else
            run git clone --depth=1 "$1" "$2"
        fi
    }
    say "Oh My Zsh and plugins"
    # Cloned directly: the upstream installer would replace ~/.zshrc.
    clone https://github.com/ohmyzsh/ohmyzsh.git "$HOME/.oh-my-zsh"
    clone https://github.com/romkatv/powerlevel10k.git "$custom/themes/powerlevel10k"
    clone https://github.com/zsh-users/zsh-autosuggestions.git "$custom/plugins/zsh-autosuggestions"
    clone https://github.com/zsh-users/zsh-syntax-highlighting.git "$custom/plugins/zsh-syntax-highlighting"
    if [ "$(basename "${SHELL:-}")" != zsh ]; then
        notes+=("Make zsh your login shell: chsh -s \"\$(command -v zsh)\"")
    fi
}

# Print the paths stow refuses to replace, one per line, relative to the target.
# Covers the messages of Stow 2.3 (Ubuntu, Debian) and 2.4 (Homebrew).
stow_conflicts() {
    stow -n -v -d "$repo" -t "$2" "${stow_ignore[@]}" "$1" 2>&1 |
        sed -n -e 's/.* over existing target \(.*\) since .*/\1/p' \
            -e 's/.*existing target is neither a link nor a directory: \(.*\)$/\1/p' \
            -e 's/.*existing target is not owned by stow: \(.*\)$/\1/p' || true
}

backup_path() {
    local from="$1" to
    if [ "$dry_run" = 1 ]; then
        printf '    would back up %s under ~/.dotfiles-backup/\n' "${from/#$HOME/$tilde}"
        return
    fi
    if [ -z "$backup" ]; then
        mkdir -p "$HOME/.dotfiles-backup"
        backup="$(mktemp -d "$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S).XXXXXX")"
    fi
    to="$backup/$2"
    printf '    backup %s -> %s\n' "${from/#$HOME/$tilde}" "${to/#$HOME/$tilde}"
    mkdir -p "$(dirname "$to")"
    mv "$from" "$to"
}

link_package() {
    local package="$1" target="$HOME" sub=""
    if [ "$2" != . ]; then
        target="$HOME/$2"
        sub="$2/"
    fi
    if [ ! -d "$repo/$package" ]; then
        return
    fi
    if [ -L "$target" ]; then
        if [ "$target" -ef "$repo/$package" ]; then
            printf '    ok   %s (directory link)\n' "${target/#$HOME/$tilde}"
            return
        fi
    fi
    if [ -L "$target" ] || { [ -e "$target" ] && [ ! -d "$target" ]; }; then
        backup_path "$target" "$2"
        if [ "$dry_run" = 1 ]; then
            printf '    would create %s and link %s\n' "${target/#$HOME/$tilde}" "$package"
            return
        fi
    fi
    if [ "$dry_run" = 0 ]; then
        mkdir -p "$target"
    elif [ ! -d "$target" ]; then
        printf '    would create %s and link %s\n' "${target/#$HOME/$tilde}" "$package"
        return
    fi

    if [ "$have_stow" = 1 ]; then
        local conflict
        while IFS= read -r conflict; do
            [ -n "$conflict" ] || continue
            backup_path "$target/$conflict" "$sub$conflict"
        done < <(stow_conflicts "$package" "$target")
    fi

    if [ "$dry_run" = 1 ]; then
        printf '    would link %s -> %s\n' "$package" "${target/#$HOME/$tilde}"
    else
        stow -R -d "$repo" -t "$target" "${stow_ignore[@]}" "$package"
        printf '    ok   %s -> %s\n' "$package" "${target/#$HOME/$tilde}"
    fi
}

enable_git_hooks() {
    local current hooks_dir hook
    current="$(git -C "$repo" config --get core.hooksPath || true)"
    if [ "$current" = .githooks ]; then
        printf '    ok   core.hooksPath = .githooks\n'
    elif [ -z "$current" ]; then
        hooks_dir="$(git -C "$repo" rev-parse --path-format=absolute --git-path hooks)"
        for hook in "$hooks_dir"/*; do
            case "$hook" in *.sample) continue ;; esac
            if [ -f "$hook" ] && [ -x "$hook" ]; then
                notes+=("Existing hooks in '$hooks_dir'; integrate them with .githooks before switching.")
                return
            fi
        done
        run git -C "$repo" config --local core.hooksPath .githooks
    else
        notes+=("core.hooksPath is already '$current'; merge it with .githooks by hand.")
    fi
}

[ "$packages" = 1 ] && install_packages
[ "$shell" = 1 ] && install_shell

if ! command -v git >/dev/null 2>&1; then
    echo 'git is required. Install it first, or run ./bootstrap.sh --packages.' >&2
    exit 1
fi
have_stow=1
if ! command -v stow >/dev/null 2>&1; then
    if [ "$dry_run" = 0 ]; then
        echo 'stow is required. Install it first, or run ./bootstrap.sh --packages.' >&2
        exit 1
    fi
    have_stow=0
    notes+=("Stow is unavailable. This preview lists planned links but cannot check for file conflicts.")
fi

say "Linking configs"
# A real ~/.config first: otherwise stowing tmux (which has .config/tmux) folds
# ~/.config into a link to tmux/.config, and later packages land in the repo.
run mkdir -p "$HOME/.config"
for entry in "${links[@]}"; do
    link_package "${entry%%:*}" "${entry#*:}"
done

say "Linking shared agent skills"
if [ "$dry_run" = 1 ]; then
    printf '    would run: %s\n' "$repo/agents/install.sh"
else
    bash "$repo/agents/install.sh" | sed 's/^/    /'
fi

say "Enabling Git hooks for this checkout"
enable_git_hooks

if command -v bat >/dev/null 2>&1; then
    say "Registering the bat theme"
    run bat cache --build >/dev/null
fi

if [ -d "$backup" ]; then
    notes+=("Replaced files were moved to ${backup/#$HOME/$tilde}.")
fi
command -v gh >/dev/null 2>&1 && ! gh auth status >/dev/null 2>&1 &&
    notes+=("Log in for Git over HTTPS: gh auth login")
[ -d "$HOME/.oh-my-zsh" ] || notes+=("Oh My Zsh is missing: ./bootstrap.sh --shell")
notes+=('Run nvim --headless "+Lazy! restore" +qa, then open nvim and run :ConfigHealth.')

say "Done"
for note in "${notes[@]}"; do
    printf '  - %s\n' "$note"
done
