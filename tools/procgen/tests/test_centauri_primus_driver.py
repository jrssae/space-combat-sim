"""``centauri_primus_driver`` as built: files, size, the driver as a piece and a section of its own, six turrets, collision coverage, the way in
to the docking bay with the driver under it, the class budget, no flicker, and what the game reads. Before the build:
``test_centauri_primus_driver_layout.py``."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import centauri_primus as primus
from tools.procgen.assets import centauri_primus_driver as ship
from tools.procgen.core import capital as cap
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.core.context import BuildContext
from tools.procgen.parts import centauri_primus_driver as driver
from tools.procgen.parts import centauri_primus_hull as hull
from tools.procgen.tests import convex_gap as cg
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds, glb_triangles
from tools.procgen.tests.test_centauri_primus import CRAFT_DIR, OFF_LANE, SECTIONS, TEST_OPTIONS, soup
from tools.refview import hull_gates

LENGTH_M, SPAN_M, HEIGHT_M = 1670.0, 935.1, 299.3  # the plain Primus's box: the driver stays inside it


class PrimusDriverBuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / ship.ASSET_ID
        cls.out = ship.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))
        cls.offset = np.array(cls.manifest["centroid_offset"])

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def test_built_and_covered(self) -> None:
        self.assertEqual(self.out.warnings, (), "the collision covers the hull")
        manifest_io.validate_manifest(self.manifest)
        cover = self.manifest["collision"]["coverage"]
        self.assertEqual((cover["covered"], cover["within_reach"]), (1.0, 1.0))
        self.assertLessEqual(max(len(p["shapes"]) for p in self.manifest["collision"]["pieces"]), 64, "the capital standard of 64 shapes a section")

    def test_the_primuss_size_and_frame(self) -> None:
        dims = self.manifest["dimensions_m"]
        for key, want in (("length", LENGTH_M), ("span", SPAN_M), ("height", HEIGHT_M)):
            self.assertAlmostEqual(dims[key], want, delta=1.0, msg=key)
        np.testing.assert_allclose(self.offset, (0.0, *ship.ORIGIN), atol=0.01, err_msg="what is written about the Primus's body holds for this one")

    def test_the_driver_is_a_piece_that_stands_still_and_can_come_off(self) -> None:
        self.assertEqual(sorted(self.manifest["pieces"]), sorted([cap.HULL_PIECE, driver.PIECE]))
        piece = self.manifest["pieces"][driver.PIECE]
        self.assertTrue(piece["fixed"])
        self.assertEqual(piece["spin_rad_s"], 0.0)
        self.assertIn(driver.SECTION, [c["name"] for c in self.hp["chunks"]], "it drifts off as a chunk of its own")
        sections = {s["name"]: s["hull_share"] for s in self.manifest["sections"]}
        self.assertEqual(sorted(sections), sorted([*SECTIONS, driver.SECTION]))
        self.assertAlmostEqual(sum(sections.values()), 1.0, places=9)

    def test_six_turrets_on_their_seats(self) -> None:
        self.assertEqual(len(self.hp["weapons"]), 6)
        self.assertEqual([w["name"] for w in self.hp["weapons"] if "small_low" in w["name"]], [])
        self.assertEqual(hull_gates.mounts_off_seats(self.hp), [])
        self.assertEqual(hull_gates.doubled_seats(self.hp), [])

    def _driver_shapes(self) -> list[tuple[str, np.ndarray]]:
        """The driver's collision shapes in the body frame: a piece's own are about its pivot."""
        pivot = np.array(self.manifest["pieces"][driver.PIECE]["pivot"])
        found = [s for p in self.manifest["collision"]["pieces"] if p["name"] == driver.SECTION for s in p["shapes"]]
        self.assertTrue(found)
        return [(s["name"], cg.shape_points(s) + pivot) for s in found]

    def test_both_craft_still_fly_in_over_the_driver(self) -> None:
        shapes = self._driver_shapes()
        lane, bay = cg.Body(*zip(*shapes, strict=True)), self.hp["bays"][0]
        for k, berth in enumerate(hull.BAY_BERTHS):
            path = CRAFT_DIR / berth.craft / "hardpoints.json"
            if not path.exists():
                self.skipTest(f"{berth.craft} is not built")
            craft = cg.craft_body(path)
            lo, hi = craft.bounds()
            at = np.array([bay["berth_across_m"][k], bay["berth_height_m"][k], hull.BAY_MOUTH_Z + bay["berth_run_m"][k]]) - self.offset
            way = np.array([0.0, 0.0, at[2] + self.offset[2] + 60.0])
            for off in ((0.0, 0.0, 0.0), *OFF_LANE):
                axes = cg.rolled(np.eye(3), off[2])
                there = craft.moved(axes, at - axes @ (0.5 * (lo + hi)) + (off[0], off[1], 0.0))
                room, pair = cg.gap(cg.Body(there.names, [np.concatenate([p, p - way]) for p in there.corners]), lane)
                self.assertGreaterEqual(room, 3.0, f"{berth.craft} {off}: {pair}")

    def test_what_the_game_reads_lies_on_the_built_hull(self) -> None:
        read = self.hp["mass_driver"]
        self.assertEqual((read["section"], read["piece"], len(read["lamps"])), (driver.SECTION, driver.PIECE, 16))
        points = np.concatenate([p for _name, p in self._driver_shapes()])
        lo, hi = points.min(axis=0), points.max(axis=0)
        for lamp in read["lamps"]:
            self.assertTrue(np.all(np.array(lamp["position"]) > lo - 2.0) and np.all(np.array(lamp["position"]) < hi + 2.0), lamp["name"])
        self.assertTrue(np.all(np.array(read["cradle"]) > lo) and np.all(np.array(read["cradle"]) < hi))

    def test_inside_the_capital_budget_with_a_low_set_and_a_far_mesh(self) -> None:
        budget, mesh = self.manifest["budget"], self.manifest["mesh"]
        self.assertEqual(budget["class"], "capital")
        atlases = [primus.ATLAS_PX, ship.DRIVER_ATLAS_PX]
        self.assertEqual(over_budget("capital", budget["triangles"], texture_mb(atlases, 1024), low_set_mb(atlases, 1024)), [])
        assert_far_mesh_holds(self, self.dir, mesh, self.hp["length_m"])

    def test_the_drivers_files_do_not_flicker(self) -> None:
        mesh = self.manifest["pieces"][driver.PIECE]["mesh"]
        self.assertEqual(hull_gates.flicker_scan({"driver": [("file", soup(glb_triangles(self.dir / mesh["file"])))]}), {"driver": []})


if __name__ == "__main__":
    unittest.main()
