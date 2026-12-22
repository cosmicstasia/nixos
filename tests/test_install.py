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
        shutil.copy(Path(__file__).resolve().parents[1] / "install.sh", self.repo)
        self.hardware = self.repo / "hosts/framework/hardware-configuration.nix"
        self.hardware.parent.mkdir(parents=True)
        self.hardware.write_text("# PLACEHOLDER\n")
        self.target = self.repo / "mnt"
        self.target.mkdir()
        self.log = self.repo / "commands"
        self.log.touch()
        for command, body in {
            "sudo": 'exec "$@"',
            "git": "exit 0",
            "nix": """
case "$*" in
  *"nixosConfigurations --apply"*) printf 'framework\\nnixos' ;;
  *getFlake*) echo /nix/store/source ;;
  *fileSystems*) printf '/ /dev/null ext4 \\n/boot /dev/zero vfat \\n' ;;
  *build*) exit "${BUILD_STATUS:-0}" ;;
  *) exit 2 ;;
esac""",
            "findmnt": """
case "$*" in
  *boot*SOURCE*) echo /dev/zero ;;
  *SOURCE*) echo "${DEVICE:-/dev/null}" ;;
  *boot*FSTYPE*) echo vfat ;;
  *FSTYPE*) echo ext4 ;;
esac""",
            "nixos-generate-config": 'echo generated; exit "${GEN_STATUS:-0}"',
            "nixos-rebuild": 'echo "rebuild $*" >> commands',
            "uname": "echo framework.example.org",
            "nixos-install": 'echo "install $*" >> commands',
            "nixos-enter": 'echo "enter $*" >> commands',
        }.items():
            path = self.repo / command
            path.write_text("#!/bin/bash\n" + body + "\n")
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

    def test_install_keeps_hardware_and_does_not_regenerate(self):
        self.deploy("framework", "--yes", success=True)
        self.assertEqual(self.hardware.read_text(), "generated\n")
        self.assertIn(f"install --root {self.target} --flake path:/nix/store/source#framework",
                      self.log.read_text())
        self.assertIn("passwd anastasia", self.log.read_text())
        self.deploy("framework", "--yes", GEN_STATUS="1", success=True)
