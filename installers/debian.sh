#!/usr/bin/env bash
# Shared apt-based package setup for Ubuntu and Kali.
install_packages() {
  sudo apt-get update
  sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y zsh zsh-autosuggestions zsh-syntax-highlighting git curl wget less vim ruby ca-certificates fzf build-essential ripgrep jq openssh-client gnupg scdaemon pinentry-curses libfido2-1 pcscd libccid
  for pkg in gh eza bat zoxide zsh-completions fd-find yubikey-manager; do
    if apt-cache show "$pkg" >/dev/null 2>&1; then
      sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y "$pkg"
    else
      log "WARNING: $pkg unavailable in configured apt repositories."
    fi
  done
  install_go_yq_binary
  has starship || install_starship_binary
}

install_optional_packages() {
  if [[ "$INSTALL_DOCKER" == 1 ]]; then
    for pkg in docker.io docker-compose-v2; do
      if apt-cache show "$pkg" >/dev/null 2>&1; then
        sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y "$pkg"
      else
        log "WARNING: Docker package $pkg unavailable in configured repositories."
      fi
    done
  fi
}

