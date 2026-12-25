"""M7-T19: a section cut and its skirts on a small mesh."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.core.geometry import Material, Mesh, box
from tools.procgen.core.sections import SKIRT_INSET_M, SectionCorners, cut_corners, cuts_from_planes, outline, skirts, solid_of, within


def _corners(mesh: Mesh) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    return (mesh.vertices[mesh.faces], mesh.vertex_normals()[mesh.faces], mesh.face_uv / 10.0,
            np.zeros(mesh.face_count, dtype=bool))


def _area(p: np.ndarray) -> float:
    return float(0.5 * np.linalg.norm(np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]), axis=1).sum())


class CutTests(unittest.TestCase):
    """The cut on a small mesh."""

    def setUp(self) -> None:
        self.mesh = box((4.0, 3.0, 10.0), Material("m", (0.5, 0.5, 0.5)))
        self.cuts = cuts_from_planes(("a", "b", "c"), (-2.0, 1.5))

    def test_the_sections_tile_the_mesh_exactly(self) -> None:
        p, n, u, g = _corners(self.mesh)
        parts = cut_corners(p, n, u, g, self.cuts)
        self.assertAlmostEqual(sum(_area(s.positions) for s in parts), _area(p), places=9)
        for cut, part in zip(self.cuts, parts, strict=True):
            z = part.positions[:, :, 2]
            self.assertGreaterEqual(float(z.min()), max(cut.z0, -5.0) - 1e-9, cut.name)
            self.assertLessEqual(float(z.max()), min(cut.z1, 5.0) + 1e-9, cut.name)

    def test_a_cut_puts_the_same_points_on_both_sides(self) -> None:
        p, n, u, g = _corners(self.mesh)
        a, b, _ = cut_corners(p, n, u, g, self.cuts)

        def on(part: SectionCorners) -> np.ndarray:
            pts = part.positions.reshape(-1, 3)
            return np.unique(np.round(pts[np.abs(pts[:, 2] + 2.0) < 1e-9], 9), axis=0)

        np.testing.assert_array_equal(on(a), on(b))

    def test_uvs_and_normals_are_interpolated_along_the_cut_edges(self) -> None:
        # One slanted triangle whose UV is its x and y over ten and whose normals vary: every clipped corner keeps both maps.
        p = np.array([[[0.0, 0.0, -5.0], [6.0, 1.0, 4.0], [1.0, 7.0, 0.5]]])
        n = np.array([[[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]]])
        u = p[:, :, :2] / 10.0
        parts = cut_corners(p, n, u, np.zeros(1, dtype=bool), self.cuts)
        self.assertAlmostEqual(sum(_area(s.positions) for s in parts), _area(p), places=9)
        for part in parts:
            np.testing.assert_allclose(part.uvs, part.positions[:, :, :2] / 10.0, atol=1e-12)
            np.testing.assert_allclose(np.linalg.norm(part.normals, axis=2), 1.0, atol=1e-12)

    def test_skirts_hang_inward_in_the_cut_plane_and_face_out_of_their_section(self) -> None:
        p, n, u, g = _corners(self.mesh)
        a, b, _ = cut_corners(p, n, u, g, self.cuts)
        wall = skirts(a, [(-2.0, 1.0)], depth=0.5)
        self.assertGreater(len(wall.positions), 0)
        np.testing.assert_allclose(wall.positions[:, :, 2], -2.0 - SKIRT_INSET_M, atol=1e-9)  # a hair inside the fore section
        normals = np.cross(wall.positions[:, 1] - wall.positions[:, 0], wall.positions[:, 2] - wall.positions[:, 0])
        self.assertTrue(np.all(normals[:, 2] > 0.0), "the fore section's wall at its aft cut faces aft")
        inside = np.all((np.abs(wall.positions[:, :, 0]) <= 2.0 + 1e-9) & (np.abs(wall.positions[:, :, 1]) <= 1.5 + 1e-9))
        self.assertTrue(inside, "inside the hull")
        back = skirts(b, [(-2.0, -1.0)], depth=0.5)
        normals = np.cross(back.positions[:, 1] - back.positions[:, 0], back.positions[:, 2] - back.positions[:, 0])
        self.assertTrue(np.all(normals[:, 2] < 0.0), "the aft section's wall at its fore cut faces forward")

    def test_no_skirt_reaches_into_an_open_volume(self) -> None:
        """M10-T68: a bay's hall crossing a cut keeps the skirts out, or they stand across it in plain view."""
        p, n, u, g = _corners(self.mesh)
        a, _, _ = cut_corners(p, n, u, g, self.cuts)
        every = skirts(a, [(-2.0, 1.0)], depth=0.5)
        kept = skirts(a, [(-2.0, 1.0)], depth=0.5, open_volume=lambda q: q[:, 0] > 1.7)
        self.assertLess(len(kept.positions), len(every.positions))
        self.assertGreater(len(kept.positions), 0, "the walls clear of the hall stay")
        self.assertTrue(np.all(kept.positions[:, :, 0] <= 1.7), "none reaches past x 1.7")

    def test_a_wall_held_inside_stops_at_the_far_side_of_a_thin_bar(self) -> None:
        p, n, u, g = _corners(self.mesh)
        a, _, _ = cut_corners(p, n, u, g, self.cuts)
        free, held = skirts(a, [(-2.0, 1.0)]).positions, skirts(a, [(-2.0, 1.0)], solid=solid_of(p)).positions
        self.assertGreater(np.abs(free[:, :, 0]).max(), 3.0, "6 m deep walls pass through a bar 4 m wide")
        self.assertGreater(_area(held), 0.25 * 4.0 * 3.0, "the joint keeps walls behind it")
        self.assertTrue(np.all(np.abs(held[:, :, :2]) <= np.array([2.0, 1.5]) + 1e-9), "and none leaves the bar")

    def test_a_wall_with_room_for_it_is_the_same_held_or_not(self) -> None:
        big = _corners(box((40.0, 40.0, 10.0), Material("m", (0.5, 0.5, 0.5))))
        a, _, _ = cut_corners(*big, self.cuts)
        np.testing.assert_array_equal(skirts(a, [(-2.0, 1.0)]).positions, skirts(a, [(-2.0, 1.0)], solid=solid_of(big[0])).positions)

    def test_what_a_plane_cuts_is_inside_every_solid_it_crosses(self) -> None:
        tris = np.concatenate([_corners(self.mesh)[0], _corners(self.mesh)[0] + [3.0, 0.0, 0.0]])  # two bars, one partly in the other
        points = np.array([[0.0, 0.0], [1.9, 0.0], [4.9, 1.4], [5.1, 0.0], [0.0, 1.6]])
        np.testing.assert_array_equal(within(outline(tris, 0.5), points), [True, True, True, False, False])

    def test_planes_must_ascend_and_names_be_one_more(self) -> None:
        with self.assertRaises(ValueError):
            cuts_from_planes(("a", "b"), (1.0, 0.0))
        with self.assertRaises(ValueError):
            cuts_from_planes(("a", "b", "c"), (2.0, 1.0))



if __name__ == "__main__":
    unittest.main()
