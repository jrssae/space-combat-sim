"""``raider_fighter``: files, the class budget with the half-size low set and the far mesh, the metal finish, the shape against its source
model (outlines and sections), frames and symmetry, chunks, the hardpoints contract, the cockpit, collision coverage, determinism."""

from __future__ import annotations

import hashlib
import json
import multiprocessing
import tempfile
import unittest
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS
from tools.procgen.assets import faction_fighter as kit
from tools.procgen.assets import raider_fighter as raider
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import CLASS_BUDGETS
from tools.procgen.core.color import linear_to_srgb, srgb_to_linear
from tools.procgen.core.context import AssetOutputs, BuildContext
from tools.procgen.core.coplanar import flicker_hits
from tools.procgen.core.geometry import Mesh
from tools.procgen.core.image import read_png
from tools.procgen.core.obj import read_obj
from tools.procgen.core.textures import metal_finish
from tools.procgen.parts import raider_fighter_cockpit as cockpit
from tools.procgen.parts import raider_fighter_hull as hull
from tools.procgen.parts import raider_fighter_source as source
from tools.procgen.styles.raider import COAT, PATCH
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds
from tools.procgen.tests.test_narn_frazi import without_backs
from tools.refview import compare, sections

SMALL = {"atlas_px": 1024, "spacing": 0.2}  # a quick build: the design is the same, the maps are small
PILOT_TERMS = {
    "sway_left", "sway_right", "heave_up", "heave_down", "pitch_up", "pitch_down",
    "yaw_left", "yaw_right", "roll_left", "roll_right",
}  # fmt: skip
SYM_TOL = 1e-6
# Sections through every part, (name, axis, place, window), meters in the authored frame.
SECTIONS = (
    ("nose", 2, 1.5, (-2.0, 2.0, -0.6, 1.2)), ("channel", 2, 4.0, (-4.8, 4.8, -0.8, 1.6)),
    ("notch and guns", 2, 6.2, (-8.0, 8.0, -1.6, 1.8)), ("vanes", 2, 7.2, (-8.0, 8.0, -1.7, 1.9)),
    ("housings", 2, 9.5, (-10.8, 10.8, -1.7, 1.9)), ("housings aft", 2, 12.0, (-13.6, 13.6, -1.6, 1.7)),
    ("engine bays", 2, 12.7, (-6.0, 6.0, -1.5, 1.6)), ("stern", 2, 14.0, (-6.0, 6.0, -1.0, 1.0)),
    ("tail pods", 2, 15.0, (-5.0, 5.0, -0.8, 0.8)), ("middle line", 0, 0.02, (-0.2, 15.6, -1.7, 1.9)),
    ("engine line", 0, 2.3, (2.0, 16.2, -1.6, 1.7)), ("housing side", 0, 4.5, (3.5, 16.2, -1.4, 1.4)),
    ("gun line", 0, 6.16, (5.0, 16.2, -0.8, 0.8)), ("outer wing", 0, 12.0, (10.0, 16.2, -0.6, 0.6)),
    ("wing plane", 1, 0.02, (-17.6, 17.6, -0.3, 16.3)), ("over the wing", 1, 0.9, (-5.5, 5.5, 2.0, 14.0)),
    ("under the wing", 1, -0.7, (-5.5, 5.5, 3.0, 14.0)),
)  # fmt: skip


def built(out_dir: Path) -> AssetOutputs:
    return raider.build(BuildContext(out_dir, seed=42, options=SMALL))


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def mirrored(v: list[float]) -> list[float]:
    return [-v[0], v[1], v[2]]


def inside_primitive(points: np.ndarray, c: dict, inflate: float) -> np.ndarray:
    basis = np.array([c["basis"][k] for k in ("x", "y", "z")]).T
    local = (points - np.array(c["position"])) @ basis
    if c["type"] == "box":
        return np.all(np.abs(local) <= 0.5 * np.array(c["size"]) + inflate, axis=1)
    half = 0.5 * c["height"] - c["radius"]
    along = np.clip(local[:, 2], -half, half)
    axis_point = np.column_stack([np.zeros_like(along), np.zeros_like(along), along])
    return np.linalg.norm(local - axis_point, axis=1) <= c["radius"] + inflate


@unittest.skipIf(source.missing(), source.missing())
class RaiderFighterTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        root = Path(cls._tmp.name)
        cls.dir_a, cls.dir_b = root / "a", root / "b"
        with ProcessPoolExecutor(2, mp_context=multiprocessing.get_context("spawn")) as pool:  # two runs that share nothing
            cls.out_a, _ = pool.map(built, (cls.dir_a, cls.dir_b))
        cls.manifest = manifest_io.read_manifest(cls.dir_a)
        cls.placed, cls.offset = raider.centre(raider.build_parts(raider.STYLE, BuildContext(cls.dir_a, seed=42), SMALL["spacing"]))
        cls.godot_xyz = np.concatenate([p.samples.positions for p in cls.placed if p.samples is not None])  # the hardpoints frame
        cls.hp = json.loads((cls.dir_a / raider.HARDPOINTS_NAME).read_text(encoding="utf-8"))
        cls.obj = read_obj(cls.dir_a / "raider_fighter.obj")

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    # --- files, manifest, budget ---------------------------------------------------------------------------
    def test_it_is_registered_and_every_file_is_listed(self) -> None:
        self.assertIs(ASSETS[raider.ASSET_ID], raider.build)
        expected = {"raider_fighter.obj", "raider_fighter.mtl", "hardpoints.json", "manifest.json", "raider_fighter.glb"}
        expected |= {"cockpit_interior.obj", "cockpit_interior.mtl", "raider_fighter_far.glb"}
        maps = ("albedo", "emissive", "normal", "orm")
        expected |= {f"raider_fighter_{k}{s}.png{ext}" for k in maps for s in ("", "_low") for ext in ("", ".import")}
        expected |= {f"raider_fighter_far_{k}.png{ext}" for k in maps for ext in ("", ".import")}
        for entry in self.hp["chunks"]:
            expected |= {entry["obj"], entry["obj"].replace(".obj", ".mtl"), entry["mesh"]}
        self.assertEqual({p.name for p in self.dir_a.iterdir()}, expected)
        self.assertEqual({p.name for p in self.out_a.files}, expected)
        self.assertEqual(self.out_a.warnings, ())
        self.assertEqual(self.manifest["chunks"], list(raider.CHUNK_ORDER))

    def test_the_low_texture_set_is_a_mip_level_down_and_differs(self) -> None:
        mesh = self.manifest["mesh"]
        for surface in mesh["surfaces"]:
            low = surface["detail"]["low"]
            self.assertEqual(set(low), {"albedo", "normal", "orm", "emissive"})
            for key, file in low.items():
                self.assertEqual(read_png(self.dir_a / file).shape[0], mesh["map_px"][key] // 2, file)

    def test_the_default_build_is_inside_the_fighter_budget(self) -> None:
        budget = CLASS_BUDGETS["fighter"]
        self.assertEqual(self.manifest["budget"]["class"], "fighter")
        self.assertEqual(self.manifest["budget"]["over"], [])
        self.assertLess(self.manifest["mesh"]["triangles"], budget.triangles)
        self.assertEqual(kit.ATLAS_PX, budget.atlas_px)

    def test_the_far_mesh_keeps_the_outline(self) -> None:
        self.assertEqual(len(self.manifest["mesh"]["lods"]), 1)
        assert_far_mesh_holds(self, self.dir_a, self.manifest["mesh"], self.manifest["dimensions_m"]["length"])

    # --- surface ---------------------------------------------------------------------------------------------
    def test_the_hull_parts_carry_their_layouts_and_twins_mirror(self) -> None:
        parts = {p.part.name: p for p in self.placed}
        self.assertEqual({name for name, p in parts.items() if p.part.seams}, {"wing_r", "wing_l", "hump", "nacelle_r", "nacelle_l"})
        for right, twin in (("wing_r", "wing_l"), ("nacelle_r", "nacelle_l")):
            a, b = parts[right], parts[twin]
            here = a.part.seams.evaluate(a.samples.positions, a.samples.normals, 0.02, 0.005)
            there = b.part.seams.evaluate(b.samples.positions, b.samples.normals, 0.02, 0.005)
            self.assertGreater(float(here.line.max()), 0.4, f"{right}: the samples meet its seams")
            np.testing.assert_allclose(there.line, here.line, atol=1e-9, err_msg=twin)
            np.testing.assert_allclose(there.tint, here.tint, atol=1e-9, err_msg=twin)

    # --- the paint --------------------------------------------------------------------------------------------
    def _brown(self, *kinds: str) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
        """The painted skin's sample points (authored frame), their normals, and how brown each is."""
        points, normals, cover = [], [], []
        marks = raider.markings_for(self.placed, self.offset, raider.STYLE)
        for p in self.placed:
            if p.part.name.rpartition("_")[0] in kinds or p.part.name in kinds:
                coat = next(m for m in marks[p.part.name] if m.kind == "paint")
                self.assertEqual(coat.colour, PATCH)
                points.append(p.samples.positions + self.offset)
                normals.append(p.samples.normals)
                cover.append(coat.params["cover"](p.samples.positions, p.samples.normals))
        return np.concatenate(points), np.concatenate(normals), np.concatenate(cover)

    def test_about_a_third_of_the_hull_is_brown_unevenly_on_both_sides(self) -> None:
        _, normals, brown = self._brown("wing", "hump", "nacelle")
        self.assertTrue(0.28 < float(brown.mean()) < 0.40, float(brown.mean()))
        for name, side in (("top", normals[:, 1] > 0.5), ("belly", normals[:, 1] < -0.5)):
            self.assertTrue(0.25 < float(brown[side].mean()) < 0.45, f"{name}: {float(brown[side].mean())}")
            self.assertGreater(float((brown[side] < 0.05).mean()), 0.3, f"{name}: clear cream between the patches")
            self.assertGreater(float((brown[side] > 0.8).mean()), 0.10, f"{name}: patches that are clearly brown")
        x, z = np.meshgrid(np.linspace(1.0, 10.0, 90), np.linspace(11.0, 15.5, 45))
        planform = np.column_stack([x.ravel(), np.full(x.size, 0.36), z.ravel()])
        here = raider.patches(planform)
        for name, other in (("port", planform * [-1.0, 1.0, 1.0]), ("the belly", planform * [1.0, -1.0, 1.0])):
            self.assertLess(float(np.corrcoef(here, raider.patches(other))[0, 1]), 0.5, f"{name} has its own patches")

    def test_the_patches_are_one_to_three_meters_with_blurred_edges(self) -> None:
        step = 0.05
        runs, slopes = [], []
        for x in np.linspace(-9.0, 9.0, 61):
            z = np.arange(10.6, 15.6, step)
            for line in (np.column_stack([np.full(z.size, x), np.full(z.size, 0.36), z]), np.column_stack([z - 13.0 + x, np.full(z.size, -0.36), np.full(z.size, 13.0)])):
                brown = raider.patches(line)
                slopes.append(float(np.abs(np.diff(brown)).max()) / step)
                edges = np.flatnonzero(np.diff(np.concatenate([[0], (brown > 0.5).astype(int), [0]])))
                runs += [step * (b - a) for a, b in zip(edges[::2], edges[1::2], strict=True) if a > 0 and b < z.size]
        self.assertTrue(0.6 < float(np.median(runs)) < 2.0, f"a cut across a patch: {np.median(runs)}")
        self.assertLess(float(np.percentile(runs, 95)), 4.0)
        self.assertLess(float(np.percentile(slopes, 90)), 4.0, "an edge fades over a quarter of a meter or more")

    def test_the_paint_is_warm_cream_and_a_brown_with_a_little_mauve(self) -> None:
        cream, brown = (linear_to_srgb(np.array(c)) for c in (raider.STYLE.material("hull").albedo, PATCH))
        self.assertTrue(cream[0] > cream[1] > cream[2] * 1.1, "warm and pale")
        self.assertTrue(brown[0] > brown[1] and brown[0] > brown[2] and brown[2] > 0.9 * brown[1], "brown toward mauve, not toward yellow")
        light, dark = (float(np.dot(c, (0.2126, 0.7152, 0.0722))) for c in (raider.STYLE.material("hull").albedo, PATCH))
        self.assertLess(dark / light, 0.45)
        self.assertGreater(raider.STYLE.panel_line_darkness, 1.5 * dark / light, "a panel line is fainter than a patch")

    def test_the_maps_carry_the_cream_and_the_patches(self) -> None:
        cream, brown = np.array(raider.STYLE.material("hull").albedo), np.array(PATCH)
        for suffix in ("", "_low"):
            albedo = srgb_to_linear(read_png(self.dir_a / f"raider_fighter_albedo{suffix}.png")[..., :3].astype(float) / 255.0)
            metal = read_png(self.dir_a / f"raider_fighter_orm{suffix}.png")[..., 2].astype(float) / 255.0
            paint = np.abs(metal - raider.STYLE.material("hull").metallic) < 0.04
            t = (albedo[paint] - brown) @ (cream - brown) / float((cream - brown) @ (cream - brown))
            self.assertGreater(float((t > 0.75).mean()), 0.35, f"{suffix}: cream")
            self.assertGreater(float((t < 0.25).mean()), 0.12, f"{suffix}: brown")

    def test_the_open_stern_and_its_bays_are_dark(self) -> None:
        dark = max(raider.STYLE.material("hull_dark").albedo)
        self.assertLess(dark, 0.1 * raider.STYLE.material("hull").albedo[1])
        inside = np.array([[2.8, 0.36, 13.8], [2.0, 0.0, 14.6], [2.3, 0.8, 12.8], [3.6, 0.5, 13.3]])
        self.assertEqual(float(raider._on_the_skin(inside, np.tile([0.0, 0.0, 1.0], (4, 1))).max()), 0.0, "no patch inside")
        for name in ("wing_r", "nacelle_r"):
            mesh = next(p for p in self.placed if p.part.name == name).part.mesh
            roles = np.array([m.name for m in mesh.materials])[mesh.face_material]
            tris = mesh.vertices[mesh.faces] + self.offset
            c, n = tris.mean(axis=1), np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
            n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
            box = (np.abs(c[:, 0]) < 3.5) & (c[:, 2] > 13.2) if name == "wing_r" else (np.abs(c[:, 0]) < 3.5) & (c[:, 2] > 13.12) & (n[:, 2] > 0.95)
            self.assertGreater(int(box.sum()), 10, name)
            self.assertEqual(set(roles[box]), {"rd_hull_dark"}, name)
        skin = np.array([[3.3, -1.1, 12.4], [2.0, -1.12, 13.0]])
        self.assertFalse(hull.in_bays(skin, np.tile([0.0, -1.0, 0.0], (2, 1))).any(), "the housing's belly outside the bays is painted")
        glass = np.array([[0.2, 0.9, 5.0], [0.2, 1.4, 7.2]])
        self.assertEqual(float(raider._on_the_skin(glass, np.tile([0.0, 0.8, -0.6], (2, 1))).max()), 0.0, "no patch on the dark glass")
        self.assertGreater(raider.STYLE.material("nozzle_throat").emissive_strength, 0.0, "the glow deep in the bays stays")

    # --- metal, not plastic ---------------------------------------------------------------------------
    def test_both_texture_sets_read_as_metal_not_plastic(self) -> None:
        for suffix in ("", "_low"):
            orm = read_png(self.dir_a / f"raider_fighter_orm{suffix}.png").astype(float) / 255.0
            albedo = read_png(self.dir_a / f"raider_fighter_albedo{suffix}.png")
            rough, metal = orm[..., 1], orm[..., 2]
            hull = metal > 0.05  # the atlas's filled texels: nothing on the raider is fully dielectric but the canopy
            self.assertGreater(float(hull.mean()), 0.3, suffix)
            paint = hull & (metal > 0.3) & (metal < 0.6)
            bare = hull & (metal >= 0.65)
            self.assertGreater(float(paint.sum()) / hull.sum(), 0.25, f"{suffix}: painted metal, the wings above all")
            self.assertGreater(float(bare.sum()) / hull.sum(), 0.05, f"{suffix}: slats, pods, barrels and edges are bare")
            self.assertLess(float(np.median(rough[bare])), float(np.median(rough[paint])), f"{suffix}: bare metal is smoother")
            spread = np.percentile(rough[paint], 90) - np.percentile(rough[paint], 10)
            self.assertGreater(float(spread), 0.12, f"{suffix}: the paint's roughness breaks up (no wet or matte plastic)")
            self.assertTrue(0.3 < float(np.median(rough[paint])) < 0.85, suffix)
            self.assertEqual(albedo.shape[:2], orm.shape[:2])
            housing = np.abs(metal - 0.72) < 0.02
            self.assertGreater(float(np.median(rough[housing])), 0.6, f"{suffix}: no hard glint on the slats and pods")
        self.assertEqual([s["coat"] for s in self.manifest["mesh"]["surfaces"]], [COAT])

    # --- the shape -------------------------------------------------------------------------------------------
    def test_dimensions_are_the_references(self) -> None:
        d = self.manifest["dimensions_m"]
        self.assertAlmostEqual(d["length"], raider.REFERENCE_LENGTH_M, delta=0.02)
        self.assertAlmostEqual(d["span"], 34.717, delta=0.02)
        self.assertAlmostEqual(d["height"], 3.31, delta=0.02)
        self.assertEqual((d["length"], d["span"]), (self.hp["length_m"], self.hp["span_m"]))

    def test_it_draws_the_models_own_shape(self) -> None:
        model, _ = source.reference()
        shown = Mesh.concatenate(p.part.mesh for p in self.placed if p.hull)
        shown = shown.vertices[shown.faces] + self.offset
        result = compare.compare_shapes(model, shown, float(np.ptp(model[..., 2])))
        self.assertEqual(compare.judge({n: v.iou for n, v in result.views.items()}, result.ratios), [])
        self.assertGreater(min(v.iou for v in result.views.values()), 0.99)
        shown = shown[np.abs(shown[..., 0]).max(axis=1) > 1e-4]  # less the walls closing the wing's halves inside, where they meet
        model, shown = without_backs(model), without_backs(shown)
        for name, axis, at, window in SECTIONS:
            score = sections.section_score(model, shown, sections.SectionPlane(name, axis, at, window), pixel_m=0.02)
            self.assertGreater(score.iou, 0.95, name)

    def test_no_two_faces_lie_in_one_plane_and_flicker(self) -> None:
        parts = [(p.part.name, p.part.mesh) for p in self.placed if p.hull]
        self.assertEqual(flicker_hits(parts, gap_m=0.0055, min_area_m2=0.02, pieces=True), [])

    # --- frames, symmetry, chunks ----------------------------------------------------------------------------
    def test_the_samples_are_centred_and_the_aabb_is_the_hulls(self) -> None:
        np.testing.assert_allclose(self.godot_xyz.mean(axis=0), [0.0, 0.0, 0.0], atol=1e-6)
        np.testing.assert_allclose(self.obj.vertices.min(axis=0), self.manifest["aabb_min"], atol=2e-4)
        np.testing.assert_allclose(self.obj.vertices.max(axis=0), self.manifest["aabb_max"], atol=2e-4)

    def test_sample_positions_are_exactly_mirror_symmetric_in_x(self) -> None:
        key = lambda a: a[np.lexsort((a[:, 2], a[:, 1], a[:, 0]))]  # noqa: E731
        np.testing.assert_allclose(key(self.godot_xyz), key(self.godot_xyz * np.array([-1.0, 1.0, 1.0])), atol=SYM_TOL)

    def test_each_chunk_sits_at_its_parts_samples_centroid(self) -> None:
        self.assertEqual([c["name"] for c in self.hp["chunks"]], list(raider.CHUNK_ORDER))
        offsets = {}
        for entry in self.hp["chunks"]:
            members = [p.samples.positions for p in self.placed if raider.chunk_of(p.part.name) == entry["name"] and p.samples is not None]
            np.testing.assert_allclose(entry["offset"], np.concatenate(members).mean(axis=0), atol=2e-5)
            self.assertTrue((self.dir_a / entry["mesh"]).is_file())
            offsets[entry["name"]] = np.array(entry["offset"])
        self.assertLess(offsets["wing_l"][0], -2.0 * raider.SCALE)
        self.assertGreater(offsets["wing_r"][0], 2.0 * raider.SCALE)
        self.assertAlmostEqual(float(offsets["hump"][0]), 0.0, places=4)
        self.assertGreater(offsets["nacelle_r"][2], offsets["hump"][2], "the housings are behind the ridge's middle")

    # --- hardpoints contract -----------------------------------------------------------------------------------
    def test_hardpoints_schema(self) -> None:
        hp = self.hp
        for key in ("asset_id", "frame", "units", "length_m", "span_m", "height_m", "mass_kg", "inertia_estimate_kg_m2",
                    "center_of_mass", "cockpit_camera", "chase_anchor", "muzzles", "pods", "rcs", "collision", "chunks"):
            self.assertIn(key, hp)
        self.assertEqual((hp["asset_id"], hp["frame"], hp["units"]), ("raider_fighter", "godot", "m"))
        self.assertAlmostEqual(hp["mass_kg"], raider.MASS_KG, delta=0.01)
        self.assertEqual(len(hp["center_of_mass"]), 3)
        self.assertIn("position", hp["cockpit_camera"])
        self.assertIn("position", hp["chase_anchor"])
        self.assertGreater(hp["chase_anchor"]["position"][2], hp["length_m"] * 0.5, "behind the ship")

    def test_two_pods_one_per_side_each_with_main_and_retro(self) -> None:
        pods = {p["name"]: p for p in self.hp["pods"]}
        self.assertEqual(set(pods), {"l", "r"})
        self.assertEqual((pods["l"]["side"], pods["r"]["side"]), ("left", "right"))
        for p in pods.values():
            self.assertEqual(p["main"]["exhaust"], [0.0, 0.0, 1.0])
            self.assertEqual(p["retro"]["exhaust"], [0.0, 0.0, -1.0])
            self.assertGreater(p["main"]["radius"], p["retro"]["radius"])
            self.assertGreater(p["main"]["position"][2], p["retro"]["position"][2], "main aft of retro")
        np.testing.assert_allclose(pods["l"]["main"]["position"], mirrored(pods["r"]["main"]["position"]), atol=SYM_TOL)
        np.testing.assert_allclose(pods["l"]["retro"]["position"], mirrored(pods["r"]["retro"]["position"]), atol=SYM_TOL)
        self.assertLess(pods["l"]["main"]["position"][0], 0.0)

    def test_nozzle_y_equals_centre_of_mass_y(self) -> None:
        com_y = self.hp["center_of_mass"][1]
        self.assertEqual(self.hp["center_of_mass"][0], 0.0)
        for p in self.hp["pods"]:
            for key in ("main", "retro"):
                self.assertAlmostEqual(p[key]["position"][1], com_y, delta=1e-6, msg=(p["name"], key))

    def test_the_main_exits_are_the_rearmost_points_of_the_hull_at_their_axes(self) -> None:
        for p in self.hp["pods"]:
            d = self.godot_xyz - np.array(p["main"]["position"])
            near_axis = np.hypot(d[:, 0], d[:, 1]) < p["main"]["radius"] + 0.2 * raider.SCALE
            self.assertAlmostEqual(float(self.godot_xyz[near_axis, 2].max()), p["main"]["position"][2], delta=0.01 * raider.SCALE)

    def test_four_forward_muzzles_left_and_right_taking_turns(self) -> None:
        muzzles = self.hp["muzzles"]
        self.assertEqual([m["name"] for m in muzzles], list(raider.MUZZLE_ORDER))
        for m in muzzles:
            self.assertEqual(m["direction"], [0.0, 0.0, -1.0])
        sides = [np.sign(m["position"][0]) for m in muzzles]
        self.assertEqual(sides, [-1.0, 1.0, -1.0, 1.0], "alternating fire alternates sides")
        for m in muzzles:
            nearest = float(np.linalg.norm(self.godot_xyz - np.array(m["position"]), axis=1).min())
            self.assertLess(nearest, 0.12 * raider.SCALE, m["name"])

    def test_cosmetic_rcs_ports_carry_pilot_terms(self) -> None:
        self.assertGreaterEqual(len(self.hp["rcs"]), 4)
        for port in self.hp["rcs"]:
            self.assertTrue(set(port["tags"]) <= PILOT_TERMS, port)
            self.assertAlmostEqual(float(np.linalg.norm(port["exhaust"])), 1.0, places=4)

    def test_collision_primitives_cover_the_surface_and_stay_close(self) -> None:
        shapes = self.hp["collision"]
        names = [c["name"] for c in shapes]
        self.assertEqual(len(names), len(set(names)), "unique names")
        self.assertEqual({"hump", "nacelle_l", "nacelle_r"} <= set(names), True)
        self.assertEqual(sum(1 for n in names if n.startswith("wing_l_step")), sum(1 for n in names if n.startswith("wing_r_step")))
        inside = np.zeros(len(self.godot_xyz), dtype=bool)
        for c in shapes:
            inside |= inside_primitive(self.godot_xyz, c, inflate=0.15 * raider.SCALE)
        self.assertGreaterEqual(float(inside.mean()), 0.97, "at least 97 % of the surface samples")
        lo, hi = self.godot_xyz.min(axis=0), self.godot_xyz.max(axis=0)
        for c in shapes:
            basis = np.array([c["basis"][k] for k in ("x", "y", "z")]).T
            np.testing.assert_allclose(basis.T @ basis, np.eye(3), atol=1e-4)
            self.assertAlmostEqual(float(np.linalg.det(basis)), 1.0, places=3)
            if c["type"] == "box":
                corners = np.array([[sx, sy, sz] for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]) * 0.5 * np.array(c["size"])
                extent = corners @ basis.T + np.array(c["position"])
            else:
                half = 0.5 * c["height"] - c["radius"]  # `height` includes both caps
                ends = np.array([[0, 0, -half], [0, 0, half]]) @ basis.T + np.array(c["position"])
                extent = np.concatenate([ends - c["radius"], ends + c["radius"]])
            self.assertTrue(np.all(extent.min(axis=0) >= lo - 0.5 * raider.SCALE) and np.all(extent.max(axis=0) <= hi + 0.5 * raider.SCALE), c["name"])

    def test_the_obj_is_valid_and_bounds_the_samples(self) -> None:
        v = self.obj.vertices
        self.assertGreater(len(v), 0)
        self.assertTrue(np.all(np.isfinite(v)))
        np.testing.assert_allclose(v.min(axis=0)[[0, 2]], self.godot_xyz.min(axis=0)[[0, 2]], atol=0.15 * raider.SCALE)
        np.testing.assert_allclose(v.max(axis=0)[[0, 2]], self.godot_xyz.max(axis=0)[[0, 2]], atol=0.15 * raider.SCALE)

    def test_the_hit_volume_reaches_the_wing_tips_and_the_nozzles(self) -> None:
        def hit(point: np.ndarray, inflate: float) -> bool:
            return any(inside_primitive(point[None], c, inflate).any() for c in self.hp["collision"])

        self.assertTrue(hit(np.array([16.7, 0.0, 15.77]) - self.offset, 0.1 * raider.SCALE), "the leading edge by the tip")
        for p in self.hp["pods"]:
            self.assertTrue(hit(np.array(p["main"]["position"]) - [0.0, 0.0, 0.04], 0.0), p["name"])

    # --- lights and cockpit ----------------------------------------------------------------------------------
    def test_port_is_the_ships_left_and_starboard_its_right_on_the_wingtips(self) -> None:
        # -X is the ship's left (DamageZones: +X right, +Y up, -Z forward).
        half_span = 0.5 * self.hp["span_m"]
        self.assertLess(self.hp["nav_lights"]["port"][0], -half_span, "port is past the left wingtip")
        self.assertGreater(self.hp["nav_lights"]["starboard"][0], half_span, "starboard past the right one")
        self.assertEqual(self.hp["nav_lights"]["port"], [-self.hp["nav_lights"]["starboard"][0], *self.hp["nav_lights"]["starboard"][1:]], "a mirrored pair")

    def test_the_top_light_is_on_top_of_the_hump(self) -> None:
        top = self.hp["nav_lights"]["top"]
        self.assertEqual(top[0], 0.0)
        self.assertGreater(top[1], self.manifest["aabb_max"][1] + 0.1, "above the hump")
        self.assertGreater(top[2], self.hp["cockpit_camera"]["position"][2], "behind the canopy: +Z is aft")

    def test_the_top_lamp_stands_over_the_hump_and_reaches_it(self) -> None:
        lamp, top = self.hp["nav_lights"]["top_lamp"], self.hp["nav_lights"]["top"]
        self.assertEqual(lamp[0], 0.0)
        self.assertGreater(lamp[1], top[1], "it shines down on the hump")
        self.assertGreater(self.hp["nav_lights"]["top_lamp_range_m"], lamp[1] - top[1], "the hump is within its range")

    def test_the_cabin_glow_is_at_the_canopy_panel(self) -> None:
        cabin, eye = self.hp["nav_lights"]["cabin"], self.hp["cockpit_camera"]["position"]
        self.assertEqual(cabin[0], 0.0)
        self.assertLess(abs(cabin[2] - eye[2]), 1.0 * raider.SCALE, "over the pilot: the panel is above the eye")
        self.assertLess(self.hp["nav_lights"]["cabin_range_m"], 3.0 * raider.SCALE, "it stays on the hump's front: the wings are outside it")


    def test_the_eye_sits_behind_the_windscreen_and_the_cabin_wears_its_light(self) -> None:
        eye = np.array(self.hp["cockpit_camera"]["position"])
        np.testing.assert_allclose(eye + self.offset, hull.EYE, atol=1e-4)
        self.assertEqual(set(self.hp["screens"]), {"octagon", "left", "right"})
        rows = [line.split() for line in (self.dir_a / "cockpit_interior.obj").read_text(encoding="utf-8").splitlines() if line.startswith("v ")]
        self.assertEqual({len(r) for r in rows}, {7}, "every vertex has its share of light")
        light = np.array([[float(v) for v in r[4:]] for r in rows])
        self.assertTrue(0.0 <= float(light.min()) and float(light.max()) <= 1.0)
        self.assertLess(float(np.percentile(light, 5)), 0.35, "dark recesses")
        self.assertGreater(float(np.percentile(light, 95)), 0.75, "lit lamps")
        dome = self.hp["target_dome"]
        away = np.array(dome["center"]) - eye
        self.assertTrue(away[2] < -0.3 and away[1] < 0.0 < away[0], "the dome of light stands ahead, low and to starboard")
        self.assertTrue(0.02 < dome["radius_m"] < 0.05)
        mesh = cockpit.interior()
        self.assertLess(len(mesh.faces), 60_000, "a cabin's worth of triangles")

    # --- determinism, options --------------------------------------------------------------------------------
    def test_same_seed_gives_byte_identical_output(self) -> None:
        for path in sorted(self.dir_a.iterdir()):
            self.assertEqual(sha256(path), sha256(self.dir_b / path.name), path.name)

    def test_invalid_options_are_refused(self) -> None:
        for bad in ({"spacing": 0.0}, {"spacing": -1.0}):
            with self.assertRaisesRegex(ValueError, "spacing"):
                raider.build(BuildContext(self.dir_a / "bad", seed=1, options={**SMALL, **bad}))


class MetalFinishTests(unittest.TestCase):
    """``textures.metal_finish``: roughness per panel, dirt rough and dull; nothing without the style's parameters."""

    POS = np.stack(np.meshgrid(np.linspace(0.0, 5.0, 60), np.linspace(0.0, 5.0, 60), [0.0], indexing="ij"), axis=-1).reshape(-1, 3)

    def test_roughness_steps_between_panels_and_only_on_paint(self) -> None:
        n = len(self.POS)
        painted = self.POS[:, 0] < 2.5
        r, m = metal_finish({"panel_m": 1.0, "panel_rough": 0.12}, self.POS, painted, np.full(n, 0.5), np.full(n, 0.45), np.zeros(n), 3)
        np.testing.assert_allclose(r[~painted], 0.5)
        np.testing.assert_allclose(m, 0.45)
        cells = {tuple(np.floor(p).astype(int)): v for p, v in zip(self.POS[painted], r[painted])}
        self.assertGreater(len(set(np.round(list(cells.values()), 6))), 3, "each panel its own roughness")
        self.assertLessEqual(float(np.abs(r - 0.5).max()), 0.12 + 1e-9)

    def test_dirt_is_rougher_and_duller(self) -> None:
        n = len(self.POS)
        dirt = np.linspace(0.0, 1.0, n)
        r, m = metal_finish({"dirt_rough": 0.3, "dirt_metal": 0.5}, self.POS, np.ones(n, bool), np.full(n, 0.5), np.full(n, 0.6), dirt, 3)
        np.testing.assert_allclose(r, 0.5 + 0.3 * dirt)
        np.testing.assert_allclose(m, 0.6 * (1.0 - 0.5 * dirt))

    def test_without_parameters_it_changes_nothing(self) -> None:
        n = len(self.POS)
        r, m = metal_finish({}, self.POS, np.ones(n, bool), np.full(n, 0.5), np.full(n, 0.6), np.ones(n), 3)
        np.testing.assert_allclose(r, 0.5)
        np.testing.assert_allclose(m, 0.6)


class RaiderStyleTests(unittest.TestCase):
    def test_paint_is_metal_and_bare_metal_is_smoother(self) -> None:
        from tools.procgen.styles.raider import RAIDER

        for role in ("hull", "hull_panel", "stripe"):
            m = RAIDER.material(role)
            self.assertTrue(0.3 <= m.metallic <= 0.6 and 0.4 <= m.roughness_value <= 0.7, role)
        for role in ("hull_metal", "hull_dark", "nozzle", "barrel"):
            m = RAIDER.material(role)
            self.assertGreaterEqual(m.metallic, 0.7, role)
            self.assertLess(m.roughness_value, RAIDER.material("hull").roughness_value, role)
        self.assertNotIn("paint_roughness", RAIDER.extra, "no flat matte override")

    def test_style_provides_every_role_and_the_canopy_is_dark_and_opaque(self) -> None:
        from tools.procgen.styles import REQUIRED_ROLES
        from tools.procgen.styles.raider import RAIDER

        for role in REQUIRED_ROLES:
            self.assertIn(role, RAIDER.materials)
        canopy = RAIDER.material("canopy_glass")
        self.assertEqual(canopy.transmittance, 0.0)
        self.assertLess(max(canopy.albedo), 0.02)
        self.assertGreater(RAIDER.panel_tint_jitter, 0.1)

    def test_hull_is_a_worn_grey_brown(self) -> None:
        from tools.procgen.core.color import linear_to_srgb
        from tools.procgen.styles.raider import RAIDER

        r, g, b = (float(c) * 255 for c in linear_to_srgb(np.array(RAIDER.material("hull").albedo)))
        self.assertAlmostEqual(r, 0xA8, delta=2)
        self.assertAlmostEqual(g, 0x9F, delta=2)
        self.assertAlmostEqual(b, 0x96, delta=2)
        self.assertGreater(r, b, "warm: brown-grey, not blue-grey")


if __name__ == "__main__":
    unittest.main()
