#!/usr/bin/env python3
"""Offline regression tests. All keys, keyrings and config live in temporary dirs."""
import os
from pathlib import Path
import shutil
import stat
import subprocess
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[1]


class YubiKeyTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.workspace = tempfile.TemporaryDirectory(prefix="yk-", dir="/tmp")
        cls.root = Path(cls.workspace.name)
        cls.real_gpg = shutil.which("gpg")
        cls.real_ssh_keygen = shutil.which("ssh-keygen")
        if not cls.real_gpg or not cls.real_ssh_keygen:
            cls.workspace.cleanup()
            raise RuntimeError("These tests require GnuPG and OpenSSH (no hardware or network).")
        # Short paths also leave room for macOS Unix-domain agent socket names.
        cls.cert_home = cls.root / "certificates"
        cls.cert_home.mkdir(mode=0o700)
        # Disposable test credentials, generated only in the temporary workspace.
        for name in ("Trusted", "Other"):
            cls.command([cls.real_gpg, "--homedir", str(cls.cert_home), "--batch",
                         "--pinentry-mode", "loopback", "--passphrase", "",
                         "--quick-generate-key", f"{name} Test <{name.lower()}@example.invalid>",
                         "ed25519", "sign", "0"])
        listing = cls.command([cls.real_gpg, "--homedir", str(cls.cert_home), "--with-colons",
                               "--list-keys"]).stdout
        cls.fingerprints = [line.split(":")[9] for line in listing.splitlines()
                            if line.startswith("fpr:")]
        cls.fingerprint = cls.fingerprints[0]
        cls.command([cls.real_gpg, "--homedir", str(cls.cert_home), "--batch", "--pinentry-mode",
                     "loopback", "--passphrase", "", "--quick-add-key", cls.fingerprint,
                     "ed25519", "sign", "0"])
        listing = cls.command([cls.real_gpg, "--homedir", str(cls.cert_home), "--with-colons",
                               "--list-keys", cls.fingerprint]).stdout
        cls.subkey_fingerprint = [line.split(":")[9] for line in listing.splitlines()
                                  if line.startswith("fpr:")][1]
        cls.bundle = cls.root / "public-bundle.gpg"
        cls.bundle.write_bytes(subprocess.check_output(
            [cls.real_gpg, "--homedir", str(cls.cert_home), "--export"]))
        cls.secret_bundle = cls.root / "secret-bundle.gpg"
        cls.secret_bundle.write_bytes(subprocess.check_output(
            [cls.real_gpg, "--homedir", str(cls.cert_home), "--batch", "--pinentry-mode", "loopback",
             "--passphrase", "", "--export-secret-keys", cls.fingerprint]))
        cls.ssh_keys = cls.root / "resident"
        cls.ssh_keys.mkdir()
        for name in ("first", "second"):
            cls.command([cls.real_ssh_keygen, "-q", "-t", "ed25519", "-N", "",
                         "-f", str(cls.ssh_keys / name)])

    @classmethod
    def tearDownClass(cls):
        subprocess.run(["gpgconf", "--homedir", str(cls.cert_home), "--kill", "all"],
                       capture_output=True, check=False)
        cls.workspace.cleanup()

    @staticmethod
    def command(args, **kwargs):
        result = subprocess.run(args, text=True, capture_output=True, **kwargs)
        if result.returncode:
            raise AssertionError(f"Command failed: {args}\n{result.stdout}{result.stderr}")
        return result

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(dir=self.root)
        self.addCleanup(self.temp.cleanup)
        self.case = Path(self.temp.name)
        self.home = self.case / "home with spaces"
        self.home.mkdir()
        self.bin = self.case / "bin"
        self.bin.mkdir()
        self.gpg_home = self.home / ".gnupg"
        self.calls = self.case / "calls"
        self.env = {"PATH": f"{self.bin}:/usr/bin:/bin:/usr/sbin:/sbin",
                    "HOME": str(self.home), "GNUPGHOME": str(self.gpg_home),
                    "TMPDIR": str(self.case), "LC_ALL": "C", "DOTFILES_DIR": str(REPO),
                    "TEST_CALLS": str(self.calls), "TEST_OS": "Linux",
                    "REAL_GPG": self.real_gpg, "REAL_SSH_KEYGEN": self.real_ssh_keygen,
                    "TEST_CERTIFICATE": str(self.bundle), "TEST_RESIDENT": str(self.ssh_keys)}
        # These are process boundaries for USB, networking and platform discovery.
        for name in ("uname", "brew", "pinentry-mac", "ssh-keygen", "gpg", "curl",
                     "ykman", "ssh", "ssh-add", "gpgconf"):
            (self.bin / name).symlink_to(REPO / "tests/fixtures/yubikey-tool.sh")
        self.addCleanup(self.stop_agents)

    def stop_agents(self):
        if self.gpg_home.exists():
            subprocess.run(["gpgconf", "--homedir", str(self.gpg_home), "--kill", "all"],
                           capture_output=True, check=False)

    def run_script(self, script, *args, ok=True):
        result = subprocess.run(["bash", str(REPO / script), *args], env=self.env,
                                text=True, capture_output=True, timeout=30)
        if ok:
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        else:
            self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        return result

    def install(self):
        result = subprocess.run(["bash", "-c", 'set -euo pipefail; source "$DOTFILES_DIR/installers/common.sh"; '
                                 'source "$DOTFILES_DIR/installers/yubikey.sh"; install_yubikey_config'],
                                env=self.env, text=True, capture_output=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def global_git(self, key):
        return subprocess.run(["git", "config", "--global", "--get", key], env=self.env,
                              text=True, capture_output=True).stdout.strip()

    def destination(self, name="first"):
        result = self.command([self.real_ssh_keygen, "-lf", str(self.ssh_keys / f"{name}.pub"),
                               "-E", "sha256"])
        fingerprint = result.stdout.split()[1].removeprefix("SHA256:")
        return self.home / ".ssh" / ("id_sk_" + fingerprint.replace("/", "_").replace("+", "-"))

    def test_new_config_permissions_and_github_opt_in(self):
        self.install()
        for relative in (".ssh", ".ssh/config.d", ".gnupg"):
            self.assertEqual(stat.S_IMODE((self.home / relative).stat().st_mode), 0o700)
        for relative in (".ssh/config", ".ssh/config.d/github.conf.example", ".gnupg/gpg.conf",
                         ".gnupg/gpg-agent.conf"):
            self.assertEqual(stat.S_IMODE((self.home / relative).stat().st_mode), 0o600)
        self.assertFalse((self.home / ".ssh/config.d/github.conf").exists())
        self.assertEqual(list((self.home / ".ssh/config.d").glob("*.conf")), [])

    def test_existing_config_and_dangling_symlinks_are_preserved(self):
        for relative in (".ssh/config", ".ssh/config.d/github.conf.example", ".gnupg/gpg.conf",
                         ".gnupg/gpg-agent.conf"):
            target = self.home / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text("personal settings\n")
        self.env["TEST_OS"] = "Darwin"
        self.install()
        self.install()
        for relative in (".ssh/config", ".ssh/config.d/github.conf.example", ".gnupg/gpg.conf",
                         ".gnupg/gpg-agent.conf"):
            target = self.home / relative
            self.assertEqual(target.read_text(), "personal settings\n")
            target.unlink()
            target.symlink_to(self.case / "absent")
        self.install()
        self.assertFalse((self.case / "absent").exists())
        for relative in (".ssh/config", ".ssh/config.d/github.conf.example", ".gnupg/gpg.conf",
                         ".gnupg/gpg-agent.conf"):
            self.assertTrue((self.home / relative).is_symlink())

    def test_macos_pinentry_only_for_new_agent_config(self):
        self.env["TEST_OS"] = "Darwin"
        self.env["GNUPGHOME"] = str(self.case / "custom keyring")
        self.install()
        agent = Path(self.env["GNUPGHOME"]) / "gpg-agent.conf"
        self.assertIn(f"pinentry-program {self.bin}/pinentry-mac\n", agent.read_text())
        first = agent.read_bytes()
        self.install()
        self.assertEqual(agent.read_bytes(), first)
        self.assertFalse(self.gpg_home.exists())

    def test_macos_without_pinentry_keeps_valid_defaults(self):
        self.env["TEST_OS"] = "Darwin"
        (self.bin / "pinentry-mac").unlink()
        self.install()
        self.assertNotIn("pinentry-program", (self.gpg_home / "gpg-agent.conf").read_text())

    def test_existing_config_symlinks_preserve_their_targets(self):
        personal = self.case / "personal"
        personal.write_text("personal settings\n")
        for relative in (".ssh/config", ".ssh/config.d/github.conf.example", ".gnupg/gpg.conf",
                         ".gnupg/gpg-agent.conf"):
            target = self.home / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            target.symlink_to(personal)
        self.env["TEST_OS"] = "Darwin"
        self.install()
        self.assertEqual(personal.read_text(), "personal settings\n")
        self.assertTrue((self.home / ".ssh/config").is_symlink())

    def test_linux_does_not_select_macos_pinentry(self):
        self.install()
        self.assertNotIn("pinentry-program", (self.gpg_home / "gpg-agent.conf").read_text())

    def test_ssh_recovers_multiple_credentials_and_reruns_without_overwrite(self):
        self.run_script("scripts/recover-yubikey.sh", "ssh")
        for name in ("first", "second"):
            dest = self.destination(name)
            self.assertEqual(dest.read_text(), f"synthetic resident handle {name}\n")
            self.assertEqual(Path(f"{dest}.pub").read_bytes(), (self.ssh_keys / f"{name}.pub").read_bytes())
            self.assertEqual(stat.S_IMODE(dest.stat().st_mode), 0o600)
            # Keep even modified local handles when their public key still matches.
            dest.write_text("existing handle\n")
        self.run_script("scripts/recover-yubikey.sh", "ssh")
        for name in ("first", "second"):
            self.assertEqual(self.destination(name).read_text(), "existing handle\n")
        self.assertEqual(list(self.case.glob("tmp.*")), [])

    def test_ssh_conflicts_and_symlinks_are_never_overwritten(self):
        dest = self.destination()
        dest.parent.mkdir()
        for kind in ("handle", "public", "symlink"):
            with self.subTest(kind=kind):
                target = Path(f"{dest}.pub") if kind == "public" else dest
                if kind == "symlink":
                    target.symlink_to(self.case / "absent")
                else:
                    target.write_text("personal material\n")
                self.run_script("scripts/recover-yubikey.sh", "ssh", ok=False)
                if kind == "symlink":
                    self.assertTrue(target.is_symlink())
                    self.assertFalse((self.case / "absent").exists())
                else:
                    self.assertEqual(target.read_text(), "personal material\n")
                target.unlink()

    def test_ssh_mismatched_public_key_preserves_both_files(self):
        dest = self.destination()
        dest.parent.mkdir()
        dest.write_text("personal handle\n")
        pub = Path(f"{dest}.pub")
        pub.write_bytes((self.ssh_keys / "second.pub").read_bytes())
        self.run_script("scripts/recover-yubikey.sh", "ssh", ok=False)
        self.assertEqual(dest.read_text(), "personal handle\n")
        self.assertEqual(pub.read_bytes(), (self.ssh_keys / "second.pub").read_bytes())

    def test_ssh_empty_recovery_missing_handle_and_device_failure(self):
        for state in ("empty", "missing-handle", "failure"):
            with self.subTest(state=state):
                self.env["TEST_SSH_STATE"] = state
                self.run_script("scripts/recover-yubikey.sh", "ssh", ok=False)
                self.assertEqual(list((self.home / ".ssh").glob("id_*")), [])
                self.assertEqual(list(self.case.glob("tmp.*")), [])

    def test_macos_uses_homebrew_ssh(self):
        self.env["TEST_OS"] = "Darwin"
        self.run_script("scripts/recover-yubikey.sh", "ssh")
        self.assertTrue(self.destination().exists())
        self.assertIn("brew --prefix openssh", self.calls.read_text())

    def test_gpg_imports_only_trusted_certificate_without_enabling_signing(self):
        self.run_script("scripts/recover-yubikey.sh", "gpg", "--file", str(self.bundle),
                        "--fingerprint", self.fingerprint.lower())
        result = self.command([self.real_gpg, "--homedir", str(self.gpg_home), "--with-colons", "--list-keys"])
        self.assertIn(self.fingerprint, result.stdout)
        self.assertNotIn(self.fingerprints[1], result.stdout)
        self.assertEqual(self.global_git("commit.gpgsign"), "")
        self.assertEqual(self.global_git("user.signingkey"), "")
        self.assertEqual(list((self.gpg_home / "private-keys-v1.d").glob("*")), [])

    def test_gpg_discards_secret_material_in_a_supplied_backup(self):
        self.run_script("scripts/recover-yubikey.sh", "gpg", "--file", str(self.secret_bundle),
                        "--fingerprint", self.fingerprint)
        self.assertEqual(list((self.gpg_home / "private-keys-v1.d").glob("*")), [])
        result = self.command([self.real_gpg, "--homedir", str(self.gpg_home), "--list-secret-keys"])
        self.assertEqual(result.stdout.strip(), "")

    def test_gpg_malformed_certificate_does_not_touch_personal_keyring(self):
        malformed = self.case / "invalid.gpg"
        malformed.write_text("not an OpenPGP certificate\n")
        self.run_script("scripts/recover-yubikey.sh", "gpg", "--file", str(malformed),
                        "--fingerprint", self.fingerprint, ok=False)
        self.assertFalse(self.gpg_home.exists())

    def test_gpg_wrong_fingerprint_does_not_touch_personal_keyring(self):
        self.run_script("scripts/recover-yubikey.sh", "gpg", "--file", str(self.bundle),
                        "--fingerprint", "A" * 40, ok=False)
        self.assertFalse(self.gpg_home.exists())
        self.assertEqual(self.global_git("commit.gpgsign"), "")

    def test_gpg_subkey_fingerprint_cannot_replace_trusted_primary(self):
        self.run_script("scripts/recover-yubikey.sh", "gpg", "--file", str(self.bundle),
                        "--fingerprint", self.subkey_fingerprint, ok=False)
        self.assertFalse(self.gpg_home.exists())

    def test_card_failure_does_not_enable_git_signing(self):
        self.env["TEST_DEVICE_FAILURE"] = "1"
        self.run_script("scripts/recover-yubikey.sh", "gpg", "--file", str(self.bundle),
                        "--fingerprint", self.fingerprint, "--sign", ok=False)
        self.assertEqual(self.global_git("commit.gpgsign"), "")
        self.assertEqual(self.global_git("user.signingkey"), "")

    def test_gpg_invalid_arguments_do_not_import_or_download(self):
        cases = [("--file", str(self.bundle), "--fingerprint", "DEADBEEF"),
                 ("--fingerprint", self.fingerprint),
                 ("--file", str(self.bundle), "--github", "test-user", "--fingerprint", self.fingerprint),
                 ("--github", "../bad", "--fingerprint", self.fingerprint),
                 ("--file",), ("--unknown",),
                 ("--file", str(self.case / "missing"), "--fingerprint", self.fingerprint)]
        for args in cases:
            with self.subTest(args=args):
                self.run_script("scripts/recover-yubikey.sh", "gpg", *args, ok=False)
                self.assertFalse(self.gpg_home.exists())
        self.assertFalse(self.calls.exists())

    def test_github_download_and_failed_download(self):
        self.run_script("scripts/recover-yubikey.sh", "gpg", "--github", "test-user",
                        "--fingerprint", self.fingerprint)
        self.assertIn("https://github.com/test-user.gpg", self.calls.read_text())
        self.env["TEST_DOWNLOAD_FAILURE"] = "1"
        self.run_script("scripts/recover-yubikey.sh", "gpg", "--github", "test-user",
                        "--fingerprint", self.fingerprint, ok=False)

    def test_signing_is_enabled_only_after_a_successful_signature(self):
        gitconfig = self.home / ".gitconfig"
        gitconfig.write_text("[user]\n\tname = Personal Name\n[commit]\n\tgpgsign = false\n")
        self.env["TEST_SIGN_FAILURE"] = "1"
        self.run_script("scripts/recover-yubikey.sh", "gpg", "--file", str(self.bundle),
                        "--fingerprint", self.fingerprint, "--sign", ok=False)
        self.assertEqual(self.global_git("commit.gpgsign"), "false")
        self.assertEqual(self.global_git("user.signingkey"), "")
        self.env["TEST_SIGN_FAILURE"] = "0"
        self.run_script("scripts/recover-yubikey.sh", "gpg", "--file", str(self.bundle),
                        "--fingerprint", self.fingerprint, "--sign")
        for key, value in (("commit.gpgsign", "true"), ("tag.gpgsign", "true"),
                           ("gpg.format", "openpgp"), ("user.signingkey", self.fingerprint),
                           ("user.name", "Personal Name")):
            self.assertEqual(self.global_git(key), value)

    def test_diagnostics_resident_enumeration_requires_opt_in(self):
        self.run_script("scripts/check-yubikey.sh")
        self.assertNotIn("ykman fido credentials list", self.calls.read_text())
        self.calls.unlink()
        self.run_script("scripts/check-yubikey.sh", "--resident")
        self.assertIn("ykman fido credentials list", self.calls.read_text())

    def test_diagnostics_report_device_failure(self):
        self.env["TEST_DEVICE_FAILURE"] = "1"
        result = self.run_script("scripts/check-yubikey.sh", ok=False)
        self.assertIn("Unavailable or failed", result.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
