"""The check that no lamp or panel may z-fight (``coplanar_checks``): it finds two faces in one plane, facing the same way, one over
the other, and nothing else."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.core.geometry import Material, Mesh, box
from tools.procgen.tests.coplanar_checks import coplanar_overlaps, mesh_triangles

GREY = Material("grey", (0.5, 0.5, 0.5))


def boxes(*spans: tuple[tuple[float, float, float], tuple[float, float, float]]) -> np.ndarray:
    return mesh_triangles(Mesh.concatenate([box(np.subtract(hi, lo), GREY, 0.5 * np.add(lo, hi)) for lo, hi in spans]))


class CheckerTests(unittest.TestCase):
    PANEL = ((19.0, -18.5, -3.0), (19.8, -2.0, 3.0))

    def test_a_lamp_flush_in_its_panel_is_found(self) -> None:
        found = coplanar_overlaps(boxes(self.PANEL, ((19.0, -12.0, -0.8), (19.8, -10.0, 0.8))))
        self.assertEqual(len(found), 8, "both shared faces, two triangles on two each")
        self.assertAlmostEqual(sum(o.area for o in found), 2 * 2.0 * 1.6, places=6)

    def test_a_lamp_proud_of_its_panel_is_clear(self) -> None:
        self.assertEqual(coplanar_overlaps(boxes(self.PANEL, ((18.7, -12.0, -0.8), (19.7, -10.0, 0.8)))), [])

    def test_faces_a_hair_apart_still_count(self) -> None:
        self.assertTrue(coplanar_overlaps(boxes(self.PANEL, ((18.99, -12.0, -0.8), (19.7, -10.0, 0.8)))))

    def test_boxes_side_by_side_or_back_to_back_are_clear(self) -> None:
        self.assertEqual(coplanar_overlaps(boxes(((0, 0, 0), (1, 1, 1)), ((1, 0, 0), (2, 1, 1)))), [], "touching, not overlapping")
        self.assertEqual(coplanar_overlaps(boxes(((0, 0, 0), (1, 1, 1)), ((0, 1, 0), (1, 2, 1)))), [], "stacked: the faces meet back to back")

    def test_a_box_set_on_another_s_edge_is_found(self) -> None:
        found = coplanar_overlaps(boxes(((0, 0, 0), (4, 1, 2)), ((0, 0.5, 0), (1, 3, 2))))
        self.assertTrue(found)
        self.assertTrue(all(abs(o.normal[1]) < 0.5 for o in found), "their shared side faces, not the tops")


if __name__ == "__main__":
    unittest.main()
