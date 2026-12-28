"""``narn_frazi``: files, the class budget with the half-size low set and the far mesh, the look, the shape against its source model
(outlines and sections), frames and symmetry, chunks and joints, the hardpoints contract (two engines, two guns, the loadout), the cockpit
and the light baked on it, collision coverage, mass and inertia from the hull, determinism."""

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
from tools.procgen.assets import narn_frazi as fz
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import CLASS_BUDGETS
from tools.procgen.core.coplanar import flicker_hits
from tools.procgen.core.color import capture_albedo
from tools.procgen.core.context import AssetOutputs, BuildContext
from tools.procgen.core.geometry import Mesh
from tools.procgen.core.image import read_png
from tools.procgen.core.obj import read_obj
from tools.procgen.core.stl_clean import welded
from tools.procgen.core.textures import Marking
from tools.procgen.parts import cabin_light
from tools.procgen.parts import narn_frazi_cockpit as cockpit
from tools.procgen.parts import narn_frazi_hull as hull
from tools.procgen.parts import narn_frazi_source as source
from tools.procgen.styles.narn import NARN
from tools.procgen.styles.narn_frazi import CHEVRON, LINE, PALE, STREAK
from tools.procgen.tests.cabin_view import first_hit
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds
from tools.refview import compare, sections

STYLE_KEYS = ("streaks", "grime", "hatch_fraction")
SMALL = {"atlas_px": 1024, "spacing": 0.16}  # a quick build: the design is the same, the maps are small
PILOT_TERMS = {
    "sway_left", "sway_right", "heave_up", "heave_down", "pitch_up", "pitch_down",
    "yaw_left", "yaw_right", "roll_left", "roll_right",
}  # fmt: skip


# Sections through every part, (name, axis, place, window), meters in the authored frame.
SECTIONS = (
    ("prongs", 2, 2.0, (-4.0, 4.0, -1.0, 1.2)), ("barrels", 2, 3.0, (-2.6, 2.6, -0.6, 1.2)),
    ("housings and cockpit", 2, 5.5, (-4.3, 4.3, -1.2, 1.8)), ("canopy", 2, 6.3, (-1.3, 1.3, -1.2, 1.8)),
    ("body and tanks", 2, 9.0, (-5.3, 5.3, -1.2, 1.8)), ("wing corners", 2, 11.5, (-5.7, 5.7, -1.2, 1.8)),
    ("engines and spine", 2, 14.3, (-5.0, 5.0, -0.6, 1.6)), ("fins", 2, 18.5, (-3.6, 3.6, -2.4, 2.4)),
    ("middle line", 0, 0.02, (3.0, 17.0, -1.2, 1.8)), ("gun line", 0, 1.87, (0.0, 16.0, -1.2, 1.8)),
    ("wing", 0, 3.5, (2.0, 19.0, -0.6, 1.4)), ("waterline", 1, 0.35, (-5.7, 5.7, -0.2, 22.2)),
)  # fmt: skip


def without_backs(tris: np.ndarray) -> np.ndarray:
    """The faces less the turned-over copies set just behind a face that shows from both sides: a section would fill between the two."""
    _, faces = welded(tris)
    _, first = np.unique(np.sort(faces, 1), axis=0, return_index=True)
    tris = tris[np.sort(first)]
    middle, normal = tris.mean(axis=1), np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    area = np.linalg.norm(normal, axis=1)
    normal /= np.maximum(area, 1e-12)[:, None]
    drop = np.zeros(len(tris), dtype=bool)
    order = np.argsort(middle[:, 2], kind="stable")
    ahead = np.searchsorted(middle[order, 2], middle[order, 2] + 0.006, side="right")
    for k, i in enumerate(order):
        near = order[k + 1 : ahead[k]]
        twin = (np.abs(middle[near] - middle[i]) < 0.006).all(axis=1) & (normal[near] @ normal[i] < -0.99)
        twin &= np.abs(area[near] - area[i]) < 0.02 * np.maximum(area[near], area[i]) + 1e-5
        for j in near[twin]:  # the front comes first in its part
            if not drop[min(i, j)]:
                drop[max(i, j)] = True
    return tris[~drop]


def built(out_dir: Path) -> AssetOutputs:
    return fz.build(BuildContext(out_dir, seed=42, options=SMALL))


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


@unittest.skipIf(source.missing(), source.missing())
class FraziTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        root = Path(cls._tmp.name)
        cls.dir_a, cls.dir_b = root / "a", root / "b"
        with ProcessPoolExecutor(2, mp_context=multiprocessing.get_context("spawn")) as pool:  # two runs that share nothing
            cls.out_a, _ = pool.map(built, (cls.dir_a, cls.dir_b))
        cls.manifest = manifest_io.read_manifest(cls.dir_a)
        cls.placed, cls.offset = fz.centre(fz.build_parts(fz.STYLE, BuildContext(cls.dir_a, seed=42), SMALL["spacing"]))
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
        expected |= {"cockpit_interior.obj", "cockpit_interior.mtl", "narn_frazi_far.glb"}
        expected |= {f"narn_frazi_far_{k}.png{ext}" for k in ("albedo", "emissive", "normal", "orm") for ext in ("", ".import")}
        expected |= {f"narn_frazi_{k}{s}.png{ext}" for k in ("albedo", "emissive", "normal", "orm") for s in ("", "_low") for ext in ("", ".import")}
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

    def test_the_look_is_a_green_frame_round_a_pale_panel_with_orange_chevrons_on_the_narn_pack(self) -> None:
        style = fz.STYLE
        hull = np.array(style.material("hull").albedo)
        self.assertGreater(hull[1], 1.5 * max(hull[0], hull[2]), "the frame is green")
        for key in STYLE_KEYS:
            self.assertEqual(getattr(style, key), getattr(NARN, key), f"the Narn pack's {key}")
        self.assertLess(style.seam_depth, 1.0, "a hull after Q69 wears the subtle seams")
        pale, line, chevron, streak = (np.array(capture_albedo(c)) for c in (PALE, LINE, CHEVRON, STREAK))
        self.assertLess(float(np.ptp(pale)) / float(pale.mean()), 0.1, "a neutral pale grey")
        self.assertGreater(float(pale.mean()), 2.0 * float(hull.mean()), "the panel is the bright part")
        self.assertLess(float(line.max()), 0.5 * float(hull.max()), "the line is darker than the frame")
        self.assertGreater(chevron[0], 3.0 * chevron[2], "orange")
        self.assertGreater(chevron[1], 0.2 * chevron[0], "orange, not red")
        marks = fz.markings_for(self.placed, self.offset)
        offset = np.asarray(self.offset)
        kinds: dict[str, list[Marking]] = {part: [m for m in found if m.kind == "paint"] for part, found in marks.items()}
        across, out = np.array([[0.0, 1.0, 0.0]]), np.array([[1.0, 0.0, 0.0]])

        def cover(part: str, colour: np.ndarray, at: tuple[float, float, float], normal: np.ndarray) -> float:
            (mark,) = [m for m in kinds[part] if m.colour == tuple(colour)]
            return float(mark.params["cover"](np.array([at]) - offset, normal)[0])

        self.assertEqual(cover("wing_r", pale, (2.6, 0.9, 10.5), across), 1.0, "the panel inboard")
        self.assertEqual(cover("wing_r", pale, (5.4, 0.4, 11.5), across), 0.0, "the frame at the outline")
        self.assertEqual(cover("wing_r", chevron, (4.0, 0.6, 10.45), across), 1.0, "the chevron's point")
        self.assertEqual(cover("wing_r", chevron, (3.0, 0.9, 10.45), across), 0.0, "inside the chevron's V")
        mark = (2.3, 1.06, 18.2)
        self.assertEqual(cover("fin_r", chevron, mark, out), 1.0, "the mark on the fin's outer face")
        self.assertEqual(cover("fin_r", chevron, mark, -out), 0.0, "none on its inner face")
        self.assertEqual(cover("fin_l", chevron, (-mark[0], *mark[1:]), -out), 1.0, "and on the port fin's")
        self.assertEqual([m.colour for m in kinds["body"]].index(tuple(streak)), 2, "the streaks lie on the pale paint, under the chevron")
        for side, sign in (("l", -1.0), ("r", 1.0)):
            self.assertTrue(any(m.kind == "soot" for m in marks[f"engine_{side}"]), side)
            floods = [m for m in marks[f"fin_{side}"] if m.kind == "flood"]
            self.assertTrue(floods, f"the red light on fin {side}")
            for m in floods:
                self.assertGreater(m.colour[0], 5.0 * m.colour[1], "red")
                self.assertLess(abs(m.params["centre"][0]), 2.0, "the lamp sits inboard of the fin")
                self.assertGreater(m.params["direction"][0] * sign, 0.9, "and shines out at its inner face")

    def test_invalid_options_are_refused(self) -> None:
        with self.assertRaisesRegex(ValueError, "spacing"):
            fz.build(BuildContext(self.dir_a / "bad", seed=42, options={**SMALL, "spacing": 0.0}))

    # --- the shape -------------------------------------------------------------------------------------------
    def test_dimensions_are_the_references(self) -> None:
        d = self.manifest["dimensions_m"]
        self.assertAlmostEqual(d["length"], fz.REFERENCE_LENGTH_M, delta=0.02)
        self.assertAlmostEqual(d["span"], 11.02, delta=0.05)
        self.assertAlmostEqual(d["height"], 4.58, delta=0.05)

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
        self.assertAlmostEqual(joints["wing_r"][0], source.WING_ROOT_X, places=4)
        self.assertAlmostEqual(joints["wing_l"][0], -source.WING_ROOT_X, places=4)
        self.assertEqual(joints["hull"][0], 0.0)
        engine_front = hull.ENGINE_FRONT_Z - self.offset[2]
        self.assertAlmostEqual(joints["engine_r"][2], engine_front, places=4)
        self.assertEqual({fz.chunk_of(n) for n in ("wing_r", "fin_r", "engine_r", "gun_r", "tank_l", "cockpit")},
                         {"wing_r", "engine_r", "hull"})

    # --- hardpoints ------------------------------------------------------------------------------------------
    def test_two_engines_each_with_a_main_aft_and_a_retro_forward_under_the_guns(self) -> None:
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
        self.assertAlmostEqual(muzzles[1]["position"][2], self.manifest["aabb_min"][2] + source.MUZZLE[2], delta=0.01, msg="at the barrels' tips")
        self.assertEqual(loadout.problems(self.hp, loadout.read(), fz.ASSET_ID), [])
        row = loadout.read()["weapons"]["frazi_gun"]
        self.assertEqual((row["damage"], row["cycle_s"], row["barrels"]), (10, 0.3, 2),
                         "T03's cycle and twin barrels, damage trimmed to 10 (Q102)")

    def test_each_gun_has_a_bore_with_a_faintly_glowing_floor_behind_its_muzzle(self) -> None:
        glow = fz.STYLE.material("gun_glow")
        self.assertGreater(glow.emissive_strength, 0.0)
        for m, side in zip(self.hp["muzzles"], ("l", "r"), strict=True):
            mesh = next(p.part.mesh for p in self.placed if p.part.name == f"gun_{side}")
            (kind,) = [k for k, mat in enumerate(mesh.materials) if mat.name == glow.name]
            floor = mesh.vertices[mesh.faces[mesh.face_material == kind].reshape(-1)] - np.array(m["position"])
            np.testing.assert_allclose(floor[:, 2], source.BORE_DEPTH_M, atol=0.01, err_msg="its depth behind the muzzle")
            self.assertLess(float(np.hypot(floor[:, 0], floor[:, 1]).max()), source.BORE_RADIUS_M, "the muzzle on its axis")
            self.assertAlmostEqual(float(mesh.vertices[:, 2].min()), m["position"][2], delta=0.01, msg="the muzzle at the barrel's tip")

    def test_cosmetic_rcs_ports_carry_pilot_terms_and_cover_every_turn(self) -> None:
        rcs = self.hp["rcs"]
        self.assertEqual(len(rcs), 6)
        self.assertEqual(len({r["name"] for r in rcs}), 6)
        tags = set()
        for r in rcs:
            self.assertIn(r["pod"], ("l", "r"))
            self.assertTrue(r["tags"] and set(r["tags"]) <= PILOT_TERMS, r)
            tags |= set(r["tags"])
        self.assertEqual(tags, PILOT_TERMS)

    def test_the_eye_is_in_the_cockpit_and_the_lights_on_the_wing_tips(self) -> None:
        eye = np.array(self.hp["cockpit_camera"]["position"])
        np.testing.assert_allclose(eye + self.offset, hull.EYE, atol=1e-4)
        glass = next(p.part.mesh for p in self.placed if p.part.name == "cockpit")
        lo, hi = glass.bounds()
        self.assertTrue((lo < eye).all() and (eye < hi).all(), "inside the cockpit's shell")
        lights, half = self.hp["nav_lights"], 0.5 * self.manifest["dimensions_m"]["span"]
        self.assertLess(lights["port"][0], -half)
        self.assertGreater(lights["starboard"][0], half)
        self.assertGreater(lights["top_lamp"][1], lights["top"][1])

    def test_the_side_jets_sit_on_the_wings_edge_and_blow_clear_of_the_ship(self) -> None:
        tris = np.concatenate([p.part.mesh.vertices[p.part.mesh.faces] for p in self.placed if p.hull])
        for r in self.hp["rcs"]:
            if r["name"].endswith("_side"):
                at, out = np.array(r["position"]), np.array(r["exhaust"])
                near = float(np.linalg.norm(self.samples - at, axis=1).min())
                self.assertLess(near, 0.25, "on the hull")
                ahead = (tris.mean(axis=1) - at) @ out > 0.3
                beside = np.abs(tris.mean(axis=1) - at)[:, 1:].max(axis=1) < 0.3
                self.assertFalse((ahead & beside).any(), "nothing in its way")

    # --- the cockpit -----------------------------------------------------------------------------------------
    def test_space_shows_between_the_edges_and_the_lattice_of_the_bars(self) -> None:
        mesh = cockpit.interior(hull.EYE, fz.STYLE).translated(-np.array(hull.EYE))
        names = [mesh.materials[k].name.rpartition("_")[2] for k in mesh.face_material]
        inner, outer = np.array(cockpit.BAR_INNER), np.array(cockpit.BAR_OUTER)
        rays = []
        for along in np.linspace(0.35, 1.35, 41):  # down the bar as far as the dash
            k, t = int(along), along % 1.0
            for across in np.linspace(-0.08, 1.08, 47):
                a, b = ((1.0 - t) * edge[k] + t * edge[k + 1] for edge in (inner, outer))
                rays.append((1.0 - across) * a + across * b)
        for side in (1.0, -1.0):
            ways = np.array(rays) * [side, 1.0, 1.0]
            far, which = first_hit(mesh.vertices[mesh.faces], ways / np.linalg.norm(ways, axis=1, keepdims=True))
            met = {names[k] for k in which[np.isfinite(far)]}
            self.assertGreater(float(np.isinf(far).mean()), 0.35, "clear between them")
            self.assertLessEqual({"lattice", "edge"}, met, "and both are still there")

    def test_the_cockpit_wears_its_light_and_shows_the_screens(self) -> None:
        self.assertEqual(set(self.hp["screens"]), {"octagon", "left", "right"})
        rows = [line.split() for line in (self.dir_a / "cockpit_interior.obj").read_text(encoding="utf-8").splitlines() if line.startswith("v ")]
        self.assertEqual({len(r) for r in rows}, {7}, "every vertex has its share of light")
        light = np.array([[float(v) for v in r[4:]] for r in rows])
        self.assertGreaterEqual(float(light.min()), 0.0)
        self.assertLessEqual(float(light.max()), 1.0)
        self.assertLess(float(np.percentile(light, 5)), 0.3, "dark recesses")
        self.assertGreater(float(np.percentile(light, 95)), 0.8, "lit lamps")
        eye = np.array(self.hp["cockpit_camera"]["position"])
        points = np.array([[float(v) for v in r[1:4]] for r in rows]) - eye
        self.assertGreater(float(np.linalg.norm(points, axis=1).min()), 0.12, "nothing in the pilot's face")
        materials = {m.name for p in self.placed if p.part.name == "cockpit_interior" for m in p.part.mesh.materials}
        shaded = {name for name in materials if not name.startswith("ef_cockpit_ind_")}  # all but the state lamps the game lights
        self.assertTrue(all(name.startswith("fz_cockpit_") for name in shaded), "the prefix the game draws with its baked light")
        self.assertTrue(set(cockpit.GLOWING) <= {name.rpartition("_")[2] for name in materials})

    def test_a_corner_is_darker_than_an_open_floor(self) -> None:
        floor = np.array([[[-1.0, 0.0, -1.0], [-1.0, 0.0, 1.0], [1.0, 0.0, 1.0]], [[-1.0, 0.0, -1.0], [1.0, 0.0, 1.0], [1.0, 0.0, -1.0]]])
        wall = floor[:, :, [1, 0, 2]]  # upright, in the plane x = 0
        up = np.array([[0.0, 1.0, 0.0]] * 2)
        share = cabin_light.open_share(np.array([[0.01, 0.0, 0.0], [0.5, 0.0, 0.0]]), up, np.concatenate([floor, wall]))
        self.assertEqual(share[1], 1.0)
        self.assertLess(share[0], 0.75)

    def test_mass_and_inertia_come_from_the_hull(self) -> None:
        self.assertEqual(self.hp["mass_kg"], 44000.0)
        self.assertAlmostEqual(self.hp["mass_kg"], fz.SHOWING_SKIN_M2 * kit.AREAL_DENSITY_KG_M2, delta=kit.MASS_ROUND_KG)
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

        self.assertTrue(hit((4.6, 0.3, 11.5)), "the wing's corner")
        self.assertTrue(hit((-2.9, 0.3, 2.0)), "a forward prong")
        self.assertTrue(hit((0.0, 0.8, 9.5)), "the body")
        self.assertTrue(hit((0.0, 0.5, 6.0)), "the cockpit")
        self.assertFalse(hit((4.4, 0.3, 3.0)), "ahead of the wing's leading edge")
        self.assertFalse(hit((0.0, 0.3, 2.5)), "the notch between the barrels")
        self.assertFalse(hit((0.0, 0.3, 18.5)), "between the fins")
        self.assertFalse(hit((5.0, 0.3, 17.0)), "behind the wing's trailing edge")

    # --- determinism -----------------------------------------------------------------------------------------
    def test_same_seed_gives_byte_identical_output(self) -> None:
        for path in sorted(self.dir_a.iterdir()):
            self.assertEqual(sha256(path), sha256(self.dir_b / path.name), path.name)


if __name__ == "__main__":
    unittest.main()
