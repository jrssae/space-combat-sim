"""The pieces of a hull round its docking places (``dock_mesh``), which the target menu draws of a bay: the places the hardpoints give,
the cut, the files, the build hook, and every built hull's; and the one collar every docking collar shows."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen import build
from tools.procgen.assets import ASSETS, docking_collar
from tools.procgen.core import dock_mesh as dm
from tools.procgen.core import outline_mesh as om
from tools.procgen.core.context import AssetOutputs, BuildContext
from tools.procgen.core.glb import GlbPrimitive, write_glb
from tools.procgen.core.manifest import read_manifest, write_manifest

GENERATED = Path(__file__).resolve().parents[3] / "assets" / "generated"
BAY = {"name": "bay_r", "kind": "bay", "mouth_m": [20.0, 6.0], "depth_m": 30.0, "exit": [50.0, -1.0, 0.0], "forward": [1.0, 0.0, 0.0],
       "up": [0.0, 1.0, 0.0]}


def _box(lo: tuple[float, float, float], hi: tuple[float, float, float]) -> tuple[np.ndarray, np.ndarray]:
    corners = np.array([[(lo, hi)[i][0], (lo, hi)[j][1], (lo, hi)[k][2]] for i in (0, 1) for j in (0, 1) for k in (0, 1)], dtype=float)
    quads = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    return corners, np.array([t for a, b, c, d in quads for t in ((a, b, c), (a, c, d))], dtype=np.int64)


def _area(triangles: np.ndarray) -> float:
    a, b, c = triangles[:, 0], triangles[:, 1], triangles[:, 2]
    return float(np.linalg.norm(np.cross(b - a, c - a), axis=1).sum() * 0.5)


class Places(unittest.TestCase):
    def test_bays_and_cradles_are_places_and_launch_tubes_are_not(self) -> None:
        hardpoints = {"bays": [BAY, {**BAY, "name": "tube_1", "kind": "tube"}],
                      "cradles": [{"name": "rack_1", "craft": "raider", "position": [0, -5, 0], "forward": [0, 0, -1], "approach": [0, 1, 0]}]}
        bay, rack = dm.places(hardpoints)
        self.assertEqual((bay.name, rack.name), ("bay_r", "rack_1"))
        self.assertEqual(bay.at, (50.0, 0.0, 0.0), "the mouth's middle, a third of its height above the way out")
        self.assertEqual(bay.mouth_m, 20.0)
        self.assertEqual(rack.out, (0.0, -1.0, 0.0), "against the approach")
        self.assertEqual(rack.mouth_m, dm.CRADLE_M)
        self.assertEqual(list(dm.places({})), [])

    def test_the_frame_looks_in_through_the_mouth(self) -> None:
        right, up, inward = dm.frame(next(iter(dm.places({"bays": [BAY]}))))
        np.testing.assert_allclose(inward, [-1, 0, 0], atol=1e-12)
        np.testing.assert_allclose(up, [0, 1, 0], atol=1e-12)
        np.testing.assert_allclose(np.cross(right, up), inward, atol=1e-12)


class Cut(unittest.TestCase):
    def test_a_clip_keeps_the_area_on_its_side_and_nothing_beyond(self) -> None:
        v, f = _box((-10, -10, -10), (10, 10, 10))
        whole = v[f]
        near, far = dm.clip(whole, 0, 3.0, 1.0), dm.clip(whole, 0, 3.0, -1.0)
        self.assertLessEqual(near[..., 0].max(), 3.0 + 1e-9)
        self.assertGreaterEqual(far[..., 0].min(), 3.0 - 1e-9)
        self.assertAlmostEqual(_area(near) + _area(far), _area(whole), places=6)

    def test_a_sheet_seen_from_both_sides_counts_once(self) -> None:
        faces = np.array([[0, 1, 2], [1, 3, 2], [2, 1, 0], [2, 3, 1]], dtype=np.int64)
        self.assertEqual(dm.one_sided(faces).tolist(), [[0, 1, 2], [1, 3, 2]])

    def test_the_piece_lies_round_the_mouth_in_its_own_frame(self) -> None:
        v, f = _box((-300, -10, -200), (50, 10, 200))
        place = next(iter(dm.places({"bays": [BAY]})))
        cut_v, cut_f = dm.cut(v[f], place, 100.0)
        reach = dm.REACH * 20.0
        self.assertGreater(len(cut_f), 0)
        self.assertAlmostEqual(cut_v[:, 2].min(), 0.0, places=3, msg="the hull's skin is at the mouth")
        self.assertAlmostEqual(cut_v[:, 2].max(), reach, places=2)
        self.assertAlmostEqual(np.abs(cut_v[:, 0]).max(), reach, places=2)
        np.testing.assert_array_equal(cut_v, np.round(cut_v * dm.GRID) / dm.GRID)

    def test_a_small_mouth_on_a_great_hull_shows_more_of_it(self) -> None:
        v, f = _box((-3000, -10, -2000), (50, 10, 2000))
        cut_v, _ = dm.cut(v[f], next(iter(dm.places({"bays": [BAY]}))), 2000.0)
        self.assertAlmostEqual(cut_v[:, 2].max(), dm.LEAST_SHARE * 2000.0, places=2)

    def test_a_loose_part_far_from_the_mouth_is_left_out(self) -> None:
        hull, loose = _box((0, -10, -15), (50, 10, 15)), _box((25, 24, 20), (45, 31, 31))
        triangles = np.concatenate([v[f] for v, f in (hull, loose)])
        cut_v, _ = dm.cut(triangles, next(iter(dm.places({"bays": [BAY]}))), 100.0)
        self.assertLessEqual(cut_v[:, 1].max(), 10.0)


class Files(unittest.TestCase):
    def _hull(self, out: Path, bays: list[dict]) -> dict:
        v, f = _box((-50, -10, -60), (50, 10, 60))
        write_glb(out / "hull.glb", [GlbPrimitive(v, np.zeros_like(v), np.zeros((len(v), 2)), f.reshape(-1), "hull")], "hull")
        (out / dm.HARDPOINTS_NAME).write_text(json.dumps({"bays": bays}), encoding="utf-8")
        manifest = {"asset_id": "hull", "generator_version": 1, "seed": 0, "frame": "godot", "units": "m", "aabb_min": [-50, -10, -60],
                    "aabb_max": [50, 10, 60], "centroid_offset": [0, 0, 0], "files": {}, "pieces": {"hull": {"mesh": {"file": "hull.glb"}}}}
        write_manifest(out, manifest)
        return manifest

    def test_places_of_a_kind_share_a_file_and_others_get_their_own(self) -> None:
        left = {**BAY, "name": "bay_l", "exit": [-50.0, -1.0, 0.0], "forward": [-1.0, 0.0, 0.0]}
        wide = {**BAY, "name": "bay_wide", "mouth_m": [30.0, 6.0]}
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            written = dm.add_docks(out, self._hull(out, [BAY, left, wide]))
            docks = json.loads((out / dm.DOCKS_NAME).read_text(encoding="utf-8"))
            self.assertEqual(sorted(docks), ["bay_l", "bay_r", "bay_wide"])
            self.assertEqual(docks["bay_l"], docks["bay_r"])
            self.assertNotEqual(docks["bay_wide"]["file"], docks["bay_r"]["file"])
            self.assertEqual(sorted(p.name for p in written), ["docks.json", "hull_dock_bay_r.glb", "hull_dock_bay_r.glb.import",
                                                                "hull_dock_bay_wide.glb", "hull_dock_bay_wide.glb.import"])
            first = {p.name: p.read_bytes() for p in written}
            dm.add_docks(out, read_manifest(out))
            self.assertEqual({p.name: p.read_bytes() for p in written}, first, "the same bytes on every run")

    def test_a_place_with_no_hull_round_it_is_an_error(self) -> None:
        with tempfile.TemporaryDirectory() as tmp, self.assertRaisesRegex(ValueError, "lost"):
            dm.add_docks(Path(tmp), self._hull(Path(tmp), [{**BAY, "name": "lost", "exit": [900.0, 0.0, 0.0]}]))

    def test_the_build_adds_them_to_a_hull_with_places_and_leaves_the_others_alone(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            for bays in ([BAY], []):
                out = Path(tmp) / str(len(bays))
                out.mkdir()
                outputs = build.add_docks(AssetOutputs("hull", out, self._hull(out, bays), (), ()))
                self.assertEqual([p.name for p in outputs.files if p.suffix == ".json"], [dm.DOCKS_NAME] if bays else [])
                self.assertEqual((out / dm.DOCKS_NAME).is_file(), bool(bays))


class Collar(unittest.TestCase):
    def test_the_collar_is_an_asset_with_its_one_place(self) -> None:
        self.assertIs(ASSETS["docking_collar"], docking_collar.build)
        with tempfile.TemporaryDirectory() as tmp:
            dirs = [Path(tmp) / n for n in ("a", "b")]
            for out in dirs:
                outputs = docking_collar.build(BuildContext(out, seed=42))
                self.assertEqual(sorted(p.name for p in outputs.files), sorted(p.name for p in out.iterdir()))
            for path in dirs[0].iterdir():
                self.assertEqual(path.read_bytes(), (dirs[1] / path.name).read_bytes(), path.name)
            entry = json.loads((dirs[0] / dm.DOCKS_NAME).read_text(encoding="utf-8"))[docking_collar.PLACE]
            v, f = om.read_triangles(dirs[0] / entry["file"])
        self.assertEqual(len(f), entry["triangles"])
        self.assertLess(len(f), 1500)
        self.assertLess(np.abs(v).max(), 6.0, "a collar's own size, m")
        self.assertLess(v[:, 2].min(), 0.0, "its latches reach out past the ring's face")


class BuiltHulls(unittest.TestCase):
    def test_every_docking_place_of_every_built_hull_has_its_piece(self) -> None:
        checked = 0
        for asset_id in sorted(ASSETS):
            out = GENERATED / asset_id
            if not (out / "manifest.json").is_file():
                continue
            names = [p.name for p in dm.places(dm.read_hardpoints(out, read_manifest(out)))]
            docks = json.loads((out / dm.DOCKS_NAME).read_text(encoding="utf-8")) if (out / dm.DOCKS_NAME).is_file() else {}
            if not names:
                continue
            with self.subTest(asset_id):
                self.assertEqual(sorted(docks), sorted(names))
                for entry in docks.values():
                    self.assertTrue((out / entry["file"]).is_file(), entry["file"])
                    self.assertGreater(entry["triangles"], 30)
            checked += 1
        if checked == 0:
            self.skipTest("no built hull here")


if __name__ == "__main__":
    unittest.main()
