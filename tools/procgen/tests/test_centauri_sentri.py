"""``centauri_sentri`` (M10-T38): files, the class budget with the half-size low set, the look, the shape against its reference
model (the 90 % rule), frames and symmetry, chunks and joints, the hardpoints contract (four engines, two guns, the loadout),
collision coverage, mass and inertia from the hull, determinism."""

from __future__ import annotations

import hashlib
import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS
from tools.procgen.assets import centauri_sentri as st
from tools.procgen.assets import faction_fighter as kit
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import CLASS_BUDGETS
from tools.procgen.core.color import capture_albedo
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Mesh
from tools.procgen.core.image import read_png
from tools.procgen.core.obj import read_obj
from tools.procgen.styles.centauri import CENTAURI
from tools.procgen.styles.centauri_sentri import RIB

REPO = Path(__file__).resolve().parents[3]
REFERENCE_STL = REPO / "references" / "Centari_Sentri_Fighter.stl"  # gitignored: the score test runs where the maintainer keeps it
SMALL = {"atlas_px": 512, "spacing": 0.12}  # a quick build: the design is the same, the maps are small
PILOT_TERMS = {
    "sway_left", "sway_right", "heave_up", "heave_down", "pitch_up", "pitch_down",
    "yaw_left", "yaw_right", "roll_left", "roll_right",
}  # fmt: skip


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def inside_primitive(points: np.ndarray, c: dict, inflate: float) -> np.ndarray:
    """Points inside a hardpoints collision primitive grown by ``inflate`` metres."""
    basis = np.array([c["basis"][k] for k in ("x", "y", "z")]).T
    local = (points - np.array(c["position"])) @ basis
    if c["type"] == "box":
        return np.all(np.abs(local) <= 0.5 * np.array(c["size"]) + inflate, axis=1)
    half = 0.5 * c["height"] - c["radius"]
    along = np.clip(local[:, 2], -half, half)
    return np.linalg.norm(local - np.column_stack([np.zeros_like(along), np.zeros_like(along), along]), axis=1) <= c["radius"] + inflate


class SentriTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        root = Path(cls._tmp.name)
        cls.dir_a, cls.dir_b = root / "a", root / "b"
        cls.out_a = st.build(BuildContext(cls.dir_a, seed=42, options=SMALL))
        cls.out_b = st.build(BuildContext(cls.dir_b, seed=42, options=SMALL))
        cls.manifest = manifest_io.read_manifest(cls.dir_a)
        cls.placed, cls.offset = st.centre(st.build_parts(st.DEFAULT_SPEC, st.STYLE, BuildContext(cls.dir_a, seed=42), SMALL["spacing"]))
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
        expected |= {f"centauri_sentri_{k}{s}.png{ext}" for k in ("albedo", "emissive", "normal", "orm") for s in ("", "_low") for ext in ("", ".import")}
        for entry in self.hp["chunks"]:
            expected |= {entry["obj"], entry["obj"].replace(".obj", ".mtl"), entry["mesh"]}
        self.assertEqual({p.name for p in self.dir_a.iterdir()}, expected)
        self.assertEqual({p.name for p in self.out_a.files}, expected)

    def test_the_low_texture_set_is_a_mip_level_down_glow_map_included(self) -> None:
        mesh = self.manifest["mesh"]
        self.assertEqual(mesh["map_px"], {"albedo": 512, "normal": 1024, "orm": 512, "emissive": 512})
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

    def test_the_look_is_dark_purple_maroon_with_a_gold_lattice_on_the_centauri_pack(self) -> None:
        style = st.STYLE
        hull = np.array(style.material("hull").albedo)
        self.assertGreater(hull[0], hull[1] * 1.5, "purple-maroon: red over green")
        self.assertGreater(hull[2], hull[1], "with blue in it")
        self.assertLess(float(hull.max()), 0.2, "dark")
        for key in ("edge_wear", "streaks", "grime", "hatch_fraction", "panel_tint_jitter"):
            self.assertEqual(getattr(style, key), getattr(CENTAURI, key), f"the Centauri pack's {key}")
        self.assertLess(style.seam_depth, 1.0, "a hull after Q69 wears the subtle seams")
        gold = np.array(capture_albedo(RIB))
        self.assertGreater(gold[0], gold[1], "gold-bronze: red over green")
        self.assertGreater(gold[1], 1.5 * gold[2], "and little blue")
        self.assertGreater(float(gold.mean()), 3.0 * float(hull.mean()), "bright against the paint")
        marks = st.markings_for(self.placed, self.offset)
        offset = np.asarray(self.offset)
        wing = [m for m in marks["wing_r"] if m.kind == "paint" and m.colour == tuple(gold)]
        self.assertTrue(wing, "the leading edge's lattice keeps its gold frames")
        # Q113: no gold ribs across the faces, top or belly, on a rib's line or between two.
        radius = 25.0
        for deg in (st.RIB_ANGLES_DEG[3], 0.5 * (st.RIB_ANGLES_DEG[3] + st.RIB_ANGLES_DEG[4])):
            angle = np.radians(deg)
            point = np.array([[radius * np.sin(angle), 1.5, st.CRESCENT_CENTRE_Z + radius * np.cos(angle)]]) - offset
            for normal in ([0.0, 1.0, 0.0], [0.0, -1.0, 0.0]):
                cover = max(float(m.params["cover"](point, np.array([normal]))[0]) for m in wing)
                self.assertEqual(cover, 0.0, f"no gold at {deg} deg facing {normal}")
        for side in ("l", "r"):
            self.assertTrue(any(m.kind == "soot" for m in marks[f"engines_{side}"]), side)
            self.assertTrue(any(m.kind == "paint" for m in marks[f"horn_{side}"]), side)

    def test_invalid_options_are_refused(self) -> None:
        with self.assertRaisesRegex(ValueError, "spacing"):
            st.build(BuildContext(self.dir_a / "bad", seed=42, options={**SMALL, "spacing": 0.0}))

    # --- the shape -------------------------------------------------------------------------------------------
    def test_dimensions_are_the_references(self) -> None:
        d = self.manifest["dimensions_m"]
        self.assertAlmostEqual(d["length"], st.REFERENCE_LENGTH_M, delta=0.02)
        self.assertAlmostEqual(d["span"], 36.04, delta=0.05)
        self.assertAlmostEqual(d["height"], 9.46, delta=0.05)
        self.assertGreater(d["span"], d["length"], "the crescent is wider than the ship is long")

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_the_silhouettes_score_ninety_percent_against_the_model(self) -> None:
        import sys

        sys.path.insert(0, str(REPO))
        from tools.refview import compare, refview

        raw, _ = refview.read_stl(REFERENCE_STL)
        model, _ = refview.to_ship_frame(raw, refview.file_rotation(*st.REFERENCE_MAPPING), st.REFERENCE_LENGTH_M)
        hull = Mesh.concatenate(p.part.mesh for p in self.placed if p.hull)
        result = compare.compare_shapes(model, hull.vertices[hull.faces] + self.offset, float(np.ptp(model[..., 2])))
        self.assertEqual(compare.judge({n: v.iou for n, v in result.views.items()}, result.ratios), [])

    def test_the_crescent_droops_into_an_arc(self) -> None:
        tip, root = st.HORN[-1], st.DECK[0]
        self.assertLess(tip.y_high, root.y_low - 5.0, "the horns hang far below the root")
        self.assertLess(tip.z_te, root.z_le - 9.0, "and sweep forward to the bow line")
        heights = [s.y_high for s in st.SPAN]
        self.assertTrue(all(b <= a for a, b in zip(heights[:-1], heights[1:], strict=True)), "falling all the way out")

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
        self.assertAlmostEqual(joints["wing_r"][0], st.WING_ROOT_X, places=4)
        self.assertAlmostEqual(joints["wing_l"][0], -st.WING_ROOT_X, places=4)
        self.assertAlmostEqual(joints["horn_r"][0], st.HORN_ROOT_X, places=4)
        self.assertEqual(joints["hull"][0], 0.0)
        self.assertEqual({st.chunk_of(n) for n in ("wing_r", "gun_r", "fairing_r", "horn_l", "pod", "engines_r", "deck")},
                         {"wing_r", "horn_l", "hull"})

    # --- hardpoints ------------------------------------------------------------------------------------------
    def test_four_engines_each_with_a_main_aft_and_a_retro_forward_on_the_thrust_line(self) -> None:
        pods = self.hp["pods"]
        self.assertEqual([(p["name"], p["side"]) for p in pods], [("lo", "left"), ("li", "left"), ("ri", "right"), ("ro", "right")])
        for pod in pods:
            np.testing.assert_allclose(pod["main"]["exhaust"], [0.0, 0.0, 1.0], atol=1e-6)
            np.testing.assert_allclose(pod["retro"]["exhaust"], [0.0, 0.0, -1.0], atol=1e-6)
            self.assertGreater(pod["main"]["position"][2], pod["retro"]["position"][2] + 8.0)
        mains = np.array([p["main"]["position"] for p in pods])
        self.assertAlmostEqual(float(mains[:, 1].mean()), self.hp["center_of_mass"][1], places=4, msg="no pitch from the mains")
        self.assertAlmostEqual(float(mains[:, 0].sum()), 0.0, places=4)
        self.assertAlmostEqual(float(mains[:, 2].max()), self.manifest["aabb_max"][2] - 0.83, delta=0.05, msg="out of the rear bay")

    def test_two_forward_guns_taking_turns_and_the_loadout_holds(self) -> None:
        muzzles = self.hp["muzzles"]
        self.assertEqual([m["name"] for m in muzzles], ["left", "right"])
        for m in muzzles:
            np.testing.assert_allclose(m["direction"], [0.0, 0.0, -1.0], atol=1e-6)
        np.testing.assert_allclose(muzzles[0]["position"], np.array(muzzles[1]["position"]) * [-1.0, 1.0, 1.0], atol=1e-6)
        authored = np.array(muzzles[1]["position"]) + self.offset
        np.testing.assert_allclose(authored, st.DEFAULT_SPEC.barrel_at, atol=1e-5, err_msg="near the crescent's root, ahead of it")
        self.assertLess(authored[2], st.at_span(authored[0]).z_le - 3.0)
        self.assertEqual(loadout.problems(self.hp, loadout.read(), st.ASSET_ID), [])
        row = loadout.read()["weapons"]["sentri_gun"]
        self.assertEqual((row["damage"], row["cycle_s"], row["barrels"]), (8, 0.25, 2), "T03's numbers, twin barrels")

    def test_each_gun_has_a_bore_with_a_faintly_glowing_floor_at_its_muzzle(self) -> None:
        # The maintainer, 2026-11-30: gun muzzles get a modelled bore, the hardpoint at its mouth.
        depth, radius = st.DEFAULT_SPEC.barrel[0][0], st.DEFAULT_SPEC.barrel[1][1]
        inner = {st.STYLE.material("bore").name, st.STYLE.material("gun_glow").name}
        self.assertGreater(st.STYLE.material("gun_glow").emissive_strength, 0.0)
        for m, side in zip(self.hp["muzzles"], ("l", "r"), strict=True):
            mesh = next(p.part.mesh for p in self.placed if p.part.name == f"gun_{side}")
            kinds = [k for k, mat in enumerate(mesh.materials) if mat.name in inner]
            self.assertEqual(len(kinds), 2, "a dark barrel and its glowing floor")
            local = mesh.vertices[mesh.faces[np.isin(mesh.face_material, kinds)].reshape(-1)] - np.array(m["position"])
            self.assertAlmostEqual(float(local[:, 2].min()), 0.0, delta=0.01, msg="the muzzle at the bore's mouth")
            self.assertAlmostEqual(float(local[:, 2].max()), depth, delta=0.01, msg="its depth behind the muzzle")
            self.assertAlmostEqual(float(np.hypot(local[:, 0], local[:, 1]).max()), radius, delta=0.005, msg="the muzzle on its axis")

    def test_cosmetic_rcs_ports_carry_pilot_terms_and_cover_every_turn(self) -> None:
        rcs = self.hp["rcs"]
        self.assertEqual(len(rcs), 12)
        self.assertEqual(len({r["name"] for r in rcs}), 12)
        pods = {p["name"] for p in self.hp["pods"]}
        tags = set()
        for r in rcs:
            self.assertIn(r["pod"], pods)
            self.assertTrue(r["tags"] and set(r["tags"]) <= PILOT_TERMS, r)
            tags |= set(r["tags"])
        self.assertEqual(tags, PILOT_TERMS)

    def test_the_eye_is_in_the_canopy_and_the_lights_on_the_horns(self) -> None:
        eye = np.array(self.hp["cockpit_camera"]["position"]) + self.offset
        self.assertTrue(st.CANOPY_Z[0] < eye[2] < st.CANOPY_Z[1])
        lights = self.hp["nav_lights"]
        self.assertLess(lights["port"][0], -18.02)
        self.assertGreater(lights["starboard"][0], 18.02)
        self.assertGreater(lights["top_lamp"][1], lights["top"][1])
        self.assertGreater(lights["top"][1], self.manifest["aabb_max"][1] - 1.0, "on the pod's back")

    def test_mass_and_inertia_come_from_the_hull(self) -> None:
        area = sum(p.part.mesh.area() for p in self.placed if p.hull)
        self.assertAlmostEqual(self.hp["mass_kg"], area * kit.AREAL_DENSITY_KG_M2, delta=kit.MASS_ROUND_KG)
        ix, iy, iz = self.hp["inertia_estimate_kg_m2"]
        self.assertGreater(iy, iz, "yaw swings the whole crescent")
        self.assertGreater(iz, 2.0 * ix, "wider than tall: roll is heavier than pitch")

    def test_collision_primitives_cover_the_surface_and_leave_the_crescents_hollow_free(self) -> None:
        shapes = self.hp["collision"]
        names = [c["name"] for c in shapes]
        self.assertEqual(len(names), len(set(names)))
        self.assertLessEqual(len(shapes), 32, "a fighter's worth of primitives")
        inside = np.zeros(len(self.samples), dtype=bool)
        for c in shapes:
            inside |= inside_primitive(self.samples, c, inflate=0.15)
        self.assertGreaterEqual(float(inside.mean()), 0.97, "at least 97 % of the surface samples")
        offset = np.asarray(self.offset)

        def hit(authored: tuple[float, float, float]) -> bool:
            point = np.array([authored]) - offset
            return any(inside_primitive(point, c, 0.0).any() for c in shapes)

        tip = st.at_span(17.0)
        self.assertTrue(hit((17.0, 0.5 * (tip.y_low + tip.y_high), 0.5 * (tip.z_le + tip.z_te))), "a horn near its tip")
        self.assertTrue(hit((7.0, 1.2, 15.0)), "the inner wing")
        self.assertTrue(hit((0.0, 4.0, 13.0)), "the pod")
        self.assertTrue(hit((7.09, 1.21, 7.5)), "a gun's barrel")
        self.assertFalse(hit((0.0, 2.0, 6.0)), "the crescent's hollow ahead of the root")
        self.assertFalse(hit((12.0, -0.6, 3.0)), "ahead of a horn's leading edge")
        self.assertFalse(hit((14.0, -1.8, 17.0)), "behind the trailing edge")

    # --- determinism -----------------------------------------------------------------------------------------
    def test_same_seed_gives_byte_identical_output(self) -> None:
        for path in sorted(self.dir_a.iterdir()):
            self.assertEqual(sha256(path), sha256(self.dir_b / path.name), path.name)


if __name__ == "__main__":
    unittest.main()
