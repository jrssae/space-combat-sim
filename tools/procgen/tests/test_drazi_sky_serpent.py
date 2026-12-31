"""``drazi_sky_serpent`` (M10-T39, T93): files, the class budget with the half-size low set, the look (Q111: lilac-grey with a
rust-red cone, glowing pod tips and lit ports on the tail bulb, its own colours beside the Drazi capitals' pack), the cone as the
bow (Q112), the shape against its reference model (the 90 % rule), frames and symmetry, chunks and joints, the hardpoints contract
(two engines, three pod guns, the loadout), collision coverage, mass and inertia from the hull, determinism."""

from __future__ import annotations

import hashlib
import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS
from tools.procgen.assets import drazi_sky_serpent as ss
from tools.procgen.assets import faction_fighter as kit
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import CLASS_BUDGETS
from tools.procgen.core.color import capture_albedo
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Mesh
from tools.procgen.core.image import read_png
from tools.procgen.core.obj import read_obj
from tools.procgen.parts import sky_serpent_shells as shells
from tools.procgen.parts.sky_serpent import lean
from tools.procgen.styles.drazi import DRAZI, LILAC, RUST, SERPENT_COAT, TIP_GLOW_SRGB
from tools.procgen.styles.ea_civilian import lin
from tools.procgen.tests.cabin_checks import assert_built_cabin

REPO = Path(__file__).resolve().parents[3]
REFERENCE_STL = REPO / "references" / "Drazi_Sky_serpant_fighter_19m.stl"  # gitignored; 19.12 m (Q106)
SMALL = {"atlas_px": 1024, "spacing": 0.12}  # the smallest atlas its charts fit
PIECE_PIXELS = 48  # across the smallest window (``piece_fill.PIXELS_ACROSS``)
PIECES = 66  # the model's shells at least 0.3 m long
LEAK_SHARE = 0.35  # a scan row whose fill runs this much of the window past ours leaks through a gap in the model's open shell
# The pieces whose cut the model itself does not close, and how many of the cut's 48 or more rows may leak: the wing's skin has a gap at
# its root, and the housing's skin turns in at each window.
LEAKING = {"2.1 x 1.5 x 6.9 m": 3, "0.5 x 0.3 x 1.0 m": 44, "0.3 x 0.2 x 1.0 m": 10}
OPEN_BAR = "0.5 x 0.3 x 0.1 m"  # the front window: the bar in its middle is an open sheet, empty in the model's cut, so ours is left out too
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


class SkySerpentTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        root = Path(cls._tmp.name)
        cls.dir_a, cls.dir_b = root / "a", root / "b"
        cls.out_a = ss.build(BuildContext(cls.dir_a, seed=42, options=SMALL))
        cls.out_b = ss.build(BuildContext(cls.dir_b, seed=42, options=SMALL))
        cls.manifest = manifest_io.read_manifest(cls.dir_a)
        cls.placed, cls.skin, cls.offset = ss.placed_parts(BuildContext(cls.dir_a, seed=42), SMALL["spacing"])
        cls.samples = np.concatenate([p.samples.positions for p in cls.placed if p.samples is not None])
        cls.hp = json.loads((cls.dir_a / "hardpoints.json").read_text(encoding="utf-8"))
        cls.obj = read_obj(cls.dir_a / "drazi_sky_serpent.obj")

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def authored(self, point) -> np.ndarray:
        return np.asarray(point, dtype=float) + np.asarray(self.offset)

    # --- files, manifest, budget ---------------------------------------------------------------------------
    def test_it_is_registered_and_every_file_is_listed(self) -> None:
        self.assertIs(ASSETS[ss.ASSET_ID], ss.build)
        expected = {"drazi_sky_serpent.obj", "drazi_sky_serpent.mtl", "hardpoints.json", "manifest.json", "drazi_sky_serpent.glb",
                    "cockpit_interior.obj", "cockpit_interior.mtl"}
        expected |= {f"drazi_sky_serpent_{k}{s}.png{ext}" for k in ("albedo", "emissive", "normal", "orm") for s in ("", "_low") for ext in ("", ".import")}
        for entry in self.hp["chunks"]:
            expected |= {entry["obj"], entry["obj"].replace(".obj", ".mtl"), entry["mesh"]}
        expected |= {f"drazi_sky_serpent{part}.glb.import" for part in ("", "_chunk_wing_l", "_chunk_wing_r", "_chunk_pod")}  # the meshes with the drive's surface
        self.assertEqual({p.name for p in self.dir_a.iterdir()}, expected)
        self.assertEqual({p.name for p in self.out_a.files}, expected)

    def test_the_low_texture_set_is_a_mip_level_down_glow_map_included(self) -> None:
        mesh = self.manifest["mesh"]
        self.assertEqual(mesh["map_px"], {"albedo": 1024, "normal": 2048, "orm": 1024, "emissive": 1024})
        for surface in mesh["surfaces"]:
            for key, file in surface["detail"]["low"].items():
                self.assertEqual(read_png(self.dir_a / file).shape[0], mesh["map_px"][key] // 2, file)

    def test_the_default_build_is_inside_the_fighter_budget(self) -> None:
        budget = CLASS_BUDGETS["fighter"]
        self.assertEqual(self.manifest["budget"]["class"], "fighter")
        self.assertEqual(self.manifest["budget"]["over"], [])
        self.assertLess(self.manifest["mesh"]["triangles"], budget.triangles)

    def test_the_look_is_lilac_grey_with_a_rust_cone_and_lit_tips_and_ports(self) -> None:
        lit = np.array([(LILAC >> 16) & 255, (LILAC >> 8) & 255, LILAC & 255], dtype=float)  # sRGB, as the stills read it
        self.assertLess(float(np.ptp(lit)), 0.4 * float(lit.mean()), "a greyish hull")
        self.assertGreater(min(lit[0], lit[2]), lit[1], "lilac: red and blue over green")
        self.assertGreater(float(lit.mean()), 160.0, "light enough to read in the showcase (T96)")
        self.assertEqual(ss.STYLE.material("hull").albedo, capture_albedo(LILAC))
        self.assertNotEqual(ss.STYLE.name, DRAZI.name, "the fighter's own colours; the capitals keep the shared pack")
        rust = tuple(capture_albedo(RUST))
        self.assertGreater(rust[0], 2.0 * rust[1], "rust-red")
        self.assertLess(ss.STYLE.seam_depth, 1.0, "a hull after Q69 wears the subtle seams")
        marks = ss.markings_for(self.placed, self.offset)
        for name in ("pod", "pod_r", "pod_l", "body"):
            self.assertFalse(any(m.kind == "band" for m in marks[name]), f"{name} wears no rings")
            self.assertTrue(any(m.kind == "paint" and m.colour == rust for m in marks[name]), f"{name} has its rust-red point")
        self.assertTrue(any(m.kind == "windows" for m in marks["body_aft"]), "the tail bulb's lit ports")
        glow = ss.STYLE.material("gun_glow")
        self.assertEqual(glow.emissive, lin(TIP_GLOW_SRGB), "the pods' pale tips: their guns' bores glow")
        for name in ("pod", "pod_r", "pod_l"):
            self.assertFalse(any(m.kind == "windows" for m in marks[name]), f"{name}: one glow, the bore's floor")
            self.assertIn(glow.name, {m.name for m in next(p.part.mesh for p in self.placed if p.part.name == name).materials})
        self.assertEqual({m.colour for m in marks["body"] if m.kind == "paint"}, {rust}, "red alone on the nose: the only windows are the housing's")

    def test_the_gray_skin_is_barer_metal_than_the_red_caps(self) -> None:
        for surface in self.manifest["mesh"]["surfaces"]:
            self.assertEqual(surface["coat"], SERPENT_COAT, surface["name"])
        surface = self.manifest["mesh"]["surfaces"][0]
        paint, orm = (read_png(self.dir_a / surface[key])[..., :3].astype(float) / 255.0 for key in ("albedo", "orm"))
        satin = (orm[..., 2] > 0.4) & (orm[..., 2] < 0.68)
        red = satin & (paint[..., 0] > 1.6 * paint[..., 2])
        gray = satin & (np.ptp(paint, axis=-1) < 0.15 * paint.max(axis=-1))
        self.assertGreater(min(int(red.sum()), int(gray.sum())), 1000)
        self.assertAlmostEqual(float(np.median(orm[..., 2][gray]) - np.median(orm[..., 2][red])), 0.16, delta=0.02)
        self.assertGreater(float(np.median(orm[..., 1][red]) - np.median(orm[..., 1][gray])), 0.05, "the skin's highlight is the tighter one")

    def test_the_red_front_stops_at_the_windows(self) -> None:
        panes = ss.shells.shells("glass")[0][0]
        (mark, _finish), front = ss.markings_for(self.placed, self.offset)["dorsal"], panes[panes[:, :, 2].max(axis=1) < ss.CONE_Z].mean(axis=1)
        self.assertGreater(len(front), 0)
        up = np.tile((0.0, 1.0, 0.0), (len(front), 1))
        self.assertEqual(float(mark.params["cover"](front - self.offset, up).max()), 0.0, "no paint on the glass")
        self.assertGreater(float(mark.params["cover"](front - self.offset + (0.0, 0.05, 0.0), up).max()), 0.9, "but round it")

    def test_invalid_options_are_refused(self) -> None:
        with self.assertRaisesRegex(ValueError, "spacing"):
            ss.build(BuildContext(self.dir_a / "bad", seed=42, options={**SMALL, "spacing": 0.0}))

    # --- the shape -------------------------------------------------------------------------------------------
    def test_dimensions_are_the_references(self) -> None:
        d = self.manifest["dimensions_m"]
        self.assertAlmostEqual(d["length"], ss.REFERENCE_LENGTH_M, delta=0.06)
        self.assertAlmostEqual(d["span"], 13.14, delta=0.05)
        self.assertAlmostEqual(d["height"], 4.69, delta=0.05)

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_the_silhouettes_score_ninety_percent_against_the_model(self) -> None:
        import sys

        sys.path.insert(0, str(REPO))
        from tools.refview import compare, refview

        raw, _ = refview.read_stl(REFERENCE_STL)
        model, _ = refview.to_ship_frame(raw, refview.file_rotation(*ss.REFERENCE_MAPPING), ss.REFERENCE_LENGTH_M)
        hull = Mesh.concatenate(p.part.mesh for p in self.placed if p.hull)
        result = compare.compare_shapes(model, hull.vertices[hull.faces] + self.offset, float(np.ptp(model[..., 2])))
        self.assertEqual(compare.judge({n: v.iou for n, v in result.views.items()}, result.ratios), [])

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_every_part_s_sections_score_ninety_percent_against_the_model(self) -> None:
        # T93: the silhouettes cannot see a part's shape inside the outline, so each part is cut through as the capitals are.
        import sys

        sys.path.insert(0, str(REPO))
        from tools.refview import refview
        from tools.refview.sections import PASS_IOU, SectionPlane, section_score

        raw, _ = refview.read_stl(REFERENCE_STL)
        model, _ = refview.to_ship_frame(raw, refview.file_rotation(*ss.REFERENCE_MAPPING), ss.REFERENCE_LENGTH_M)
        hull = Mesh.concatenate(p.part.mesh for p in self.placed if p.hull)
        build = hull.vertices[hull.faces] + self.offset
        failures = []
        for part, axis, value, window in ss.SECTION_PLANES:
            score = section_score(model, build, SectionPlane(part, axis, value, window), ss.SECTION_PIXEL_M)
            if score.iou < PASS_IOU:
                failures.append(f"{part} at {'xyz'[axis]} {value:.2f}: {score.iou:.3f}")
        self.assertEqual(failures, [])

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_every_piece_of_the_model_is_filled(self) -> None:
        """Each of the model's shells cut through its middle; where its own skin leaks, the rows that close count."""
        import sys

        sys.path.insert(0, str(REPO))
        from tools.refview import refview
        from tools.refview.piece_fill import piece_fill
        from tools.refview.sections import PASS_IOU, section_mask

        raw, _ = refview.read_stl(REFERENCE_STL)
        model, _ = refview.to_ship_frame(raw, refview.file_rotation(*ss.REFERENCE_MAPPING), ss.REFERENCE_LENGTH_M)
        hull = Mesh.concatenate(p.part.mesh for p in self.placed if p.hull)
        build = hull.vertices[hull.faces] + self.offset
        no_bar = build[np.array(["canopy_bar" not in m.name for m in hull.materials])[hull.face_material]]
        scores = piece_fill(model, build)
        self.assertEqual(len(scores), PIECES)
        low = {}
        for score in (s for s in scores if not s.passed):
            size = score.plane.name.partition("), ")[2]
            theirs, ours, leaks = score.reference, score.model, np.zeros(len(score.model), dtype=bool)
            if size == OPEN_BAR:
                ours = section_mask(no_bar, score.plane, (score.plane.window[1] - score.plane.window[0]) / PIECE_PIXELS)
            elif size in LEAKING:
                leaks = (theirs & ~ours).mean(axis=1) > LEAK_SHARE
                self.assertLessEqual(int(leaks.sum()), LEAKING[size], score.plane.name)
            filled = float((theirs & ours)[~leaks].sum()) / float((theirs | ours)[~leaks].sum())
            if filled < PASS_IOU:
                low[score.plane.name] = round(filled, 3)
        self.assertEqual(low, {})

    def test_three_pods_one_under_the_tail_two_on_the_gull_wings(self) -> None:
        pods = {n: self.authored(next(p.part.anchor("muzzle").position for p in self.placed if p.part.name == n)) for n in ("pod", "pod_r", "pod_l")}
        self.assertLess(pods["pod"][1], -1.5)
        self.assertGreater(pods["pod_r"][1], 1.5, "the gull wings carry their pods up")
        self.assertAlmostEqual(pods["pod_r"][0], -pods["pod_l"][0], places=6)
        self.assertGreater(pods["pod"][2], pods["pod_r"][2] + 5.0, "the ventral pod sits aft, under the tail bulb")

    def test_the_cone_is_the_bow(self) -> None:
        # Q112: the stills fly it cone first, so the narrow end of the fuselage leads and the guns are at the pods' pointed fronts.
        body = ss.BODY
        self.assertLess(body[1].half_w, body[-2].half_w, "the cone narrows faster than the tail bulb")
        self.assertEqual(ss.REFERENCE_MAPPING, ("-x", "+z", "+y"))
        for m in self.hp["muzzles"]:
            pod = next(p for p in self.placed if p.part.name == {"left": "pod_l", "bottom": "pod", "right": "pod_r"}[m["name"]])
            self.assertAlmostEqual(self.authored(m["position"])[2], float(pod.part.mesh.vertices[:, 2].min()) + self.offset[2], delta=0.01)

    def test_each_pod_s_gun_is_bored_its_muzzle_at_the_mouth(self) -> None:
        # The maintainer, 2026-11-30: gun muzzles get a modelled bore, the hardpoint at its mouth.
        inner = {ss.STYLE.material("bore").name, ss.STYLE.material("gun_glow").name}
        for m in self.hp["muzzles"]:
            mesh = next(p.part.mesh for p in self.placed if p.part.name == {"left": "pod_l", "bottom": "pod", "right": "pod_r"}[m["name"]])
            kinds = [k for k, mat in enumerate(mesh.materials) if mat.name in inner]
            self.assertEqual(len(kinds), 2, "a dark barrel and its glowing floor")
            local = mesh.vertices[mesh.faces[np.isin(mesh.face_material, kinds)].reshape(-1)] - np.array(m["position"])
            self.assertAlmostEqual(float(local[:, 2].min()), 0.0, delta=0.01, msg="the muzzle at the bore's mouth")
            self.assertAlmostEqual(float(local[:, 2].max()), ss.GUN_BORE_DEPTH_M, delta=0.01, msg="its depth behind the muzzle")
            self.assertAlmostEqual(float(np.hypot(local[:, 0], local[:, 1]).max()), ss.GUN_BORE_R, delta=0.005, msg="the muzzle on its axis")

    # --- frames, symmetry, chunks --------------------------------------------------------------------------
    def test_the_samples_are_centred_and_the_aabb_is_the_hulls(self) -> None:
        skin = np.concatenate([p.samples.positions for p in self.skin if p.samples is not None])
        np.testing.assert_allclose(skin.mean(axis=0), [0.0, 0.0, 0.0], atol=1e-6)
        # The drawn hull's own middle lies a little off the measured skin's, which the frame and the mass come from.
        np.testing.assert_allclose(self.samples.mean(axis=0), [0.0, 0.0, 0.0], atol=0.15)
        np.testing.assert_allclose(self.obj.vertices.min(axis=0), self.manifest["aabb_min"], atol=2e-4)
        np.testing.assert_allclose(self.obj.vertices.max(axis=0), self.manifest["aabb_max"], atol=2e-4)

    def test_sample_positions_are_exactly_mirror_symmetric_in_x(self) -> None:
        key = lambda a: a[np.lexsort((a[:, 2], a[:, 1], a[:, 0]))]  # noqa: E731
        np.testing.assert_allclose(key(self.samples), key(self.samples * np.array([-1.0, 1.0, 1.0])), atol=1e-6)

    def test_the_chunks_are_the_hull_two_wings_and_the_ventral_pod(self) -> None:
        self.assertEqual([c["name"] for c in self.hp["chunks"]], list(ss.CHUNK_ORDER))
        for entry in self.hp["chunks"]:
            members = [p for p in self.placed if ss.chunk_of(p.part.name) == entry["name"]]
            points = np.concatenate([p.samples.positions for p in members if p.samples is not None])
            np.testing.assert_allclose(entry["offset"], points.mean(axis=0), atol=2e-5)
        self.assertEqual({ss.chunk_of(n) for n in ("wing_r", "fin_r", "pod_r")}, {"wing_r"})
        self.assertEqual({ss.chunk_of(n) for n in ("pod", "pylon")}, {"pod"})
        self.assertEqual({ss.chunk_of(n) for n in ("body", "antennae")}, {"hull"})

    # --- hardpoints ------------------------------------------------------------------------------------------
    def test_two_engines_in_the_wing_pods_with_weaker_retros_forward_on_the_thrust_line(self) -> None:
        pods = self.hp["pods"]
        self.assertEqual([(p["name"], p["side"]) for p in pods], [("l", "left"), ("r", "right")])
        for pod in pods:
            np.testing.assert_allclose(pod["main"]["exhaust"], [0.0, 0.0, 1.0], atol=1e-6)
            np.testing.assert_allclose(pod["retro"]["exhaust"], [0.0, 0.0, -1.0], atol=1e-6)
            self.assertGreater(pod["main"]["position"][2], pod["retro"]["position"][2] + 9.0)
        mains = np.array([p["main"]["position"] for p in pods])
        self.assertAlmostEqual(float(mains[:, 1].mean()), self.hp["center_of_mass"][1], places=4, msg="no pitch from the mains")

    def test_a_gun_in_each_pod_taking_turns_and_the_loadout_holds(self) -> None:
        muzzles = {m["name"]: m for m in self.hp["muzzles"]}
        self.assertEqual(list(muzzles), list(ss.MUZZLE_ORDER))
        np.testing.assert_allclose(muzzles["left"]["position"], np.array(muzzles["right"]["position"]) * [-1.0, 1.0, 1.0], atol=1e-6)
        self.assertEqual(loadout.problems(self.hp, loadout.read(), ss.ASSET_ID), [])
        row = loadout.read()["weapons"]["sky_serpent_gun"]
        self.assertEqual((row["damage"], row["cycle_s"], row["barrels"]), (11, 0.3, 3), "T03's numbers, a gun a pod")

    def test_cosmetic_rcs_ports_carry_pilot_terms_and_cover_every_turn(self) -> None:
        rcs = self.hp["rcs"]
        self.assertEqual(len({r["name"] for r in rcs}), 12)
        tags = set()
        for r in rcs:
            self.assertTrue(r["tags"] and set(r["tags"]) <= PILOT_TERMS, r)
            tags |= set(r["tags"])
        self.assertEqual(tags, PILOT_TERMS)

    def test_the_eye_is_behind_the_windows_and_the_lights_on_the_fins(self) -> None:
        eye = self.authored(self.hp["cockpit_camera"]["position"])
        glass = shells.shells("glass")[0][0].reshape(-1, 3)
        self.assertTrue(glass[:, 2].min() < eye[2] < glass[:, 2].max(), "between the front pane and the side ones' aft ends")
        self.assertTrue(glass[:, 1].min() < eye[1] < glass[:, 1].max(), "level with them")
        lights = self.hp["nav_lights"]
        self.assertLess(lights["port"][0], -6.5)
        self.assertGreater(lights["starboard"][0], 6.5)
        self.assertGreater(lights["top_lamp"][1], lights["top"][1])

    def test_the_cabin_is_built_with_its_screens_and_its_light(self) -> None:
        assert_built_cabin(self, self.dir_a, self.hp)

    def test_the_mesh_is_lean_and_draws_the_measured_shells(self) -> None:
        # The lofts thinned to what their neighbors cannot stand in for; the light shells (body, housing, strakes, fittings) by their own faces.
        self.assertLessEqual(self.manifest["mesh"]["triangles"], 22_500)
        lean = {p.part.name: p.part.mesh.face_count for p in self.placed if p.hull}
        full = {p.part.name: p.part.mesh.face_count for p in self.skin}
        self.assertLess(sum(lean.values()), 0.65 * sum(full.values()))
        names = {m.name for p in self.placed if p.part.name == "dorsal" for m in p.part.mesh.materials}
        self.assertEqual(names, {"ss_hull_panel_canopy", "dz_canopy", "ss_canopy_bar"}, "the housing has its windows, and leaves the cockpit view")

    def test_no_hull_stands_in_the_cabin(self) -> None:
        for p in self.placed:
            if p.hull:
                drawn = np.array(["canopy" not in m.name for m in p.part.mesh.materials])[p.part.mesh.face_material]
                self.assertFalse((drawn & ss.cockpit.reaching_in(p.part.mesh, self.hp["cockpit_camera"]["position"])).any(), p.part.name)

    def test_mass_and_inertia_come_from_the_hull(self) -> None:
        # The measured skin's (T94): thinning the mesh leaves the physics as it was.
        area = ss.visible_area(self.skin, SMALL["spacing"])
        self.assertAlmostEqual(self.hp["mass_kg"], area * kit.AREAL_DENSITY_KG_M2, delta=kit.MASS_ROUND_KG)
        ix, iy, iz = self.hp["inertia_estimate_kg_m2"]
        self.assertGreater(iy, ix, "the wing pods swing wide in yaw")

    def test_collision_primitives_cover_the_surface_and_leave_the_gaps_free(self) -> None:
        shapes = self.hp["collision"]
        names = [c["name"] for c in shapes]
        self.assertEqual(len(names), len(set(names)))
        inside = np.zeros(len(self.samples), dtype=bool)
        for c in shapes:
            inside |= inside_primitive(self.samples, c, inflate=0.15)
        self.assertGreaterEqual(float(inside.mean()), 0.97, "at least 97 % of the surface samples")
        offset = np.asarray(self.offset)

        def hit(authored) -> bool:
            point = np.array([authored]) - offset
            return any(inside_primitive(point, c, 0.0).any() for c in shapes)

        self.assertTrue(hit((0.0, 0.6, 9.1)), "the fuselage")
        self.assertTrue(hit((4.514, 1.775, 8.1)), "a wing pod")
        self.assertTrue(hit((0.0, -1.775, 14.1)), "the ventral pod")
        self.assertFalse(hit((4.5, 1.8, 0.3)), "ahead of a wing pod")
        self.assertFalse(hit((3.0, -1.5, 11.1)), "below a wing, beside the ventral pod")

    def test_lean_rings_keep_the_bends_and_drop_what_their_neighbours_predict(self) -> None:
        corners = np.array([(1.0, 1.0), (-1.0, 1.0), (-1.0, -1.0), (1.0, -1.0)])
        square = np.concatenate([[c, 0.5 * (c + d)] for c, d in zip(corners, np.roll(corners, -1, axis=0), strict=True)])
        widths = [1.0] * 6 + [1.0 + 0.2 * k for k in range(1, 5)]  # straight, then flaring
        rings = [np.column_stack([w * square, np.full(len(square), float(z))]) for z, w in enumerate(widths)]
        thin = lean(rings, 2)
        self.assertEqual([float(r[0, 2]) for r in thin], [0.0, 5.0, 9.0])
        self.assertEqual(len(thin[0]), 4, "a flat side needs only its corners")
        bumped = [r.copy() for r in rings]
        bumped[3][1, 1] += 0.05  # a bump on the top, kept while it shows, dropped where another shell buries it
        shown, buried = lean(bumped, 2), lean(bumped, 2, hidden=lambda q: q[:, 1] > 0.9)
        self.assertEqual(([float(r[0, 2]) for r in shown], len(shown[0])), ([0.0, 2.0, 3.0, 4.0, 5.0, 9.0], 5))
        self.assertEqual(([float(r[0, 2]) for r in buried], len(buried[0])), ([0.0, 5.0, 9.0], 4))

    # --- determinism -----------------------------------------------------------------------------------------
    def test_same_seed_gives_byte_identical_output(self) -> None:
        for path in sorted(self.dir_a.iterdir()):
            self.assertEqual(sha256(path), sha256(self.dir_b / path.name), path.name)


if __name__ == "__main__":
    unittest.main()
