"""``minbari_nial`` (M10-T39): files, the class budget with the half-size low set, the look (the Minbari pack's hexagons, violet
shading into blue-green, glowing rims), the shape against its reference model (the 90 % rule), frames and symmetry, chunks and
joints, the hardpoints contract (a gravitic drive, three fusion cannons, the loadout), collision coverage, mass and inertia from the
hull, determinism."""

from __future__ import annotations

import hashlib
import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS
from tools.procgen.assets import faction_fighter as kit
from tools.procgen.assets import minbari_nial as nl
from tools.procgen.assets.starfury_aurora import centre
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import CLASS_BUDGETS
from tools.procgen.core.color import capture_albedo
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Mesh
from tools.procgen.core.image import read_png
from tools.procgen.core.obj import read_obj
from tools.procgen.core.seams import Hexes
from tools.procgen.parts import nial as parts
from tools.procgen.styles.minbari_nial import HEX_M, VIOLET
from tools.procgen.styles.minbari_flyer import looks as flyer_looks

REPO = Path(__file__).resolve().parents[3]
MINBARI_FLYER_METALLIC = flyer_looks()["p1"].style.material("hull").metallic
REFERENCE_STL = REPO / "references" / "Minbari Liara fighter.stl"  # gitignored: the score test runs where the maintainer keeps it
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


class NialTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        root = Path(cls._tmp.name)
        cls.dir_a, cls.dir_b = root / "a", root / "b"
        cls.out_a = nl.build(BuildContext(cls.dir_a, seed=42, options=SMALL))
        cls.out_b = nl.build(BuildContext(cls.dir_b, seed=42, options=SMALL))
        cls.manifest = manifest_io.read_manifest(cls.dir_a)
        cls.placed, cls.offset = centre(nl.build_parts(nl.STYLE, BuildContext(cls.dir_a, seed=42), SMALL["spacing"]))
        cls.samples = np.concatenate([p.samples.positions for p in cls.placed if p.samples is not None])
        cls.hp = json.loads((cls.dir_a / "hardpoints.json").read_text(encoding="utf-8"))
        cls.obj = read_obj(cls.dir_a / "minbari_nial.obj")

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def authored(self, point) -> np.ndarray:
        return np.asarray(point, dtype=float) + np.asarray(self.offset)

    # --- files, manifest, budget ---------------------------------------------------------------------------
    def test_it_is_registered_and_every_file_is_listed(self) -> None:
        self.assertIs(ASSETS[nl.ASSET_ID], nl.build)
        expected = {"minbari_nial.obj", "minbari_nial.mtl", "hardpoints.json", "manifest.json", "minbari_nial.glb"}
        expected |= {f"minbari_nial_{k}{s}.png{ext}" for k in ("albedo", "emissive", "normal", "orm") for s in ("", "_low") for ext in ("", ".import")}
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

    def test_the_look_is_the_flyers_family_pale_purple_and_blue_under_hexagons_with_softly_glowing_rims(self) -> None:
        style = nl.STYLE
        hull = np.array(style.material("hull").albedo)
        self.assertGreater(hull[2], hull[0], "pale grey-blue: blue over red")
        flyer = np.array(flyer_looks()["p1"].style.material("hull").albedo)
        self.assertGreaterEqual(float(hull.mean()), 0.95 * float(flyer.mean()), "as pale as the Flyer's body (Q108)")
        self.assertGreater(float(np.array(style.material("hull_dark").albedo).mean()), 0.25 * float(flyer.mean()), "the fittings a mid blue, not black")
        violet = np.array(capture_albedo(VIOLET))
        self.assertGreater(violet[2], violet[1] * 1.5, "violet: blue over green")
        self.assertGreater(violet[0], violet[1], "and red over green")
        self.assertEqual((style.edge_wear, style.streaks, style.hatch_fraction), (0.0, 0.0, 0.0), "no wear on a Minbari hull")
        self.assertLessEqual(style.material("hull").metallic, MINBARI_FLYER_METALLIC, "the Flyer's low-gloss paint: shaded faces stay light")
        edge = style.material("edge")
        self.assertEqual(edge.emissive_strength, 0.0, "the rims glow by their lamps, not as solid stripes")
        marks = nl.markings_for(self.placed, self.offset)
        for name in ("rim_top", "rim_r", "rim_l"):
            mesh = next(p.part.mesh for p in self.placed if p.part.name == name)
            self.assertEqual([m.name for m in mesh.materials], [edge.name])
            floods = [m for m in marks[name] if m.kind == "flood"]
            self.assertGreater(len(floods), 8, f"{name}: lamps all along it")
            self.assertTrue(all(m.params["range_m"] < 1.0 for m in floods), "each pool fades within a metre")
        right = np.array([m.params["centre"] for m in marks["rim_r"]])
        left = np.array([m.params["centre"] for m in marks["rim_l"]])
        np.testing.assert_allclose(left, right * [-1.0, 1.0, 1.0], atol=1e-9, err_msg="the port rim's lamps mirror the starboard's")
        for p in self.placed:
            if p.hull and p.part.name not in ("cap", "drive"):
                kinds = {type(f) for _, _, group in p.part.seams.groups for f in group}
                self.assertEqual(kinds, {Hexes}, f"{p.part.name}: the hexagonal grid (Q45)")
                cells = {f.cell_m for _, _, group in p.part.seams.groups for f in group}
                self.assertEqual(cells, {HEX_M})
        self.assertIn("body", marks)
        self.assertFalse(any(m.kind == "paint" for m in marks["rim_top"]), "the rims keep their own colour")
        up, down = np.array([[0.0, 1.0, 0.0]]), np.array([[0.0, -1.0, 0.0]])
        at = np.array([[0.0, 0.0, 10.0]])
        self.assertGreater(float(nl.violet_cover(at, up)[0]), float(nl.violet_cover(at, down)[0]), "violet on the faces turned up")
        cover = nl.violet_cover(np.column_stack([np.zeros(200), np.zeros(200), np.linspace(0.0, 22.0, 200)]), np.tile([1.0, 0.0, 0.0], (200, 1)))
        self.assertGreater(float(np.ptp(cover)), 0.3, "and in waves along the hull")

    def test_invalid_options_are_refused(self) -> None:
        with self.assertRaisesRegex(ValueError, "spacing"):
            nl.build(BuildContext(self.dir_a / "bad", seed=42, options={**SMALL, "spacing": 0.0}))

    # --- the shape -------------------------------------------------------------------------------------------
    def test_dimensions_are_the_references(self) -> None:
        d = self.manifest["dimensions_m"]
        self.assertAlmostEqual(d["length"], nl.REFERENCE_LENGTH_M, delta=0.02)
        self.assertAlmostEqual(d["span"], 7.69, delta=0.05)
        self.assertAlmostEqual(d["height"], 7.91, delta=0.05)

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_the_silhouettes_score_ninety_percent_against_the_model(self) -> None:
        import sys

        sys.path.insert(0, str(REPO))
        from tools.refview import compare, refview

        raw, _ = refview.read_stl(REFERENCE_STL)
        model, _ = refview.to_ship_frame(raw, refview.file_rotation(*nl.REFERENCE_MAPPING), nl.REFERENCE_LENGTH_M)
        hull = Mesh.concatenate(p.part.mesh for p in self.placed if p.hull)
        result = compare.compare_shapes(model, hull.vertices[hull.faces] + self.offset, float(np.ptp(model[..., 2])))
        self.assertEqual(compare.judge({n: v.iou for n, v in result.views.items()}, result.ratios), [])

    def test_three_fins_stand_at_120_degrees_round_the_axis(self) -> None:
        tips = {}
        for name in ("leaf_top", "leaf_r", "leaf_l"):
            mesh = next(p.part.mesh for p in self.placed if p.part.name == name)
            c = self.authored(mesh.vertices.mean(axis=0))
            tips[name] = np.degrees(np.arctan2(c[1] - nl.AXIS_Y, c[0]))
        self.assertAlmostEqual(tips["leaf_top"], 90.0, delta=1.0)
        self.assertAlmostEqual(tips["leaf_r"], -30.0, delta=4.0)
        self.assertAlmostEqual(tips["leaf_l"], -150.0, delta=4.0)

    def test_the_leaf_section_is_a_gull_its_wings_drooping_to_the_axis(self) -> None:
        tips = parts.LEAF[np.abs(parts.LEAF[:, 0]) == 1.0]
        self.assertTrue(np.all(tips[:, 1] < -0.4))
        self.assertEqual(float(parts.LEAF[:, 1].max()), 1.0, "the ridge along the middle")

    # --- frames, symmetry, chunks --------------------------------------------------------------------------
    def test_the_samples_are_centred_and_the_aabb_is_the_hulls(self) -> None:
        np.testing.assert_allclose(self.samples.mean(axis=0), [0.0, 0.0, 0.0], atol=1e-6)
        np.testing.assert_allclose(self.obj.vertices.min(axis=0), self.manifest["aabb_min"], atol=2e-4)
        np.testing.assert_allclose(self.obj.vertices.max(axis=0), self.manifest["aabb_max"], atol=2e-4)

    def test_sample_positions_are_exactly_mirror_symmetric_in_x(self) -> None:
        key = lambda a: a[np.lexsort((a[:, 2], a[:, 1], a[:, 0]))]  # noqa: E731
        np.testing.assert_allclose(key(self.samples), key(self.samples * np.array([-1.0, 1.0, 1.0])), atol=1e-6)

    def test_the_chunks_are_the_hull_and_three_fins_each_with_its_joint(self) -> None:
        self.assertEqual([c["name"] for c in self.hp["chunks"]], list(nl.CHUNK_ORDER))
        for entry in self.hp["chunks"]:
            members = [p for p in self.placed if nl.chunk_of(p.part.name) == entry["name"]]
            points = np.concatenate([p.samples.positions for p in members if p.samples is not None])
            np.testing.assert_allclose(entry["offset"], points.mean(axis=0), atol=2e-5)
            self.assertTrue((self.dir_a / entry["mesh"]).is_file())
        joints = {c["name"]: self.authored(c["joint"]) for c in self.hp["chunks"]}
        self.assertAlmostEqual(joints["fin_top"][0], 0.0, places=4)
        self.assertGreater(joints["fin_r"][0], 0.5)
        self.assertAlmostEqual(joints["fin_l"][0], -joints["fin_r"][0], places=4)
        self.assertEqual({nl.chunk_of(n) for n in ("leaf_r", "rim_r", "guns_r", "needle_r", "fin_r")}, {"fin_r"})
        self.assertEqual({nl.chunk_of(n) for n in ("leaf_top", "lobes_top", "rim_top", "fin_top")}, {"fin_top"})
        self.assertEqual({nl.chunk_of(n) for n in ("body", "rails", "rail_r", "rail_leaf_r", "rail_guns_l", "spike_r", "fork", "petals", "drive")},
                         {"hull"})

    # --- hardpoints ------------------------------------------------------------------------------------------
    def test_a_gravitic_drive_in_the_fork_and_retros_on_the_bulb_on_the_thrust_line(self) -> None:
        pods = self.hp["pods"]
        self.assertEqual([(p["name"], p["side"]) for p in pods], [("l", "left"), ("r", "right")])
        fork = next(p for p in self.placed if p.part.name == "fork").part.mesh.vertices
        cap = next(p for p in self.placed if p.part.name == "cap").part.mesh.vertices
        drive = next(p for p in self.placed if p.part.name == "drive").part.mesh
        self.assertTrue(drive.materials[0].emissive_strength > 0.0, "the drive glows")
        self.assertTrue(all(m.emissive_strength == 0.0 for m in next(p for p in self.placed if p.part.name == "cap").part.mesh.materials),
                        "the bulb's cap does not")
        for pod in pods:
            np.testing.assert_allclose(pod["main"]["exhaust"], [0.0, 0.0, 1.0], atol=1e-6)
            np.testing.assert_allclose(pod["retro"]["exhaust"], [0.0, 0.0, -1.0], atol=1e-6)
            self.assertGreater(pod["main"]["position"][2], pod["retro"]["position"][2] + 15.0, "the stern and the bow")
            self.assertTrue(fork[:, 2].min() < pod["main"]["position"][2] < fork[:, 2].max(), "the mains inside the fork")
            self.assertLess(abs(pod["retro"]["position"][2] - cap[:, 2].min()), 0.05, "the retros on the bulb's cap")
        mains = np.array([p["main"]["position"] for p in pods])
        self.assertAlmostEqual(float(mains[:, 1].mean()), self.hp["center_of_mass"][1], places=4, msg="no pitch from the mains")
        self.assertAlmostEqual(float(mains[:, 0].sum()), 0.0, places=4)

    def test_three_fusion_cannons_in_the_rails_round_the_bulb_and_the_loadout_holds(self) -> None:
        muzzles = {m["name"]: m for m in self.hp["muzzles"]}
        self.assertEqual(list(muzzles), list(nl.MUZZLE_ORDER))
        side_rail = next(p for p in self.placed if p.part.name == "rail_r").part.mesh.vertices
        for m in muzzles.values():
            np.testing.assert_allclose(m["direction"], [0.0, 0.0, -1.0], atol=1e-6)
        self.assertLess(muzzles["right"]["position"][2], side_rail[:, 2].min(), "at its rail's bored bow end, firing clear of it")
        self.assertGreater(muzzles["right"]["position"][2], side_rail[:, 2].min() - 0.1)
        for name, theta in (("top", 90.0), ("right", -30.0), ("left", -150.0)):
            q = self.authored(muzzles[name]["position"])
            self.assertAlmostEqual(np.degrees(np.arctan2(q[1] - nl.AXIS_Y, q[0])), theta, delta=0.5, msg=f"{name}: three rails 120 degrees apart")
            self.assertAlmostEqual(float(np.hypot(q[0], q[1] - nl.AXIS_Y)), 1.51, delta=0.05, msg=f"{name}: round the bulb")
        for name, bore in (("top", "bore_top"), ("right", "bore_r"), ("left", "bore_l")):
            mesh = next(p for p in self.placed if p.part.name == bore).part.mesh
            self.assertEqual({m.name for m in mesh.materials}, {nl.STYLE.material("bore").name, nl.STYLE.material("gun_glow").name},
                             f"{bore}: a dark barrel with a faintly glowing floor")
            mouth = np.array(muzzles[name]["position"])
            local = mesh.vertices - mouth
            depth = float(local[:, 2].max())
            self.assertAlmostEqual(depth, nl.BORE_DEPTH_M + nl.MUZZLE_OUT_M, delta=0.01, msg=f"{bore}: its depth behind the muzzle")
            self.assertAlmostEqual(float(np.hypot(local[:, 0], local[:, 1]).max()), nl.BORE_R, delta=0.01, msg=f"{bore}: the muzzle on its axis")
        np.testing.assert_allclose(muzzles["left"]["position"], np.array(muzzles["right"]["position"]) * [-1.0, 1.0, 1.0], atol=1e-6)
        self.assertEqual(muzzles["top"]["position"][0], 0.0)
        self.assertEqual(loadout.problems(self.hp, loadout.read(), nl.ASSET_ID), [])
        row = loadout.read()["weapons"]["nial_fusion"]
        self.assertEqual((row["damage"], row["cycle_s"], row["barrels"]), (14, 0.3, 3), "T03's numbers, a cannon a rail")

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

    def test_the_eye_is_on_the_bulb_and_the_lights_on_the_pods(self) -> None:
        eye = self.hp["cockpit_camera"]["position"]
        cap = next(p for p in self.placed if p.part.name == "cap").part.mesh.vertices
        body = next(p for p in self.placed if p.part.name == "body").part.mesh.vertices
        self.assertAlmostEqual(eye[0], 0.0)
        self.assertTrue(cap[:, 2].min() < eye[2] < body[:, 2].min() + 1.0, "over the bulb's nose")
        self.assertGreater(eye[1], body[:, 1].mean(), "above the axis")
        lights = self.hp["nav_lights"]
        self.assertLess(lights["port"][0], -3.5)
        self.assertGreater(lights["starboard"][0], 3.5)
        self.assertGreater(lights["top_lamp"][1], lights["top"][1])
        self.assertGreater(lights["top"][1], self.manifest["aabb_max"][1] - 0.2, "on the top pod")

    def test_mass_and_inertia_come_from_the_hull(self) -> None:
        area = sum(p.part.mesh.area() for p in self.placed if p.hull)
        self.assertAlmostEqual(self.hp["mass_kg"], area * kit.AREAL_DENSITY_KG_M2, delta=kit.MASS_ROUND_KG)
        self.assertTrue(30000.0 < self.hp["mass_kg"] < 48000.0, "lighter than the Starfury's 48 t")
        ix, iy, iz = self.hp["inertia_estimate_kg_m2"]
        self.assertGreater(ix, 3.0 * iz, "long and slim: pitch is heavier than roll")
        self.assertAlmostEqual(ix / iy, 1.0, delta=0.1, msg="three-fold: pitch and yaw alike")

    def test_collision_primitives_cover_the_surface_and_leave_the_gaps_between_the_fins_free(self) -> None:
        shapes = self.hp["collision"]
        names = [c["name"] for c in shapes]
        self.assertEqual(len(names), len(set(names)))
        self.assertLessEqual(len(shapes), 44, "a fighter's worth of primitives")
        inside = np.zeros(len(self.samples), dtype=bool)
        for c in shapes:
            inside |= inside_primitive(self.samples, c, inflate=0.15)
        self.assertGreaterEqual(float(inside.mean()), 0.97, "at least 97 % of the surface samples")
        offset = np.asarray(self.offset)

        def hit(authored) -> bool:
            point = np.array([authored]) - offset
            return any(inside_primitive(point, c, 0.0).any() for c in shapes)

        def measured(theta: float, rho: float, z: float) -> np.ndarray:
            return nl.turned(parts.at(theta, rho, 0.0, z, nl.AXIS_Y)[0])

        self.assertTrue(hit(nl.turned((0.0, nl.AXIS_Y, 15.0))), "the body")
        self.assertTrue(hit(measured(nl.LOWER, 4.04, 15.25)), "a lower pod")
        self.assertTrue(hit(measured(nl.UP, 3.68, 18.7)), "the top pod")
        self.assertTrue(hit(measured(nl.UP, 2.0, 15.0)), "the top fin")
        self.assertTrue(hit(nl.turned((0.0, nl.AXIS_Y, 3.0))), "the drive in the fork")
        self.assertFalse(hit(measured(30.0, 3.0, 15.0)), "between the top and a lower fin")
        self.assertFalse(hit(measured(-90.0, 2.5, 9.0)), "below the body, behind the spikes")
        self.assertFalse(hit(nl.turned((2.0, 1.5, 4.0))), "beside the fork")

    # --- determinism -----------------------------------------------------------------------------------------
    def test_same_seed_gives_byte_identical_output(self) -> None:
        for path in sorted(self.dir_a.iterdir()):
            self.assertEqual(sha256(path), sha256(self.dir_b / path.name), path.name)


if __name__ == "__main__":
    unittest.main()
