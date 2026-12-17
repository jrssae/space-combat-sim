"""``core/stl_clean`` (M10-T148): a print model's faults counted, the faces a renderer must not draw dropped, and the dense
shells thinned to a budget while the small ones stay whole. Built on boxes and a sphere, so no reference file is needed."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.core import stl_clean

BOX_FACES = ((0, 2, 1), (0, 3, 2), (4, 5, 6), (4, 6, 7), (0, 1, 5), (0, 5, 4), (1, 2, 6), (1, 6, 5), (2, 3, 7), (2, 7, 6), (3, 0, 4), (3, 4, 7))


def box(lo: tuple[float, float, float], hi: tuple[float, float, float]) -> np.ndarray:
    """A closed box, faces outward."""
    (x0, y0, z0), (x1, y1, z1) = lo, hi
    v = np.array([(x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0), (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], dtype=float)
    return v[np.array(BOX_FACES)]


def sphere(centre: tuple[float, float, float], radius: float, rings: int = 24, sides: int = 48) -> np.ndarray:
    """A closed UV sphere, faces outward."""
    out = []
    for i in range(rings):
        t0, t1 = np.pi * i / rings, np.pi * (i + 1) / rings
        for j in range(sides):
            p0, p1 = 2.0 * np.pi * j / sides, 2.0 * np.pi * (j + 1) / sides

            def at(t: float, p: float) -> np.ndarray:
                return np.asarray(centre) + radius * np.array([np.sin(t) * np.cos(p), np.sin(t) * np.sin(p), np.cos(t)])

            a, b, c, d = at(t0, p0), at(t1, p0), at(t1, p1), at(t0, p1)
            if i > 0:
                out.append((a, b, d))
            if i < rings - 1:
                out.append((b, c, d))
    return np.array(out)


class InspectTest(unittest.TestCase):
    def test_a_closed_box_has_no_faults(self) -> None:
        r = stl_clean.inspect(box((0, 0, 0), (1, 2, 3)))
        self.assertEqual((r.triangles, r.shells, r.closed_shells, r.open_edges, r.crowded_edges, r.flat_faces, r.repeated_faces), (12, 1, 1, 0, 0, 0, 0))

    def test_faults_are_counted(self) -> None:
        a = box((0, 0, 0), (1, 1, 1))
        b = box((3, 0, 0), (4, 1, 1))[1:]  # open: one face missing
        flat = np.array([[[9, 9, 9], [9, 9, 9], [10, 9, 9]]], dtype=float)
        r = stl_clean.inspect(np.concatenate([a, a[:1], b, flat]))
        self.assertEqual(r.shells, 3)
        self.assertEqual(r.closed_shells, 0, "the repeated face crowds the first box's edges; the second box is open")
        self.assertEqual(r.repeated_faces, 1)
        self.assertEqual(r.flat_faces, 1)
        self.assertGreater(r.open_edges, 0)
        self.assertGreater(r.crowded_edges, 0, "the repeated face makes three faces on its edges")


class CleanedTest(unittest.TestCase):
    def test_a_clean_soup_is_kept_whole(self) -> None:
        a = box((0, 0, 0), (1, 1, 1))
        np.testing.assert_array_equal(stl_clean.cleaned(a), a)

    def test_flat_repeated_and_back_to_back_faces_go(self) -> None:
        a = box((0, 0, 0), (1, 1, 1))
        flat = np.array([[[0, 0, 0], [0, 0, 0], [1, 0, 0]]], dtype=float)
        wall = np.array([[[5, 5, 5], [6, 5, 5], [5, 6, 5]]], dtype=float)
        back = wall[:, ::-1]
        turned = a[:1][:, [1, 2, 0]]  # the same face from another corner: still the same face
        out = stl_clean.cleaned(np.concatenate([a, flat, a[:1], turned, wall, back]))
        self.assertEqual(len(out), 12, "the box stays, once; the flat face and the wall with its back go")
        self.assertEqual(stl_clean.inspect(out).closed_shells, 1)


class ThinnedTest(unittest.TestCase):
    def test_dense_shells_are_thinned_and_small_ones_kept(self) -> None:
        ball = sphere((0, 0, 0), 5.0)
        small = box((10, 0, 0), (11, 1, 1))
        soup = np.concatenate([ball, small])
        out = stl_clean.thinned(soup, len(ball) // 2 + len(small))
        self.assertLessEqual(len(out), len(ball) // 2 + len(small) + 2)
        kept = [t for t in out if t[:, 0].min() >= 10.0 - 1e-9]
        self.assertEqual(len(kept), 12, "the box keeps its twelve faces")
        r = stl_clean.inspect(out)
        self.assertEqual((r.shells, r.closed_shells, r.open_edges), (2, 2, 0), "a thinned closed shell stays closed")
        radii = np.linalg.norm(out[out[:, :, 0].max(axis=1) < 6.0].reshape(-1, 3), axis=1)
        self.assertLess(float(np.abs(radii - 5.0).max()), 0.5, "the sphere keeps its shape")

    def test_under_budget_nothing_changes(self) -> None:
        soup = np.concatenate([sphere((0, 0, 0), 1.0, 6, 8), box((3, 0, 0), (4, 1, 1))])
        np.testing.assert_array_equal(stl_clean.thinned(soup, len(soup)), soup)


if __name__ == "__main__":
    unittest.main()
