import importlib.util
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

script = Path(__file__).resolve().parents[1] / "pkgs/limine-snapper-sync.py"
spec = importlib.util.spec_from_file_location("sync", script)
sync = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sync)


class SyncTests(unittest.TestCase):
    @patch.object(sync, "btrfs")
    def test_prune_only_unchanged_expired_clones(self, btrfs):
        uuid = "01234567-89ab-cdef-0123-0123456789ab"
        btrfs.return_value.stdout = f"UUID: {uuid}\nGeneration: 42\n"
        with tempfile.TemporaryDirectory() as directory:
            top = Path(directory)
            for sid in range(1, 7):
                (top / str(sid)).mkdir()
            # 1 eligible, 2 running, 3 legacy, 4 modified, 5 replaced, 6 expired.
            for sid in (1, 2, 4, 5, 6):
                identity = uuid.replace("a", "b") if sid == 5 else uuid
                generation = 41 if sid == 4 else 42
                (top / f".{sid}.revision").write_text(f"{identity} {generation}\n")
            sync.prune_clones(top, {1}, f"{sync.CLONE_SUBVOL}/2")
            deleted = [c.args[2] for c in btrfs.call_args_list if c.args[1] == "delete"]
            self.assertEqual(deleted, [str(top / "6")])
            self.assertFalse((top / ".6.revision").exists())

    def test_signed_sync_waits_for_first_install(self):
        with tempfile.TemporaryDirectory() as directory:
            config = Path(directory) / "limine.conf"
            config.write_text("menu")
            with patch.object(sync, "manage_clones") as clones:
                result = sync.main(["--root-device", "test", "--root-spec", "test",
                                    "--secure-boot", "--pristine-efi", "unused",
                                    "--efi-binary", f"{directory}/BOOTX64.EFI",
                                    "--sbctl-dir", f"{directory}/sbctl",
                                    "--state-dir", f"{directory}/state",
                                    "--limine-config", str(config),
                                    "--lock-file", f"{directory}/lock"])
            # nh aborts the whole update if this service fails.
            self.assertEqual(result, 0)
            clones.assert_not_called()
            self.assertEqual(config.read_text(), "menu")

    def test_discovery_and_update_share_lock(self):
        with tempfile.TemporaryDirectory() as directory:
            config = Path(directory) / "limine.conf"
            config.touch()
            lock = Path(directory) / "lock"

            def assert_locked(*args):
                with lock.open() as other:
                    with self.assertRaises(BlockingIOError):
                        sync.fcntl.flock(other, sync.fcntl.LOCK_EX | sync.fcntl.LOCK_NB)
                return []

            with (
                patch.object(sync, "load_generations", side_effect=assert_locked),
                patch.object(sync, "load_snapshots", side_effect=assert_locked),
                patch.object(sync, "manage_clones", side_effect=assert_locked),
                patch.object(sync, "update_config", side_effect=assert_locked) as update,
            ):
                result = sync.main(["--root-device", "test", "--root-spec", "test",
                                    "--limine-config", str(config), "--lock-file", str(lock)])
                self.assertEqual(result, 0)
                update.assert_called_once()
