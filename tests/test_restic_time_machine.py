import contextlib
import importlib.util
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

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

    def test_ls_sorts_before_truncating(self):
        base = self.mount / "snapshots" / "2026-12-24T21:40:46-05:00" / "big"
        base.mkdir()
        for index in range(5001):
            (base / f"f{index:05}").touch()
        (base / "zdir").mkdir()
        payload = self.run_helper(
            "ls", "--snapshot", "2026-12-24T21:40:46-05:00", "--path", "/big"
        )
        self.assertTrue(payload["truncated"])
        names = [entry["name"] for entry in payload["entries"]]
        self.assertEqual(names[:2], ["zdir", "f00000"])
        self.assertEqual(names[-1], "f04998")

    def last_run(self, unit, start, end, summary=None):
        spec = importlib.util.spec_from_file_location("restic_tm", HELPER)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        out = io.StringIO()
        with (
            mock.patch.multiple(
                module,
                show_unit=lambda name: {"LoadState": "loaded", **unit},
                latest_run_start=lambda: start,
                latest_run_end=lambda: end,
                latest_summary=lambda: {"backup_end": "2026-12-20T02:00:00-05:00"},
                summary_since=lambda epoch: summary,
                last_error=lambda epoch: "",
            ),
            contextlib.redirect_stdout(out),
        ):
            module.cmd_status()
        return json.loads(out.getvalue())["destinations"][0]["last_run"]

    def test_status_survives_reboot(self):
        # After a reboot systemd has no timestamps and says Result=success.
        clean = {"ActiveState": "inactive", "Result": "success"}
        good = self.last_run(clean, 1000, (2000, "Finished"), {"data_added": 5})
        self.assertEqual((good["result"], good["data_added_bytes"]), ("ok", 5))
        self.assertTrue(good["finished_at"])
        failed = self.last_run(clean, 1000, (2000, "Failed"))
        self.assertEqual(failed["result"], "failed")
        cut_off = self.last_run(clean, 3000, (2000, "Finished"))
        self.assertEqual(cut_off["result"], "failed")
        self.assertIn("interrupted", cut_off["error"])

    def test_stopped_backup_is_not_a_failure(self):
        run = self.last_run(
            {"ActiveState": "failed", "Result": "signal"}, 1000, (2000, "Stopped")
        )
        self.assertEqual(run["result"], "stopped")
        self.assertIsNone(run["data_added_bytes"])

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
