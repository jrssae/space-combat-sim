"""A hull's marks painted into a far level's maps (``core/far_marks.py``)."""

from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.core import far_marks
from tools.procgen.core.color import srgb_to_linear
from tools.procgen.core.image import write_png

TEXEL_M = 1.0
SIDE = {"normal": [1.0, 0.0, 0.0], "up": [0.0, 1.0, 0.0], "position": [10.0, 0.0, 0.0]}  # on a flank at x = 10: the bow (-z) is to its right
BOARD = {**SIDE, "text": "name", "height_m": 4.0, "colour": [0.0, 0.0, 0.0], "placard": {"colour": [0.6, 0.6, 0.6], "margin": 0.5}}
LETTERS = {"widths": [0.5, 0.7], "tracking": 0.1}
HULL, POOL = 0.05, 0.3


class FarMarksTests(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)
        y, z = np.meshgrid(np.arange(-15.0, 16.0), np.arange(-30.0, 31.0), indexing="ij")
        self.points = np.stack([np.full(y.size, 10.0), y.ravel(), z.ravel()], axis=1)
        self.normals = np.tile((1.0, 0.0, 0.0), (len(self.points), 1))

    def paint(self, *marks: dict, points: np.ndarray | None = None, normals: np.ndarray | None = None) -> dict[str, np.ndarray]:
        points = self.points if points is None else points
        baked = {"albedo": np.full((len(points), 3), HULL), "orm": np.full((len(points), 3), 0.4), "emissive": np.full((len(points), 3), POOL)}
        return far_marks.paint(baked, points, self.normals if normals is None else normals, TEXEL_M, 2.0, marks, LETTERS, self.dir)

    def test_a_name_is_its_board(self) -> None:
        out = self.paint(BOARD)
        on = out["albedo"][:, 0] > 0.1
        self.assertAlmostEqual(float(out["albedo"][on].max()), 0.8 * float(srgb_to_linear(np.array(0.6))), msg="darkened by its letters' share")
        self.assertEqual(float(np.abs(self.points[on][:, 1]).max()), 4.0, "the letters' height and the margins: 8 m")
        self.assertEqual(float(np.abs(self.points[on][:, 2]).max()), 13.0, "eight letters, their gaps and the margins: 26 m")
        self.assertTrue((out["emissive"][(np.abs(self.points) < (99.0, 3.0, 12.0)).all(axis=1)] == 0.0).all(), "it covers the hull's glow")
        self.assertTrue((out["albedo"][~(np.abs(self.points) < (99.0, 6.0, 15.0)).all(axis=1)] == HULL).all(), "and leaves the rest")

    def test_a_picture_lies_the_right_way_round(self) -> None:
        picture = np.zeros((20, 40, 4), dtype=np.uint8)
        picture[:10, 20:] = (255, 0, 0, 255)  # its top right quarter
        write_png(self.dir / "emblem.png", picture)
        out = self.paint({**SIDE, "image": "emblem.png", "width_m": 40.0, "height_m": 20.0})
        top_right = (self.points[:, 1] > 0.6) & (self.points[:, 1] < 9.4) & (self.points[:, 2] < -0.6) & (self.points[:, 2] > -19.4)
        np.testing.assert_allclose(out["albedo"][top_right], np.tile((1.0, 0.0, 0.0), (top_right.sum(), 1)))
        self.assertTrue((out["emissive"][top_right] == 0.0).all())
        clear = (self.points[:, 1] < -0.6) | (self.points[:, 2] > 0.6)
        self.assertTrue((out["albedo"][clear] == HULL).all() and (out["emissive"][clear] == POOL).all(), "see-through where the picture is")

    def test_only_the_marked_side_takes_it(self) -> None:
        for points, normals in ((self.points - (20.0, 0.0, 0.0), -self.normals), (self.points - (3.0, 0.0, 0.0), self.normals),
                                (self.points, np.roll(self.normals, 1, axis=1))):
            self.assertTrue((self.paint(BOARD, points=points, normals=normals)["albedo"] == HULL).all())

    def test_letters_and_a_factions_marks_are_left_out(self) -> None:
        letter = {key: value for key, value in BOARD.items() if key != "placard"}
        self.assertTrue((self.paint(letter, {**BOARD, "only_faction": "renegades"})["albedo"] == HULL).all())


if __name__ == "__main__":
    unittest.main()
