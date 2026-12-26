"""The capitals' one handling table and what writes it into their specs (scripts/capital_handling.py)."""
from __future__ import annotations

import importlib.util
import json
import shutil
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
_spec = importlib.util.spec_from_file_location("capital_handling", ROOT / "scripts" / "capital_handling.py")
ch = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(ch)


class CapitalHandlingTest(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.root = Path(self._tmp.name)
        shutil.copytree(ROOT / "assets/ships", self.root / "assets/ships")
        (self.root / "data/capitals").mkdir(parents=True)
        self.table = json.loads((ROOT / ch.TABLE).read_text(encoding="utf-8"))
        self._save()

    def _save(self) -> None:
        (self.root / ch.TABLE).write_text(json.dumps(self.table), encoding="utf-8")

    def _text(self, ship: str) -> str:
        return (self.root / ch.SPECS / f"{ship}.tres").read_text(encoding="utf-8")

    def test_the_repos_specs_hold_the_table(self) -> None:
        self.assertEqual(ch.main(["--check"]), 0, "run scripts/capital_handling.py")

    def test_writing_again_changes_nothing(self) -> None:
        before = {ship: self._text(ship) for ship in self.table["ships"] if (ROOT / ch.SPECS / f"{ship}.tres").exists()}
        self.assertEqual(ch.main([], self.root), 0)
        self.assertEqual({ship: self._text(ship) for ship in before}, before)

    def test_one_changed_row_is_found_and_written_and_its_braking_share_stays(self) -> None:
        self.table["ships"]["ea_nova"].update(share=0.5, ahead_mps2=6.0)
        self._save()
        self.assertEqual(ch.main(["--check"], self.root), 1)
        self.assertEqual(ch.main([], self.root), 0)
        self.assertEqual(ch.main(["--check"], self.root), 0)
        nova = self._text("ea_nova")
        self.assertIn("rate_max = Vector3(18, 18, 18)", nova)
        self.assertAlmostEqual(ch._read(nova, "pod_retro_thrust")[0] / ch._read(nova, "pod_main_thrust")[0], 0.25, 3)

    def test_a_ship_with_a_spec_needs_its_nozzles_and_one_without_waits(self) -> None:
        del self.table["ships"]["vree_xill"]["nozzles"]  # as before it was built
        (self.root / ch.SPECS / "vree_xill.tres").unlink()
        self._save()
        self.assertEqual(ch.main([], self.root), 0)
        del self.table["ships"]["ea_nova"]["nozzles"]
        self._save()
        self.assertEqual(ch.main([], self.root), 1)


if __name__ == "__main__":
    unittest.main()
