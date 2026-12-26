"""The walls behind the boxes cut out of the Warlock's hull (``parts/ea_warlock_caps.py``), on small solids: a cut hull is closed again,
the walls face into the box, and a hole through the solid stays a hole."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.core import open_skin
from tools.procgen.parts import ea_warlock_caps as caps
from tools.procgen.parts import ea_warlock_strip as strip
from tools.procgen.tests.test_open_skin import box

HULL = box((-20.0, -10.0, -40.0), (20.0, 10.0, 40.0))
NOTCH = ((-5.0, 5.0), (2.0, 11.0), (-8.0, 8.0))  # out of the hull's top, with its floor at y 2


def area(tris: np.ndarray) -> float:
    return 0.5 * float(np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1).sum())


class CapsTest(unittest.TestCase):
    def test_a_box_cut_out_of_a_hull_is_closed_by_its_walls(self) -> None:
        carves = (strip.Carve(NOTCH, "x0 x1 y0 z0 z1", False),)
        cut = strip.carved(HULL, carves)
        self.assertNotEqual(open_skin.open_places(cut), [], "the cut alone is looked into")
        self.assertEqual([str(p) for p in open_skin.open_places(np.concatenate([cut, strip.walls(HULL, carves)]))], [])

    def test_a_wall_faces_into_its_box_and_stands_behind_the_cut(self) -> None:
        for axis, high, at in ((0, False, -5.15), (0, True, 5.15), (1, False, 1.85), (2, False, -8.15), (2, True, 8.15)):
            with self.subTest(axis=axis, high=high):
                wall = caps.wall(HULL, NOTCH, axis, high)
                np.testing.assert_allclose(wall[:, :, axis], at)
                normal = np.cross(wall[:, 1] - wall[:, 0], wall[:, 2] - wall[:, 0])[:, axis]
                self.assertTrue((normal * (-1.0 if high else 1.0) > 0.0).all())

    def test_a_hole_through_the_solid_stays_open_in_the_wall(self) -> None:
        shaft = box((-3.0, -2.0, -40.0), (3.0, 2.0, 40.0), inward=True)
        wall = caps.wall(np.concatenate([HULL, shaft]), ((-30.0, 30.0), (-30.0, 30.0), (0.0, 50.0)), 2, False)
        self.assertAlmostEqual(area(wall), 40.0 * 20.0 - 6.0 * 4.0, places=3)


if __name__ == "__main__":
    unittest.main()
