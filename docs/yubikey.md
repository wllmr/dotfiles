# YubiKey: SSH and OpenPGP

The base installer installs OpenSSH, GnuPG, pinentry, YubiKey Manager (ykman where packaged), FIDO2 and Linux smart-card dependencies. On macOS open a new Zsh session to prioritize Homebrew OpenSSH. Never commit PINs, private keys, SSH handles or revocation certificates.

## Managed configuration and recovery scripts

Run the base installer, then open a fresh shell. It copies SSH and GnuPG defaults only when the corresponding files do not exist; existing personal configuration is preserved. On macOS new agent configurations select pinentry-mac automatically when available. Run `gpgconf --kill gpg-agent` if an existing agent needs to reload settings.

From the dotfiles checkout:

```bash
bash scripts/check-yubikey.sh
bash scripts/check-yubikey.sh --resident # may request FIDO2 PIN
bash scripts/recover-yubikey.sh ssh
bash scripts/recover-yubikey.sh gpg --github YOUR_GITHUB_USERNAME --fingerprint YOUR_TRUSTED_FINGERPRINT
# Or recover from an independent public certificate backup:
bash scripts/recover-yubikey.sh gpg --file /path/to/public.asc --fingerprint YOUR_TRUSTED_FINGERPRINT
```

SSH recovery gives each credential a stable fingerprint-based filename and refuses to replace conflicting files. Choose the printed handle that matches the registered SSH key. For new SSH configurations, the installer enables `~/.ssh/config.d/*.conf`; for existing configurations, manually add that Include near the top, outside any Host or Match block, after reviewing precedence. Copy `~/.ssh/config.d/github.conf.example` to `~/.ssh/config.d/github.conf` if absent, then edit IdentityFile to the selected handle. The example is inactive until you enable it. Existing host definitions may take precedence.

OpenPGP recovery checks a trusted full primary fingerprint before importing only the matching public certificate. Obtain the fingerprint from an independent trusted record, not from the same download. Add `--sign` to opt in to global Git signing after a successful test signature. No public certificate is stored in this repository. GitHub is a convenient recovery source if the certificate is registered there; maintain an independent copy too.

The scripts never generate new keys or reset the hardware. Diagnostics show credential identifiers; redact output before sharing.

## Verification

Run `python3 tests/yubikey.py` for offline regression checks (Python 3.9+, GnuPG and OpenSSH required). The suite exercises configuration preservation, symlinks, permissions, macOS pinentry selection, multiple resident credential files, conflicting destinations, trusted certificate selection, rejection of malformed input, removal of private material from supplied backups, signing opt-in and diagnostic failures. Real OpenSSH fingerprints and GnuPG certificate imports run against disposable test credentials; USB operations, signatures and downloads are simulated. No keys or PINs are stored in the repository.

Hardware verification is separate: run diagnostics, recover resident SSH credentials into a temporary home, then repeat recovery and check that the files remain unchanged. PIN and touch prompts must be completed locally. For OpenPGP, use a separately trusted fingerprint and public certificate, verify card-backed key references, and make a test signature in an isolated keyring before relying on signing. Never reset the token or create replacement credentials as a recovery test.

## Hardware access

Run `command -v ssh-keygen`, `ssh -V`, `ykman list`, `ykman fido info` and `gpg --card-status`. On macOS SSH should resolve to Homebrew's OpenSSH. On Linux, ensure the distribution's USB/HID udev permissions and PC/SC support are configured; on systemd, if needed, run `sudo systemctl start pcscd.socket` (where available). On Alpine use the distribution's OpenRC service if needed. WSL2 requires USB passthrough (usbipd-win on the Windows host) or a separately configured host agent; Codespaces cannot access a local USB token directly. Do not run SSH or GPG as root to work around permissions.

## Recover resident FIDO2 SSH credentials

Plug in the YubiKey. Recovery does not generate a new key. Use a temporary directory to avoid overwriting existing handles:

```bash
mkdir -p ~/.ssh
chmod 700 ~/.ssh
recovery_dir="$(mktemp -d)"
(cd "$recovery_dir" && umask 077 && ssh-keygen -K)
ls -la "$recovery_dir"
```

Enter the FIDO2 PIN and touch when requested. Inspect each recovered .pub with `ssh-keygen -lf PATH.pub` and compare against your registered GitHub fingerprint. Move the matching handle and public key to ~/.ssh using unique names (do not overwrite existing files). For example, for id_ed25519_sk_rk:

```bash
mv -i "$recovery_dir/id_ed25519_sk_rk" ~/.ssh/id_ed25519_sk_github
mv -i "$recovery_dir/id_ed25519_sk_rk.pub" ~/.ssh/id_ed25519_sk_github.pub
chmod 600 ~/.ssh/id_ed25519_sk_github
chmod 644 ~/.ssh/id_ed25519_sk_github.pub
```

Names may differ, particularly with multiple resident credentials. Remove the temporary directory after inspecting any remaining files. Add or merge this block into ~/.ssh/config:

```sshconfig
Host github.com
    User git
    IdentityFile ~/.ssh/id_ed25519_sk_github
    IdentitiesOnly yes
```

Copy the public key on macOS with `pbcopy < ~/.ssh/id_ed25519_sk_github.pub` (on Linux display with cat and copy). Register it as an authentication key at https://github.com/settings/keys. Test with `ssh -T git@github.com`, verifying the server fingerprint before accepting it. GitHub's successful authentication test exits with status 1.

Alternatively, with a running OpenSSH agent and SSH_AUTH_SOCK set, use `ssh-add -K` and `ssh-add -L` to load and list resident credentials. On macOS use Homebrew ssh-add, not Apple's legacy Keychain interpretation of -K.

For a new credential only, use `ssh-keygen -t ed25519-sk -O resident -O verify-required -C "your-email" -f ~/.ssh/id_ed25519_sk_github` (choose a different path if it exists). Use a separate credential on a backup token and register both.

## Recover OpenPGP access

The OpenPGP card is independent of FIDO2. The public OpenPGP certificate must be backed up separately; the card does not store a complete recoverable certificate. On the original machine:

```bash
gpg --list-keys --fingerprint
gpg --armor --export YOUR_FINGERPRINT > yubikey-public.asc
```

Keep the public certificate somewhere accessible. On a new machine:

```bash
mkdir -p ~/.gnupg
chmod 700 ~/.gnupg
gpg --import /path/to/yubikey-public.asc
gpg --card-status
gpg --list-secret-keys --keyid-format long
```

Verify the full fingerprint against a trusted copy. The secret key listing should show card-backed keys (typically marked >). This associates local key stubs with the card, not exported private keys.

On macOS, if a GUI PIN prompt is desired, add or update the following in ~/.gnupg/gpg-agent.conf, preserving existing settings and avoiding duplicate directives:

```bash
printf 'pinentry-program %s/bin/pinentry-mac\n' "$(brew --prefix)"
```

Copy the printed line into the file. On Linux the packaged pinentry normally works; configure its path only if necessary. Then run `gpgconf --kill gpg-agent`. Managed Zsh exports GPG_TTY for interactive terminals.

## Git signing

Register the ASCII-armored public certificate as a GPG key at https://github.com/settings/keys. Ensure the commit email is verified on GitHub and associated with the certificate.

```bash
git config --global gpg.format openpgp
git config --global gpg.program "$(command -v gpg)"
git config --global user.signingkey YOUR_FINGERPRINT
git config --global commit.gpgsign true
git config --global tag.gpgsign true
echo "YubiKey test" | gpg --local-user YOUR_FINGERPRINT --clearsign
```

Replace YOUR_FINGERPRINT with the verified full fingerprint. Signing is deliberately opt-in per machine, and existing Git config is preserved by the base installer. Test in a disposable repository with a signed commit and git log --show-signature. SSH authentication remains unchanged. To disable global automatic signing on a machine without the token, set commit.gpgsign and tag.gpgsign to false.

## Backup and safety

On-card generated private keys cannot be cloned. If you lose the token, a resident SSH handle cannot authenticate without it and encrypted OpenPGP data may be permanently inaccessible. If recoverability is required, generate OpenPGP keys offline, keep an encrypted offline backup and provision multiple cards before relying on them. Keep revocation material separately offline. Never reset a card or generate over existing slots as part of recovery.

References: [Yubico FIDO2 SSH](https://developers.yubico.com/SSH/Securing_SSH_with_FIDO2.html), [YubiKey Guide](https://github.com/drduh/YubiKey-Guide), [GitHub signing](https://docs.github.com/en/authentication/managing-commit-signature-verification).
