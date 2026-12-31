"""The shot check's measuring (tools/refview/shots.py): what a shot adds to a picture, and when it counts as seen."""

import unittest

import numpy as np

from tools.refview import shots


def sky(level: int = 0) -> np.ndarray:
    return np.full((200, 300, 3), level, dtype=np.uint8)


class TestShots(unittest.TestCase):
    def test_a_shot_is_what_differs_round_its_place(self):
        on = sky(10)
        on[100:104, 150:154, 0] = 210
        on[5, 5] = 255  # too far from the shot to be it
        pixels, contrast = shots.measure(on, sky(10), 152, 102)
        self.assertEqual(pixels, 16)
        self.assertAlmostEqual(contrast, 200 / 255)

    def test_a_faint_change_is_not_counted(self):
        on = sky(10)
        on[100:140, 150:190] = 10 + shots.SEEN - 1
        self.assertEqual(shots.measure(on, sky(10), 160, 110)[0], 0)

    def test_burnt_is_what_the_shot_turned_white(self):
        off = sky()
        off[:20] = 255  # white already
        on = off.copy()
        on[100:120] = 255
        self.assertAlmostEqual(shots.burnt(on, off), 0.1)

    def test_a_shot_is_seen_when_it_stands_out_as_the_approved_bolt_did(self):
        approved = shots.APPROVED
        self.assertTrue(shots.is_seen({"worst_pixels": approved["pixels"], "worst_contrast": approved["contrast"]}, "sky"))
        self.assertFalse(shots.is_seen({"worst_pixels": 1, "worst_contrast": 1.0}, "sky"))
        self.assertFalse(shots.is_seen({"worst_pixels": 100, "worst_contrast": 0.1}, "sky"))

    def test_before_something_bright_less_contrast_is_asked(self):
        row = {"worst_pixels": 20, "worst_contrast": shots.BRIGHT_CONTRAST}
        self.assertTrue(shots.is_seen(row, "planet"))
        self.assertFalse(shots.is_seen(row, "sky"))


if __name__ == "__main__":
    unittest.main()
