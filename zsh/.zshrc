# Portable Zsh settings for Alpine, Arch Linux, Ubuntu, Kali and macOS.
# Swedish regional formats and UTF-8, with English command messages.
# LC_ALL would override the individual settings, including LC_MESSAGES.
unset LC_ALL
export LANG=sv_SE.UTF-8
export LC_CTYPE=sv_SE.UTF-8
export LC_MESSAGES=C
export LANGUAGE=en

# Homebrew environment is needed on Apple Silicon and Intel macOS.
if [[ -x /opt/homebrew/bin/brew ]]; then
  eval "$(/opt/homebrew/bin/brew shellenv)"
elif [[ -x /usr/local/bin/brew ]]; then
  eval "$(/usr/local/bin/brew shellenv)"
fi
# Prefer Homebrew OpenSSH, which supports FIDO2 security keys.
if [[ $OSTYPE == darwin* && -n ${HOMEBREW_PREFIX:-} && -x "$HOMEBREW_PREFIX/opt/openssh/bin/ssh" ]]; then
  export PATH="$HOMEBREW_PREFIX/opt/openssh/bin:$PATH"
fi
# GnuPG pinentry needs the current terminal.
if [[ -t 0 ]] && (( $+commands[gpg] )); then
  export GPG_TTY="$(tty)"
fi
export PATH="$HOME/.cargo/bin:$HOME/.local/bin:$HOME/.opencode/bin:$PATH"
# nvm is a shell function; initialize it for interactive Zsh sessions.
export NVM_DIR="$HOME/.nvm"
# Alpine (musl): Node binaries come from unofficial-builds; Claude Code uses system ripgrep.
if [[ -f /etc/alpine-release ]]; then
  export NVM_NODEJS_ORG_MIRROR="${NVM_NODEJS_ORG_MIRROR:-https://unofficial-builds.nodejs.org/download/release}"
  export USE_BUILTIN_RIPGREP=0
fi
if [[ -s "$NVM_DIR/nvm.sh" ]]; then
  source "$NVM_DIR/nvm.sh" --no-use
  # Homebrew may precede an inherited nvm bin entry. Reset before selecting
  # the saved default so older nvm also puts the selected Node first.
  nvm deactivate --silent
  nvm use --silent default
fi
export EDITOR=vim
export VISUAL=vim
HISTFILE="$HOME/.zsh_history"
HISTSIZE=50000
SAVEHIST=50000
setopt APPEND_HISTORY HIST_IGNORE_DUPS HIST_IGNORE_SPACE HIST_REDUCE_BLANKS
setopt AUTO_CD AUTO_PUSHD PUSHD_IGNORE_DUPS
setopt NO_COMPLETE_ALIASES
bindkey -e

# Configure completion before the first completion initialization.
if (( $+commands[brew] || $+functions[brew] )); then
  completion_dir="$(brew --prefix)/share/zsh-completions"
  [[ ! -d "$completion_dir" ]] || fpath=("$completion_dir" $fpath)
  unset completion_dir
fi
# Alpine ships zsh-completions as a plugin directory outside the default fpath.
[[ ! -d /usr/share/zsh/plugins/zsh-completions/src ]] ||
  fpath=(/usr/share/zsh/plugins/zsh-completions/src $fpath)
autoload -Uz compinit
compinit
zstyle ':completion:*' menu select
zstyle ':completion:*' matcher-list 'm:{a-z}={A-Z}'

[[ -r "$HOME/.zsh_aliases" ]] && source "$HOME/.zsh_aliases"
if (( $+functions[compdef] && $+functions[gpsup] )); then
  compdef _git gpsup=git-push
fi

# SCM Breeze owns Git aliases and numbered file helpers; Starship owns the prompt.
[[ -s "$HOME/.scm_breeze/scm_breeze.sh" ]] && source "$HOME/.scm_breeze/scm_breeze.sh"

if (( $+commands[fzf] )); then
  if fzf_init=$(fzf --zsh 2>/dev/null); then
    eval "$fzf_init"
  else
    for fzf_dir in /usr/share/fzf /usr/share/doc/fzf/examples; do
      if [[ -r "$fzf_dir/key-bindings.zsh" ]]; then
        source "$fzf_dir/key-bindings.zsh"
        [[ ! -r "$fzf_dir/completion.zsh" ]] || source "$fzf_dir/completion.zsh"
        break
      fi
    done
  fi
  unset fzf_init fzf_dir
fi
(( $+commands[zoxide] )) && eval "$(zoxide init zsh)"
(( $+commands[starship] )) && eval "$(starship init zsh)"

# Autosuggestions before syntax highlighting; highlighting must be loaded last.
for file in \
  /usr/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh \
  /usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh \
  /opt/homebrew/share/zsh-autosuggestions/zsh-autosuggestions.zsh \
  /usr/local/share/zsh-autosuggestions/zsh-autosuggestions.zsh; do
  if [[ -r "$file" ]]; then source "$file"; break; fi
done
for file in \
  /usr/share/zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh \
  /usr/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh \
  /opt/homebrew/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh \
  /usr/local/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh; do
  if [[ -r "$file" ]]; then source "$file"; break; fi
done
