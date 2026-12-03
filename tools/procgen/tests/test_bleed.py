"""``core/bleed.py`` (M10-T68's bleed-through pass): pieces poking through another part, boxes shaded as balloons, and the fix."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.core import geometry as g
from tools.procgen.core.bleed import buried_pieces, bulbous_parts, smoothed_corners, split_hard_corners

GREY = g.Material("grey", (0.5, 0.5, 0.5))


def _box(size: tuple[float, float, float], at: tuple[float, float, float]) -> g.Mesh:
    return g.box(size, GREY).translated(np.asarray(at, dtype=float))


def _welded(mesh: g.Mesh) -> g.Mesh:
    """The same box with its corners shared between faces, as a builder that welds for its charts makes it."""
    tris = mesh.vertices[mesh.faces]
    vertices, faces = np.unique(np.round(tris.reshape(-1, 3), 6), axis=0, return_inverse=True)
    return g.Mesh(vertices, faces.reshape(-1, 3), mesh.face_material, mesh.materials)


def _corners(size: tuple[float, float, float], at: tuple[float, float, float]) -> np.ndarray:
    """A closed box's triangles: the solid a piece may be buried in."""
    box = _box(size, at)
    return box.vertices[box.faces]


class BuriedTests(unittest.TestCase):
    def test_a_clean_fitting_on_a_plate_is_not_listed(self) -> None:
        plate = _corners((20.0, 2.0, 20.0), (0.0, 0.0, 0.0))  # its top at 1
        fitting = _box((2.0, 2.0, 2.0), (0.0, 1.98, 0.0))  # seated 2 cm into the plate
        self.assertEqual(buried_pieces([("fitting", "fittings", fitting.vertices[fitting.faces])], [("plate", plate)]), [])

    def test_a_box_pushed_through_a_plate_is_listed_with_its_place(self) -> None:
        plate = _corners((20.0, 6.0, 20.0), (0.0, 0.0, 0.0))  # its top at 3
        block = _box((4.0, 6.6, 4.0), (5.0, 0.0, 0.0))  # 0.3 m out of the plate's top and bottom: mostly inside
        found = buried_pieces([("block", "spine", block.vertices[block.faces])], [("plate", plate)])
        self.assertEqual([f.piece for f in found], ["block"])
        self.assertGreater(found[0].amount, 0.6)
        self.assertAlmostEqual(found[0].at[0], 5.0, delta=0.5)

    def test_a_piece_inside_its_own_parts_solid_is_its_own_business(self) -> None:
        plate = _corners((20.0, 6.0, 20.0), (0.0, 0.0, 0.0))
        block = _box((4.0, 6.6, 4.0), (5.0, 0.0, 0.0))
        self.assertEqual(buried_pieces([("block", "plate", block.vertices[block.faces])], [("plate", plate)]), [])


class BulbousTests(unittest.TestCase):
    def test_a_flat_shaded_box_is_clean(self) -> None:
        box = _box((2.0, 2.0, 2.0), (0.0, 0.0, 0.0))
        self.assertFalse(smoothed_corners(box).any())
        self.assertEqual(bulbous_parts([("box", box)]), [])

    def test_a_welded_box_reads_as_a_balloon_and_splitting_fixes_it(self) -> None:
        box = _welded(_box((2.0, 2.0, 2.0), (0.0, 0.0, 0.0)))
        self.assertEqual(int(smoothed_corners(box).sum()), 8, "every corner shaded round")
        self.assertEqual([f.piece for f in bulbous_parts([("box", box)])], ["box"])
        flat = split_hard_corners(box)
        self.assertFalse(smoothed_corners(flat).any())
        self.assertEqual(flat.face_count, box.face_count, "no triangle added")
        np.testing.assert_allclose(flat.vertices[flat.faces], box.vertices[box.faces])

    def test_a_curves_shallow_facets_stay_smooth(self) -> None:
        tube = g.lathe([(-5.0, 0.0), (-5.0, 2.0), (5.0, 2.0), (5.0, 0.0)], 24, GREY, creases=(1, 2))
        side = np.abs(tube.face_normals()[:, 2]) < 0.5
        split = split_hard_corners(tube)
        # The side's 15-degree facets keep their shared, smooth vertices.
        self.assertEqual(len(np.unique(split.faces[side])), len(np.unique(tube.faces[side])))


if __name__ == "__main__":
    unittest.main()
