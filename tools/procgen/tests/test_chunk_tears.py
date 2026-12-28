"""``core/chunk_tears``: a forward hull round an inner one drops its bottom, and what is above tears across, the inner hull whole with the rear
half; a hull with no bottom only tears across. On a made-up hull and on the built ones."""

from __future__ import annotations

import json
import unittest
from pathlib import Path
from types import SimpleNamespace

import numpy as np

from tools.procgen.core import chunk_groups as cg
from tools.procgen.core.chunk_pieces import _nearest
from tools.procgen.core.chunk_tears import NO_SEAM_Y, TEARS, Stumps, Tear
from tools.procgen.core.chunk_walls import TORN_SURFACE
from tools.procgen.core.glb import read_glb
from tools.procgen.tests.test_chunk_groups import part, skin, spans

BUILT = Path(__file__).resolve().parents[3] / "assets" / "generated"
NOWHERE = np.zeros(3)
TEAR = Tear("bow", "bridge", "fuel", ("bow",), -40.0, 0.0, ((-20.0, 20.0), (-20.0, 20.0)), Stumps("spine", ((-46.0, 46.0), (-6.0, 6.0)), 90.0))
WANDER_M = 12.0  # as far as an end of a torn triangle may lie past its line: the wander and half a triangle
HORNS = 4  # the pieces the Primus' bridge comes apart in: two horns, each in two


def hull() -> dict[str, tuple[list, np.ndarray]]:
    """Two side plates joined by a front and a rear deck and by struts, round a tube; a tank below; a spine behind that the struts run into."""
    plates = [part((3.0, 200.0, 200.0), (x, -20.0, 0.0)) for x in (-45.0, 45.0)]
    decks = [part((90.0, 3.0, 30.0), (0.0, 60.0, z)) for z in (-60.0, 60.0)]
    struts = [part((6.0, 8.0, 160.0), (x, 0.0, 60.0)) for x in (-40.0, 40.0)]
    tube = part((30.0, 30.0, 160.0))
    return {"bow": (skin(*plates, *decks, *struts, tube), NOWHERE), "bridge": (skin(part((20.0, 40.0, 40.0), (0.0, 35.0, 60.0))), NOWHERE),
            "fuel": (skin(part((88.0, 40.0, 60.0), (0.0, -90.0, 0.0))), NOWHERE), "spine": (skin(part((84.0, 38.0, 200.0), (0.0, 0.0, 190.0))), NOWHERE)}


class TearTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.whole = hull()
        cls.out = {f.section: f for f in cg.dealt_out(cls.whole, None, TEAR)}

    def test_it_comes_apart_in_one_piece_a_section(self) -> None:
        self.assertEqual(len(cg.dealt_out(self.whole, None, TEAR)), 4)
        self.assertEqual(sorted(self.out), ["bow", "bridge", "fuel", "spine"])

    def test_nothing_of_it_is_lost(self) -> None:
        before = sum(cg.areas(p.positions[p.indices].reshape(-1, 3, 3).astype(float)).sum() for some, _ in self.whole.values() for p in some)
        self.assertAlmostEqual(sum(cg.areas(f.tris).sum() for f in self.out.values()) / before, 1.0, places=5)

    def test_the_bottom_ends_at_the_seam_and_the_halves_at_the_tear(self) -> None:
        self.assertLess(spans(self.out["fuel"], 1)[1], TEAR.seam_y + WANDER_M)
        for half in ("bow", "bridge"):
            self.assertGreater(spans(self.out[half], 1)[0], TEAR.seam_y - WANDER_M)
        self.assertLess(spans(self.out["bow"])[1], TEAR.across_z + WANDER_M)

    def test_the_tears_are_ragged(self) -> None:
        plate = self.out["bow"].tris.reshape(-1, 3)
        edge = plate[(np.abs(plate[:, 2]) < WANDER_M) & (plate[:, 0] > 43.0)]
        self.assertGreater(float(np.ptp(edge[:, 2])), 6.0)

    def test_the_inner_hull_goes_whole_with_the_rear_half(self) -> None:
        in_tube = [np.abs(np.abs(f.tris[:, :, 0]) - 15.0).max(axis=1) < 0.1 for f in (self.out["bridge"], self.out["bow"])]
        self.assertEqual([int(some.sum()) for some in in_tube], [12, 0], "every corner of the tube lies 15 m to one side")

    def test_a_strut_breaks_off_where_it_runs_into_the_hull_behind(self) -> None:
        strut = self.out["bridge"].tris.reshape(-1, 3)
        strut = strut[(np.abs(strut[:, 1]) < 4.1) & (np.abs(np.abs(strut[:, 0]) - 40.0) < 3.1)]
        self.assertLess(float(strut[:, 2].max()), TEAR.stumps.z + WANDER_M)

    def test_a_collision_shape_across_the_tear_is_halved_and_any_other_goes_whole(self) -> None:
        def box(lo: tuple, hi: tuple) -> dict:
            return {"type": "hull", "points": [[x, y, z] for x in (lo[0], hi[0]) for y in (lo[1], hi[1]) for z in (lo[2], hi[2])]}

        front, rear = TEAR.halves(box((43.0, -30.0, -100.0), (46.0, 80.0, 100.0)))
        self.assertEqual((np.ptp(front, axis=0).tolist(), np.ptp(rear, axis=0).tolist()), ([3.0, 110.0, 100.0], [3.0, 110.0, 100.0]))
        for name, whole in (("inner", box((-15.0, -15.0, -80.0), (15.0, 15.0, 80.0))), ("behind", box((43.0, 0.0, -5.0), (46.0, 9.0, 90.0))),
                            ("below", box((-40.0, -90.0, -90.0), (40.0, -50.0, 90.0))), ("a box", {"type": "box"})):  # fmt: skip
            self.assertIsNone(TEAR.halves(whole), name)

    def test_a_hull_with_no_bottom_only_tears_across(self) -> None:
        tear = Tear("bow", "bridge", "", ("bow",), NO_SEAM_Y, 0.0, ((0.0, 0.0), (0.0, 0.0)))
        whole = {name: some for name, some in self.whole.items() if name in ("bow", "bridge")}
        out = {f.section: f for f in cg.dealt_out(whole, None, tear)}
        self.assertEqual((tear.sections, sorted(out)), (("bow", "bridge"), ["bow", "bridge"]))
        self.assertLess(spans(out["bow"])[1], WANDER_M)
        self.assertLess(spans(out["bow"], 1)[0], -100.0, "the front half has its bottom still")

    def test_a_cut_shape_goes_with_the_nearest_fragment(self) -> None:
        some = [SimpleNamespace(middle=np.array([x, 0.0, 0.0])) for x in (-40.0, 40.0)]
        left, right = ([[x + dx, 0.0, 0.0] for dx in (-5.0, 5.0)] for x in (-60.0, 10.0))
        self.assertEqual([_nearest([right, left], some, k) for k in (0, 1)], [[left], [right]])


class BuiltTests(unittest.TestCase):
    """What stands in ``assets/generated``; a hull not built, or built before it was torn, is left out."""

    def test_the_forward_hulls_come_apart_in_three_with_a_torn_inside(self) -> None:
        for name, tear in TEARS.items():
            path = BUILT / name / "hardpoints.json"
            chunks = {c["name"]: c for c in json.loads(path.read_text(encoding="utf-8"))["chunks"]} if path.is_file() else {}
            if "cut" not in chunks.get(tear.front, {}):
                continue
            with self.subTest(name):
                spans_of, cut = {}, {}
                for section in filter(None, (tear.front, tear.rear, tear.bottom)):
                    bodies = [chunks[section], *chunks[section].get("fragments", ())]
                    self.assertEqual(len(bodies), HORNS if name == "centauri_primus" and section == tear.front else 1, f"{section}'s pieces")
                    cut[section] = [len(b.get("cut", ())) for b in bodies]
                    at = []
                    for body in bodies:
                        surfaces = read_glb(BUILT / name / body["mesh"]).primitives
                        self.assertTrue(any(p.material.startswith(TORN_SURFACE) for p in surfaces), f"{section} shows torn metal")
                        at += [p.positions.astype(float) + body["offset"] for p in surfaces if not p.material.startswith(TORN_SURFACE)]
                    spans_of[section] = np.concatenate(at).min(axis=0), np.concatenate(at).max(axis=0)
                self.assertLess(spans_of[tear.front][1][2], tear.across_z + WANDER_M, "the front half ends at the tear")
                if tear.bottom:
                    self.assertGreater(min(spans_of[s][0][1] for s in (tear.front, tear.rear)), tear.seam_y - 30.0, "neither half has any of the bottom")
                self.assertEqual(sum(cut[tear.front]), sum(cut[tear.rear]), "each half has its share of the cut shapes")
                self.assertGreater(min(cut[tear.front]), 0, "and so has each piece of the front")


if __name__ == "__main__":
    unittest.main()
