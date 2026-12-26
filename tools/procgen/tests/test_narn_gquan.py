"""``narn_gquan`` (1 200 m): the Narn heavy cruiser on the capital framework, drawn with its source model's own faces (under Git LFS;
docs/assets-capital/ships/narn_gquan.md): its outline against the model's beside hulls that must fail it, and as built its size, sections,
the lasers and cannons locked ahead, the two mine droppers, the two halls with their lanes between the lasers, three dark nozzles for the game to
light, the class budget and the far mesh."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS, BUILD_ALONE, NEEDS_SOURCE, PEAK_MB
from tools.procgen.assets import narn_gquan as gquan
from tools.procgen.core import capital as cap
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Material, Mesh
from tools.procgen.core.image import read_png
from tools.procgen.parts import narn_gquan_far as far
from tools.procgen.parts import narn_gquan_hull as hull
from tools.procgen.parts import narn_gquan_source as source
from tools.procgen.tests import bay_interiors, crossing_checks
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds, assert_walls_inside, glb_triangles
from tools.refview import compare, hull_gates

TEST_OPTIONS = {"atlas_px": 1024, "detail_px": 128, "spacing": 8.0}
LENGTH_M, SPAN_M, HEIGHT_M = 1200.0, 754.3, 164.7
PAIRED = ("engine", "prow", "arm", "quarter")
SECTIONS = ("bow", "magazine", "core", "bridge", "reactor", "engine_top", *(f"{name}_{side}" for name in PAIRED for side in "rl"))
MIN_IOU, CONTROL_MARGIN = 0.94, 0.05
HALL_DEPTH_M = 136.4
FRAZI_M = (11.0, 4.6, 22.0)  # at the size it is to be rebuilt to
BEAM_HALF_M = 2.0


def soup(tris: np.ndarray) -> Mesh:
    """Triangles as a mesh the scans read."""
    return Mesh(tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), np.zeros(len(tris), dtype=int), (Material("gray", (0.5, 0.5, 0.5)),))


class GquanBuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / gquan.ASSET_ID
        gquan.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.mesh = cls.manifest["pieces"][cap.HULL_PIECE]["mesh"]
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))
        cls.weapons = {w["name"]: w for w in cls.hp["weapons"]}

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def drawn(self) -> tuple[np.ndarray, np.ndarray]:
        """The halls' faces and the rest of the hull's, as the game loads them."""
        inner, outer = (glb_triangles(self.dir / self.mesh[k]) for k in ("interior_file", "file"))
        return inner, outer

    def test_size_sections_and_collision(self) -> None:
        manifest_io.validate_manifest(self.manifest)
        for key, want in (("length", LENGTH_M), ("span", SPAN_M), ("height", HEIGHT_M)):
            self.assertAlmostEqual(self.manifest["dimensions_m"][key], want, delta=0.3, msg=key)
        self.assertEqual(sorted(s["name"] for s in self.manifest["sections"]), sorted(SECTIONS))
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.manifest["sections"]), 1.0, places=9)
        self.assertEqual({s["name"] for s in self.manifest["sections"] if s.get("blast_energy_j", 0.0) > 0.0}, {"reactor", "magazine"})
        self.assertGreater(self.manifest["collision"]["coverage"]["covered"], 0.99)

    def test_its_lasers_and_cannons_are_locked_ahead_and_built_to_the_loadout(self) -> None:
        self.assertEqual(loadout.problems(self.hp, loadout.read(), gquan.ASSET_ID), [])
        self.assertEqual({n: w["kind"] for n, w in self.weapons.items()},
                         {"laser_r": "beam", "laser_l": "beam", "cannon_r": "turret", "cannon_l": "turret", "mines_r": "mine", "mines_l": "mine"})  # fmt: skip
        ahead = [w for n, w in self.weapons.items() if not n.startswith("mines")]
        self.assertEqual({(tuple(w["forward"]), w.get("arc_deg", w.get("traverse_deg"))) for w in ahead}, {((0.0, 0.0, -1.0), 0.0)})
        mines = [w for n, w in self.weapons.items() if n.startswith("mines")]
        self.assertEqual({tuple(w["forward"]) for w in mines}, {(0.0, 0.0, 1.0)}, "the mines leave astern")
        aft = float(self.drawn()[1][..., 2].max())
        for w in mines:
            self.assertAlmostEqual(w["position"][2], aft, delta=0.5, msg="from the ship's hindmost point")
            for e in self.hp["engines"]:
                self.assertGreater(abs(w["position"][0] - e["position"][0]), e["radius_m"] + 10.0, f"{w['name']} is clear of {e['name']}'s exhaust")
        self.assertEqual({w["barrels"] for w in ahead if w["kind"] == "turret"}, {2}, "2 of the 9 barrels in each wingtip pod fire")
        crossing_checks.check(self, self.dir, self.manifest, self.hp, [w["name"] for w in ahead], ())
        self.assertEqual(hull_gates.doubled_seats(self.hp), [])
        self.assertEqual(hull_gates.mounts_on_marks(self.hp), [])

    def test_two_halls_of_twelve_open_and_clear(self) -> None:
        bays = {b["name"]: b for b in self.hp["bays"]}
        self.assertEqual({n: (b["craft"], b["capacity"], tuple(b["forward"])) for n, b in bays.items()},
                         {f"bay_{n}": ("narn_frazi", 12, (0.0, 0.0, -1.0)) for n in ("low", "top")})  # fmt: skip
        self.assertEqual({n: b["break_up"] for n, b in bays.items()}, {"bay_low": -1.0, "bay_top": 1.0}, "up from the upper, down from the lower")
        bay_interiors.check(self, self.dir, self.manifest, self.hp, 2)
        inner, outer = self.drawn()
        for name, bay in bays.items():
            self.assertEqual(hull_gates.hall_strays(outer, bay), 0, name)
            lane = {**bay, "mouth_m": [14.0, bay["mouth_m"][1]]}  # between the cradles the craft stand in
            self.assertAlmostEqual(hull_gates.hall_depth(np.concatenate([inner, outer]), lane), HALL_DEPTH_M, delta=1.0, msg=name)

    def test_a_craft_leaves_each_hall_clear_of_the_hull_and_off_the_lasers_height(self) -> None:
        inner, outer = self.drawn()
        faces = np.concatenate([inner, outer])
        beam_y = self.weapons["laser_r"]["position"][1]
        for bay in self.hp["bays"]:
            mouth_y = bay["exit"][1] + bay["mouth_m"][1] / 6.0
            lane_y, mouth_z = mouth_y + bay["berth_height_m"][0], bay["exit"][2]
            half = np.array(FRAZI_M) / 2.0
            lo, hi = np.array([-half[0], lane_y - half[1], mouth_z - 200.0]), np.array([half[0], lane_y + half[1], mouth_z + bay["berth_run_m"][0] + half[2]])
            inside = np.all((faces.max(axis=1) > lo) & (faces.min(axis=1) < hi), axis=1)
            self.assertEqual(int(inside.sum()), 0, f"{bay['name']}: nothing of the hull in the lane")
            self.assertGreater(bay["break_up"] * (lane_y - beam_y) - half[1] - BEAM_HALF_M, 5.0, f"{bay['name']}: on its own side of the beams from the start")

    def test_three_nozzles_push_evenly_and_hold_no_light_of_their_own(self) -> None:
        engines = {e["name"]: e for e in self.hp["engines"]}
        self.assertEqual({n: e["share"] for n, e in engines.items()}, {"engine_top": 0.34, "engine_r": 0.33, "engine_l": 0.33})
        self.assertTrue(all(tuple(e["exhaust"]) == (0.0, 0.0, 1.0) and e["throat"]["depth_m"] > 0.0 for e in engines.values()))
        self.assertEqual(hull_gates.painted_engine_light(self.dir, self.hp), {})

    def test_inside_the_capital_budget_with_a_far_mesh_that_holds(self) -> None:
        budget = self.manifest["budget"]
        self.assertEqual(budget["class"], "capital")
        self.assertEqual(over_budget("capital", budget["triangles"], texture_mb([gquan.ATLAS_PX], 1024), low_set_mb([gquan.ATLAS_PX], 1024)), [])
        assert_far_mesh_holds(self, self.dir, self.mesh, self.hp["length_m"])

    def test_the_far_mesh_is_matte_and_has_no_wedge_for_the_barrels(self) -> None:
        (lod,) = self.mesh["lods"]
        orm = read_png(self.dir / lod["surfaces"][0]["orm"]) / 255.0
        self.assertGreater(orm[..., 1].min(), far.ROUGHNESS - 0.01)
        self.assertLess(orm[..., 2].max(), far.METALLIC + 0.01)
        ahead = self.weapons["cannon_r"]["position"][2] + 55.0  # of the pods' own noses
        for name, tris, there in (("near", self.drawn()[1], True), ("far", glb_triangles(self.dir / lod["file"]), False)):
            out = (np.abs(tris[..., 0]) > 360.0) & (tris[..., 2] < ahead)
            self.assertEqual(bool(out.any()), there, name)

    def test_the_walls_at_the_cuts_stand_inside_the_hull(self) -> None:
        assert_walls_inside(self, self.dir, cap.all_modules(gquan.spec()))

    def test_the_files_the_game_draws_do_not_flicker(self) -> None:
        near = list(zip(("interior_file", "file"), map(soup, self.drawn()), strict=True))
        far = [(lod["file"], soup(glb_triangles(self.dir / lod["file"]))) for lod in self.mesh["lods"]]
        self.assertEqual(hull_gates.flicker_scan({"LOD0": near, "far": far}), {"LOD0": [], "far": []})


class GquanLayoutTests(unittest.TestCase):
    def test_the_spec_has_no_problems(self) -> None:
        self.assertEqual(cap.problems(gquan.spec()), [])

    def test_the_outline_is_the_source_models_and_a_wrong_hull_fails(self) -> None:
        tris, shells = source.reference()
        model = tris[np.isin(shells, [e["id"] for e in source.entries()])]
        drawn = [(e["name"], p[..., :3]) for e, p in source.drawn()]
        extra = [p[..., :3] * side for side in ((1.0, 1.0, 1.0), (-1.0, 1.0, 1.0)) for _, p in hull.cap()]
        score = lambda *without: compare.compare_shapes(model, np.concatenate([p for n, p in drawn if n not in without] + extra), gquan.LENGTH_M)  # noqa: E731
        whole = score()
        for view, s in whole.views.items():
            self.assertGreaterEqual(s.iou, MIN_IOU, view)
        for side, ratio in whole.ratios.items():
            self.assertAlmostEqual(ratio, 1.0, delta=0.01, msg=side)
        for view, missing in {"side": ("pod", "strut"), "front": ("strut",), "top": ("wing",)}.items():
            self.assertLess(score(*missing).views[view].iou, whole.views[view].iou - CONTROL_MARGIN, f"the {view} view must see what is missing")

    def test_registered_and_its_source_is_fetched(self) -> None:
        self.assertEqual(source.missing(), "", "the model is in git under LFS: CI's jobs fetch it")
        self.assertIs(ASSETS[gquan.ASSET_ID], gquan.build)
        self.assertIn(gquan.ASSET_ID, BUILD_ALONE, "a 4 096 px atlas: built alone")
        self.assertIn(gquan.ASSET_ID, PEAK_MB)
        self.assertIs(NEEDS_SOURCE[gquan.ASSET_ID], gquan.missing)


if __name__ == "__main__":
    unittest.main()
