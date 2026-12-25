"""The Flyer's cabin: the Nial's round window and screens, larger, behind the ship's own glass, in a room inside its fuselage."""

from __future__ import annotations

import math
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import minbari_flyer as flyer
from tools.procgen.core import civilian as cv
from tools.procgen.core.geometry import Mesh
from tools.procgen.parts import minbari_flyer as mp
from tools.procgen.parts import minbari_flyer_cockpit as cabin
from tools.procgen.parts.nial_cockpit import FOCAL_PX, NIAL_COCKPIT, cockpit_screens
from tools.procgen.styles.ea_civilian import lin
from tools.procgen.styles.minbari_nial import SCREEN_TINT
from tools.procgen.tests.cabin_checks import CabinChecks, assert_built_cabin, both_sides, reach

ORIGIN = np.zeros(3)


class FlyerCabinTests(CabinChecks, unittest.TestCase):
    OPEN = ((0.3, 0.0), (0.3, -15.0), (15.0, 5.0), (25.0, 4.0), (0.3, 28.0))
    CLOSED = ((35.0, 0.0), (0.3, 40.0), (0.3, -30.0), (60.0, 0.0), (90.0, 0.0), (120.0, 0.0), (180.0, 0.0), (0.3, 85.0), (40.0, -50.0))
    PREFIX, GLOWS = "mf_cockpit_", cabin.GLOWING

    @classmethod
    def setUpClass(cls) -> None:
        cls.INSIDE = cabin.interior(ORIGIN, cabin.style())
        cls.PIECES = flyer.assemble(flyer.looks()[flyer.DEFAULT_OPTION].style)

    def test_the_round_window_looks_out_through_the_ships_own_glass(self) -> None:
        glass = next(p for p in self.PIECES if p.name == mp.CANOPY).part.mesh.translated(-np.array(mp.EYE))
        x, y = NIAL_COCKPIT.center_px
        turns = np.radians(np.arange(3.0, 360.0, 15.0))
        rim = [(x + 0.99 * NIAL_COCKPIT.window[0] * math.cos(a), y + 0.99 * NIAL_COCKPIT.window[0] * math.sin(a)) for a in turns]
        ways = [(math.degrees(math.atan2(u, FOCAL_PX)), math.degrees(math.atan2(v, math.hypot(u, FOCAL_PX)))) for u, v in rim]
        self.assertTrue(np.isinf(reach(self.INSIDE, ways)).sum() >= 18, "open to its rim, but where the screens stand before it")
        self.assertTrue(np.isfinite(reach(glass, ways)).all(), "all of it glass")
        gap = mp.EYE[2] - cabin.SCALE * NIAL_COCKPIT.window[1] - float(mp.rings_of("cap")[-1][0, 2])
        self.assertTrue(-0.05 < gap < 0.10, f"the window stands at the glass's foot, {gap:.2f} m behind it")

    def test_the_room_stands_inside_the_fuselage(self) -> None:
        rings = mp.rings_of("fuselage")
        z = np.array([float(r[0, 2]) for r in rings])
        radius = np.array([float(np.abs(r[:, 0]).max()) for r in rings])
        points = self.INSIDE.vertices + np.array(mp.EYE)
        room = points[points[:, 2] > mp.rings_of("cap")[-1][0, 2]]
        self.assertGreater(len(room), 1000)
        self.assertLess(float((np.hypot(room[:, 0], room[:, 1]) - np.interp(room[:, 2], z, radius)).max()), -0.02)

    def test_the_ring_holds_the_nials_screens(self) -> None:
        screens = cabin.screens(ORIGIN)
        for name, screen in cockpit_screens(NIAL_COCKPIT, ORIGIN, lin(SCREEN_TINT)).items():
            for key in ("center", "size"):
                np.testing.assert_allclose(screens[name][key], cabin.SCALE * np.array(screen[key]))
            self.assertEqual(screens[name]["tint"], screen["tint"], "the Nial's amber")
            np.testing.assert_allclose(np.array(screens[name]["size"]) * screens[name]["texels_per_m"], np.array(screen["size"]) * screen["texels_per_m"])

    def test_the_cabin_is_written_with_its_light_and_its_amber_screens(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            hardpoints: dict = {"cockpit_camera": {"position": [0.0, 0.0, 0.0]}}
            cv.write_cabin(Path(tmp), hardpoints, *flyer.cabin(ORIGIN))
            assert_built_cabin(self, Path(tmp), hardpoints)
        for name, screen in hardpoints["screens"].items():
            np.testing.assert_allclose(screen["tint"], lin(SCREEN_TINT), atol=1e-4, err_msg=name)
            self.assertGreater(screen["texels_per_m"], 100.0, name)

    def test_only_the_fuselage_and_its_glass_are_left_out_of_the_cockpit_view(self) -> None:
        for p in self.PIECES:
            clear = {"canopy" in m.name for m in p.part.mesh.materials}
            self.assertEqual(clear, {p.name in flyer.IN_CABIN}, p.name)

    def test_the_rest_of_the_hull_leaves_the_window_open(self) -> None:
        rest = Mesh.concatenate([p.part.mesh for p in self.PIECES if p.name not in flyer.IN_CABIN]).translated(-np.array(mp.EYE))
        self.assertTrue(np.isinf(reach(rest, both_sides(self.OPEN))).all())


if __name__ == "__main__":
    unittest.main()
