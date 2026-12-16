#!/usr/bin/env bash
# Exercise the installer without touching real profiles, packages or plugins.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" PATH="$tmp/bin:/usr/bin:/bin" SHELL=/bin/bash
export XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share"
mkdir -p "$tmp/bin" "$XDG_CONFIG_HOME/nvim"
for item in lua init.lua bin; do ln -s "$root/$item" "$XDG_CONFIG_HOME/nvim/$item"; done
cat > "$tmp/bin/mock" <<'MOCK'
#!/bin/bash
name=${0##*/}
echo "$name $*" >> "$HOME/log"
case "$name $1" in
    'uname -s') echo Darwin ;;
    'uname -m') echo x86_64 ;;
    'brew --prefix') echo "$HOME" ;;
    'mise latest') [[ $3 != node@24 ]] || echo 24.1.0 ;;
    'mise bin-paths') echo "${0%/*}" ;;
    'uv python') echo "${0%/*}/python3" ;;
    'mise where') echo /usr ;;
    'git clone')
        mkdir -p "$3/bin"
        touch "$3/bin/bootstrap.lua" ;;
    'nvim '*)
        if [[ $* == *'nvim-0.12'* ]]; then exit "${OLD_NVIM:-0}"; fi
        echo "$SUNGP_INSTALL_PATH" >> "$HOME/log"
        mkdir -p "$XDG_DATA_HOME/nvim/lazy"
        touch "$XDG_DATA_HOME/nvim/lazy/new"
        if [[ $* == *--plugins* ]]; then
            case ${FAIL_STAGE:-} in
                plugins) exit 7 ;;
                interrupt) kill -TERM "$PPID"; exit 143 ;;
            esac
        elif [[ ${FAIL_STAGE:-} == verify ]]; then
            exit 8
        fi ;;
esac
MOCK
chmod +x "$tmp/bin/mock"
for cmd in uname brew git nvim mise uv npm node pnpm java mvn python3 rg fd fzf lazygit go clang-format pngpaste; do
    ln -s mock "$tmp/bin/$cmd"
done
install="$root/bin/install.sh"
if OLD_NVIM=1 bash "$install" 2>/dev/null; then exit 1; fi
[[ ! -f $HOME/.profile ]]
if bash "$install" --runtimes full 2>/dev/null; then exit 1; fi
bash "$install" --runtimes
grep -q 'mise use --global --pin node@24.1.0 pnpm@12' "$HOME/log"
! grep -Eq 'maven|mvn|bootstrap.lua' "$HOME/log" || exit 1
bash "$install"
grep -q 'bootstrap.lua --plugins' "$HOME/log"
! grep -Eq 'maven|mvn|/\.local/bin' "$HOME/log" || exit 1
bash "$install" --with-maven --runtimes
grep -q 'mise use .*maven@3' "$HOME/log"
grep -q '^mvn -v' "$HOME/log"

config="$XDG_CONFIG_HOME/nvim"
data="$XDG_DATA_HOME/nvim"
mkdir "$data/install.lock"
if bash "$install" >/dev/null 2>&1; then exit 1; fi
[[ -d $data/install.lock && -L $config/lua ]]
rmdir "$data/install.lock"
mv "$data/lazy" "$data/success"
mkdir "$data/lazy"
touch "$data/lazy/previous"
for stage in plugins verify interrupt; do
    if FAIL_STAGE=$stage bash "$install" >"$HOME/$stage.log" 2>&1; then exit 1; fi
    [[ -L $config/lua && -f $data/lazy/previous && ! -e $data/lazy/new && ! -e $data/install.lock ]]
done
mv "$config" "$HOME/linked"
mkdir "$config"
touch "$config/previous"
if FAIL_STAGE=verify bash "$install" >/dev/null 2>&1; then exit 1; fi
[[ -f $config/previous && -f $data/lazy/previous && ! -e $data/install.lock ]]
