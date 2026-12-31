"""Which faces of a far mesh go on the drive's surface (``core/far_drive.py``)."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.core import far_drive

PX = 8


class DriveFacesTests(unittest.TestCase):
    def setUp(self) -> None:
        # Four faces with no corner in common, on an atlas of 8 by 8 texels: two that own texels, and two smaller than one.
        self.faces = np.arange(12).reshape(4, 3)
        big = np.array([[0.0, 0.0], [2.0, 0.0], [0.0, 2.0]])
        sliver = np.array([[0.1, 0.1], [0.4, 0.1], [0.1, 0.4]])
        self.uv01 = np.array([big, big + 4.0, sliver + 1.0, sliver + (5.0, 4.0)]) / PX
        self.texels = np.array([0, 1, 8, 9, 36, 37, 44, 45])  # 2 by 2 texels of face 0 at the corner, 2 by 2 of face 1 at (4, 4)
        self.owner = np.array([0, 0, 0, 0, 1, 1, 1, 1])

    def _on_drive(self, lit: list[int], faces: np.ndarray | None = None) -> list[bool]:
        light = np.isin(self.texels, lit)[:, None] * np.array([0.5, 0.3, 0.4])
        return far_drive.drive_faces(self.faces if faces is None else faces, self.uv01, self.texels, self.owner, light, PX).tolist()

    def test_a_face_too_small_for_a_texel_goes_with_the_lit_one_it_shows(self) -> None:
        self.assertEqual(self._on_drive([9]), [True, False, True, False])
        self.assertEqual(self._on_drive([37]), [False, True, False, True])

    def test_a_dark_neighbour_texel_leaves_it_on_the_hull(self) -> None:
        self.assertEqual(self._on_drive([]), [False] * 4)
        self.assertEqual(self._on_drive([0]), [True, False, False, False])

    def test_the_faces_round_a_lit_one_go_with_it(self) -> None:
        faces = self.faces.copy()
        faces[3, 0] = faces[0, 0]
        self.assertEqual(self._on_drive([0], faces), [True, False, False, True])


if __name__ == "__main__":
    unittest.main()
