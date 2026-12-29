"""``tools/refview/omega_bulges.py``: a fitting's box that stands off the model is found, and the area put to it."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.tests.omega_fixture import box
from tools.refview import omega_bulges as ob


class OmegaBulgeTests(unittest.TestCase):
    def test_a_box_over_a_plate_is_off_the_model_and_the_plate_is_not(self) -> None:
        plate = box((-20.0, -2.0, 100.0), (20.0, 0.0, 140.0))
        bulge = box((-5.0, 0.0, 110.0), (5.0, 12.0, 130.0))
        off = ob.places_off(np.concatenate([plate, bulge]), ob.near_grid(plate))
        self.assertGreater(len(off), 300)
        self.assertGreater(float(off[:, 1].min()), 1.5, "the plate itself is on the model")
        pieces = [("bow_face", 0, False, np.array([-5.0, 0.0, 110.0]), np.array([5.0, 12.0, 130.0])),
                  ("bow_face", 1, False, np.array([-20.0, -2.0, 100.0]), np.array([20.0, 0.0, 140.0]))]
        area = ob.area_off(pieces, off)
        self.assertGreater(int(area[0]), 0.9 * len(off))
        self.assertEqual(len(ob.places_off(plate, ob.near_grid(plate))), 0)

    def test_the_models_joined_up_pieces_are_told_apart(self) -> None:
        part = ob.model_pieces(np.concatenate([box((0.0, 0.0, 0.0), (1.0, 1.0, 1.0)), box((3.0, 0.0, 0.0), (4.0, 1.0, 1.0))]))
        self.assertEqual([len(set(part[:12])), len(set(part[12:])), int(part.max())], [1, 1, 1])

    def test_a_wedge_gets_a_tight_skin_and_a_box_keeps_its_box(self) -> None:
        lo, hi = np.array([0.0, 0.0, 0.0]), np.array([4.0, 30.0, 60.0])
        wedge = box(tuple(lo), tuple(hi))
        wedge[(wedge[..., 1] > 0.0) & (wedge[..., 2] > 0.0), 1] = 1.0
        table, gain, extra = ob.wrapped("trim", wedge, lo, hi)
        self.assertEqual((table["kind"], table["name"]), ("hulls", "trim"))
        self.assertGreater(gain, ob.WRAPPED_GAIN)
        self.assertLessEqual(extra, 16)
        skin = np.array(table["hulls"][0])
        self.assertEqual([skin.min(axis=0).tolist(), skin.max(axis=0).tolist()], [lo.tolist(), hi.tolist()], "as thick and as long as the part")
        self.assertIsNone(ob.wrapped("trim", box(tuple(lo), tuple(hi)), lo, hi))

    def test_a_box_follows_its_mirrored_twins_skin(self) -> None:
        skin = [[2.0, 1.0, 100.0], [2.0, 1.0, 140.0], [4.0, 1.0, 100.0], [4.0, 9.0, 100.0]]
        tables = {"engines": {"shells": [{"name": "trim_b7", "kind": "hulls", "hulls": [skin]}],
                              "pieces": [[-4.0, 1.0, 100.0, -2.0, 9.0, 140.0, 0], [2.0, 1.0, 300.0, 4.0, 9.0, 340.0, 0]]}}
        taken: dict[str, dict[int, dict]] = {}
        self.assertEqual(ob.follow_twins(tables, taken), 1)
        self.assertEqual(list(taken["engines"]), [0])
        self.assertEqual(taken["engines"][0]["hulls"][0][3], [-4.0, 9.0, 100.0])


if __name__ == "__main__":
    unittest.main()
