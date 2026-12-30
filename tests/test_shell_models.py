import shutil
import subprocess
import unittest
from pathlib import Path


class ShellModelTests(unittest.TestCase):
    @unittest.skipUnless(shutil.which("node"), "needs node")
    def test_models(self):
        script = Path(__file__).with_name("shell_models.js")
        result = subprocess.run(["node", str(script)], text=True, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_grids_do_not_fade_items_in(self):
        # A positioner's add transition is cut short by the next item to join,
        # which leaves the item see-through. Items fade themselves in instead.
        shell = Path(__file__).resolve().parents[1] / "home/gui/quickshell/main"
        for path in shell.rglob("*.qml"):
            for block in path.read_text().split("add: Transition")[1:]:
                self.assertNotIn("opacity", block[:300], path)


if __name__ == "__main__":
    unittest.main()
