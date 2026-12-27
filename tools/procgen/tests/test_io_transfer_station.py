"""``io_transfer_station`` (400 m across its ring): the transfer station at Io on the capital framework (docs/assets-capital/ships/io_transfer_station.md):
its outline against the source model's measurements, a turning part clear of the still one, a bay the craft it names fit into, a door that shuts
its opening, its lights, the class budget and the far mesh."""

from __future__ import annotations

import json
import math
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import io_transfer_station as station
from tools.procgen.core import capital as cap
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Material, Mesh
from tools.procgen.parts import io_station_back as back
from tools.procgen.parts import io_station_bay as bay
from tools.procgen.parts import io_station_door as door
from tools.procgen.parts import io_station_hub as hub
from tools.procgen.parts import io_station_ring as ring
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds, glb_triangles
from tools.refview import hull_gates

TEST_OPTIONS = {"atlas_px": 1024, "detail_px": 128, "spacing": 8.0, "cover_spacing": 8.0, "torn_metal": False}
LIT = ("window", "lamp", "glow")  # panes a hand's breadth over their wall: no part of the closed hull


def soup(tris: np.ndarray) -> Mesh:
    """Triangles as a mesh the scans read."""
    return Mesh(tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), np.zeros(len(tris), dtype=int), (Material("gray", (0.5, 0.5, 0.5)),))


def triangles(module, panes: bool = True) -> np.ndarray:  # noqa: ANN001 - a capital Module
    mesh = module.part.mesh
    faces = np.asarray(mesh.faces)
    if not panes:
        faces = faces[np.array([not any(word in m.name for word in LIT) for m in mesh.materials])[mesh.face_material]]
    return np.asarray(mesh.vertices)[faces]


def on_ring(module) -> bool:  # noqa: ANN001
    return module.section.startswith("ring_")


class ShapeTests(unittest.TestCase):
    """The drawing itself, before any build."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.modules = station.modules()
        cls.still = [m for m in cls.modules if not on_ring(m)]
        cls.turning = [m for m in cls.modules if on_ring(m)]

    def test_the_ring_has_the_models_section_front_and_back(self) -> None:
        points = np.concatenate([triangles(m) for m in self.turning if m.name.startswith("quarter")]).reshape(-1, 3)
        r = np.sqrt(points[:, 0] ** 2 + points[:, 1] ** 2)
        self.assertAlmostEqual(float(r.min()), ring.MODEL["ring"]["crest"][0], delta=0.8)
        self.assertAlmostEqual(float(points[:, 2].min()), ring.MODEL["ring"]["front_z"], delta=0.8)
        self.assertAlmostEqual(float(points[:, 2].max()), -ring.MODEL["ring"]["front_z"], delta=0.8)
        self.assertLess(float(r.max()), ring.RIM_R + 6.0, "the towers are low")

    def test_the_six_thrusters_stand_where_the_model_has_them(self) -> None:
        lamps = [h for m in self.turning for h in m.hardpoints if h.name.startswith("thruster_")]
        self.assertEqual(len(lamps), 6)
        places = sorted(math.degrees(math.atan2(h.position[1], h.position[0])) % 360.0 for h in lamps)
        np.testing.assert_allclose(places, sorted(ring.MODEL["fittings"]["deg"]), atol=0.5)

    def test_nothing_still_stands_in_the_turning_parts_way(self) -> None:
        inside = lambda p: np.where(ring.swept(p), 1.0, -1.0)  # noqa: E731
        parts = [(m.name, m.section, triangles(m)) for m in self.modules]
        self.assertEqual(hull_gates.rotor_strays(parts, [ring.section_name(k) for k in range(4)], inside), [])
        corners = np.concatenate([s.corners() for m in self.still for s in m.shapes])
        self.assertFalse(bool((np.sqrt((corners[:, :2] ** 2).sum(axis=1)) > ring.CREST_R - 13.0).any()), "nor any of its collision")

    def test_each_half_is_one_closed_hull_without_flicker(self) -> None:
        for name, mine in (("still", self.still), ("turning", self.turning)):
            loose = [i for i in hull_gates.one_hull([triangles(m, panes=False) for m in mine]) if i[0] > 0.25]
            self.assertEqual(loose, [], f"{name}: nothing floats")
            self.assertEqual(hull_gates.flicker_scan({name: [(m.name, m.part.mesh) for m in mine]}), {name: []})
        self.assertEqual(hull_gates.bleed_scan([(m.name, m.part.mesh) for m in self.modules]), [])

    def test_the_craft_the_berths_name_pass_the_door_and_lie_free_in_the_hall(self) -> None:
        self.assertEqual(bay.CRAFT, ("ea_shuttle", "ea_survey_shuttle"))
        walls = [s for m in self.still if m.section == "bay" for s in m.shapes if not s.name.startswith("drum")]
        carry = bay.DECK_Y + bay.CARRY_M
        for k, (wide, tall, long) in enumerate(bay.CRAFT_M):
            other = 1 - k
            size, x = np.array(bay.CRAFT_M[other]), bay.ACROSS_M[other]
            low = np.array([x - 0.5 * size[0], bay.DECK_Y, bay.DOOR_Z + bay.RUN_M[other] - 0.5 * size[2]])
            parked = (low, low + size)  # a craft on the other platform
            box = np.array([(x, y, z) for x in np.linspace(-0.5, 0.5, 9) for y in np.linspace(0.0, 1.0, 9) for z in np.linspace(-0.5, 0.5, 17)]) * (wide, tall, long)
            rest = bay.DOOR_Z + bay.RUN_M[k]
            way = [(0.0, carry, z) for z in np.linspace(bay.DOOR_Z - 0.6 * long, rest, 30)]  # in along the middle
            way += [(x, carry, rest) for x in np.linspace(0.0, bay.ACROSS_M[k], 12)]  # sideways over its platform
            way += [(bay.ACROSS_M[k], y, rest) for y in np.linspace(carry, bay.DECK_Y + 0.15, 8)]  # down
            for place in way:
                at = np.array(place) + box
                what = f"{bay.CRAFT[k]} at {np.round(place, 1)}"
                self.assertGreater(min(float(s.distance(at).min()) for s in walls), 0.05, what)
                self.assertFalse(((at > parked[0]) & (at < parked[1])).all(axis=1).any(), f"{what}: the parked craft")

    def test_the_platforms_stand_straight_and_side_by_side(self) -> None:
        params = bay.bay_params()
        self.assertEqual(params["berth_across_m"], list(bay.ACROSS_M))
        self.assertNotIn("berth_fan_deg", params)
        self.assertEqual(bay.ACROSS_M[0], -bay.ACROSS_M[1])
        for k, ((wide, tall, _long), up) in enumerate(zip(bay.CRAFT_M, params["berth_height_m"], strict=True)):
            self.assertAlmostEqual(up - 0.5 * tall, bay.DECK_Y, places=3, msg="it rests on its platform")
            self.assertGreater(abs(bay.ACROSS_M[k]) - 0.5 * wide, 0.5 * bay.CRAFT_M[1 - k][0], "clear of the other one coming in")

    def test_the_door_shuts_the_opening_and_clears_it_open(self) -> None:
        leaves = {name: triangles(door.leaf(name).module(name, "bay", station.spec().style.style)) for name in door.LEAVES}
        for x, y in ((0.0, 0.0), (-13.0, 6.0), (9.0, -10.5), (3.3, 1.2), (14.5, -1.0)):
            hit = 0
            for tris in leaves.values():
                a, b, c = (tris[:, i, :2] - (x, y) for i in range(3))
                cross = lambda p, q: p[:, 0] * q[:, 1] - p[:, 1] * q[:, 0]  # noqa: E731
                s = np.stack([cross(a, b), cross(b, c), cross(c, a)])
                hit += int(((s > 1e-9).all(axis=0) | (s < -1e-9).all(axis=0)).sum())
            self.assertGreaterEqual(hit, 2, f"shut at {x}, {y}: a face ahead and one astern")
        self.assertGreaterEqual(float(leaves["upper"][:, :, 1].min()) + door.OPEN_M, bay.OPENING[1], "wide open")
        self.assertLessEqual(float(leaves["upper"][:, :, 1].max()) + door.OPEN_M, bay.HOUSING[1], "and wholly in its collar")


def _leaves_by_the_opening(at, way, hall) -> bool:
    """Whether a ray from ``at`` along ``way`` goes out through the opening, which is taller than the hall behind it."""
    x, y, _z = np.array(at) + np.array(way) * ((hall["exit"][2] - at[2]) / way[2])
    return way[2] < 0.0 and abs(x) <= bay.OPENING[0] and abs(y) <= bay.OPENING[1]


class BuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / station.ASSET_ID
        station.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.mesh = {name: cls.manifest["pieces"][name]["mesh"] for name in (cap.HULL_PIECE, station.RING_PIECE)}
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))
        cls.outer = glb_triangles(cls.dir / cls.mesh[cap.HULL_PIECE]["file"])

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def test_size_sections_and_collision(self) -> None:
        manifest_io.validate_manifest(self.manifest)
        self.assertAlmostEqual(self.manifest["dimensions_m"]["span"], station.RING_M + 22.7, delta=1.0)
        self.assertAlmostEqual(self.manifest["dimensions_m"]["length"], back.END_Z - bay.MOUTH_Z, delta=1.0)
        self.assertEqual(sorted(s["name"] for s in self.manifest["sections"]), sorted(s.name for s in station.SECTIONS))
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.manifest["sections"]), 1.0, places=9)
        cover = self.manifest["collision"]["coverage"]
        self.assertGreater(cover["covered"], 0.98)
        self.assertGreater(cover["within_reach"], 0.99)

    def test_the_ring_turns_once_in_66_seconds_about_the_axis(self) -> None:
        piece = self.manifest["pieces"][station.RING_PIECE]
        self.assertAlmostEqual(2.0 * math.pi / abs(piece["spin_rad_s"]), 66.0, places=6)
        self.assertLess(piece["spin_rad_s"], 0.0, "counterclockwise to one who looks into the mouth")
        self.assertEqual((piece["pivot"], piece["axis"]), ([0.0, 0.0, 0.0], [0.0, 0.0, 1.0]))

    def test_it_is_unarmed_and_has_no_drive(self) -> None:
        self.assertEqual(loadout.problems(self.hp, loadout.read(), station.ASSET_ID), [])
        self.assertEqual((self.hp["weapons"], self.hp["engines"]), ([], []))

    def test_the_bays_hall_is_deep_clear_and_closed(self) -> None:
        (hall,) = self.hp["bays"]
        self.assertEqual((hall["name"], hall["berth_craft"], hall["visitors"]), (bay.NAME, list(bay.CRAFT), True))
        inner = glb_triangles(self.dir / f"{station.ASSET_ID}_interior.glb")
        self.assertEqual(hull_gates.hall_strays(self.outer, hall), 0)
        self.assertGreater(hull_gates.hall_depth(np.concatenate([self.outer, inner]), hall), 60.0)
        gaps = [(at, way) for at, way in hull_gates.hall_leaks(np.concatenate([self.outer, inner]), hall) if not _leaves_by_the_opening(at, way, hall)]
        self.assertEqual(gaps, [], "space seen through the hall's walls")

    def test_the_door_has_two_leaves_that_part(self) -> None:
        (leaf_door,) = self.hp["doors"]
        self.assertEqual((leaf_door["name"], leaf_door["section"], leaf_door["leaves"]), (f"{bay.NAME}_door", "bay", True))
        ends = [plate["way"][-1][1][1] for plate in leaf_door["plates"]]
        self.assertGreater(ends[0], bay.OPENING[1])
        self.assertEqual(ends[0], -ends[1])
        for plate in leaf_door["plates"]:
            self.assertTrue((self.dir / plate["file"]).is_file(), plate["file"])

    def test_its_lights(self) -> None:
        lights = {light["name"]: light for light in self.hp["lights"]}
        self.assertEqual(sorted(n for n, light in lights.items() if light.get("blink")), ["aft_light", "mast_light"])
        work = [light for n, light in lights.items() if n.startswith("thruster_")]
        self.assertEqual({light["section"][:5] for light in work}, {"ring_"}, "they turn with the ring")
        self.assertTrue(lights[f"{bay.NAME}_light"]["steady"])

    def test_inside_the_capital_budget_with_far_meshes_that_hold(self) -> None:
        budget, px, bands = self.manifest["budget"], [station.ATLAS_PX] * 2, [station.ATLAS_PX, station.ATLAS_PX // 2]
        self.assertEqual(over_budget(station.SHIP_CLASS, budget["triangles"], texture_mb(px, 1024, 0, bands), low_set_mb(px, 1024, 0, bands)), [])
        for mesh in self.mesh.values():
            assert_far_mesh_holds(self, self.dir, mesh, self.hp["length_m"])
            for lod in mesh["lods"]:
                self.assertEqual(hull_gates.flicker_scan({"far": [(lod["file"], soup(glb_triangles(self.dir / lod["file"])))]}), {"far": []})


class SourceTests(unittest.TestCase):
    def test_the_middle_is_a_tenth_smaller_than_the_models(self) -> None:
        self.assertAlmostEqual(hub.SHARE, 0.88, delta=0.03)


if __name__ == "__main__":
    unittest.main()
