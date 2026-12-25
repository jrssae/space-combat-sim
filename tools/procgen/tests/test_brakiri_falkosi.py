"""``brakiri_falkosi``: files, the class budget with the half-size low set and the far mesh, the paint, the shape against its source model
(outlines and sections), frames and symmetry, chunks and joints, the hardpoints contract (one gravity drive, two guns, the loadout), the
cabin, collision coverage, mass and inertia from the hull, determinism."""

from __future__ import annotations

import hashlib
import json
import multiprocessing
import tempfile
import unittest
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS, NEEDS_SOURCE
from tools.procgen.assets import brakiri_falkosi as bf
from tools.procgen.assets import faction_fighter as kit
from tools.procgen.assets.starfury_aurora import centre
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import CLASS_BUDGETS
from tools.procgen.core.context import AssetOutputs, BuildContext
from tools.procgen.core.coplanar import flicker_hits
from tools.procgen.core.geometry import Mesh
from tools.procgen.core.image import read_png
from tools.procgen.core.obj import read_obj
from tools.procgen.parts import brakiri_falkosi as parts
from tools.procgen.parts import brakiri_falkosi_source as source
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds
from tools.refview import compare, sections

SMALL = {"atlas_px": 1024, "spacing": 0.12}  # a quick build: the design is the same, the maps are small
PILOT_TERMS = {
    "sway_left", "sway_right", "heave_up", "heave_down", "pitch_up", "pitch_down",
    "yaw_left", "yaw_right", "roll_left", "roll_right",
}  # fmt: skip
UP, OUT, AHEAD = np.array([[0.0, 1.0, 0.0]]), np.array([[1.0, 0.0, 0.0]]), np.array([[0.0, 0.0, -1.0]])


def built(out_dir: Path) -> AssetOutputs:
    return bf.build(BuildContext(out_dir, seed=42, options=SMALL))


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def inside_box(points: np.ndarray, c: dict, inflate: float) -> np.ndarray:
    """Points inside a hardpoints collision box grown by ``inflate`` meters."""
    basis = np.array([c["basis"][k] for k in ("x", "y", "z")]).T
    return np.all(np.abs((points - np.array(c["position"])) @ basis) <= 0.5 * np.array(c["size"]) + inflate, axis=1)


@unittest.skipIf(source.missing(), source.missing())
class FalkosiTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        root = Path(cls._tmp.name)
        cls.dir_a, cls.dir_b = root / "a", root / "b"
        with ProcessPoolExecutor(2, mp_context=multiprocessing.get_context("spawn")) as pool:  # two runs that share nothing
            cls.out_a, _ = pool.map(built, (cls.dir_a, cls.dir_b))
        cls.manifest = manifest_io.read_manifest(cls.dir_a)
        cls.placed, cls.offset = centre(bf.build_parts(BuildContext(cls.dir_a, seed=42), SMALL["spacing"]))
        cls.samples = np.concatenate([p.samples.positions for p in cls.placed if p.samples is not None])
        cls.hp = json.loads((cls.dir_a / "hardpoints.json").read_text(encoding="utf-8"))
        cls.obj = read_obj(cls.dir_a / "brakiri_falkosi.obj")

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def mesh(self, name: str) -> Mesh:
        return next(p.part.mesh for p in self.placed if p.part.name == name)

    # --- files, manifest, budget ---------------------------------------------------------------------------
    def test_it_is_registered_and_every_file_is_listed(self) -> None:
        self.assertIs(ASSETS[bf.ASSET_ID], bf.build)
        self.assertIn(bf.ASSET_ID, NEEDS_SOURCE)
        name = bf.ASSET_ID
        expected = {f"{name}.obj", f"{name}.mtl", "hardpoints.json", "manifest.json", f"{name}.glb", "cockpit_interior.obj", "cockpit_interior.mtl", f"{name}_far.glb"}
        expected |= {f"{name}_{k}{s}.png{ext}" for k in ("albedo", "emissive", "normal", "orm") for s in ("", "_low") for ext in ("", ".import")}
        expected |= {f"{name}.glb.import", f"{name}_chunk_hull.glb.import"}  # the meshes with the drive's surface
        expected |= {f"{name}_far_{k}.png{ext}" for k in ("albedo", "emissive", "normal", "orm") for ext in ("", ".import")}
        for entry in self.hp["chunks"]:
            expected |= {entry["obj"], entry["obj"].replace(".obj", ".mtl"), entry["mesh"]}
        self.assertEqual({p.name for p in self.dir_a.iterdir()}, expected)
        self.assertEqual({p.name for p in self.out_a.files}, expected)

    def test_the_low_texture_set_is_a_mip_level_down_glow_map_included(self) -> None:
        mesh = self.manifest["mesh"]
        for surface in mesh["surfaces"]:
            low = surface["detail"]["low"]
            self.assertEqual(set(low), {"albedo", "normal", "orm", "emissive"})
            for key, file in low.items():
                self.assertEqual(read_png(self.dir_a / file).shape[0], mesh["map_px"][key] // 2, file)
            self.assertEqual(surface["coat"], bf.COAT, "nearly matt, as the Avioki")

    def test_the_default_build_is_inside_the_fighter_budget(self) -> None:
        budget = CLASS_BUDGETS["fighter"]
        self.assertEqual((self.manifest["budget"]["class"], self.manifest["budget"]["over"], self.manifest["budget"]["low_shrink"]), ("fighter", [], 2))
        self.assertLess(self.manifest["mesh"]["triangles"], budget.triangles)
        self.assertEqual(kit.ATLAS_PX, budget.atlas_px)

    def test_the_far_mesh_keeps_the_outline(self) -> None:
        self.assertEqual(len(self.manifest["mesh"]["lods"]), 1)
        assert_far_mesh_holds(self, self.dir_a, self.manifest["mesh"], self.manifest["dimensions_m"]["length"])

    def test_invalid_options_are_refused(self) -> None:
        with self.assertRaisesRegex(ValueError, "spacing"):
            bf.build(BuildContext(self.dir_a / "bad", seed=42, options={**SMALL, "spacing": 0.0}))

    # --- the paint -------------------------------------------------------------------------------------------
    def test_the_paint_is_the_aviokis_with_yellow_bands_and_a_badge(self) -> None:
        hull = np.array(bf.STYLE.material("hull").albedo)
        self.assertGreater(hull[1], max(hull[0], hull[2]), "gray-green")
        at = lambda cover, point, normal: float(cover(np.array([point]), normal)[0])  # noqa: E731
        for side in (-1.0, 1.0):
            self.assertEqual(at(parts.wing_bands, (side * 5.0, 4.0, 11.4), UP), 1.0, "the wide band near the tip")
            self.assertEqual(at(parts.wing_bands, (side * 3.0, 3.0, 11.4), UP), 0.0, "bare plates inboard")
        self.assertEqual(at(parts.fin_bands, (0.0, -3.7, 12.0), OUT), 1.0)
        self.assertEqual(at(parts.groove, (0.7, 1.56, 1.0), AHEAD), 1.0, "the dark groove the guns lie in")

    def test_the_drives_light_is_round_the_domes_foot_and_not_on_its_point(self) -> None:
        foot, aft = np.array([[0.0, parts.DOME[1] + 0.45, parts.FLOOR_Z]]), np.array([[0.0, 0.0, 1.0]])
        self.assertGreater(float(parts.drive_glow(foot, aft)[0]), 0.9)
        self.assertEqual(float(parts.dome_glow(np.array([parts.DOME]), aft)[0]), 0.0)
        marks = bf.markings_for(self.offset)
        self.assertEqual({name for name, found in marks.items() if any("strength" in m.params for m in found)}, {"body", "dome"}, "nothing else is lit")

    # --- the shape -------------------------------------------------------------------------------------------
    def test_dimensions_are_the_references(self) -> None:
        d = self.manifest["dimensions_m"]
        self.assertAlmostEqual(d["length"], bf.REFERENCE_LENGTH_M, delta=0.02)
        self.assertAlmostEqual(d["span"], 12.07, delta=0.05)
        self.assertAlmostEqual(d["height"], 8.73, delta=0.05)

    def test_it_draws_the_models_own_shape(self) -> None:
        model = source.reference()[0]
        whole = Mesh.concatenate(p.part.mesh for p in self.placed)
        shape = whole.vertices[whole.faces] + self.offset
        result = compare.compare_shapes(model, shape, float(np.ptp(model[..., 2])))
        self.assertEqual(compare.judge({n: v.iou for n, v in result.views.items()}, result.ratios), [])
        self.assertGreater(min(v.iou for v in result.views.values()), 0.97)
        for name, axis, at, window in bf.SECTION_PLANES:
            score = sections.section_score(model, shape, sections.SectionPlane(name, axis, at, window), bf.SECTION_PIXEL_M)
            self.assertGreater(score.iou, 0.9, f"{name} at {at}")

    def test_no_two_faces_lie_in_one_plane_and_flicker(self) -> None:
        self.assertEqual(flicker_hits([(p.part.name, p.part.mesh) for p in self.placed], gap_m=0.0055, min_area_m2=0.02, pieces=True), [])

    # --- frames, symmetry, chunks --------------------------------------------------------------------------
    def test_the_samples_are_centered_and_the_box_is_the_hulls(self) -> None:
        np.testing.assert_allclose(self.samples.mean(axis=0), [0.0, 0.0, 0.0], atol=1e-6)
        np.testing.assert_allclose(self.obj.vertices.min(axis=0), self.manifest["aabb_min"], atol=2e-4)
        np.testing.assert_allclose(self.obj.vertices.max(axis=0), self.manifest["aabb_max"], atol=2e-4)

    def test_sample_positions_are_exactly_mirror_symmetric_in_x(self) -> None:
        key = lambda a: a[np.lexsort((a[:, 2], a[:, 1], a[:, 0]))]  # noqa: E731
        np.testing.assert_allclose(key(self.samples), key(self.samples * np.array([-1.0, 1.0, 1.0])), atol=1e-6)

    def test_the_chunks_are_the_hull_the_nose_and_three_wings_each_with_its_joint(self) -> None:
        self.assertEqual([c["name"] for c in self.hp["chunks"]], list(bf.CHUNK_ORDER))
        for entry in self.hp["chunks"]:
            self.assertTrue((self.dir_a / entry["mesh"]).is_file())
        joints = {c["name"]: np.array(c["joint"]) + self.offset for c in self.hp["chunks"]}
        self.assertAlmostEqual(joints["wing_r"][0], parts.WING_X, places=3)
        self.assertAlmostEqual(joints["wing_l"][0], -parts.WING_X, places=3)
        self.assertAlmostEqual(joints["nose"][2], parts.NOSE_Z, places=3)
        self.assertAlmostEqual(joints["fin"][1], parts.FIN_Y, places=3)
        self.assertEqual({bf.chunk_of(n) for n in ("nose", "canopy", "gun_l", "gun_r")}, {"nose"})
        self.assertEqual({bf.chunk_of(n) for n in ("body", "floor", "dome", "jets_r")}, {"hull"})

    # --- hardpoints ------------------------------------------------------------------------------------------
    def test_the_drive_is_in_the_dome_and_the_braking_jets_blow_ahead_of_the_collars(self) -> None:
        pods = self.hp["pods"]
        self.assertEqual([(p["name"], p["side"]) for p in pods], [("l", "left"), ("r", "right")])
        lo, hi = self.mesh("dome").bounds()
        for pod in pods:
            np.testing.assert_allclose(pod["main"]["exhaust"], [0.0, 0.0, 1.0], atol=1e-6)
            np.testing.assert_allclose(pod["retro"]["exhaust"], [0.0, 0.0, -1.0], atol=1e-6)
            self.assertLess(abs(pod["main"]["position"][0]), hi[0])
            self.assertAlmostEqual(pod["main"]["position"][2], float(hi[2]), delta=0.02)
        mains = np.array([p["main"]["position"] for p in pods])
        self.assertAlmostEqual(float(mains[:, 1].mean()), self.hp["center_of_mass"][1], places=4, msg="no pitch from the mains")
        self.assertAlmostEqual(float(mains[:, 0].sum()), 0.0, places=4)

    def test_two_forward_guns_taking_turns_and_the_loadout_holds(self) -> None:
        muzzles = self.hp["muzzles"]
        self.assertEqual([m["name"] for m in muzzles], list(bf.MUZZLE_ORDER))
        for m, side in zip(muzzles, ("l", "r"), strict=True):
            np.testing.assert_allclose(m["direction"], [0.0, 0.0, -1.0], atol=1e-6)
            self.assertAlmostEqual(float(self.mesh(f"gun_{side}").vertices[:, 2].min()), m["position"][2], delta=0.08, msg="just inside the barrel's mouth")
        np.testing.assert_allclose(muzzles[0]["position"], np.array(muzzles[1]["position"]) * [-1.0, 1.0, 1.0], atol=1e-6)
        self.assertEqual(loadout.problems(self.hp, loadout.read(), bf.ASSET_ID), [])
        self.assertEqual(loadout.read()["weapons"]["falkosi_bolt"]["barrels"], len(muzzles))

    def test_side_jets_carry_pilot_terms_and_cover_every_turn(self) -> None:
        rcs = self.hp["rcs"]
        self.assertEqual(len({r["name"] for r in rcs}), 12)
        tags = set()
        for r in rcs:
            self.assertTrue(r["tags"] and set(r["tags"]) <= PILOT_TERMS, r)
            tags |= set(r["tags"])
            self.assertLess(float(np.linalg.norm(self.samples - np.array(r["position"]), axis=1).min()), 0.2, f"{r['name']}: on the skin")
        self.assertEqual(tags, PILOT_TERMS)

    def test_the_eye_is_in_the_cabin_and_the_lights_past_the_wing_tips(self) -> None:
        eye = np.array(self.hp["cockpit_camera"]["position"])
        np.testing.assert_allclose(eye + self.offset, parts.EYE, atol=1e-4)
        self.assertEqual(set(self.hp["screens"]), {"octagon", "left", "right"})
        cabin = read_obj(self.dir_a / "cockpit_interior.obj").vertices - eye
        self.assertGreater(float(np.linalg.norm(cabin, axis=1).min()), 0.12, "nothing in the pilot's face")
        lights, half = self.hp["nav_lights"], 0.5 * self.manifest["dimensions_m"]["span"]
        self.assertLess(lights["port"][0], -half)
        self.assertGreater(lights["starboard"][0], half)
        self.assertGreater(lights["top_lamp"][1], lights["top"][1])

    def test_mass_and_inertia_come_from_the_hull(self) -> None:
        area = sum(p.part.mesh.area() for p in self.placed if p.hull)
        self.assertAlmostEqual(self.hp["mass_kg"], area * kit.AREAL_DENSITY_KG_M2, delta=kit.MASS_ROUND_KG)
        self.assertLess(self.hp["mass_kg"], 24000.0, "under half the Starfury's 48 t")
        ix, iy, iz = self.hp["inertia_estimate_kg_m2"]
        self.assertGreater(min(ix, iy), 2.0 * iz, "long and slim: roll is the lightest")

    def test_collision_covers_the_surface_and_leaves_the_gaps_between_the_wings_free(self) -> None:
        shapes = self.hp["collision"]
        self.assertEqual({c["type"] for c in shapes}, {"box"})
        self.assertEqual(len({c["name"] for c in shapes}), len(shapes))
        self.assertLessEqual(len(shapes), 32, "a fighter's worth of boxes")
        covered = np.any([inside_box(self.samples, c, 0.15) for c in shapes], axis=0)
        self.assertGreaterEqual(float(covered.mean()), 0.97)
        free = np.array([(3.0, 0.5, 12.0), (-3.0, 0.5, 12.0), (0.0, 5.0, 12.0), (2.5, 2.0, 6.0)]) - self.offset
        self.assertFalse(np.any([inside_box(free, c, 0.0) for c in shapes]))

    # --- determinism -----------------------------------------------------------------------------------------
    def test_same_seed_gives_byte_identical_output(self) -> None:
        for path in sorted(self.dir_a.iterdir()):
            self.assertEqual(sha256(path), sha256(self.dir_b / path.name), path.name)


if __name__ == "__main__":
    unittest.main()
