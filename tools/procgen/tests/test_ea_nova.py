"""``ea_nova`` (1 455 m): the Nova-class destroyer on the capital framework, drawn with its source model's own faces (under Git LFS;
docs/assets-capital/ships/ea_nova.md). Files, size, sections, the eighteen gun places and their arcs, the two pairs that turn, the launch
bay in the model's own tube, the engines, marks and lamps, collision coverage, the class budget, the outline against the source model,
no flicker, bleed or loose part, and the paint: the Agamemnon pattern in the Nova's own greys."""

from __future__ import annotations

import hashlib
import json
import multiprocessing
import tempfile
import unittest
from concurrent.futures import Future, ProcessPoolExecutor
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS, BUILD_ALONE, NEEDS_SOURCE, PEAK_MB
from tools.procgen.assets import ea_nova as nova
from tools.procgen.core import capital as cap
from tools.procgen.core import collision as col
from tools.procgen.core import crossing
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core import shell_close
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Material, Mesh
from tools.procgen.core.sections import SKIRT_INSET_M
from tools.procgen.parts import capital as cp
from tools.procgen.parts import capital_fittings as fittings
from tools.procgen.parts import ea_nova_guns as guns
from tools.procgen.parts import ea_nova_hull as hull
from tools.procgen.parts import ea_nova_marks as marks
from tools.procgen.parts import ea_nova_source as source
from tools.procgen.styles.ea_nova import COAT, DEFAULT_LIGHTNESS, LIGHTNESS, ea_nova, greys
from tools.procgen.styles.ea_omega import SKIN as OMEGA_SKIN
from tools.procgen.styles.ea_omega import ea_omega
from tools.procgen.tests import bay_interiors, crossing_checks
from tools.procgen.tests.budget_table import read_budgets
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds, assert_walls_inside, glb_triangles
from tools.refview import compare, dip_sweep, hull_gates

TEST_OPTIONS = {"atlas_px": 2048, "detail_px": 128, "spacing": 4.0}  # the smallest atlas its 11 900 charts fit; coarser samples miss the boom's thin tip
SECTIONS = ("bow", "bridge", "fuel", "spine_fore", "hangar", "spine_mid", "spine_aft", "reactor", "engine_r", "engine_l")
LENGTH_M, HULL_SPAN_M, HULL_HEIGHT_M = 1455.0, 203.8, 432.1  # the source model's box
SPAN_M = 275.4  # over the flank wings' masts
STARFURIES, MOUTH_M, DEPTH_M = 24, (64.6, 29.5), 141.57
MIN_IOU = 0.99  # the model's own faces are drawn, so far above the fleet's 0.90
PAIRS = ("bow", "wing")  # the fixed ones, a side

_FRESH: list[Future[list[tuple[str, str]]]] = []


def soup(tris: np.ndarray) -> Mesh:
    """Triangles as a mesh the scans read."""
    return Mesh(tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), np.zeros(len(tris), dtype=int), (Material("gray", (0.5, 0.5, 0.5)),))


def turning_rigs() -> tuple:
    """The three models that turn on the hull."""
    return guns.swivel_rig(ea_nova().style), guns.swivel_rig(ea_nova().style, guns.INTERCEPTOR_RIG), guns.hangar_rig(ea_nova().style)


def mesh_digests(modules: list[cp.Module]) -> list[tuple[str, str]]:
    """Each module's name and a digest of its mesh's vertices and faces, their types and shapes included."""
    out = []
    for m in modules:
        h = hashlib.sha256()
        for a in (m.part.mesh.vertices, m.part.mesh.faces):
            h.update(f"{a.dtype}{a.shape}".encode())
            h.update(np.ascontiguousarray(a).tobytes())
        out.append((m.name, h.hexdigest()))
    return out


def fresh_digests() -> list[tuple[str, str]]:
    """The modules' digests as a process of its own builds them, with nothing cached."""
    return mesh_digests(cp.with_twins(nova.modules()))


def fresh() -> Future[list[tuple[str, str]]]:
    """The fresh build of the modules, started once in a worker process so it runs beside the hull's build."""
    if not _FRESH:
        pool = ProcessPoolExecutor(max_workers=1, mp_context=multiprocessing.get_context("spawn"))
        _FRESH.append(pool.submit(fresh_digests))
        pool.shutdown(wait=False)
    return _FRESH[0]


class NovaBuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        fresh()
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / nova.ASSET_ID
        cls.out = nova.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))
        cls.offset = np.array(cls.manifest["centroid_offset"])
        cls.weapons = {w["name"]: w for w in cls.hp["weapons"]}

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def authored(self, point: list[float]) -> np.ndarray:
        """A built point in the generator's frame (the boom's tip at z 0, the spine's axis on y 0)."""
        return np.array(point) + self.offset

    def test_built_and_covered(self) -> None:
        self.assertEqual(self.out.warnings, (), "the collision covers the hull")
        manifest_io.validate_manifest(self.manifest)
        cover = self.manifest["collision"]["coverage"]
        self.assertEqual((cover["covered"], cover["within_reach"]), (1.0, 1.0))
        self.assertTrue(all(len(p["shapes"]) <= 64 for p in self.manifest["collision"]["pieces"]), "the capital standard of 64 shapes a section")

    def test_size_and_frame(self) -> None:
        dims = self.manifest["dimensions_m"]
        self.assertAlmostEqual(dims["length"], LENGTH_M, delta=0.5)
        self.assertAlmostEqual(dims["height"], HULL_HEIGHT_M, delta=2.0)
        self.assertAlmostEqual(dims["span"], SPAN_M, delta=1.0)
        self.assertAlmostEqual(self.authored(self.manifest["aabb_min"])[2], 0.0, delta=0.5, msg="the bow points to -z")

    def test_its_middle_stays_where_the_game_has_it(self) -> None:
        """Its handling, its guns' places and its fighters' are all told from there."""
        np.testing.assert_allclose(self.offset, (0.0, *nova.ORIGIN), atol=1e-6)

    def test_the_sections_and_the_one_piece(self) -> None:
        self.assertEqual(tuple(s["name"] for s in self.manifest["sections"]), SECTIONS)
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.manifest["sections"]), 1.0, places=9)
        self.assertEqual([s["name"] for s in self.manifest["sections"] if s.get("blast_energy_j", 0.0) > 0.0], ["fuel", "reactor"])
        self.assertEqual(list(self.manifest["pieces"]), [cap.HULL_PIECE])
        self.assertNotIn("jump_point", self.hp, "a Nova uses the jump gates")

    def test_the_render_sections_join_without_a_step(self) -> None:
        listed = self.manifest["pieces"][cap.HULL_PIECE]["mesh"]["sections"]
        self.assertEqual([s["name"] for s in listed], list(nova.HULL_SLICES))
        self.assertEqual(hull_gates.section_joins(listed), [])
        assert_walls_inside(self, self.dir, nova.modules())

    def test_the_files_the_game_draws_do_not_flicker(self) -> None:
        mesh = self.manifest["pieces"][cap.HULL_PIECE]["mesh"]
        planes, near = [s["z1"] for s in mesh["sections"][:-1]], []
        for s in mesh["sections"]:
            tris = glb_triangles(self.dir / s["file"]) + np.array(s["origin"])
            # The skirts, hidden walls just inside the cut planes, overlap each other by design; they are the file's last triangles.
            hull_n = len(tris) - int(s["skirt_triangles"])
            self.assertLess(np.abs(np.abs(tris[hull_n:, :, 2, None] - planes).min(axis=2) - SKIRT_INSET_M).max(), 1e-3, s["name"])
            near.append((s["name"], soup(tris[:hull_n])))
            if s.get("interior_file"):
                near.append((f"{s['name']}_in", soup(glb_triangles(self.dir / s["interior_file"]) + np.array(s["origin"]))))
        far = [(lod["file"], soup(glb_triangles(self.dir / lod["file"]))) for lod in mesh["lods"]]
        self.assertTrue(far)
        self.assertEqual(hull_gates.cut_plane_flicker(near, planes), [])
        self.assertEqual(hull_gates.flicker_scan({"sections": near, "far": far}), {"sections": [], "far": []})

    def test_eighteen_pairs_of_guns_in_three_kinds(self) -> None:
        self.assertEqual(len(self.weapons), 18)
        self.assertTrue(all(w["barrels"] == 2 for w in self.weapons.values()))
        fixed = [w for w in self.weapons.values() if w["weapon"] == "ea_pulse_cannon_fixed"]
        self.assertEqual(sorted(w["name"] for w in fixed), sorted(f"pulse_{p}_{s}" for p in PAIRS for s in "lr"))
        for w in fixed:
            self.assertEqual((w["traverse_deg"], w["elevation_deg"], w["forward"]), (0.0, [0.0, 0.0], [0.0, 0.0, -1.0]), w["name"])
            self.assertNotIn("rig", w)
        self.assertEqual(sorted(n for n, w in self.weapons.items() if w["weapon"] == "ea_pulse_cannon_swivel"),
                         sorted([*(f"pulse_{end}_{e}_{s}" for end in ("aft", "fore") for e in ("low", "top") for s in "lr"), "pulse_hangar_l", "pulse_hangar_r"]))
        guards = [w for w in self.weapons.values() if w["kind"] == "interceptor"]
        self.assertEqual(sorted(w["name"] for w in guards), [f"interceptor_mid_{e}_{s}" for e in ("low", "top") for s in "lr"])
        for a in self.weapons:
            twin = a[:-1] + ("l" if a.endswith("r") else "r")
            np.testing.assert_allclose(self.authored(self.weapons[a]["position"]) * (-1.0, 1.0, 1.0), self.authored(self.weapons[twin]["position"]), atol=0.01)

    def test_the_fixed_pairs_cross_ahead_clear_of_its_own_hull(self) -> None:
        fixed = [f"pulse_{p}_{s}" for p in PAIRS for s in "lr"]
        crossing_checks.check(self, self.dir, self.manifest, self.hp, fixed, limited=[n for n in fixed if "bow" not in n])

    def test_no_turning_pair_reaches_a_crossing_line_at_any_pose(self) -> None:
        # The sweep sees no turning pair: whichever way one points, it must stay behind the muzzles the crossing shots leave.
        rigs = {r.asset_id: r for r in turning_rigs()}
        muzzles = [m for w in self.weapons.values() if w.get(crossing.OPT_IN) for m in crossing.muzzles(w)]
        hindmost = max(float(m[2]) for m in muzzles)
        for name, w in self.weapons.items():
            if "rig" in w:
                # Each node turns about its own origin, so nothing on it gets further from the pair's middle than this.
                reach = max(float(np.linalg.norm(m.vertices - np.asarray(node.origin), axis=1).max() + np.linalg.norm(node.origin)) for node in rigs[w["rig"]].nodes for _, m in node.meshes)
                self.assertGreater(reach, guns.TURN_Z, "the reach takes in the barrels")
                # The fore brackets' pairs come nearest: 45 m behind the wing blocks' muzzles.
                self.assertGreater(w["position"][2] - reach, hindmost + 40.0, name)

    def test_the_turning_pairs_say_their_arc_and_their_model(self) -> None:
        turning = {n: w for n, w in self.weapons.items() if "rig" in w}
        self.assertEqual(len(turning), 14)
        for name, w in turning.items():
            hinged, guard = "hangar" in name, "interceptor" in name
            self.assertEqual(w["rig"], guns.HANGAR_RIG if hinged else guns.INTERCEPTOR_RIG if guard else guns.SWIVEL_RIG)
            arc = w["arc"]
            self.assertEqual((arc["side"], arc["from_deg"], arc["to_deg"]), ("outboard", 0.0, 180.0), "the half circle away from the ship")
            self.assertEqual(arc["tilt_deg"], [0.0, 0.0] if hinged else [-10.0, 45.0] if guard else [-1.0, 45.0], "the hangar pairs stay level")
            self.assertEqual(w["elevation_deg"], arc["tilt_deg"], name)
            self.assertEqual("floor_deg" in arc, guard)
            self.assertEqual(arc["rest_deg"], 180.0 if "_aft_" in name else 0.0)
            self.assertEqual(w["forward"][2] > 0.0, "_aft_" in name, "the aft pairs rest astern")
            way_up = np.array(w["rig_up"])
            np.testing.assert_allclose(way_up, (0.0, 1.0, 0.0) if hinged else (0.0, np.sign(self.authored(w["position"])[1]), 0.0), atol=1e-6)
            if hinged or "_fore_" in name:  # no other pair stands within reach of these
                self.assertNotIn("neighbor", arc)
            else:
                self.assertEqual(self.weapons[arc["neighbor"]["name"]]["arc"]["neighbor"]["name"], name, "each names the pair beside it, on its own side")

    def test_every_mount_stands_on_its_own_seat_clear_of_the_marks(self) -> None:
        self.assertEqual(hull_gates.mounts_off_seats(self.hp), [])
        self.assertEqual(hull_gates.doubled_seats(self.hp), [])
        self.assertEqual(hull_gates.mounts_on_marks(self.hp), [])

    def test_the_launch_bay_is_the_models_own_tube(self) -> None:
        self.assertEqual(len(self.hp["bays"]), 1)
        bay = self.hp["bays"][0]
        self.assertEqual((bay["capacity"], bay["recovers"], bay["craft"]), (STARFURIES, True, hull.CRAFT))
        np.testing.assert_allclose(bay["mouth_m"], MOUTH_M, atol=0.01)
        self.assertAlmostEqual(bay["depth_m"], DEPTH_M, delta=0.01)
        np.testing.assert_allclose(bay["forward"], (0.0, 0.0, -1.0), atol=1e-6, err_msg="it launches over the bow")
        lift = self.authored(bay["elevator"])
        self.assertTrue(hull.HALL_Z[0] < lift[2] < hull.HALL_Z[1] and abs(lift[1] - hull.DECK_Y) < 0.01, "a lift in its deck")
        bay_interiors.check(self, self.dir, self.manifest, self.hp, 1)

    def test_its_two_ovals_are_its_braking_engines(self) -> None:
        self.assertEqual(sorted(r["name"] for r in self.hp["retros"]), ["retro_l", "retro_r"])
        for retro in self.hp["retros"]:
            side = 1.0 if retro["name"] == "retro_r" else -1.0
            np.testing.assert_allclose(self.authored(retro["position"]), (side * hull.RETRO_XY[0], hull.RETRO_XY[1], hull.RETRO_FACE_Z), atol=1e-3)
            np.testing.assert_allclose(retro["exhaust"], (0.0, 0.0, -1.0), atol=1e-6)
            self.assertEqual((retro["section"], retro["share"]), ("fuel", 0.5))
            np.testing.assert_allclose(retro["throat"]["half_m"], (hull.RETRO_MOUTH_R, hull.RETRO_RUN_M + hull.RETRO_MOUTH_R))

    def test_engines_lights_and_marks(self) -> None:
        self.assertEqual(sorted(e["name"] for e in self.hp["engines"]), sorted(hull.ENGINES))
        self.assertAlmostEqual(sum(e["share"] for e in self.hp["engines"]), 1.0)
        for e in self.hp["engines"]:
            self.assertAlmostEqual(self.authored(e["position"])[2], hull.ENGINE_MOUTH_Z, places=2)
        self.assertEqual(hull_gates.painted_engine_light(self.dir, self.hp), {}, "its nozzles are dark until the game lights them")
        roles = sorted(light["role"] for light in self.hp["lights"])
        self.assertEqual(roles, ["bay", *["beacon"] * 3, *["flood"] * 2, "port", "starboard", *["tip"] * 13, "top"])
        port = next(light for light in self.hp["lights"] if light["role"] == "port")
        self.assertLess(port["position"][0], 0.0, "red to port")
        names = sorted(m["name"] for m in self.hp["marks"])
        self.assertEqual(names, sorted([*(f"mark_{k}_{s}" for k in ("name", "emblem", "initial", "x") for s in "lr"), "mark_x_roof"]))
        self.assertTrue(all(m.get("only_faction") == "renegades" for m in self.hp["marks"] if m.get("text") == "X"))
        marks, lights = ({m["name"]: m for m in self.hp[key]} for key in ("marks", "lights"))
        for side, sign in (("r", 1.0), ("l", -1.0)):
            name, emblem = marks[f"mark_name_{side}"], marks[f"mark_emblem_{side}"]
            off = np.subtract(lights[f"flood_name_{side}"]["position"], name["position"])
            self.assertTrue(sign * off[0] > 15.0 and off[1] > 10.0 and abs(off[2]) < 1.0, "the name's lamp stands well off the plate and over the name")
            np.testing.assert_allclose(name["glow"]["lamp"], (0.0, off[1], sign * off[0]), atol=1.5, err_msg="and the light on the name is that lamp's")
            self.assertTrue((self.dir / emblem["glow"]["file"]).is_file(), "which reaches the emblem")

    def test_inside_the_capital_budget_with_a_low_set_and_a_far_mesh(self) -> None:
        budget, mesh = self.manifest["budget"], self.manifest["mesh"]
        self.assertEqual(budget["class"], "capital")
        self.assertEqual(over_budget("capital", budget["triangles"], texture_mb([nova.ATLAS_PX], 1024), low_set_mb([nova.ATLAS_PX], 1024)), [])
        assert_far_mesh_holds(self, self.dir, mesh, self.hp["length_m"])
        self.assertTrue(all(s["coat"] == COAT for s in mesh["surfaces"]), "matte: a share of the hulls' clear coat")


class NovaLayoutTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.modules = cp.with_twins(nova.modules())
        cls.parts = [(m.name, m.part.mesh) for m in cls.modules]
        cls.own = np.concatenate([np.asarray(s)[..., :3] for _, s in source.drawn()])

    def test_the_spec_has_no_problems(self) -> None:
        self.assertEqual(cap.problems(nova.spec()), [])

    def test_the_model_sets_its_size_and_the_class_its_triangles(self) -> None:
        for got, want in zip(np.ptp(self.own.reshape(-1, 3), axis=0), (HULL_SPAN_M, HULL_HEIGHT_M, LENGTH_M), strict=True):
            self.assertAlmostEqual(float(got), want, delta=0.2)
        self.assertLessEqual(sum(len(mesh.faces) for _, mesh in self.parts), read_budgets()["capital"].triangles)

    def test_the_outline_is_the_source_models(self) -> None:
        found = compare.compare_shapes(source.reference()[0], self.own, LENGTH_M)
        for view, score in found.views.items():
            self.assertGreaterEqual(score.iou, MIN_IOU, view)
        for side, ratio in found.ratios.items():
            self.assertAlmostEqual(ratio, 1.0, delta=0.005, msg=side)

    def test_every_shell_of_the_model_is_drawn_but_the_two_inside_the_engines(self) -> None:
        self.assertEqual(len(source.drawn()), len(source.entries()) - len(source.HIDDEN))
        self.assertEqual(sum(len(parts) for _, parts in hull.regions().values()), len(source.drawn()) + len(hull.SPINE_CUTS) - 1 + 2, "the spine in its sections, and the retro ovals' plates")
        boxes = {e["id"]: e["box"] for e in source.entries()}
        for shell in source.HIDDEN:
            box = np.array(boxes[shell]).reshape(2, 3)
            corners = np.array([(x, y) for x in box[:, 0] for y in box[:, 1]])
            off = np.hypot(np.abs(corners[:, 0]) - hull.ENGINE_XY, np.abs(corners[:, 1]) - hull.ENGINE_XY)
            self.assertLess(float(off.max()), hull.ROUND_CELLS["engine"][0][2])

    def test_the_shells_the_model_leaves_open_to_view_are_filled(self) -> None:
        drawn = {e["id"]: soup[..., :3] for e, soup in source.drawn()}
        for shell in source.OPEN:
            self.assertEqual(shell_close.open_edges(drawn[shell], 1e-3), 0, f"shell {shell}")

    def test_the_engines_paint_changes_on_one_line(self) -> None:
        for name in hull.ENGINES:
            mesh = next(mesh for part, mesh in self.parts if part == name)
            z = mesh.vertices[mesh.faces][..., 2]
            role = np.array([m.name for m in mesh.materials])[mesh.face_material]
            red, blue = z[role == "ean_engine_red"], z[role == "ean_engine_blue"]
            self.assertTrue(len(red) and len(blue), name)
            self.assertLessEqual(float(red.max()), hull.ENGINE_COLLAR_Z + 1e-6, f"{name}: no red aft of the collar's line")
            self.assertGreaterEqual(float(blue.min()), hull.ENGINE_COLLAR_Z - 1e-6, f"{name}: no blue ahead of it")

    def test_it_is_one_hull(self) -> None:
        self.assertEqual(hull_gates.one_hull([mesh.vertices[mesh.faces] for _, mesh in self.parts]), [])

    def test_nothing_on_it_flickers_or_bleeds(self) -> None:
        self.assertEqual(hull_gates.flicker_scan({"LOD0": self.parts})["LOD0"], [])
        self.assertEqual(hull_gates.bleed_scan(self.parts), [])
        for rig in turning_rigs():
            own = [(f"{node.name}_{part}", mesh) for node in rig.nodes for part, mesh in node.meshes]
            self.assertEqual(hull_gates.flicker_scan({"LOD0": own})["LOD0"], [], rig.asset_id)
            self.assertEqual(hull_gates.bleed_scan(own), [], rig.asset_id)

    def test_the_interceptor_pairs_dip_as_low_as_their_bracket_lets_them(self) -> None:
        skin = np.concatenate([mesh.vertices[mesh.faces] for _, mesh in self.parts])
        shapes = [s for s in guns.pair_shapes(guns.INTERCEPTOR_RIG) if s.name != "posts"]
        bearings, floor = zip(*guns.FLOOR_DEG, strict=True)
        high, pin = guns.STANDS[guns.INTERCEPTOR_RIG].high, guns.PIN_Z - guns.TURN_Z
        for place in (p for p in guns.PLACES if p.weapon == guns.INTERCEPTOR):
            points = dip_sweep.hull_points(skin, np.array(place.foot) + high * np.array(place.out), place.out, guns.PIN_Z + 2.0)
            clear = lambda bearing, tilt, at=points, up=place.out: dip_sweep.is_clear(at, shapes, up, pin, bearing, tilt, 1.0)  # noqa: E731
            for bearing in sorted({*bearings, 1.5, 7.0, 20.0, 45.0, 70.0, 90.0, 110.0, 135.0, 157.0, 160.5}):
                lowest = float(np.interp(bearing, bearings, floor))
                self.assertTrue(all(clear(bearing, k * lowest) for k in (0.0, 0.5, 1.0)), f"{place.name} comes within 1 m of the hull at {bearing} deg")
            for bearing in (45.0, 90.0, 135.0):
                self.assertFalse(clear(bearing, floor[3] - 1.0), f"{place.name} could dip further at {bearing} deg")

    def test_the_swivel_pairs_dip_until_they_near_their_own_ring(self) -> None:
        """The ring they turn on stops them, at every bearing alike; the hull is farther off."""
        skin = np.concatenate([mesh.vertices[mesh.faces] for _, mesh in self.parts])
        shapes = [s for s in guns.pair_shapes(guns.SWIVEL_RIG) if s.name != "posts"]
        high, pin = guns.STANDS[guns.SWIVEL_RIG].high, guns.PIN_Z - guns.TURN_Z
        carriage = next(mesh for node in guns.swivel_rig(ea_nova().style).nodes if node.name == "yaw" for _, mesh in node.meshes)
        corners = carriage.vertices[carriage.faces]
        ring = corners[corners[..., 1].max(axis=1) < guns.STANDS[guns.SWIVEL_RIG].race[1] - high + 0.01]
        ring = dip_sweep.hull_points(ring, np.zeros(3), (0.0, 1.0, 0.0), guns.PIN_Z)
        self.assertTrue(dip_sweep.is_clear(ring, shapes, (0.0, 1.0, 0.0), pin, 0.0, -guns.SWIVEL_DIP_DEG, 0.2), "clear of its own ring")
        self.assertFalse(dip_sweep.is_clear(ring, shapes, (0.0, 1.0, 0.0), pin, 0.0, -guns.SWIVEL_DIP_DEG - 0.5, 0.05), "half a degree more would touch it")
        for place in (p for p in guns.PLACES if p.kind == guns.TURNS and p.weapon == guns.SWIVEL):
            points = dip_sweep.hull_points(skin, np.array(place.foot) + high * np.array(place.out), place.out, guns.PIN_Z + 2.0)
            for bearing in np.arange(0.0, 180.1, 10.0):
                clear = dip_sweep.is_clear(points, shapes, place.out, pin, bearing, -guns.SWIVEL_DIP_DEG, 1.0)
                self.assertTrue(clear, f"{place.name} comes within 1 m of the hull at {bearing} deg")

    def test_the_way_out_of_the_launch_bay_is_clear(self) -> None:
        (cx, cy), (w, h) = hull.HALL_AT, hull.HALL_SIZE
        lo, hi = np.array([cx - 0.5 * w, cy - 0.5 * h, -50.0]), np.array([cx + 0.5 * w, cy + 0.5 * h, hull.HALL_Z[0] - 0.5])
        for name, mesh in self.parts:
            tris = mesh.vertices[mesh.faces]
            self.assertFalse(bool(((tris.min(axis=1) < hi) & (tris.max(axis=1) > lo)).all(axis=1).any()), f"{name} stands ahead of the bay")
        shapes = [s for m in self.modules for s in m.shapes]
        half, low, high = hull.HALL_CLEAR
        lanes = np.array([(cx + x, y, z) for x in (-0.6 * half, 0.0, 0.6 * half) for y in (0.5 * low, 0.5 * high) for z in np.linspace(-50.0, hull.HALL_Z[1] - 8.0, 60)])
        self.assertGreater(float(col.gaps(shapes, lanes).min()), 3.0, "nor any collision, down the hall to its back")

    def test_its_collision_hulls_fit_the_budget(self) -> None:
        for m in self.modules:
            col.check_budget(m.name, list(m.shapes), nova.COLLISION)

    def test_the_same_hull_every_time(self) -> None:
        self.assertEqual(mesh_digests(self.modules), fresh().result(), "built afresh in a process of its own, nothing cached")


class NovaRulesTests(unittest.TestCase):
    def test_registered_and_its_source_is_fetched(self) -> None:
        self.assertEqual(source.missing(), "", "the model is in git under LFS: CI's jobs fetch it")
        self.assertIs(ASSETS[nova.ASSET_ID], nova.build)
        self.assertIs(NEEDS_SOURCE[nova.ASSET_ID], nova.missing)
        self.assertIn(nova.ASSET_ID, BUILD_ALONE, "a 4 096 px atlas: built alone")
        self.assertIn(nova.ASSET_ID, PEAK_MB)
        self.assertIs(ASSETS[guns.SWIVEL_RIG], nova.build_swivel_pair)
        self.assertIs(ASSETS[guns.INTERCEPTOR_RIG], nova.build_interceptor_pair)
        self.assertIs(ASSETS[guns.HANGAR_RIG], nova.build_hangar_pair)

    def test_a_file_lfs_has_not_fetched_is_named(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "model.stl"
            self.assertIn("not on this machine", source.missing(path))
            path.write_bytes(source.LFS_POINTER + b"v1\n")
            self.assertIn("git lfs pull", source.missing(path))

    def test_the_turning_pairs_numbers(self) -> None:
        swivel, hinged = guns.swivel_rig(ea_nova().style), guns.hangar_rig(ea_nova().style)
        self.assertEqual([n.name for n in swivel.nodes], ["yaw", "pitch"])
        self.assertEqual((swivel.traverse_deg, swivel.extra["max_elevation_deg"]), (90.0, 45.0))
        self.assertEqual((hinged.traverse_deg, hinged.extra["max_elevation_deg"]), (90.0, 0.0), "it turns level on upright pins")
        self.assertEqual(len({m[1] for m in swivel.pitch_muzzles}), 1, "side by side")
        self.assertEqual(len({m[0] for m in hinged.pitch_muzzles}), 1, "one over the other")

    def test_a_turning_pairs_collision_is_its_guns(self) -> None:
        for rig in turning_rigs():
            shapes = guns.pair_shapes(rig.asset_id)
            col.check_budget(rig.asset_id, list(shapes))
            tilting = next(n for n in rig.nodes if n.name == "pitch")
            corners = np.concatenate([m.vertices[m.faces] for _, m in tilting.meshes]) - np.asarray(tilting.origin)
            points = np.einsum("wk,fkc->wfc", [(a, b, 1.0 - a - b) for a in np.linspace(0, 1, 5) for b in np.linspace(0, 1, 5) if a + b <= 1.0], corners).reshape(-1, 3)
            self.assertLess(col.gaps(shapes, points).max(), 1.6, f"{rig.asset_id}: the whole gun is solid")
            own = col.outer_surface(shapes, 4.0)
            self.assertLess(col.nearest_distance(own, points, 20.0).max(), 12.0, f"{rig.asset_id}: and little else")
            ahead = min(float(s.bounds()[0][2]) for s in shapes)
            self.assertGreater(ahead, min(m[2] for m in rig.pitch_muzzles), "a shot starts ahead of its own barrel's shape")

    def test_the_greys_lie_between_todays_and_the_omegas(self) -> None:
        today, half, a, omega = greys("today"), greys("a2"), greys("a"), {k: ea_omega().style.material(k).albedo for k in ("hull", "hull_panel")}
        lift = 1.0 / OMEGA_SKIN.tile.mean()
        hue = lambda c: np.asarray(c) / sum(c)  # noqa: E731
        for role, over in omega.items():
            steps = [sum(c[role]) for c in (today, half, a)] + [sum(over) / lift]
            self.assertEqual(steps, sorted(steps), role)
            drift = [np.abs(hue(c[role]) - hue(today[role])).sum() for c in (half, a)]
            self.assertLess(drift[0], 0.3 * drift[1], f"{role}: the half step keeps the older hue")
        self.assertEqual(today["hull_dark"], a["hull_dark"], "the spine's recesses stay near black")
        self.assertIn(DEFAULT_LIGHTNESS, LIGHTNESS)
        self.assertEqual((ea_nova().skin.name, ea_nova().skin.tile_m), (OMEGA_SKIN.name, 16.0), "the Agamemnon's blocks")
        darkest = min(shade for _, shade in ea_nova().skin.tile.plates), OMEGA_SKIN.tile.weave[0]
        self.assertGreater(darkest[0], darkest[1] + 0.05, "in closer tones than the Omega's: no plate reads as a lone dark brick")

    def test_the_chins_trim_lies_on_its_fittings(self) -> None:
        (x, y), face, ahead = hull.RETRO_XY, hull.RETRO_FACE_Z, np.array([[0.0, 0.0, -1.0]])
        for mirror in (1.0, -1.0):
            mouth = np.array([[mirror * (x + 7.5), y, face], [mirror * x, y + hull.RETRO_RUN_M + 7.5, face], [mirror * (x + 3.0), y, face]])
            self.assertEqual(hull.retro_trim(mouth, np.repeat(ahead, 3, axis=0)).tolist(), [1.0, 1.0, 0.0], "round the mouth, not in it")
            z = hull.RETRO_PLATE_Z
            floor = np.array([[mirror * x, y + at + 2.2, z] for at in hull.RETRO_RINGS] + [[mirror * x, y, z]])
            self.assertEqual(hull.retro_rings(floor, np.repeat(ahead, 4, axis=0)).tolist(), [1.0, 1.0, 1.0, 0.0], "three rings, the middle clear")
        tx, ty, tz = hull.TANK_XYZ
        tanks = np.array([[tx + 4.0, ty, tz - 12.0], [-tx, ty - 4.0, tz - 12.0], [tx, ty, tz - 13.0], [4.0, ty, tz - 12.0], [tx + 4.0, ty, tz + 12.0]])
        self.assertEqual(hull.tank_rings(tanks, np.zeros_like(tanks)).tolist(), [1.0, 1.0, 0.0, 0.0, 0.0], "on the outer tanks' fronts, round a hub")

    def test_the_canisters_frames_lie_on_the_wall_round_their_seats(self) -> None:
        (z0, z1, y0, y1), out = hull.CANISTER_ROWS["core_spine_fore"], np.array([[1.0, 0.0, 0.0]])
        at = lambda x, y, z, n=out: float(hull.canister_frames(np.array([[x, y, z]]), n)[0])  # noqa: E731
        mid = (0.5 * (y0 + y1), 0.5 * (z0 + z1))
        self.assertEqual([at(x, *mid) for x in (hull.CANISTER_WALL_X, -hull.CANISTER_WALL_X)], [1.0, 1.0], "on both sides of the ship")
        self.assertEqual(at(hull.CANISTER_WALL_X + 2.0, *mid), 0.0, "not on the seats, which stand off the wall")
        self.assertEqual(at(hull.CANISTER_WALL_X, *mid, np.array([[0.0, 1.0, 0.0]])), 0.0, "not on a face turned another way")
        self.assertEqual([at(hull.CANISTER_WALL_X, y1 + 1.0, mid[1]), at(hull.CANISTER_WALL_X, mid[0], z1 + 1.0)], [0.0, 0.0])

    def test_a_light_stands_at_each_lit_tip_of_the_model(self) -> None:
        corners = source.reference()[0].reshape(-1, 3)
        lights = [light for key in marks.TIPS for light in marks.marks_on(key) if light.params.get("role") == fittings.TIP]
        self.assertEqual(len(lights), 13)
        self.assertEqual(sum(light.params["colour"] == list(marks.TIP_RED) for light in lights), 9, "the masts, the boom and the aerials are red")
        for light in lights:
            off = corners - np.asarray(light.position)
            near = off[(off * off).sum(axis=1) < 4.0**2]
            self.assertGreater(len(near), 2, f"{light.name} is at a tip of the model")
            self.assertLess(float((near @ np.asarray(light.forward)).max()), -0.7, f"{light.name} is past its tip, so nothing beside it covers it")

    def test_each_sides_marks_lie_on_its_own_plate(self) -> None:
        by_side = {s: {m.name[:-2]: m for m in marks.plate_marks(s)} for s in "rl"}
        for name, right in by_side["r"].items():
            left = by_side["l"][name]
            self.assertAlmostEqual(abs(float(right.position[0])) - abs(float(left.position[0])), marks.PLATE_X["r"] - marks.PLATE_X["l"], delta=0.12)
            self.assertLess(float(left.position[0]), 0.0)


if __name__ == "__main__":
    unittest.main()
