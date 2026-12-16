"""The reference Babylon 5's main docking bay inner doors: where they stand in the model's tunnel, the bay behind them, and the
leaves closing the opening shut and clearing it open (``parts/station_ref_docking``)."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.parts import station_ref_collision as rc
from tools.procgen.parts import station_ref_docking as dock
from tools.procgen.parts import station_ref_points as rp
from tools.procgen.parts.station_hardpoints import Frames

HERE = Frames(np.zeros(3), np.zeros(3))


def _inside_opening(x: float, y: float) -> bool:
    """Whether a point (long side, short side) lies in the mouth's clear outline: the band across the core."""
    (band_x, band_y), (core_x, core_y) = rc.TUNNEL_BAND, rc.TUNNEL_CORE
    return (abs(x) <= band_x and abs(y) <= band_y) or (abs(x) <= core_x and abs(y) <= core_y)


def _seam(x: float) -> float:
    line = dock.seam_line()
    return float(np.interp(x, [p[0] for p in line], [p[1] for p in line]))


class StationRefDockingTest(unittest.TestCase):
    def test_the_doors_stand_in_the_frame_after_as_many_as_the_show_counts(self) -> None:
        frames = dock.MOUTH_FRAME_Z + dock.FRAME_PITCH_M * np.arange(1, 20)
        ahead = frames[frames < dock.DOORS_Z - 1.0]
        self.assertEqual(len(ahead), dock.SHOW_FRAMES)
        self.assertIn(dock.DOORS_Z, frames, "in a frame's middle")
        self.assertGreater(dock.DOORS_Z, rc.TUNNEL_MOUTH_Z)

    def test_the_bay_behind_the_doors_holds_the_longest_hull_with_room_at_both_ends(self) -> None:
        bay = rp.main_docking_bay(HERE)
        mouth, plane, end = (bay[f"main_docking_bay_{k}"][2] for k in ("mouth", "doors", "airlock"))
        self.assertAlmostEqual(plane, dock.DOORS_Z, places=3)
        self.assertGreaterEqual(end - plane, dock.MIN_BAY_M)
        self.assertGreaterEqual(dock.MIN_BAY_M, 131.0 + 2.0 * 10.0)
        self.assertLess(end, rc.TUNNEL_DOORS_Z, "short of the back wall")
        self.assertEqual(bay["main_docking_bay_doors_open_m"], round(dock.OPEN_M, 3))
        self.assertGreater(plane - mouth, 0.0)

    def test_the_shut_leaves_close_the_opening_and_their_edges_lie_in_the_frame(self) -> None:
        self.assertGreater(dock.LEAF_HALF_X, dock.FRAME_HALF[0])
        self.assertGreater(dock.LEAF_FAR, dock.FRAME_HALF[1])
        for x in np.linspace(-dock.LEAF_HALF_X, dock.LEAF_HALF_X, 297):
            seam = _seam(float(x))
            self.assertLessEqual(abs(seam), 0.5 * dock.TOOTH_DEPTH + 1e-9)
            for y in np.linspace(-dock.LEAF_FAR, dock.LEAF_FAR, 93):
                if _inside_opening(float(x), float(y)):
                    self.assertTrue(seam <= y <= dock.LEAF_FAR or -dock.LEAF_FAR <= y <= seam, (x, y))

    def test_open_leaves_clear_the_opening_with_their_teeth(self) -> None:
        amp = 0.5 * dock.TOOTH_DEPTH
        self.assertGreater(dock.OPEN_M - amp, max(rc.TUNNEL_CORE[1], dock.FRAME_HALF[1]))
        for upper in (True, False):
            lo, hi = dock.leaf(upper).bounds()
            self.assertAlmostEqual(float(hi[0]), dock.LEAF_HALF_X, places=6)
            self.assertAlmostEqual(float(lo[0]), -dock.LEAF_HALF_X, places=6)
            if upper:
                self.assertAlmostEqual(float(lo[1]), -amp, places=6)
                self.assertAlmostEqual(float(hi[1]), dock.LEAF_FAR, places=6)
            else:
                self.assertAlmostEqual(float(hi[1]), amp, places=6)
                self.assertAlmostEqual(float(lo[1]), -dock.LEAF_FAR, places=6)

    def test_the_leaves_lie_across_the_turned_tunnel_on_the_doors_plane(self) -> None:
        long, short = rc.tunnel_axes()
        turn = dock.turn()
        self.assertTrue(np.allclose(turn[:, 0], long) and np.allclose(turn[:, 1], short))
        self.assertAlmostEqual(float(np.linalg.det(turn)), 1.0, places=9)
        shift = np.array([0.0, 0.0, 1000.0])
        groups = dock.groups("aperture", shift)
        self.assertEqual([g.kind for g in groups], ["airlock_leaf_upper", "airlock_leaf_lower"])
        for g in groups:
            (t,) = g.transforms
            self.assertTrue(np.allclose(t[:, 3] + shift, [0.0, 0.0, dock.DOORS_Z]))
        self.assertEqual([k.name for k in dock.kinds()], ["airlock_leaf_upper", "airlock_leaf_lower"])


if __name__ == "__main__":
    unittest.main()
