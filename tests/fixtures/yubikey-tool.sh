#!/usr/bin/env bash
# External boundaries only. Unknown commands fail closed to prevent token writes.
set -euo pipefail
name="${0##*/}"
case "$name" in
  uname) printf '%s\n' "$TEST_OS" ;;
  brew)
    [[ "$*" == '--prefix openssh' ]] || exit 91
    printf 'brew %s\n' "$*" >> "$TEST_CALLS"
    # Its bin directory is the same isolated executable directory.
    printf '%s/..\n' "${0%/*}"
    ;;
  pinentry-mac) exit 91 ;;
  ssh-keygen)
    case "${1:-}" in
      -K)
        printf 'ssh-keygen %s\n' "$*" >> "$TEST_CALLS"
        case "${TEST_SSH_STATE:-ok}" in
          failure) exit 1 ;;
          empty) exit 0 ;;
        esac
        for key in first second; do
          cp "$TEST_RESIDENT/$key.pub" "./$key.pub"
          if [[ "${TEST_SSH_STATE:-ok}" != missing-handle ]]; then
            printf 'synthetic resident handle %s\n' "$key" > "./$key"
          fi
        done
        ;;
      -lf) exec "$REAL_SSH_KEYGEN" "$@" ;;
      *) exit 91 ;;
    esac
    ;;
  gpg)
    printf 'gpg %s\n' "$*" >> "$TEST_CALLS"
    case "${1:-}" in
      --homedir)
        [[ "$3" == --batch ]] || exit 91
        case "$4" in
          --import-options) [[ "$#" == 7 && "$5" == import-minimal && "$6" == --import ]] || exit 91 ;;
          --with-colons) [[ "$#" == 6 && "$5" == --list-keys ]] || exit 91 ;;
          --export) [[ "$#" == 5 ]] || exit 91 ;;
          *) exit 91 ;;
        esac
        exec "$REAL_GPG" "$@"
        ;;
      --import) [[ "$#" == 2 ]] || exit 91; exec "$REAL_GPG" "$@" ;;
      --card-status) [[ "${TEST_DEVICE_FAILURE:-0}" == 0 ]] ;;
      --list-secret-keys|--version) exit 0 ;;
      --local-user)
        [[ "$#" == 3 && "$3" == --clearsign ]] || exit 91
        cat >/dev/null
        [[ "${TEST_SIGN_FAILURE:-0}" == 0 ]] || exit 1
        printf 'synthetic card signature\n'
        ;;
      *) exit 91 ;;
    esac
    ;;
  curl)
    [[ "$#" == 7 && "$1" == --proto && "$2" == '=https' && "$3" == --tlsv1.2 &&
       "$4" == -fsSL && "$5" == https://github.com/test-user.gpg && "$6" == -o ]] || exit 91
    printf 'curl %s\n' "$*" >> "$TEST_CALLS"
    [[ "${TEST_DOWNLOAD_FAILURE:-0}" == 0 ]] || exit 1
    cp "$TEST_CERTIFICATE" "$7"
    ;;
  ykman)
    printf 'ykman %s\n' "$*" >> "$TEST_CALLS"
    case "$*" in
      --version) exit 0 ;;
      list|'fido info'|'fido credentials list') [[ "${TEST_DEVICE_FAILURE:-0}" == 0 ]] ;;
      *) exit 91 ;;
    esac
    ;;
  ssh)
    case "$*" in
      -V) exit 0 ;;
      '-Q key') printf 'sk-ssh-ed25519@openssh.com\n' ;;
      *) exit 91 ;;
    esac
    ;;
  gpgconf)
    [[ "$*" == '--list-options gpg-agent' ]] || exit 91
    printf 'default-cache-ttl:24:0:expire cached PINs:3:3:N:600::\n'
    ;;
  ssh-add) [[ "$*" == -l ]] || exit 91 ;;
  *) exit 91 ;;
esac
