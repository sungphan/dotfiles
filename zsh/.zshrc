# ─────────────────────────────────────────────────────────────────────────────
# Powerlevel10k instant prompt — keep at the very top. Nothing above this line
# may print to the terminal.
# ─────────────────────────────────────────────────────────────────────────────
if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

# ─────────────────────────────────────────────────────────────────────────────
# Environment and PATH (set once, before any tool is initialised)
# ─────────────────────────────────────────────────────────────────────────────
export EDITOR="nvim"
export VISUAL="nvim"

# Go: the default GOPATH is ~/go. Hard-coding it avoids starting `go` on every
# shell. If you changed it with `go env -w GOPATH=...`, put that path here.
export GOPATH="${GOPATH:-$HOME/go}"
export BUN_INSTALL="$HOME/.bun"

typeset -U path PATH # never add the same directory twice
path=(
  $HOME/.local/bin
  $HOME/.local/share/node-cli/bin
  ${CARGO_HOME:-$HOME/.cargo}/bin
  $HOME/.antigravity-ide/antigravity-ide/bin
  /opt/local/bin /opt/local/sbin # MacPorts: tmux, nvim, fzf, ...
  $BUN_INSTALL/bin
  $path
  /usr/local/go/bin
  $GOPATH/bin
  "/Applications/Visual Studio Code.app/Contents/Resources/app/bin"
)
export PATH

# ─────────────────────────────────────────────────────────────────────────────
# History
# ─────────────────────────────────────────────────────────────────────────────
HISTSIZE=100000
SAVEHIST=100000
setopt hist_ignore_all_dups hist_ignore_space hist_reduce_blanks share_history

# ─────────────────────────────────────────────────────────────────────────────
# Oh My Zsh + Powerlevel10k
# ─────────────────────────────────────────────────────────────────────────────
export ZSH="$HOME/.oh-my-zsh"
ZSH_THEME="powerlevel10k/powerlevel10k"
zstyle ':omz:update' mode reminder # ask in the prompt instead of blocking startup
zstyle ':omz:update' frequency 14

ZSH_AUTOSUGGEST_STRATEGY=(history completion)
ZSH_AUTOSUGGEST_BUFFER_MAX_SIZE=20 # skip suggestions for long pasted commands

# zsh-fzf-history-search was removed: `fzf --zsh` below already binds Ctrl-R
# to fuzzy history search, and both plugins fought over the same key.
# zsh-syntax-highlighting is loaded at the end of this file instead, after
# every other widget (fzf, zoxide) exists, as its README requires.
plugins=(
  git
  zsh-autosuggestions
)

source "$ZSH/oh-my-zsh.sh"
[[ -f ~/.p10k.zsh ]] && source ~/.p10k.zsh

# ─────────────────────────────────────────────────────────────────────────────
# Tools
# ─────────────────────────────────────────────────────────────────────────────
# Zoxide replaces cd (cd foo jumps to the best "foo" you have visited).
eval "$(zoxide init zsh --cmd cd)"

# FZF: Ctrl-R history, Ctrl-T files, Alt-C directories.
eval "$(fzf --zsh)"
export FZF_DEFAULT_COMMAND="fd --hidden --strip-cwd-prefix --exclude .git"
export FZF_CTRL_T_COMMAND="$FZF_DEFAULT_COMMAND"
export FZF_ALT_C_COMMAND="fd --type=d --hidden --strip-cwd-prefix --exclude .git"

# Catppuccin Mocha (same palette as WezTerm, Neovim and bat). No `bg` so the
# translucent terminal background shows through.
export FZF_DEFAULT_OPTS=" \
  --height=60% --layout=reverse --border=rounded \
  --color=bg+:#313244,spinner:#f5e0dc,hl:#f38ba8 \
  --color=fg:#cdd6f4,header:#f38ba8,info:#cba6f7,pointer:#f5e0dc \
  --color=marker:#b4befe,fg+:#cdd6f4,prompt:#cba6f7,hl+:#f38ba8 \
  --color=border:#6c7086,label:#cdd6f4"

show_file_or_dir_preview="if [ -d {} ]; then eza --tree --color=always {} | head -200; else bat -n --color=always --line-range :500 {}; fi"
export FZF_CTRL_T_OPTS="--preview '$show_file_or_dir_preview'"
export FZF_ALT_C_OPTS="--preview 'eza --tree --color=always {} | head -200'"

export BAT_THEME="Catppuccin Mocha"
export EZA_CONFIG_DIR="${EZA_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/eza}"

# TheFuck starts Python (~100–600 ms) just to define an alias. Load it the
# first time you actually type `fuck` (or `f`).
function fuck {
  unfunction fuck
  eval "$(thefuck --alias)"
  fuck "$@"
}

# Yazi: `y` opens yazi and cd's into the folder you were in when you quit.
unalias y 2>/dev/null; function y {
  local tmp cwd result=0
  tmp="$(mktemp -t "yazi-cwd.XXXXXX")" || return
  yazi "$@" --cwd-file="$tmp" || result=$?
  if ((result == 0)); then
    IFS= read -r -d '' cwd < "$tmp"
    if [[ -n "$cwd" && "$cwd" != "$PWD" ]]; then
      cd "$cwd" || result=$?
    fi
  fi
  rm -f -- "$tmp"
  return "$result"
}

# Bun completions
[[ -s "$BUN_INSTALL/_bun" ]] && source "$BUN_INSTALL/_bun"

# Optional (uncomment when needed):
# eval "$(direnv hook zsh)"
# eval "$(uv generate-shell-completion zsh)"
#  ─────────────────────────────────────────────────────────────────────────────
# My claude
#  ─────────────────────────────────────────────────────────────────────────────
myclaude() {
  env -u ANTHROPIC_BASE_URL \
      -u ANTHROPIC_AUTH_TOKEN \
      -u ANTHROPIC_API_KEY \
      -u ANTHROPIC_MODEL \
      -u CLAUDE_CODE_OAUTH_TOKEN \
      CLAUDE_CONFIG_DIR="$HOME/.claude-personal" \
      claude "$@"
}
# ─────────────────────────────────────────────────────────────────────────────
# Aliases
# ─────────────────────────────────────────────────────────────────────────────
alias cls='clear'
alias s='exec zsh'                         # reload the shell cleanly
alias ez='nvim ~/.zshrc'                   # was `zsh`, which hid the zsh command
alias ew='nvim ~/.config/wezterm/wezterm.lua'
alias e='exit'

alias ls='eza --icons=always --group-directories-first'
alias ll='eza -lh --icons=always --git --group-directories-first'
alias la='ll -a'
alias lt='eza --tree --level=2 --icons=always'

alias nv='cd ~/.config/nvim && nvim'       # config is init.lua, not init.vim
alias nw='nvim ~/.config/wezterm/wezterm.lua'
alias nt='nvim ~/.tmux.conf'

alias f='fuck'
alias lzg='lazygit'
alias lzd='lazydocker'

alias vi='nvim'
alias vim='nvim'

# ── C++───────────────────────────────────────────────────────────────────────
cpp() (
  local src=$1; shift
  [[ -f $src ]] || { print -u2 "File not found: $src"; return 1; }
  local build_dir out
  build_dir="$(mktemp -d "${TMPDIR:-/tmp}/cpp.XXXXXX")" || return 1
  out="$build_dir/program"
  trap 'rm -r -- "$build_dir"' EXIT
  c++ -std=c++20 -Wall -Wextra -Wpedantic -g \
    -fsanitize=address,undefined ${=CXXFLAGS_EXTRA} "$src" -o "$out" && MallocNanoZone=0 "$out" "$@"
)
cppb() {
  local src=$1 out=${1:r}
  [[ -f $src ]] || { print -u2 "File not found: $src"; return 1; }
  (setopt noclobber; : > "$out") || return 1
  if ! c++ -std=c++20 -Wall -Wextra -Werror -O2 "$src" -o "$out"; then
    unlink "$out"
    return 1
  fi
}

# ── Go ──────────────────────────────────────────────────────────────────────
source "${${(%):-%x}:A:h}/.go.zsh"

# (alias y='yazi' removed: it overrode the y() function above)

# ─────────────────────────────────────────────────────────────────────────────
# Syntax highlighting — must be the last thing sourced.
# ─────────────────────────────────────────────────────────────────────────────
zsh_hl="${ZSH_CUSTOM:-$ZSH/custom}/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
[[ -r "$zsh_hl" ]] && source "$zsh_hl"
unset zsh_hl

# ─────────────────────────────────────────────────────────────────────────────
# pnpm
# ─────────────────────────────────────────────────────────────────────────────
if [[ $OSTYPE == darwin* ]]; then
  export PNPM_HOME="${PNPM_HOME:-$HOME/Library/pnpm}"
else
  export PNPM_HOME="${PNPM_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/pnpm}"
fi
[[ -d "$PNPM_HOME" ]] && path+=("$PNPM_HOME")
if [[ -d "$PNPM_HOME/bin" ]]; then
  path+=("$PNPM_HOME/bin")
fi

# Keep shims available before the first prompt and activate per-project versions.
if (( $+commands[mise] )); then
  path=("${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}/shims" $path)
  eval "$(mise activate zsh)"
fi
