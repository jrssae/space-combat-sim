"""``centauri_primus_driver`` before it is built (``test_centauri_primus_driver.py`` has the files): the Primus's own hull with six of its eight
turrets, the driver as a section and a piece of its own, its size against the source model's, and what the game reads of it."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.assets import centauri_primus as primus
from tools.procgen.assets import centauri_primus_driver as ship
from tools.procgen.core import capital as cap
from tools.procgen.parts import capital as cp
from tools.procgen.parts import centauri_primus_driver as driver
from tools.procgen.parts import centauri_primus_guns as guns
from tools.procgen.tests.budget_table import read_budgets
from tools.procgen.tests.test_centauri_primus import soup
from tools.refview import hull_gates

DRIVER_TRIANGLES = 11500
DRUM_ACROSS_M, LOWER_M = 90.0, 10.0  # as wide as in the show, and hung lower to clear the big turrets


class DriverLayoutTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.own = cp.with_twins(driver.modules(ship.centauri_primus_driver().style))
        cls.hull = [m for m in cp.with_twins(ship.modules()) if m.section != driver.SECTION]
        cls.points = {m.name: m.part.mesh.vertices[m.part.mesh.faces].reshape(-1, 3) for m in cls.own}

    def test_the_spec_has_no_problems(self) -> None:
        self.assertEqual(cap.problems(ship.spec()), [])

    def test_the_hull_is_the_primuss_own(self) -> None:
        mine = [m for m in ship.modules() if m.section != driver.SECTION]
        self.assertEqual([m.name for m in mine], [m.name for m in primus.modules()])
        for own, theirs in zip(mine, primus.modules(), strict=True):
            self.assertIs(own.part, theirs.part, own.name)
        self.assertEqual(ship.ORIGIN, (0.0744, 840.3591))

    def test_six_turrets_of_eight(self) -> None:
        there = {h.name for m in cp.with_twins(ship.modules()) for h in m.hardpoints if h.name.startswith("turret_")}
        whole = {guns.mount_name(k, up, s) for k in guns.KINDS for up in (1, -1) for s in "rl"}
        self.assertEqual(whole - there, {"turret_small_low_r", "turret_small_low_l"}, "the drums take their places")
        self.assertEqual(len(there), 6)

    def test_the_driver_is_a_section_with_points_of_its_own(self) -> None:
        sections = {s.name: s for s in ship.sections()}
        whole = ship.PRIMUS_POINTS + ship.DRIVER_POINTS
        self.assertAlmostEqual(sections[driver.SECTION].hull_share * whole, ship.DRIVER_POINTS)
        for s in primus.SECTIONS:
            self.assertAlmostEqual(sections[s.name].hull_share * whole, s.hull_share * ship.PRIMUS_POINTS, msg=f"{s.name} holds what the Primus's does")
        pieces = {p.name: p for p in ship.PIECES}
        self.assertTrue(pieces[driver.PIECE].fixed)
        self.assertEqual({m.section for m in self.own}, {driver.SECTION})
        self.assertEqual(sections[driver.SECTION].piece, driver.PIECE)

    def test_the_drums_are_as_big_as_in_the_show_and_hang_lower(self) -> None:
        for side, sign in (("r", 1.0), ("l", -1.0)):
            drum = np.concatenate([p for name, p in self.points.items() if name.startswith("driver_drum") and np.sign(p[:, 0].mean()) == sign])
            size = drum.max(axis=0) - drum.min(axis=0)
            self.assertAlmostEqual(size[1], DRUM_ACROSS_M, delta=1.5, msg=side)
            self.assertAlmostEqual(size[2], DRUM_ACROSS_M, delta=1.5, msg=side)
        self.assertAlmostEqual(driver.AXIS_Y - driver.DRUM_Y, LOWER_M)
        self.assertLessEqual(sum(len(m.part.mesh.faces) for m in self.own), DRIVER_TRIANGLES)
        hull = sum(len(m.part.mesh.faces) for m in self.hull)
        self.assertLessEqual(hull + DRIVER_TRIANGLES, read_budgets()["capital"].triangles)

    def test_the_two_sides_are_mirror_images(self) -> None:
        every = np.concatenate([p for name, p in self.points.items() if not name.startswith(("driver_cradle", "driver_housing"))])
        lo, hi = every.min(axis=0), every.max(axis=0)
        self.assertAlmostEqual(lo[0], -hi[0], delta=0.05)

    def test_it_does_not_flicker_against_itself_or_the_hull(self) -> None:
        box = np.concatenate(list(self.points.values()))
        lo, hi = box.min(axis=0) - 5.0, box.max(axis=0) + 5.0
        near = [(m.name, m.part.mesh) for m in self.own]
        for m in self.hull:
            corners = m.part.mesh.vertices[m.part.mesh.faces]
            beside = ((corners.max(axis=1) >= lo) & (corners.min(axis=1) <= hi)).all(axis=1)  # what is anywhere near the driver
            if beside.any():
                near.append((m.name, soup(corners[beside])))
        self.assertEqual([hit for hit in hull_gates.flicker_scan({"LOD0": near})["LOD0"] if "driver" in str(hit)], [])

    def test_the_game_reads_its_lamps_its_cradle_and_its_rails(self) -> None:
        read = driver.geometry(np.zeros(3))
        self.assertEqual((read["section"], read["piece"]), (driver.SECTION, driver.PIECE))
        lamps = read["lamps"]
        self.assertEqual(len(lamps), 2 * driver.LAMPS)
        for drum, sign in (("r", 1.0), ("l", -1.0)):
            mine = [lamp for lamp in lamps if lamp["drum"] == drum]
            self.assertEqual([lamp["place"] for lamp in mine], list(range(driver.LAMPS)))
            turns = []
            for lamp in mine:
                x, y, z = lamp["position"]
                self.assertEqual(lamp["out"], [sign, 0.0, 0.0], "each looks away from the ship")
                self.assertGreater(sign * x, 0.0)
                self.assertLess(np.hypot(y - driver.DRUM_Y, z - driver.AXIS_Z), 0.5 * DRUM_ACROSS_M, "on the drum's face")
                turns.append(np.arctan2(y - driver.DRUM_Y, -(z - driver.AXIS_Z)))
            steps = np.diff(np.unwrap(turns))
            np.testing.assert_allclose(steps, -2.0 * np.pi / driver.LAMPS, atol=1e-3, err_msg="evenly round, from the bow under the drum")
        plate = np.concatenate([p for name, p in self.points.items() if name.startswith("driver_cradle")])
        self.assertTrue(plate[:, 2].min() < read["cradle"][2] < plate[:, 2].max() + 100.0, "the rock lies between the plates")
        self.assertLess(read["rails_fore"][2], read["cradle"][2] - 200.0, "it leaves and comes in along the rails, ahead")


if __name__ == "__main__":
    unittest.main()
