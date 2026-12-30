"""``ea_thunderbolt``: files, frames, chunks, the hardpoints contract, collision coverage, the class budget with the low texture set a
mip level down, the look, the cockpit, determinism; the shape against its source model. Its source is a Git LFS file: where it has
not been fetched the build is skipped with the reason."""

from __future__ import annotations

import hashlib
import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS
from tools.procgen.assets import ea_thunderbolt as bolt
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import CLASS_BUDGETS
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Mesh
from tools.procgen.core.image import read_png
from tools.procgen.core.livery import ZONES
from tools.procgen.core.obj import read_obj
from tools.procgen.parts import thunderbolt_cockpit, thunderbolt_missile, thunderbolt_source
from tools.procgen.parts import thunderbolt_hull as hull
from tools.procgen.tests.cabin_view import first_hit

REPO = Path(__file__).resolve().parents[3]
MISSING = bolt.missing()
SMALL = {"atlas_px": 1024, "spacing": 0.12, "occlusion": False, "far_mesh": False}  # a quick build: the design is the same, the maps are small
PODS = ("ur", "lr", "ul", "ll")
PILOT_TERMS = {
    "sway_left", "sway_right", "heave_up", "heave_down", "pitch_up", "pitch_down",
    "yaw_left", "yaw_right", "roll_left", "roll_right",
}  # fmt: skip


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def inside_primitive(points: np.ndarray, c: dict, inflate: float) -> np.ndarray:
    basis = np.array([c["basis"][k] for k in ("x", "y", "z")]).T
    local = (points - np.array(c["position"])) @ basis
    if c["type"] == "box":
        return np.all(np.abs(local) <= 0.5 * np.array(c["size"]) + inflate, axis=1)
    half = 0.5 * c["height"] - c["radius"]
    along = np.clip(local[:, 2], -half, half)
    axis_point = np.column_stack([np.zeros_like(along), np.zeros_like(along), along])
    return np.linalg.norm(local - axis_point, axis=1) <= c["radius"] + inflate


@unittest.skipIf(MISSING, MISSING)
class ThunderboltTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        root = Path(cls._tmp.name)
        cls.dir_a, cls.dir_b = root / "a", root / "b"
        cls.out_a = bolt.build(BuildContext(cls.dir_a, seed=42, options=SMALL))
        cls.out_b = bolt.build(BuildContext(cls.dir_b, seed=42, options=SMALL))
        cls.manifest = manifest_io.read_manifest(cls.dir_a)
        cls.placed, cls.offset = bolt.centre(bolt.build_parts(bolt.STYLE, BuildContext(cls.dir_a, seed=42), SMALL["spacing"]))
        cls.samples = np.concatenate([p.samples.positions for p in cls.placed if p.samples is not None])
        cls.hp = json.loads((cls.dir_a / bolt.HARDPOINTS_NAME).read_text(encoding="utf-8"))
        cls.obj = read_obj(cls.dir_a / bolt.OBJ_NAME)

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    # --- files, manifest, budget ---------------------------------------------------------------------------
    def test_it_is_registered_and_every_file_is_listed(self) -> None:
        self.assertIs(ASSETS[bolt.ASSET_ID], bolt.build)
        expected = {bolt.OBJ_NAME, "ea_thunderbolt.mtl", bolt.COCKPIT_NAME, "cockpit_interior.mtl", bolt.MISSILE_NAME, "missile.mtl", bolt.HARDPOINTS_NAME, "manifest.json", "ea_thunderbolt.glb", "ea_thunderbolt_digits.png",
                    "ea_thunderbolt_digits.png.import"}
        expected |= {f"ea_thunderbolt_{k}{s}.png{ext}" for k in ("albedo", "emissive", "normal", "orm") for s in ("", "_low") for ext in ("", ".import")}
        for entry in self.hp["chunks"]:
            expected |= {entry["obj"], entry["obj"].replace(".obj", ".mtl"), entry["mesh"]}
        self.assertEqual({p.name for p in self.dir_a.iterdir()}, expected)
        self.assertEqual({p.name for p in self.out_a.files}, expected)

    def test_the_low_texture_set_is_a_mip_level_down_glow_map_included(self) -> None:
        mesh = self.manifest["mesh"]
        self.assertEqual(mesh["map_px"], {"albedo": 1024, "normal": 2048, "orm": 1024, "emissive": 1024})
        for surface in mesh["surfaces"]:
            low = surface["detail"]["low"]
            self.assertEqual(set(low), {"albedo", "normal", "orm", "emissive"})
            for key, file in low.items():
                self.assertEqual(read_png(self.dir_a / file).shape[0], mesh["map_px"][key] // 2, file)

    def test_the_default_build_is_inside_the_fighter_budget(self) -> None:
        from tools.procgen.core.budgets import over_budget, texture_mb
        from tools.procgen.core.textures import NORMAL_SCALE

        budget = CLASS_BUDGETS[bolt.SHIP_CLASS]
        self.assertEqual(self.manifest["budget"]["class"], "fighter")
        self.assertEqual(self.manifest["budget"]["over"], [])
        self.assertEqual(self.manifest["budget"]["low_shrink"], 2)
        self.assertLess(self.manifest["mesh"]["triangles"], 0.9 * budget.triangles)
        self.assertEqual(bolt.ATLAS_PX, budget.atlas_px)
        high = texture_mb([bolt.ATLAS_PX], normal_px=bolt.ATLAS_PX * NORMAL_SCALE)
        low = texture_mb([bolt.ATLAS_PX // 2], normal_px=bolt.ATLAS_PX * NORMAL_SCALE // 2)
        self.assertEqual(over_budget(bolt.SHIP_CLASS, self.manifest["mesh"]["triangles"], high, low), [])
        self.assertAlmostEqual(high, 29.33, places=2)
        self.assertAlmostEqual(low, 7.33, places=2)

    def test_it_takes_wing_liveries_in_the_starfurys_zones(self) -> None:
        self.assertEqual(self.manifest["mesh"]["livery"]["zones"], dict(ZONES))
        zones = {p.part.name: bolt.zone_of(p.part.name) for p in self.placed if p.hull}
        self.assertEqual(zones["wing_ur"], ZONES["strut_upper"])
        self.assertEqual(zones["deck_lower"], ZONES["strut_lower"])
        self.assertEqual(zones["pod_ll"], ZONES["pod"])
        self.assertEqual(zones["tail_ul"], ZONES["claw"])
        self.assertEqual(zones["gun_mount"], ZONES["gun_mount"])
        self.assertTrue(all(z > 0 for z in zones.values()))

    def test_ea_stands_on_both_flanks_as_sharp_letters(self) -> None:
        part = next(p.part for p in self.placed if p.part.name == "lettering")
        tris = part.mesh.vertices[part.mesh.faces]
        self.assertEqual({m.name for m in part.mesh.materials}, {"ef_bolt_stencil"})
        lo, hi = part.mesh.bounds()
        self.assertAlmostEqual(hi[1] - lo[1], hull.LETTERS_H, delta=0.01)
        self.assertAlmostEqual(hi[2] - lo[2], hull.LETTERS_H * hull.LETTERS_W, delta=0.01)
        for side in (1.0, -1.0):
            on = tris[tris[..., 0].mean(axis=1) * side > 0.0]
            self.assertGreater(len(on), 10)
            # The E's spine is the leftmost for the reader, who looks at the starboard flank with the nose to the right.
            spine = on[..., 2].max() if side > 0.0 else on[..., 2].min()
            near = np.abs(on[..., 2].mean(axis=1) - spine) < 0.15 * hull.LETTERS_H
            up = on[near][..., 1]
            self.assertGreater(float(np.ptp(up)), 0.98 * hull.LETTERS_H, "a full upright")

    def test_invalid_options_are_refused(self) -> None:
        with self.assertRaisesRegex(ValueError, "spacing"):
            bolt.build(BuildContext(self.dir_a / "bad", seed=42, options={**SMALL, "spacing": 0.0}))

    # --- the shape -------------------------------------------------------------------------------------------
    def test_the_size_is_the_models(self) -> None:
        tris, _ = thunderbolt_source.closed()
        size = np.ptp(tris.reshape(-1, 3), axis=0)
        d = self.manifest["dimensions_m"]
        self.assertAlmostEqual(d["length"], thunderbolt_source.LENGTH_M, delta=0.01)
        self.assertAlmostEqual(d["span"] / size[0], 1.0, delta=0.02)
        self.assertAlmostEqual(d["height"] / size[1], 1.0, delta=0.02)

    def test_the_silhouettes_and_sections_are_the_models(self) -> None:
        from tools.refview import compare, sections

        model, _ = thunderbolt_source.closed()
        mesh = Mesh.concatenate(p.part.mesh for p in self.placed if p.hull and p.part.name != "sensor")
        drawn = mesh.vertices[mesh.faces] + self.offset
        result = compare.compare_shapes(model, drawn, thunderbolt_source.LENGTH_M)
        self.assertEqual(compare.judge({n: v.iou for n, v in result.views.items()}, result.ratios), [])
        self.assertGreater(min(v.iou for v in result.views.values()), 0.93)
        # The starboard half is the one drawn; the model's port half has its loose pieces a few centimeters off.
        # Its nose sits 2 cm off its own middle line, and the drawn one is on it: hence the lower mark there.
        for z, least in ((0.7, 0.88), (3.0, 0.90), (5.6, 0.90), (7.0, 0.90), (9.7, 0.90), (11.5, 0.90), (13.3, 0.90)):
            plane = sections.SectionPlane(f"z {z}", 2, z, (0.0, 6.0, -3.3, 3.3))
            self.assertGreater(sections.section_score(model, drawn, plane, 0.02).iou, least, plane.name)

    def test_the_sensor_pod_is_on_one_side(self) -> None:
        sensor = next(p for p in self.placed if p.part.name == "sensor")
        self.assertIsNone(sensor.samples, "outside the symmetric set")
        self.assertLess(float(sensor.part.mesh.vertices[:, 0].mean()), -0.05)

    def test_a_broken_off_arm_is_closed_where_it_left_the_deck(self) -> None:
        for name, way in (("wing_ur", -1.0), ("deck_upper", 1.0), ("wing_lr", -1.0), ("deck_lower", 1.0)):
            mesh = next(p.part.mesh for p in self.placed if p.part.name == name)
            at = np.abs(mesh.vertices[mesh.faces][..., 0] - hull.WING_CUT_X).max(axis=1) < 1e-6
            self.assertGreater(float(mesh.face_areas()[at].sum()), 0.15, name)
            self.assertTrue((mesh.face_normals()[at][:, 0] * way > 0.99).all(), name)

    def test_an_engine_unit_turns_clear_of_its_pod(self) -> None:
        parts = {p.part.name: p.part for p in self.placed}
        self.assertEqual([u["pod"] for u in self.hp["engine_units"]], list(PODS))
        for unit in self.hp["engine_units"]:
            tail, pod = parts[unit["part"]].mesh, parts[f"pod_{unit['pod']}"].mesh
            np.testing.assert_allclose(unit["axis"], [0.0, 0.0, 1.0], atol=1e-6)
            self.assertGreater(float(tail.vertices[:, 2].min()), float(pod.vertices[:, 2].max()), "the whole unit lies aft of its pod")
            main = next(p for p in self.hp["pods"] if p["name"] == unit["pod"])["main"]["position"]
            np.testing.assert_allclose(unit["pivot"][:2], main[:2], atol=0.02)

    # --- frames, symmetry, chunks --------------------------------------------------------------------------
    def test_the_samples_are_centred_and_the_aabb_is_the_hulls(self) -> None:
        mean = self.samples.mean(axis=0)
        np.testing.assert_allclose(mean, [0.0, 0.0, 0.0], atol=1e-6)
        np.testing.assert_allclose(self.obj.vertices.min(axis=0), self.manifest["aabb_min"], atol=2e-4)
        np.testing.assert_allclose(self.obj.vertices.max(axis=0), self.manifest["aabb_max"], atol=2e-4)
        self.assertAlmostEqual(self.manifest["centroid_offset"][0], 0.0)

    def test_sample_positions_are_exactly_mirror_symmetric_in_x(self) -> None:
        key = lambda a: a[np.lexsort((a[:, 2], a[:, 1], a[:, 0]))]  # noqa: E731
        np.testing.assert_allclose(key(self.samples), key(self.samples * np.array([-1.0, 1.0, 1.0])), atol=1e-6)

    def test_the_chunks_are_the_cabin_and_four_arms_each_at_its_samples_centroid(self) -> None:
        self.assertEqual([c["name"] for c in self.hp["chunks"]], ["cabin", "arm_ur", "arm_lr", "arm_ul", "arm_ll"])
        self.assertEqual(self.manifest["chunks"], list(bolt.CHUNK_ORDER))
        for entry in self.hp["chunks"]:
            members = [p for p in self.placed if bolt.chunk_of(p.part.name) == entry["name"]]
            points = np.concatenate([p.samples.positions for p in members if p.samples is not None])
            np.testing.assert_allclose(entry["offset"], points.mean(axis=0), atol=2e-5)
            self.assertTrue((self.dir_a / entry["mesh"]).is_file())
            self.assertEqual(len(entry["joint"]), 3)
        arms = {c["name"]: c for c in self.hp["chunks"][1:]}
        self.assertGreater(arms["arm_ur"]["offset"][0], 3.0)
        self.assertLess(arms["arm_ll"]["offset"][0], -3.0)
        self.assertGreater(arms["arm_ur"]["offset"][1], 0.0)
        self.assertLess(arms["arm_lr"]["offset"][1], 0.0)
        self.assertAlmostEqual(arms["arm_ur"]["joint"][0], hull.WING_CUT_X, places=3)  # where the wing leaves the body
        self.assertEqual(self.hp["chunks"][0]["joint"][0], 0.0)

    def test_every_hull_part_is_in_one_chunk_and_carries_a_layout_where_one_is_drawn(self) -> None:
        names = [p.part.name for p in self.placed if p.hull]
        self.assertEqual(len(names), len(set(names)))
        self.assertEqual(sum(bolt.chunk_of(n) != "cabin" for n in names), 20)  # a wing, a pod, its shaft, its small bells and a tail per arm
        for p in self.placed:
            if p.part.name.split("_")[0] not in ("gun", "fittings", "sensor", "cockpit", "lettering", "pylons", "shaft", "bells"):
                self.assertTrue(p.part.seams, p.part.name)

    # --- hardpoints ------------------------------------------------------------------------------------------
    def test_hardpoints_schema(self) -> None:
        hp = self.hp
        for key in ("asset_id", "generator_version", "frame", "units", "length_m", "span_m", "height_m", "mass_kg", "inertia_estimate_kg_m2",
                    "center_of_mass", "cockpit_camera", "chase_anchor", "muzzles", "pods", "rcs", "collision", "nav_lights", "chunks", "screens", "engine_units", "missile_stations"):
            self.assertIn(key, hp)
        self.assertEqual((hp["asset_id"], hp["frame"], hp["units"]), ("ea_thunderbolt", "godot", "m"))
        self.assertEqual(hp["generator_version"], bolt.GENERATOR_VERSION)
        self.assertEqual(hp["center_of_mass"][0], 0.0)

    def test_four_pods_each_with_a_main_bell_aft_and_a_retro_bell_forward(self) -> None:
        self.assertEqual([(p["name"], p["side"]) for p in self.hp["pods"]], list(bolt.POD_SIDES))
        hull_aft = self.manifest["aabb_max"][2]
        for pod in self.hp["pods"]:
            sign = 1.0 if pod["side"] == "right" else -1.0
            self.assertGreater(sign * pod["center"][0], 4.9)
            np.testing.assert_allclose(pod["main"]["exhaust"], [0.0, 0.0, 1.0], atol=1e-6)
            np.testing.assert_allclose(pod["retro"]["exhaust"], [0.0, 0.0, -1.0], atol=1e-6)
            self.assertGreater(pod["main"]["position"][2], pod["center"][2] + 3.0)
            self.assertLess(pod["retro"]["position"][2], pod["center"][2] - 2.0)
            self.assertLess(pod["main"]["position"][2], hull_aft)  # the blades and fins reach past the bells
        mains = np.array([p["main"]["position"] for p in self.hp["pods"]])
        self.assertAlmostEqual(float(mains[:, 1].mean()), self.hp["center_of_mass"][1], places=4)  # no pitch from the main engines
        self.assertAlmostEqual(float(mains[:, 0].sum()), 0.0, places=4)

    def test_nine_forward_muzzles_the_old_five_first(self) -> None:
        muzzles = self.hp["muzzles"]
        self.assertEqual([m["name"] for m in muzzles], list(hull.MUZZLES))
        self.assertEqual([m["name"] for m in muzzles[:5]], ["nose", "left", "right", "root_left", "root_right"])
        for m in muzzles:
            np.testing.assert_allclose(m["direction"], [0.0, 0.0, -1.0], atol=1e-6)
            # Its shot starts at the barrel's mouth: hull within a bore's width of it, none ahead of it.
            at = self.obj.vertices - np.array(m["position"])
            round_it = np.hypot(at[:, 0], at[:, 1]) < 0.2
            self.assertLess(float(np.linalg.norm(at[round_it], axis=1).min()), 0.15, m["name"])
            self.assertFalse(((np.hypot(at[:, 0], at[:, 1]) < 0.05) & (at[:, 2] < -0.03)).any(), m["name"])
        by_name = {m["name"]: m["position"] for m in muzzles}
        self.assertEqual(by_name["nose"][0], 0.0)
        for a, b in (("left", "right"), ("root_left", "root_right"), ("chin_left", "chin_right"), ("root_inner_left", "root_inner_right")):
            self.assertLess(by_name[a][0], 0.0)
            np.testing.assert_allclose(by_name[a], np.array(by_name[b]) * [-1.0, 1.0, 1.0], atol=1e-5)

    def test_six_missile_stations_three_under_each_lower_wing(self) -> None:
        stations = np.array(self.hp["missile_stations"])
        self.assertEqual(stations.shape, (6, 3))
        self.assertEqual(sorted(np.sign(stations[:, 0])), [-1.0] * 3 + [1.0] * 3)
        np.testing.assert_allclose(stations[0::2] * [-1.0, 1.0, 1.0], stations[1::2], atol=1e-6)

    def test_the_missiles_hang_clear_of_each_other_and_of_the_hull(self) -> None:
        round_ = read_obj(self.dir_a / bolt.MISSILE_NAME).vertices
        self.assertAlmostEqual(float(np.ptp(round_[:, 2])), thunderbolt_missile.LENGTH_M, places=4)
        stations = np.array(self.hp["missile_stations"])[0::2]
        for a in stations:
            for b in stations:
                apart = float(np.linalg.norm(a[:2] - b[:2]))
                self.assertTrue(apart == 0.0 or apart > thunderbolt_missile.RADIUS_M + thunderbolt_missile.FIN_TIP_M - 0.01)
        body = thunderbolt_missile.RADIUS_M
        points = np.concatenate([self.obj.vertices, self.obj.vertices[self.obj.faces].mean(axis=1)])
        for at in stations:
            rel = points - at
            beside = np.abs(rel[:, 2]) < 0.5 * thunderbolt_missile.LENGTH_M
            self.assertGreater(float(np.hypot(rel[beside, 0], rel[beside, 1]).min()), body, "nothing of the hull inside a round")

    def test_the_cockpit_has_the_uniform_screens_and_clears_the_cabins_own_frame(self) -> None:
        self.assertEqual(set(self.hp["screens"]), {"octagon", "left", "right"})
        interior = read_obj(self.dir_a / bolt.COCKPIT_NAME)
        eye = np.array(self.hp["cockpit_camera"]["position"])
        self.assertTrue((np.abs(interior.vertices - eye).max(axis=0) < 1.6).all())
        self.assertIn("ef_canopy_frame", (self.dir_a / bolt.OBJ_NAME).read_text(encoding="utf-8"))
        view = Mesh.concatenate([bolt.cockpit_view_mesh(self.placed, self.offset, bolt.STYLE)])
        kept = ~np.isin(view.face_material, [i for i, m in enumerate(view.materials) if "canopy" in m.name])
        middle = view.face_centroids()[kept] - eye
        self.assertFalse(((np.abs(middle[:, 0]) < 0.5) & (np.abs(middle[:, 1]) < 0.4) & (np.abs(middle[:, 2]) < 1.2)).any(), "hull in the cabin")
        self.assertLess(float(middle[:, 2].min()), -2.8, "the nose stays in view")
        self.assertGreater(thunderbolt_cockpit.SPEC.opening_px_at_horizon, 190.0)

    def test_cosmetic_rcs_ports_carry_pilot_terms(self) -> None:
        rcs = self.hp["rcs"]
        self.assertEqual(len(rcs), 12)  # three a pod, one a side: out, up and down
        self.assertEqual(len({(r["pod"], tuple(r["exhaust"])) for r in rcs}), 12, "one plume a side")
        self.assertEqual(len({r["name"] for r in rcs}), 12)
        self.assertEqual({t for r in rcs for t in r["tags"]}, PILOT_TERMS, "every way the pilot can turn or slide shows a jet")
        for r in rcs:
            self.assertIn(r["pod"], PODS)
            self.assertTrue(r["tags"] and set(r["tags"]) <= PILOT_TERMS, r)
            self.assertAlmostEqual(float(np.linalg.norm(r["exhaust"])), 1.0, places=5)

    def test_each_small_plume_leaves_a_small_bell_of_its_own(self) -> None:
        parts = {p.part.name: p.part.mesh for p in bolt.drawn(self.placed)}
        for r in self.hp["rcs"]:
            at, way = np.array(r["position"]), np.array(r["exhaust"])
            bell, pod = parts[f"bells_{r['pod']}"], parts[f"pod_{r['pod']}"]
            for mesh, name in ((bell, "bell"), (pod, "pod")):
                off = mesh.vertices[mesh.faces] - at
                out = off @ way
                across = np.linalg.norm(off - out[..., None] * way, axis=2)
                mouth = (across.min(axis=1) < 0.9 * r["radius"]) & (np.abs(out) < 0.3).any(axis=1)
                self.assertLess(float(out[mouth].min(axis=1).max(initial=-1.0)), -0.04, f"{r['name']}: nothing of the {name} closes the mouth")
                if name == "bell":
                    lip = np.abs(out).max(axis=1) < 1e-4
                    self.assertAlmostEqual(float(across[lip].min()), r["radius"], places=3, msg=r["name"])

    def test_the_small_bells_move_nothing_the_flight_reads(self) -> None:
        bare = [p for p in self.placed if not p.part.name.startswith("bells_")]
        with_bells, without = (bolt.hardpoints(some, self.offset, []) for some in (self.placed, bare))
        self.assertEqual(with_bells, without)
        self.assertTrue(all(p.samples is None for p in self.placed if p.part.name.startswith("bells_")), "nor the middle the ship turns about")

    def test_the_pilot_sees_straight_up_and_back_over_the_shoulder_to_the_ships_own_top_wings(self) -> None:
        eye = np.array(self.hp["cockpit_camera"]["position"])
        interior = thunderbolt_cockpit.interior(eye, bolt.STYLE)
        cabin = interior.vertices[interior.faces] - eye

        def look(yaw_deg: float, pitch_deg: float) -> np.ndarray:
            yaw, pitch = np.radians(yaw_deg), np.radians(pitch_deg)
            return np.array([np.sin(yaw) * np.cos(pitch), np.sin(pitch), -np.cos(yaw) * np.cos(pitch)])

        up = np.array([look(yaw, pitch) for pitch in (75.0, 82.0, 90.0) for yaw in (0.0, 180.0)] + [look(180.0, 40.0)])
        self.assertTrue(np.isinf(first_hit(cabin, up)[0]).all(), "nothing overhead, nor behind the hoop")
        view = bolt.cockpit_view_mesh(self.placed, self.offset, bolt.STYLE)
        drawn = np.array(["canopy" not in m.name for m in view.materials])[view.face_material]
        hull_seen = view.vertices[view.faces[drawn]] - eye
        for side in (1.0, -1.0):
            rays = np.array([look(side * yaw, pitch) for yaw in np.arange(105.0, 165.0, 2.5) for pitch in np.arange(6.0, 26.0, 2.0)])
            wall, ship = first_hit(cabin, rays)[0], first_hit(hull_seen, rays)[0]
            on_wing = np.isinf(wall) & (ship > 2.0) & np.isfinite(ship)
            self.assertGreater(int(on_wing.sum()), 15, "the upper wing on this side")

    def test_the_eye_is_under_the_glass_and_the_lights_are_on_their_sides(self) -> None:
        offset = np.asarray(self.offset)
        eye = np.array(self.hp["cockpit_camera"]["position"]) + offset
        self.assertTrue(hull.PANES[0][2] < eye[2] < hull.PANES[0][3], "behind the windscreen")
        self.assertEqual(self.hp["cockpit_camera"]["forward"], [0.0, 0.0, -1.0])
        lights = self.hp["nav_lights"]
        self.assertLess(lights["port"][0], -4.9)
        self.assertGreater(lights["starboard"][0], 4.9)
        self.assertEqual(lights["top"][0], 0.0)
        self.assertGreater(lights["top_lamp"][1], lights["top"][1])
        np.testing.assert_allclose(lights["cabin"], self.hp["cockpit_camera"]["position"], atol=1e-6)
        hull_top = float(max(p.part.mesh.bounds()[1][1] for p in self.placed if p.part.name in ("pod_ur", "pod_ul")))
        self.assertGreater(lights["port"][1], hull_top)

    def test_collision_primitives_cover_the_surface_and_stay_close(self) -> None:
        shapes = self.hp["collision"]
        names = [c["name"] for c in shapes]
        self.assertEqual(len(names), len(set(names)), "unique names")
        self.assertLessEqual(len(shapes), 48, "a fighter's worth of primitives: it flies in numbers")
        for pod in PODS:
            self.assertTrue({f"pod_{pod}", f"pod_{pod}_nose", f"tail_{pod}_engine", f"tail_{pod}_fin", f"wing_{pod}_panel_0"} <= set(names), pod)
        self.assertEqual(sum(n.endswith("_r") or "_ur" in n or "_lr" in n for n in names), sum(n.endswith("_l") or "_ul" in n or "_ll" in n for n in names))
        inside = np.zeros(len(self.samples), dtype=bool)
        for c in shapes:
            inside |= inside_primitive(self.samples, c, inflate=0.15)
        self.assertGreaterEqual(float(inside.mean()), 0.97, "at least 97 % of the surface samples")
        lo, hi = self.samples.min(axis=0), self.samples.max(axis=0)
        for c in shapes:
            basis = np.array([c["basis"][k] for k in ("x", "y", "z")]).T
            np.testing.assert_allclose(basis.T @ basis, np.eye(3), atol=1e-4)
            self.assertAlmostEqual(float(np.linalg.det(basis)), 1.0, places=3)
            if c["type"] == "box":
                self.assertTrue(all(v > 0.0 for v in c["size"]), c["name"])
                corners = np.array([[sx, sy, sz] for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]) * 0.5 * np.array(c["size"])
                extent = corners @ basis.T + np.array(c["position"])
            else:
                half = 0.5 * c["height"] - c["radius"]  # `height` includes both caps
                ends = np.array([[0, 0, -half], [0, 0, half]]) @ basis.T + np.array(c["position"])
                extent = np.concatenate([ends - c["radius"], ends + c["radius"]])
            self.assertTrue(np.all(extent.min(axis=0) >= lo - 0.5) and np.all(extent.max(axis=0) <= hi + 0.5), c["name"])

    def test_the_hit_volume_follows_the_shape_not_its_box(self) -> None:
        offset = np.asarray(self.offset)

        def hit(authored: tuple[float, float, float], inflate: float = 0.0) -> bool:
            point = np.array([authored]) - offset
            return any(inside_primitive(point, c, inflate).any() for c in self.hp["collision"])

        self.assertTrue(hit((2.4, 1.35, 10.2)), "on the upper wing")
        self.assertTrue(hit((-3.9, -1.8, 10.6)), "on the lower port wing by its pod")
        self.assertTrue(hit((5.03, 1.7, 10.0)), "in a pod")
        self.assertTrue(hit((-2.35, 2.79, 14.4)), "on a fin near its tip")
        self.assertTrue(hit((0.0, 0.4, 3.0)), "in the canopy")
        self.assertTrue(hit((0.43, -1.5, 1.5)), "in a gun under the chin")
        self.assertFalse(hit((3.0, 1.5, 8.5)), "ahead of the swept wing there is nothing")
        self.assertFalse(hit((3.0, 0.0, 10.5)), "between the upper and the lower wing")
        self.assertFalse(hit((1.5, 0.3, 4.0)), "beside the forward fuselage")
        self.assertFalse(hit((2.4, 2.7, 13.0)), "ahead of a fin's leading edge")
        for p in self.hp["pods"]:  # the bells' exits are inside the engines' hit volumes
            exit_point = np.array([p["main"]["position"]]) - np.array([0.0, 0.0, 0.02])
            self.assertTrue(any(inside_primitive(exit_point, c, 0.0).any() for c in self.hp["collision"]), p["name"])

    # --- determinism -----------------------------------------------------------------------------------------
    def test_same_seed_gives_byte_identical_output(self) -> None:
        for path in sorted(self.dir_a.iterdir()):
            self.assertEqual(sha256(path), sha256(self.dir_b / path.name), path.name)

    def test_the_obj_is_valid_and_holds_the_textured_meshs_triangles(self) -> None:
        self.assertGreaterEqual(len(self.obj.faces), self.manifest["mesh"]["triangles"])  # the view's cut through the cabin adds a few
        self.assertTrue(np.isfinite(self.obj.vertices).all())


if __name__ == "__main__":
    unittest.main()
