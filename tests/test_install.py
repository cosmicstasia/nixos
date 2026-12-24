"""Installer integration tests with a disposable checkout and fake system tools."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


class InstallerTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.repo = Path(tmp.name)
        source = Path(__file__).resolve().parents[1]
        shutil.copy(source / "install.sh", self.repo)
        shutil.copy(source / ".sops.yaml", self.repo)
        self.sops_file = self.repo / ".sops.yaml"
        self.secret = self.repo / "secrets/attic.yaml"
        self.secret.parent.mkdir(parents=True)
        self.secret.write_text(
            "attic_push_token: ENC[test]\n"
            "sops:\n"
            "    age:\n"
            "        - recipient: age13j2x35hlwp6zrdggx9d325a84rhzwfpueacu52fhy2ty0q0d4geqnfmfgu\n"
        )
        self.hardware = self.repo / "hosts/framework/hardware-configuration.nix"
        self.hardware.parent.mkdir(parents=True)
        self.hardware.write_text("# PLACEHOLDER\n")
        self.target = self.repo / "mnt"
        self.target.mkdir()
        self.log = self.repo / "commands"
        self.log.touch()
        fake_ssh_to_age = """#!/usr/bin/env bash
if [[ "$*" == *"-private-key"* ]]; then
  echo AGE-SECRET-KEY-1TEST
else
  echo age1testrecipient
fi
"""
        fake_sops = """#!/usr/bin/env bash
echo "sops $*" >> sops.log
if [[ "$1" == "updatekeys" ]]; then
  grep -q "recipient: age1testrecipient" "$3" 2>/dev/null || \\
    printf '          recipient: age1testrecipient\\n' >> "$3"
fi
exit 0
"""
        fake_ssh_keygen = """#!/usr/bin/env bash
while [[ $# -gt 0 ]]; do
  case "$1" in -f) shift; key=$1 ;; esac
  shift
done
mkdir -p "$(dirname "$key")"
echo private > "$key"
echo pub > "$key.pub"
chmod 600 "$key"
"""
        for command, body in {
            "sudo": '#!/usr/bin/env bash\nexec "$@"',
            "git": "#!/usr/bin/env bash\nexit 0",
            "ssh-to-age": fake_ssh_to_age,
            "sops": fake_sops,
            "ssh-keygen": fake_ssh_keygen,
            "nix": """#!/usr/bin/env bash
case "$*" in
  *"nixosConfigurations --apply"*) printf 'framework\\nnixos' ;;
  *getFlake*) echo /nix/store/source ;;
  *fileSystems*) printf '/ /dev/null ext4 \\n/boot /dev/zero vfat \\n' ;;
  *build*) exit "${BUILD_STATUS:-0}" ;;
  *) exit 2 ;;
esac""",
            "findmnt": """#!/usr/bin/env bash
case "$*" in
  *boot*SOURCE*) echo /dev/zero ;;
  *SOURCE*) echo "${DEVICE:-/dev/null}" ;;
  *boot*FSTYPE*) echo vfat ;;
  *FSTYPE*) echo ext4 ;;
esac""",
            "nixos-generate-config": '#!/usr/bin/env bash\necho generated; exit "${GEN_STATUS:-0}"',
            "nixos-rebuild": '#!/usr/bin/env bash\necho "rebuild $*" >> commands',
            "uname": "#!/usr/bin/env bash\necho framework.example.org",
            "nixos-install": '#!/usr/bin/env bash\necho "install $*" >> commands',
            "nixos-enter": '#!/usr/bin/env bash\necho "enter $*" >> commands',
        }.items():
            path = self.repo / command
            path.write_text(body + "\n")
            path.chmod(0o755)

    def deploy(self, *args, success=False, **env):
        result = subprocess.run(
            [str(self.repo / "install.sh"), "--install", str(self.target), *args],
            env={**os.environ, "PATH": f"{self.repo}:{os.environ['PATH']}", **env},
            input="n\n", text=True, capture_output=True,
        )
        self.assertEqual(result.returncode == 0, success, result.stderr)
        if not success or "--dry-run" in args:
            self.assertEqual(self.log.read_text(), "")
            self.assertEqual(self.hardware.read_text(), "# PLACEHOLDER\n")

    def test_boot_uses_short_hostname(self):
        subprocess.run(
            [str(self.repo / "install.sh"), "--boot", "--yes"],
            env={**os.environ, "PATH": f"{self.repo}:{os.environ['PATH']}"},
            check=True, capture_output=True,
        )
        self.assertEqual(self.log.read_text(), "rebuild boot --flake path:/nix/store/source#framework\n")

    def test_refuses_missing_or_unknown_host(self):
        self.deploy("--yes")
        self.deploy("unknown", "--yes")

    def test_preview_cancel_and_failures_restore_placeholder(self):
        self.deploy("framework", "--dry-run", success=True)
        self.deploy("framework")
        self.deploy("framework", "--yes", GEN_STATUS="1")
        self.deploy("framework", "--yes", DEVICE="/dev/zero")
        self.deploy("framework", "--yes", BUILD_STATUS="1")

    def test_install_adds_host_sops_recipient_and_updates_attic_secret(self):
        self.assertNotIn("age1testrecipient", self.sops_file.read_text())
        self.deploy("framework", "--yes", success=True)
        self.assertIn("- age1testrecipient", self.sops_file.read_text())
        self.assertIn("recipient: age1testrecipient", self.secret.read_text())
        self.assertIn("sops updatekeys --yes secrets/attic.yaml", (self.repo / "sops.log").read_text())

    def test_dry_run_does_not_change_sops_files(self):
        before_sops = self.sops_file.read_text()
        before_secret = self.secret.read_text()
        self.deploy("framework", "--dry-run", success=True)
        self.assertEqual(self.sops_file.read_text(), before_sops)
        self.assertEqual(self.secret.read_text(), before_secret)

    def test_install_keeps_hardware_and_does_not_regenerate(self):
        self.deploy("framework", "--yes", success=True)
        self.assertEqual(self.hardware.read_text(), "generated\n")
        self.assertIn(f"install --root {self.target} --flake path:/nix/store/source#framework",
                      self.log.read_text())
        self.assertIn("passwd anastasia", self.log.read_text())
        self.deploy("framework", "--yes", GEN_STATUS="1", success=True)
