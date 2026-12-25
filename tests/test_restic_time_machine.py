import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HELPER = Path(__file__).resolve().parents[1] / "pkgs" / "restic_time_machine.py"


class ResticTimeMachineTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.mount = self.root / "mount"
        self.home = self.root / "home"
        self.home.mkdir()
        older = self.mount / "snapshots" / "2026-12-23T10:00:00-05:00"
        newer = self.mount / "snapshots" / "2026-12-24T21:40:46-05:00"
        (older / "home" / "anastasia").mkdir(parents=True)
        (newer / "home" / "anastasia" / "docs").mkdir(parents=True)
        (newer / "etc").mkdir(parents=True)
        (newer / "home" / "anastasia" / "docs" / "note.txt").write_text("hello\n")
        (newer / "etc" / "hostname").write_text("nixos\n")
        os.utime(older, (1000, 1000))
        os.utime(newer, (2000, 2000))
        (self.mount / "snapshots" / "latest").symlink_to(
            "2026-12-24T21:40:46-05:00"
        )

    def tearDown(self):
        self.temp.cleanup()

    def run_helper(self, *args):
        env = os.environ.copy()
        env["RESTIC_TIME_MACHINE_MOUNT_ROOT"] = str(self.mount)
        env["HOME"] = str(self.home)
        result = subprocess.run(
            [sys.executable, str(HELPER), *args],
            capture_output=True,
            text=True,
            env=env,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(result.stdout)

    def test_snapshots_newest_first_and_discovers_roots(self):
        payload = self.run_helper("snapshots", "--json")
        self.assertTrue(payload["ok"])
        ids = [snapshot["id"] for snapshot in payload["snapshots"]]
        self.assertEqual(
            ids,
            ["2026-12-24T21:40:46-05:00", "2026-12-23T10:00:00-05:00"],
        )
        newest = payload["snapshots"][0]
        self.assertEqual(newest["paths"], ["/home/anastasia", "/etc"])
        self.assertEqual(
            newest["time"], "2026-12-24T21:40:46-05:00"
        )

    def test_ls_only_lists_direct_children(self):
        payload = self.run_helper(
            "ls",
            "--snapshot",
            "2026-12-24T21:40:46-05:00",
            "--path",
            "/home/anastasia",
            "--json",
        )
        self.assertTrue(payload["ok"])
        self.assertEqual([entry["name"] for entry in payload["entries"]], ["docs"])
        self.assertEqual(payload["entries"][0]["type"], "dir")
        self.assertIsNone(payload["entries"][0]["size"])

    def test_restore_copies_into_fresh_restored_directory(self):
        snapshot = "2026-12-24T21:40:46-05:00"
        path = "/home/anastasia/docs/note.txt"
        first = self.run_helper(
            "restore", "--snapshot", snapshot, "--path", path, "--json"
        )
        self.assertTrue(first["ok"])
        restored = Path(first["restored"])
        self.assertIn(self.home / "Restored", restored.parents)
        self.assertEqual(restored.read_text(), "hello\n")

        second = self.run_helper(
            "restore", "--snapshot", snapshot, "--path", path, "--json"
        )
        self.assertTrue(second["ok"])
        self.assertNotEqual(first["target"], second["target"])
        self.assertEqual(Path(second["restored"]).read_text(), "hello\n")

    def test_restore_rejects_traversal_and_missing_snapshot(self):
        bad = self.run_helper(
            "restore",
            "--snapshot",
            "../etc",
            "--path",
            "/etc/hostname",
            "--json",
        )
        self.assertFalse(bad["ok"])
        missing = self.run_helper(
            "restore",
            "--snapshot",
            "2026-12-24T21:40:46-05:00",
            "--path",
            "/etc/../etc/hostname",
            "--json",
        )
        self.assertFalse(missing["ok"])
        self.assertFalse((self.home / "Restored").exists())


if __name__ == "__main__":
    unittest.main()
