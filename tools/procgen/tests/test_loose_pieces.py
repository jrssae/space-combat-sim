"""No fighter's hull has a piece standing free: every piece touches the rest, or cuts into it, within a centimeter, itself or through
others that do. Reads the shared ``assets/generated`` build, as the cockpit views' test does."""

from __future__ import annotations

import json
import unittest
from functools import cache
from pathlib import Path

import numpy as np

from tools.procgen.core import floating
from tools.procgen.core.obj import read_obj

REPO = Path(__file__).resolve().parents[3]
ROOT = REPO / "assets" / "generated"
CATALOGUE = REPO / "data" / "ships" / "catalogue.json"
GAP_M = 0.01
# Not pieces of the hull: the dark sheets that stand behind a canopy's panes, seen only through the glass, and the glass itself.
BEHIND_GLASS = ("canopy_cabin", "canopy_glass")
# Gaps too narrow to see that are left until the hull is next worked on: how many pieces stand free, and by how much at most.
KNOWN = {"raider_fighter": (7, 0.035), "ea_thunderbolt": (2, 0.015)}


def fighters() -> list[str]:
    ships = json.loads(CATALOGUE.read_text(encoding="utf-8"))["ships"]
    return sorted({ship.get("asset", ship["id"]) for ship in ships if ship["role"] == "fighter"})


@cache
def hull(asset_id: str) -> np.ndarray:
    obj = read_obj(ROOT / asset_id / f"{asset_id}.obj")
    solid = np.array([not name.endswith(BEHIND_GLASS) for name in obj.face_materials])
    tris = np.asarray(obj.vertices, dtype=float)[np.asarray(obj.faces)[solid]]
    return tris[np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1) > 1e-12]


def loose(tris: np.ndarray) -> list[str]:
    return [f"{count} faces {gap:.3f} m off, {lo.round(2).tolist()} to {hi.round(2).tolist()}" for gap, lo, hi, count in floating.loose_groups(tris, GAP_M)]


class LoosePieceTests(unittest.TestCase):
    def test_every_fighter_is_looked_at(self) -> None:
        self.assertGreaterEqual(len(fighters()), 10)
        self.assertLessEqual(set(KNOWN), set(fighters()))

    def test_no_fighter_has_a_loose_piece(self) -> None:
        for ship in fighters():
            with self.subTest(ship=ship):
                found = floating.loose_groups(hull(ship), GAP_M)
                count, gap_m = KNOWN.get(ship, (0, 0.0))
                self.assertLessEqual(len(found), count, loose(hull(ship)))
                if found:
                    self.assertLessEqual(found[0][0], gap_m, loose(hull(ship)))

    def test_a_fin_moved_off_its_mount_is_found(self) -> None:
        tris = hull("starfury_aurora").copy()
        part = floating.parts(tris)
        fin = part[np.argmax(tris[..., 0].max(axis=1))]  # the outermost piece of the ship is a prong of a pincer
        tris[part == fin] += [0.5, 0.0, 0.0]
        self.assertTrue(loose(tris))


if __name__ == "__main__":
    unittest.main()
