"""The flash check's search (``tools/refview/flashes.py``) on a made-up film: a face that is always lit, a light that passes by, and a plate
that is bright for a few frames."""

from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.refview import flashes

FRAMES, HIGH, WIDE = 30, 96, 160
WHOLE = (0, 0, WIDE, HIGH)


def _found(film: np.ndarray, moves: dict[int, int]) -> list[dict]:
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / "x.raw"
        path.write_bytes(film.tobytes())
        return flashes.search((str(path), film.shape, flashes.MARGIN, FRAMES - flashes.MARGIN, WHOLE, moves))


def _dark() -> np.ndarray:
    film = np.full((FRAMES, HIGH, WIDE, 3), 20, dtype=np.uint8)
    film[:, 60:80, 100:140] = 220  # the lit face
    return film


class FlashesTest(unittest.TestCase):
    def test_a_plate_bright_for_three_frames_is_found_where_it_is(self) -> None:
        film = _dark()
        film[14:17, 20:30, 40:60] = 240
        found = _found(film, flashes.GAPS_AT_SHIP)
        self.assertEqual({f["frame"] for f in found}, {14, 15, 16})
        self.assertTrue(all(abs(f["x"] - 49) <= 1 and abs(f["y"] - 24) <= 1 and f["pixels"] == 200 for f in found), found)

    def test_a_lit_face_is_none(self) -> None:
        self.assertEqual(_found(_dark(), flashes.GAPS_AT_SHIP), [])

    def test_a_plate_that_stays_lit_is_none(self) -> None:
        film = _dark()
        film[14:, 20:30, 40:60] = 240
        self.assertEqual(_found(film, flashes.GAPS_AT_SHIP), [])

    def test_what_passes_by_is_none_in_the_whole_picture(self) -> None:
        film = _dark()
        for k in range(FRAMES):
            film[k, 10:14, 4 + 5 * k:8 + 5 * k] = 240
        self.assertEqual(_found(film, flashes.GAPS), [])

    def test_colored_light_is_none(self) -> None:
        film = _dark()
        film[15, 20:30, 40:60] = (255, 40, 40)
        self.assertEqual(_found(film, flashes.GAPS_AT_SHIP), [])


if __name__ == "__main__":
    unittest.main()
