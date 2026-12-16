#!/usr/bin/env bash
set -euo pipefail
staging=''
backup=''
activated=0
plugin_backup=''
plugins_started=0
install_lock=''
finish() {
    local result=$?
    if ((result != 0)); then
        if ((plugins_started)); then
            if [[ -e $plugins || -L $plugins ]]; then
                mv "$plugins" "$plugin_backup/failed" ||
                    printf 'Could not move incomplete plugins at: %s\n' "$plugins" >&2
            fi
            if [[ -e $plugin_backup/lazy || -L $plugin_backup/lazy ]]; then
                if [[ ! -e $plugins && ! -L $plugins ]] && mv "$plugin_backup/lazy" "$plugins"; then
                    printf 'Restored previous plugins: %s\n' "$plugins" >&2
                else
                    printf 'Previous plugins are still saved at: %s\n' "$plugin_backup/lazy" >&2
                fi
            fi
        fi
        local can_restore=1
        if ((activated)) && [[ -e $config_dir || -L $config_dir ]]; then
            local failed="$config_dir.install-failed-$(date +%Y%m%d-%H%M%S)-$$"
            if mv "$config_dir" "$failed"; then
                printf 'Incomplete config saved at: %s\n' "$failed" >&2
            else
                can_restore=0
            fi
        fi
        if ((can_restore)) && [[ -n $backup && ( -e $backup || -L $backup ) ]]; then
            if mv "$backup" "$config_dir"; then
                printf 'Restored previous config: %s\n' "$config_dir" >&2
            fi
        fi
    fi
    if [[ -n $plugin_backup ]]; then rmdir "$plugin_backup" 2>/dev/null || :; fi
    if [[ -n $staging && -d $staging ]]; then rm -rf -- "$staging"; fi
    if [[ -n $install_lock ]]; then rmdir "$install_lock"; fi
    return "$result"
}
trap finish EXIT
trap "exit 129" HUP
trap "exit 130" INT
trap "exit 143" TERM
trap 'printf "Installation failed at line %s. Fix the error above and rerun.\n" "$LINENO" >&2' ERR

[[ $(id -u) != 0 ]] || { echo 'Run as your regular user, not root.' >&2; exit 1; }
case "$(uname -s):$(uname -m)" in
    Darwin:arm64|Darwin:x86_64|Linux:x86_64|Linux:aarch64) ;;
    *) echo 'Supported: macOS, Linux/WSL2 on x86_64 or ARM64.' >&2; exit 1 ;;
esac

# Prefer prebuilt binaries, including on Intel Macs without Homebrew bottles.
install_manager() {
    local url=$1 script
    script=$(mktemp)
    if ! curl -fsSL --retry 3 "$url" -o "$script" || ! sh "$script"; then
        rm -f "$script"
        return 1
    fi
    rm -f "$script"
}

setup_runtimes() {
    local tools=(node@24 pnpm@12 java@temurin-25)
    if ((with_maven)); then tools+=(maven@3); fi
    local bins python tool version
    local resolved=()
    export PATH="$HOME/.local/bin:$PATH"
    command -v mise >/dev/null || MISE_INSTALL_PATH="$HOME/.local/bin/mise" install_manager https://mise.run
    command -v uv >/dev/null || UV_UNMANAGED_INSTALL="$HOME/.local/bin" install_manager https://astral.sh/uv/install.sh
    # Reuse installed releases in the requested major line in both modes.
    for tool in "${tools[@]}"; do
        version=$(mise latest --installed "$tool" 2>/dev/null || true)
        if [[ -n $version ]]; then tool="${tool%@*}@$version"; fi
        resolved+=("$tool")
    done
    if [[ $mode == --runtimes ]]; then
        mise use --global --pin "${resolved[@]}"
        uv python install 3.13 --default
    else
        mise install --yes "${resolved[@]}"
        uv python install 3.13 --no-bin
    fi
    python=$(uv python find --system --no-project --managed-python 3.13)
    bins=$(mise bin-paths "${resolved[@]}")
    JAVA_HOME=$(mise where java@temurin-25)
    export JAVA_HOME
    SUNGP_INSTALL_PATH="${python%/*}:${bins//$'\n'/:}"
    if [[ -d $HOME/.local/bin ]]; then SUNGP_INSTALL_PATH+=":$HOME/.local/bin"; fi
    export SUNGP_INSTALL_PATH SUNGP_INSTALL_JAVA_HOME="$JAVA_HOME"
    export PATH="$SUNGP_INSTALL_PATH:$PATH"
    node -v
    npm -v
    pnpm -v
    python3 -V
    java -version
    if ((with_maven)); then mvn -v; fi
}

mode=full
with_maven=0
for arg in "$@"; do
    case "$arg" in
        --runtimes) mode=$arg ;;
        --with-maven) with_maven=1 ;;
        *) echo 'Usage: install.sh [--runtimes] [--with-maven]' >&2; exit 2 ;;
    esac
done
if [[ $mode == --runtimes ]]; then
    cd "$HOME"
    setup_runtimes
    echo 'Runtime defaults configured. Start a new shell with mise activated.'
    exit 0
fi

check_nvim() {
    nvim --headless -u NONE -i NONE --noplugin '+if !has("nvim-0.12") | cquit 1 | endif' +qa ||
        { echo 'Neovim 0.12+ required. Upgrade nvim on PATH and rerun.' >&2; exit 1; }
}
if command -v nvim >/dev/null; then check_nvim; fi

if [[ $(uname -s) == Linux ]]; then
    if command -v apt-get >/dev/null; then
        sudo apt-get update
        sudo apt-get install -y build-essential procps curl file git ca-certificates wl-clipboard xclip
    elif command -v dnf >/dev/null; then
        sudo dnf install -y gcc gcc-c++ make procps-ng curl file git ca-certificates wl-clipboard xclip
    elif command -v pacman >/dev/null; then
        sudo pacman -Syu --needed --noconfirm base-devel procps-ng curl file git ca-certificates wl-clipboard xclip
    else
        echo 'Supported Linux package managers: apt-get, dnf, pacman.' >&2; exit 1
    fi
fi

if ! command -v brew >/dev/null; then
    for candidate in /opt/homebrew/bin/brew /usr/local/bin/brew /home/linuxbrew/.linuxbrew/bin/brew; do
        if [[ -x $candidate ]]; then eval "$("$candidate" shellenv)"; break; fi
    done
fi
if ! command -v brew >/dev/null; then
    installer=$(mktemp)
    curl --fail --location --retry 3 https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh -o "$installer"
    /bin/bash "$installer"
    rm -f "$installer"
    for candidate in /opt/homebrew/bin/brew /usr/local/bin/brew /home/linuxbrew/.linuxbrew/bin/brew; do
        if [[ -x $candidate ]]; then eval "$("$candidate" shellenv)"; break; fi
    done
fi
# Respect tools already supplied by MacPorts, Xcode or a user install.
missing=()
for pair in nvim:neovim git curl rg:ripgrep fd fzf lazygit make unzip gzip go clang-format; do
    command -v "${pair%%:*}" >/dev/null || missing+=("${pair##*:}")
done
if (("${#missing[@]}")); then brew install "${missing[@]}"; fi
if [[ $(uname -s) == Darwin ]] && ! command -v pngpaste >/dev/null; then
    brew install pngpaste || echo 'Optional pngpaste unavailable.' >&2
fi

check_nvim
brew_prefix=$(brew --prefix)
shellenv_line="eval \"\$(\"$brew_prefix/bin/brew\" shellenv)\""
login_shell=${SHELL:-/bin/bash}
case "${login_shell##*/}" in
    zsh) profiles=("$HOME/.zprofile" "$HOME/.zshrc") ;;
    bash) profiles=("$HOME/.bashrc" "$HOME/.profile"); [[ ! -f $HOME/.bash_profile ]] || profiles+=("$HOME/.bash_profile") ;;
    *) profiles=("$HOME/.profile") ;;
esac
for profile in "${profiles[@]}"; do
    if [[ -L $profile ]]; then
        if ! grep -Fqx "$shellenv_line" "$profile" 2>/dev/null; then
            printf 'Linked profile %s: add this line manually if needed:\n%s\n' "$profile" "$shellenv_line"
        fi
        continue
    fi
    touch "$profile"
    if ! grep -Fqx "$shellenv_line" "$profile"; then printf '\n%s\n' "$shellenv_line" >> "$profile"; fi
done
cd "$HOME"
setup_runtimes
SUNGP_INSTALL_PATH="$SUNGP_INSTALL_PATH:$brew_prefix/bin"
if [[ -d $brew_prefix/sbin ]]; then SUNGP_INSTALL_PATH="$SUNGP_INSTALL_PATH:$brew_prefix/sbin"; fi
export PATH="$SUNGP_INSTALL_PATH:$PATH"

config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/nvim"
data_dir="${XDG_DATA_HOME:-$HOME/.local/share}/nvim"
repo=https://github.com/sung2708/nvim-config.git
mkdir -p "$data_dir"
if ! mkdir "$data_dir/install.lock"; then
    printf 'Could not lock the install. Check for another installer before removing %s.\n' "$data_dir/install.lock" >&2
    exit 1
fi
install_lock="$data_dir/install.lock"
mkdir -p "$(dirname "$config_dir")"
if [[ -L $config_dir/lua && -f $config_dir/bin/bootstrap.lua && -f $config_dir/init.lua ]]; then
    echo "Using linked Neovim configuration at $config_dir"
elif [[ -d $config_dir/.git ]] && [[ $(git -C "$config_dir" remote get-url origin) =~ github.com[:/]sung2708/nvim-config(\.git)?$ ]]; then
    [[ -f $config_dir/bin/bootstrap.lua ]] || { echo 'Update this checkout to include bin/bootstrap.lua, then rerun.' >&2; exit 1; }
else
    staging=$(mktemp -d "$(dirname "$config_dir")/nvim-install.XXXXXX")
    git clone "$repo" "$staging"
    [[ -f $staging/bin/bootstrap.lua ]] || { echo 'Repository does not contain the installer yet.' >&2; exit 1; }
    if [[ -e $config_dir || -L $config_dir ]]; then
        backup="$config_dir.backup-$(date +%Y%m%d-%H%M%S)-$$"
        mv "$config_dir" "$backup"
        printf 'Previous config: %s\n' "$backup"
    fi
    mv "$staging" "$config_dir"
    activated=1
fi

export NVIM_APPNAME=nvim
unset VIMINIT EXINIT
npm install --prefix "$data_dir/nvim-config/toolchain" --no-audit --no-fund --save-exact tree-sitter-cli@0.26.11
export PATH="$data_dir/nvim-config/toolchain/node_modules/tree-sitter-cli:$data_dir/nvim-config/toolchain/node_modules/.bin:$PATH"
export SUNGP_INSTALL_PATH="$data_dir/nvim-config/toolchain/node_modules/tree-sitter-cli:$data_dir/nvim-config/toolchain/node_modules/.bin:$SUNGP_INSTALL_PATH"
plugins="$data_dir/lazy"
plugin_backup=$(mktemp -d "$data_dir/lazy-backup.XXXXXX")
if [[ -e $plugins || -L $plugins ]]; then
    mv "$plugins" "$plugin_backup/lazy"
    printf 'Previous plugins saved at: %s\n' "$plugin_backup/lazy"
fi
plugins_started=1
# No Python remote plugins are used, so no pynvim provider is installed;
# the config keeps the Python provider off for faster .py startup.
nvim --headless -u NONE -i NONE -l "$config_dir/bin/bootstrap.lua" --plugins
nvim --headless -u NONE -i NONE -l "$config_dir/bin/bootstrap.lua"
activated=0
backup=''
printf '\nInstalled. Open Neovim: %s .\n' "$(command -v nvim)"
printf 'Open a new terminal to use nvim from PATH.\n'
