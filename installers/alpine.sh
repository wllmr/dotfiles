#!/usr/bin/env bash
# Alpine Linux (musl, BusyBox, OpenRC). Several packages are in the community repository.

# Alpine commonly provides doas instead of sudo.
if ! has sudo && has doas; then
  sudo() { doas "$@"; }
fi

install_packages() {
  if ! has sudo; then
    log "Install sudo or doas and grant your user access first (e.g. apk add doas)."
    exit 1
  fi
  sudo apk update
  # GNU userland avoids BusyBox incompatibilities in nvm and SCM Breeze.
  # shadow supplies usermod; libgcc/libstdc++ are needed by musl Node.js and Claude Code.
  sudo apk add zsh git curl wget less vim ruby ca-certificates fzf build-base ripgrep jq \
    shadow coreutils findutils grep sed tar xz ncurses libgcc libstdc++ openssh-client-default gnupg pinentry libfido2
  local pkg
  for pkg in github-cli eza bat zoxide zsh-completions zsh-autosuggestions zsh-syntax-highlighting fd yq-go yubikey-manager pcsc-lite ccid; do
    if [[ -n "$(apk search --exact "$pkg" 2>/dev/null)" ]]; then
      sudo apk add "$pkg"
    else
      log "WARNING: $pkg unavailable in configured apk repositories (is community enabled?)."
    fi
  done
  has yq || install_go_yq_binary
  # Alpine's packaged Starship can lag behind modules used in starship.toml.
  install_starship_binary
}

install_optional_packages() {
  if [[ "$INSTALL_DOCKER" == 1 ]]; then
    sudo apk add docker docker-cli-compose
  fi
}
