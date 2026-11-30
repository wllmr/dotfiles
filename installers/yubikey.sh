#!/usr/bin/env bash
# Copy defaults only when absent. Never replace existing user configuration.
install_yubikey_config() (
  umask 077
  local ssh_home="$HOME/.ssh" gpg_home="${GNUPGHOME:-$HOME/.gnupg}" file
  mkdir -p "$ssh_home/config.d" "$gpg_home"
  chmod 700 "$ssh_home" "$ssh_home/config.d" "$gpg_home"
  for file in gpg.conf gpg-agent.conf; do
    if [[ ! -e "$gpg_home/$file" && ! -L "$gpg_home/$file" ]]; then
      (set -o noclobber; cat "$DOTFILES_DIR/gnupg/$file" > "$gpg_home/$file") || return 1
      if [[ "$file" == gpg-agent.conf && "$(uname -s)" == Darwin ]] && command -v pinentry-mac >/dev/null; then
        printf 'pinentry-program %s\n' "$(command -v pinentry-mac)" >> "$gpg_home/$file"
      fi
    fi
  done
  if [[ ! -e "$ssh_home/config" && ! -L "$ssh_home/config" ]]; then
    (set -o noclobber; cat "$DOTFILES_DIR/ssh/config" > "$ssh_home/config") || return 1
  else
    log "Preserving existing SSH config; add Include ~/.ssh/config.d/*.conf near the top if desired."
  fi
  file="$ssh_home/config.d/github.conf.example"
  if [[ ! -e "$file" && ! -L "$file" ]]; then
    (set -o noclobber; cat "$DOTFILES_DIR/ssh/config.d/github.conf.example" > "$file") || return 1
  fi
)
