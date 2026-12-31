"""``centauri_sentri``: files, the class budget with the half-size low set and the far mesh, the look, the shape against its source model
(outlines and sections), frames and symmetry, chunks and joints, the hardpoints contract (four engines, two guns, the loadout), the drive's
light, the cockpit and the light baked on it, collision coverage, mass and inertia from the hull, determinism."""

from __future__ import annotations

import hashlib
import json
import multiprocessing
import tempfile
import unittest
from collections.abc import Callable
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS
from tools.procgen.assets import centauri_sentri as st
from tools.procgen.assets import faction_fighter as kit
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import CLASS_BUDGETS
from tools.procgen.core.color import capture_albedo
from tools.procgen.core.context import AssetOutputs, BuildContext
from tools.procgen.core.coplanar import flicker_hits
from tools.procgen.core.geometry import Mesh
from tools.procgen.core.image import read_png
from tools.procgen.core.obj import read_obj
from tools.procgen.parts import centauri_sentri_cockpit as cockpit
from tools.procgen.parts import centauri_sentri_hull as hull
from tools.procgen.parts import centauri_sentri_marks as marks
from tools.procgen.parts import centauri_sentri_source as source
from tools.procgen.styles.centauri import CENTAURI
from tools.procgen.styles.centauri_sentri import COAT, DULL_ROUGHNESS, GOLD, GOLD_ROUGHNESS, PAINT_METAL, PAINT_ROUGHNESS, RIB, sheen
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds
from tools.procgen.tests.test_narn_frazi import PILOT_TERMS, inside_primitive, without_backs
from tools.refview import compare, sections

SMALL = {"atlas_px": 1024, "spacing": 0.14}  # a quick build: the design is the same, the maps are small

# Sections through every part, (name, axis, place, window), meters in the authored frame.
SECTIONS = (
    ("horns", 2, 3.0, (-12.6, 12.6, -3.4, 3.4)), ("guns and horns", 2, 6.0, (-12.6, 12.6, -3.4, 3.4)),
    ("pod nose", 2, 7.4, (-1.5, 1.5, 1.8, 3.4)), ("pod and leading edge", 2, 8.6, (-9.0, 9.0, -2.0, 3.4)),
    ("fairings", 2, 9.3, (-9.5, 9.5, -2.0, 3.4)), ("deck and pod", 2, 11.0, (-9.0, 9.0, -1.0, 3.4)),
    ("tray and bay", 2, 13.4, (-5.0, 5.0, -0.2, 3.0)), ("engines", 2, 14.2, (-3.0, 3.0, 0.8, 2.6)),
    ("middle line", 0, 0.02, (5.8, 15.5, -0.3, 3.4)), ("engine line", 0, 0.73, (7.0, 15.0, -0.3, 3.4)),
    ("gun line", 0, 4.93, (4.0, 14.0, -0.3, 2.2)), ("wing", 0, 6.5, (5.0, 14.5, -1.0, 2.0)), ("horn", 0, 10.0, (2.0, 12.5, -2.6, 0.2)),
)  # fmt: skip


def built(out_dir: Path) -> AssetOutputs:
    return st.build(BuildContext(out_dir, seed=42, options=SMALL))


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


@unittest.skipIf(source.missing(), source.missing())
class SentriTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        root = Path(cls._tmp.name)
        cls.dir_a, cls.dir_b = root / "a", root / "b"
        with ProcessPoolExecutor(2, mp_context=multiprocessing.get_context("spawn")) as pool:  # two runs that share nothing
            cls.out_a, _ = pool.map(built, (cls.dir_a, cls.dir_b))
        cls.manifest = manifest_io.read_manifest(cls.dir_a)
        cls.placed, cls.offset = st.centre(st.build_parts(st.STYLE, BuildContext(cls.dir_a, seed=42), SMALL["spacing"]))
        cls.samples = np.concatenate([p.samples.positions for p in cls.placed if p.samples is not None])
        cls.hp = json.loads((cls.dir_a / "hardpoints.json").read_text(encoding="utf-8"))
        cls.obj = read_obj(cls.dir_a / "centauri_sentri.obj")

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    # --- files, manifest, budget ---------------------------------------------------------------------------
    def test_it_is_registered_and_every_file_is_listed(self) -> None:
        self.assertIs(ASSETS[st.ASSET_ID], st.build)
        expected = {"centauri_sentri.obj", "centauri_sentri.mtl", "hardpoints.json", "manifest.json", "centauri_sentri.glb"}
        expected |= {"cockpit_interior.obj", "cockpit_interior.mtl", "centauri_sentri_far.glb"}
        expected |= {f"centauri_sentri_far_{k}.png{ext}" for k in ("albedo", "emissive", "normal", "orm") for ext in ("", ".import")}
        expected |= {f"centauri_sentri_{k}{s}.png{ext}" for k in ("albedo", "emissive", "normal", "orm") for s in ("", "_low") for ext in ("", ".import")}
        expected |= {"centauri_sentri.glb.import", "centauri_sentri_chunk_hull.glb.import"}  # the meshes with the drive's surface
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
        budget = CLASS_BUDGETS["fighter"]
        self.assertEqual(self.manifest["budget"]["class"], "fighter")
        self.assertEqual(self.manifest["budget"]["over"], [])
        self.assertEqual(self.manifest["budget"]["low_shrink"], 2)
        self.assertLess(self.manifest["mesh"]["triangles"], budget.triangles)
        self.assertEqual(kit.ATLAS_PX, budget.atlas_px)

    def test_the_far_mesh_keeps_the_outline(self) -> None:
        self.assertEqual(len(self.manifest["mesh"]["lods"]), 1)
        assert_far_mesh_holds(self, self.dir_a, self.manifest["mesh"], self.manifest["dimensions_m"]["length"])

    def test_the_look_is_dark_purple_maroon_with_a_gold_lattice_on_the_centauri_pack(self) -> None:
        style = st.STYLE
        plating = np.array(style.material("hull").albedo)
        self.assertGreater(plating[0], 1.5 * plating[1], "maroon, not grey")
        self.assertGreater(plating[2], 1.5 * plating[1], "purple, not red")
        for key in ("edge_wear", "hatch_fraction", "streaks", "grime"):
            self.assertEqual(getattr(style, key), getattr(CENTAURI, key), f"the Centauri pack's {key}")
        self.assertLess(style.seam_depth, 1.0, "a hull after Q69 wears the subtle seams")
        gold = np.array(style.material("lattice").albedo)
        np.testing.assert_allclose(gold, capture_albedo(RIB))
        self.assertGreater(gold[0], 2.5 * gold[2], "gold")
        for part in ("deck", "wing_r", "horn_r"):
            mesh = next(p.part.mesh for p in self.placed if p.part.name == part)
            names = [m.name for m in mesh.materials]
            self.assertTrue({"st_lattice", "st_bay", "st_bay_wall"} <= set(names), part)
            tris = mesh.vertices[mesh.faces]
            normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
            area = 0.5 * np.linalg.norm(normal, axis=1)
            broad = np.abs(normal[:, 1]) > 1.8 * area  # the top and the belly
            plain = mesh.face_material == names.index("st_hull")
            self.assertGreater(float(area[broad & plain].sum()), 0.75 * float(area[broad].sum()), f"{part}: no gold stripes across the faces")

    def test_the_drives_light_is_on_faces_the_game_can_dim_in_every_bell(self) -> None:
        for role in ("nozzle_throat", "drive_core"):
            self.assertTrue(st.STYLE.material(role).drive, role)
        throat, core = (st.STYLE.material(role).emissive_strength for role in ("nozzle_throat", "drive_core"))
        self.assertGreater(throat, 0.1, "the bells' insides are lit")
        self.assertGreater(core, 4.0 * throat, "hottest at the core")
        self.assertIn("drive", [s.get("name") for s in self.manifest["mesh"]["surfaces"]])
        for p in self.placed:
            drive = [k for k, m in enumerate(p.part.mesh.materials) if m.drive]
            faces = p.part.mesh.faces[np.isin(p.part.mesh.face_material, drive)]
            if not p.part.name.startswith("engines_"):
                self.assertEqual(len(faces), 0, p.part.name)
                continue
            middle = p.part.mesh.vertices[faces].mean(axis=1)
            for k in range(2):
                mouth = p.part.anchor(f"main_{k}").position
                own = np.hypot(middle[:, 0] - mouth[0], middle[:, 1] - mouth[1]) < hull.BELL_RADIUS_M + 0.01
                self.assertGreater(int(own.sum()), 20, "each bell glows")
                self.assertLess(float(middle[own, 2].max()), mouth[2], "inside its mouth")

    def test_invalid_options_are_refused(self) -> None:
        with self.assertRaisesRegex(ValueError, "spacing"):
            st.build(BuildContext(self.dir_a / "bad", seed=42, options={**SMALL, "spacing": 0.0}))

    # --- the shape -------------------------------------------------------------------------------------------
    def test_dimensions_are_the_references(self) -> None:
        d = self.manifest["dimensions_m"]
        self.assertAlmostEqual(d["length"], st.REFERENCE_LENGTH_M, delta=0.02)
        self.assertAlmostEqual(d["span"], 25.027, delta=0.05)
        self.assertAlmostEqual(d["height"], 6.571, delta=0.05)

    def test_it_draws_the_models_own_shape(self) -> None:
        model, _ = source.reference()
        built = Mesh.concatenate(p.part.mesh for p in self.placed if p.hull)
        built = built.vertices[built.faces] + self.offset
        result = compare.compare_shapes(model, built, float(np.ptp(model[..., 2])))
        self.assertEqual(compare.judge({n: v.iou for n, v in result.views.items()}, result.ratios), [])
        self.assertGreater(min(v.iou for v in result.views.values()), 0.99)
        built = without_backs(built)
        for name, axis, at, window in SECTIONS:
            score = sections.section_score(model, built, sections.SectionPlane(name, axis, at, window), pixel_m=0.02)
            self.assertGreater(score.iou, 0.9, name)

    def test_no_two_faces_lie_in_one_plane_and_flicker(self) -> None:
        parts = [(p.part.name, p.part.mesh) for p in self.placed if p.hull]
        self.assertEqual(flicker_hits(parts, gap_m=0.0055, min_area_m2=0.02, pieces=True), [])

    def test_no_face_of_the_deck_or_strut_the_pilot_sees_reaches_into_the_cabin(self) -> None:
        for name in ("deck", "spine"):
            part = next(p.part.mesh for p in self.placed if p.part.name == name)
            shown = np.array(["canopy" not in m.name for m in part.materials])[part.face_material]
            middle = (part.vertices + self.offset)[part.faces].mean(axis=1)
            cabin = (np.abs(middle[:, 0]) < hull.CABIN_X) & (middle[:, 2] < hull.CABIN_AFT_Z)
            self.assertGreater(int(cabin.sum()), 0, name)
            self.assertFalse(bool((shown & cabin).any()), name)

    # --- the paint -----------------------------------------------------------------------------------------------
    def test_the_gold_and_the_scrolls_stand_where_the_stills_show_them(self) -> None:
        up, down = np.array([[0.0, 1.0, 0.0]]), np.array([[0.0, -1.0, 0.0]])

        def shown(cover: Callable[[np.ndarray, np.ndarray], np.ndarray], x: float, z: float, normal: np.ndarray = up) -> float:
            return float(cover(np.array([[x, 0.0, z]]), normal)[0])

        for x, z in ((3.0, 9.0), (4.9, 7.5), (4.5, 11.5)):  # the wing root, the gun fairing, the point aft
            for side in (1.0, -1.0):
                self.assertEqual(shown(marks.root_cover, side * x, z), 1.0, (x, z))
        self.assertEqual(shown(marks.root_cover, 3.0, 9.0, down), 0.0, "the belly is plain")
        self.assertEqual(shown(marks.root_cover, 7.0, 9.0), 0.0, "the wing beyond the root is plain")
        self.assertEqual(shown(marks.pod_cover, 0.0, 12.0), 1.0)
        self.assertEqual(shown(marks.pod_cover, 0.8, 12.0), 0.0, "narrowing aft")
        self.assertEqual(shown(marks.pod_cover, 0.0, 8.0), 0.0, "clear of the window")
        ring = [shown(marks.scroll_cover, s * x, z) for s in (1.0, -1.0) for x, z in ((8.8, 6.62), (9.24, 7.3), (10.9, 6.3))]
        self.assertEqual(ring, [1.0] * 6, "the ring and the foot, on both wings")
        self.assertEqual(shown(marks.scroll_cover, 8.2, 7.0), 0.0, "purple inside the ring")

    def test_every_painted_part_gets_its_marks(self) -> None:
        painted = st.markings_for(self.placed, self.offset)
        gold = sheen(GOLD)
        parts = {name for name, own in painted.items() if any(np.allclose(m.colour, gold) for m in own)}
        self.assertEqual(parts, {"deck", "pod", "wing_l", "wing_r", "fairing_l", "fairing_r", "horn_l", "horn_r"})

    def test_the_paint_is_satin_in_streaks_and_the_gold_and_the_ribs_are_duller(self) -> None:
        orm, mesh = read_png(self.dir_a / "centauri_sentri_orm.png").astype(float) / 255.0, self.manifest["mesh"]
        self.assertEqual(mesh["surfaces"][0]["coat"], COAT)
        paint = np.abs(orm[..., 2] - PAINT_METAL) < 0.01
        low, high = np.percentile(orm[..., 1][paint], (5, 95))
        self.assertLess(low, PAINT_ROUGHNESS + 0.02, "polished")
        self.assertGreater(high - low, 0.6 * DULL_ROUGHNESS, "and dull in streaks")
        for role in ("lattice", "bay_wall", "bay"):
            self.assertGreater(st.STYLE.material(role).roughness_value, PAINT_ROUGHNESS + 0.1, role)
        painted = st.markings_for(self.placed, self.offset)
        for name in ("deck", "wing_r", "horn_l", "pod"):
            self.assertEqual({m.params["rough"] for m in painted[name] if m.kind == "finish"}, {GOLD_ROUGHNESS, DULL_ROUGHNESS}, name)

    # --- frames, symmetry, chunks --------------------------------------------------------------------------
    def test_the_samples_are_centred_and_the_aabb_is_the_hulls(self) -> None:
        np.testing.assert_allclose(self.samples.mean(axis=0), [0.0, 0.0, 0.0], atol=1e-6)
        np.testing.assert_allclose(self.obj.vertices.min(axis=0), self.manifest["aabb_min"], atol=2e-4)
        np.testing.assert_allclose(self.obj.vertices.max(axis=0), self.manifest["aabb_max"], atol=2e-4)

    def test_sample_positions_are_exactly_mirror_symmetric_in_x(self) -> None:
        key = lambda a: a[np.lexsort((a[:, 2], a[:, 1], a[:, 0]))]  # noqa: E731
        np.testing.assert_allclose(key(self.samples), key(self.samples * np.array([-1.0, 1.0, 1.0])), atol=1e-6)

    def test_the_chunks_are_the_hull_two_wings_and_two_horns_each_with_its_joint(self) -> None:
        self.assertEqual([c["name"] for c in self.hp["chunks"]], list(st.CHUNK_ORDER))
        for entry in self.hp["chunks"]:
            members = [p for p in self.placed if st.chunk_of(p.part.name) == entry["name"]]
            points = np.concatenate([p.samples.positions for p in members if p.samples is not None])
            np.testing.assert_allclose(entry["offset"], points.mean(axis=0), atol=2e-5)
            self.assertTrue((self.dir_a / entry["mesh"]).is_file())
        joints = {c["name"]: c["joint"] for c in self.hp["chunks"]}
        for side, sign in (("l", -1.0), ("r", 1.0)):
            self.assertAlmostEqual(joints[f"wing_{side}"][0], sign * source.WING_ROOT_X, places=3)
            self.assertAlmostEqual(joints[f"horn_{side}"][0], sign * source.HORN_ROOT_X, places=3)
        self.assertEqual(joints["hull"][0], 0.0)
        self.assertEqual({st.chunk_of(n) for n in ("wing_r", "gun_r", "fairing_r", "horn_l", "pod", "engines_r", "deck")}, {"wing_r", "horn_l", "hull"})

    # --- hardpoints ------------------------------------------------------------------------------------------
    def test_four_engines_each_with_a_main_aft_and_a_retro_forward_on_the_thrust_line(self) -> None:
        pods = self.hp["pods"]
        self.assertEqual([(p["name"], p["side"]) for p in pods], [("lo", "left"), ("li", "left"), ("ri", "right"), ("ro", "right")])
        xs = [p["main"]["position"][0] for p in pods]
        self.assertEqual(xs, sorted(xs))
        for pod in pods:
            np.testing.assert_allclose(pod["main"]["exhaust"], [0.0, 0.0, 1.0], atol=1e-6)
            np.testing.assert_allclose(pod["retro"]["exhaust"], [0.0, 0.0, -1.0], atol=1e-6)
            self.assertGreater(pod["main"]["position"][2], pod["retro"]["position"][2] + 5.0)
            self.assertAlmostEqual(pod["main"]["position"][1], self.hp["center_of_mass"][1], places=4, msg="no pitch from the mains")
            near = np.linalg.norm(self.samples - np.array(pod["retro"]["position"]), axis=1).min()
            self.assertLess(float(near), 0.2, "the braking nozzle stands on the hull")
        self.assertAlmostEqual(sum(xs), 0.0, places=4)

    def test_two_forward_guns_taking_turns_and_the_loadout_holds(self) -> None:
        muzzles = self.hp["muzzles"]
        self.assertEqual([m["name"] for m in muzzles], ["left", "right"])
        for m in muzzles:
            np.testing.assert_allclose(m["direction"], [0.0, 0.0, -1.0], atol=1e-6)
        np.testing.assert_allclose(muzzles[0]["position"], np.array(muzzles[1]["position"]) * [-1.0, 1.0, 1.0], atol=1e-6)
        self.assertAlmostEqual(muzzles[1]["position"][2], self.manifest["aabb_min"][2] + hull.MUZZLE[2], delta=0.01, msg="at the barrels' tips")
        self.assertEqual(loadout.problems(self.hp, loadout.read(), st.ASSET_ID), [])
        row = loadout.read()["weapons"]["sentri_gun"]
        self.assertEqual((row["damage"], row["cycle_s"], row["barrels"]), (8, 0.25, 2), "T03's numbers, twin barrels")

    def test_each_gun_has_a_bore_with_a_faintly_glowing_floor_behind_its_muzzle(self) -> None:
        glow = st.STYLE.material("gun_glow")
        self.assertGreater(glow.emissive_strength, 0.0)
        for m, side in zip(self.hp["muzzles"], ("l", "r"), strict=True):
            mesh = next(p.part.mesh for p in self.placed if p.part.name == f"gun_{side}")
            (kind,) = [k for k, mat in enumerate(mesh.materials) if mat.name == glow.name]
            floor = mesh.vertices[mesh.faces[mesh.face_material == kind].reshape(-1)] - np.array(m["position"])
            np.testing.assert_allclose(floor[:, 2], hull.BORE_DEPTH_M, atol=0.02, err_msg="its depth behind the muzzle")
            self.assertLess(float(np.hypot(floor[:, 0], floor[:, 1]).max()), hull.BORE_RADIUS_M, "the muzzle on its axis")
            self.assertAlmostEqual(float(mesh.vertices[:, 2].min()), m["position"][2], delta=0.01, msg="the muzzle at the barrel's tip")

    def test_the_maneuvering_ports_are_on_the_hull_and_cover_every_turn(self) -> None:
        rcs = self.hp["rcs"]
        self.assertEqual(len({r["name"] for r in rcs}), 12)
        tags = set()
        for r in rcs:
            self.assertIn(r["pod"], ("lo", "ro"))
            self.assertTrue(r["tags"] and set(r["tags"]) <= PILOT_TERMS, r)
            tags |= set(r["tags"])
            near = np.linalg.norm(self.samples - np.array(r["position"]), axis=1).min()
            self.assertLess(float(near), 0.2, f"{r['name']} is on the hull")
        self.assertEqual(tags, PILOT_TERMS)

    def test_the_eye_is_in_the_pod_and_the_lights_on_the_horns(self) -> None:
        eye = np.array(self.hp["cockpit_camera"]["position"])
        np.testing.assert_allclose(eye + self.offset, hull.EYE, atol=1e-4)
        lo, hi = next(p.part.mesh for p in self.placed if p.part.name == "pod").bounds()
        self.assertTrue((lo < eye).all() and (eye < hi).all(), "inside the pod")
        lights, half = self.hp["nav_lights"], 0.5 * self.manifest["dimensions_m"]["span"]
        self.assertLess(lights["port"][0], -half)
        self.assertGreater(lights["starboard"][0], half)
        self.assertGreater(lights["top_lamp"][1], lights["top"][1])

    # --- the cockpit -----------------------------------------------------------------------------------------
    def test_the_cockpit_wears_its_light_and_shows_the_screens(self) -> None:
        self.assertEqual(set(self.hp["screens"]), {"octagon", "left", "right"})
        rows = [line.split() for line in (self.dir_a / "cockpit_interior.obj").read_text(encoding="utf-8").splitlines() if line.startswith("v ")]
        self.assertEqual({len(r) for r in rows}, {7}, "every vertex has its share of light")
        light = np.array([[float(v) for v in r[4:]] for r in rows])
        self.assertGreaterEqual(float(light.min()), 0.0)
        self.assertLessEqual(float(light.max()), 1.0)
        self.assertLess(float(np.percentile(light, 5)), 0.4, "dark recesses")
        self.assertGreater(float(np.percentile(light, 95)), 0.8, "lit panes")
        eye = np.array(self.hp["cockpit_camera"]["position"])
        points = np.array([[float(v) for v in r[1:4]] for r in rows]) - eye
        self.assertGreater(float(np.linalg.norm(points, axis=1).min()), 0.12, "nothing in the pilot's face")
        materials = {m.name for p in self.placed if p.part.name == "cockpit_interior" for m in p.part.mesh.materials}
        shaded = {name for name in materials if not name.startswith("ef_cockpit_ind_")}  # all but the state lamps the game lights
        self.assertTrue(all(name.startswith("st_cockpit_") for name in shaded), "the prefix the game draws with its baked light")
        self.assertTrue(set(cockpit.GLOWING) <= {name.rpartition("_")[2] for name in materials})

    def test_the_windows_reach_lower_than_the_pane_outside_and_stay_open(self) -> None:
        inside = next(p.part.mesh for p in self.placed if p.part.name == "cockpit_interior")
        tris = inside.vertices[inside.faces] - np.array(self.hp["cockpit_camera"]["position"])

        def blocked(yaw_deg: float, pitch_deg: float) -> bool:
            yaw, pitch = np.radians(yaw_deg), np.radians(pitch_deg)
            ray = np.array([np.sin(yaw) * np.cos(pitch), np.sin(pitch), -np.cos(yaw) * np.cos(pitch)])
            volume = np.stack([(np.cross(tris[:, k], tris[:, (k + 1) % 3]) @ ray) for k in range(3)], axis=1)
            facing = (np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]) @ ray) * np.einsum("ij,ij->i", tris[:, 0], np.cross(tris[:, 1], tris[:, 2])) != 0.0
            hit = facing & ((volume > 1e-9).all(axis=1) | (volume < -1e-9).all(axis=1)) & (tris.mean(axis=1) @ ray > 0.0)
            return bool(hit.any())

        for yaw, pitch in ((0.3, 0.0), (0.3, -9.0), (0.3, 20.0), (18.0, 0.0), (57.0, -18.0), (-57.0, -18.0), (75.0, 5.0), (0.3, 80.0)):
            self.assertFalse(blocked(yaw, pitch), f"a clear view at {yaw}, {pitch}")
        for yaw, pitch in ((28.5, 0.0), (0.3, -30.0), (120.0, 0.0), (57.0, -40.0), (30.0, 45.0)):
            self.assertTrue(blocked(yaw, pitch), f"the cabin at {yaw}, {pitch}")

    def test_mass_and_inertia_come_from_the_hull(self) -> None:
        self.assertEqual(self.hp["mass_kg"], 39900.0)
        self.assertAlmostEqual(self.hp["mass_kg"], st.SHOWING_SKIN_M2 * kit.AREAL_DENSITY_KG_M2, delta=kit.MASS_ROUND_KG)
        ix, iy, iz = self.hp["inertia_estimate_kg_m2"]
        self.assertGreater(iy, iz, "yaw is the heaviest turn")
        self.assertGreater(iz, ix, "wider than long: roll is heavier than pitch")

    def test_collision_primitives_cover_the_surface_and_leave_the_crescents_hollow_free(self) -> None:
        shapes = self.hp["collision"]
        names = [c["name"] for c in shapes]
        self.assertEqual(len(names), len(set(names)))
        self.assertLessEqual(len(shapes), 32, "a fighter's worth of primitives")
        inside = np.zeros(len(self.samples), dtype=bool)
        for c in shapes:
            inside |= inside_primitive(self.samples, c, inflate=0.15)
        self.assertGreaterEqual(float(inside.mean()), 0.97, "at least 97 % of the surface samples")

        def hit(authored: tuple[float, float, float]) -> bool:
            point = np.array([authored]) - self.offset
            return any(inside_primitive(point, c, 0.0).any() for c in shapes)

        self.assertTrue(hit((0.0, 2.6, 8.0)), "the pod")
        self.assertTrue(hit((-6.0, 0.9, 10.0)), "a wing")
        self.assertTrue(hit((4.925, 0.839, 5.3)), "a gun")
        self.assertTrue(hit((11.8, -2.3, 3.0)), "a horn near its tip")
        self.assertFalse(hit((0.0, 1.5, 4.0)), "the crescent's hollow ahead of the root")
        self.assertFalse(hit((8.5, -0.4, 2.5)), "ahead of a horn's leading edge")
        self.assertFalse(hit((0.0, 0.56, 11.0)), "the gap over the tray")
        self.assertFalse(hit((8.5, 0.0, 14.0)), "behind the trailing edge")

    # --- determinism -----------------------------------------------------------------------------------------
    def test_same_seed_gives_byte_identical_output(self) -> None:
        for path in sorted(self.dir_a.iterdir()):
            self.assertEqual(sha256(path), sha256(self.dir_b / path.name), path.name)


if __name__ == "__main__":
    unittest.main()
