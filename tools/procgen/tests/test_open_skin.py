"""The open skin check: no panel of a drawn hull is seen through from behind (``core/open_skin``). Made-up shapes first, open ones
found and closed ones not; then every ship built in ``assets/generated``, near and far."""

from __future__ import annotations

import unittest
from pathlib import Path

import numpy as np

from tools.procgen.core import open_skin

BUILT = Path(__file__).resolve().parents[3] / "assets" / "generated"
# Hulls still open somewhere, near or far, each at the places the full check lists (``python3 -m tools.procgen.core.open_skin <id>``).
# Close them when the hull is next built, and take it off.
STILL_OPEN = {
    "brakiri_bokmai", "centauri_brezebel", "centauri_primus", "centauri_vorchan", "centauri_vorchan_ii",
    "drazi_stormfalcon", "drazi_warbird", "ea_asimov", "ea_nova", "ea_omega",
    "isa_victory", "isa_victory_turret", "isa_whitestar", "maintenance_bot", "minbari_sharlin",
    "narn_transport", "raider_strike_carrier", "saturn_3_freighter", "saturn_4_tanker", "saturn_4_transport",
    "saturn_8_tanker", "saturn_8_transport", "starfury_aurora",
    "ea_warlock",  # its two missile pods draw only the inner walls of their tops and bottoms, 3 006 m2 each; smaller places by the bow and stern
    # Its turrets have no bottom, which stands on the deck, and slits of less than 1 m2.
    "ea_warlock_big_turret", "ea_warlock_small_turret_l", "ea_warlock_small_turret_r",
}

DOWN, UP = 2, 3  # the box's sides by number: x low, x high, y low, y high, z low, z high


def box(lo: tuple[float, ...], hi: tuple[float, ...], without: tuple[int, ...] = (), inward: bool = False) -> np.ndarray:
    """A box's triangles, facing out (or ``inward``), with some of its sides left off."""
    lo_, hi_ = np.array(lo, dtype=float), np.array(hi, dtype=float)
    out = []
    for side in range(6):
        if side in without:
            continue
        axis, high = divmod(side, 2)
        u, v = [a for a in range(3) if a != axis]
        quad = np.tile(hi_ if high else lo_, (4, 1))
        quad[:, u], quad[:, v] = [lo_[u], hi_[u], hi_[u], lo_[u]], [lo_[v], lo_[v], hi_[v], hi_[v]]
        out_way = np.cross(quad[1] - quad[0], quad[2] - quad[0])[axis] * (1.0 if high else -1.0) > 0.0
        quad = quad if out_way != inward else quad[::-1]
        out += [quad[[0, 1, 2]], quad[[0, 2, 3]]]
    return np.array(out)


def places_on(tris: np.ndarray, glass: np.ndarray | None = None) -> list[open_skin.Place]:
    return open_skin.open_places(tris, glass, px_m=0.05)


class OpenSkinTest(unittest.TestCase):
    def test_a_closed_hull_has_no_open_place(self) -> None:
        hull = np.concatenate([box((-2, -1, -5), (2, 1, 5)), box((-0.5, 0.5, -1), (0.5, 3, 1))])  # a fin sunk into a body
        self.assertEqual(places_on(hull), [])

    def test_a_box_without_its_bottom_is_seen_through_from_below(self) -> None:
        places = places_on(box((-2, -1, -5), (2, 1, 5), without=(DOWN,)))
        self.assertEqual(len(places), 1)
        self.assertGreater(places[0].looking[1], 0.0, "from below")
        self.assertGreater(places[0].area_m2, 35.0, "the whole 40 m2 underside")

    def test_a_single_sided_overhang_is_found_where_it_hangs(self) -> None:
        shelf = box((2, 0.9, -1), (4, 1.0, 1), without=(DOWN,))
        places = places_on(np.concatenate([box((-2, -1, -5), (2, 1, 5)), shelf]))
        self.assertEqual(len(places), 1)
        np.testing.assert_allclose([places[0].lo[0], places[0].hi[0]], [2.0, 4.0], atol=0.1)

    def test_a_sleeve_with_its_inner_walls_is_closed_and_glass_never_open(self) -> None:
        ends = (4, 5)
        sleeve = np.concatenate([box((-2, -2, -5), (2, 2, 5), without=ends), box((-2, -2, -5), (2, 2, 5), without=ends, inward=True)])
        self.assertEqual(places_on(sleeve), [])
        bare = box((-2, -2, -5), (2, 2, 5), without=ends)
        self.assertNotEqual(places_on(bare), [])
        self.assertEqual(places_on(bare, np.ones(len(bare), dtype=bool)), [])

    def test_only_faces_shut_in_may_be_left_out(self) -> None:
        """A block inside a tube open at one end shows five of its six sides; one inside a closed box shows none."""
        block = box((-1, -1, -1), (1, 1, 1))
        for without, seen in (((5,), 10), ((), 0)):
            shell = np.concatenate([box((-2, -2, -5), (2, 2, 5), without=without), box((-2, -2, -5), (2, 2, 5), without=(5,), inward=True)])
            tris = np.concatenate([shell, block])
            inside = np.arange(len(tris)) >= len(shell)
            found = open_skin.in_sight(tris, inside)
            self.assertFalse(found[~inside].any(), "only the candidates are named")
            self.assertEqual(int(found.sum()), seen, "every side but the one turned to the closed end" if seen else "nothing")


class BuiltHullsTest(unittest.TestCase):
    def test_no_built_hull_is_seen_through(self) -> None:
        """A quick look at every built asset but the stations, which are looked at when they are built."""
        folders = [f.parent for f in sorted(BUILT.glob("*/manifest.json")) if "station" not in f.parent.name]
        if not folders:
            self.skipTest("nothing is generated (scripts/gen_assets.sh)")
        for folder in folders:
            if folder.name in STILL_OPEN:
                continue
            with self.subTest(folder.name):
                found = {level: [str(p) for p in places[:4]] for level, places in open_skin.built_open(folder, quick=True).items() if places}
                self.assertEqual(found, {}, "a panel is seen through from behind: give it its underside and edges and build the hull again")


if __name__ == "__main__":
    unittest.main()
