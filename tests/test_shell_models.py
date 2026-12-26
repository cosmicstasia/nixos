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


if __name__ == "__main__":
    unittest.main()
