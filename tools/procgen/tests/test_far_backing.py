"""A back for one-sided shells before a far mesh is cut (``core/far_backing.py``), on a tube drawn on its outer side alone."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.core import far_mesh as fm
from tools.procgen.core.far_backing import PLATE_CELLS, with_backs

CELL = 1.0
RADIUS, LENGTH, SIDES = 20.0, 80.0, 48


def _tube(radius: float, outward: bool = True) -> np.ndarray:
    """The side of a tube open at both ends, its faces looking out (or in): corners, (n, 3, 3)."""
    turn = np.linspace(0.0, 2.0 * np.pi, SIDES + 1)
    ring = np.stack([radius * np.cos(turn), radius * np.sin(turn)], axis=1)
    near, far = (np.column_stack([ring, np.full(len(ring), z)]) for z in (-LENGTH / 2, LENGTH / 2))
    quads = np.concatenate([np.stack([near[:-1], near[1:], far[1:]], axis=1), np.stack([near[:-1], far[1:], far[:-1]], axis=1)])
    return quads if outward else quads[:, ::-1]


def _samples(corners: np.ndarray) -> fm.Samples:
    return fm.sample(corners, np.zeros((len(corners), 3, 2)), np.zeros(len(corners), dtype=np.int64), CELL / fm.SAMPLES_PER_CELL, True)


def _holes(vertices: np.ndarray, faces: np.ndarray) -> int:
    """How many holes run through a closed skin (its genus), its loose pieces together."""
    edges = len(np.unique(np.sort(np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]]), axis=1), axis=0))
    used = np.unique(faces)
    pieces = len(np.unique(fm.components(faces, len(vertices))[used]))
    return pieces - (len(used) - edges + len(faces)) // 2


class FarBackingTests(unittest.TestCase):
    def test_a_one_sided_tube_is_cut_as_one_whole_plate(self) -> None:
        corners = _tube(RADIUS)
        samples = with_backs(corners, _samples(corners), CELL)
        vertices, faces, *_ = fm.skin(corners, samples, CELL)
        self.assertEqual(_holes(vertices, faces), 1, "the tube's own bore and no other hole")

    def test_the_backs_shape_the_skin_and_have_no_paint(self) -> None:
        corners = _tube(RADIUS)
        plain = _samples(corners)
        samples = with_backs(corners, plain, CELL)
        backs = samples.surface == fm.NO_SURFACE
        self.assertGreater(int(backs.sum()), 0.9 * len(plain.position))
        np.testing.assert_array_equal(samples.position[:len(plain.position)], plain.position)
        reach = np.linalg.norm(samples.position[backs][:, :2], axis=1)
        self.assertLess(float(np.abs(reach - (RADIUS - PLATE_CELLS * CELL)).max()), 0.1, "inside the tube")
        self.assertEqual(len(samples.area), len(samples.position))

    def test_no_back_before_another_sheet_close_behind(self) -> None:
        inner = _tube(RADIUS - 1.2, outward=False)  # the inner side drawn too: a back would hide it
        corners = np.concatenate([_tube(RADIUS), inner])
        plain = _samples(corners)
        backs = len(with_backs(corners, plain, CELL).position) - len(plain.position)
        self.assertLess(backs, 0.05 * len(plain.position))


if __name__ == "__main__":
    unittest.main()
