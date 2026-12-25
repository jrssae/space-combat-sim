"""``minbari_nial``: files, the class budget with the half-size low set and the far mesh, the look (the Minbari pack's hexagons, pale and
violet with blue webs, softly lit tubes), the shape against its source model, frames and symmetry, chunks and joints, the hardpoints
contract (a gravitic drive, three fusion cannons, the loadout), the cockpit inside the nose, collision coverage, mass, determinism."""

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
from tools.procgen.core.image import read_png
from tools.procgen.core.obj import read_obj
from tools.procgen.core.seams import Hexes
from tools.procgen.parts import minbari_nial_source as source
from tools.procgen.parts import nial as parts
from tools.procgen.parts.nial_cockpit import NIAL_COCKPIT, cockpit_interior, cockpit_shade
from tools.procgen.styles.minbari_nial import DRIVE_STRENGTH, HEX_M, VIOLET
from tools.procgen.styles.minbari_flyer import looks as flyer_looks

REPO = Path(__file__).resolve().parents[3]
MINBARI_FLYER_METALLIC = flyer_looks()["p1"].style.material("hull").metallic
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


@unittest.skipIf(nl.missing(), nl.missing() or "")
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
        expected |= {"cockpit_interior.obj", "cockpit_interior.mtl", "minbari_nial_far.glb"}
        expected |= {f"minbari_nial_far_{k}.png{ext}" for k in ("albedo", "emissive", "normal", "orm") for ext in ("", ".import")}
        expected |= {f"minbari_nial_{k}{s}.png{ext}" for k in ("albedo", "emissive", "normal", "orm") for s in ("", "_low") for ext in ("", ".import")}
        expected |= {"minbari_nial.glb.import", "minbari_nial_chunk_hull.glb.import"}  # the meshes with the drive's surface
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
        for name in ("tube_top", "tube_r", "tube_l"):
            mesh = next(p.part.mesh for p in self.placed if p.part.name == name)
            self.assertEqual({m.name for m in mesh.materials}, {edge.name, style.material("mouth").name})
            floods = [m for m in marks[name] if m.kind == "flood"]
            self.assertGreater(len(floods), 8, f"{name}: lamps all along it")
            self.assertTrue(all(m.params["range_m"] < 1.0 for m in floods), "each pool fades within a metre")
        right = np.array([m.params["centre"] for m in marks["tube_r"]])
        left = np.array([m.params["centre"] for m in marks["tube_l"]])
        np.testing.assert_allclose(left, right * [-1.0, 1.0, 1.0], atol=1e-9, err_msg="the port rim's lamps mirror the starboard's")
        for p in self.placed:
            if p.part.name == "body" or p.part.name.startswith(("web", "leaf")):
                kinds = {type(f) for _, _, group in p.part.seams.groups for f in group}
                self.assertEqual(kinds, {Hexes}, f"{p.part.name}: the hexagonal grid (Q45)")
                cells = {f.cell_m for _, _, group in p.part.seams.groups for f in group}
                self.assertEqual(cells, {HEX_M})
        self.assertIn("body", marks)
        self.assertFalse(any(m.kind == "paint" for m in marks["tube_top"]), "the rims keep their own colour")
        up, down = np.array([[0.0, 1.0, 0.0]]), np.array([[0.0, -1.0, 0.0]])
        at = np.array([[0.0, 0.0, 3.0]])
        self.assertGreater(float(nl.violet_cover(at, up)[0]), float(nl.violet_cover(at, down)[0]), "violet on the faces turned up")
        cover = nl.violet_cover(np.column_stack([np.zeros(200), np.zeros(200), np.linspace(0.0, 16.0, 200)]), np.tile([1.0, 0.0, 0.0], (200, 1)))
        self.assertGreater(float(np.ptp(cover)), 0.3, "and in waves along the hull")

    def test_invalid_options_are_refused(self) -> None:
        with self.assertRaisesRegex(ValueError, "spacing"):
            nl.build(BuildContext(self.dir_a / "bad", seed=42, options={**SMALL, "spacing": 0.0}))

    # --- the shape -------------------------------------------------------------------------------------------
    def test_it_is_sixteen_meters_long_and_its_models_size(self) -> None:
        d = self.manifest["dimensions_m"]
        model = source.reference()[0].reshape(-1, 3)
        for name, axis in (("length", 2), ("span", 0), ("height", 1)):
            self.assertAlmostEqual(d[name], float(np.ptp(model[:, axis])), delta=0.01, msg=name)
        self.assertAlmostEqual(d["length"], 16.0, places=2)

    def test_every_drawn_part_lies_on_its_models_shell(self) -> None:
        shells = source.shells()
        for p in self.placed:
            name = p.part.name
            if name.startswith("rail_"):
                continue  # bored: its new faces are the cannon's
            drawn = np.unique(np.round(self.authored(p.part.mesh.vertices), 3), axis=0)
            model = np.unique(np.round(shells[name], 3).reshape(-1, 3), axis=0)
            gap = np.array([np.min(np.linalg.norm(model - v, axis=1)) for v in drawn])
            self.assertLess(float(gap.max()), 0.006, f"{name}: the port side is the mirrored starboard one, within millimeters")

    def test_three_fins_stand_at_120_degrees_round_the_axis(self) -> None:
        for name, theta in (("leaf_top", 90.0), ("leaf_r", -30.0), ("leaf_l", -150.0)):
            c = self.authored(next(p.part.mesh for p in self.placed if p.part.name == name).vertices.mean(axis=0))
            self.assertAlmostEqual(np.degrees(np.arctan2(c[1], c[0])), theta, delta=1.0, msg=name)

    def test_the_cabin_stands_inside_the_nose_and_looks_out_of_its_window(self) -> None:
        cabin = cockpit_interior(NIAL_COCKPIT, np.array(nl.EYE), nl.STYLE).vertices
        nose = np.concatenate([source.shells()["nose"].reshape(-1, 3), source.shells()["body"].reshape(-1, 3)])
        for z0 in np.arange(np.floor(cabin[:, 2].min() * 10.0) / 10.0, cabin[:, 2].max(), 0.1):
            here = cabin[(cabin[:, 2] >= z0) & (cabin[:, 2] < z0 + 0.1)]
            if len(here):
                shell = source.shells()["nose"].reshape(-1, 3)
                rings = np.unique(np.round(shell[:, 2], 3))
                at = np.interp(z0, rings, [np.hypot(*shell[np.abs(shell[:, 2] - r) < 2e-3][:, :2].T).max() for r in rings])
                self.assertLess(float(np.hypot(here[:, 0], here[:, 1]).max()), at + 0.05, f"z {z0:.1f}")
        self.assertGreater(float(cabin[:, 2].min()), float(nose[:, 2].min()))

    def test_the_cabins_light_is_baked_into_its_mesh_with_dark_grooves_and_bright_edges(self) -> None:
        cabin = cockpit_interior(NIAL_COCKPIT, np.array(nl.EYE), nl.STYLE)
        shade = cockpit_shade(NIAL_COCKPIT, cabin, nl.EYE)
        self.assertEqual(shade.shape, cabin.vertices.shape)
        self.assertTrue(np.isfinite(shade).all() and shade.min() >= 0.0 and shade.max() <= 1.0)
        face = np.array([m.name == "nl_cockpit_ring" for m in cabin.materials])[cabin.face_material]
        ring = shade[np.unique(cabin.faces[face])][:, 1]
        self.assertGreater(float(np.percentile(ring, 95)), 3.0 * float(np.percentile(ring, 5)), "the ring's plates stand out of it")
        for name in ("wall", "ring"):
            r, g, b = nl.STYLE.material(f"cockpit_{name}").albedo
            self.assertTrue(r > 1.8 * g and g > b, f"{name}: a reddish brown")
        lines = (self.dir_a / nl.COCKPIT_NAME).read_text(encoding="ascii").splitlines()
        self.assertEqual({len(line.split()) for line in lines if line.startswith("v ")}, {7}, "a color per vertex")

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
        self.assertAlmostEqual(joints["fin_r"][0], 0.866, places=2)
        self.assertAlmostEqual(joints["fin_l"][0], -joints["fin_r"][0], places=4)
        self.assertEqual({nl.chunk_of(n) for n in ("leaf_r", "tube_r", "pods_r", "web_r")}, {"fin_r"})
        self.assertEqual({nl.chunk_of(n) for n in ("leaf_top", "tube_top")}, {"fin_top"})
        self.assertEqual({nl.chunk_of(n) for n in ("body", "nose", "petals", "rail_r", "tail_leaf_l", "spindles_top")}, {"hull"})

    # --- hardpoints ------------------------------------------------------------------------------------------
    def mesh_of(self, name: str):  # noqa: ANN202
        return next(p for p in self.placed if p.part.name == name).part.mesh

    def test_a_gravitic_drive_at_the_tails_point_and_retros_behind_the_window_on_the_thrust_line(self) -> None:
        pods = self.hp["pods"]
        self.assertEqual([(p["name"], p["side"]) for p in pods], [("l", "left"), ("r", "right")])
        glow = [m for m in nl.markings_for(self.placed, self.offset)["body"] if m.kind == "windows"]
        self.assertEqual(len(glow), 1, "the tail glows")
        for arm in ("top", "r", "l"):
            self.assertEqual({m.name for m in self.mesh_of(f"spindles_{arm}").materials},
                             {nl.STYLE.material("hull_dark").name, nl.STYLE.material("nozzle_glow").name}, "a small nozzle in each spindle's end")
        body = self.mesh_of("body")
        lit = np.array([m.name == "nl_drive" for m in body.materials])[body.face_material]
        z = self.authored(body.vertices)[:, 2]
        self.assertTrue(lit.any(), "the tail's light has a material of its own")
        self.assertGreater(float(z[body.faces[lit]].min()), nl.DRIVE_FROM_Z)
        self.assertLess(float(z[body.faces[~lit]].max()), nl.DRIVE_Z[1], "and nothing aft of it is drawn in another")
        self.assertEqual((DRIVE_STRENGTH, glow[0].params["strength"]), (5.0, 5.0), "painted as at full thrust")
        for pod in pods:
            np.testing.assert_allclose(pod["main"]["exhaust"], [0.0, 0.0, 1.0], atol=1e-6)
            np.testing.assert_allclose(pod["retro"]["exhaust"], [0.0, 0.0, -1.0], atol=1e-6)
            self.assertAlmostEqual(self.authored(pod["main"]["position"])[2], nl.LENGTH_M, places=2)
            self.assertLess(self.authored(pod["retro"]["position"])[2], 1.0)
        mains = np.array([p["main"]["position"] for p in pods])
        self.assertAlmostEqual(float(mains[:, 1].mean()), self.hp["center_of_mass"][1], places=4, msg="no pitch from the mains")
        self.assertAlmostEqual(float(mains[:, 0].sum()), 0.0, places=4)
        # How far off the axis each side pushes is how hard one side alone turns the ship, part of its handling.
        self.assertEqual([[abs(p[k]["position"][0]) for k in ("main", "retro")] for p in pods], [[0.1, 0.25]] * 2)

    def test_three_fusion_cannons_in_the_rails_round_the_bulb_and_the_loadout_holds(self) -> None:
        muzzles = {m["name"]: m for m in self.hp["muzzles"]}
        self.assertEqual(list(muzzles), list(nl.MUZZLE_ORDER))
        for m in muzzles.values():
            np.testing.assert_allclose(m["direction"], [0.0, 0.0, -1.0], atol=1e-6)
        barrel = {nl.STYLE.material("bore").name, nl.STYLE.material("gun_glow").name}
        for name, rail, theta in (("top", "rail_top", 90.0), ("right", "rail_r", -30.0), ("left", "rail_l", -150.0)):
            q = self.authored(muzzles[name]["position"])
            self.assertAlmostEqual(np.degrees(np.arctan2(q[1], q[0])), theta, delta=0.3, msg=f"{name}: three rails 120 degrees apart")
            mesh = self.mesh_of(rail)
            self.assertTrue(barrel <= {m.name for m in mesh.materials}, f"{rail}: a dark barrel with a faintly glowing floor")
            drawn = np.array([m.name in barrel for m in mesh.materials])[mesh.face_material]
            bore = self.authored(mesh.vertices[mesh.faces[drawn]].reshape(-1, 3))
            self.assertLess(float(np.hypot(*(bore - q)[:, :2].T).max()), source.BORE_R + 0.02, f"{rail}: the shot starts on its bore's axis")
            self.assertTrue(0.0 < self.authored(mesh.vertices)[:, 2].min() - q[2] + 0.05 < 0.2, f"{rail}: and just ahead of its mouth")
        np.testing.assert_allclose(muzzles["left"]["position"], np.array(muzzles["right"]["position"]) * [-1.0, 1.0, 1.0], atol=1e-6)
        self.assertEqual(muzzles["top"]["position"][0], 0.0)
        self.assertEqual(loadout.problems(self.hp, loadout.read(), nl.ASSET_ID), [])
        row = loadout.read()["weapons"]["nial_fusion"]
        self.assertEqual((row["damage"], row["cycle_s"], row["barrels"]), (14, 0.3, 3), "T03's numbers, a cannon a rail")

    def test_cosmetic_rcs_ports_carry_pilot_terms_and_cover_every_turn(self) -> None:
        rcs = self.hp["rcs"]
        self.assertEqual(len(rcs), 16)
        self.assertEqual(len({r["name"] for r in rcs}), 16)
        brakes = [r for r in rcs if "retro" in r["tags"]]
        self.assertEqual(sorted(r["pod"] for r in brakes), ["l", "l", "r", "r"], "each side's braking is drawn by its paddle's two pods")
        eye = np.array(self.hp["cockpit_camera"]["position"])
        for r in brakes:
            np.testing.assert_allclose(r["exhaust"], [0.0, 0.0, -1.0])
            mouth = source.shells()[f"pods_{r['pod']}"].reshape(-1, 3)
            self.assertLess(float(np.linalg.norm(mouth - self.authored(r["position"]), axis=1).min()), 0.3, r["name"])
            away = np.array(r["position"]) - eye
            self.assertGreater(float(np.degrees(np.arctan2(np.hypot(*away[:2]), -away[2]))), 45.0, f"{r['name']}: out of the window's view")
        rcs = [r for r in rcs if r not in brakes]
        pods = {p["name"] for p in self.hp["pods"]}
        tags = set()
        for r in rcs:
            self.assertIn(r["pod"], pods)
            self.assertTrue(r["tags"] and set(r["tags"]) <= PILOT_TERMS, r)
            tags |= set(r["tags"])
        self.assertEqual(tags, PILOT_TERMS)

    def test_the_eye_is_behind_the_window_and_the_lights_on_the_paddles(self) -> None:
        np.testing.assert_allclose(self.authored(self.hp["cockpit_camera"]["position"]), nl.EYE, atol=1e-4)
        lights = self.hp["nav_lights"]
        self.assertLess(lights["port"][0], -3.5)
        self.assertGreater(lights["starboard"][0], 3.5)
        self.assertGreater(lights["top_lamp"][1], lights["top"][1])
        self.assertGreater(lights["top"][1], self.manifest["aabb_max"][1])
        self.assertGreater(lights["cabin_color"][1], 0.5 * lights["cabin_color"][0], "a warm lamp, not the Starfury's red one")
        self.assertEqual(set(self.hp["screens"]), {"left", "right", "octagon"})
        for screen in self.hp["screens"].values():
            self.assertGreater(screen["texels_per_m"], 1200.0, "nearer the eye than the Starfury's")
            self.assertGreater(screen["tint"][0], screen["tint"][2], "amber")

    def test_mass_and_inertia_come_from_the_hull(self) -> None:
        area = nl.showing_area(self.placed, SMALL["spacing"])
        self.assertAlmostEqual(self.hp["mass_kg"], area * kit.AREAL_DENSITY_KG_M2, delta=kit.MASS_ROUND_KG)
        self.assertTrue(18000.0 < self.hp["mass_kg"] < 30000.0, "lighter than the Starfury's 48 t")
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

        def arm(theta: float, rho: float, z: float) -> np.ndarray:
            return parts.at(theta, rho, 0.0, z, 0.0)[0]

        self.assertTrue(hit((0.0, 0.0, 4.0)), "the body")
        self.assertTrue(hit((0.0, 0.0, 15.5)), "the tail")
        self.assertTrue(hit(arm(nl.UP, 2.0, 4.0)), "the top web")
        self.assertTrue(hit(arm(nl.LOWER, 3.5, 2.0)), "a lower paddle")
        self.assertFalse(hit(arm(30.0, 3.0, 4.0)), "between the top and a lower fin")
        self.assertFalse(hit(arm(-90.0, 2.5, 4.0)), "below the body")
        self.assertFalse(hit(arm(nl.UP, 3.0, 9.0)), "behind the top paddle")

    # --- determinism -----------------------------------------------------------------------------------------
    def test_same_seed_gives_byte_identical_output(self) -> None:
        for path in sorted(self.dir_a.iterdir()):
            self.assertEqual(sha256(path), sha256(self.dir_b / path.name), path.name)


if __name__ == "__main__":
    unittest.main()
