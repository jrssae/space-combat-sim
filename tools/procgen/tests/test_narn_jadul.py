"""``narn_jadul`` (3,100 m from arm tip to arm tip): the Narn station on the capital framework (docs/assets-capital/ships/narn_jadul.md): its outline
against the source model's measurements, three alike arms, closed solids behind the faces it leaves out, the guns on the arms' pods and the
berths kept clear of them, its lights, the class budget and the far mesh."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import narn_jadul as jadul
from tools.procgen.core import capital as cap
from tools.procgen.core import collision
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Material, Mesh
from tools.procgen.parts import capital as cp
from tools.procgen.parts import narn_jadul_arm as arm
from tools.procgen.parts import narn_jadul_guns as guns
from tools.procgen.parts import narn_jadul_hull as hull
from tools.procgen.parts import narn_jadul_middle as middle
from tools.procgen.parts.narn_station_solids import Heap, Steps, place, shut_in, signed_volume, turned
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds, glb_triangles
from tools.refview import hull_gates

TEST_OPTIONS = {"atlas_px": 2048, "detail_px": 128, "spacing": 16.0, "cover_spacing": 48.0, "torn_metal": False}


def soup(tris: np.ndarray) -> Mesh:
    """Triangles as a mesh the scans read."""
    return Mesh(tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), np.zeros(len(tris), dtype=int), (Material("gray", (0.5, 0.5, 0.5)),))


def _planes(corners: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """A convex body's outward planes, from its corners."""
    faces = collision.hull_faces(corners)
    return faces.normals, faces.offsets


def crosses(a: np.ndarray, b: np.ndarray, planes: tuple[np.ndarray, np.ndarray]) -> np.ndarray:
    """Which of the lines from ``a`` to each ``b`` pass through a convex body."""
    normals, offsets = planes
    start, run = offsets - normals @ a, (b - a) @ normals.T
    with np.errstate(divide="ignore", invalid="ignore"):
        at = start / run
    enter = np.where(run < 0.0, at, -np.inf).max(axis=1)
    leave = np.where(run > 0.0, at, np.inf).min(axis=1)
    shut = ((run == 0.0) & (start < 0.0)).any(axis=1)
    return ~shut & (np.maximum(enter, 0.0) < np.minimum(leave, 1.0))


def cover(off_m: float, docked: bool = False, count: int = 400) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Places ``off_m`` from the hull on all its sides, and how many guns and how many lasers have each in their arc with nothing of the station
    on the way, and no berth when a ship is ``docked`` in each; a place in a berth counts only while they are empty."""
    shapes = [s for m in jadul.modules() for s in m.shapes]
    corners = np.concatenate([s.corners() for s in shapes])
    rng = np.random.default_rng(3)
    ways = rng.normal(size=(30 * count, 3))
    places = corners[rng.integers(len(corners), size=len(ways))] + off_m * ways / np.linalg.norm(ways, axis=1, keepdims=True)
    away = np.array([np.linalg.norm(corners - p, axis=1).min() for p in places])
    berths = [_box(b) for b in loadout.read()["hulls"][jadul.ASSET_ID]["berths"]] if docked else []
    places = places[(away > 0.95 * off_m) & ~(docked & in_berths(places))][:count]
    bodies = [_planes(s.corners()) if s.faces is None else (s.faces.normals, s.faces.offsets) for s in shapes] + berths
    bears, lasers = np.zeros(len(places), dtype=int), np.zeros(len(places), dtype=int)
    for points in guns.points().values():
        for gun in (h for h in points if h.kind in (cp.BEAM, cp.TURRET)):
            beam = gun.params["weapon"] == guns.LASER
            for turn in (turned(t) for t in (0.0, 120.0, 240.0)):
                up = turn @ np.array(gun.forward if beam else gun.up)
                at = turn @ np.array(gun.position) + (0.0 if beam else guns.PIN[1]) * up
                way = (places - at) / np.linalg.norm(places - at, axis=1, keepdims=True)
                sees = way @ up > (0.0 if beam else np.sin(np.radians(guns.TILT_DEG[0])))
                start = at + 1.0 * up
                for body in bodies:
                    if sees.any():
                        sees[sees] = ~crosses(start, places[sees], body)
                bears += sees
                lasers += sees & beam
    return places, bears, lasers


def _box(berth: dict, wider: float = 0.0, longer: float = 0.0) -> tuple[np.ndarray, np.ndarray]:
    """A berth's planes, ``wider`` to all sides and ``longer`` outward."""
    out, up = np.array(berth["out"]), np.array(berth["up"])
    ways = np.array([out, np.cross(out, up), up])
    normals = np.concatenate([ways, -ways])
    return normals, normals @ np.array(berth["at"]) + np.tile(berth["half_m"], 2) + wider + np.array([longer, 0.0, 0.0, 0.0, 0.0, 0.0])


def in_berths(places: np.ndarray, wider: float = 0.0, longer: float = 0.0) -> np.ndarray:
    boxes = [_box(b, wider, longer) for b in loadout.read()["hulls"][jadul.ASSET_ID]["berths"]]
    return np.any([((places @ n.T - d) <= 0.0).all(axis=1) for n, d in boxes], axis=0)


class SolidsTests(unittest.TestCase):
    """The blocks the station is drawn from."""

    def test_a_stepped_mass_is_closed_and_draws_nothing_between_its_cells(self) -> None:
        steps = Steps((0.0, 50.0, 90.0, 160.0), (-10.0, -40.0, -30.0), (-100.0, -160.0, -70.0), 20.0)
        heap = Heap()
        steps.draw(heap, "side", "under")
        tris = heap.shells()
        self.assertAlmostEqual(signed_volume(tris), 40.0 * (50 * 90 + 40 * 120 + 70 * 40), delta=1e-6)
        edges = np.round(np.concatenate([tris[:, [0, 1]], tris[:, [1, 2]], tris[:, [2, 0]]]), 3)
        forth, back = ({tuple(e.reshape(-1)) for e in way} for way in (edges, edges[:, ::-1]))
        self.assertEqual(forth, back, "every edge is shared by two faces, once each way")

    def test_only_faces_wholly_inside_another_solid_are_left_out(self) -> None:
        box = Heap()
        box.block((0.0, 0.0, 0.0), (10.0, 10.0, 10.0), "a")
        inside, across = Heap(), Heap()
        inside.block((2.0, 2.0, 2.0), (8.0, 8.0, 8.0), "a")
        across.block((5.0, 5.0, 5.0), (15.0, 8.0, 8.0), "a")
        self.assertTrue(shut_in(inside.shells(), box.solids).all())
        gone = shut_in(across.shells(), box.solids)
        self.assertEqual(int(gone.sum()), 2, "the end inside, and none of the sides that come out")


class ShapeTests(unittest.TestCase):
    """The drawing itself, before any build."""

    def test_the_city_keeps_to_the_models_outline(self) -> None:
        tris = np.concatenate([hull.arm_heaps()[name].shells() for name in ("city_in", "city_out")])
        points = tris.reshape(-1, 3)
        for s in np.arange(150.0, 1600.0, 50.0):
            near = np.abs(-points[:, 2] - s) < 60.0
            low, model = float(points[near, 1].min()), min(arm.depth(s - 60.0), arm.depth(s), arm.depth(s + 60.0))
            self.assertGreater(low, model - 75.0, f"no block hangs far below the model's at {s:.0f} m")
            self.assertLess(low, 0.72 * max(arm.depth(s - 60.0), arm.depth(s), arm.depth(s + 60.0)), f"the city reaches down at {s:.0f} m")

    def test_every_solid_of_the_arm_is_turned_outward(self) -> None:
        for name, heap in {**hull.arm_heaps(), **hull.middle_heaps()}.items():
            for body in heap.solids:
                self.assertGreater(signed_volume(body), 0.0, name)

    def test_the_three_arms_are_one_arm_turned(self) -> None:
        by_name = {m.name: m for m in jadul.modules()}
        for name in hull.arm_heaps():
            ahead = by_name[f"{name}_ahead"]
            for word, turn in (("right", 120.0), ("left", 240.0)):
                np.testing.assert_allclose(by_name[f"{name}_{word}"].part.mesh.vertices, ahead.part.mesh.vertices @ turned(turn).T, atol=1e-6)

    def test_a_docked_gquan_lies_inside_its_berth(self) -> None:
        berths = loadout.read()["hulls"][jadul.ASSET_ID]["berths"]
        self.assertEqual(len(berths), 3)
        gquan = np.array([(s, t, w) for s in (arm.END_M + 4.0, arm.END_M + 1204.0) for t in (-377.2, 377.2) for w in (-95.0, 75.0)])
        for berth, turn in zip(berths, (0.0, 120.0, 240.0), strict=True):
            out, up = np.array(berth["out"]), np.array(berth["up"])
            np.testing.assert_allclose(out, turned(turn) @ (0.0, 0.0, -1.0), atol=1e-5)
            off = place(gquan) @ turned(turn).T - np.array(berth["at"])
            for way, half in zip((out, np.cross(out, up), up), berth["half_m"], strict=True):
                self.assertLess(float(np.abs(off @ way).max()), half)

    def test_the_guns_cover_the_whole_station(self) -> None:
        """Wherever an attacker stands, close under the city, in an empty berth or far off, several mounts have it in their arc past the station.
        With a ship docked at every arm only the space right against a berth, and a short way behind it, may be hidden from them all."""
        for off_m, least, docked in ((900.0, 2, False), (2000.0, 2, False), (3000.0, 3, False), (900.0, 2, True), (2000.0, 2, True), (3000.0, 3, True)):
            places, bears, lasers = cover(off_m, docked)
            clear = ~(docked & in_berths(places, wider=40.0, longer=900.0))
            places, bears, lasers = places[clear], bears[clear], lasers[clear]
            where = f"{off_m:.0f} m off, {'a ship at each arm' if docked else 'no ship docked'}, at"
            self.assertGreater(len(places), 150)
            self.assertGreaterEqual(int(bears.min()), least, f"{where} {places[int(bears.argmin())].round()}")
            self.assertGreaterEqual(int(lasers.min()), 1, f"{where} {places[int(lasers.argmin())].round()}")
            for low, name in ((-np.inf, "above and below"), (0.0, "above")):
                self.assertGreaterEqual(float(np.median(bears[places[:, 1] > low])), 6.0, name)

    def test_a_pods_eyes_and_turrets_look_all_round_but_through_their_own_arm(self) -> None:
        for side, sign in (("right", 1.0), ("left", -1.0)):
            eyes = [h for name in ("high", "low") for h in guns.points()[f"laser_{side}_{name}"]]
            ways = np.random.default_rng(1).normal(size=(4000, 3))
            ways /= np.linalg.norm(ways, axis=1, keepdims=True)
            seen = np.any([ways @ h.forward > 0.0 for h in eyes], axis=0)
            self.assertLess(float((ways[~seen] @ (sign, 0.0, 0.0)).max()), 0.0, "only what lies inboard is out of both eyes' sight")


class BuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / jadul.ASSET_ID
        jadul.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.mesh = cls.manifest["pieces"][cap.HULL_PIECE]["mesh"]
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))
        cls.tris = glb_triangles(cls.dir / cls.mesh["file"])

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def test_size_sections_and_collision(self) -> None:
        manifest_io.validate_manifest(self.manifest)
        points = self.tris.reshape(-1, 3)
        tips = [points[(points @ way > 1640.0)] for way in (turned(t) @ (0.0, 0.0, -1.0) for t in (0.0, 120.0, 240.0))]
        apart = max(float(np.linalg.norm(a[:, None] - b[None], axis=2).max()) for a, b in ((tips[0][::7], tips[1][::7]), (tips[1][::7], tips[2][::7])))
        self.assertAlmostEqual(apart, jadul.SPAN_M, delta=40.0)
        self.assertAlmostEqual(float(points[:, 1].max()), middle.TOP_M, delta=1.0)
        self.assertEqual(sorted(s["name"] for s in self.manifest["sections"]), sorted(s.name for s in jadul.SECTIONS))
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.manifest["sections"]), 1.0, places=9)
        self.assertEqual({s["name"] for s in self.manifest["sections"] if s.get("blast_energy_j", 0.0) > 0.0}, {"core"})
        self.assertGreater(self.manifest["collision"]["coverage"]["covered"], 0.98)

    def test_its_guns_are_the_loadouts_and_stand_on_their_seats(self) -> None:
        self.assertEqual(loadout.problems(self.hp, loadout.read(), jadul.ASSET_ID), [])
        weapons = self.hp["weapons"]
        self.assertEqual({(w["weapon"], w["kind"]) for w in weapons}, {("narn_heavy_laser", "beam"), ("narn_twin_particle", "turret")})
        self.assertEqual({w["rig"] for w in weapons if w["kind"] == "turret"}, {guns.TURRET_ID})
        self.assertEqual(hull_gates.mounts_off_seats(self.hp), [])
        self.assertEqual(hull_gates.doubled_seats(self.hp), [])

    def test_a_turrets_barrels_clear_the_hull_at_every_bearing(self) -> None:
        """Level and dipped as low as they go, all the way round, from the housing to the muzzle."""
        reach, corners = -guns.MUZZLE_Z, self.tris.reshape(-1, 3)
        shapes = [s for m in jadul.modules() for s in m.shapes]
        for w in (w for w in self.hp["weapons"] if w["kind"] == "turret" and w["name"].endswith("_ahead")):
            seat, up, ahead = (np.array(w[k]) for k in ("position", "up", "forward"))
            near = [s for s in shapes if s.distance(seat[None])[0] < reach + 5.0]
            side = np.cross(ahead, up)
            for bearing in np.radians(np.arange(0, 360, 10)):
                way = np.cos(bearing) * ahead + np.sin(bearing) * side
                for tilt in np.radians((guns.TILT_DEG[0], 0.0)):
                    line = seat + guns.PIN[1] * up + np.linspace(16.0, reach, 8)[:, None] * (np.cos(tilt) * way + np.sin(tilt) * up)
                    for s in near:
                        self.assertGreater(float(s.distance(line).min()), 1.5, f"{w['name']} at {np.degrees(bearing):.0f} degrees meets {s.name}")
        self.assertGreater(len(corners), 0)

    def test_the_lights_blink_on_the_highest_mast_and_ring_the_arms_and_the_bottom(self) -> None:
        lights = {light["name"]: light for light in self.hp["lights"]}
        blinking = [n for n, light in lights.items() if light.get("blink")]
        self.assertEqual(sorted(blinking), ["beacon", "beacon_core"])
        self.assertGreater(lights["beacon"]["position"][1], middle.TOP_M)
        steady = [light for n, light in lights.items() if n not in blinking]
        for word in ("ahead", "right", "left"):
            mine = [light for light in steady if light["name"].endswith(word) and light["name"].startswith("nav_") and "tower" not in light["name"]]
            self.assertEqual(sorted(light["colour"][0] > 2.0 * light["colour"][2] for light in mine), [False] * 6 + [True] * 4, "red and white")
        self.assertGreaterEqual(sum(light["position"][1] < -1000.0 for light in steady), 8, "and along the bottom")

    def test_inside_the_capital_budget_with_a_far_mesh_that_holds(self) -> None:
        budget = self.manifest["budget"]
        self.assertEqual(over_budget(jadul.SHIP_CLASS, budget["triangles"], texture_mb([jadul.ATLAS_PX], 1024, 0, [jadul.ATLAS_PX]), low_set_mb([jadul.ATLAS_PX], 1024, 0, [jadul.ATLAS_PX])), [])
        assert_far_mesh_holds(self, self.dir, self.mesh, self.hp["length_m"])

    def test_the_walls_at_the_cuts_stand_inside_the_hull(self) -> None:
        for where, area in hull_gates.walls_in_the_open(self.dir, hull.shells()).items():
            self.assertLess(area, 1.0, where)

    def test_the_files_the_game_draws_do_not_flicker(self) -> None:
        near = [("file", soup(self.tris))]
        far = [(lod["file"], soup(glb_triangles(self.dir / lod["file"]))) for lod in self.mesh["lods"]]
        self.assertEqual(hull_gates.flicker_scan({"LOD0": near, "far": far}), {"LOD0": [], "far": []})


if __name__ == "__main__":
    unittest.main()
