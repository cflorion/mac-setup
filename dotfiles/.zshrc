# -------
# Env
# -------

export PNPM_HOME="$HOME/Library/pnpm"
export PATH="$HOME/.local/bin:$PNPM_HOME:$PATH"

# -------
# History
# -------

HISTFILE="$HOME/.zsh_history"
HISTSIZE=50000
SAVEHIST=50000
setopt SHARE_HISTORY        # share history across sessions
setopt HIST_IGNORE_DUPS     # don't record duplicate consecutive entries
setopt HIST_IGNORE_SPACE    # don't record commands starting with a space

# -------
# Plugins (via brew)
# -------

source "$(brew --prefix)/share/zsh-autosuggestions/zsh-autosuggestions.zsh"
source "$(brew --prefix)/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"

# -------
# Aliases
# -------

alias c="cd ~/code"
alias vim="nvim"
alias lg="lazygit"
alias co="commit"
alias ll="eza -l -F --icons -a -b --no-permissions --no-user"
alias ls="eza -G -F --icons --git-ignore"
alias cat="bat --style header --style snip --style changes"
alias tree="eza -T -F -a --git-ignore -L=2"
alias dl="cd ~/Downloads"
alias ..="cd .."
alias ...="cd ../.."
alias ....="cd ../../.."
alias myip="curl http://ipecho.net/plain; echo"
alias brewup="brew update; brew upgrade; brew cleanup; brew doctor"
alias rm="trash"
alias popina-pdf='popina-pdf'
alias ms='cd ~/code/mac-setup && claude'

# -------
# fnm node version manager
# -------

eval "$(fnm env --use-on-cd --shell zsh)"

# -------
# Shell tools (zoxide, starship, atuin)
# -------

eval "$(zoxide init zsh)"
eval "$(starship init zsh)"
eval "$(atuin init zsh)"
# -------
# Ollama
# -------

source "$(brew --prefix)/share/ollama/homebrew_completions.zsh" 2>/dev/null || true
alias ol="ollama"
export OLLAMA_DEFAULT_MODEL="mistral-small3.2"

# LM Studio CLI
export PATH="$PATH:$HOME/.lmstudio/bin"

# -------
# yazi — cd on exit
# -------

function y() {
  local tmp cwd
  tmp="$(mktemp -t yazi-cwd.XXXXXX)"
  yazi "$@" --cwd-file="$tmp"
  if cwd="$(command cat -- "$tmp")" && [ -n "$cwd" ] && [ "$cwd" != "$PWD" ]; then
    builtin cd -- "$cwd"
  fi
  rm -f -- "$tmp"
}

# bun (installed by its own curl installer, not Homebrew)
[ -s "$HOME/.bun/_bun" ] && source "$HOME/.bun/_bun"
export BUN_INSTALL="$HOME/.bun"
export PATH="$BUN_INSTALL/bin:$PATH"

# Enable programmable sdb completion features.
if [ -f ~/.sdb/.sdb-completion.bash ]; then
 source ~/.sdb/.sdb-completion.bash
fi

export INSTALLED_PATH="/Users/ion/.tizen-extension-platform/server/sdktools/data"

export PATH=$INSTALLED_PATH:$PATH

export TIZEN_SDK_ROOT="/Users/ion/.tizen-extension-platform/server/sdktools/data"

export PATH=$TIZEN_SDK_ROOT:$PATH

export TIZEN_SDK="/Users/ion/.tizen-extension-platform/server/sdktools/data"

export PATH=$TIZEN_SDK:$PATH

export TIZEN_TOOLS_PATH="/Users/ion/.tizen-extension-platform/server/sdktools/data/tools"

export PATH=$TIZEN_TOOLS_PATH:$PATH

export TIZEN_CLI_PATH="/Users/ion/.tizen-extension-platform/server/sdktools/data/tools/ide/bin"

export PATH=$TIZEN_CLI_PATH:$PATH
