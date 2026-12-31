"""Every ship that draws main plumes draws one at each nozzle its model shows from astern, in that nozzle's outline, on its middle (``tools/refview/nozzle_outlines.py``)."""

from __future__ import annotations

import unittest
from concurrent.futures import ProcessPoolExecutor

import numpy as np

from tools.procgen.parts.mouths import mouth, outline
from tools.refview import nozzle_outlines as no

SHAPE = 0.84  # how alike a plume's outline and its nozzle's must be at one size, overlap over union: a circle on a two to one slot has 0.6
WIDTH = (0.6, 2.3)  # a plume's width over its throat's: a bell's mouth is up to twice its throat
OFF = 0.15  # how far a plume may stand from its nozzle's middle, in nozzle radii
# Ships whose nozzle is not one opening the plume could copy; their looks wait for a decision.
OPEN_QUESTIONS = {
    "raider_fighter": "its light shines through louvers above and below each nacelle, its plume leaves the nacelle's round end",
    "brakiri_bokmai": "an oval dome stands out of an open cup, with no throat",
    "isa_victory": "a flat plate between two strips of light, its plume the plate's rectangle",
}


def _report(item: tuple[str, float]) -> no.Report:
    return no.compare(item[0], scale=item[1])


class ModelTests(unittest.TestCase):
    def test_every_plume_has_its_nozzles_outline_and_every_nozzle_its_plume(self) -> None:
        ships = {a: s for a, s in no.ships().items() if a not in OPEN_QUESTIONS}
        if not ships:
            self.skipTest("no ship is generated (scripts/gen_assets.sh)")
        with ProcessPoolExecutor(max_workers=2) as pool:
            reports = list(pool.map(_report, ships.items()))
        for report in reports:
            with self.subTest(report.asset):
                self.assertEqual(report.bare, [], "a nozzle with no plume: list it in the hardpoints' mouths (parts/mouths.py)")
                for m in report.matches:
                    said = f"{m.plume.name}: {m}"
                    self.assertEqual(m.nozzles, 1, said)
                    self.assertGreaterEqual(m.shape, SHAPE, said)
                    self.assertTrue(WIDTH[0] <= m.size <= WIDTH[1], said)
                    self.assertLessEqual(m.off, OFF, said)


class OutlineTests(unittest.TestCase):
    def test_the_outlines_are_the_games(self) -> None:
        """The same numbers as ``tests/unit/test_nozzle_mouth.gd``."""
        slot = outline(mouth("slot", (0.0, 0.0, 0.0), (2.0, 0.5), ("r",), corner_m=0.1), 6)
        np.testing.assert_allclose(slot[0], (2.0, 0.4), atol=1e-9)
        np.testing.assert_allclose(slot[5], (1.9, 0.5), atol=1e-9)
        tapered = outline(mouth("slot", (0.0, 0.0, 0.0), (2.0, 0.5), ("r",), corner_m=0.0, taper=0.5), 6)
        np.testing.assert_allclose(tapered[[0, 6]], ((2.0, 1.0 / 3.0), (-2.0, 2.0 / 3.0)), atol=1e-9)
        turned = outline(mouth("slot", (1.0, 0.0, 0.0), (2.0, 0.5), ("r",), corner_m=0.0, taper=0.5, up=(0.0, -1.0, 0.0)), 6)
        np.testing.assert_allclose(turned[0], (-1.0, -1.0 / 3.0), atol=1e-9)

    def test_a_circle_on_a_slot_fails_and_the_slot_itself_does_not(self) -> None:
        x, y = np.meshgrid(np.linspace(-3.0, 3.0, 301), np.linspace(3.0, -3.0, 301))
        slot = outline(mouth("slot", (0.0, 0.0, 0.0), (2.0, 0.7), ("r",), corner_m=0.1))
        mask = (np.abs(x) < 2.0) & (np.abs(y) < 0.7)
        self.assertGreater(no.shape_match(mask, x, y, slot), 0.97)
        self.assertLess(no.shape_match(mask, x, y, outline(mouth("disc", (0.0, 0.0, 0.0), (1.0, 1.0), ("r",)))), 0.65)

    def test_a_ship_with_mouths_draws_only_them(self) -> None:
        pods = [{"name": n, "main": {"position": [x, 0.0, 5.0], "radius": 0.2}} for n, x in (("l", -1.0), ("r", 1.0))]
        self.assertEqual([p.name for p in no.plumes_of({"pods": pods})], ["l", "r"])
        self.assertAlmostEqual(float(np.ptp(no.plumes_of({"pods": pods})[0].outline[:, 0])), 0.8, msg="a small nozzle keeps the Starfury's plume")
        shared = mouth("bell", (0.0, 0.0, 5.0), (0.43, 0.43), ("l", "r"))
        self.assertEqual([p.name for p in no.plumes_of({"pods": pods, "mouths": [shared]})], ["bell"])


if __name__ == "__main__":
    unittest.main()
