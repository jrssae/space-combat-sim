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
        self.table["ships"]["ea_nova"].update(rate_dps=18.0, ahead_mps2=6.0)
        self._save()
        self.assertEqual(ch.main(["--check"], self.root), 1)
        self.assertEqual(ch.main([], self.root), 0)
        self.assertEqual(ch.main(["--check"], self.root), 0)
        nova = self._text("ea_nova")
        self.assertIn("rate_max = Vector3(18, 18, 18)", nova)
        self.assertAlmostEqual(ch._read(nova, "pod_retro_thrust")[0] / ch._read(nova, "pod_main_thrust")[0], 0.6, 3)

    def test_the_omega_and_the_nova_brake_at_three_fifths_and_the_warlock_at_half(self) -> None:
        def share(ship: str) -> float:
            spec = self._text(ship)
            return ch._read(spec, "pod_retro_thrust")[0] / ch._read(spec, "pod_main_thrust")[0]
        for ship, brake in (("ea_omega", 0.6), ("ea_nova", 0.6), ("ea_warlock", 0.5)):
            self.assertAlmostEqual(share(ship), brake, 2, ship)

    def test_the_victory_pulls_ahead_harder_than_the_warlock(self) -> None:
        ahead = {ship: ch.handling(self.table, ship)["ahead_mps2"] for ship in ("isa_victory", "ea_warlock")}
        self.assertGreater(ahead["isa_victory"], ahead["ea_warlock"])

    def test_a_larger_battlecrab_turns_more_slowly(self) -> None:
        rates = [ch.handling(self.table, ship)["rate_dps"][1]
                 for ship in ("shadow_battlecrab", "shadow_battlecrab_1500", "shadow_battlecrab_2000")]
        self.assertEqual(rates, sorted(rates, reverse=True))
        self.assertEqual(rates[-1], 35.0)

    def test_a_longer_hull_takes_longer_to_its_full_turn_rate(self) -> None:
        base = self.table["baseline"]
        carrier = ch.handling(self.table, "raider_strike_carrier")
        self.assertEqual((carrier["rate_dps"], carrier["turn_dps2"]), (base["rate_dps"], base["turn_dps2"]), "the yardstick is its own")
        taken = {}
        for ship, row in self.table["ships"].items():
            if "length_m" in row:
                h = ch.handling(self.table, ship)
                taken[row["length_m"]] = h["rate_dps"][1] / h["turn_dps2"][1]
        times = [taken[length] for length in sorted(taken)]
        self.assertGreater(len(times), 12)
        self.assertEqual(times, sorted(times))
        # Four times the length, twice the time.
        by = {length: taken[length] / length ** 0.5 for length in taken}
        self.assertAlmostEqual(max(by.values()), min(by.values()), 6)

    def test_a_hull_that_brakes_as_strongly_as_it_speeds_up_says_so(self) -> None:
        xill = self._text("vree_xill")
        self.assertEqual(ch._read(xill, "gravitic_fraction"), [1.0])
        self.assertEqual(ch._read(xill, "pod_retro_thrust"), ch._read(xill, "pod_main_thrust"))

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
