"""``brakiri_avioki`` (1 000 m): the Brakiri Avioki on the capital framework, drawn with its source model's own faces (under Git LFS;
docs/assets-capital/ships/brakiri_avioki.md). Files, size, sections, the guns on the model's own seats, the engines, its own jump point,
collision coverage, the class budget, the low set and the far mesh, the outline against the source model, no flicker, bleed or loose
part, the open loops, and the paint: one look, its courses, bands, emblem and lights."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS, NEEDS_SOURCE, PEAK_MB
from tools.procgen.assets import brakiri_avioki as avioki
from tools.procgen.core import capital as cap
from tools.procgen.core import collision as col
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.core.color import capture_albedo
from tools.procgen.core.context import BuildContext
from tools.procgen.parts import brakiri_avioki_hull as hull
from tools.procgen.parts import brakiri_avioki_paint as paint
from tools.procgen.parts import brakiri_avioki_source as source
from tools.procgen.parts import capital as cp
from tools.procgen.styles.brakiri_avioki import PAINT, avioki_style, coats
from tools.procgen.tests import crossing_checks
from tools.procgen.tests.budget_table import read_budgets
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds
from tools.refview import compare, hull_gates

TEST_OPTIONS = {"atlas_px": 1024, "detail_px": 128, "spacing": 6.0}  # the build itself samples every 3.3 m
SECTIONS = ("bow", "spine", "reactor", "ring", "fin_top", "fin_keel", "rail_r", "rail_l", "strut_r", "strut_l", "wing_r", "wing_l", "pod_r", "pod_l")
HEAVY_AT, LIGHT_AT = ((324.26, -61.85), (324.26, -46.82)), ((325.15, -69.70), (331.03, -43.41))  # the starboard barrels' pivots (x, y)
MIN_IOU = 0.97  # the model's own faces are drawn, so far above the fleet's 0.90
SIZE_M = (694.1, 1306.3, 1000.0)  # the model's box: across, tall, long
# Ways a fighter flies through the bow's loops, and the room (m) it has to every collision shape.
LOOPS = {"upper": ((-200.0, 225.0, 440.0), (200.0, 225.0, 440.0)), "lower": ((-200.0, 50.0, 440.0), (200.0, 50.0, 440.0))}
LOOP_ROOM_M = 30.0


class BrakiriAviokiBuild(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / avioki.ASSET_ID
        cls.out = avioki.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))
        cls.offset = np.array(cls.manifest["centroid_offset"])

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def authored(self, point: list[float]) -> np.ndarray:
        """A built point in the generator's frame (the bow at z 0)."""
        return np.array(point) + self.offset

    def test_built_and_covered(self) -> None:
        self.assertEqual(self.out.warnings, (), "the collision covers the hull")
        manifest_io.validate_manifest(self.manifest)
        cover = self.manifest["collision"]["coverage"]
        self.assertEqual((cover["covered"], cover["within_reach"]), (1.0, 1.0))
        self.assertLessEqual(sum(len(p["shapes"]) for p in self.manifest["collision"]["pieces"]), 110)

    def test_size_and_frame(self) -> None:
        dims = self.manifest["dimensions_m"]
        for got, want in zip((dims["span"], dims["height"], dims["length"]), SIZE_M, strict=True):
            self.assertAlmostEqual(got, want, delta=0.005 * want)  # the lamps stand out a little
        lo, hi = (self.authored(self.manifest[k]) for k in ("aabb_min", "aabb_max"))
        self.assertAlmostEqual(lo[2], 0.0, delta=0.2, msg="the bow points to -z")
        self.assertAlmostEqual(lo[0], -hi[0], places=2, msg="mirrored about the center line")

    def test_the_sections(self) -> None:
        self.assertEqual(tuple(s["name"] for s in self.manifest["sections"]), SECTIONS)
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.manifest["sections"]), 1.0, places=9)
        self.assertEqual([s["name"] for s in self.manifest["sections"] if s.get("blast_energy_j", 0.0) > 0.0], ["reactor"])
        self.assertEqual(sorted(c["name"] for c in self.hp["chunks"]), sorted(SECTIONS), "each breaks off on its own")
        self.assertEqual(list(self.manifest["pieces"]), [cap.HULL_PIECE], "nothing on it turns")

    def test_the_guns_stand_on_the_models_own_seats_in_the_pods(self) -> None:
        for weapon, places in ((hull.HEAVY_WEAPON, HEAVY_AT), (hull.LIGHT_WEAPON, LIGHT_AT)):
            guns = [w for w in self.hp["weapons"] if w["weapon"] == weapon]
            got = np.array(sorted(tuple(self.authored(w["position"])[:2]) for w in guns))
            np.testing.assert_allclose(got, sorted((s * x, y) for s in (-1.0, 1.0) for x, y in places), atol=0.01)
            for w in guns:
                self.assertEqual((w["kind"], w["barrels"], w["section"]), ("turret", 1, "pod_r" if w["position"][0] > 0.0 else "pod_l"))
        self.assertEqual((len(self.hp["weapons"]), len(self.hp["seats"])), (8, 8), "no other gun, no interceptor")
        self.assertEqual(hull_gates.mounts_off_seats(self.hp), [])
        self.assertEqual(hull_gates.doubled_seats(self.hp), [])
        self.assertEqual(self.hp["bays"], [], "the model shows no bay")

    def test_its_heavy_guns_cross_ahead_clear_of_its_own_hull(self) -> None:
        heavy = [w["name"] for w in self.hp["weapons"] if w["weapon"] == hull.HEAVY_WEAPON]
        self.assertEqual(len(heavy), 4)
        crossing_checks.check(self, self.dir, self.manifest, self.hp, heavy, limited=[n for n in heavy if "upper" in n])

    def test_an_engine_in_each_pod_the_lights_and_its_own_jump_point(self) -> None:
        self.assertEqual([(e["share"], e["exhaust"], e["section"]) for e in self.hp["engines"]], [(0.5, [0.0, 0.0, 1.0], s) for s in ("pod_r", "pod_l")])
        self.assertEqual(sorted(light["role"] for light in self.hp["lights"]), ["beacon", "port", "starboard", "top"])
        port = next(light for light in self.hp["lights"] if light["role"] == "port")
        self.assertLess(port["position"][0], -340.0, "red on the port pod")
        jump = self.hp["jump_point"]
        self.assertGreater(jump["mouth_radius_m"], 0.5 * SIZE_M[1] + 100.0, "the mouth clears the fins")
        self.assertGreater(self.manifest["aabb_min"][2] - jump["position"][2], jump["mouth_radius_m"], "well ahead of the bow")

    def test_inside_the_capital_budget_with_a_low_set_and_a_far_mesh(self) -> None:
        budget, mesh = self.manifest["budget"], self.manifest["mesh"]
        self.assertEqual(budget["class"], "capital")
        self.assertEqual(over_budget("capital", budget["triangles"], texture_mb([avioki.ATLAS_PX], 1024), low_set_mb([avioki.ATLAS_PX], 1024)), [])
        for file in mesh["surfaces"][0]["detail"]["low"].values():
            self.assertTrue((self.dir / file).is_file(), file)
        assert_far_mesh_holds(self, self.dir, mesh, self.hp["length_m"])

    def test_its_paint_and_its_lights_import_with_the_better_compression(self) -> None:
        for key in ("albedo", "emissive", "normal", "orm"):
            for name in (key, f"{key}_low"):
                sidecar = (self.dir / f"{avioki.ASSET_ID}_{name}.png.import").read_text(encoding="utf-8")
                self.assertEqual("compress/high_quality=true" in sidecar, key in avioki.FINE_MAPS, name)


class BrakiriAviokiLayout(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.modules = cp.with_twins(avioki.modules())
        cls.parts = [(m.name, m.part.mesh) for m in cls.modules]
        cls.points = [h for m in cls.modules for h in m.hardpoints]

    def test_the_model_sets_its_size_and_the_class_its_triangles(self) -> None:
        lamps = {m.name for m in avioki.light_modules()}
        own = np.concatenate([mesh.vertices for name, mesh in self.parts if name not in lamps])
        for got, want in zip(np.ptp(own, axis=0), SIZE_M, strict=True):
            self.assertAlmostEqual(float(got), want, delta=2.5)
        self.assertLessEqual(sum(len(mesh.faces) for _, mesh in self.parts), read_budgets()["capital"].triangles)

    def test_its_guns_are_the_barrels_the_model_shows(self) -> None:
        guns = [h for h in self.points if h.kind == cp.TURRET]
        heavy, light = ([g for g in guns if g.params["weapon"] == w] for w in (hull.HEAVY_WEAPON, hull.LIGHT_WEAPON))
        self.assertEqual((len(heavy), len(light), len(guns)), (4, 4, 8))
        self.assertTrue(all(g.params["traverse_deg"] == 0.0 for g in heavy), "the heavy ones are fixed ahead")
        self.assertTrue(all(g.params["traverse_deg"] == hull.SWING_DEG for g in light))
        # Along the edge of its swing a light gun never turns toward the heavy barrel beside it, which the axis leans away from.
        for gun in light:
            way, side = np.array(gun.forward), np.sign(gun.position[0])
            self.assertGreater(float(way[0]) * side, 0.0)
            self.assertAlmostEqual(float(np.degrees(np.arccos(-way[2]))), hull.LEAN_DEG, places=2)
            self.assertEqual(float(way[1]) > 0.0, "upper" in gun.name)
        seats = np.array([h.position for h in self.points if h.kind == cp.SEAT])
        self.assertTrue(all(np.linalg.norm(seats - np.array(g.position), axis=1).min() < 1e-6 for g in guns))

    def test_the_bow_loops_stay_open(self) -> None:
        shapes = [s for m in self.modules for s in m.shapes]
        for name, (a, b) in LOOPS.items():
            self.assertGreater(float(col.gaps(shapes, np.linspace(a, b, 100)).min()), LOOP_ROOM_M, name)

    def test_its_collision_hulls_fit_the_budget(self) -> None:
        for m in self.modules:
            col.check_budget(m.name, list(m.shapes), avioki.BUDGET)

    def test_it_is_one_hull_that_does_not_flicker(self) -> None:
        self.assertEqual(hull_gates.one_hull([mesh.vertices[mesh.faces] for _, mesh in self.parts]), [])
        self.assertEqual(hull_gates.flicker_scan({"LOD0": self.parts})["LOD0"], [])
        self.assertEqual(hull_gates.bleed_scan(self.parts), [])

    def test_the_outline_is_the_source_models(self) -> None:
        found = compare.compare_shapes(source.reference()[0], np.concatenate([mesh.vertices[mesh.faces] for _, mesh in self.parts]), SIZE_M[2])
        for view, score in found.views.items():
            self.assertGreaterEqual(score.iou, MIN_IOU, view)
        for side, ratio in found.ratios.items():
            self.assertAlmostEqual(ratio, 1.0, delta=0.01, msg=side)

    def test_the_same_hull_every_time(self) -> None:
        first = [m.part.mesh for m in self.modules]
        for cached in (avioki._drawn, source.reference, source.hull, source.details, hull.regions, hull._engine_floor):
            cached.cache_clear()
        for a, b in zip(first, [m.part.mesh for m in cp.with_twins(avioki.modules())], strict=True):
            np.testing.assert_array_equal(a.vertices, b.vertices)
            np.testing.assert_array_equal(a.faces, b.faces)

    def test_the_source_model_is_fetched(self) -> None:
        self.assertEqual(source.missing(), "", "the model is in git under LFS: CI's jobs fetch it")
        self.assertIn(avioki.ASSET_ID, ASSETS)
        self.assertIs(NEEDS_SOURCE[avioki.ASSET_ID], avioki.missing)
        self.assertIn(avioki.ASSET_ID, PEAK_MB)

    def test_a_file_lfs_has_not_fetched_is_named(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "model.stl"
            self.assertIn("not on this machine", source.missing(path))
            path.write_bytes(source.LFS_POINTER + b"v1\n")
            self.assertIn("git lfs pull", source.missing(path))

    def test_grey_green_plates_warm_yellow_bands_and_dark_guns(self) -> None:
        style = avioki_style().style
        hull_paint, gun = (np.array(style.material(role).albedo) for role in ("hull", "barrel"))
        yellow = np.array(coats()["yellow"])
        self.assertEqual(int(hull_paint.argmax()), 1, "grey-green")
        self.assertTrue(yellow[0] > yellow[1] > 3.0 * yellow[2], "a warm yellow")
        for role in ("barrel", "steel", "hull_dark"):
            self.assertLess(float(np.sum(style.material(role).albedo)), 0.7 * float(hull_paint.sum()), f"{role} is darker than the hull")
        seen, gain = PAINT["barrel"]
        np.testing.assert_allclose(gun, gain * np.array(capture_albedo(seen)))

    def test_the_lights_are_hot_in_the_middle_and_fade_out(self) -> None:
        floor = hull._engine_floor()
        x, y = hull.ENGINE_AT
        points = np.array([[x, y - 3.4, floor], [x + 5.0, y - 3.4, floor], [x + 9.0, y, floor + 8.0], [x + 14.0, y, floor]])
        red = hull.engine_glow(points, points)
        self.assertGreater(red[0], 2.0 * red[1])
        self.assertGreater(red[1], 2.0 * red[2])
        self.assertEqual(red[3], 0.0)
        np.testing.assert_array_equal(red, hull.engine_glow(points * (-1.0, 1.0, 1.0), points))

    def test_the_heavy_bores_are_dark_behind_a_lip_with_a_lamp_near_the_mouth(self) -> None:
        for key in hull.HEAVY:
            x, y, lip = hull._gun(key)["muzzle"]
            side = float(hull._gun(key)["radius"])
            wall = np.array([[x + side, y, lip + deep] for deep in (0.1, hull.BORE_DARK_M)])
            inward = np.tile((-1.0, 0.0, 0.0), (2, 1))
            np.testing.assert_allclose(hull.bore_shade(wall, inward), (0.0, 1.0))
            np.testing.assert_array_equal(hull.bore_shade(wall * (-1.0, 1.0, 1.0), inward), hull.bore_shade(wall, inward))
            outside = np.array([[x + 1.2 * side, y, lip + 2.0], [x, y, lip + 60.0]])
            self.assertEqual(float(np.maximum(hull.bore_shade(outside, inward), hull.bore_glow(outside, inward)).max()), 0.0)
            lamp = hull._lamp(key)[..., :3].reshape(-1, 3)
            top = lamp[np.argmin(lamp[:, 2])]
            self.assertGreater(float(hull.bore_glow(top[None], inward[:1])[0]), 0.95)
            # From 43 degrees off the axis the top of the dome is inside the mouth's circle.
            self.assertLess((top[2] - lip) * np.tan(np.radians(43.0)) + 0.5 * hull.LAMP_R_M, side)

    def test_the_engine_mouth_is_closed_all_round(self) -> None:
        soup, role = hull._engine(hull.regions()["pod_r"])
        walls = soup[role == "nozzle"][..., :3]
        mouth = walls[..., 2] > walls[..., 2].min() + 1.0  # each wall panel's corners on the rim
        covered = np.zeros(3600, dtype=bool)
        for face, top in zip(walls, mouth, strict=True):
            turn = np.degrees(np.arctan2(*((face[:, :2] - hull.ENGINE_AT) / hull.ENGINE_HALF).T[::-1]))
            if top.sum() == 2:
                a, b = np.sort(turn[top])
                inside = np.linspace(a, b, 200) if b - a < 180.0 else np.linspace(b, a + 360.0, 200)
                covered[(np.floor(inside * 10.0).astype(int)) % 3600] = True
        self.assertGreater(float(covered.mean()), 0.999)

    def test_the_courses_run_round_the_upright_edges(self) -> None:
        turn = np.linspace(0.0, np.pi, 181)  # round a blunt front or back edge, from one flank to the other
        n = np.column_stack([np.cos(turn), np.zeros(181), np.sin(turn)])
        for key, y, z in (("fin_top", 450.0, 720.0), ("fin_top", 450.0, 850.0), ("fin_keel", -300.0, 740.0), ("bow", 140.0, 5.0)):
            way = 1.0 if z > 800.0 else -1.0
            p = np.column_stack([10.0 * n[:, 0], np.full(181, y), z + way * 10.0 * n[:, 2]])
            along, across, _, chart = paint.chart_of(key, p, n * (1.0, 1.0, way))
            self.assertLess(float(np.abs(np.diff(along)).max()), 0.5, key)
            self.assertEqual(len(np.unique(chart)), 1)
            self.assertLess(float(np.ptp(across)), 1e-9)

    def test_the_emblem_faces_the_bow_on_both_flanks(self) -> None:
        z = paint.emblem_z()
        fore, aft = (np.array([[9.0, paint.EMBLEM_Y, z + way * 0.5 * paint.EMBLEM_R]]) for way in (-1.0, 1.0))
        above = np.array([0.0, 0.3 * paint.EMBLEM_R, 0.0])  # the gap under the top bar: only the bow's side is closed there
        for side in (1.0, -1.0):
            out = np.array([[side, 0.0, 0.0]])
            self.assertEqual(paint.emblem((fore + above) * (side, 1.0, 1.0), out)[0], 0.0)
            self.assertEqual(paint.emblem((aft + above + (0.0, 2.0, 0.0)) * (side, 1.0, 1.0), out)[0], 1.0)


if __name__ == "__main__":
    unittest.main()
