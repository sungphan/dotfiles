# Tools these dotfiles call. Install with: brew bundle --file Brewfile
# Required only: HOMEBREW_DOTFILES_MINIMAL=1 brew bundle --file Brewfile
# Neovim's language servers and formatters are installed by Mason, not here.

# Required: the configs call these directly
brew "zsh"
brew "tmux"
brew "neovim"
brew "git"
brew "stow"
brew "gh"
brew "fzf"
brew "fd"
brew "ripgrep"
brew "bat"
brew "eza"
brew "zoxide"
brew "git-delta"
brew "gitleaks"
cask "font-jetbrains-mono-nerd-font" if OS.mac?

unless ENV["HOMEBREW_DOTFILES_MINIMAL"] == "1"
  # Optional: each one backs an alias, a command or a status block of its own
  cask "wezterm" if OS.mac?
  brew "yazi"
  brew "git-lfs"
  brew "fastfetch"
  brew "thefuck"
  brew "lazygit"
  brew "lazydocker"
  brew "jq"
  brew "media-control" if OS.mac?
  brew "tree-sitter-cli"
end
