"""The Sky Serpent's cabin (``parts/drazi_sky_serpent_cockpit.py``): open where the model's own windows are and closed elsewhere, the shared
screens in their uniform place, nothing in the pilot's face, and paints the game draws with their baked light."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.core.geometry import Mesh
from tools.procgen.parts import drazi_sky_serpent_cockpit as cockpit
from tools.procgen.parts import sky_serpent_shells as shells
from tools.procgen.parts.cockpit import CockpitSpec, cockpit_screens
from tools.procgen.styles.drazi import SKY_SERPENT
from tools.procgen.tests.cabin_checks import CabinChecks, both_sides, reach


class SkySerpentCabinTests(CabinChecks, unittest.TestCase):
    INSIDE = cockpit.interior((0.0, 0.0, 0.0), SKY_SERPENT)
    # Ahead over the dash, and round the side window to behind the shoulder; the column between them stands at 35 to 45 degrees.
    OPEN = ((0.4, 0.0), (0.4, -8.0), (0.4, 20.0), (15.0, 0.0), (25.0, 15.0), (50.0, 0.0), (50.0, 15.0), (70.0, -8.0), (90.0, 0.0), (90.0, 15.0), (110.0, 5.0), (125.0, 5.0))
    CLOSED = ((0.3, 45.0), (0.3, 80.0), (0.3, -40.0), (40.0, -50.0), (90.0, 45.0), (90.0, -35.0), (150.0, 0.0), (150.0, 40.0), (179.0, 0.0), (179.0, 50.0), (120.0, -50.0))
    PREFIX = "ss_cockpit_"
    GLOWS = ("trace", "yellow", "amber", "scarlet", "white", "cell")

    def test_the_windows_are_the_ones_the_ship_shows_outside(self) -> None:
        glass = (shells.shells("glass")[0][0] - np.array(cockpit.EYE)).reshape(-1, 3)
        panes = Mesh(glass, np.arange(len(glass)).reshape(-1, 3), np.zeros(len(glass) // 3, dtype=int), (SKY_SERPENT.material("canopy_glass"),))
        ways = both_sides(self.OPEN)
        self.assertEqual([way for way, far in zip(ways, reach(panes, ways), strict=True) if not np.isfinite(far)], [], "a pane of the hull each way")

    def test_the_screens_stand_where_every_cockpit_has_them(self) -> None:
        shared = cockpit_screens(CockpitSpec(), (0.0, 0.0, 0.0))
        for name, screen in cockpit.screens((0.0, 0.0, 0.0)).items():
            for key in ("center", "size", "normal", "up"):
                np.testing.assert_allclose(screen[key], shared[name][key], atol=1e-9, err_msg=f"{name} {key}")

    def test_nothing_stands_before_a_screen(self) -> None:
        for name, screen in cockpit.screens((0.0, 0.0, 0.0)).items():
            middle, up, normal = (np.array(screen[k]) for k in ("center", "up", "normal"))
            right = np.cross(up, normal)
            for a in (-0.42, 0.0, 0.42):
                for b in (-0.3, 0.0, 0.42):
                    at = middle + a * screen["size"][0] * right + b * screen["size"][1] * up
                    if name == "octagon" and a and b:
                        continue  # its cut corners
                    way = (float(np.degrees(np.arctan2(at[0], -at[2]))), float(np.degrees(np.arctan2(at[1], np.hypot(at[0], at[2])))))
                    self.assertGreater(float(reach(self.INSIDE, [way])[0]), float(np.linalg.norm(at)) - 0.002, f"{name} at {a}, {b}")


if __name__ == "__main__":
    unittest.main()
