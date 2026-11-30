#!/usr/bin/env bash
# Base installation: packages, configuration, Rust, SCM Breeze and the default shell.
# Asks no questions; run install-extras.sh afterwards for optional tools.
# POSIX guard: Alpine's default sh is BusyBox ash, which cannot run this script.
if [ -z "${BASH_VERSION:-}" ]; then
  echo "[dotfiles] Bash is required. On Alpine, install it first: apk add bash" >&2
  exit 1
fi
set -euo pipefail

DOTFILES_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
export DOTFILES_DIR
source "$DOTFILES_DIR/installers/common.sh"

if [[ $# -gt 0 ]]; then
  log "install.sh takes no options. Optional tools and settings: bash install-extras.sh --help"
  exit 2
fi
require_regular_user
installer="$(platform_installer)"
source "$installer"

install_packages
install_rust
install_shared_config
source "$DOTFILES_DIR/installers/yubikey.sh"
install_yubikey_config
configure_fd
install_scm_breeze
configure_default_shell
log "Base installation finished."
log "For optional tools (Docker, Node.js, Codex, Claude Code, OpenCode, Herdr) and the repository index, run: bash install-extras.sh"
log "Then start Zsh with: exec zsh"
log "For WSL, restart the distribution if future sessions still use the old login shell."
