"""``core/floating.py`` (M10-T68, review 11): the parts of a drawn hull that float, on made-up meshes."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.core import floating
from tools.refview.omega_score import box_triangles


def _box(lo: tuple[float, float, float], hi: tuple[float, float, float]) -> np.ndarray:
    return box_triangles(np.asarray(lo, dtype=float), np.asarray(hi, dtype=float))


class FloatingTests(unittest.TestCase):
    def test_a_part_off_the_rest_floats_and_says_how_far(self) -> None:
        hull = _box((0.0, 0.0, 0.0), (10.0, 10.0, 10.0))
        loose = _box((10.3, 2.0, 2.0), (11.0, 3.0, 3.0))  # 0.3 m off the hull's side
        found = floating.floating(np.concatenate([hull, loose]), 0.05)
        self.assertEqual(len(found), 2, "each is the other's only neighbour")
        self.assertAlmostEqual(found[0][1], 0.3, places=6)

    def test_parts_touching_cutting_in_or_resting_on_a_face_do_not_float(self) -> None:
        plate = _box((-50.0, -50.0, -1.0), (50.0, 50.0, 0.0))  # big faces: a box on its middle touches no corner of it
        resting = _box((-1.0, -1.0, 0.02), (1.0, 1.0, 2.0))
        sunk = _box((10.0, 10.0, -0.5), (12.0, 12.0, 1.5))  # cuts into the plate, no corner near its faces
        near = _box((20.0, 20.0, 0.04), (21.0, 21.0, 1.0))
        self.assertEqual(floating.floating(np.concatenate([plate, resting, sunk, near]), 0.05), [])

    def test_parts_touching_only_each_other_are_a_loose_group(self) -> None:
        hull = np.concatenate([_box((0.0, 0.0, z), (10.0, 10.0, z + 10.0)) for z in (0.0, 10.0, 20.0)])  # one part, the largest
        a = _box((12.0, 0.0, 0.0), (13.0, 1.0, 1.0))  # 2 m off the hull
        b = _box((13.02, 0.0, 0.0), (14.0, 1.0, 1.0))  # 2 cm from a, touching it only
        tris = np.concatenate([hull, a, b])
        self.assertEqual(len(floating.floating(tris, 0.05)), 1, "only the hull touches nothing: a and b touch each other")
        loose = floating.loose_groups(tris, 0.05)
        self.assertEqual(len(loose), 1)
        self.assertAlmostEqual(loose[0][0], 2.0)
        self.assertEqual(loose[0][3], 24, "both boxes")
        self.assertEqual(floating.loose_groups(np.concatenate([hull, _box((10.0, 0.0, 0.0), (11.0, 1.0, 1.0)), b - [2.0, 0.0, 0.0]]), 0.05), [])

    def test_the_nearest_pair_is_a_point_on_each(self) -> None:
        d, a, b = floating.nearest_pair(_box((2.0, 0.0, 0.0), (3.0, 1.0, 1.0)), _box((0.0, 0.0, 0.0), (1.0, 1.0, 1.0)))
        self.assertAlmostEqual(d, 1.0)
        self.assertAlmostEqual(float(a[0]), 2.0)
        self.assertAlmostEqual(float(b[0]), 1.0)



class TouchingTests(unittest.TestCase):
    def test_two_bars_crossing_touch_though_no_corner_is_near(self) -> None:
        across = _box((-10.0, -0.5, -0.5), (10.0, 0.5, 0.5))
        along = _box((-0.5, -0.5, -10.0), (0.5, 0.5, 10.0))
        self.assertTrue(floating.touching(across, along))

    def test_parts_apart_do_not_touch_and_a_near_one_does(self) -> None:
        a = _box((0.0, 0.0, 0.0), (1.0, 1.0, 1.0))
        self.assertFalse(floating.touching(a, _box((1.2, 0.0, 0.0), (2.0, 1.0, 1.0))))
        self.assertTrue(floating.touching(a, _box((1.03, 0.0, 0.0), (2.0, 1.0, 1.0))))


if __name__ == "__main__":
    unittest.main()
