"""Tests of dofus-manager: which zaap-start.sh is backed up and put back."""
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "system_files/usr/bin/dofus-manager"
# Only the zaap functions: the whole script needs KDE
SETUP = """
set -u
ok() { :; }; warn() { :; }; die() { exit 1; }
MAIN_ID=1; BACKUP_SUFFIX=.bak-installer; ZAAP="$2"
source <(sed -n -e '/^zaap_is_ours()/p' -e '/^write_zaap()/,/^}/p' \\
    -e '/^write_stock_zaap()/,/^}/p' -e '/^restore_zaap()/,/^}/p' "$1")
"""


class Zaap(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.zaap = Path(self.dir.name, "zaap-start.sh")
        self.backup = Path(f"{self.zaap}.bak-installer")

    def tearDown(self):
        self.dir.cleanup()

    def run_steps(self, steps):
        subprocess.run(["bash", "-c", SETUP + steps, "bash", str(SCRIPT), str(self.zaap)], check=True)

    def test_backup_follows_a_game_update(self):
        self.zaap.write_text("game v1")
        self.run_steps("write_zaap; write_zaap")
        self.assertEqual(self.backup.read_text(), "game v1")
        self.zaap.write_text("game v2")
        self.run_steps("write_zaap; restore_zaap")
        self.assertEqual(self.zaap.read_text(), "game v2")

    def test_modified_backup_is_never_put_back(self):
        self.zaap.write_text("game")
        self.run_steps("write_zaap")
        self.backup.write_text("systemctl --user start dofus-manager.service")
        self.run_steps("restore_zaap")
        self.assertNotIn("dofus-manager", self.zaap.read_text())
        self.assertIn("./Dofus.x64", self.zaap.read_text())


if __name__ == "__main__":
    unittest.main()
