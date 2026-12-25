"""The reference station's collision and hardpoints (``parts/station_ref_shapes.py``, ``station_ref_collision.py``,
``station_ref_points.py``). The pure parts run everywhere, on toy shapes; what the model gives is read from the generated asset's
manifest, where there is one of this generator's."""

from __future__ import annotations

import json
import math
import unittest
from collections import Counter

import numpy as np

from tools.procgen.assets import babylon5_station_ref as station
from tools.procgen.core import collision as col
from tools.procgen.core import fbx
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.context import DEFAULT_OUT_ROOT
from tools.procgen.parts import station_carried as carried
from tools.procgen.parts import station_ref as ref
from tools.procgen.parts import station_ref_cobra as cobra
from tools.procgen.parts import station_ref_collision as rc
from tools.procgen.parts import station_ref_points as rp
from tools.procgen.parts import station_ref_shapes as rs
from tools.procgen.parts import station_tiers as tiers
from tools.procgen.parts.station_frames import Frames

HERE = Frames(np.zeros(3), np.zeros(3))
# The keys every bay and the arm's layout have for the game's systems, whatever this model adds.
COBRA_BAY_KEYS = {
    "across", "arm", "body", "door", "door_half_m", "door_number", "forward", "leaves", "name", "normal", "rail_end",
    "rail_start", "release", "release_direction", "staging", "staging_path", "surface_velocity", "up", "wing",
}
DOCKING_BAY_KEYS = {
    "axis", "body", "main_docking_bay_airlock", "main_docking_bay_approach", "main_docking_bay_clear_half_m",
    "main_docking_bay_doors", "main_docking_bay_doors_open_m", "main_docking_bay_mouth", "main_docking_bay_opening",
    "main_docking_bay_path", "main_docking_bay_void_half_m", "name", "pivot", "spin_axis", "spin_rad_s", "spin_source", "up",
}
CARGO_BAY_KEYS = {
    "axis", "body", "cargo_bay_approach", "cargo_bay_clear_max", "cargo_bay_clear_min", "cargo_bay_entry", "cargo_bay_hold",
    "cargo_bay_hold_forward", "cargo_bay_path", "cargo_bay_release", "name", "up",
}
ARM_KEYS = {
    "arms", "centres", "creases_x", "door_depth_m", "door_floor_r", "door_half_m", "doors", "frame", "hall", "hang_r",
    "pitch_m", "release_r", "row_z", "section", "staging_r", "staging_x", "strip_x",
}
LIGHT_KEYS = {"name", "kind", "body", "position"}
POINT_KEYS = LIGHT_KEYS | {"colour"}
FLOOD_KEYS = LIGHT_KEYS | {"direction", "outer_deg", "inner_deg", "range_m", "rgb", "energy"}
SHIP_REACH_M = 46.0  # the longest docking hull ahead of or behind its middle, with its end gap


def box_triangles(lo: tuple[float, float, float], hi: tuple[float, float, float]) -> np.ndarray:
    """A box's 12 triangles."""
    shape = col.box("b", 0.5 * np.add(lo, hi), np.subtract(hi, lo))
    c = shape.corners()
    quads = [(0, 1, 3, 2), (4, 5, 7, 6), (0, 1, 5, 4), (2, 3, 7, 6), (0, 2, 6, 4), (1, 3, 7, 5)]
    return np.array([[c[q[0]], c[q[i]], c[q[i + 1]]] for q in quads for i in (1, 2)])


class ShapesTests(unittest.TestCase):
    def test_a_round_bodys_profile_leaves_out_what_stands_on_it(self) -> None:
        a = np.linspace(0.0, 2.0 * np.pi, 257)[:-1]
        z = np.arange(2.5, 1000.0, 5.0)
        ring = np.array([[100.0 * np.cos(t), 100.0 * np.sin(t), h] for h in z for t in a])
        fin = np.array([[r, 0.0, h] for r in np.arange(100.0, 300.0, 5.0) for h in z])
        profile = rs.radius_profile(np.concatenate([ring, fin]), 0.0, 1000.0, 50.0, 0.3)
        np.testing.assert_allclose(profile[:, 1], 100.0, atol=1e-6)
        self.assertEqual(len(rs.simplified(profile, 1.0)), 2)
        np.testing.assert_allclose(rs.outside(profile, np.array([[150.0, 0.0, 500.0], [0.0, 40.0, 500.0]])), [50.0, -60.0])

    def test_a_profile_keeps_its_corners(self) -> None:
        profile = np.array([[0.0, 10.0], [10.0, 10.5], [20.0, 10.0], [30.0, 50.0], [40.0, 50.0]])
        np.testing.assert_allclose(rs.simplified(profile, 1.0), profile[[0, 2, 3, 4]])

    def test_frusta_follow_the_round_within_the_hull_budget(self) -> None:
        for shapes in (rs.half_frusta(0.0, 1000.0, 100.0, 900.0), [rs.frustum(0.0, 1000.0, 100.0, 900.0)]):
            for points in shapes:
                self.assertLessEqual(len(points), col.MAX_HULL_POINTS)
                self.assertLess(np.hypot(points[:, 0], points[:, 1]).max(), 1012.0)

    def test_a_hulls_volume_is_about_right(self) -> None:
        corners = col.box("b", (0, 0, 0), (100, 50, 20)).corners()
        self.assertAlmostEqual(rs.hull_volume(corners) / 100_000.0, 1.0, delta=0.02)

    def test_parts_apart_are_told_apart(self) -> None:
        points = rs.samples(np.concatenate([box_triangles((0, 0, 0), (50, 50, 50)), box_triangles((150, 0, 0), (200, 50, 50))]), 10.0, 5.0)
        self.assertEqual([round(float(np.ptp(g[:, 0]))) for g in rs.clusters(points, 30.0)], [50, 50])

    def test_an_l_is_cut_until_nothing_bridges_its_notch(self) -> None:
        cloud = rs.samples(np.concatenate([box_triangles((0, 0, 0), (400, 100, 100)), box_triangles((0, 0, 0), (100, 400, 100))]), 10.0, 5.0)
        one = rs.measure(rs.Leaf("l", cloud), cloud, rs.nothing)
        self.assertGreater(one.excess, 100.0)
        leaves = rs.decompose([rs.Leaf("l", cloud)], 6, 20.0, cloud)
        self.assertLessEqual(len(leaves), 6)
        self.assertGreater(col.gaps([leaf.shape for leaf in leaves], np.array([[200.0, 200.0, 50.0]]))[0], 60.0)
        self.assertLess(col.gaps([leaf.shape for leaf in leaves], cloud).max(), 8.0)

    def test_the_parts_round_the_openings_never_reach_into_them(self) -> None:
        rng = np.random.default_rng(1)
        around = np.column_stack([rng.uniform(-300, 300, 20000), rng.uniform(-300, 300, 20000), rng.uniform(1250, 1640, 20000)])
        long, short = rc.tunnel_axes()
        inside = rc.TUNNEL_CORE[0] * 0.99 * long + 0.99 * rc.TUNNEL_BAND[1] * short + [0.0, 0.0, 1400.0]
        regions = rc.tunnel_regions(around)
        self.assertEqual(len(regions), 8)
        for leaf in regions:
            hull = col.hull(leaf.label, leaf.points)
            self.assertGreater(hull.distance(np.array([[0.0, 0.0, 1400.0], inside])).min(), 0.0, leaf.label)
        bow = np.column_stack([rng.uniform(-400, 400, 20000), rng.uniform(600, 1100, 20000), rng.uniform(0, 1600, 20000)])
        for leaf in rc.bow_regions(bow):
            hull = col.hull(leaf.label, leaf.points)
            self.assertGreater(hull.distance(np.array([[0.0, rp.CARGO_MID_Y, z] for z in (100.0, 900.0, 1200.0)])).min(), 0.0, leaf.label)


class PointsTests(unittest.TestCase):
    """What needs no model."""

    def test_a_ray_lands_on_the_skin(self) -> None:
        skin = rp.Skin(np.concatenate([box_triangles((-200, -200, -200), (200, 100, 200)), box_triangles((-5, 100, -5), (5, 130, 5))]))
        at, normal = skin.drop((50.0, 0.0, 50.0), (0.0, -1.0, 0.0))
        np.testing.assert_allclose(at, [50.0, 100.0, 50.0], atol=1e-6)
        np.testing.assert_allclose(normal, [0.0, 1.0, 0.0], atol=1e-9)
        with self.assertRaises(ValueError):
            skin.drop((900.0, 0.0, 0.0), (0.0, -1.0, 0.0))

    def test_the_planes_map_onto_the_planes(self) -> None:
        to = rp.Map({"drum": tuple(station.DRUM_PLANES_8K.values()), "frame": tuple(station.FRAME_PLANES_8K.values())})
        for body, planes in (("drum", station.DRUM_PLANES_8K), ("frame", station.FRAME_PLANES_8K)):
            for new, old in planes.values():
                self.assertAlmostEqual(to.z(body, old), new * rp.SCALE, places=6)
        self.assertAlmostEqual(to.z("frame", 8000.0), ref.LENGTH_M, places=6)
        np.testing.assert_allclose(to.point("frame", (10.0, -20.0, -100.0)), np.array([10.0, -20.0, -100.0]) * rp.SCALE)

    def test_the_bays_have_every_key_and_name_the_game_reads(self) -> None:
        names = [f"cobra_bay_{wing}_{door}" for wing in ("alpha", "beta", "delta", "zeta") for door in range(1, 7)]
        for bays, wanted, keys in ((rp.cobra_bays(HERE), names, COBRA_BAY_KEYS), ([rp.main_docking_bay(HERE)], ["main_docking_bay"], DOCKING_BAY_KEYS),
                                   ([rp.cargo_bay(HERE)], ["cargo_bay"], CARGO_BAY_KEYS)):
            self.assertEqual([b["name"] for b in bays], wanted)
            for bay in bays:
                self.assertLessEqual(keys, set(bay))
        arm = rp.cobra_arm_layout()
        self.assertLessEqual(ARM_KEYS, set(arm))
        self.assertEqual([bay for a in arm["arms"] for bay in a["bays"]], names)

    def test_the_carried_over_lights_have_what_they_need(self) -> None:
        lights = carried.lights()
        self.assertEqual(len({light["name"] for light in lights}), len(lights))
        self.assertEqual(Counter(light["kind"] for light in lights),
                         {"beacon": 15, "nav": 60, "bay": 24, "main_docking_bay": 8, "cargo_bay": 6, "flood": 66})
        for light in lights:
            self.assertLessEqual(FLOOD_KEYS if light["kind"] == "flood" else POINT_KEYS, set(light), light["name"])

    def test_a_launch_leaves_with_the_drums_surface_speed(self) -> None:
        for bay in rp.cobra_bays(HERE):
            release, velocity = np.array(bay["release"]), np.array(bay["surface_velocity"])
            r = math.hypot(release[0], release[1])
            self.assertAlmostEqual(float(np.linalg.norm(velocity)), ref.DRUM_SPIN_RAD_S * r, places=3)
            self.assertAlmostEqual(float(velocity @ release), 0.0, places=2)
            self.assertGreater(float(np.cross(release, velocity)[2]), 0.0, "the way the drum turns")
            r = [math.hypot(*bay[k][:2]) for k in ("staging", "rail_start", "rail_end", "release")]
            self.assertAlmostEqual(r[0], r[1], places=4, msg="the second wave waits on the track at the hang point's height")
            self.assertTrue(r[1] < r[2] < rp.HATCH_R < r[3], "out from the hang point to the door, then past the face")
            self.assertAlmostEqual(r[2], math.hypot(*bay["door"][:2]), places=4)

    def test_the_frame_over_an_arm_blocks_its_launch(self) -> None:
        over = col.box("spine", (0.0, 900.0, 2950.0), (300.0, 100.0, 600.0))
        (a0, a1), = rp.launch_clearance([over])["blocked_sectors_deg"]
        self.assertAlmostEqual(0.5 * (a0 + a1), 90.0, delta=1.0)
        self.assertGreater(a1 - a0, 2.0 * (carried.CLEAR_MARGIN_DEG + math.degrees(math.atan2(150.0, 950.0))))
        self.assertEqual(rp.launch_clearance([over.translated((0.0, 0.0, 5000.0))])["blocked_sectors_deg"], [])

    def test_the_docking_lane_ends_past_the_inner_doors_with_room_for_the_longest_ship(self) -> None:
        bay = rp.main_docking_bay(HERE)
        mouth, plane, end = (bay[f"main_docking_bay_{k}"][2] for k in ("mouth", "doors", "airlock"))
        self.assertTrue(mouth < plane < end < rc.TUNNEL_DOORS_Z - 5.0)
        stop = end - 145.0  # the docking plan's
        self.assertGreater(stop - SHIP_REACH_M, plane - 6.0)
        self.assertLess(stop + SHIP_REACH_M, end)
        up, across = np.array(bay["up"]), np.array(bay["across"])
        self.assertAlmostEqual(math.degrees(math.atan2(across[1], across[0])), 45.0, places=3)
        self.assertAlmostEqual(float(up @ across), 0.0, places=6)
        outline = np.array(bay["main_docking_bay_opening"])
        self.assertAlmostEqual(float((outline @ across[:2]).max()), rc.TUNNEL_BAND[0], delta=0.01)
        self.assertAlmostEqual(float((outline @ up[:2]).max()), rc.TUNNEL_CORE[1], delta=0.01)


def _built() -> dict:
    """The generated asset's manifest, when one by this generator is here."""
    path = DEFAULT_OUT_ROOT / station.ASSET_ID / manifest_io.MANIFEST_NAME
    made = json.loads(path.read_text(encoding="utf-8")) if path.is_file() else {}
    return made if made.get("generator_version") == station.GENERATOR_VERSION else {}


@unittest.skipIf(station.missing(), station.missing())
@unittest.skipUnless(_built(), "babylon5_station_ref is not built on this machine")
class BuiltTests(unittest.TestCase):
    """What the model gives, read from the generated manifest."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.manifest = _built()
        cls.points = cls.manifest["hardpoints"]
        shift = {"drum": station.DRUM_CENTRE, "frame": station.ORIGIN}
        cls.shift = shift
        cls.shapes = {p["name"]: [s.translated(shift[p["name"]]) for s in col.shapes_from_entry(p)] for p in cls.manifest["collision"]["pieces"]}
        model = fbx.read_meshes(station.MODEL_FILE)
        cls.triangles = {piece: np.concatenate([ref.to_station(model[o].positions) for o in station.PIECES[piece][0]]) for piece in station.PIECES}

    def at(self, entry: dict, key: str = "position") -> np.ndarray:
        return np.array(entry[key]) + self.shift[entry["body"]]

    def skin_gap(self, piece: str, point: np.ndarray) -> float:
        """About how far a point is from its piece's mesh."""
        t = self.triangles[piece]
        near = t[np.all((t.min(axis=1) <= point + 40.0) & (t.max(axis=1) >= point - 40.0), axis=1)]
        if not len(near):
            return math.inf
        probes = np.concatenate([near + k * (np.roll(near, -1, axis=1) - near) for k in (0.0, 0.5)], axis=1).reshape(-1, 3)
        n = np.cross(near[:, 1] - near[:, 0], near[:, 2] - near[:, 0])
        size = np.linalg.norm(n, axis=1)
        real = size > 1e-9
        near, n = near[real], n[real] / size[real, None]
        height = np.einsum("ij,ij->i", point - near[:, 0], n)
        foot = point - height[:, None] * n
        edges = np.roll(near, -1, axis=1) - near
        inside = np.einsum("ikj,ij->ik", np.cross(edges, foot[:, None] - near), n) / np.maximum(np.linalg.norm(edges, axis=2), 1e-9)
        over = np.all(inside >= -1.0, axis=1)  # a point on an edge may lie just outside both its triangles
        best = float(np.abs(height[over]).min()) if over.any() else math.inf
        return min(best, float(np.linalg.norm(probes - point, axis=1).min()))

    def test_the_shapes_stay_inside_their_budgets(self) -> None:
        manifest_io.validate_collision_section(self.manifest["collision"])
        for entry in self.manifest["collision"]["pieces"]:
            self.assertLessEqual(len(entry["shapes"]), rc.MAX_SHAPES)
            self.assertLessEqual(max(len(s["points"]) for s in entry["shapes"]), col.MAX_HULL_POINTS)
            self.assertEqual(list(entry["sections"]), [c.name for c in station.section_cuts(entry["name"])])
            for section, (first, count) in entry["sections"].items():
                self.assertGreater(count, 0, section)
                self.assertTrue(all(s["name"].startswith(f"{section}/") for s in entry["shapes"][first : first + count]))
            self.assertEqual(sum(count for _, count in entry["sections"].values()), len(entry["shapes"]))
        self.assertNotIn("placeholder", self.manifest["collision"])
        self.assertNotIn("placeholder", self.points)

    def test_the_shapes_cover_the_mesh(self) -> None:
        for piece, shapes in self.shapes.items():
            cloud = col._thinned(self.triangles[piece].reshape(-1, 3), 60.0)
            gap = col._gaps(cloud, shapes, 60.0)
            self.assertGreater(float((gap < rc.PROUD_M).mean()), 0.98, piece)
            self.assertLess(float(gap.max()), 60.0, piece)

    def lane_gap(self, path: np.ndarray) -> float:
        """The nearest any shape comes to a way flown."""
        dense = np.concatenate([a + (b - a) * np.linspace(0.0, 1.0, 1 + int(np.linalg.norm(b - a) // 10))[:, None] for a, b in zip(path[:-1], path[1:])])
        return min(float(col._gaps(dense, shapes, 100.0).min()) for shapes in self.shapes.values())

    def test_the_way_into_the_docking_tunnel_is_open_to_its_back_wall(self) -> None:
        bay = self.points["main_docking_bay"]
        path = np.array(bay["main_docking_bay_path"]) + self.shift["drum"]
        self.assertGreater(self.lane_gap(path[:-1]), 30.0)
        self.assertGreater(self.lane_gap(np.array([path[-2], path[-1] - [0.0, 0.0, 25.0]])), 30.0)
        outline = np.array(bay["main_docking_bay_opening"]) * 0.96
        for x, y in outline:
            self.assertGreater(self.lane_gap(np.array([[x, y, rc.TUNNEL_MOUTH_Z - 200.0], [x, y, rc.TUNNEL_DOORS_Z - 10.0]])), 0.0)
        self.assertEqual(float(col.gaps(self.shapes["drum"], np.array([[0.0, 0.0, rc.TUNNEL_DOORS_Z + 10.0]]))[0]), 0.0, "the back wall is solid")
        long, short = rc.tunnel_axes()
        for wall in (long * 85.0, -long * 85.0, short * 52.0, -short * 52.0):
            self.assertLess(float(col.gaps(self.shapes["drum"], (wall + [0.0, 0.0, 1450.0])[None])[0]), 6.0, "its walls are solid")

    def test_the_way_into_the_cargo_bay_is_open_to_its_back_wall(self) -> None:
        bay = self.points["cargo_bay"]
        path = np.array(bay["cargo_bay_path"]) + self.shift["frame"]
        self.assertGreater(self.lane_gap(path), 35.0)
        lo, hi = (np.array(bay[f"cargo_bay_clear_{k}"]) + self.shift["frame"] for k in ("min", "max"))
        corners = [[x, y] for x in (lo[0], hi[0]) for y in (lo[1], hi[1])]
        for x, y in corners:
            self.assertGreater(self.lane_gap(np.array([[x, y, lo[2]], [x, y, hi[2]]])), 0.0)
        self.assertEqual(float(col.gaps(self.shapes["frame"], np.array([[0.0, rp.CARGO_MID_Y, rc.CARGO_Z[1] + 8.0]]))[0]), 0.0)

    def test_launches_start_inside_the_arm_and_are_let_go_outside_it(self) -> None:
        bays = self.points["cobra_bays"]
        self.assertEqual(len(bays), 24)
        # The hang points and the track are in the bay inside the arm, where a fighter is carried and touches nothing; it is let go outside.
        gap = col._gaps(np.array([self.at(b, "release") for b in bays]), self.shapes["drum"], 60.0)
        self.assertGreater(float(gap.min()), 3.0, "the release")
        for key in ("rail_start", "staging"):
            gap = col._gaps(np.array([self.at(b, key) for b in bays]), self.shapes["drum"], 60.0)
            self.assertEqual(float(gap.max()), 0.0, f"{key} inside the arm")
        (a0, a1), = self.points["launch_clearance"]["blocked_sectors_deg"]
        self.assertAlmostEqual(0.5 * (a0 + a1), 90.0, delta=3.0, msg="the spine lies over the top")

    def test_every_light_sits_on_its_piece(self) -> None:
        afloat = ("main_docking_bay_red", "cargo_bay_red")  # lamps in the middle of the bays
        for entry in self.points["lights"]:
            if not entry["name"].startswith(afloat):
                self.assertLess(self.skin_gap(entry["body"], self.at(entry)), 4.0, entry["name"])

    def test_the_lighting_references_lights_are_there(self) -> None:
        names = [light["name"] for light in self.points["lights"]]
        self.assertFalse([n for n in names if n.startswith("flood_ring_")], "no flood lands on the docking sphere's face")
        for prefix, count in (("hatch_flood_", 12), ("tunnel_flood_", 8), ("tunnel_door_lamp_", 4), ("aperture_glow_", 4), ("mouth_strobe_", 4),
                              ("cargo_flood_", 4), ("cargo_bay_flood_", 8), ("side_light_", 36),
                              ("face_niche_light_", 4)):
            self.assertEqual(sum(n.startswith(prefix) for n in names), count, prefix)
        # Nothing glows in the Cobra doors' openings or shines through them: the hatch floods hang outside, over the frames.
        bays = [light for light in self.points["lights"] if light["name"].startswith("bay_light_")]
        self.assertFalse([light["name"] for light in bays if "marker" in light], "no glow in the door openings")
        # No spotlight shows on the docking sphere's face: its glows and the lights in the block's depressions are floods alone.
        face = [light for light in self.points["lights"] if light["name"].startswith(("aperture_glow_", "face_niche_light_"))]
        self.assertEqual(len(face), 8)
        self.assertFalse([light["name"] for light in face if "marker" in light], "no spotlight on the face")
        for light in self.points["lights"]:
            if light["name"].startswith("hatch_flood_"):
                self.assertGreater(float(np.hypot(*self.at(light)[:2])), cobra.FRAME_TOP_R, light["name"])
        inside = [light for light in self.points["lights"] if light.get("inside")]
        tunnel = [light for light in inside if light["name"].startswith("tunnel_flood_")]
        cargo_bay = [light for light in inside if light["name"].startswith("cargo_bay_flood_")]
        self.assertEqual(len(tunnel) + len(cargo_bay), len(inside), "only the tunnel's and the cargo bay's floods light the inside")
        self.assertTrue(rc.in_tunnel(np.array([self.at(light) for light in tunnel])).all(), "the tunnel's floods are in it")
        self.assertTrue(rc.in_cargo_bay(np.array([self.at(light) for light in cargo_bay])).all(), "the cargo bay's are in it")

    def test_the_tour_stands_clear(self) -> None:
        for stop in self.points["tour_points"]:
            for piece, shapes in self.shapes.items():
                self.assertGreater(float(col.gaps(shapes, self.at(stop)[None])[0]), 40.0, f"{stop['name']} {piece}")

    def test_everything_carried_over_is_here(self) -> None:
        boxes = {name: {s: ([0.0] * 3, [1.0] * 3) for s in sections} for name, sections in (("drum", tiers.DRUM_SECTIONS),
                                                                                            ("frame", tiers.FRAME_SECTIONS))}
        theirs = {"lights": carried.lights(), "tour_points": carried.tour_points(), "damage_sections": carried.damage_sections(boxes)}
        self.assertEqual(set(self.points), {*theirs, "cobra_bays", "frames", "spin_rad_s", "cobra_arm", "launch_clearance", "main_docking_bay",
                                            "cargo_bay"})
        for key, entries in theirs.items():
            # The lights carried over come first, some restyled with a marker; the reference's own follow them.
            mine_all = self.points[key][: len(entries)] if key == "lights" else self.points[key]
            self.assertEqual([e["name"] for e in mine_all], [e["name"] for e in entries], key)
            for mine, other in zip(mine_all, entries, strict=True):
                keys = set(mine) - ({"marker"} if key == "lights" and "marker" not in other else set())
                self.assertEqual(keys, set(other), mine["name"])
                for name in ("position", "direction", "look_at", "aabb_min", "aabb_max"):
                    if name in mine:
                        self.assertEqual([type(c) for c in mine[name]], [float] * 3, f"{mine['name']} {name}")


if __name__ == "__main__":
    unittest.main()
