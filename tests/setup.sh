#!/usr/bin/env bash
# Offline regression checks: all writes stay in an isolated temporary directory.
set -euo pipefail
DOTFILES_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
source "$DOTFILES_DIR/installers/common.sh"
test_dir="$(mktemp -d)"
trap 'rm -rf -- "$test_dir"' EXIT
failures=0
check() {
  if ( "$@" ); then printf 'PASS: %s\n' "$1";
  else printf 'FAIL: %s\n' "$1" >&2; failures=$((failures + 1)); fi
}

checkout_migration() {
  mkdir -p "$test_dir/old/zsh" "$test_dir/new/zsh" "$test_dir/user"
  cp "$DOTFILES_DIR/zsh/.git.scmbrc" "$test_dir/old/zsh/"
  cp "$DOTFILES_DIR/zsh/.git.scmbrc" "$test_dir/new/zsh/"
  DOTFILES_DIR="$test_dir/old"
  configure_scm_breeze_config "$test_dir/user"
  DOTFILES_DIR="$test_dir/new"
  configure_scm_breeze_config "$test_dir/user"
  [[ ! -e "$test_dir/user/.git.scmbrc.local" ]] || return 1
  [[ "$(readlink "$test_dir/user/.git.scmbrc")" == "$DOTFILES_DIR/zsh/.git.scmbrc" ]] || return 1
  printf 'export GS_MAX_CHANGES=42\n' > "$test_dir/user/.git.scmbrc.local"
  DOTFILES_DIR="$test_dir/old"
  configure_scm_breeze_config "$test_dir/user" || return 1
  [[ "$(< "$test_dir/user/.git.scmbrc.local")" == 'export GS_MAX_CHANGES=42' ]]
}

node_flag_dependencies() {
  source "$DOTFILES_DIR/installers/options.sh" || return 1
  parse_install_options --with-pnpm --with-yarn --with-bun --no-node || return 1
  [[ "$INSTALL_NODE:$INSTALL_PNPM:$INSTALL_YARN:$INSTALL_BUN" == 0:0:0:0 ]] || return 1
  parse_install_options --no-node --with-pnpm || return 1
  [[ "$INSTALL_NODE:$INSTALL_PNPM" == 1:1 ]] || return 1
  parse_install_options --with-codex --no-node || return 1
  [[ "$INSTALL_NODE:$INSTALL_CODEX" == 1:1 ]] || return 1
  if parse_install_options --node-version=invalid; then return 1; fi
  parse_install_options --repo-dir='/tmp/projects with spaces' || return 1
  [[ "$SCM_REPO_DIR" == '/tmp/projects with spaces' ]] || return 1
  if parse_install_options --repo-dir=; then return 1; fi
  parse_install_options --with-opencode --no-opencode --with-opencode || return 1
  [[ "$INSTALL_OPENCODE:$INSTALL_NODE" == 1:0 ]] || return 1
}

unique_backups() {
  mkdir -p "$test_dir/backups"
  printf 'personal contents\n' > "$test_dir/backups/config"
  # Force the timestamp collision that occurs on fast repeated migrations.
  date() { printf '20261011000000\n'; }
  link_dotfile "$test_dir/first" "$test_dir/backups/config"
  link_dotfile "$test_dir/second" "$test_dir/backups/config"
  local backups=( "$test_dir/backups"/config.backup.* )
  [[ ${#backups[@]} -eq 2 ]] || return 1
  local saved_personal=0 saved_link=0 backup
  for backup in "${backups[@]}"; do
    [[ ! -L "$backup/original" ]] || saved_link=1
    if [[ -f "$backup/original" && "$(< "$backup/original")" == 'personal contents' ]]; then saved_personal=1; fi
  done
  [[ "$saved_personal:$saved_link" == 1:1 ]]
}

linux_installers() {
  local platform
  for platform in ubuntu kali arch alpine; do
    (
      source "$DOTFILES_DIR/installers/$platform.sh"
      INSTALL_DOCKER=1
      sudo() { printf '%s\n' "$*" >> "$test_dir/$platform.commands"; }
      apt-cache() { [[ "$2" != fd-find ]]; }
      apk() { [[ "$3" == fd ]] || printf '%s\n' "$3"; }
      has() { [[ "$1" == starship || "$1" == sudo ]]; }
      install_go_yq_binary() { :; }
      install_starship_binary() { :; }
      getent() { printf '%s:x:1000:1000::/home/user:/bin/bash\n' "$(id -un)"; }
      install_packages
      install_optional_packages
      configure_default_shell
      grep -Fq "usermod --shell $(command -v zsh) $(id -un)" "$test_dir/$platform.commands"
    ) || return 1
  done
  cmp "$test_dir/ubuntu.commands" "$test_dir/kali.commands" || return 1
  grep -Fxq 'apk add less' "$test_dir/alpine.commands" && return 1
  grep -q '^apk add .* less ' "$test_dir/alpine.commands" || return 1
  grep -Fxq 'apk add yq-go' "$test_dir/alpine.commands" || return 1
  ! grep -Fxq 'apk add fd' "$test_dir/alpine.commands"
}

install_entry_points() {
  local status=0
  bash "$DOTFILES_DIR/install.sh" --with-docker >/dev/null || status=$?
  [[ "$status" == 2 ]] || return 1
  bash "$DOTFILES_DIR/install-extras.sh" --help | grep -q -- '--with-opencode' || return 1
  local script output
  for script in install.sh install-extras.sh; do
    status=0
    # macOS sh is Bash: clear its version to exercise the non-Bash guard
    # without letting this offline test reach a real package installer.
    output="$(sh -c 'unset BASH_VERSION; . "$1"' guard "$DOTFILES_DIR/$script" 2>&1)" || status=$?
    [[ "$status" == 1 && "$output" == *'Bash is required'* ]] || return 1
  done
}

fzf_menus() {
  # Load the real menus without executing package installation.
  eval "$(sed -n '/^select_node_package_managers()/,/^source .*developer-tools.sh/p' "$DOTFILES_DIR/install-extras.sh")"
  INSTALL_NODE=0 INSTALL_PNPM=0
  fzf() {
    local arg
    for arg in "$@"; do
      # fzf 0.29 rejects adaptive height. Model that external boundary.
      [[ "$arg" != --height=~* ]] || return 2
    done
    cat >/dev/null
    printf 'Node.js LTS (nvm)\npnpm\n'
  }
  select_optional_tools
  select_node_package_managers
  [[ "$INSTALL_NODE:$INSTALL_PNPM" == 1:1 ]]
}

fzf_menu_errors() {
  eval "$(sed -n '/^select_node_package_managers()/,/^source .*developer-tools.sh/p' "$DOTFILES_DIR/install-extras.sh")"
  fzf() { cat >/dev/null; return 2; }
  local menu
  for menu in select_optional_tools select_node_package_managers; do
    if "$menu"; then return 1; else [[ $? == 2 ]] || return 1; fi
  done
  fzf() { cat >/dev/null; return 130; }
  select_optional_tools && select_node_package_managers
}

repository_index_setup() {
  local scm_dir="$HOME/.scm_breeze"
  if [[ ! -s "$scm_dir/scm_breeze.sh" ]]; then
    printf 'SKIP: repository index integration (SCM Breeze not installed)\n'
    return
  fi
  local fixture_home="$test_dir/index-home" root="$test_dir/projects with spaces"
  mkdir -p "$fixture_home" "$root"
  root="$(cd "$root" && pwd -P)"
  ln -s "$root" "$fixture_home/projects"
  ln -s "$scm_dir" "$fixture_home/.scm_breeze"
  ln -s "$scm_dir/scmbrc.example" "$fixture_home/.scmbrc"
  ln -s "$DOTFILES_DIR/zsh/.git.scmbrc" "$fixture_home/.git.scmbrc"
  printf 'export GS_MAX_CHANGES=42\n' > "$fixture_home/.git.scmbrc.local"
  git init -q "$root/project"
  (
    export HOME="$fixture_home"
    SCM_REPO_DIR=''
    configure_scm_repository_index 0 || return 1
    [[ ! -e "$HOME/.config/dotfiles/scm-repo-dir" ]] || return 1
    configure_scm_repository_index 1 <<< '' || return 1
    [[ ! -e "$HOME/.config/dotfiles/scm-repo-dir" ]] || return 1
    # The interactive input path accepts a directory and saves it once.
    configure_scm_repository_index 1 <<< "$root" || return 1
    [[ "$(< "$HOME/.config/dotfiles/scm-repo-dir")" == "$root" ]] || return 1
    grep -Fxq "$root/project" "$root/.git_index" || return 1
    [[ "$(< "$HOME/.git.scmbrc.local")" == 'export GS_MAX_CHANGES=42' ]] || return 1
    configure_scm_repository_index 1 <<< '' || return 1
    [[ "$(< "$HOME/.config/dotfiles/scm-repo-dir")" == "$root" ]] || return 1
    # A noninteractive rerun preserves the selected directory.
    configure_scm_repository_index 0 || return 1
    [[ "$(< "$HOME/.config/dotfiles/scm-repo-dir")" == "$root" ]] || return 1
    SCM_REPO_DIR="$test_dir/blocked-index"
    mkdir -p "$SCM_REPO_DIR/.git_index"
    if configure_scm_repository_index 0; then return 1; fi
    [[ "$(< "$HOME/.config/dotfiles/scm-repo-dir")" == "$root" ]] || return 1
    SCM_REPO_DIR="$root/missing"
    if configure_scm_repository_index 0; then return 1; fi
    [[ "$(< "$HOME/.config/dotfiles/scm-repo-dir")" == "$root" ]] || return 1
    SCM_REPO_DIR='~/projects'
    configure_scm_repository_index 0 || return 1
    zsh -f -c 'autoload -Uz compinit; compinit -i -D; source "$HOME/.scm_breeze/scm_breeze.sh"; [[ ${_comps[c]} == _git_index_tab_completion ]] || exit 1; eval "c project"; [[ "$PWD" == "$1" ]]' check "$root/project"
  )
}

macos_extras_homebrew_path() {
  local fixture="$test_dir/brew-fallback" platform_source
  mkdir -p "$fixture/bin"
  cat > "$fixture/bin/brew" <<'BREW'
#!/bin/bash
case "$1" in
  shellenv) printf 'export PATH="%s:$PATH"\n' "${0%/*}" ;;
  install) printf '%s\n' "$*" >> "$BREW_TEST_LOG" ;;
  *) exit 1 ;;
esac
BREW
  chmod +x "$fixture/bin/brew"
  export BREW_TEST_LOG="$fixture/commands"
  # Model the standard Homebrew locations without using the installed brew.
  platform_source="$(< "$DOTFILES_DIR/installers/macos.sh")"
  platform_source="${platform_source//\/opt\/homebrew\/bin\/brew/$fixture/bin/brew}"
  platform_source="${platform_source//\/usr\/local\/bin\/brew/$fixture/missing/brew}"
  eval "$platform_source"
  export PATH=/usr/bin:/bin:/usr/sbin:/sbin
  INSTALL_DOCKER=1
  install_optional_packages || return 1
  [[ -f "$BREW_TEST_LOG" ]] || return 1
  [[ "$(< "$BREW_TEST_LOG")" == 'install docker docker-compose colima' ]]
}

macos_existing_packages() {
  HOME="$test_dir/brew-home" bash -c '
    set -euo pipefail
    DOTFILES_DIR="$1"
    source "$DOTFILES_DIR/installers/common.sh"
    source "$DOTFILES_DIR/installers/macos.sh"
    # Homebrew emits warnings but returns success for current packages.
    brew() {
      [[ "$1" == install ]] || return 1
      printf "Warning: packages are already installed and up-to-date.\n" >&2
      return 0
    }
    INSTALL_DOCKER=1
    install_packages
    install_optional_packages
    install_packages
    install_shared_config
    [[ -r "$HOME/.zshrc" && -r "$HOME/.config/starship.toml" ]]
  ' macos-rerun "$DOTFILES_DIR"
}

existing_node_setup() {
  local fixture_home="$test_dir/node-home"
  mkdir -p "$fixture_home/.nvm/alias"
  cp "$DOTFILES_DIR/tests/fixtures/nvm-existing.sh" "$fixture_home/.nvm/nvm.sh"
  printf 'v26.3.0\n' > "$fixture_home/.nvm/alias/default"
  # A standalone Bash process keeps errexit active, unlike the check wrapper.
  HOME="$fixture_home" bash -c '
    set -euo pipefail
    DOTFILES_DIR="$1"
    source "$DOTFILES_DIR/installers/common.sh"
    source "$DOTFILES_DIR/installers/developer-tools.sh"
    INSTALL_NODE=1 INSTALL_CODEX=0 NODE_VERSION=24
    install_optional_node
    install_optional_node
    install_shared_config
    [[ "$(< "$HOME/.nvm/alias/default")" == v24.21.0 ]]
    [[ -r "$HOME/.zshrc" && -r "$HOME/.config/starship.toml" ]]
  ' node-setup "$DOTFILES_DIR" || return 1
  local status=0
  HOME="$fixture_home" NODE_INSTALL_FAILURE=1 bash -c '
    set -euo pipefail
    source "$1/installers/common.sh"
    source "$1/installers/developer-tools.sh"
    INSTALL_NODE=1 INSTALL_CODEX=0 NODE_VERSION=24
    install_optional_node
    exit 99
  ' node-error "$DOTFILES_DIR" || status=$?
  [[ "$status" == 7 ]]
}

check macos_existing_packages
check macos_extras_homebrew_path
check existing_node_setup
check checkout_migration
check node_flag_dependencies
check unique_backups
check linux_installers
check fzf_menus
check install_entry_points
check fzf_menu_errors
check repository_index_setup
exit "$failures"
