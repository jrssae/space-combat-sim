"""``core/coplanar.flicker_hits`` (M10-T68): the faces of two parts that could z-fight, listed by the parts and where."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.core import geometry as g
from tools.procgen.core.coplanar import FLICKER_STEP_M, flicker_hits, separate_meshes, separate_pieces

GREY = g.Material("grey", (0.5, 0.5, 0.5))


def _plate(size: tuple[float, float, float], at: tuple[float, float, float]) -> g.Mesh:
    return g.box(size, GREY).translated(np.asarray(at, dtype=float))


class FlickerHitTests(unittest.TestCase):
    def test_a_plate_a_centimetre_over_another_is_found_with_its_place(self) -> None:
        hull = _plate((10.0, 1.0, 10.0), (0.0, 0.0, 0.0))  # its top at y 0.5
        sticker = _plate((2.0, 0.2, 2.0), (3.0, 0.41, 0.0))  # its top at y 0.51, its bottom 0.1 inside the hull
        hits = flicker_hits([("hull", hull), ("sticker", sticker)])
        tops = [h for h in hits if h.normal[1] > 0.99]
        self.assertEqual(len(tops), 1)
        self.assertEqual((tops[0].first, tops[0].second), ("hull", "sticker"))
        self.assertAlmostEqual(tops[0].area, 4.0, places=2)
        np.testing.assert_allclose(tops[0].at, (3.0, 0.505, 0.0), atol=0.01)

    def test_planes_further_apart_than_the_gap_are_clear(self) -> None:
        hull = _plate((10.0, 1.0, 10.0), (0.0, 0.0, 0.0))
        proud = _plate((2.0, 0.2, 2.0), (3.0, 0.45, 0.0))  # its top 5 cm over the hull's
        self.assertEqual([h for h in flicker_hits([("hull", hull), ("proud", proud)]) if h.normal[1] > 0.99], [])

    def test_faces_back_to_back_or_of_one_part_do_not_fight(self) -> None:
        below = _plate((4.0, 1.0, 4.0), (0.0, 0.0, 0.0))
        above = _plate((4.0, 1.0, 4.0), (0.0, 1.0, 0.0))  # its bottom on the other's top, facing away
        self.assertEqual(flicker_hits([("below", below), ("above", above)]), [])
        self.assertEqual(flicker_hits([("one", g.Mesh.concatenate([below, below]))]), [], "one part's own faces")

    def test_a_plane_just_over_a_bin_edge_is_still_found(self) -> None:
        hull = _plate((10.0, 1.0, 10.0), (0.0, -0.5005, 0.0))  # its top at -0.0005, in the bin below 0
        skin = _plate((4.0, 0.2, 4.0), (0.0, -0.0855, 0.0))  # its top at 0.0145: the next 2 cm bin, 1.5 cm off
        self.assertEqual(len([h for h in flicker_hits([("hull", hull), ("skin", skin)]) if h.normal[1] > 0.99]), 1)

    def test_pieces_merged_into_one_part_are_checked_against_each_other(self) -> None:
        hull = _plate((10.0, 1.0, 10.0), (0.0, 0.0, 0.0))
        sticker = _plate((2.0, 0.2, 2.0), (3.0, 0.41, 0.0))
        merged = g.Mesh.concatenate([hull, sticker])
        self.assertEqual(flicker_hits([("fittings", merged)]), [], "as one part, nothing to compare")
        hits = [h for h in flicker_hits([("fittings", merged)], pieces=True) if h.normal[1] > 0.99]
        self.assertEqual(len(hits), 1)
        self.assertTrue(hits[0].first.startswith("fittings#") and hits[0].second.startswith("fittings#"))



def _tris(mesh: g.Mesh) -> np.ndarray:
    return mesh.vertices[mesh.faces]


def _mesh(tris: np.ndarray) -> g.Mesh:
    return g.Mesh(tris.reshape(-1, 3), np.arange(len(tris) * 3).reshape(-1, 3), np.zeros(len(tris), dtype=int), (GREY,))


class SeparatePiecesTests(unittest.TestCase):
    def test_a_thick_block_flush_with_a_plate_is_set_back_behind_it(self) -> None:
        plate = _tris(_plate((10.0, 1.0, 10.0), (0.0, 0.0, 0.0)))  # its top at 0.5
        block = _tris(_plate((2.0, 2.0, 2.0), (3.0, -0.5, 0.0)))  # its top flush at 0.5
        moved = separate_pieces([plate, block])
        np.testing.assert_array_equal(moved[0], plate, "the bigger keeps its place")
        self.assertAlmostEqual(float(moved[1][..., 1].max()), 0.5 - FLICKER_STEP_M, places=6)
        self.assertEqual(flicker_hits([("a", _mesh(moved[0])), ("b", _mesh(moved[1]))]), [])

    def test_a_thin_strip_too_thin_to_set_back_stands_proud(self) -> None:
        plate = _tris(_plate((10.0, 1.0, 10.0), (0.0, 0.0, 0.0)))
        strip = _tris(_plate((2.0, 0.1, 2.0), (3.0, 0.46, 0.0)))  # its top 1 cm over the plate's, 10 cm thick (under 4 steps)
        moved = separate_pieces([plate, strip])
        self.assertAlmostEqual(float(moved[1][..., 1].max()), 0.51 + FLICKER_STEP_M, places=6)
        self.assertEqual([h for h in flicker_hits([("a", _mesh(moved[0])), ("b", _mesh(moved[1]))]) if h.normal[1] > 0.99], [])

    def test_a_row_of_overlapping_blocks_gives_way(self) -> None:
        row = [_tris(_plate((2.0, 2.0, 5.5), (0.0, 0.0, 5.0 * k))) for k in range(5)]  # each overlaps the next by 0.5 m, sides flush
        moved = separate_pieces(row)
        self.assertEqual(flicker_hits([(str(k), _mesh(p)) for k, p in enumerate(moved)]), [])

    def test_pieces_apart_are_left_alone(self) -> None:
        a = _tris(_plate((2.0, 2.0, 2.0), (0.0, 0.0, 0.0)))
        b = _tris(_plate((2.0, 2.0, 2.0), (5.0, 0.0, 0.0)))
        moved = separate_pieces([a, b])
        np.testing.assert_array_equal(moved[0], a)
        np.testing.assert_array_equal(moved[1], b)


class SeparateMeshTests(unittest.TestCase):
    def test_separated_meshes_have_nothing_left_to_fight(self) -> None:
        hull = _plate((10.0, 1.0, 10.0), (0.0, 0.0, 0.0))
        fittings = g.Mesh.concatenate([_plate((2.0, 1.0, 2.0), (3.0, 0.005, 0.0)), _plate((6.0, 0.5, 1.0), (-1.0, 0.255, 2.0))])
        out = separate_meshes([hull, fittings])
        self.assertEqual(flicker_hits([("hull", out[0]), ("fittings", out[1])], pieces=True), [])
        self.assertEqual(out[1].face_count, fittings.face_count, "nothing left out: every face is kept")


if __name__ == "__main__":
    unittest.main()
