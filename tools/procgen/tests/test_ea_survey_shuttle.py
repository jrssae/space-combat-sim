"""The survey shuttle: its size, its closed and mirrored pieces, the gear's hinges and its room when folded, and its paint. No build: the pieces."""

from __future__ import annotations

import json
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS
from tools.procgen.assets import ea_survey_shuttle as asset
from tools.procgen.core import civilian as cv
from tools.procgen.core.budgets import CLASS_BUDGETS
from tools.procgen.core.geometry import Mesh
from tools.procgen.parts import ea_survey_cockpit as cockpit
from tools.procgen.parts import ea_survey_shuttle as sp

FOLDS = Path(__file__).resolve().parents[3] / "data" / "ships" / "wing_folds.json"


def turned(points: np.ndarray, joint: np.ndarray, axis: np.ndarray, deg: float) -> np.ndarray:
    """``points`` turned round ``axis`` through ``joint``, as the game folds a chunk (right-handed)."""
    k, a = axis / np.linalg.norm(axis), np.radians(deg)
    p = points - joint
    return joint + p * np.cos(a) + np.cross(k, p) * np.sin(a) + np.outer(p @ k, k) * (1.0 - np.cos(a))


class SurveyShuttle(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.style = asset.SURVEY_LOOK.style
        cls.pieces = cv.with_twins(sp.assemble(cls.style))
        cls.parts = {p.name: p.part for p in cls.pieces}
        cls.fold = json.loads(FOLDS.read_text(encoding="utf-8"))["ea_survey_shuttle"]["parts"]

    def test_it_is_registered_and_its_size_is_the_planned_one(self) -> None:
        self.assertIn(asset.SURVEY_ID, ASSETS)
        lo, hi = Mesh.concatenate(p.mesh for p in self.parts.values()).bounds()
        self.assertAlmostEqual(hi[2] - lo[2], sp.LENGTH_M, places=6)
        self.assertAlmostEqual(hi[0], -lo[0], places=6)

    def test_it_holds_its_triangle_budget(self) -> None:
        total = sum(len(p.mesh.faces) for p in self.parts.values())
        self.assertGreater(total, 3_000)
        self.assertLess(total, CLASS_BUDGETS["small_craft"].triangles)

    def test_every_chunk_has_a_piece_a_joint_and_hit_volumes(self) -> None:
        self.assertEqual({p.group for p in self.parts.values()}, set(asset.CHUNKS))
        self.assertEqual(set(asset.joints(self.parts)), set(asset.CHUNKS))
        for name, part in self.parts.items():
            self.assertTrue(part.collision, name)

    def test_only_the_gear_folds_and_its_volumes_are_named_after_it(self) -> None:
        self.assertEqual(set(self.fold), {"boom_l", "boom_r", "mast"})
        for name, part in self.parts.items():
            self.assertEqual(any(name.startswith(chunk) for chunk in self.fold), part.group in self.fold, name)

    def test_folded_gear_lies_along_the_hull_and_clear_of_it(self) -> None:
        joints = asset.joints(self.parts)
        still = [p for p in self.parts.values() if p.group not in self.fold]
        folded = {}
        for chunk, turn in self.fold.items():
            folded[chunk] = turned(self.parts[chunk].mesh.vertices, joints[chunk], np.array(turn["axis"], float), turn["deg"])
            self.assertGreaterEqual(folded[chunk][:, 2].min(), joints[chunk][2] - 1.5, f"{chunk} swings aft")
            self.assertLess(folded[chunk][:, 2].max(), sp.LENGTH_M)
        every = np.concatenate([*folded.values(), *(p.mesh.vertices for p in still)])
        self.assertLess(np.abs(every[:, 0]).max(), 10.5)
        self.assertLess(every[:, 1].max(), 5.6)
        # Aft of its hinge no gear stands inside the hull, the engines or the fittings.
        for chunk, points in folded.items():
            away = points[points[:, 2] > joints[chunk][2] + 1.5]
            for piece in self.pieces:
                if piece.part.group not in self.fold and piece.solid is not None:
                    self.assertFalse(piece.solid.contains(away, 0.0).any(), f"{chunk} in {piece.name}")
                if piece.name.startswith(("engine", "fittings")):
                    lo, hi = piece.part.mesh.bounds()
                    self.assertFalse(np.all((away > lo) & (away < hi), axis=1).any(), f"{chunk} in {piece.name}")

    def test_the_thrusters_stand_on_the_skin_and_make_no_roll(self) -> None:
        for name, position, way in asset.ports(self.parts):
            w, _, _, top, bottom = sp.shape_at(position[2])
            self.assertAlmostEqual(position[0] if way[0] else position[1], w if way[0] else (top if way[1] > 0 else bottom), places=6, msg=name)

    def test_the_pilot_sits_under_the_glass_with_the_way_ahead_open(self) -> None:
        w, mid, flat, top, _ = sp.shape_at(sp.EYE[2])
        self.assertLess(sp.EYE[1], top - 0.5)
        ahead = [z for z in np.linspace(0.0, sp.EYE[2], 100) if sp.shape_at(z)[3] > sp.EYE[1]]
        self.assertGreater(min(ahead), sp.GLASS[0], "the level line of sight leaves through the brow")
        self.assertTrue(np.isfinite(cockpit.interior().vertices).all())


if __name__ == "__main__":
    unittest.main()
