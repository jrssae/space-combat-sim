"""``drazi_stormfalcon`` (820 m): the Drazi heavy cruiser and carrier on the capital framework, drawn with its source model's own faces (under
Git LFS; docs/assets-capital/ships/drazi_stormfalcon.md): every shell closed, the bay cut into the closed bow, its outline the model's beside
hulls that must fail it, and as built its size, sections, the nine guns locked ahead, the bay and its lanes, eight dark nozzles, the class
budget and the far mesh."""

from __future__ import annotations

import json
import unittest

import numpy as np

from tools.procgen.assets import ASSETS, BUILD_ALONE, NEEDS_SOURCE, PEAK_MB
from tools.procgen.assets import drazi_stormfalcon as falcon
from tools.procgen.core import capital as cap
from tools.procgen.core import loadout, shell_close
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.core.geometry import Material, Mesh
from tools.procgen.parts import drazi_stormfalcon_bay as bay
from tools.procgen.parts import drazi_stormfalcon_hull as hull
from tools.procgen.parts import drazi_stormfalcon_source as source
from tools.procgen.styles.drazi_stormfalcon import ENAMEL, GLINT, ROUGHNESS, SKIN, drazi_stormfalcon
from tools.procgen.tests import bay_interiors, beam_checks, crossing_checks
from tools.procgen.tests.build_cache import shared_build
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds, glb_triangles
from tools.refview import compare, hull_gates

TEST_OPTIONS = {"atlas_px": 2048, "detail_px": 128, "spacing": 8.0}  # its charts do not fit a smaller sheet
LENGTH_M, SPAN_M, HEIGHT_M = 820.0, 706.0, 200.2
SECTIONS = ("bow", "core", "spine", "waist", "keel", "bulb", *(f"{name}_{side}" for name in ("wing", "gun_pod", "outer_pod") for side in "rl"))
LOCKED = ("solar_cannon", *(f"{gun}_{at}_{side}" for gun in ("heavy", "plasma") for at in ("top", "low") for side in "rl"))
MIN_IOU, CONTROL_MARGIN = 0.98, 0.05
LANE_OUT_M = 260.0  # how far ahead of the mouth a craft's lane is held clear: past the ship's own bow


def soup(tris: np.ndarray) -> Mesh:
    """Triangles as a mesh the scans read."""
    return Mesh(tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), np.zeros(len(tris), dtype=int), (Material("gray", (0.5, 0.5, 0.5)),))


def in_lane(faces: np.ndarray, at: dict, across: float, grow_m: float = 0.0) -> int:
    """How many faces reach into the box a Sky Serpent sweeps from its berth to ``LANE_OUT_M`` past the mouth, ``grow_m`` wider all round."""
    up, out = np.array(at["up"]), np.array(at["forward"])
    axes = np.stack([np.cross(up, out), up, out])
    mouth = np.array(at["exit"]) + up * at["mouth_m"][1] / 6.0
    f, half = (faces - mouth) @ axes.T, np.array(bay.CRAFT_M) / 2.0 + grow_m
    lo = np.array([across - half[0], at["berth_height_m"][0] - half[1], -at["berth_run_m"][0] - half[2]])
    hi = np.array([across + half[0], at["berth_height_m"][0] + half[1], LANE_OUT_M])
    return int(np.all((f.max(axis=1) > lo) & (f.min(axis=1) < hi), axis=1).sum())


class StormfalconBuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.dir = shared_build(falcon.ASSET_ID, falcon.build, options=TEST_OPTIONS).out_dir
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.mesh = cls.manifest["pieces"][cap.HULL_PIECE]["mesh"]
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))
        cls.weapons = {w["name"]: w for w in cls.hp["weapons"]}
        cls.inner, cls.outer = (glb_triangles(cls.dir / cls.mesh[k]) for k in ("interior_file", "file"))

    def test_size_sections_and_collision(self) -> None:
        manifest_io.validate_manifest(self.manifest)
        for key, want in (("length", LENGTH_M), ("span", SPAN_M), ("height", HEIGHT_M)):
            self.assertAlmostEqual(self.manifest["dimensions_m"][key], want, delta=0.3, msg=key)
        self.assertEqual(sorted(s["name"] for s in self.manifest["sections"]), sorted(SECTIONS))
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.manifest["sections"]), 1.0, places=9)
        self.assertEqual({s["name"] for s in self.manifest["sections"] if s.get("blast_energy_j", 0.0) > 0.0}, {"bulb"})
        self.assertGreater(self.manifest["collision"]["coverage"]["covered"], 0.99)

    def test_the_models_guns_are_locked_ahead_and_built_to_the_loadout(self) -> None:
        self.assertEqual(loadout.problems(self.hp, loadout.read(), falcon.ASSET_ID), [])
        ahead = {n: w for n, w in self.weapons.items() if w["kind"] != "interceptor"}
        self.assertEqual(sorted(ahead), sorted(LOCKED))
        self.assertEqual({(tuple(w["forward"]), w.get("arc_deg", w.get("traverse_deg"))) for w in ahead.values()}, {((0.0, 0.0, -1.0), 0.0)})
        self.assertEqual({w["section"] for w in ahead.values()}, {"spine", "bow", "gun_pod_r", "gun_pod_l"})
        crossing_checks.check(self, self.dir, self.manifest, self.hp, list(ahead), ())
        self.assertEqual(hull_gates.mounts_off_seats(self.hp, ("beam", "turret", "interceptor"), 0.15), [])
        self.assertEqual(hull_gates.doubled_seats(self.hp), [])

    def test_the_ball_under_the_waist_is_its_one_interceptor(self) -> None:
        (ball,) = [w for w in self.weapons.values() if w["kind"] == "interceptor"]
        self.assertEqual((ball["section"], tuple(ball["up"])), ("keel", (0.0, -1.0, 0.0)))
        self.assertAlmostEqual(ball["position"][0], 0.0, places=6)

    def test_one_bay_of_thirteen_with_three_lanes_clear_of_the_hull(self) -> None:
        (at,) = self.hp["bays"]
        self.assertEqual((at["craft"], at["capacity"], at["break_up"], at["section"]), ("drazi_sky_serpent", 13, -1.0, "bow"))
        self.assertLess(at["forward"][1], -0.3, "down from under the bow")
        self.assertLess(at["forward"][2], -0.8, "and ahead")
        bay_interiors.check(self, self.dir, self.manifest, self.hp, 1)
        faces = np.concatenate([self.inner, self.outer])
        self.assertEqual(hull_gates.hall_strays(self.outer, at), 0)
        for across in at["berth_across_m"]:
            self.assertEqual(in_lane(faces, at, across), 0, f"nothing of the ship in the lane at {across}")
        self.assertGreater(in_lane(faces, at, 0.0, 20.0), 0, "a craft too big for the bay is seen to touch it")

    def test_its_twelve_collar_discs_are_jets_that_blow_out_of_the_collars(self) -> None:
        jets = self.hp["jets"]
        self.assertEqual({s: sum(j["section"] == s for j in jets) for s in ("outer_pod_r", "outer_pod_l")}, {"outer_pod_r": 6, "outer_pod_l": 6})
        for side in ("outer_pod_r", "outer_pod_l"):
            own = [j for j in jets if j["section"] == side]
            middle = np.mean([j["position"] for j in own], axis=0)
            for jet in own:
                self.assertGreater(float(np.dot(np.array(jet["position"]) - middle, jet["exhaust"])), 10.0, "outward")
        np.testing.assert_allclose(np.sum([j["thrust"] for j in jets], axis=0), 0.0, atol=1e-6)

    def test_eight_nozzles_push_evenly_and_hold_no_light_of_their_own(self) -> None:
        engines = self.hp["engines"]
        self.assertEqual((len(engines), {e["share"] for e in engines}), (8, {0.125}))
        self.assertTrue(all(tuple(e["exhaust"]) == (0.0, 0.0, 1.0) and e["throat"]["depth_m"] > 0.0 for e in engines))
        self.assertAlmostEqual(sum(e["position"][0] for e in engines), 0.0, places=2)
        self.assertEqual({e["section"] for e in engines}, {"gun_pod_r", "gun_pod_l", "outer_pod_r", "outer_pod_l"})
        self.assertEqual(hull_gates.painted_engine_light(self.dir, self.hp), {})

    def test_inside_the_capital_budget_with_a_far_mesh_that_holds(self) -> None:
        budget = self.manifest["budget"]
        self.assertEqual(budget["class"], "capital")
        self.assertEqual(over_budget("capital", budget["triangles"], texture_mb([falcon.ATLAS_PX], 1024), low_set_mb([falcon.ATLAS_PX], 1024)), [])
        assert_far_mesh_holds(self, self.dir, self.mesh, self.hp["length_m"])

    def test_the_files_the_game_draws_do_not_flicker(self) -> None:
        near = list(zip(("interior_file", "file"), map(soup, (self.inner, self.outer)), strict=True))
        far = [(lod["file"], soup(glb_triangles(self.dir / lod["file"]))) for lod in self.mesh["lods"]]
        self.assertEqual(hull_gates.flicker_scan({"LOD0": near, "far": far}), {"LOD0": [], "far": []})


class StormfalconLayoutTests(unittest.TestCase):
    def test_the_spec_has_no_problems(self) -> None:
        self.assertEqual(cap.problems(falcon.spec()), [])

    def test_its_beam_starts_on_the_hull(self) -> None:
        self.assertEqual(beam_checks.check(self, falcon.ASSET_ID, cap.all_modules(falcon.spec())), 1)

    def test_every_shell_is_closed_and_so_is_the_bow_with_its_bay(self) -> None:
        for entry, shell in source.flat_shells():
            self.assertEqual(shell_close.open_edges(shell), 0, f"{entry['part']} {entry['id']}")
            if entry["part"] == "fore_hull":
                cut = bay.cut(shell)
                self.assertEqual(shell_close.open_edges(cut), 0, "the hall is sewn into the bow")
                self.assertGreater(int(bay.in_hall(cut.mean(axis=1)).sum()), 4, "and there is a hall")
        volume = lambda t: float(np.einsum("ij,ij->", t[:, 0] - t[0, 0], np.cross(t[:, 1] - t[0, 0], t[:, 2] - t[0, 0])))  # noqa: E731
        self.assertTrue(all(volume(shell) > 0.0 for _, shell in source.flat_shells()), "each looks out")
        self.assertTrue(all(volume(tris) > 0.0 for _, tris in bay.fittings()), "and so does what stands in the hall")

    def test_the_outline_is_the_source_models_and_a_wrong_hull_fails(self) -> None:
        model = source.reference()[0]
        faces = {m.part.name: m.part.mesh.vertices[m.part.mesh.faces] for m in cap.all_modules(falcon.spec())}
        score = lambda *without: compare.compare_shapes(model, np.concatenate([f for n, f in faces.items() if n not in without]), hull.LENGTH_M)  # noqa: E731
        whole = score()
        for view, s in whole.views.items():
            self.assertGreaterEqual(s.iou, MIN_IOU, view)
        for side, ratio in whole.ratios.items():
            self.assertAlmostEqual(ratio, 1.0, delta=0.01, msg=side)
        for view, missing in {"side": ("bulb", "bulb_frame", "cage"), "front": ("wing_r",), "top": ("wing_r",)}.items():
            self.assertLess(score(*missing).views[view].iou, MIN_IOU - CONTROL_MARGIN, f"the {view} view must see what is missing")

    def test_its_plating_is_satin_plate_by_plate_and_does_not_flare_edge_on(self) -> None:
        look = drazi_stormfalcon()
        rough = {role: look.style.materials[role].roughness_value for role in ("hull", "pod", "cage", "band", "spine")}
        self.assertEqual(rough, {"hull": ROUGHNESS, "pod": ROUGHNESS, "cage": ROUGHNESS, "band": ENAMEL, "spine": ENAMEL})
        self.assertLess(ROUGHNESS, 0.6, "a dull hull shows no light along its curves")
        self.assertGreater(SKIN.sheen, 0.08, "one plate shines a little more than the next")
        self.assertEqual(look.surface["glint"], GLINT)
        self.assertGreater(GLINT["grazing_rough"], 0.8)

    def test_registered_and_its_source_is_fetched(self) -> None:
        self.assertEqual(source.missing(), "", "the model is in git under LFS: CI's jobs fetch it")
        self.assertIs(ASSETS[falcon.ASSET_ID], falcon.build)
        self.assertIn(falcon.ASSET_ID, BUILD_ALONE, "a 4 096 px atlas: built alone")
        self.assertIn(falcon.ASSET_ID, PEAK_MB)
        self.assertIs(NEEDS_SOURCE[falcon.ASSET_ID], falcon.missing)


if __name__ == "__main__":
    unittest.main()
