"""``centauri_station`` (530 m across): the civilian station on the capital framework, drawn with its source model's own shells (under
Git LFS; docs/assets-capital/ships/centauri_station.md). The repaired shells, the size, the sections, an unarmed hull, collision that
hugs the parts, no two faces in one plane, no open skin, windows and rails with sizes in meters, one paint above and below, and the class budget."""

from __future__ import annotations

import json
import tempfile
import unittest
from collections import Counter
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS, NEEDS_SOURCE
from tools.procgen.assets import centauri_station as station
from tools.procgen.core import capital as cap
from tools.procgen.core import open_skin, stl_clean
from tools.procgen.core.context import BuildContext
from tools.procgen.parts import capital as cp
from tools.procgen.parts import centauri_station_hull as hull
from tools.procgen.parts import centauri_station_source as source
from tools.procgen.tests.budget_table import read_budgets
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds
from tools.refview import hull_gates

TEST_OPTIONS = {"atlas_px": 2048, "detail_px": 128, "spacing": 5.0}


class StationSource(unittest.TestCase):
    def test_every_shell_is_closed_and_named(self) -> None:
        count = Counter(name for name, _ in source.shells())
        self.assertEqual(sum(count.values()), 611)
        self.assertEqual((count["plate"], count["core"], count["foot"], count["platform"], count["mast"], count["antenna"]), (8, 2, 2, 8, 12, 16))
        self.assertEqual([n for n, t in hull.shells() if stl_clean.inspect(t).open_edges], [])

    def test_its_size(self) -> None:
        p = np.concatenate([t for _, t in source.shells()]).reshape(-1, 3)
        across, tall, deep = np.ptp(p, axis=0)
        self.assertAlmostEqual(across, 530.0, delta=1.0)
        self.assertAlmostEqual(deep, 530.0, delta=1.0)
        self.assertAlmostEqual(tall, 861.4, delta=1.0)

    def test_a_file_lfs_has_not_fetched_is_named(self) -> None:
        self.assertEqual(source.missing(), "", "the model is in git under LFS: CI's jobs fetch it")
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "model.stl"
            self.assertIn("not on this machine", source.missing(path))
            path.write_bytes(source.LFS_POINTER + b"v1\n")
            self.assertIn("git lfs pull", source.missing(path))


class StationLayout(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.modules = {m.name: m for m in station.modules()}

    def test_the_framework_takes_it_and_it_is_registered(self) -> None:
        self.assertEqual(cap.problems(station.spec()), [])
        self.assertIn(station.ASSET_ID, ASSETS)
        self.assertIs(NEEDS_SOURCE[station.ASSET_ID], station.missing)
        self.assertLessEqual(sum(len(m.part.mesh.faces) for m in self.modules.values()), read_budgets()["cruiser"].triangles)

    def test_it_is_unarmed_and_has_no_engine(self) -> None:
        kinds = {h.kind for m in self.modules.values() for h in m.hardpoints}
        self.assertEqual(kinds, {cp.LIGHT})

    def test_no_collision_shape_stands_far_out_of_its_part(self) -> None:
        for m in self.modules.values():
            low, high = m.part.mesh.bounds()
            for shape in m.shapes:
                a, b = shape.bounds()
                self.assertTrue(bool((a > low - 2.0).all() and (b < high + 2.0).all()), shape.name)

    def test_the_plates_wear_one_paint_above_and_below(self) -> None:
        paints = {tuple(mat.name for mat in self.modules[f"{s}_plate"].part.mesh.materials) for s in ("upper_fore", "upper_aft", "lower_fore", "lower_aft")}
        self.assertEqual(len(paints), 1)

    def test_the_windows_have_their_own_size_and_every_side_has_some(self) -> None:
        panes = hull.windows()
        size = np.stack([np.linalg.norm(panes[:, 1] - panes[:, 0], axis=1), np.linalg.norm(panes[:, 2] - panes[:, 1], axis=1)], axis=1)
        np.testing.assert_allclose(size, np.tile(hull.WINDOW_M, (len(panes), 1)), atol=1e-6)
        middle = panes.mean(axis=1) - (0.0, 0.0, source.MIDDLE_Z)
        for out in ((0, 0, -1), (1, 0, 0), (0, 0, 1), (-1, 0, 0)):
            self.assertGreater(int((middle @ np.array(out, dtype=float) > 200.0).sum()), 200, out)

    def test_the_plates_corner_strips_are_painted_and_narrow(self) -> None:
        for section in ("upper_fore", "upper_aft", "lower_fore", "lower_aft"):
            strip, plate = self.modules[f"{section}_strips"].part.mesh, self.modules[f"{section}_plate"].part.mesh
            self.assertEqual({m.name for m in strip.materials}, {"cs_edge"})
            share = strip.area() / plate.area()
            self.assertTrue(0.01 < share < 0.05, f"{section}: {share}")

    def test_the_belts_machinery_is_closed_and_clear_of_the_windows(self) -> None:
        panes = hull.windows()
        low, high = panes.min(axis=1), panes.max(axis=1)
        sides: Counter[tuple[int, int]] = Counter()
        for _, quads in hull.belt_fittings():
            self.assertEqual(stl_clean.inspect(np.concatenate([quads[:, [0, 1, 2]], quads[:, [0, 2, 3]]])).open_edges, 0)
            p = quads.reshape(-1, 3)
            self.assertFalse(bool(((low < p.max(axis=0)) & (high > p.min(axis=0))).all(axis=1).any()), "a piece over a window")
            x, _, z = p.mean(axis=0) - (0.0, 0.0, source.MIDDLE_Z)
            sides[(int(np.sign(x)) if abs(x) > abs(z) else 0, int(np.sign(z)) if abs(z) >= abs(x) else 0)] += 1
        self.assertEqual(len(sides), 4)
        self.assertGreater(min(sides.values()), 40)

    def test_no_two_pieces_can_flicker(self) -> None:
        self.assertEqual(hull_gates.flicker_scan({"LOD0": [(name, m.part.mesh) for name, m in self.modules.items()]})["LOD0"], [])

    def test_the_small_machinery_is_closed_and_every_channel_has_its_own(self) -> None:
        sides: dict[tuple[bool, int], int] = {}
        for _, quads in hull.fittings():
            tris = np.concatenate([quads[:, [0, 1, 2]], quads[:, [0, 2, 3]]])
            x, y, z = tris.reshape(-1, 3).mean(axis=0) - (0.0, 0.0, source.MIDDLE_Z)
            self.assertEqual(stl_clean.inspect(tris).open_edges, 0)
            self.assertGreater(float(np.einsum("ij,ij->", tris[:, 0] - (x, y, z + source.MIDDLE_Z), np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]))), 0.0)
            self.assertLess(min(abs(x), abs(z)), hull.CHANNEL_HALF_M, "between two plates")
            side = (y > 0.0, int(np.argmax([-z, x, z, -x])))
            sides[side] = sides.get(side, 0) + 1
        self.assertEqual(len(sides), 8)
        self.assertGreater(min(sides.values()), 40)


class StationBuild(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / station.ASSET_ID
        station.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))
        cls.manifest = json.loads((cls.dir / "manifest.json").read_text(encoding="utf-8"))
        cls.points = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def test_every_section_has_its_collision(self) -> None:
        self.assertEqual({s["name"] for s in self.manifest["sections"]}, set(hull.SECTIONS))
        self.assertEqual({p["name"] for p in self.manifest["collision"]["pieces"] if p["shapes"]}, set(hull.SECTIONS))

    def test_nothing_is_seen_through_near_or_far(self) -> None:
        self.assertEqual({level: [str(p) for p in places[:4]] for level, places in open_skin.built_open(self.dir).items() if places}, {})

    def test_the_far_mesh_holds(self) -> None:
        assert_far_mesh_holds(self, self.dir, self.manifest["pieces"]["hull"]["mesh"], self.points["length_m"])
        far = self.manifest["pieces"]["hull"]["mesh"]["lods"][0]
        self.assertAlmostEqual(far["aabb_max"][1] - far["aabb_min"][1], self.points["height_m"], delta=8.0, msg="its masts are as long far away")


if __name__ == "__main__":
    unittest.main()
