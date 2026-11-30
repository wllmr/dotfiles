#!/usr/bin/env bash
# Recover existing credentials, never generate or reset hardware keys.
set -euo pipefail
umask 077
usage() { echo "Usage: bash scripts/recover-yubikey.sh ssh | gpg (--file PATH | --github USER) --fingerprint FPR [--sign]"; }
fail() { echo "ERROR: $*" >&2; exit 1; }
[[ $# -gt 0 ]] || { usage; exit 2; }
mode=$1; shift
if [[ "$(uname -s)" == Darwin ]]; then
  command -v brew >/dev/null || fail "Homebrew required"
  export PATH="$(brew --prefix openssh)/bin:$PATH"
fi
if [[ -t 0 ]]; then export GPG_TTY="$(tty)"; fi
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
case "$mode" in
  ssh)
    [[ $# == 0 ]] || fail "SSH recovery takes no options"
    command -v ssh-keygen >/dev/null || fail "Install OpenSSH"
    mkdir -p "$HOME/.ssh"
    chmod 700 "$HOME/.ssh"
    (cd "$tmp" && ssh-keygen -K)
    shopt -s nullglob
    pubs=("$tmp"/*.pub)
    [[ ${#pubs[@]} -gt 0 ]] || fail "No resident SSH credentials recovered"
    for pub in "${pubs[@]}"; do
      handle="${pub%.pub}"
      [[ -f "$handle" ]] || fail "Missing credential handle"
      fp="$(ssh-keygen -lf "$pub" -E sha256 | awk '{print $2}')"
      [[ "$fp" == SHA256:* ]] || fail "Cannot read fingerprint"
      # Stable filesystem-safe name; different tokens can coexist.
      name="$(printf '%s' "${fp#SHA256:}" | tr '/+' '_-')"
      dest="$HOME/.ssh/id_sk_$name"
      if [[ -e "$dest" || -L "$dest" || -e "$dest.pub" || -L "$dest.pub" ]]; then
        if [[ -f "$dest" && ! -L "$dest" && -f "$dest.pub" && ! -L "$dest.pub" ]] &&
          [[ "$(ssh-keygen -lf "$dest.pub" -E sha256 | awk '{print $2}')" == "$fp" ]]; then
          printf 'Already present: %s (%s)\n' "$dest" "$fp"
          continue
        fi
        fail "Destination exists: $dest; refusing to overwrite"
      fi
      (set -o noclobber; cat "$handle" > "$dest")
      (set -o noclobber; cat "$pub" > "$dest.pub")
      printf 'Recovered: %s (%s)\n' "$dest" "$fp"
      printf 'Public key: %s.pub\n' "$dest"
    done
    echo "Select the matching IdentityFile in your SSH configuration."
    ;;
  gpg)
    source_file= github= fingerprint= sign=0
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --file|--github|--fingerprint)
          [[ $# -ge 2 ]] || fail "Missing value for $1"
          case "$1" in
            --file) source_file=$2 ;;
            --github) github=$2 ;;
            --fingerprint) fingerprint=$2 ;;
          esac
          shift 2 ;;
        --sign) sign=1; shift ;;
        *) fail "Unknown option: $1" ;;
      esac
    done
    fingerprint="$(printf '%s' "$fingerprint" | tr '[:lower:]' '[:upper:]')"
    [[ "$fingerprint" =~ ^([A-F0-9]{40}|[A-F0-9]{64})$ ]] || fail "Supply a trusted full fingerprint"
    if [[ -n "$github" && -z "$source_file" ]]; then
      [[ "$github" =~ ^[A-Za-z0-9][A-Za-z0-9-]*$ ]] || fail "Invalid GitHub username"
      curl --proto '=https' --tlsv1.2 -fsSL "https://github.com/$github.gpg" -o "$tmp/cert.asc"
      source_file="$tmp/cert.asc"
    elif [[ -z "$github" && -n "$source_file" ]]; then
      [[ -f "$source_file" ]] || fail "Certificate not found"
    else
      fail "Choose exactly one certificate source"
    fi
    # Isolate parsing and import; export only the verified public certificate.
    mkdir -m 700 "$tmp/gnupg"
    gpg --homedir "$tmp/gnupg" --batch --import-options import-minimal --import "$source_file"
    gpg --homedir "$tmp/gnupg" --batch --with-colons --list-keys "$fingerprint" |
      awk -F: -v f="$fingerprint" '$1=="pub"{p=1;next} $1=="fpr" && p {if($10==f) ok=1;p=0} END{exit !ok}' ||
      fail "Trusted primary fingerprint not found"
    gpg --homedir "$tmp/gnupg" --batch --export "$fingerprint" > "$tmp/verified.gpg"
    [[ -s "$tmp/verified.gpg" ]] || fail "Export failed"
    gpg --import "$tmp/verified.gpg"
    gpg --card-status
    gpg --list-secret-keys --keyid-format long "$fingerprint"
    if [[ "$sign" == 1 ]]; then
      # Prove the selected key works before changing global Git settings.
      printf 'YubiKey recovery test\n' | gpg --local-user "$fingerprint" --clearsign > "$tmp/test.asc"
      git config --global gpg.format openpgp
      git config --global gpg.program "$(command -v gpg)"
      git config --global user.signingkey "$fingerprint"
      git config --global commit.gpgsign true
      git config --global tag.gpgsign true
    fi
    ;;
  *) usage; exit 2 ;;
esac
