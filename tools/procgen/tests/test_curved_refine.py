"""``core/curved_refine.py``: a light model's long facets rounded, with every corner it has kept and the mesh still closed."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.core.curved_refine import refined, turned


def _edges(tris: np.ndarray) -> dict:
    """How often each directed edge runs through the triangles."""
    out: dict = {}
    for tri in np.round(tris, 5).tolist():
        for k in range(3):
            key = (tuple(tri[k]), tuple(tri[(k + 1) % 3]))
            out[key] = out.get(key, 0) + 1
    return out


class RefinedHulls(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        corners = 10.0 * np.array([(1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)], dtype=float)
        faces = [(0, 2, 4), (2, 1, 4), (1, 3, 4), (3, 0, 4), (2, 0, 5), (1, 2, 5), (3, 1, 5), (0, 3, 5)]
        cls.coarse = corners[np.array(faces)]

    def test_it_keeps_every_corner_rounds_the_facets_and_stays_closed(self) -> None:
        out = np.asarray(refined(self.coarse, 0.1, 12.0, crease_deg=180.0).corners()[0])
        self.assertGreater(len(out), 4 * len(self.coarse))
        points = np.unique(np.round(out.reshape(-1, 3), 5), axis=0)
        for corner in self.coarse.reshape(-1, 3):
            self.assertLess(float(np.abs(points - corner).sum(axis=1).min()), 1e-4)
        reach = np.sqrt((out.mean(axis=1) ** 2).sum(axis=1))
        self.assertGreater(float(reach.min()), 7.5, "a flat facet's middle lies at 5.8")
        edges = _edges(out)
        self.assertTrue(all(edges.get((b, a)) == n for (a, b), n in edges.items()))

    def test_sharp_edges_stay_flat(self) -> None:
        out = np.asarray(refined(self.coarse, 0.1, 12.0, crease_deg=30.0).corners()[0])
        self.assertEqual(len(out), len(self.coarse))

    def test_a_finer_place_gets_more_faces_and_the_rest_stays(self) -> None:
        plain = np.asarray(refined(self.coarse, 1.0, 40.0, crease_deg=180.0).corners()[0])
        finer = np.asarray(refined(self.coarse, 1.0, 40.0, crease_deg=180.0, finer=(lambda p: p[:, 2] > 3.0, 0.1, 10.0)).corners()[0])
        high, low = (np.array([(t.mean(axis=1)[:, 2] * way > 4.0).sum() for t in (plain, finer)]) for way in (1.0, -1.0))
        self.assertGreater(high[1], high[0])
        self.assertEqual(low[1], low[0])


class TurnedParts(unittest.TestCase):
    def test_a_turned_tube_gets_more_sides_and_stays_closed(self) -> None:
        turn = np.radians(np.arange(0.0, 360.0, 30.0))
        ring = np.column_stack([2.0 * np.cos(turn) + 5.0, 2.0 * np.sin(turn) + 1.0])
        tris = []
        for k in range(12):
            (a, b), (c, d) = ring[k], ring[(k + 1) % 12]
            tris += [[(a, b, 0.0), (c, d, 0.0), (c, d, 9.0)], [(a, b, 0.0), (c, d, 9.0), (a, b, 9.0)],
                     [(5.0, 1.0, 0.0), (c, d, 0.0), (a, b, 0.0)], [(5.0, 1.0, 9.0), (a, b, 9.0), (c, d, 9.0)]]  # fmt: skip
        out = turned(np.array(tris), (5.0, 1.0), 16.0)
        rim = np.unique(np.round(out.reshape(-1, 3)[np.abs(out.reshape(-1, 3)[:, 2]) < 1e-9][:, :2], 6), axis=0)
        reach = np.hypot(rim[:, 0] - 5.0, rim[:, 1] - 1.0)
        self.assertEqual(int((reach > 1.0).sum()), 24)
        np.testing.assert_allclose(reach[reach > 1.0], 2.0, atol=1e-5)
        edges = _edges(out)
        self.assertTrue(all(edges.get((b, a)) == n for (a, b), n in edges.items()))


if __name__ == "__main__":
    unittest.main()
