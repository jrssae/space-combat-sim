"""The Bokmai's bridge: the band of windows laid on the bow's upper leading edge, and the room behind it, which looks out through that band,
wears its baked light and keeps the uniform screens in place."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.assets import brakiri_bokmai as bokmai
from tools.procgen.core.geometry import Mesh
from tools.procgen.parts import brakiri as bp
from tools.procgen.parts import brakiri_bokmai_cockpit as bridge
from tools.procgen.parts import brakiri_bokmai_windows as windows
from tools.procgen.parts.cockpit import cockpit_screens
from tools.procgen.styles.brakiri import BRAKIRI
from tools.procgen.tests.cabin_checks import CabinChecks, both_sides, reach

ORIGIN = np.zeros(3)
SKIN_GAP_M = 0.005  # the glass stands at least this far proud of the bow


class BridgeTests(CabinChecks, unittest.TestCase):
    OPEN = ((0.3, 0.0), (0.3, -8.0), (12.0, 8.0), (22.0, 0.0), (0.3, 22.0), (45.0, 5.0), (75.0, 5.0), (86.0, 0.0))
    CLOSED = ((0.3, -30.0), (30.5, 5.0), (105.0, 0.0), (130.0, 0.0), (180.0, 0.0), (0.3, 85.0), (0.3, 40.0), (40.0, -50.0))
    PREFIX, GLOWS = "bk_cockpit_", bridge.GLOWING

    @classmethod
    def setUpClass(cls) -> None:
        cls.PIECES = bokmai.hull_pieces()
        cls.SKIN = windows.bow_skin(cls.PIECES)
        cls.INSIDE = bridge.interior(ORIGIN, cls.SKIN, bridge.style())
        cls.BAND = next(p for p in cls.PIECES if p.name == "bridge_windows").part.mesh

    def test_the_panes_outside_are_the_openings_inside(self) -> None:
        names = np.array([m.name for m in self.BAND.materials])[self.BAND.face_material]
        band = self.BAND.translated(-np.array(bp.EYE))
        glass, frame = band.face_subset(names == "bk_canopy"), band.face_subset(names != "bk_canopy")
        ways = both_sides([way for way in self.OPEN if way[0] > 1.0])
        self.assertTrue(np.isfinite(reach(glass, ways)).all(), "every look out goes through the glass")
        self.assertFalse(np.isfinite(reach(frame, ways)).any(), "and none through its frame")
        for post in windows.POSTS_DEG:
            at = both_sides([(post, 0.0)])
            self.assertTrue(np.isfinite(reach(frame, at)).all(), f"a post outside at {post} degrees")
            self.assertTrue(np.isfinite(reach(self.INSIDE, at)).all(), f"and one inside at {post} degrees")

    def test_the_band_lies_on_the_bow(self) -> None:
        place = windows.on_skin(self.SKIN)
        for vertex in self.BAND.vertices[:: len(self.BAND.vertices) // 200]:
            level = np.array([abs(vertex[0]), 0.0, vertex[2] - bp.EYE[2]])
            way = level / np.linalg.norm(level)
            skin = windows._hit(self.SKIN, np.array([0.0, vertex[1], bp.EYE[2]]), way)
            self.assertLess(abs(float(np.linalg.norm(level)) - skin), windows.FRAME_OUT_M + 0.03, vertex)
        self.assertTrue(callable(place))
        cells = windows.grid()
        for i, j in np.argwhere(cells.glass)[::7]:
            middle = place(0.5 * (cells.turns[i] + cells.turns[i + 1]), 0.5 * (cells.rows[j] + cells.rows[j + 1]), 0.0)
            corners = [place(cells.turns[a], cells.rows[b], windows.GLASS_OUT_M) for a in (i, i + 1) for b in (j, j + 1)]
            centre = np.array([0.0, middle[1], bp.EYE[2]])
            self.assertGreater(float(np.linalg.norm(np.mean(corners, axis=0) - centre) - np.linalg.norm(middle - centre)), SKIN_GAP_M, "no hull through the glass")

    def test_only_what_stands_round_the_bridge_is_left_out_of_the_cockpit_view(self) -> None:
        for p in self.PIECES:
            clear = {"canopy" in m.name for m in p.part.mesh.materials}
            self.assertEqual(clear, {p.name in (*bokmai.IN_BRIDGE, "bridge_windows")}, p.name)

    def test_the_hull_leaves_the_windows_open(self) -> None:
        rest = Mesh.concatenate([p.part.mesh for p in self.PIECES if p.name not in (*bokmai.IN_BRIDGE, "bridge_windows")]).translated(-np.array(bp.EYE))
        self.assertGreater(float(reach(rest, both_sides(((0.3, 0.0), (0.3, 15.0), (12.0, 8.0), (45.0, 5.0)))).min()), 15.0)

    def test_the_dash_holds_the_uniform_screens(self) -> None:
        screens = bridge.screens(ORIGIN)
        for name, screen in cockpit_screens(bridge.SPEC, ORIGIN).items():
            np.testing.assert_allclose(screens[name]["center"], screen["center"])


if __name__ == "__main__":
    unittest.main()
