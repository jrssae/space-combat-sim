"""``isa_victory`` (2 990 m): the Interstellar Alliance's destroyer on the capital framework, drawn with its source model's own faces (under
Git LFS; docs/assets-capital/ships/isa_victory.md), as built: size, sections, its beams, turrets and big gun to the loadout, the hangar
under the bow and its lining, three engines round its mass, the jump point, collision coverage, the class budget and its far mesh. The hull before it
is built is ``test_isa_victory_layout.py``'s: apart, so the two run side by side."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import isa_victory as victory
from tools.procgen.core import capital as cap
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.core.context import BuildContext
from tools.procgen.core.glb import read_glb
from tools.procgen.parts import isa_victory_bay as hangar
from tools.procgen.styles.isa_victory import SHEEN
from tools.procgen.tests import bay_interiors, crossing_checks
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds, glb_triangles
from tools.refview import hull_gates

TEST_OPTIONS = {"atlas_px": 2048, "detail_px": 128, "spacing": 10.0}
SIZE_M = {"length": 2990.0, "span": 1577.1, "height": 1474.5}  # the source model's box
AHEAD = ("beam_slit_r", "beam_slit_l", "beam_low_r", "beam_low_l", "big_gun")
TURN_ARM_M = 10.0  # how far the engines' middle may stand off the mass


class VictoryBuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / victory.ASSET_ID
        victory.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.mesh = cls.manifest["pieces"][cap.HULL_PIECE]["mesh"]
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))
        cls.weapons = {w["name"]: w for w in cls.hp["weapons"]}

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def test_built_and_covered(self) -> None:
        manifest_io.validate_manifest(self.manifest)
        cover = self.manifest["collision"]["coverage"]
        self.assertGreater(cover["covered"], 0.99, "the collision covers the hull")
        self.assertGreater(cover["within_reach"], 0.99, "and stands nowhere far off it")
        counts = [len(p["shapes"]) for p in self.manifest["collision"]["pieces"]]
        self.assertLessEqual(max(counts), victory.COLLISION.max_shapes)
        self.assertLessEqual(sum(counts), 160)

    def test_size_and_sections(self) -> None:
        for key, want in SIZE_M.items():
            self.assertAlmostEqual(self.manifest["dimensions_m"][key], want, delta=1.0, msg=key)
        self.assertEqual(len(self.manifest["sections"]), 15)
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.manifest["sections"]), 1.0, places=9)
        self.assertEqual([s["name"] for s in self.manifest["sections"] if s.get("blast_energy_j", 0.0) > 0.0], ["core"])
        self.assertEqual([s["name"] for s in self.mesh["sections"]], list(victory.HULL_SLICES))
        self.assertEqual(hull_gates.section_joins(self.mesh["sections"]), [])

    def test_the_guns_are_the_loadouts_and_every_turret_on_a_seat(self) -> None:
        self.assertEqual(loadout.problems(self.hp, json.loads(loadout.LOADOUTS.read_text(encoding="utf-8")), victory.ASSET_ID), [])
        kinds = [w["kind"] for w in self.weapons.values()]
        self.assertEqual((kinds.count("interceptor"), kinds.count("beam")), (15, 15 + 8 + 1))
        self.assertEqual(hull_gates.mounts_off_seats(self.hp, ("beam", "interceptor"), 0.1), [])
        self.assertEqual(hull_gates.mounts_on_marks(self.hp), [])

    def test_the_forward_beams_and_the_big_gun_cross_at_the_target(self) -> None:
        crossing_checks.check(self, self.dir, self.manifest, self.hp, AHEAD, ())

    def test_the_hall_is_drawn_inside_and_nothing_stands_in_it(self) -> None:
        offset = np.array(self.manifest["centroid_offset"])
        bay_interiors.check(self, self.dir, self.manifest, self.hp, 1, lambda points: hangar.indoors(points + offset))
        (bay,) = self.hp["bays"]
        self.assertEqual((bay["craft"], bay["capacity"], bay["berths"], bay["visitors"]), ("starfury_ally", 12, 8, True))
        self.assertEqual([bay["berth_craft"].count(c) for c in ("starfury_ally", "ea_atmo_shuttle", "")], [6, 1, 1], "six lanes, the Kestrel, and a visitor")
        self.assertEqual(sum(len(at) for at in bay["berth_stands"]), 12, "a place for every Starfury")
        self.assertEqual(hull_gates.hall_strays(glb_triangles(self.dir / self.mesh["file"]), bay), 0)

    def test_the_shut_door_can_be_left_out_of_every_drawing_of_the_hull(self) -> None:
        inner = [self.mesh["interior_file"], *(s["interior_file"] for s in self.mesh["sections"] if "interior_file" in s)]
        doors = {name: sum(len(p.indices) // 3 for p in read_glb(self.dir / name).primitives if p.material == "door") for name in inner}
        self.assertGreater(doors[inner[0]], 100, "the hull drawn whole")
        self.assertGreater(sum(doors[name] for name in inner[1:]), 100, "and in its sections")
        self.assertIn("door", [s["name"] for s in self.mesh["surfaces"]])

    def test_the_lining_is_there_in_its_parts_and_light(self) -> None:
        (bay,) = self.hp["bays"]
        parts = bay["fittings"]["parts"]
        self.assertEqual([p["part"] for p in parts], ["hall", "porch", "lane"])
        self.assertEqual([p["sunlit"] for p in parts], [False, False, True])
        faces = sum(len(glb_triangles(self.dir / p["file"])) for p in parts)
        self.assertTrue(1500 < faces < 6000, f"{faces} faces")

    def test_it_turns_about_its_mass_and_its_engines_push_through_it(self) -> None:
        mass = np.array(self.hp["center_of_mass"])
        self.assertLess(float(np.abs(mass).max()), 15.0, "the body frame's origin is the hull's middle: no point high over it")
        engines = self.hp["engines"]
        self.assertAlmostEqual(sum(e["share"] for e in engines), 1.0)
        middle = sum(e["share"] * np.array(e["position"]) for e in engines)
        self.assertLess(float(np.abs((middle - mass)[:2]).max()), TURN_ARM_M)

    def test_its_own_jump_point_stands_ahead_of_the_bow(self) -> None:
        self.assertAlmostEqual(self.manifest["aabb_min"][2] - self.hp["jump_point"]["position"][2], victory.JUMP_POINT.ahead_m, delta=1.0)

    def test_the_brushed_metal_is_on_every_level_without_a_tile(self) -> None:
        for entry in (self.mesh, *self.mesh["lods"]):
            worn = [s["sheen"] for s in entry["surfaces"] if "sheen" in s]
            self.assertTrue(worn)
            for sheen in worn:
                self.assertEqual((sheen["brush"], sheen["iri_strength"]), (SHEEN.brush, 0.0))
        self.assertFalse(any("detail" in key for key in self.manifest["files"]), "no hexagons")

    def test_inside_its_class_budget_with_a_far_mesh_that_holds(self) -> None:
        budget = self.manifest["budget"]
        self.assertEqual(budget["class"], "dreadnought")
        self.assertEqual(over_budget("dreadnought", budget["triangles"], texture_mb([victory.ATLAS_PX], 0), low_set_mb([victory.ATLAS_PX], 0)), [])
        assert_far_mesh_holds(self, self.dir, self.mesh, self.hp["length_m"])


if __name__ == "__main__":
    unittest.main()
