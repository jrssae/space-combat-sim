"""The sparkle check's measuring (``tools/refview/sparkle.py``) on a made-up film: a dark hull, a light face and one pixel that is bright
in one step only."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.refview import sparkle

SIZE = 32
STEPS = [(0, 0), (1, 2)]


def _film(folder: Path, blinks_at: tuple[int, int] | None, extra: dict[str, int] | None = None) -> sparkle.Film:
    """A film of one view; the pixel ``blinks_at`` is bright in the first step, and as bright as ``extra`` says in the other passes."""
    shots, data = [], b""
    for name in ("lit", *(extra or {})):
        for step, fine in [(s, 1) for s in STEPS] + ([((0, 0), sparkle.QUARTERS)] if name == "lit" else []):
            image = np.full((SIZE * fine, SIZE * fine, 3), 40, dtype=np.uint8)
            image[20 * fine:28 * fine, 20 * fine:28 * fine] = 220  # a face, there in every picture
            if blinks_at and fine == 1 and step == STEPS[0]:
                image[blinks_at] = 200 if name == "lit" else (extra or {})[name]
            shots.append({"at": len(data), "px": SIZE * fine, "distance_m": 100.0, "view": 0, "sun": 0, "pass": name, "step": list(step), "fine": fine})
            data += image.tobytes()
    (folder / "x.raw").write_bytes(data)
    (folder / "x.json").write_text(json.dumps({"asset": "x", "shots": shots}), encoding="utf-8")
    return sparkle.Film(folder / "x.json")


class SparkleTest(unittest.TestCase):
    def finds(self, blinks_at: tuple[int, int] | None, extra: dict[str, int] | None = None) -> tuple:
        with tempfile.TemporaryDirectory() as folder:
            return sparkle.finds(_film(Path(folder), blinks_at, extra))

    def test_a_steady_picture_has_no_sparkle(self) -> None:
        self.assertEqual(self.finds(None), ([], [], len(STEPS)))

    def test_a_pixel_bright_in_one_step_is_a_sparkle_that_blinks(self) -> None:
        sparkles, _, _ = self.finds((8, 9))
        self.assertEqual([(s["at"], s["step"], s["blinks"]) for s in sparkles], [((8, 9), STEPS[0], True)])

    def test_a_sparkle_gone_without_the_highlight_is_a_glint(self) -> None:
        for matte, cause in ((40, "glint"), (200, "lit face")):
            sparkles, _, _ = self.finds((8, 9), {"matte": matte, "sharp": 200})
            self.assertEqual([s["cause"] for s in sparkles], [cause])


if __name__ == "__main__":
    unittest.main()
