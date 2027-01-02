"""``ea_warlock`` (1 992 m): the Warlock-class destroyer on the capital framework, drawn with its source model's own faces (under Git LFS;
docs/assets-capital/ships/ea_warlock.md), as built: files, size, sections, the 36 turrets on their seats with the approved gun plan, the
two bow cannons and the torpedo pods, the launch bay, the six engines, collision coverage, the class budget, and no flicker on the files
the game draws. Its paint is ``test_ea_warlock_paint.py``'s."""

from __future__ import annotations

import collections
import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS, BUILD_ALONE, NEEDS_SOURCE, PEAK_MB
from tools.procgen.assets import ea_warlock as warlock
from tools.procgen.core import capital as cap
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Material, Mesh
from tools.procgen.parts import capital as cp
from tools.procgen.parts import ea_warlock_bays as bays
from tools.procgen.parts import ea_warlock_collision as collision
from tools.procgen.parts import ea_warlock_fore as fore
from tools.procgen.parts import ea_warlock_guns as guns
from tools.procgen.parts import ea_warlock_hull as hull
from tools.procgen.parts import ea_warlock_source as source
from tools.procgen.parts import ea_warlock_stern as stern
from tools.procgen.tests import beam_checks
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds, glb_triangles
from tools.refview import ea_warlock_arcs as arcs
from tools.refview import hull_gates

TEST_OPTIONS = {"atlas_px": 2048, "detail_px": 128, "spacing": 4.0}
SECTIONS = ("cannons", "bridge", "hangar", "fore", "core", "magazine_r", "magazine_l", "aft", "neck", "reactor", "engines")
LENGTH_M, SPAN_M, HEIGHT_M = 1992.5, 576.3, 319.5  # the source model's box, and the tallest mast over it
SHAPES = 217  # the collision shapes of all sections, the bays' with them
# The approved gun plan: how many mounts of each weapon, and the turret each is.
PLAN = {guns.RAILGUN: (6, guns.BIG), guns.PLASMA: (6, guns.BIG), guns.INTERCEPTOR: (12, guns.SMALL), guns.CANNON: (12, guns.SMALL)}
STARFURIES = 12
FLOOR_POINTS = 12  # the most points a mount's floor may have (native/src/capital_gun_arcs.rs)


def soup(tris: np.ndarray) -> Mesh:
    """Triangles as a mesh the scans read."""
    return Mesh(tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), np.zeros(len(tris), dtype=int), (Material("gray", (0.5, 0.5, 0.5)),))


class WarlockBuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / warlock.ASSET_ID
        cls.out = warlock.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))
        cls.offset = np.array(cls.manifest["centroid_offset"])
        cls.weapons = {w["name"]: w for w in cls.hp["weapons"]}

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def authored(self, point: list[float]) -> np.ndarray:
        """A built point in the generator's frame (the boom's tip at z 0)."""
        return np.array(point) + self.offset

    def test_built_and_covered(self) -> None:
        self.assertEqual(self.out.warnings, (), "the collision covers the hull")
        manifest_io.validate_manifest(self.manifest)
        cover = self.manifest["collision"]["coverage"]
        self.assertEqual((cover["covered"], cover["within_reach"]), (1.0, 1.0))
        counts = [len(p["shapes"]) for p in self.manifest["collision"]["pieces"]]
        self.assertLessEqual(max(counts), 64, "the capital standard of 64 shapes a section")
        self.assertLessEqual(sum(counts), SHAPES)

    def test_size_and_frame(self) -> None:
        dims = self.manifest["dimensions_m"]
        self.assertAlmostEqual(dims["length"], LENGTH_M, delta=0.5)
        self.assertAlmostEqual(dims["span"], SPAN_M, delta=1.0)
        self.assertAlmostEqual(dims["height"], HEIGHT_M, delta=1.0)
        self.assertAlmostEqual(self.authored(self.manifest["aabb_min"])[2], 0.0, delta=1.0, msg="the boom points to -z")

    def test_the_sections_and_the_one_piece(self) -> None:
        self.assertEqual(sorted(s["name"] for s in self.manifest["sections"]), sorted(SECTIONS))
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.manifest["sections"]), 1.0, places=9)
        blasts = {s["name"]: s["blast_energy_j"] for s in self.manifest["sections"] if s.get("blast_energy_j", 0.0) > 0.0}
        self.assertEqual(sorted(blasts), ["magazine_l", "magazine_r", "neck", "reactor"])
        self.assertEqual(max(blasts, key=blasts.get), "reactor")
        self.assertEqual(list(self.manifest["pieces"]), [cap.HULL_PIECE])

    def test_the_render_sections_join_without_a_step(self) -> None:
        listed = self.manifest["pieces"][cap.HULL_PIECE]["mesh"]["sections"]
        self.assertEqual([s["name"] for s in listed], list(warlock.HULL_SLICES))
        self.assertEqual(hull_gates.section_joins(listed), [])
        drawn = [(s["name"], soup(glb_triangles(self.dir / s["file"]))) for s in listed]
        self.assertEqual(hull_gates.cut_plane_flicker(drawn, [z - self.offset[2] for z in warlock.HULL_SLICE_Z]), [])

    def test_the_gun_plan_on_the_models_turrets(self) -> None:
        turrets = [w for w in self.weapons.values() if w.get("rig")]
        self.assertEqual(len(turrets), 36)
        count = collections.Counter(w["weapon"] for w in turrets)
        self.assertEqual(dict(count), {weapon: n for weapon, (n, _) in PLAN.items()})
        seats = {guns.mount_name(seat): seat for seat in source.seats()}
        self.assertEqual(sorted(w["name"] for w in turrets), sorted(seats))
        for w in turrets:
            kind, seat = PLAN[w["weapon"]][1], seats[w["name"]]
            self.assertEqual((seat["kind"], w["rig"]), (kind, guns.asset_id(kind, seat.get("hand", 1))), w["name"])
            self.assertEqual(w["barrels"], 2 if kind == guns.BIG else 1, w["name"])
            self.assertEqual(w["kind"], "interceptor" if w["weapon"] == guns.INTERCEPTOR else "turret", w["name"])
            self.assertEqual((w["arc"]["from_deg"], w["arc"]["to_deg"], w["arc"]["tilt_deg"]), (-180.0, 180.0, list(guns.TILT_DEG)), w["name"])

    def test_every_turret_stands_on_a_seat_of_the_model(self) -> None:
        self.assertEqual(len(self.hp["seats"]), 36)
        for seat in source.seats():
            mount = self.weapons[guns.mount_name(seat)]
            self.assertLess(np.linalg.norm(self.authored(mount["position"]) - seat["pivot"]), 0.05, seat["name"])
        self.assertEqual(hull_gates.mounts_off_seats(self.hp, kinds=("turret", "interceptor")), [])
        self.assertEqual(hull_gates.doubled_seats(self.hp), [])
        self.assertEqual(hull_gates.mounts_on_marks(self.hp), [])
        self.assertNotIn("turret", {k for m in warlock.modules() for k in m.name.split("_")}, "the hull draws none of them")

    def test_the_drums_beams_are_locked_ahead_and_the_pods_hold_six_tubes_each(self) -> None:
        cannons = [w for w in self.weapons.values() if w["weapon"] == guns.HEAVY]
        self.assertEqual(sorted(w["name"] for w in cannons), ["particle_l", "particle_r"])
        for w in cannons:
            self.assertEqual((w["kind"], w["forward"], w["arc_deg"], w["crosses_ahead"]), ("beam", [0.0, 0.0, -1.0], 0.0, True), w["name"])
            self.assertGreater(w["nearest_crossing_m"], LENGTH_M / 2.0, f"{w['name']}: its shot meets no part of the hull")
            self.assertEqual(w["section"], "bridge", "the drums stand on the upper bow")
            x, y, z = self.authored(w["position"])
            np.testing.assert_allclose((abs(x), y), fore.BIG_DRUM_XY, atol=0.01, err_msg="the middle of its drum's mouth")
            self.assertLess(z, guns.DRUM_MOUTH_Z, "ahead of it")
        pods = sorted((w for w in self.weapons.values() if w["weapon"] == guns.TORPEDO), key=lambda w: w["name"], reverse=True)
        self.assertEqual([(w["name"], w["section"], w["cells"]) for w in pods], [("torpedoes_r", "magazine_r", [3, 2]), ("torpedoes_l", "magazine_l", [3, 2])])
        for w in pods:
            mouths = np.array([self.authored(m) for m in w["tube_mouths"]])
            self.assertEqual(len({tuple(m) for m in mouths.round(1)}), 6, "a tube each")
            self.assertEqual(w["round_rig"], guns.ROUND_RIG)
            np.testing.assert_allclose(mouths.mean(axis=0), self.authored(w["position"]), atol=0.15, err_msg="round the launcher's middle")
        self.assertEqual(len(self.weapons), 36 + len(cannons) + len(pods))

    def test_the_beams_clear_the_hull_however_near_they_cross(self) -> None:
        """Locked ahead, a beam only turns inward, from straight ahead to its nearest crossing. The boom below and the long barrel above stand
        clear of all of it. They would not of a cone: the long barrel's end is three degrees over the starboard drum's line."""
        faces = np.concatenate([m.part.mesh.vertices[m.part.mesh.faces] for m in cp.with_twins(warlock.modules()) if len(m.part.mesh.faces)])
        faces = faces[faces[:, :, 2].min(axis=1) < guns.DRUM_MOUTH_Z]
        skin = np.einsum("kc,tcx->tkx", np.random.default_rng(5).dirichlet((1.0, 1.0, 1.0), 200), faces).reshape(-1, 3)
        for w in (w for w in self.weapons.values() if w["weapon"] == guns.HEAVY):
            at = self.authored(w["position"])
            widest = np.arctan2(abs(at[0]), at[2] + w["nearest_crossing_m"] - LENGTH_M / 2.0)
            self.assertGreater(float(widest), np.radians(1.0), w["name"])
            for turn in np.linspace(0.0, widest, 12):
                way = np.array([-np.sign(at[0]) * np.sin(turn), 0.0, -np.cos(turn)])
                along = (skin - at) @ way
                off = np.linalg.norm(skin - at - along[:, None] * way, axis=1)[along > 1.0]
                self.assertGreater(float(off.min()), 0.5 * w["aperture_m"], f"{w['name']} turned {np.degrees(turn):.1f} degrees inward")

    def test_the_bow_bay_only_launches_and_the_flanks_bays_take_the_fighters_home(self) -> None:
        by = {b["name"]: b for b in self.hp["bays"] if b["kind"] == "bay"}
        self.assertEqual(sorted(by), ["bay_fore", "bay_side_l", "bay_side_r"])
        fore = by["bay_fore"]
        self.assertEqual((fore["section"], fore["craft"], fore["capacity"], fore["launches"], fore["recovers"]), ("hangar", bays.FIGHTER, STARFURIES, [bays.FIGHTER], []))
        self.assertEqual((fore["mouth_m"], fore["depth_m"]), ([66.0, 32.0], 220.0), "the Omega's launch bay")
        self.assertEqual((fore["berth_across_m"], fore["berth_craft"]), (list(bays.FORE_LANES), [bays.FIGHTER] * 3), "three abreast")
        self.assertGreater(min(fore["berth_height_m"]) + bays.FORE_AT[1] - 5.0, -33.2 + 4.0, "over the blocks on the boom's root")
        np.testing.assert_allclose(fore["forward"], (0.0, 0.0, -1.0), atol=1e-6)
        self.assertLess(fore["exit"][2], fore["position"][2], "a fighter leaves towards the bow")
        for name, side in (("bay_side_r", 1.0), ("bay_side_l", -1.0)):
            bay = by[name]
            np.testing.assert_allclose(bay["forward"], (side, 0.0, 0.0), atol=1e-6, err_msg=name)
            self.assertEqual((bay["launches"], bay["recovers"], bay["visitors"]), ([bays.SHUTTLE], [bays.FIGHTER, bays.SHUTTLE], True), name)
            self.assertEqual(bay["berth_use"].count("visitor"), 1, name)
            self.assertAlmostEqual(self.authored(bay["position"])[0] * side, bays.SIDE_AT[0] - 0.5 * bays.SIDE_DEEP_M, delta=1.0, msg=name)
        self.assertEqual(sorted(light["role"] for light in self.hp["lights"] if light["name"].startswith("bay_") and light["role"] != "tip"), ["bay"] * 3)
        self.assertEqual(sum(light["name"].startswith("bay_") and light["role"] == "tip" for light in self.hp["lights"]), 12, "four lamps to a hall")
        self.assertEqual(sorted(d["name"] for d in self.hp["doors"]), ["bay_fore_door", "bay_side_l_door", "bay_side_r_door"])
        self.assertEqual(self.hp.get("docking_ports", []), [], "craft land in its bays")

    def test_the_halls_are_open_and_nothing_of_the_hull_stands_in_them(self) -> None:
        mesh = self.manifest["mesh"]
        skin, inner = glb_triangles(self.dir / mesh["file"]), glb_triangles(self.dir / mesh["interior_file"])
        for bay in (b for b in self.hp["bays"] if b["kind"] == "bay"):
            self.assertEqual(hull_gates.hall_strays(skin, bay), 0, bay["name"])
            self.assertEqual(hull_gates.hall_leaks(np.concatenate([skin, inner]), bay), [], f"{bay['name']}: space seen through the hall's walls")
            self.assertAlmostEqual(hull_gates.hall_depth(self.without_rails(np.concatenate([skin, inner])), bay), bay["depth_m"], delta=2.0, msg=bay["name"])

    def without_rails(self, tris: np.ndarray) -> np.ndarray:
        """The faces but for the launch bay's catapult rails, which stand in its hall on purpose."""
        p = tris.reshape(-1, 3, 3) + self.offset
        deck = bays.FORE_AT[1] - 0.5 * bays.FORE_M[1]
        rail = np.zeros(len(p), dtype=bool)
        for x in bays.FORE_LANES:
            rail |= ((np.abs(p[:, :, 0] - x) < 2.6) & (p[:, :, 1] < deck + bays.RAIL_M + 0.1) & (p[:, :, 2] > bays.FORE_AT[2]) & (p[:, :, 2] < bays.FORE_AT[2] + bays.FORE_DEEP_M - 1.0)).all(axis=1)
        return p[~rail] - self.offset

    def test_six_engines_push_it_ahead_and_none_is_painted_alight(self) -> None:
        engines = self.hp["engines"]
        self.assertEqual(sorted(e["name"] for e in engines), sorted(hull.ENGINES))
        self.assertAlmostEqual(sum(e["share"] for e in engines), 1.0, places=6)
        for e in engines:
            np.testing.assert_allclose(e["thrust"], (0.0, 0.0, -1.0), atol=1e-6, err_msg=e["name"])
            self.assertEqual(e["section"], "engines")
        self.assertGreater(min(e["share"] for e in engines if e["name"] in ("engine_top", "engine_low")), max(e["share"] for e in engines if e["name"][-2:] in ("_r", "_l")))
        self.assertEqual(hull_gates.painted_engine_light(self.dir, self.hp), {}, "an engine at rest is dark: its light is the game's")

    def test_its_own_jump_point_stands_ahead_of_the_boom(self) -> None:
        jump = self.hp["jump_point"]
        self.assertAlmostEqual(self.manifest["aabb_min"][2] - jump["position"][2], warlock.JUMP_POINT.ahead_m, delta=1.0)

    def test_inside_the_dreadnought_budget_with_a_low_set_and_a_far_mesh(self) -> None:
        budget, mesh = self.manifest["budget"], self.manifest["mesh"]
        self.assertEqual(budget["class"], "dreadnought")
        self.assertEqual(over_budget("dreadnought", budget["triangles"], texture_mb([warlock.ATLAS_PX], 1024), low_set_mb([warlock.ATLAS_PX], 1024)), [])
        assert_far_mesh_holds(self, self.dir, mesh, self.hp["length_m"])

    def test_the_files_the_game_draws_do_not_flicker(self) -> None:
        mesh = self.manifest["mesh"]
        near = [(k, soup(glb_triangles(self.dir / mesh[k]))) for k in ("file", "interior_file") if mesh.get(k)]
        far = [(lod["file"], soup(glb_triangles(self.dir / lod["file"]))) for lod in mesh["lods"]]
        self.assertTrue(far)
        self.assertEqual(hull_gates.flicker_scan({"LOD0": near, "far": far}), {"LOD0": [], "far": []})


class WarlockRulesTests(unittest.TestCase):
    def test_registered_and_its_source_is_fetched(self) -> None:
        self.assertEqual(source.missing(), "", "the model is in git under LFS: CI's jobs fetch it")
        self.assertIs(ASSETS[warlock.ASSET_ID], warlock.build)
        self.assertIn(warlock.ASSET_ID, BUILD_ALONE, "a 4 096 px atlas: built alone")
        self.assertIn(warlock.ASSET_ID, PEAK_MB)
        rigs = (guns.asset_id(guns.BIG), guns.asset_id(guns.SMALL, 1), guns.asset_id(guns.SMALL, -1))
        self.assertEqual(len(set(rigs)), 3, "a small turret's one barrel lies on its right or on its left")
        for asset in (warlock.ASSET_ID, *rigs):
            self.assertIn(asset, ASSETS)
            self.assertIs(NEEDS_SOURCE[asset], warlock.missing)

    def test_the_names_pools_are_laid_before_any_other_light(self) -> None:
        """A pool lights every part in its reach in the order the parts are drawn, and the light laid last sets the strength where two meet."""
        self.assertEqual({name for name, m in warlock.spec().markings if m.kind == "flood"}, {warlock.modules()[0].name})

    def test_the_spec_has_no_problems(self) -> None:
        self.assertEqual(cap.problems(warlock.spec()), [])

    def test_every_beam_starts_on_the_hull(self) -> None:
        self.assertEqual(beam_checks.check(self, warlock.ASSET_ID, cap.all_modules(warlock.spec())), 2)

    def test_no_wall_at_a_cut_stands_outside_the_hull(self) -> None:
        # The bays' halls are left out: a cut through one is the build's own to close.
        tris = np.concatenate([m.part.mesh.vertices[m.part.mesh.faces] for m in warlock.modules() if "_bay" not in m.part.name])
        self.assertEqual(hull_gates.open_walls(tris, warlock.HULL_SLICE_Z, held=True), dict.fromkeys(warlock.HULL_SLICE_Z, 0.0))

    def test_the_sky_shows_through_the_necks_lattice(self) -> None:
        tris = np.concatenate([m.part.mesh.vertices[m.part.mesh.faces] for m in warlock.modules()])[:, :, [2, 1]]
        a, b, c = tris[:, 0], tris[:, 1], tris[:, 2]
        cross = lambda p, q, at: (q[:, 0] - p[:, 0]) * (at[1] - p[:, 1]) - (q[:, 1] - p[:, 1]) * (at[0] - p[:, 0])  # noqa: E731
        (y0, y1), (z0, z1) = stern.LATTICE_Y, stern.LATTICE_Z
        free = 0
        for at in ((z, y) for z in np.linspace(z0, z1, 20)[1:-1] for y in np.linspace(y0, y1, 14)[1:-1]):
            side = np.stack([cross(a, b, at), cross(b, c, at), cross(c, a, at)])
            free += not ((side > 0.0).all(axis=0) | (side < 0.0).all(axis=0)).any()
        self.assertGreater(free / (18 * 12), 0.3, "seen from abeam, between the beams and the lines")

    def test_every_seat_has_a_weapon_of_the_plan(self) -> None:
        self.assertEqual(sorted(guns.WEAPON), sorted(seat["name"] for seat in source.seats()))
        count = collections.Counter((guns.WEAPON[seat["name"]], seat["kind"]) for seat in source.seats())
        self.assertEqual(dict(count), {(weapon, kind): n for weapon, (n, kind) in PLAN.items()})

    def test_every_turret_rests_where_the_model_has_it(self) -> None:
        mounts = {p.name: p for p in guns.turret_points() if p.kind != "seat"}
        for seat in source.seats():
            mount = mounts[guns.mount_name(seat)]
            arc, up = mount.params["arc"], np.array(mount.up, dtype=float)
            ahead = np.array([0.0, 0.0, -1.0])
            out = np.array([np.sign(seat["pivot"][0]), 0.0, 0.0]) if abs(seat["pivot"][0]) > 1e-3 else np.cross(ahead, up)
            turn = np.radians(arc["rest_deg"])
            np.testing.assert_allclose(ahead * np.cos(turn) + out * np.sin(turn), mount.forward, atol=1e-6, err_msg=mount.name)
            self.assertTrue(-180.0 < arc["rest_deg"] <= 180.0, mount.name)

    def test_a_turret_dips_no_lower_than_the_hull_beside_it_lets_it(self) -> None:
        floors = guns.floors()
        mounts = {p.name: p.params["arc"] for p in guns.turret_points() if p.kind != "seat"}
        self.assertLess(set(floors), set(mounts))
        for name, points in floors.items():
            turns = [turn for turn, _ in points]
            self.assertLessEqual(len(points), FLOOR_POINTS, name)
            self.assertEqual(turns, sorted(set(turns)), name)
            self.assertTrue(-180.0 < turns[0] and turns[-1] < 180.0, f"{name}: the game holds the end points' tilt out to dead astern")
            self.assertTrue(all(guns.TILT_DEG[0] <= low <= arcs.TOP_DEG for _, low in points), name)
            self.assertGreater(max(low for _, low in points), guns.TILT_DEG[0], name)
            arc = mounts[name]
            self.assertEqual(arc["floor_deg"], points)
            self.assertGreaterEqual(arc.get("rest_tilt_deg", 0.0), float(np.interp(arc["rest_deg"], turns, [low for _, low in points])), f"{name} rests in the hull")
        self.assertGreater(max(low for _, low in floors["interceptor_s14"]), 30.0, "the wall beside this seat stands high over it")
        self.assertNotIn("interceptor_s1", floors, "nothing stands beside this seat")

    def test_a_floors_line_never_runs_under_the_floor(self) -> None:
        turns = np.arange(-180.0, 180.0, arcs.STEP_DEG)
        floor = np.full(len(turns), -10.0)
        floor[[0, 1, 71]], floor[10:19], floor[50:60] = 20.0, 58.0, np.linspace(0.0, 27.0, 10)  # astern, a wall, a slope
        points = arcs.line(turns, floor)
        self.assertLessEqual(len(points), FLOOR_POINTS)
        self.assertGreaterEqual(float((arcs.over(points, np.append(turns, 180.0)) - np.append(floor, floor[0])).min()), -1e-9)
        self.assertLess(float((arcs.over(points, turns) - floor).mean()), 1.0, "and stays near it")
        level = arcs.line(turns, np.where(np.abs(turns) < 40.0, 12.0, -10.0))
        self.assertLessEqual(len(level), 4, "a floor four points draw takes no more")

    def test_a_point_is_inside_a_closed_box_and_outside_beside_it(self) -> None:
        corners = np.array([[x, y, z] for x in (0.0, 20.0) for y in (0.0, 30.0) for z in (0.0, 40.0)])
        quads = ((0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3))  # each wound to face out
        tris = np.array([corners[[q[a], q[b], q[c]]] for q in quads for a, b, c in ((0, 1, 2), (0, 2, 3))])
        solid = collision.Solid(tris)
        inside = np.array([(10.0, 15.0, 20.0), (1.5, 1.5, 1.5), (18.5, 28.5, 38.5)])
        outside = np.array([(-3.0, 15.0, 20.0), (10.0, 33.0, 20.0), (10.0, 15.0, 43.0), (25.0, 35.0, 45.0)])
        self.assertTrue(solid.holds(inside).all())
        self.assertFalse(solid.holds(outside).any())

    def test_the_collisions_cells_lie_in_the_ship_each_in_one_section(self) -> None:
        cells = collision.cells()
        self.assertLessEqual(len(cells), SHAPES)
        self.assertEqual({section for section, _ in cells}, set(SECTIONS))
        for section, boxes in cells:
            for box in boxes:
                lo, hi = np.array(box[:3]), np.array(box[3:])
                self.assertTrue((hi - lo > 0.0).all(), f"{section} {box}")
                self.assertTrue(lo[2] > -10.0 and hi[2] < hull.LENGTH_M + 10.0, f"{section} {box}")


if __name__ == "__main__":
    unittest.main()
