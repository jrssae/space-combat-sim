"""The Narn transport's bridge: it looks out through the hull's own canopy hood, wears its baked light and keeps the uniform screens in place."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.core.geometry import Mesh
from tools.procgen.parts import narn_transport as nt
from tools.procgen.parts import narn_transport_cockpit as bridge
from tools.procgen.parts.cockpit import cockpit_screens
from tools.procgen.parts.narn_frazi_cockpit import GLOWING
from tools.procgen.styles.narn import NARN
from tools.procgen.styles.narn_frazi import FRAZI
from tools.procgen.tests.cabin_checks import CabinChecks, both_sides, reach

ORIGIN = np.zeros(3)


class BridgeTests(CabinChecks, unittest.TestCase):
    OPEN = ((0.3, 0.0), (0.3, -8.0), (12.0, 8.0), (22.0, 0.0), (0.3, 24.0), (48.0, 5.0), (62.0, 0.0))
    CLOSED = ((0.3, -30.0), (110.0, 0.0), (130.0, 0.0), (180.0, 0.0), (0.3, 85.0), (40.0, -50.0))
    PREFIX, GLOWS = "fz_cockpit_", GLOWING

    @classmethod
    def setUpClass(cls) -> None:
        cls.INSIDE = bridge.interior(ORIGIN, FRAZI)
        cls.PIECES = nt.assemble(NARN)

    def test_the_windows_are_the_hulls_own_canopy_hood(self) -> None:
        hood = next(p for p in self.PIECES if p.name == "cockpit").part.mesh.vertices
        for corner in (*bridge.HOOD_FOOT, *bridge.HOOD_HEAD):
            self.assertLess(float(np.linalg.norm(hood - np.array(corner), axis=1).min()), 0.05, f"a corner of the hood stands at {corner}")

    def test_the_hull_leaves_the_windows_open(self) -> None:
        rest = Mesh.concatenate([p.part.mesh for p in self.PIECES if p.name != "cockpit"]).translated(-np.array(nt.EYE))
        ahead = both_sides(((0.3, 0.0), (0.3, 20.0), (12.0, 8.0)))
        self.assertGreater(float(reach(rest, ahead, one_sided=True).min()), 15.0, "the prongs' tips stand far ahead")

    def test_the_eye_is_inside_the_hull(self) -> None:
        hull = Mesh.concatenate([p.part.mesh for p in self.PIECES]).translated(-np.array(nt.EYE))
        ways = both_sides([(yaw + 0.3, pitch) for yaw in range(0, 181, 30) for pitch in (-60, -30, 5, 30, 75)])
        self.assertTrue(np.isfinite(reach(hull, ways)).all(), "hull or glass every way")

    def test_the_dash_holds_the_uniform_screens(self) -> None:
        screens = bridge.screens(ORIGIN)
        for name, screen in cockpit_screens(bridge.SPEC, ORIGIN).items():
            np.testing.assert_allclose(screens[name]["center"], screen["center"])


if __name__ == "__main__":
    unittest.main()
