"""A hollow hull's inside taken as solid (``core/far_hollow``): one skin instead of two, and no holes into the dark."""

from __future__ import annotations

import math
import unittest

import numpy as np

from tools.procgen.core import far_hollow, far_mesh


def _tube(sides: int = 48, radius: float = 10.0, length: float = 60.0) -> np.ndarray:
    """The triangles of a tube along z, drawn on its outer side alone and open at both ends."""
    turn = np.linspace(0.0, 2.0 * math.pi, sides + 1)
    ring = np.stack([radius * np.cos(turn), radius * np.sin(turn)], axis=1)
    near = np.concatenate([ring, np.full((sides + 1, 1), -length / 2.0)], axis=1)
    far = near + [0.0, 0.0, length]
    return np.concatenate([np.stack([near[:-1], near[1:], far[1:]], axis=1), np.stack([near[:-1], far[1:], far[:-1]], axis=1)])


class HollowTests(unittest.TestCase):
    def test_a_node_in_a_tube_is_not_in_sight_and_one_in_a_notch_is(self) -> None:
        blocked = np.zeros((21, 21, 61), dtype=bool)
        blocked[5:16, 5:16, 10:51] = True
        blocked[7:14, 7:14, 10:51] = False  # hollow, its ends open
        blocked[13:, 9:12, 28:33] = False  # a wide notch in one wall
        seen = far_hollow.in_sight(blocked)
        self.assertFalse(seen[10, 10, 20])
        self.assertTrue(seen[10, 10, 30])
        self.assertTrue(seen[2, 10, 30])
        self.assertFalse((seen & blocked).any())

    def test_a_hollow_tube_has_no_inner_wall(self) -> None:
        corners = _tube()
        samples = far_mesh.sample(corners, np.zeros((len(corners), 3, 2)), np.zeros(len(corners), dtype=np.int64), 0.5)
        inward = []
        for hollow in (False, True):
            vertices, faces, *_ = far_mesh.skin(corners, samples, 1.0, hollow)
            tri = vertices[faces]
            middle, face = tri.mean(axis=1), np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
            inner = (np.einsum("ij,ij->i", middle[:, :2], face[:, :2]) < 0.0) & (np.abs(middle[:, 2]) < 5.0)  # clear of what shows through the ends
            inward.append(int(inner.sum()))
        self.assertGreater(inward[0], 50)
        self.assertEqual(inward[1], 0)


if __name__ == "__main__":
    unittest.main()
