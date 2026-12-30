"""``grid_ramp_deck``: the deck closes the heavy turret's bay round the twin turret, clear of the gun's moving parts and low on the skin."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS, PEAK_MB
from tools.procgen.assets import grid_ramp_deck as deck
from tools.procgen.assets import grid_small_turret as twin
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Mesh
from tools.procgen.parts import grid_turret_kit as kit
from tools.procgen.parts import station_ref_grid_bays as bays
from tools.procgen.tests.coplanar_checks import coplanar_overlaps, mesh_triangles

LAYOUTS = bays.MOUNTS_FILE.with_name("grid_layouts.json")


class DeckTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.spec = deck.DEFAULT_SPEC
        cls.parts = dict(deck.parts(kit.fine_style(3.6, 3.0))[0])
        cls.whole = Mesh.concatenate(cls.parts.values())

    def test_it_is_registered(self) -> None:
        self.assertIs(ASSETS[deck.ASSET_ID], deck.build)
        self.assertIn(deck.ASSET_ID, PEAK_MB)

    def test_the_hole_is_the_heavy_turrets_bay_as_the_layout_places_the_gun_in_it(self) -> None:
        older = next(m for m in json.loads(LAYOUTS.read_text(encoding="utf-8"))["layouts"]["season_1"]["mounts"] if m["name"] == "S3-H")
        heavy = next(m for m in bays.mounts() if m["name"] == "S3-H")
        abn, origin, bay = bays.mouth_frame(heavy)
        a0, a1, b0, b1 = bay.outline
        corners = np.array([origin + a * abn[0] + b * abn[1] for a in (a0, a1) for b in (b0, b1)])
        local = (corners - np.asarray(older["position"])) @ bays.axes(older).T
        x0, x1, y0, y1 = self.spec.hole
        np.testing.assert_allclose(local.min(axis=0), (x0, y0, self.spec.skin_z), atol=0.05)
        np.testing.assert_allclose(local.max(axis=0), (x1, y1, self.spec.skin_z), atol=0.05)

    def test_a_twin_in_a_rapid_guns_bay_covers_the_hole_cut_there(self) -> None:
        older = {m["name"]: m for m in json.loads(LAYOUTS.read_text(encoding="utf-8"))["layouts"]["season_1"]["mounts"]}
        x0, x1, y0, y1 = bays.BAYS["light_pulse"].outline
        cut = [m for m in bays.mounts() if m["kind"] == "rapid_fire"]
        self.assertEqual(len(cut), 4)
        for mount in cut:
            then = older[mount["name"]]
            self.assertTrue(then["open_skin"], mount["name"])
            abn, origin, bay = bays.mouth_frame(mount)
            a0, a1, b0, b1 = bay.outline
            corners = np.array([origin + a * abn[0] + b * abn[1] for a in (a0, a1) for b in (b0, b1)])
            local = (corners - np.asarray(then["position"])) @ bays.axes(then).T
            np.testing.assert_allclose(local[:, 2], bays.BAYS["light_pulse"].skin_m, atol=0.05, err_msg=mount["name"])
            self.assertTrue((local[:, 0] > x0).all() and (local[:, 0] < x1).all(), mount["name"])
            self.assertTrue((local[:, 1] > y0).all() and (local[:, 1] < y1).all(), mount["name"])

    def test_nothing_of_the_bay_shows_round_the_gun(self) -> None:
        x0, x1, y0, y1 = self.spec.hole
        mx0, mx1, my0, my1 = self.spec.mouth
        boxes = [mesh.bounds() for mesh in _boxes(self.parts["ramp_plate"]) + _boxes(self.parts["ramp_curb"])]
        for x in np.arange(x0 - 1.0, x1 + 1.0, 0.7):
            for y in np.arange(y0 - 1.0, y1 + 1.0, 0.7):
                covered = any(lo[0] <= x <= hi[0] and lo[1] <= y <= hi[1] for lo, hi in boxes)
                in_mouth = mx0 < x < mx1 and my0 < y < my1
                self.assertEqual(covered, not in_mouth, f"({x:.1f}, {y:.1f})")

    def test_the_gun_moves_clear_of_the_deck(self) -> None:
        rig = twin.rig()
        mx0, mx1, my0, my1 = self.spec.mouth
        for deploy in np.linspace(0.0, 1.0, 21):
            for name, mesh in kit.posed(rig, float(deploy)):
                lo, hi = (np.asarray(v, dtype=float) for v in mesh.bounds())
                beside = lo[0] < mx0 or hi[0] > mx1 or lo[1] < my0 or hi[1] > my1
                behind, ahead = lo[2] > self.spec.skin_z, hi[2] < self.spec.skin_z - 1.1
                self.assertTrue(not beside or behind or ahead, f"{name} at {deploy:.2f}: {lo} to {hi}")

    def test_no_two_of_its_faces_flicker(self) -> None:
        triangles = np.concatenate([mesh_triangles(m) for m in self.parts.values()])
        self.assertEqual(coplanar_overlaps(triangles), [])

    def test_it_stands_low_on_the_skin(self) -> None:
        self.assertLessEqual(self.spec.skin_z - float(self.whole.bounds()[0][2]), bays.MAX_PROUD_M)

    def test_a_small_build_writes_its_files(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out = deck.build(BuildContext(Path(tmp) / deck.ASSET_ID, seed=42, options={"model_atlas_px": 256}))
            self.assertTrue((Path(tmp) / deck.ASSET_ID / f"{deck.ASSET_ID}.glb").is_file())
            self.assertEqual(out.manifest["mesh"]["file"], f"{deck.ASSET_ID}.glb")


def _boxes(mesh: Mesh) -> list[_Bounds]:
    """A mesh joined from boxes, box by box (24 vertices each)."""
    points = np.asarray(mesh.vertices, dtype=float).reshape(-1, 24, 3)
    return [_Bounds(p) for p in points]


class _Bounds:
    def __init__(self, points: np.ndarray) -> None:
        self._points = points

    def bounds(self) -> tuple[np.ndarray, np.ndarray]:
        return self._points.min(axis=0), self._points.max(axis=0)


if __name__ == "__main__":
    unittest.main()
