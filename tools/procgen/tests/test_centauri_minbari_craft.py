"""``centauri_shuttle`` and ``minbari_flyer`` (M10-T58, stage 1): files, the mesh contract with both texture sets, the small-craft
budget, sizes and frames, outward faces, symmetry, chunk cuts, the hardpoint contract, the three looks and determinism.
The expected numbers are typed in from docs/design-references.md ("Centauri shuttle", "Minbari Flyer") and M10 Q67, not read
from the generators.
"""

from __future__ import annotations

import hashlib
import json
import tempfile
import unittest
from dataclasses import replace
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS
from tools.procgen.assets import centauri_shuttle as cs
from tools.procgen.assets import ea_shuttles as es
from tools.procgen.assets import minbari_flyer as mf
from tools.procgen.assets import minbari_flyer_pattern as mfp
from tools.procgen.parts import centauri_shuttle as cp
from tools.procgen.parts import minbari_flyer as mp
from tools.procgen.core import civilian as cv
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import LOW_SHRINK, low_set_mb, over_budget, texture_mb
from tools.procgen.core.color import capture_albedo
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Mesh
from tools.procgen.core.image import read_png
from tools.procgen.core.obj import read_obj
from tools.procgen.core.seams import Hexes
from tools.procgen.core.textured_mesh import TexturedPart, phase_steps
from tools.procgen.styles import centauri_shuttle as cs_style
from tools.procgen.styles import minbari_flyer as mf_style
from tools.procgen.tests.test_centauri_cabins import assert_built_cabin
from tools.procgen.tests.test_ea_shuttles import PILOT_TERMS, inside_primitive
from tools.procgen.tests.mesh_checks import TEST_OPTIONS, assert_chunks_cut_the_hull, assert_hull_mesh, assert_mirror_symmetric, glowing_points, painted_faces, painted_points

REPO = Path(__file__).resolve().parents[3]
REFERENCE_STL = REPO / "references" / "Minbari_Flyer_diplomat_transport_40m.stl"  # gitignored, on the maintainer's machine
TEXEL_MAX_M = 0.04  # a small craft at the default 2 048 px atlas


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def mirrored(v: list[float]) -> list[float]:
    return [-v[0], v[1], v[2]]


class CraftChecks:
    """The checks both craft share; a subclass names the craft and its expected numbers."""

    CRAFT: es.Craft
    BUILD = None
    LOOKS = None
    LENGTH: float
    SPAN: float
    HEIGHT: float
    CHUNKS: tuple[str, ...]
    THRUST_Y: float
    PORTS: set[str]  # the RCS ports' names
    GLOW_FROM = 0.8  # the glow lies aft of this share of the length
    TEXEL_MAX = TEXEL_MAX_M

    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        root = Path(cls._tmp.name)
        cls.dir_a, cls.dir_b = root / "a", root / "b"
        cls.out_a = cls.BUILD(BuildContext(cls.dir_a, seed=42, options=TEST_OPTIONS))
        cls.out_b = cls.BUILD(BuildContext(cls.dir_b, seed=42, options=TEST_OPTIONS))
        cls.asset_id = cls.CRAFT.asset_id
        cls.manifest = manifest_io.read_manifest(cls.dir_a)
        cls.hp = json.loads((cls.dir_a / es.HARDPOINTS_NAME).read_text(encoding="utf-8"))
        cls.obj = read_obj(cls.dir_a / f"{cls.asset_id}.obj")
        cls.offset = np.array(cls.manifest["centroid_offset"])
        cls.pieces = cls.CRAFT.assemble(cls.CRAFT.look.style)
        cls.spacing = float(cls.manifest["surface_spacing_m"])
        sampled = cv.sample_pieces(cls.pieces, BuildContext(cls.dir_a, seed=42), cls.spacing, buried_margin=es.BURIED_MARGIN_M)
        cls.xyz = np.concatenate([s.samples.positions for s in sampled]) - cls.offset  # the visible surface, body frame

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def authored(self, v: list[float]) -> np.ndarray:
        """A hardpoint back in the design references' frame (the nose at z = 0, x and y from the box centre)."""
        return np.array(v) + self.offset

    # --- files, manifest, budgets ------------------------------------------------------------------------------------
    def test_registered_and_named(self) -> None:
        self.assertIs(ASSETS[self.asset_id], self.BUILD)
        self.assertEqual(self.out_a.asset_id, self.asset_id)
        self.assertEqual(self.out_a.warnings, ())

    def test_all_files_are_written_and_listed(self) -> None:
        names = {p.name for p in self.out_a.files}
        stem = self.asset_id
        expected = {"hardpoints.json", "manifest.json", f"{stem}.glb", f"{stem}.obj"}
        expected |= {f"{stem}_{k}.png" for k in ("albedo", "normal", "orm", "emissive")}
        expected |= {f"{stem}_{k}_low.png" for k in ("albedo", "normal", "orm", "emissive")}
        expected |= {f"{stem}_chunk_{c}.{ext}" for c in self.CHUNKS for ext in ("obj", "glb")}
        self.assertTrue(expected <= names, sorted(expected - names))
        self.assertFalse([n for n in names if "turret" in n], "unarmed")
        for p in self.out_a.files:
            self.assertTrue(p.is_file(), p)

    def test_the_hull_is_its_textured_mesh(self) -> None:
        assert_hull_mesh(self, self.dir_a, self.manifest, f"{self.asset_id}.obj")
        self.assertEqual((self.manifest["asset_id"], self.manifest["frame"], self.manifest["seed"]), (self.asset_id, "godot", 42))

    def test_the_low_texture_set_is_a_mip_level_down(self) -> None:
        surface = self.manifest["mesh"]["surfaces"][0]
        low = surface["detail"]["low"]
        self.assertEqual(low, {k: f"{self.asset_id}_{k}_low.png" for k in ("albedo", "normal", "orm", "emissive")})
        for key, file in low.items():
            high = read_png(self.dir_a / surface[key])
            self.assertEqual(read_png(self.dir_a / file).shape[:2], (high.shape[0] // LOW_SHRINK, high.shape[1] // LOW_SHRINK), key)

    def test_the_hull_is_inside_the_small_craft_budget(self) -> None:
        budget = self.manifest["budget"]
        self.assertEqual((budget["class"], budget["triangles"]), ("small_craft", self.manifest["mesh"]["triangles"]))
        atlas = [cv.HULL_ATLAS_PX]  # the default build's one atlas; the test build's is smaller
        self.assertEqual(over_budget("small_craft", budget["triangles"], texture_mb(atlas), low_set_mb(atlas)), [])

    def test_the_default_atlas_lands_under_its_texel_limit(self) -> None:
        """Four centimetres for a small craft, five for the two rebuilt from their references (``TEXEL_MAX``)."""
        parts = [TexturedPart(p.part.mesh, phase_steps(p.name, False), (), p.name) for p in cv.with_twins(self.pieces)]
        self.assertLess(cv.texel_of(parts, cv.HULL_ATLAS_PX), self.TEXEL_MAX)

    # --- size, frame, shape ----------------------------------------------------------------------------------------------
    def test_dimensions_match_the_reference(self) -> None:
        dims = self.manifest["dimensions_m"]
        self.assertAlmostEqual(dims["length"], self.LENGTH, delta=0.02)
        self.assertAlmostEqual(dims["span"], self.SPAN, delta=0.02 * self.SPAN)
        self.assertAlmostEqual(dims["height"], self.HEIGHT, delta=0.03 * self.HEIGHT)
        self.assertEqual((self.hp["length_m"], self.hp["span_m"], self.hp["height_m"]), (dims["length"], dims["span"], dims["height"]))

    def test_the_authored_frame_is_the_references(self) -> None:
        lo = np.array(self.manifest["aabb_min"]) + self.offset
        hi = np.array(self.manifest["aabb_max"]) + self.offset
        self.assertAlmostEqual(lo[2], 0.0, delta=0.01, msg="the nose at z = 0")
        self.assertAlmostEqual(hi[2], self.LENGTH, delta=0.02)
        self.assertAlmostEqual(lo[0] + hi[0], 0.0, delta=0.01, msg="x centred")
        self.assertAlmostEqual(lo[1] + hi[1], 0.0, delta=0.03 * self.HEIGHT, msg="y centred on the reference's box")
        self.assertAlmostEqual(self.offset[0], 0.0, places=6)

    def test_every_closed_piece_faces_outward(self) -> None:
        for p in self.pieces:
            a, b, c = p.part.mesh.corners()
            volume = float(np.einsum("ij,ij->i", a, np.cross(b, c)).sum()) / 6.0
            self.assertGreater(volume, 0.0, p.name)

    def test_the_mesh_is_mirror_symmetric_in_x(self) -> None:
        assert_mirror_symmetric(self, np.concatenate([p.part.mesh.vertices for p in cv.with_twins(self.pieces)]), "hull")

    def test_the_cockpit_is_forward_and_the_engines_aft(self) -> None:
        eye = self.authored(self.hp["cockpit_camera"]["position"])
        self.assertLess(eye[2], 0.25 * self.LENGTH)
        for pod in self.hp["pods"]:
            self.assertGreater(self.authored(pod["main"]["position"])[2], 0.8 * self.LENGTH, pod["name"])

    def test_the_drives_and_nothing_else_glow(self) -> None:
        glow = glowing_points(self.dir_a, self.manifest["mesh"]) + self.offset
        self.assertGreater(len(glow), 0)
        self.assertTrue(bool(np.all(glow[:, 2] > self.GLOW_FROM * self.LENGTH)), "the glow is aft")

    # --- chunks and hardpoints ---------------------------------------------------------------------------------------------
    def test_chunks_cut_the_hull_and_have_joints(self) -> None:
        assert_chunks_cut_the_hull(self, self.dir_a, self.manifest, self.hp, self.CHUNKS)

    def test_pods_on_both_sides_fire_aft_on_the_thrust_line(self) -> None:
        by_name = {pod["name"]: pod for pod in self.hp["pods"]}
        self.assertEqual(set(by_name), {"l", "r"})
        for pod in self.hp["pods"]:
            main = self.authored(pod["main"]["position"])
            self.assertEqual(pod["main"]["exhaust"], [0.0, 0.0, 1.0], pod["name"])
            self.assertAlmostEqual(main[1], self.THRUST_Y, delta=1e-4, msg=pod["name"])  # the manifest's offset is rounded to 1e-4
            self.assertEqual(pod["side"], "left" if main[0] < 0.0 else "right", pod["name"])
        np.testing.assert_allclose(by_name["l"]["main"]["position"], mirrored(by_name["r"]["main"]["position"]), atol=1e-4)

    def test_hardpoints_schema(self) -> None:
        keys = {"asset_id", "generator_version", "frame", "units", "length_m", "span_m", "height_m", "mass_kg",
                "inertia_estimate_kg_m2", "center_of_mass", "cockpit_camera", "chase_anchor", "muzzles", "pods", "rcs",
                "collision", "nav_lights", "turrets", "docking_ports", "chunks"}  # fmt: skip
        self.assertEqual(set(self.hp), keys | ({"screens"} if self.CRAFT.cabin else set()))
        self.assertEqual(self.hp["turrets"], [], "no turrets")
        self.assertEqual(self.hp["docking_ports"], [], "it lands in bays (Q93)")
        self.assertGreater(self.hp["mass_kg"], 0.0)

    def test_the_centre_of_mass_is_on_the_thrust_line(self) -> None:
        com = self.authored(self.hp["center_of_mass"])
        self.assertAlmostEqual(com[0], 0.0, places=5)
        self.assertAlmostEqual(com[1], self.THRUST_Y, delta=1e-4)
        self.assertTrue(0.3 * self.LENGTH < com[2] < 0.8 * self.LENGTH, com)

    def test_the_retros_fire_forward_from_the_bow(self) -> None:
        by_name = {pod["name"]: pod for pod in self.hp["pods"]}
        for pod in self.hp["pods"]:
            self.assertEqual(pod["retro"]["exhaust"], [0.0, 0.0, -1.0], pod["name"])
            self.assertLess(self.authored(pod["retro"]["position"])[2], 0.1 * self.LENGTH, pod["name"])
        np.testing.assert_allclose(by_name["l"]["retro"]["position"], mirrored(by_name["r"]["retro"]["position"]), atol=1e-4)

    def test_rcs_ports_carry_pilot_terms_and_mirror(self) -> None:
        ports = {port["name"]: port for port in self.hp["rcs"]}
        self.assertEqual(len(ports), len(self.hp["rcs"]), "unique names")
        self.assertEqual(set(ports), self.PORTS)
        for name, port in ports.items():
            self.assertTrue(port["tags"], name)
            self.assertTrue(set(port["tags"]) <= PILOT_TERMS | {"retro"}, name)
            self.assertAlmostEqual(float(np.linalg.norm(port["exhaust"])), 1.0, places=4, msg=name)
            if name.startswith("r_"):
                twin = ports["l_" + name[2:]]
                self.assertEqual(twin.get("radius"), port.get("radius"), name)
                np.testing.assert_allclose(twin["position"], mirrored(port["position"]), atol=1e-4, err_msg=name)
                np.testing.assert_allclose(twin["exhaust"], mirrored(port["exhaust"]), atol=1e-4, err_msg=name)

    def test_every_port_and_muzzle_sits_on_the_surface(self) -> None:
        """A thruster or a gun is on the hull, not floating off it or buried in it."""
        spots = [(p["name"], p["position"]) for p in self.hp["rcs"] + self.hp["muzzles"]]
        spots += [(f"{pod['name']} retro", pod["retro"]["position"]) for pod in self.hp["pods"]]
        for name, position in spots:
            gap = float(np.linalg.norm(self.xyz - np.array(position), axis=1).min())
            self.assertLess(gap, 2.0 * self.spacing, f"{name}: {gap:.2f} m from the nearest surface sample")

    def test_nav_lights_port_on_the_left_and_the_lamp_on_top(self) -> None:
        lights = self.hp["nav_lights"]
        np.testing.assert_allclose(lights["port"], mirrored(lights["starboard"]), atol=1e-4)
        self.assertLess(lights["port"][0], 0.0)
        self.assertGreater(lights["top_lamp"][1], lights["top"][1])
        self.assertEqual(lights["cabin"], self.hp["cockpit_camera"]["position"])

    def test_collision_primitives_cover_the_visible_surface_and_stay_close(self) -> None:
        inside = np.zeros(len(self.xyz), dtype=bool)
        for c in self.hp["collision"]:
            inside |= inside_primitive(self.xyz, c, inflate=self.spacing)
        missed = self.xyz[~inside] + self.offset
        self.assertTrue(bool(inside.all()), f"every visible surface sample; {len(missed)} missed (authored frame): {np.round(missed[:10], 2).tolist()}")
        lo, hi = self.xyz.min(axis=0), self.xyz.max(axis=0)
        for c in self.hp["collision"]:
            basis = np.array([c["basis"][k] for k in ("x", "y", "z")]).T
            np.testing.assert_allclose(basis.T @ basis, np.eye(3), atol=1e-4, err_msg=c["name"])
            self.assertAlmostEqual(float(np.linalg.det(basis)), 1.0, places=3, msg=c["name"])
            self.assertEqual(c["type"], "box", c["name"])
            corners = np.array([[a, b, d] for a in (-1, 1) for b in (-1, 1) for d in (-1, 1)]) * 0.5 * np.array(c["size"])
            extent = corners @ basis.T + np.array(c["position"])
            self.assertTrue(np.all(extent.min(axis=0) >= lo - 0.5) and np.all(extent.max(axis=0) <= hi + 0.5), c["name"])

    def test_collision_is_mirror_symmetric(self) -> None:
        shapes = {c["name"]: c for c in self.hp["collision"]}
        self.assertEqual(len(shapes), len(self.hp["collision"]), "unique names")
        for name, c in shapes.items():
            part = name.split("_")
            side = next((k for k, w in enumerate(part) if w in ("r", "l")), None)
            if side is None:
                self.assertAlmostEqual(c["position"][0], 0.0, places=4, msg=name)
            elif part[side] == "r":
                twin = shapes["_".join(part[:side] + ["l"] + part[side + 1 :])]
                np.testing.assert_allclose(twin["position"], mirrored(c["position"]), atol=1e-4, err_msg=name)
                np.testing.assert_allclose(sorted(twin["size"]), sorted(c["size"]), atol=1e-4, err_msg=name)

    # --- looks, determinism ---------------------------------------------------------------------------------------------------
    def test_same_seed_gives_byte_identical_output(self) -> None:
        for out in self.out_a.files:
            self.assertEqual(sha256(out), sha256(self.dir_b / out.name), out.name)

    def test_invalid_options_are_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaises(ValueError):
                self.BUILD(BuildContext(Path(tmp), options={"spacing": 0.0}))


class CentauriShuttleTests(CraftChecks, unittest.TestCase):
    CRAFT = cs.CRAFT
    BUILD = staticmethod(cs.build)
    LENGTH, SPAN, HEIGHT = 36.0, 51.97, 13.51  # T01's length and the reference's box at it
    CHUNKS = ("body", "stern", "wing_l", "wing_r")
    THRUST_Y = -2.28  # the nozzles' axes
    PORTS = {"r_nose", "l_nose", "nose_up", "nose_down", "r_root", "l_root", "r_root_up", "l_root_up", "r_root_down", "l_root_down"}
    TEXEL_MAX = 0.05  # T97: three and a half times the first build's skin (both wing skins, the pocket, the engines) on the same atlas

    def test_the_cabin_wears_its_light_and_shows_the_screens(self) -> None:
        self.assertIn("cockpit_interior.obj", {p.name for p in self.out_a.files})
        assert_built_cabin(self, self.dir_a, self.hp)

    def test_the_wing_roots_lift_and_roll_it(self) -> None:
        """Q97: a port up and a port down on each wing's root, beside the side thruster, for the lift and the roll."""
        ports = {port["name"]: port for port in self.hp["rcs"]}
        side = self.authored(ports["r_root"]["position"])
        for way, sign in (("up", 1.0), ("down", -1.0)):
            port = ports[f"r_root_{way}"]
            self.assertEqual(port["exhaust"], [0.0, sign, 0.0], way)
            self.assertIn("heave_down" if sign > 0.0 else "heave_up", port["tags"], "it pushes the hull the other way")
            self.assertTrue({"roll_left", "roll_right"} & set(port["tags"]), f"{way}: off the centre line, so it rolls too")
            at = self.authored(port["position"])
            self.assertLess(abs(at[0] - side[0]), 1.5, f"{way}: beside the side thruster")
            self.assertGreater(port["radius"], 0.15, f"{way}: large enough to be seen working")
        self.assertGreater(ports["r_root_up"]["position"][1], ports["r_root_down"]["position"][1] + 0.5, "one on each face of the wing")
        self.assertNotEqual(set(ports["r_root_up"]["tags"]) & {"roll_left", "roll_right"}, set(ports["l_root_up"]["tags"]) & {"roll_left", "roll_right"})

    def test_unarmed_with_the_side_thrust_at_the_wing_roots(self) -> None:
        """Q93: no weapons, no RCS on the wing tips; the side thrust sits on the outer face of each wing's root."""
        self.assertEqual(self.hp["muzzles"], [])
        ports = {port["name"]: port for port in self.hp["rcs"]}
        tip_x = self.authored(self.hp["nav_lights"]["starboard"])[0]
        for name, port in ports.items():
            self.assertLess(abs(self.authored(port["position"])[0]), 0.7 * tip_x, f"{name}: not at a wing tip")
        root = ports["r_root"]
        self.assertEqual(root["exhaust"], [1.0, 0.0, 0.0])
        self.assertIn("sway_left", root["tags"])
        at = self.authored(root["position"])
        self.assertTrue(cp.BODY_STATIONS[-1][1] < at[0] < cp.WING_STATIONS[3][0], "on the wing, just outboard of the body's rim")
        self.assertLess(at[1], float(np.interp(at[0], [s[0] for s in cp.WING_STATIONS], [0.5 * (s[2] + s[4]) for s in cp.WING_STATIONS])),
                        "on the wing's lower, outward face")

    def test_two_main_nozzles_carry_the_reaction_drive(self) -> None:
        """Q93: a reaction drive; the plumes come from the two nozzles either side of the keel, the retros from the nose."""
        for pod in self.hp["pods"]:
            main = self.authored(pod["main"]["position"])
            # Within a millimetre: the manifest's centroid offset is rounded to 0.1 mm, the hardpoints to 0.01 mm.
            self.assertAlmostEqual(abs(main[0]), cp.NOZZLE_X, delta=1e-3)
            self.assertAlmostEqual(main[2], cp.NOZZLE_EXIT_Z, delta=1e-3)
            self.assertAlmostEqual(pod["main"]["radius"], cp.NOZZLE_EXIT_R, places=3)

    def test_the_chosen_look_is_d2(self) -> None:
        """Q89: the maintainer chose D2."""
        self.assertIs(self.CRAFT.look, cs_style.SHUTTLE_LOOK)
        self.assertEqual((self.CRAFT.look.name, self.CRAFT.look.style.name), ("d2", "centauri_shuttle"))

    def test_every_look_has_the_gold_a_crest_and_running_lights(self) -> None:
        for look in (self.CRAFT.look,):
            _, marks = cs.dress(self.pieces, look)
            self.assertEqual({m.kind for m in marks["body"]}, {"rect", "paint"}, look.name)
            self.assertGreater(len(marks["body"]), 30, "dense gold detailing")
            (strip,) = marks["spine"]
            self.assertLess(strip.params["size_m"][0], 2.0 * cp.SPINE_HALF[1], "a strip down the spine's middle, not the whole crown")
            lamp = look.style.material("running_light")
            r, g, b = lamp.emissive
            self.assertTrue(r > 3.0 * g and g >= b, f"{look.name}: red with an orange tinge")
        wing = next(p for p in self.pieces if p.name == "wing_r").part.mesh
        bare = next(p for p in cs.CRAFT.assemble(replace(self.CRAFT.look.style, materials={k: v for k, v in self.CRAFT.look.style.materials.items()
                                                                                             if k != "running_light"})) if p.name == "wing_r").part.mesh
        self.assertGreater(len(wing.faces), len(bare.faces), "the lamps stand on the wing")

    def test_the_crest(self) -> None:
        crest = next(m for m in cs.dress(self.pieces, self.CRAFT.look)[1]["body"] if m.kind == "paint").params["cover"]
        x, z = cs.CREST_AT
        up = np.array([[0.0, 1.0, 0.0]] * 4)
        cover = crest(np.array([[x + cs.CREST_R, 0.0, z], [-x - cs.CREST_R, 0.0, z], [0.0, 0.0, 10.0], [x, 0.0, z - 0.6]]), up)
        self.assertGreater(cover[0], 0.5, "the ring")
        self.assertAlmostEqual(cover[0], cover[1], msg="both sides alike")
        self.assertEqual(cover[2], 0.0, "nothing far from the crest")
        self.assertEqual(crest(np.array([[x + cs.CREST_R, 0.0, z]]), -up[:1])[0], 0.0, "only on upward faces")

    def test_the_lamps_glow_red_on_the_atlas(self) -> None:
        glow = read_png(self.dir_a / self.manifest["mesh"]["surfaces"][0]["emissive"])[..., :3].astype(int)
        self.assertGreater(int(np.sum((glow[..., 0] > 100) & (glow[..., 1] < 0.6 * glow[..., 0]))), 20)

    def test_the_skin_is_a_soft_darker_mottle_not_a_mosaic(self) -> None:
        """Q83: solid violet with darker clouds at a few sizes; no seam lines."""
        dressed, _ = cs.dress(self.pieces, self.CRAFT.look)
        for p in dressed:
            features = p.part.seams.features()
            self.assertTrue(features and all(isinstance(f, cs.Mottle) for f in features), p.name)
            self.assertGreaterEqual(len({f.size_m for f in features}), 2, p.name)
            self.assertTrue(all(0.0 < f.darker <= 0.3 for f in features), p.name)

    def test_the_wings_rise_to_the_tips(self) -> None:
        starboard = self.authored(self.hp["nav_lights"]["starboard"])
        self.assertGreater(starboard[0], 25.0)
        self.assertGreater(starboard[1], 5.0, "the tips stand high over the body")

    def test_the_paint_is_dull(self) -> None:
        """No glint on the paint, as in the stills: rough all over, little clear coat, and a weak mirror."""
        for surface in self.manifest["mesh"]["surfaces"]:
            self.assertEqual(surface["coat"], cs_style.COAT, surface["name"])
            self.assertEqual(surface["glint"], cs_style.GLINT, surface["name"])
        orm = read_png(self.dir_a / self.manifest["mesh"]["surfaces"][0]["orm"])[..., :3].astype(float) / 255.0
        painted = (orm[..., 2] < 0.1) & (orm[..., 1] > 0.0)
        self.assertGreater(float(np.percentile(orm[..., 1][painted], 5)), 0.55)

    def test_the_look_is_violet(self) -> None:
        r, g, b = self.CRAFT.look.style.material("hull").albedo[:3]
        self.assertTrue(b > r > g)


class MinbariFlyerTests(CraftChecks, unittest.TestCase):
    CRAFT = mf.CRAFT
    BUILD = staticmethod(mf.build)
    LOOKS = staticmethod(mf_style.looks)
    LENGTH, SPAN, HEIGHT = 40.0, 18.48, 8.2  # Q67's length and the reference's box at it
    CHUNKS = ("body", "bow", "tail", "crossbar", "spindle_l", "spindle_r")
    THRUST_Y = 0.0  # the spindles' axes
    TEXEL_MAX = 0.05  # T97: the reference's lobed hulls have two thirds more skin than the first build's flat webs, on the same atlas
    PORTS = {"r_blade_up", "l_blade_up", "r_blade_down", "l_blade_down", "r_inner", "l_inner"}

    def test_two_plasma_guns_fire_forward_from_the_inner_hulls(self) -> None:
        """Q91, Q97: two forward guns, each at the mouth of a modelled bore in an inner hull's front, either side of the fuselage."""
        guns = {m["name"]: m for m in self.hp["muzzles"]}
        self.assertEqual(set(guns), {"r_gun", "l_gun"})
        np.testing.assert_allclose(guns["l_gun"]["position"], mirrored(guns["r_gun"]["position"]), atol=1e-4)
        for name, gun in guns.items():
            self.assertEqual(gun["direction"], [0.0, 0.0, -1.0], name)
            at = self.authored(gun["position"])
            self.assertAlmostEqual(abs(at[0]), mp.GUN_AT[0], places=4, msg=f"{name}: on its bore's axis")
            self.assertAlmostEqual(at[2], mp.GUN_MOUTH[0], places=4, msg=f"{name}: at the bore's mouth")
            ahead = self.xyz + self.offset
            ahead = ahead[ahead[:, 2] < at[2] - 0.3]
            self.assertGreater(float(np.hypot(ahead[:, 0] - at[0], ahead[:, 1] - at[1]).min()), 0.2, f"{name}: a clear line ahead")

    def test_the_blades_pods_fire_forward_and_draw_the_braking_thrust(self) -> None:
        """Q97: both pods on each blade fire forward from their holes (no inward set); they stand in for the pod's retro."""
        x, y = mp.THRUSTER_AT
        ports = {port["name"]: port for port in self.hp["rcs"]}
        for side, sx in (("r", 1.0), ("l", -1.0)):
            for way, sy in (("up", 1.0), ("down", -1.0)):
                port = ports[f"{side}_blade_{way}"]
                np.testing.assert_allclose(self.authored(port["position"]), [sx * x, sy * y, mp.THRUSTER_Z], atol=1e-4)
                self.assertEqual(port["exhaust"], [0.0, 0.0, -1.0])
                self.assertEqual(port["pod"], side)
                self.assertIn("retro", port["tags"])
                self.assertIn("yaw_right" if sx > 0.0 else "yaw_left", port["tags"], "braking on one side turns it that way")
                self.assertAlmostEqual(port["radius"], mp.THRUSTER_HOLE_R, places=3)
        for pod in self.hp["pods"]:
            retro = self.authored(pod["retro"]["position"])
            self.assertAlmostEqual(abs(retro[0]), mp.BLADE_NOSE[0], places=4, msg="the thrust acts between the blade's two pods")
            self.assertAlmostEqual(retro[1], 0.0, delta=1e-4)

    def test_the_inner_pods_vector_their_thrust(self) -> None:
        """Q97: the thruster in each outer hull's front, just inside the blade, swings its plume about 170 degrees up and down, and sideways as far as it can
        without the plume touching the blade beside it or reaching the other side of the craft."""
        ports = {port["name"]: port for port in self.hp["rcs"]}
        right, left = ports["r_inner"], ports["l_inner"]
        for port in (right, left):
            self.assertEqual(port["exhaust"], [0.0, 0.0, -1.0])
            self.assertEqual(set(port["tags"]), {"sway_left", "sway_right", "heave_up", "heave_down"})
            swing = port["vector"]
            self.assertAlmostEqual(swing["up_deg"] + swing["down_deg"], 170.0)
        self.assertEqual((right["vector"]["left_deg"], right["vector"]["right_deg"]), (left["vector"]["right_deg"], left["vector"]["left_deg"]),
                         "mirrored: each swings further inboard than outboard")
        self.assertGreater(right["vector"]["left_deg"], right["vector"]["right_deg"])
        at = self.authored(right["position"])
        self.assertTrue(mp.GUN_AT[0] < at[0] < mp.BLADE_NOSE[0], "between the gun and the blade")
        # The plume at every limit and corner, as the game draws it (ten radii long, narrowing to 0.3): clear of the hull
        # once it has left its own pod's mouth.
        hull = self.xyz + self.offset
        hull = hull[hull[:, 0] > 0.0]
        radius, length = right["radius"], 10.0 * right["radius"]
        swing = right["vector"]
        for az_deg in (-swing["left_deg"], 0.0, swing["right_deg"]):
            for el_deg in (-swing["down_deg"], 0.0, swing["up_deg"]):
                az, el = np.radians(az_deg), np.radians(el_deg)
                way = np.array([np.sin(az) * np.cos(el), np.sin(el), -np.cos(az) * np.cos(el)])
                for t in np.linspace(0.25, 1.0, 16):
                    reach = radius * (1.0 - 0.7 * t)
                    gap = float(np.linalg.norm(hull - (at + way * length * t), axis=1).min())
                    self.assertGreater(gap, reach, f"az {az_deg} el {el_deg}: the plume meets the hull {length * t:.1f} m out")

    def test_the_hulls_and_pods_open_forward_in_dark_holes(self) -> None:
        """Q97: a modelled hole in each inner hull (the gun's bore), each thruster pod and each outer hull (the vectoring thruster's),
        its inside dark; the outer hulls' is the larger, a rounded rectangle."""
        by_name = {p.part.name: p.part for p in self.pieces}
        (gz, _, _, gd), (vz, vw, vh, vd) = mp.GUN_MOUTH, mp.VECTOR_MOUTH
        tx, ty = mp.THRUSTER_AT
        holes = {"gun": ("pod_r", (*mp.GUN_AT, gz + gd)),
                 "thruster up": ("blade_r", (tx, ty, mp.THRUSTER_Z + mp.THRUSTER_HOLE_DEPTH)),
                 "thruster down": ("blade_r", (tx, -ty, mp.THRUSTER_Z + mp.THRUSTER_HOLE_DEPTH)),
                 "vectoring": ("lobe_r", (*mp.VECTOR_AT, vz + vd))}
        dark = self.CRAFT.look.style.material("interior").name
        for name, (piece, floor) in holes.items():
            mesh = by_name[piece].mesh
            self.assertLess(float(np.linalg.norm(mesh.vertices - np.array(floor), axis=1).min()), 1e-6, f"{name}: the hole has a floor inside")
            self.assertIn(dark, {m.name for m in mesh.materials}, f"{name}: its wall and floor are the dark inside")
            self.assertEqual(float(mp.in_holes(np.array([floor]), np.zeros((1, 3)))[0]), 1.0, f"{name}: its inside is painted dark")
        self.assertGreater(vw * vh, mp.THRUSTER_HOLE_R ** 2, "the vectoring thruster's hole is the larger")
        psi = np.linspace(0.0, 2.0 * np.pi, 256, endpoint=False)
        r = mp.mouth_reach(vw, vh, mp.VECTOR_POWER)(psi)
        fill = float(np.abs(r * np.cos(psi) * r * np.sin(psi)).max()) / (vw * vh)
        self.assertTrue(0.6 < fill < 1.0, f"a rectangle with rounded corners, not an ellipse (0.5) or a sharp box (1): {fill:.2f}")
        self.assertEqual(float(mp.in_holes(np.array([[mp.GUN_AT[0], 1.2, 8.0]]), np.zeros((1, 3)))[0]), 0.0, "the hull outside stays painted")
        # Each mouth lies inside the front it is cut into, with a rim left round it.
        for shell, at, z, reach in (("inner", mp.GUN_AT, gz, mp.mouth_reach(*mp.GUN_MOUTH[1:3])), ("outer", mp.VECTOR_AT, vz, mp.mouth_reach(vw, vh, mp.VECTOR_POWER))):
            ring = mp.ring_at(mp.rings_of(shell), z)
            d = ring[:, :2] - np.array(at)
            self.assertGreater(float((np.hypot(d[:, 0], d[:, 1]) - reach(np.arctan2(d[:, 1], d[:, 0]))).min()), 0.03, f"{shell}: a rim round the mouth")
        # In the built atlas the holes' floors are near black.
        dressed, marks = mf.dress(self.pieces, self.CRAFT.look)
        for name in mf.HOLED:
            last = marks[name][-1]
            self.assertEqual(last.kind, "paint")
            self.assertLess(max(last.colour), 0.02, f"{name}: the holes' coat is laid last and is dark")

    # --- the shape against the reference (T97, Q115) -----------------------------------------------------------------------
    def reference(self) -> np.ndarray:
        import sys

        sys.path.insert(0, str(REPO))
        from tools.refview import refview

        raw, _ = refview.read_stl(REFERENCE_STL)
        return refview.to_ship_frame(raw, refview.file_rotation(*mf.REFERENCE_MAPPING), mf.REFERENCE_LENGTH_M)[0]

    @staticmethod
    def triangles(pieces) -> np.ndarray:
        hull = Mesh.concatenate(p.part.mesh for p in cv.with_twins(pieces))
        return hull.vertices[hull.faces]

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_the_silhouettes_score_ninety_percent_against_the_model(self) -> None:
        from tools.refview import compare

        model = self.reference()
        result = compare.compare_shapes(model, self.triangles(self.pieces), float(np.ptp(model[..., 2])))
        self.assertEqual(compare.judge({n: v.iou for n, v in result.views.items()}, result.ratios), [])

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_every_part_s_sections_score_ninety_percent_against_the_model(self) -> None:
        """T97: the silhouettes cannot see a part's shape inside the outline, so each part is cut through as the fighters' are;
        the thinned mesh scores within 0.025 of the whole table's (T94's check; the worst is an inner hull's tail, a section
        0.3 m across, where a centimetre of thinning is a fortieth of it)."""
        model = self.reference()
        from tools.refview.sections import PASS_IOU, SectionPlane, section_score

        build, full = self.triangles(self.pieces), self.triangles(mp.assemble(self.CRAFT.look.style, full=True))
        parts = {part for part, *_ in mf.SECTION_PLANES}
        self.assertEqual(parts, {"fuselage", "inner_hull", "tail_fork", "outer_hull", "web", "blade", "thruster_pod", "waist_pod", "inner_fin",
                                 "crossbar", "spindle", "rods"}, "a cut through every part")
        failures = []
        for part, axis, value, window, pixel in mf.SECTION_PLANES:
            plane = SectionPlane(part, axis, value, window)
            score, whole = section_score(model, build, plane, pixel), section_score(model, full, plane, pixel)
            if score.iou < PASS_IOU or score.iou < whole.iou - 0.025:
                failures.append(f"{part} at {'xyz'[axis]} {value:.2f}: {score.iou:.3f} (the whole table {whole.iou:.3f})")
        self.assertEqual(failures, [])

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_every_piece_of_the_model_is_filled(self) -> None:
        """T97's per-piece check: each of the reference's shells 0.3 m or more, cut through its middle, is filled as the build
        is. One waiver: the port strut between a spindle's rods, which the reference offsets the same way on both sides
        (0.13 m; the build mirrors the starboard one)."""
        from tools.refview.piece_fill import piece_fill
        from tools.refview.sections import PASS_IOU

        scores = piece_fill(self.reference(), self.triangles(self.pieces))
        self.assertEqual(len(scores), 43)
        failed = [s.plane.name for s in scores if s.iou < PASS_IOU]
        self.assertEqual(failed, ["shell at (-8.4, +0.2, 27.6), 0.1 x 0.8 x 0.2 m"])

    def test_the_table_holds_numbers_not_a_mesh(self) -> None:
        """The reference's shells as lofts (stations of a floor, a top and edges, or a reach round a centre) and boxes."""
        table = mp.measured()
        self.assertEqual((table["source"], table["length_m"], tuple(table["mapping"])), (REFERENCE_STL.name, mf.REFERENCE_LENGTH_M, mf.REFERENCE_MAPPING))
        self.assertEqual(set(table["lofts"]), {"fuselage", "cap", "petal", "outer", "inner", "web", "blade", "thruster", "waist", "fin", "spindle",
                                               "rod_up", "rod_down", "bulb_up", "bulb_down", "crossbar"})
        for name, loft in table["lofts"].items():
            self.assertIn(loft["kind"], ("hb", "polar"), name)
            self.assertGreaterEqual(len(loft["stations"]), 3, name)
            self.assertLess(loft["span"][0], loft["span"][1], name)
        self.assertEqual(len(table["pieces"]), 4, "the strut between a spindle's rods and three studs on the web")
        self.assertNotIn("triangles", table)

    def test_the_parts_are_the_references(self) -> None:
        """The detail checklist's sizes, places and counts (docs/assets-civilian.md, "Minbari Flyer: the rebuild")."""
        by_name = {p.part.name: p.part.mesh for p in self.pieces}

        def box(name: str) -> tuple[np.ndarray, np.ndarray]:
            return by_name[name].vertices.min(axis=0), by_name[name].vertices.max(axis=0)

        expected = {  # piece: (x from, x to), (y from, y to), (z from, z to)
            "body": ((-3.06, 3.06), (-3.06, 3.06), (1.57, 39.46)),  # the fuselage and the petals' tips
            "canopy": ((-1.23, 1.23), (-1.23, 1.23), (0.71, 1.94)),  # the nose cap: the cockpit window
            "pod_r": ((0.68, 4.61), (-1.36, 1.37), (mp.GUN_MOUTH[0], 39.48)),  # the inner hull, to the tail fork
            "lobe_r": ((2.6, 8.26), (-1.48, 1.48), (mp.VECTOR_MOUTH[0], 31.31)),  # the outer hull
            "web_r": ((1.2, 7.3), (-0.2, 0.19), (2.97, 29.93)),
            "blade_r": ((7.67, 9.04), (-4.1, 4.1), (0.0, 13.52)),
            "waist_r": ((1.56, 2.82), (-1.28, 1.28), (23.42, 29.26)),
            "fin_r": ((2.76, 3.64), (-1.7, 1.69), (21.88, 33.0)),
            "crossbar": ((-8.33, 8.33), (-0.31, 0.25), (29.88, 34.75)),
            "spindle_r": ((7.42, 9.24), (-3.67, 3.66), (25.19, 40.0)),
        }
        self.assertEqual(set(by_name), set(expected))
        for name, spans in expected.items():
            lo, hi = box(name)
            for axis, (a, b) in enumerate(spans):
                slack = 0.12 if name == "web_r" else 0.06  # the web's thin tips fall between its stations
                self.assertAlmostEqual(float(lo[axis]), a, delta=slack, msg=f"{name}: {'xyz'[axis]} from")
                self.assertAlmostEqual(float(hi[axis]), b, delta=slack, msg=f"{name}: {'xyz'[axis]} to")
        # Counts: twelve petals round the nose, a waist pod above and below the middle plane, two rods with a bulb each.
        self.assertEqual(mp.PETALS, 12)
        waist = by_name["waist_r"].vertices
        gap = waist[np.abs(waist[:, 2] - 24.5) < 0.3]
        self.assertGreater(float(np.abs(gap[:, 1]).min()), 0.1, "two pods, apart forward of their neck")
        for rod, bulb in (("rod_up", "bulb_up"), ("rod_down", "bulb_down")):
            r, b = mp.rings_of(rod), mp.rings_of(bulb)
            self.assertGreater(float(np.ptp(b[-1][:, 0])), 1.2 * float(np.ptp(r[len(r) // 2][:, 0])), f"{bulb} is wider than its rod")
            self.assertLess(float(b[0][0, 2]), float(r[0][0, 2]), f"{bulb} leads its rod")

    def test_the_cockpit_window_is_tinted_glossy_glass(self) -> None:
        """The nose cap inside the petals is the cockpit's window (the fan orthos' front view): a part of its own in glass
        tinted blue-violet (the maintainer, 2026-12-02), glossy, lighter towards its rim, with none of the body's pattern over it."""
        by_name = {p.part.name: p.part for p in self.pieces}
        glass = self.CRAFT.look.style.material("canopy_glass")
        self.assertEqual({m.name for m in by_name[mp.CANOPY].mesh.materials}, {glass.name}, "the cap is all glass")
        self.assertNotIn(glass.name, {m.name for m in by_name["body"].mesh.materials})
        red, green, blue = glass.albedo[:3]
        self.assertGreater(blue, 0.03, "tinted, not near-black")
        self.assertGreater(blue, 2.0 * max(red, green), "and the tint is blue")
        self.assertLess(glass.roughness_value, 0.2, "glossy")
        _, marks = mf.dress(self.pieces, self.CRAFT.look)
        self.assertEqual([m.kind for m in marks[mp.CANOPY]], ["paint"], "the pattern stops at the glass: only its rim's lighter tint")
        self.assertNotIn(mp.CANOPY, mf.LOBES)
        # In the built atlas: the dome's fore part, ahead of the petals' tips, where nothing else stands.
        centres, rgb, area, _ = painted_faces(self.dir_a, self.manifest["mesh"])
        _, orm = painted_points(self.dir_a, self.manifest["mesh"], "orm")
        at = centres + self.offset
        radius = np.hypot(at[:, 0], at[:, 1])
        dome = (at[:, 2] < 1.5) & (radius < 1.2)
        self.assertGreater(float(area[dome].sum()), 2.0, "the glass region exists: a dome some 2.4 m across")
        tint = rgb[dome]
        self.assertGreater(float(tint[:, 2].min()), 0.12, "every texel of it tinted, none black")
        self.assertTrue(bool((tint[:, 2] > 1.6 * tint[:, :2].max(axis=1)).all()), "and blue")
        self.assertLess(float(tint.max(axis=1).max()), 0.6, "none as light as the hull")
        middle, edge = dome & (radius < 0.3), dome & (radius > 0.9)
        self.assertGreater(float(rgb[edge].mean()), 1.3 * float(rgb[middle].mean()), "lighter towards the rim")
        self.assertLess(float(orm[dome][:, 1].mean()), 0.3, "and glossy")
        skin = (at[:, 2] > 2.5) & (at[:, 2] < 6.0) & (radius < 3.1)  # the petals and the fuselage behind it
        self.assertGreater(float(rgb[skin].mean()), 1.7 * float(rgb[dome].mean()), "darker than the pale petals round it")
        # It keeps its hit volume and its share of the mass.
        self.assertEqual([c.name for c in by_name[mp.CANOPY].collision], ["cap"])
        self.assertGreater(by_name[mp.CANOPY].mass_kg, 100.0)

    def test_the_mesh_is_thinned_and_the_mass_is_the_whole_tables(self) -> None:
        """T94: the mesh from the stations and ring points the rest cannot stand in for; the masses and hit volumes from all."""
        full = mp.assemble(self.CRAFT.look.style, full=True)
        lean_count = sum(p.part.mesh.face_count for p in cv.with_twins(self.pieces))
        full_count = sum(p.part.mesh.face_count for p in cv.with_twins(full))
        self.assertLess(lean_count, 0.6 * full_count)
        self.assertLess(lean_count, 30_000, "the small craft budget (Q38)")
        for a, b in zip(self.pieces, full, strict=True):
            self.assertEqual(a.part.mass_kg, b.part.mass_kg, a.name)
            self.assertEqual([c.to_json(digits=5) for c in a.part.collision], [c.to_json(digits=5) for c in b.part.collision], a.name)
        self.assertAlmostEqual(sum(p.part.mass_kg for p in cv.with_twins(self.pieces)), mp.HULL_MASS_KG, delta=5.0)

    OPTIONS = ("p1",)

    def test_one_look_the_bluer_one(self) -> None:
        """The maintainer's choice among the three shown (2026-11-25): P1, purple bands inside blue outlines on a pale body."""
        looks = self.LOOKS()
        self.assertEqual(tuple(looks), self.OPTIONS)
        look = self.CRAFT.look
        self.assertEqual(look.name, "p1")
        r, g, b = look.style.material("hull").albedo[:3]
        self.assertTrue(b > r and b > g, "a pale blue body")
        self.assertLess(look.style.material("hull").metallic, 0.2, "low gloss: the colour holds in full light")
        red, blue = (lambda c: c >> 16), (lambda c: c & 0xFF)
        self.assertGreater(red(look.purple), red(look.band_blue), "the core is purple, its outline blue")
        self.assertGreater(blue(look.band_blue), red(look.band_blue) + 100, "a clear blue")
        self.assertGreater(blue(look.fin_outer), blue(look.fins), "the fins' outboard faces are the brighter blue")

    def test_the_look_is_named_or_refused(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            self.BUILD(BuildContext(Path(tmp), seed=42, options={**TEST_OPTIONS, "look": "p1"}))
            albedo = self.manifest["mesh"]["surfaces"][0]["albedo"]
            self.assertEqual(sha256(Path(tmp) / albedo), sha256(self.dir_a / albedo), "p1 is the default")
            for gone in ("p2", "z"):
                with self.assertRaises(ValueError):
                    self.BUILD(BuildContext(Path(tmp), options={"look": gone}))

    def test_the_skin_is_the_hexagonal_grid(self) -> None:
        """Q45: hexagons on every piece, their shades in the low set; off the fins the seams are cut heavier, so they read on
        the pale body as they do on the fins (round 3)."""
        dressed, marks = mf.dress(self.pieces, self.CRAFT.look)
        seams = {}
        for p in dressed:
            if p.name == mp.CANOPY:
                self.assertFalse(p.part.seams, "the cockpit window is plain glass: no grid")
                continue
            features = p.part.seams.features()
            self.assertTrue(features and all(isinstance(f, Hexes) for f in features), p.name)
            self.assertIn(1, {f.level for f in features}, p.name)
            self.assertEqual({f.cell_m for f in features}, {self.CRAFT.look.hex_m}, f"{p.name}: one grid everywhere")
            seams[p.name] = features[1]
        fin = seams["blade_r"]
        self.assertEqual((fin.width, fin.depth, fin.dark), (1.0, 1.0, 0.6), "the fins' seams as the maintainer passed them")
        self.assertEqual(seams["spindle_r"], fin)
        for name in ("body", "pod_r", "lobe_r", "web_r", "fin_r", "waist_r", "crossbar"):
            seam = seams[name]
            self.assertTrue(seam.width > fin.width and seam.depth > fin.depth and seam.dark > fin.dark, name)
        for name in mf.LOBES:
            self.assertTrue(marks[name], f"{name}: painted")

    def test_dark_fins_and_no_painted_light(self) -> None:
        _, marks = mf.dress(self.pieces, self.CRAFT.look)
        for name in mf.FINS:
            self.assertEqual(len(marks[name]), 2 + len(mfp.LAYERS) + (name.startswith("blade")), f"{name}: the fins' blue, their outboard blue, the pattern, and on the blades the holes' dark")
        self.assertFalse([name for name, painted in marks.items() if any(m.kind == "flood" for m in painted)], "no hidden lamp lights the hull")
        self.assertEqual(marks["crossbar"][0].colour, tuple(capture_albedo(self.CRAFT.look.bar)), "the crossbar is bright blue paint")

    def test_the_fins_outboard_faces_are_the_bright_blue(self) -> None:
        pts = np.array([[8.0, 0.0, 4.0], [8.0, 0.0, 4.0], [-8.0, 0.0, 4.0], [-8.0, 0.0, 4.0], [8.0, 3.0, 4.0]])
        nrm = np.array([[1.0, 0.0, 0.0], [-1.0, 0.0, 0.0], [-1.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0]])
        np.testing.assert_allclose(mfp.outboard(pts, nrm), [1.0, 0.0, 1.0, 0.0, 0.0])
        _, marks = mf.dress(self.pieces, self.CRAFT.look)
        outer = marks["blade_l"][1]
        self.assertEqual(outer.colour, tuple(capture_albedo(self.CRAFT.look.fin_outer)))
        self.assertIs(outer.params["cover"], mfp.outboard)

    def test_the_pattern_is_a_line_with_branching_bands(self) -> None:
        """Q90: a dark line along each lobe, thick curved bands branching from it and fading out, each a purple core inside a
        wider blue outline; soft everywhere."""
        lobe = mfp.Tube(0.0)
        rng = np.random.default_rng(1)
        z = rng.uniform(6.0, 20.0, 6000)
        angle = rng.uniform(0.0, 2.0 * np.pi, 6000)
        pts = np.column_stack([2.8 * np.cos(angle), 2.8 * np.sin(angle), z])
        k = mfp.strokes(pts, lobe, 1.0)
        crown = np.abs(np.sin(angle)) > np.cos(0.2)  # within 0.2 rad of the crown or the keel
        self.assertGreater(int(np.sum(k.line > 0.5)), 50, "a line")
        self.assertTrue(bool(np.all(crown[k.line > 0.5])), "the lines run along the crown and the keel, meandering a little")
        sides = np.abs(np.cos(angle)) > 0.99
        self.assertLess(float(k.line[sides].max()), 0.01, "and not down the flanks")
        self.assertTrue(0.05 < float(np.mean(k.core > 0.5)) < 0.5, "bands cover part of the lobe")
        self.assertGreater(float(np.mean((k.outline > 0.05) & (k.outline < 0.95))), 0.05, "soft edges")
        self.assertTrue(bool(np.all(k.outline >= k.core - 1e-9)), "the blue outline wraps the purple core")
        self.assertGreater(float(np.mean(k.outline > 0.5)), 1.5 * float(np.mean(k.core > 0.5)), "and is much the wider")
        self.assertGreater(float(k.root[(k.core > 0.5) & ~crown].mean()), 0.0)
        far = (k.core > 0.05) & (np.abs(k.distance) > 0.85 * 2.8 * 0.5 * np.pi)
        self.assertFalse(bool(far.any()), "bands fade out before the flanks")
        covers = {layer: mfp.cover(pts, pts, lobe, 1.0, layer) for layer in mfp.LAYERS}
        self.assertEqual(tuple(covers), ("blue", "purple", "dark"), "painted outline first, the core over it, the line last")
        self.assertTrue(all(bool(np.all((c >= 0.0) & (c <= 1.0))) for c in covers.values()))
        twin = mfp.strokes(pts * np.array([-1.0, 1.0, 1.0]), lobe, 1.0).core
        self.assertGreater(float(np.mean(np.abs(k.core - twin) > 0.5)), 0.02, "the bands differ left and right")

    def test_the_body_has_wide_outlines_and_few_lines(self) -> None:
        """Round 3 (2026-11-25): off the fins the blue outlines are much wider and fuller; only the fuselage, the pods and the
        crossbar keep a line, and the lobes without one keep their bands."""
        for name in mf.FINS:
            lobe = mf.LOBES[name]
            self.assertEqual((lobe.outline, lobe.edge, lobe.line), (1.0, 3.0, True), f"{name}: the fins stay as they were")
        lined = {name for name, lobe in mf.LOBES.items() if lobe.line and name not in mf.FINS}
        self.assertEqual(lined, {"body", "pod_r", "pod_l", "crossbar"})
        for name, lobe in mf.LOBES.items():
            if name not in mf.FINS:
                self.assertGreaterEqual(lobe.outline, 1.5, name)
        rng = np.random.default_rng(3)
        angle = rng.uniform(0.0, 2.0 * np.pi, 8000)
        pts = np.column_stack([2.8 * np.cos(angle), 2.8 * np.sin(angle), rng.uniform(6.0, 20.0, 8000)])
        old, new = mfp.Tube(0.0), mfp.Tube(0.0, outline=mf.BODY_OUTLINE, edge=mf.BODY_EDGE)
        was, now = mfp.strokes(pts, old, 1.0), mfp.strokes(pts, new, 1.0)
        np.testing.assert_array_equal(was.core, now.core, "the purple cores are the same bands")
        self.assertGreater(float(np.mean(now.outline > 0.5)), 1.5 * float(np.mean(was.outline > 0.5)), "the blue is much the wider")
        bare = mfp.Tube(0.0, line=False)
        crown = np.abs(mfp.strokes(pts, bare, 1.0).distance) < 0.05
        self.assertGreater(int(crown.sum()), 20)
        for layer in mfp.LAYERS:
            self.assertLess(float(mfp.cover(pts, pts, bare, 1.0, layer)[crown].max()), 0.05, f"{layer}: nothing along the line")
        self.assertGreater(float(np.mean(mfp.cover(pts, pts, bare, 1.0, "purple") > 0.5)), 0.4 * float(np.mean(was.core > 0.5)),
                           "the bands are still there")

    def test_the_bands_are_thick_and_uneven(self) -> None:
        """Round 2 (2026-11-25): about three times the first pattern's 0.12 m strokes, no two alike."""
        self.assertGreaterEqual(mfp.STROKE_WIDTH_M * mfp.OUTLINE_WIDTHS, 3.0 * 0.12)
        self.assertGreater(mfp.STROKE_PITCH_M, 2.0 * mfp.STROKE_WIDTH_M * mfp.OUTLINE_WIDTHS, "the fins' bands stay apart")
        sheet = mfp.Sheet(along=2, across=1, centre=0.0, reach_m=3.0)
        z = np.linspace(0.0, 60.0, 24000)
        core = mfp.strokes(np.column_stack([np.zeros_like(z), np.full_like(z, 0.6), z]), sheet, 2.0).core > 0.5
        edges = np.flatnonzero(np.diff(core.astype(int)))
        widths = np.diff(z[edges])[:: 2] if core[0] == 0 else np.diff(z[edges])[1::2]
        self.assertGreater(len(widths), 15)
        self.assertGreater(float(np.median(widths)), 0.2, "thick")
        self.assertGreater(float(widths.max() / widths.min()), 1.5, "uneven")

    def test_a_flat_sheet_keeps_its_thin_edge_clean(self) -> None:
        """A band across a web's 0.4 m edge was cut into bars: blocks, seen from the side."""
        sheet = mfp.Sheet(2, 0, 6.0, 1.3, mirror=True, flat=True)
        z = np.linspace(4.0, 18.0, 400)
        pts = np.column_stack([np.full_like(z, 6.0), np.zeros_like(z), z])
        edge, face = np.tile([1.0, 0.0, 0.0], (len(z), 1)), np.tile([0.0, 1.0, 0.0], (len(z), 1))
        for layer in mfp.LAYERS:
            self.assertEqual(float(mfp.cover(pts, edge, sheet, 1.0, layer).max()), 0.0, layer)
        self.assertGreater(float(mfp.cover(pts, face, sheet, 1.0, "dark").max()), 0.9)
        self.assertTrue(all(mf.LOBES[name].flat for name in ("web_r", "web_l", "crossbar")))
        self.assertFalse(mf.LOBES["fin_r"].line, "the inner fins wear the body's bands, without a line")

    def test_a_curving_hull_s_line_follows_it(self) -> None:
        """T97: the inner hulls sweep in towards the tail, so their paint's line follows their crown, not a straight axis."""
        lobe = mf.LOBES["pod_r"]
        for z, x in lobe.track[1:-1]:
            crown = np.array([[x, 1.0, z]])
            self.assertLess(abs(float(mfp.strokes(crown, lobe, 1.0).distance[0])), 0.15, f"the line runs over the crown at z {z:.1f}")
        self.assertGreater(lobe.track[1][1] - lobe.track[-2][1], 1.0, "the hull's axis moves inboard by over a metre")
        self.assertEqual([x for _, x in mf.LOBES["pod_l"].track], [-x for _, x in lobe.track])

    def test_the_crossbar_carries_a_spindle_at_each_tip(self) -> None:
        starboard = self.authored(self.hp["nav_lights"]["starboard"])
        self.assertGreater(starboard[0], 9.0)
        self.assertTrue(0.7 * self.LENGTH < starboard[2] < 0.9 * self.LENGTH)


if __name__ == "__main__":
    unittest.main()
