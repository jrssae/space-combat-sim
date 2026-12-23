"""``centauri_primus`` (1 670 m): the Primus-class battlecruiser on the capital framework, drawn with its source model's own faces (under
Git LFS; docs/assets-capital/ships/centauri_primus.md), as built: files, size, sections, the eight turrets that turn all the way round,
the docking bay with its two berths and the way in for both craft, the engines and lights, the grooves flagged to fade, collision coverage,
the class budget, and no flicker on the files the game draws. The hull before it is built is ``test_centauri_primus_layout.py``'s: apart, so
the two run side by side."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import centauri_primus as primus
from tools.procgen.core import capital as cap
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Material, Mesh
from tools.procgen.core.glb import read_glb
from tools.procgen.parts import centauri_primus_guns as guns
from tools.procgen.parts import centauri_primus_hull as hull
from tools.procgen.parts import centauri_primus_marks as marks
from tools.procgen.parts import centauri_primus_source as source
from tools.procgen.styles.centauri_primus import COAT, GROOVE_M
from tools.procgen.tests import bay_interiors
from tools.procgen.tests import convex_gap as cg
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds, glb_triangles
from tools.refview import centauri_primus_guns as found
from tools.refview import hull_gates

TEST_OPTIONS = {"atlas_px": 1024, "detail_px": 128, "spacing": 4.0}
SECTIONS = ("bridge", "bay", "core", "reactor", "prong_r", "prong_l", "wing_r", "wing_l", "engine_r", "engine_l")
LENGTH_M, SPAN_M, HEIGHT_M = 1670.0, 935.1, 299.3  # the source model's box
SHAPES = 300  # the hull's collision shapes, all sections
BAY_DEPTH_M = 172.5
CRAFT_DIR = Path(__file__).resolve().parents[3] / "assets" / "generated"
OFF_LANE = [(dx, dy, roll) for dx in (-0.75, 0.75) for dy in (-0.75, 0.75) for roll in (-2.0, 2.0)]


def soup(tris: np.ndarray) -> Mesh:
    """Triangles as a mesh the scans read."""
    return Mesh(tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), np.zeros(len(tris), dtype=int), (Material("gray", (0.5, 0.5, 0.5)),))


class PrimusBuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / primus.ASSET_ID
        cls.out = primus.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))
        cls.offset = np.array(cls.manifest["centroid_offset"])
        cls.weapons = {w["name"]: w for w in cls.hp["weapons"]}

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def authored(self, point: list[float]) -> np.ndarray:
        """A built point in the generator's frame (the prongs' tips at z 0, the middle plane at y 0)."""
        return np.array(point) + self.offset

    def test_built_and_covered(self) -> None:
        self.assertEqual(self.out.warnings, (), "the collision covers the hull")
        manifest_io.validate_manifest(self.manifest)
        cover = self.manifest["collision"]["coverage"]
        self.assertEqual((cover["covered"], cover["within_reach"]), (1.0, 1.0))
        counts = [len(p["shapes"]) for p in self.manifest["collision"]["pieces"]]
        self.assertLessEqual(max(counts), 64, "the capital standard of 64 shapes a section")
        self.assertLessEqual(sum(counts), SHAPES)

    def test_size_and_frame(self) -> None:
        dims = self.manifest["dimensions_m"]
        self.assertAlmostEqual(dims["length"], LENGTH_M, delta=0.5)
        self.assertAlmostEqual(dims["span"], SPAN_M, delta=1.0)
        self.assertAlmostEqual(dims["height"], HEIGHT_M, delta=1.0)
        self.assertAlmostEqual(self.authored(self.manifest["aabb_min"])[2], 0.0, delta=0.5, msg="the prongs point to -z")

    def test_the_sections_and_the_one_piece(self) -> None:
        self.assertEqual(sorted(s["name"] for s in self.manifest["sections"]), sorted(SECTIONS))
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.manifest["sections"]), 1.0, places=9)
        self.assertEqual([s["name"] for s in self.manifest["sections"] if s.get("blast_energy_j", 0.0) > 0.0], ["reactor"])
        self.assertEqual(list(self.manifest["pieces"]), [cap.HULL_PIECE])

    def test_the_render_sections_join_without_a_step(self) -> None:
        listed = self.manifest["pieces"][cap.HULL_PIECE]["mesh"]["sections"]
        self.assertEqual([s["name"] for s in listed], list(primus.HULL_SLICES))
        self.assertEqual(hull_gates.section_joins(listed), [])
        drawn = [(s["name"], soup(glb_triangles(self.dir / s["file"]))) for s in listed]
        self.assertEqual(hull_gates.cut_plane_flicker(drawn, [z - self.offset[2] for z in primus.HULL_SLICE_Z]), [])

    def test_eight_twin_turrets_that_turn_all_the_way_round(self) -> None:
        self.assertEqual(sorted(self.weapons), sorted(guns.mount_name(k, up, s) for k in guns.KINDS for up in (1, -1) for s in "rl"))
        for name, w in self.weapons.items():
            kind = guns.BIG if guns.BIG in name else guns.SMALL
            tilt = [-6.0, 24.0] if kind == guns.BIG else [-7.0, 38.0]
            self.assertEqual((w["rig"], w["barrels"], w["weapon"]), (guns.KINDS[kind].rig, 2, guns.KINDS[kind].weapon), name)
            self.assertEqual((w["arc"]["from_deg"], w["arc"]["to_deg"], w["arc"]["rest_deg"], w["arc"]["tilt_deg"]), (-180.0, 180.0, 0.0, tilt), name)
            up = 1.0 if "_top_" in name else -1.0
            self.assertEqual((w["forward"], w["rig_up"]), ([0.0, 0.0, -1.0], [0.0, up, 0.0]), f"{name} rests dead ahead, its tilt away from the hull")
            twin = self.weapons[name[:-1] + ("l" if name.endswith("r") else "r")]
            np.testing.assert_allclose(self.authored(w["position"]) * (-1.0, 1.0, 1.0), self.authored(twin["position"]), atol=0.01)
        self.assertNotIn("turret", {k for m in primus.modules() for k in m.name.split("_")}, "the hull draws none of them")

    def test_every_turret_stands_where_the_model_has_it(self) -> None:
        for t in found.turrets():
            near = min(np.linalg.norm(self.authored(w["position"]) - (t.pivot[0], t.up * abs(t.pin[1]), t.pivot[2])) for w in self.weapons.values())
            self.assertLess(near, 0.05, f"turret {t.number}")
        self.assertEqual(hull_gates.mounts_off_seats(self.hp), [])
        self.assertEqual(hull_gates.doubled_seats(self.hp), [])
        self.assertEqual(hull_gates.mounts_on_marks(self.hp), [])

    def test_the_docking_bay_is_open_with_a_berth_for_each_craft(self) -> None:
        self.assertEqual(len(self.hp["bays"]), 1)
        bay = self.hp["bays"][0]
        self.assertTrue(bay["visitors_only"] and bay["visitors"], "none of its own craft: no fighters, no launch bay")
        self.assertEqual((bay["capacity"], bay["berths"], bay["berth_craft"]), (2, 2, ["centauri_brezebel", "centauri_shuttle"]))
        self.assertAlmostEqual(bay["depth_m"], BAY_DEPTH_M, delta=0.01)
        np.testing.assert_allclose(bay["forward"], (0.0, 0.0, -1.0), atol=1e-6)
        self.assertLess(bay["berth_across_m"][0], 0.0, "the bigger craft to port")
        bay_interiors.check(self, self.dir, self.manifest, self.hp, 1)
        inner, outer = (glb_triangles(self.dir / self.manifest["mesh"][k]) for k in ("interior_file", "file"))
        self.assertEqual(hull_gates.hall_strays(outer, bay), 0)
        self.assertAlmostEqual(hull_gates.hall_depth(np.concatenate([inner, outer]), bay), BAY_DEPTH_M, delta=1.0)
        self.assertEqual([light["role"] for light in self.hp["lights"] if light["name"] == "bay_dock_light"], ["bay"])

    def test_both_craft_fly_straight_in_clear_of_the_hull(self) -> None:
        """Each craft's own collision, swept from ahead of the prongs' tips to its berth on its line, and off it by 0.75 m and 2 degrees of
        roll, keeps clear of the ship's collision; at rest the two are clear of each other. The way in is straight, so the space a convex
        piece sweeps is the hull round it at both ends: no stretch of the way is skipped."""
        shapes = [(s["name"], cg.shape_points(s)) for p in self.manifest["collision"]["pieces"] for s in p["shapes"]]
        bay, rest = self.hp["bays"][0], []
        for k, berth in enumerate(hull.BAY_BERTHS):
            path = CRAFT_DIR / berth.craft / "hardpoints.json"
            if not path.exists():
                self.skipTest(f"{berth.craft} is not built")
            craft = cg.craft_body(path)
            lo, hi = craft.bounds()
            self.assertTrue(np.all(hi - lo <= np.array(berth.size) + 0.6), f"{berth.craft} is no bigger than its berth's box: {hi - lo}")
            middle = 0.5 * (lo + hi)
            at = np.array([bay["berth_across_m"][k], bay["berth_height_m"][k], hull.BAY_MOUTH_Z + bay["berth_run_m"][k]]) - self.offset
            rest.append(craft.moved(np.eye(3), at - middle))
            way = np.array([0.0, 0.0, at[2] + self.offset[2] + 60.0])
            low, high = at - way - (hi - lo) - 6.0, at + (hi - lo) + 6.0
            close = [(name, p) for name, p in shapes if (p.max(axis=0) >= low).all() and (p.min(axis=0) <= high).all()]
            self.assertTrue(close)
            lane = cg.Body(*zip(*close, strict=True))
            for off, least in [((0.0, 0.0, 0.0), 2.5), *((o, 1.0) for o in OFF_LANE)]:
                axes = cg.rolled(np.eye(3), off[2])
                there = craft.moved(axes, at - axes @ middle + (off[0], off[1], 0.0))
                swept = cg.Body(there.names, [np.concatenate([p, p - way]) for p in there.corners])
                room, pair = cg.gap(swept, lane)
                self.assertGreaterEqual(room, least, f"{berth.craft} {off}: {pair}")
                if not any(off):
                    self.assertLess(cg.gap(swept.moved(np.eye(3), (0.0, 4.0, 0.0)), lane)[0], least, "a craft 4 m too high comes too near the roof")
        self.assertGreaterEqual(cg.gap(*rest)[0], 5.0, "side by side")

    def test_engines_and_lights(self) -> None:
        self.assertEqual(sorted(e["name"] for e in self.hp["engines"]), sorted(f"{n}_{s}" for n in hull.ENGINES for s in "lr"))
        self.assertAlmostEqual(sum(e["share"] for e in self.hp["engines"]), 1.0)
        lights = {light["name"]: light for light in self.hp["lights"]}
        for e in self.hp["engines"]:
            np.testing.assert_allclose(e["thrust"], (0.0, 0.0, -1.0), atol=1e-6, err_msg="all four push it ahead")
            half_h = hull.ENGINES[e["name"][:-2]][4]
            for ball in ("glow", "heart", "haze"):
                light = lights[f"{ball}_{e['name']}"]
                self.assertAlmostEqual(light["position"][2] - e["position"][2], marks.GLOW_AFT * half_h, places=2)
                if ball != "haze":
                    self.assertGreater(light["radius_m"], 0.9 * marks.GLOW_AFT * half_h, "it touches the nozzle, seen from the side")
                    self.assertLess(light["radius_m"], 0.6 * half_h, "and clears the throat's rim, seen from astern")
        self.assertFalse([k for k in self.hp if k in ("rcs", "retro") and self.hp[k]], "a gravimetric drive: no side or retro nozzles")

    def test_its_own_jump_point_stands_ahead_of_the_prongs_with_room_all_round(self) -> None:
        jump = self.hp["jump_point"]
        self.assertGreater(jump["mouth_radius_m"], 0.5 * np.hypot(SPAN_M, HEIGHT_M) + 100.0, "the mouth clears the wings")
        self.assertAlmostEqual(self.manifest["aabb_min"][2] - jump["position"][2], 2000.0, delta=1.0, msg="2 km ahead of the prongs' tips")

    def test_inside_the_capital_budget_with_a_low_set_and_a_far_mesh(self) -> None:
        budget, mesh = self.manifest["budget"], self.manifest["mesh"]
        self.assertEqual(budget["class"], "capital")
        self.assertEqual(over_budget("capital", budget["triangles"], texture_mb([primus.ATLAS_PX], 1024), low_set_mb([primus.ATLAS_PX], 1024)), [])
        assert_far_mesh_holds(self, self.dir, mesh, self.hp["length_m"])
        self.assertTrue(all(s["coat"] == COAT for s in mesh["surfaces"]))

    def test_the_huds_wireframe_has_a_mesh_of_the_hulls_large_shapes(self) -> None:
        wire = self.manifest["mesh"]["wire"]
        self.assertEqual(self.manifest["pieces"][cap.HULL_PIECE]["mesh"]["wire"], wire)
        self.assertIn(self.dir / wire["file"], [Path(p) for p in self.out.files])
        drawn = glb_triangles(self.dir / wire["file"])
        self.assertEqual(len(drawn), wire["triangles"])
        lo, hi = drawn.min(axis=(0, 1)), drawn.max(axis=(0, 1))
        np.testing.assert_allclose(lo[[0, 2]], np.array(self.manifest["aabb_min"])[[0, 2]], atol=12.0, err_msg="from wing to wing and to the prongs' tips")
        np.testing.assert_allclose(hi[[0, 2]], np.array(self.manifest["aabb_max"])[[0, 2]], atol=12.0, err_msg="and to the tail's")

    def test_the_prongs_grooves_are_flagged_to_fade_from_afar(self) -> None:
        mesh = self.manifest["mesh"]
        self.assertEqual({s["edge_band"]["line_m"] for s in mesh["surfaces"] if not s["blend"]}, {GROOVE_M})
        drawn = [p for s in mesh["sections"] for p in read_glb(self.dir / s["file"]).primitives if p.colors is not None]
        places = np.concatenate([p.positions[p.colors[:, 3] < 0.5] for p in drawn])
        across = np.abs(places[:, 0])
        want = np.concatenate([s[..., :3].reshape(-1, 3) for e, s in source.drawn() if e["name"] == "groove"])
        self.assertAlmostEqual(across.min(), np.abs(want[:, 0]).min(), delta=0.1)
        self.assertAlmostEqual(across.max(), np.abs(want[:, 0]).max(), delta=0.1)
        self.assertTrue(any((p.colors[:, 3] > 0.5).any() for p in drawn), "and the rest of the hull is not")

    def test_the_files_the_game_draws_do_not_flicker(self) -> None:
        mesh = self.manifest["mesh"]
        near = [(k, soup(glb_triangles(self.dir / mesh[k]))) for k in ("file", "interior_file")]
        far = [(lod["file"], soup(glb_triangles(self.dir / lod["file"]))) for lod in mesh["lods"]]
        self.assertTrue(far)
        self.assertEqual(hull_gates.flicker_scan({"LOD0": near, "far": far}), {"LOD0": [], "far": []})


if __name__ == "__main__":
    unittest.main()
