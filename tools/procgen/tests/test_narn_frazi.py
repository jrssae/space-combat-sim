"""``narn_frazi`` (M10-T38): files, the class budget with the half-size low set, the look, the shape against its reference
model (the 90 % rule), frames and symmetry, chunks and joints, the hardpoints contract (two engines, two guns, the loadout),
collision coverage, mass and inertia from the hull, determinism."""

from __future__ import annotations

import hashlib
import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS
from tools.procgen.assets import faction_fighter as kit
from tools.procgen.assets import narn_frazi as fz
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import CLASS_BUDGETS
from tools.procgen.core.color import capture_albedo
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Mesh
from tools.procgen.core.image import read_png
from tools.procgen.core.obj import read_obj
from tools.procgen.styles.narn import NARN
from tools.procgen.styles.narn_frazi import CHEVRON, LINE, PALE

REPO = Path(__file__).resolve().parents[3]
REFERENCE_STL = REPO / "references" / "Narn_Fighter.stl"  # gitignored: the score test runs where the maintainer keeps it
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


class FraziTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        root = Path(cls._tmp.name)
        cls.dir_a, cls.dir_b = root / "a", root / "b"
        cls.out_a = fz.build(BuildContext(cls.dir_a, seed=42, options=SMALL))
        cls.out_b = fz.build(BuildContext(cls.dir_b, seed=42, options=SMALL))
        cls.manifest = manifest_io.read_manifest(cls.dir_a)
        cls.placed, cls.offset = fz.centre(fz.build_parts(fz.DEFAULT_SPEC, fz.STYLE, BuildContext(cls.dir_a, seed=42), SMALL["spacing"]))
        cls.samples = np.concatenate([p.samples.positions for p in cls.placed if p.samples is not None])
        cls.hp = json.loads((cls.dir_a / "hardpoints.json").read_text(encoding="utf-8"))
        cls.obj = read_obj(cls.dir_a / "narn_frazi.obj")

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    # --- files, manifest, budget ---------------------------------------------------------------------------
    def test_it_is_registered_and_every_file_is_listed(self) -> None:
        self.assertIs(ASSETS[fz.ASSET_ID], fz.build)
        expected = {"narn_frazi.obj", "narn_frazi.mtl", "hardpoints.json", "manifest.json", "narn_frazi.glb"}
        expected |= {f"narn_frazi_{k}{s}.png{ext}" for k in ("albedo", "emissive", "normal", "orm") for s in ("", "_low") for ext in ("", ".import")}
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

    def test_the_look_is_a_green_frame_round_a_pale_panel_with_orange_chevrons_on_the_narn_pack(self) -> None:
        style = fz.STYLE
        hull = np.array(style.material("hull").albedo)
        self.assertGreater(hull[1], 1.5 * max(hull[0], hull[2]), "the frame is green")
        for key in ("edge_wear", "streaks", "grime", "hatch_fraction"):
            self.assertEqual(getattr(style, key), getattr(NARN, key), f"the Narn pack's {key}")
        self.assertLess(style.seam_depth, 1.0, "a hull after Q69 wears the subtle seams")
        pale, line, chevron = (np.array(capture_albedo(c)) for c in (PALE, LINE, CHEVRON))
        self.assertLess(float(np.ptp(pale)) / float(pale.mean()), 0.1, "a neutral pale grey")
        self.assertGreater(float(pale.mean()), 2.0 * float(hull.mean()), "the panel is the bright part")
        self.assertLess(float(line.max()), 0.5 * float(hull.max()), "the line is darker than the frame")
        self.assertGreater(chevron[0], 3.0 * chevron[2], "orange")
        self.assertGreater(chevron[1], 0.2 * chevron[0], "orange, not red")
        marks = fz.markings_for(self.placed, self.offset)
        offset = np.asarray(self.offset)
        up = np.array([[0.0, 1.0, 0.0]])
        wing = {m.colour: m for m in marks["wing_r"] if m.kind == "paint"}

        def cover(colour: np.ndarray, at: tuple[float, float, float]) -> float:
            return float(wing[tuple(colour)].params["cover"](np.array([at]) - offset, up)[0])

        self.assertEqual(cover(pale, (2.3, 0.9, 7.7)), 1.0, "the panel inboard")
        self.assertEqual(cover(pale, (fz.half_width(7.6) - 0.1, 0.4, 7.6)), 0.0, "the frame at the outline")
        self.assertEqual(cover(chevron, (fz.CHEVRON_POINT[0], 0.6, fz.CHEVRON_POINT[1])), 1.0, "the chevron's point")
        self.assertEqual(cover(chevron, (2.3, 0.9, fz.CHEVRON_POINT[1])), 0.0, "inside the chevron's V")
        for side, sign in (("l", -1.0), ("r", 1.0)):
            self.assertTrue(any(m.kind == "soot" for m in marks[f"engine_{side}"]), side)
            floods = [m for m in marks[f"fin_{side}"] if m.kind == "flood"]
            self.assertTrue(floods, f"the red light on fin {side}")
            fin_x = sign * fz.DEFAULT_SPEC.fin.x_root - offset[0]
            for m in floods:
                self.assertGreater(m.colour[0], 5.0 * m.colour[1], "red")
                self.assertLess(abs(m.params["centre"][0]), abs(fin_x), "the lamp sits inboard of the fin")
                self.assertGreater(m.params["direction"][0] * sign, 0.9, "and shines out at its inner face")

    def test_invalid_options_are_refused(self) -> None:
        with self.assertRaisesRegex(ValueError, "spacing"):
            fz.build(BuildContext(self.dir_a / "bad", seed=42, options={**SMALL, "spacing": 0.0}))

    # --- the shape -------------------------------------------------------------------------------------------
    def test_dimensions_are_the_references(self) -> None:
        d = self.manifest["dimensions_m"]
        self.assertAlmostEqual(d["length"], fz.REFERENCE_LENGTH_M, delta=0.02)
        self.assertAlmostEqual(d["span"], 8.42, delta=0.05)
        self.assertAlmostEqual(d["height"], 3.5, delta=0.05)

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_the_silhouettes_score_ninety_percent_against_the_model(self) -> None:
        import sys

        sys.path.insert(0, str(REPO))
        from tools.refview import compare, refview

        raw, _ = refview.read_stl(REFERENCE_STL)
        model, _ = refview.to_ship_frame(raw, refview.file_rotation(*fz.REFERENCE_MAPPING), fz.REFERENCE_LENGTH_M)
        hull = Mesh.concatenate(p.part.mesh for p in self.placed if p.hull)
        result = compare.compare_shapes(model, hull.vertices[hull.faces] + self.offset, float(np.ptp(model[..., 2])))
        self.assertEqual(compare.judge({n: v.iou for n, v in result.views.items()}, result.ratios), [])

    # --- frames, symmetry, chunks --------------------------------------------------------------------------
    def test_the_samples_are_centred_and_the_aabb_is_the_hulls(self) -> None:
        np.testing.assert_allclose(self.samples.mean(axis=0), [0.0, 0.0, 0.0], atol=1e-6)
        np.testing.assert_allclose(self.obj.vertices.min(axis=0), self.manifest["aabb_min"], atol=2e-4)
        np.testing.assert_allclose(self.obj.vertices.max(axis=0), self.manifest["aabb_max"], atol=2e-4)

    def test_sample_positions_are_exactly_mirror_symmetric_in_x(self) -> None:
        key = lambda a: a[np.lexsort((a[:, 2], a[:, 1], a[:, 0]))]  # noqa: E731
        np.testing.assert_allclose(key(self.samples), key(self.samples * np.array([-1.0, 1.0, 1.0])), atol=1e-6)

    def test_the_chunks_are_the_hull_two_wings_and_two_engines_each_with_its_joint(self) -> None:
        self.assertEqual([c["name"] for c in self.hp["chunks"]], list(fz.CHUNK_ORDER))
        for entry in self.hp["chunks"]:
            members = [p for p in self.placed if fz.chunk_of(p.part.name) == entry["name"]]
            points = np.concatenate([p.samples.positions for p in members if p.samples is not None])
            np.testing.assert_allclose(entry["offset"], points.mean(axis=0), atol=2e-5)
            self.assertTrue((self.dir_a / entry["mesh"]).is_file())
        joints = {c["name"]: c["joint"] for c in self.hp["chunks"]}
        self.assertAlmostEqual(joints["wing_r"][0], fz.WING_ROOT_X, places=4)
        self.assertAlmostEqual(joints["wing_l"][0], -fz.WING_ROOT_X, places=4)
        self.assertEqual(joints["hull"][0], 0.0)
        engine_front = fz.DEFAULT_SPEC.engine[0][2] - self.offset[2]
        self.assertAlmostEqual(joints["engine_r"][2], engine_front, places=4)
        self.assertEqual({fz.chunk_of(n) for n in ("wing_r", "fin_r", "engine_r", "gun_r", "tank_l", "cockpit")},
                         {"wing_r", "engine_r", "hull"})

    # --- hardpoints ------------------------------------------------------------------------------------------
    def test_two_engines_each_with_a_main_aft_and_a_retro_forward_on_the_thrust_line(self) -> None:
        pods = self.hp["pods"]
        self.assertEqual([(p["name"], p["side"]) for p in pods], [("l", "left"), ("r", "right")])
        for pod in pods:
            np.testing.assert_allclose(pod["main"]["exhaust"], [0.0, 0.0, 1.0], atol=1e-6)
            np.testing.assert_allclose(pod["retro"]["exhaust"], [0.0, 0.0, -1.0], atol=1e-6)
            self.assertGreater(pod["main"]["position"][2], pod["retro"]["position"][2] + 6.0)
        mains = np.array([p["main"]["position"] for p in pods])
        self.assertAlmostEqual(float(mains[:, 1].mean()), self.hp["center_of_mass"][1], places=4, msg="no pitch from the mains")
        self.assertAlmostEqual(float(mains[:, 0].sum()), 0.0, places=4)

    def test_two_forward_guns_taking_turns_and_the_loadout_holds(self) -> None:
        muzzles = self.hp["muzzles"]
        self.assertEqual([m["name"] for m in muzzles], ["left", "right"])
        for m in muzzles:
            np.testing.assert_allclose(m["direction"], [0.0, 0.0, -1.0], atol=1e-6)
        np.testing.assert_allclose(muzzles[0]["position"], np.array(muzzles[1]["position"]) * [-1.0, 1.0, 1.0], atol=1e-6)
        self.assertAlmostEqual(muzzles[1]["position"][2], self.manifest["aabb_min"][2] + 0.4, delta=0.01, msg="at the barrels' tips")
        self.assertEqual(loadout.problems(self.hp, loadout.read(), fz.ASSET_ID), [])
        row = loadout.read()["weapons"]["frazi_gun"]
        self.assertEqual((row["damage"], row["cycle_s"], row["barrels"]), (10, 0.3, 2),
                         "T03's cycle and twin barrels, damage trimmed to 10 (Q102)")

    def test_each_gun_has_a_bore_with_a_faintly_glowing_floor_at_its_muzzle(self) -> None:
        # The maintainer, 2026-11-30: gun muzzles get a modelled bore, the hardpoint at its mouth.
        depth, radius = fz.DEFAULT_SPEC.barrel[0][0], fz.DEFAULT_SPEC.barrel[1][1]
        inner = {fz.STYLE.material("bore").name, fz.STYLE.material("gun_glow").name}
        self.assertGreater(fz.STYLE.material("gun_glow").emissive_strength, 0.0)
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
        tags = set()
        for r in rcs:
            self.assertIn(r["pod"], ("l", "r"))
            self.assertTrue(r["tags"] and set(r["tags"]) <= PILOT_TERMS, r)
            tags |= set(r["tags"])
        self.assertEqual(tags, PILOT_TERMS)

    def test_the_eye_is_in_the_cockpit_and_the_lights_on_the_wing_tips(self) -> None:
        eye = np.array(self.hp["cockpit_camera"]["position"]) + self.offset
        self.assertTrue(fz.CANOPY_Z[0] < eye[2] < fz.CANOPY_Z[1])
        lights = self.hp["nav_lights"]
        self.assertLess(lights["port"][0], -4.21)
        self.assertGreater(lights["starboard"][0], 4.21)
        self.assertGreater(lights["top_lamp"][1], lights["top"][1])
        self.assertGreater(lights["top"][1], self.manifest["aabb_max"][1] - 2.0, "above the body")

    def test_mass_and_inertia_come_from_the_hull(self) -> None:
        area = sum(p.part.mesh.area() for p in self.placed if p.hull)
        self.assertAlmostEqual(self.hp["mass_kg"], area * kit.AREAL_DENSITY_KG_M2, delta=kit.MASS_ROUND_KG)
        ix, iy, iz = self.hp["inertia_estimate_kg_m2"]
        self.assertGreater(iy, ix, "longer than tall: yaw is the heaviest turn after pitch")
        self.assertLess(iz, ix, "flat: roll is the lightest")

    def test_collision_primitives_cover_the_surface_and_leave_the_notches_free(self) -> None:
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

        self.assertTrue(hit((3.5, 0.3, 8.9)), "the wing's corner")
        self.assertTrue(hit((-2.1, 0.25, 1.0)), "a forward prong")
        self.assertTrue(hit((1.8, 1.2, 14.5)), "a fin's upper half")
        self.assertTrue(hit((0.0, 0.8, 4.5)), "the cockpit")
        self.assertFalse(hit((3.0, 0.3, 1.0)), "ahead of the wing's leading edge")
        self.assertFalse(hit((0.0, 0.3, 1.5)), "the notch between the barrels")
        self.assertFalse(hit((0.0, 0.3, 14.0)), "between the fins")
        self.assertFalse(hit((3.5, 0.3, 13.5)), "behind the wing's trailing edge")

    # --- determinism -----------------------------------------------------------------------------------------
    def test_same_seed_gives_byte_identical_output(self) -> None:
        for path in sorted(self.dir_a.iterdir()):
            self.assertEqual(sha256(path), sha256(self.dir_b / path.name), path.name)


if __name__ == "__main__":
    unittest.main()
