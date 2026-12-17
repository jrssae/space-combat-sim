"""Per-part section check (M7-T21, docs/agent-workflow.md, "STL fidelity"): the section compare in ``tools/refview/sections.py`` on
small solids."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.core.geometry import Material, Mesh, box
from tools.refview.sections import SectionPlane, section_mask, section_score

GREY = Material("grey", (0.5, 0.5, 0.5))


def _tris(*meshes: Mesh) -> np.ndarray:
    m = Mesh.concatenate(meshes)
    return m.vertices[m.faces]


class SectionToolTests(unittest.TestCase):
    PLANE = SectionPlane("z0", 2, 0.0, (-10.0, 10.0, -10.0, 10.0))

    def test_a_box_fills_its_section(self) -> None:
        mask = section_mask(_tris(box((8.0, 4.0, 2.0), GREY)), self.PLANE, 0.5)
        self.assertEqual(int(mask.sum()), 16 * 8)

    def test_overlapping_parts_fill_as_their_union(self) -> None:
        a, b = box((8.0, 4.0, 2.0), GREY), box((4.0, 8.0, 2.0), GREY)
        mask = section_mask(_tris(a, b), self.PLANE, 0.5)
        self.assertEqual(int(mask.sum()), 16 * 8 + 8 * 16 - 8 * 8, "a cross, not the two boxes' overlap cancelled")

    def test_a_tunnel_stays_open_and_the_outline_fills_it(self) -> None:
        walls = [box((10.0, 2.0, 2.0), GREY, (0.0, 4.0, 0.0)), box((10.0, 2.0, 2.0), GREY, (0.0, -4.0, 0.0)),
                 box((2.0, 6.0, 2.0), GREY, (4.0, 0.0, 0.0)), box((2.0, 6.0, 2.0), GREY, (-4.0, 0.0, 0.0))]
        open_ = section_mask(_tris(*walls), self.PLANE, 0.5)
        self.assertFalse(open_[20, 20], "the middle is empty")
        solid = section_score(_tris(box((10.0, 10.0, 2.0), GREY)), _tris(*walls), self.PLANE)
        self.assertLess(solid.iou, 0.7)
        outline = section_score(_tris(box((10.0, 10.0, 2.0), GREY)), _tris(*walls), SectionPlane("z0", 2, 0.0, self.PLANE.window, outline=True))
        self.assertAlmostEqual(outline.iou, 1.0, places=6)

    def test_iou_of_a_shifted_section(self) -> None:
        a, b = box((8.0, 8.0, 2.0), GREY), box((8.0, 8.0, 2.0), GREY, (2.0, 0.0, 0.0))
        self.assertAlmostEqual(section_score(_tris(a), _tris(a), self.PLANE).iou, 1.0)
        self.assertAlmostEqual(section_score(_tris(a), _tris(b), self.PLANE).iou, 48.0 / 80.0, places=6)

    def test_a_plane_on_a_row_of_corners_still_cuts(self) -> None:
        # Two boxes stacked on the plane: their shared row of corners lies on it, and the cut still finds the upper one.
        upper, lower = box((8.0, 4.0, 2.0), GREY, (0.0, 0.0, 1.0)), box((8.0, 4.0, 2.0), GREY, (0.0, 0.0, -1.0))
        self.assertEqual(int(section_mask(_tris(upper, lower), self.PLANE, 0.5).sum()), 16 * 8)

    def test_a_relief_plane_sees_the_face_from_the_bow(self) -> None:
        # A frame round a hole with a back plate 8 m behind its face: the hole is open until the plate, whatever the winding.
        walls = [box((10.0, 2.0, 4.0), GREY, (0.0, 4.0, 0.0)), box((10.0, 2.0, 4.0), GREY, (0.0, -4.0, 0.0)),
                 box((2.0, 6.0, 4.0), GREY, (4.0, 0.0, 0.0)), box((2.0, 6.0, 4.0), GREY, (-4.0, 0.0, 0.0))]
        plate = box((10.0, 10.0, 1.0), GREY, (0.0, 0.0, 8.5))
        tris = _tris(*walls, plate)
        inverted = tris[:, ::-1]  # the same faces wound the other way
        for t in (tris, inverted):
            front = section_mask(t, SectionPlane("r", 2, 1.0, (-10.0, 10.0, -10.0, 10.0), relief=True), 0.5)
            self.assertEqual(int(front.sum()), 10 * 10 * 4 - 6 * 6 * 4, "the frame, the hole open")
            back = section_mask(t, SectionPlane("r", 2, 8.5, (-10.0, 10.0, -10.0, 10.0), relief=True), 0.5)
            self.assertEqual(int(back.sum()), 20 * 20, "the plate closes it")
        with self.assertRaises(ValueError):
            section_mask(tris, SectionPlane("r", 0, 0.0, (-10.0, 10.0, -10.0, 10.0), relief=True), 0.5)

    def test_an_arm_is_cut_in_its_own_frame(self) -> None:
        # A box standing out along +x (an arm at 0 degrees), turned onto the top (+y), fills the window over the top.
        side = _tris(box((20.0, 6.0, 2.0), GREY, (30.0, 0.0, 0.0)))
        plane = SectionPlane("arm", 2, 0.0, (-10.0, 10.0, 15.0, 45.0), turn_deg=90.0)
        self.assertEqual(int(section_mask(side, plane, 0.5).sum()), 12 * 40)


if __name__ == "__main__":
    unittest.main()
