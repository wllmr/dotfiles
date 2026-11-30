#!/usr/bin/env bash
# Read-only diagnostics; hardware enumeration may prompt depending on firmware.
set -uo pipefail
failed=0
check() {
  printf '\n-- %s --\n' "$1"; shift
  if ! "$@"; then printf 'Unavailable or failed\n'; failed=1; fi
}
for cmd in ssh ssh-keygen ssh-add gpg gpgconf ykman; do
  check "$cmd path" command -v "$cmd"
done
check "SSH version" ssh -V
if [[ "$(uname -s)" == Darwin && "$(command -v ssh-keygen)" == /usr/bin/ssh-keygen ]]; then
  echo "WARNING: Apple ssh-keygen selected; restart managed Zsh to use Homebrew OpenSSH."
  failed=1
fi
check "SSH security-key algorithms (not a hardware test)" bash -c 'ssh -Q key | grep -E "^sk-"'
check "GPG version" gpg --version
check "YubiKey Manager version" ykman --version
check "Connected YubiKeys" ykman list
check "FIDO2 status" ykman fido info
# Listing resident credentials requires a PIN; opt in explicitly.
if [[ "${1:-}" == --resident ]]; then check "Resident credentials" ykman fido credentials list; fi
check "OpenPGP card" gpg --card-status
check "Local OpenPGP key references" gpg --list-secret-keys --keyid-format long
check "GPG agent options" bash -c 'gpgconf --list-options gpg-agent | grep -E "^(pinentry-program|default-cache-ttl|max-cache-ttl|no-allow-external-cache):"'
printf '\n-- SSH agent --\n'
if [[ -n "${SSH_AUTH_SOCK:-}" && -S "$SSH_AUTH_SOCK" ]]; then ssh-add -l || true; else echo "No active SSH agent socket (optional)"; fi
printf '\n-- Git signing configuration --\n'
git config --show-origin --get-regexp '^(gpg\.(format|program)|user\.signingkey|commit\.gpgsign|tag\.gpgsign)$' || true
printf '\n-- File permissions --\n'
for path in "$HOME/.ssh" "$HOME/.ssh/config" "${GNUPGHOME:-$HOME/.gnupg}" "${GNUPGHOME:-$HOME/.gnupg}/gpg-agent.conf"; do
  if [[ -e "$path" ]]; then ls -ld "$path"; fi
done
echo "Directories should normally be mode 700; private handles/config files 600."
echo "This output can contain credential identifiers; redact before sharing."
exit "$failed"
