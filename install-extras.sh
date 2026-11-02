#!/usr/bin/env bash
# Optional tools and settings. Interactive without arguments; flags for unattended use.
if [ -z "${BASH_VERSION:-}" ]; then
  echo "[dotfiles] Bash is required. On Alpine, install it first: apk add bash" >&2
  exit 1
fi
set -euo pipefail

DOTFILES_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
export DOTFILES_DIR
source "$DOTFILES_DIR/installers/common.sh"

if [[ "${1:-}" == --help || "${1:-}" == -h ]]; then
  cat <<'USAGE'
Usage: bash install-extras.sh [options]

Without options in a terminal, menus ask which tools to install and where your repositories are.

  --with-docker | --no-docker        Docker Engine (Linux) / Colima (macOS)
  --with-node | --no-node            Node.js via nvm
  --node-version=VERSION             Node version (lts/*, 22, 22.14, 22.14.0); implies --with-node
  --with-pnpm | --no-pnpm            pnpm via Corepack; implies --with-node
  --with-yarn | --no-yarn            Yarn via Corepack; implies --with-node
  --with-bun | --no-bun              Bun via npm; implies --with-node
  --with-codex | --no-codex          OpenAI Codex CLI (requires Node.js)
  --with-claude | --no-claude        Claude Code CLI
  --with-opencode | --no-opencode    OpenCode CLI
  --with-herdr | --no-herdr          Herdr terminal multiplexer
  --repo-dir=PATH                    Build the SCM Breeze repository index for c
USAGE
  exit 0
fi
require_regular_user
if ! has zsh || [[ ! -s "$HOME/.scm_breeze/scm_breeze.sh" ]]; then
  log "Base installation not found. Run bash install.sh first."
  exit 1
fi
installer="$(platform_installer)"
source "$installer"
source "$DOTFILES_DIR/installers/options.sh"
parse_install_options "$@"
select_node_package_managers() {
  local selected status
  selected="$(printf '%s\n' 'pnpm' 'Yarn' 'Bun' |
    fzf --multi --no-sort --no-info \
      --prompt='Node package managers> ' \
      --header='npm comes with Node | TAB selects extras | ENTER confirms' \
      --bind='tab:toggle+down' --height=40% --layout=reverse)" || {
    status=$?
    [[ "$status" != 1 && "$status" != 130 ]] || return 0
    log "ERROR: Node package-manager menu failed (fzf exit $status)"
    return "$status"
  }
  [[ "$selected" == *pnpm* ]] && INSTALL_PNPM=1
  [[ "$selected" == *Yarn* ]] && INSTALL_YARN=1
  [[ "$selected" == *Bun* ]] && INSTALL_BUN=1
  return 0
}
select_optional_tools() {
  local selected status
  if ! command -v fzf >/dev/null 2>&1; then
    log "WARNING: fzf unavailable; use flags instead (see --help)."
    return
  fi
  # fzf is installed by install.sh.
  # TAB toggles entries; ENTER confirms; ESC skips the optional tools.
  selected="$(printf '%s\n' \
    'Docker (local Engine on Linux / Colima on macOS)' \
    'OpenAI Codex CLI' \
    'Claude Code CLI' \
    'OpenCode CLI' \
    'Herdr (agent terminal multiplexer)' \
    'Node.js LTS (nvm)' \
    | fzf --multi --no-sort --no-info \
        --prompt='Optional tools> ' \
        --header='TAB to select/deselect | ENTER to install | ESC to skip' \
        --bind='tab:toggle+down' \
        --height=40% --layout=reverse)" || {
    status=$?
    [[ "$status" != 1 && "$status" != 130 ]] || return 0
    log "ERROR: Optional-tools menu failed (fzf exit $status)"
    return "$status"
  }
  case "$selected" in
    *'Docker (local Engine on Linux / Colima on macOS)'*) INSTALL_DOCKER=1 ;;
  esac
  case "$selected" in
    *'OpenAI Codex CLI'*) INSTALL_CODEX=1 ;;
  esac
  case "$selected" in
    *'Claude Code CLI'*) INSTALL_CLAUDE=1 ;;
  esac
  case "$selected" in
    *'OpenCode CLI'*) INSTALL_OPENCODE=1 ;;
  esac
  case "$selected" in
    *'Herdr (agent terminal multiplexer)'*) INSTALL_HERDR=1 ;;
  esac
  case "$selected" in
    *'Node.js LTS (nvm)'*) INSTALL_NODE=1 ;;
  esac
}

source "$DOTFILES_DIR/installers/developer-tools.sh"

interactive=0
if [[ -t 0 && -t 1 ]]; then interactive=1; fi
if [[ $# -eq 0 && "$interactive" == 1 ]]; then
  select_optional_tools
  if [[ "$INSTALL_NODE" == 1 || "$INSTALL_CODEX" == 1 ]]; then
    printf 'Node.js version to install and make default [lts/*]: '
    IFS= read -r requested_version || requested_version=''
    NODE_VERSION="${requested_version:-lts/*}"
    if [[ ! "$NODE_VERSION" =~ ^(lts/\*|lts/[a-zA-Z]+|node|stable|[0-9]+(\.[0-9]+){0,2})$ ]]; then
      log "Invalid Node version: $NODE_VERSION"
      exit 2
    fi
    select_node_package_managers
  fi
fi
install_optional_packages
install_optional_node
install_optional_node_package_managers
install_optional_ai_tools
install_optional_herdr
configure_scm_repository_index "$interactive"
log "Extras finished."
if [[ "$interactive" == 1 ]]; then
  printf 'Start Zsh with Starship now? [Y/n] '
  read -r answer
  case "$answer" in
    ""|y|Y|yes|YES|Yes)
      log "Starting Zsh. Type 'exit' to return to your previous shell."
      exec zsh -l
      ;;
    *) log "To activate it later, run: exec zsh" ;;
  esac
else
  log "Run 'exec zsh' to load newly installed tools."
fi
