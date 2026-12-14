"""The 8 km station scaled to the reference model's length: each kind of number's rule on a small made-up manifest, the import settings
of its maps, and, where the 8 km station is generated, the whole manifest and, where this asset is too, its meshes and files."""

from __future__ import annotations

import contextlib
import copy
import io
import json
import math
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.__main__ import main
from tools.procgen.assets import babylon5_station as source
from tools.procgen.assets import babylon5_station_scaled as station
from tools.procgen.core.context import DEFAULT_OUT_ROOT, BuildContext
from tools.procgen.core.glb import read_glb
from tools.procgen.core.manifest import MANIFEST_NAME, read_manifest

S = station.FACTOR
SOURCE_DIR = DEFAULT_OUT_ROOT / source.ASSET_ID
BUILT_DIR = DEFAULT_OUT_ROOT / station.ASSET_ID
HAS_SOURCE = (SOURCE_DIR / MANIFEST_NAME).is_file()
HAS_BUILT = HAS_SOURCE and (BUILT_DIR / MANIFEST_NAME).is_file()
TURN = [0.0, 1.0, 0.0, -1.0, 0.0, 0.0, 0.0, 0.0, 1.0]

SMALL = {
    "asset_id": source.ASSET_ID, "generator_version": 6, "seed": 42, "aabb_min": [-1.0, -2.0, -4000.0], "length_m": 8000.0,
    "files": {"drum_mesh": "babylon5_station_drum.glb"},
    "pieces": {"drum": {
        "mesh": {"triangles": 12, "texel_m": 0.25, "sections": [{"z0": None, "z1": -10.0}], "tiers": [{"area_m2": 100.0}],
                 "surfaces": [{"blend": False, "emissive_strength": 3.0, "world_detail": {"fine_tile_m": 16.0}}]},
        "axis": [0.0, 0.0, 1.0], "spin_rad_s": 0.148,
        "props": {"near_m": 1500.0, "kinds": {"clamp": {"aabb_max": [5.0, 6.0, 1.5]}}, "groups": [{"transforms": [[*TURN, 10.0, 240.5, -87.0]]}]}}},
    "far": {"radius_m": 4013.0, "directions": [[0.6, 0.8, 0.0]], "areas_m2": [1000.0], "raster_px": 512},
    "hardpoints": {
        "spin_rad_s": 0.148,
        "cobra_bays": [{"release": [100.0, 244.5, -5.0], "release_direction": [0.0, 1.0, 0.0], "surface_velocity": [-36.186, 14.8, 0.0]}],
        "cobra_arm": {"row_z": [1044.0, 1182.0], "arms": [{"angle_deg": 90.0}]},
        "launch_clearance": {"blocked_sectors_deg": [[56.5, 124.0]], "clear_distance_m": 240.0, "applies_to": "z 1044 to 1182"},
        "lights": [{"blink": True, "blink_period_s": 4.0, "range_m": 620.0, "energy": 11.0, "rgb": [1.0, 0.9, 0.8], "marker": {"radius_m": 4.5}}],
    },
}


class RuleTests(unittest.TestCase):
    def setUp(self) -> None:
        self.out = station.scaled_manifest(copy.deepcopy(SMALL))

    def test_lengths_grow_by_the_factor_and_areas_by_its_square(self) -> None:
        self.assertAlmostEqual(self.out["length_m"], 20549.5, delta=0.05)
        drum, far, points = self.out["pieces"]["drum"], self.out["far"], self.out["hardpoints"]
        for got, was in ((self.out["aabb_min"][1], -2.0), (drum["mesh"]["texel_m"], 0.25), (drum["mesh"]["sections"][0]["z1"], -10.0),
                         (drum["props"]["near_m"], 1500.0), (drum["props"]["kinds"]["clamp"]["aabb_max"][0], 5.0), (far["radius_m"], 4013.0),
                         (points["cobra_arm"]["row_z"][0], 1044.0), (points["launch_clearance"]["clear_distance_m"], 240.0),
                         (points["lights"][0]["range_m"], 620.0), (points["lights"][0]["marker"]["radius_m"], 4.5)):
            self.assertAlmostEqual(got, was * S, places=4)
        self.assertAlmostEqual(drum["mesh"]["tiers"][0]["area_m2"], 100.0 * S * S, delta=0.06)
        self.assertAlmostEqual(far["areas_m2"][0], 1000.0 * S * S, delta=0.06)

    def test_directions_angles_counts_times_and_detail_sizes_stay(self) -> None:
        drum, far, points = self.out["pieces"]["drum"], self.out["far"], self.out["hardpoints"]
        self.assertEqual(far["directions"], SMALL["far"]["directions"])
        self.assertEqual((far["raster_px"], drum["mesh"]["triangles"], drum["axis"]), (512, 12, [0.0, 0.0, 1.0]))
        self.assertEqual(drum["mesh"]["surfaces"], SMALL["pieces"]["drum"]["mesh"]["surfaces"])
        self.assertIsNone(drum["mesh"]["sections"][0]["z0"])
        self.assertEqual(points["cobra_arm"]["arms"][0]["angle_deg"], 90.0)
        self.assertEqual(points["launch_clearance"]["blocked_sectors_deg"], [[56.5, 124.0]])
        light = points["lights"][0]
        self.assertEqual((light["blink"], light["blink_period_s"], light["energy"], light["rgb"]), (True, 4.0, 11.0, [1.0, 0.9, 0.8]))

    def test_a_prop_moves_out_and_its_rotation_stays_plain(self) -> None:
        got = self.out["pieces"]["drum"]["props"]["groups"][0]["transforms"][0]
        self.assertEqual(got[:9], TURN)
        np.testing.assert_allclose(got[9:], np.array([10.0, 240.5, -87.0]) * S, atol=1e-4)

    def test_the_drum_turns_at_one_g_everywhere_and_a_release_moves_with_it(self) -> None:
        spin = station.SPIN_RAD_S
        self.assertAlmostEqual(spin, 0.0957, places=4)
        self.assertAlmostEqual(spin ** 2 * 417.0 * S, 9.80665, places=6)
        self.assertEqual({self.out["pieces"]["drum"]["spin_rad_s"], self.out["hardpoints"]["spin_rad_s"]}, {spin})
        bay = self.out["hardpoints"]["cobra_bays"][0]
        np.testing.assert_allclose(bay["surface_velocity"], [-spin * 244.5 * S, spin * 100.0 * S, 0.0], atol=1e-3)
        self.assertAlmostEqual(math.hypot(*bay["surface_velocity"]), spin * math.hypot(*bay["release"][:2]), places=3)

    def test_files_take_the_new_name_and_the_text_the_new_places(self) -> None:
        self.assertEqual((self.out["asset_id"], self.out["files"]["drum_mesh"]), (station.ASSET_ID, "babylon5_station_scaled_drum.glb"))
        self.assertIn("z 2682 to 3036", self.out["hardpoints"]["launch_clearance"]["applies_to"])

    def test_a_number_without_a_rule_stops_the_build(self) -> None:
        for place, key in ((lambda m: m, "new_m"), (lambda m: m["hardpoints"]["lights"][0], "cone_m"), (lambda m: m["far"], "sizes")):
            manifest = copy.deepcopy(SMALL)
            place(manifest)[key] = [1.0] if key == "sizes" else 1.0
            with self.assertRaisesRegex(ValueError, key):
                station.scaled_manifest(manifest)

    def test_without_the_8_km_station_the_build_says_to_make_it(self) -> None:
        with tempfile.TemporaryDirectory() as tmp, self.assertRaisesRegex(FileNotFoundError, "build it there first"):
            station.build(BuildContext(out_dir=Path(tmp) / station.ASSET_ID))

    def test_build_all_leaves_it_out(self) -> None:
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            self.assertEqual(main(["list"]), 0)
        self.assertNotIn(station.ASSET_ID, out.getvalue().split())
        self.assertIn(station.ASSET_ID, err.getvalue())


def _settings(text: str) -> dict[str, str]:
    """An ``.import`` file's importer and its options."""
    lines = [line.partition("=") for line in text.splitlines()]
    return {key: value for key, _, value in lines if key == "importer" or "/" in key and "path" not in key and "bptc" not in key and "s3tc" not in key}


@unittest.skipUnless(HAS_SOURCE, "the 8 km station is not generated")
class SourceTests(unittest.TestCase):
    def test_every_rule_names_a_number_of_the_manifest(self) -> None:
        used: set[str] = set()

        def walk(value: object, path: str) -> None:
            if isinstance(value, dict):
                for key, entry in value.items():
                    walk(entry, f"{path}.{key}" if path else key)
            elif isinstance(value, list):
                for entry in value:
                    walk(entry, path)
            elif isinstance(value, (int, float)) and not isinstance(value, bool):
                used.add(station.rule_of(path))

        walk(json.loads((SOURCE_DIR / MANIFEST_NAME).read_text(encoding="utf-8")), "")
        self.assertEqual(set(station.RULES) - used, set())

    def test_each_map_is_imported_as_the_8_km_station_s(self) -> None:
        maps = [n for n in station.file_names(read_manifest(SOURCE_DIR)) if n.endswith(".png")]
        self.assertGreater(len(maps), 40)
        for name in maps:
            theirs = _settings((SOURCE_DIR / f"{name}.import").read_text(encoding="utf-8"))
            ours = _settings(station.map_sidecar(name))
            self.assertGreater(len(ours), 5)
            self.assertEqual(ours, {key: theirs.get(key) for key in ours}, name)


@unittest.skipUnless(HAS_BUILT, "the scaled station is not generated")
class BuiltTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.was, cls.now = read_manifest(SOURCE_DIR), read_manifest(BUILT_DIR)

    def test_every_file_is_there_and_every_map_has_import_settings(self) -> None:
        names = station.file_names(self.now)
        self.assertEqual(names, {station.renamed(n) for n in station.file_names(self.was)})
        for name in names:
            self.assertTrue(name.startswith(f"{station.ASSET_ID}_"), name)
            self.assertTrue((BUILT_DIR / name).is_file(), name)
            if name.endswith(".png"):
                self.assertEqual((BUILT_DIR / name).read_bytes(), (SOURCE_DIR / station_source_name(name)).read_bytes(), name)
                self.assertIn("streamed_texture_2d", (BUILT_DIR / f"{name}.import").read_text(encoding="utf-8"))

    def test_meshes_are_the_same_but_larger(self) -> None:
        for name in sorted(n for n in station.file_names(self.was) if n.endswith(".glb")):
            was, now = read_glb(SOURCE_DIR / name), read_glb(BUILT_DIR / station.renamed(name))
            self.assertEqual(len(was.primitives), len(now.primitives))
            for a, b in zip(was.primitives, now.primitives, strict=True):
                np.testing.assert_allclose([b.positions.min(axis=0), b.positions.max(axis=0)],
                                           np.array([a.positions.min(axis=0), a.positions.max(axis=0)]) * S, rtol=1e-5, atol=1e-4, err_msg=name)
                for key in ("normals", "uv", "indices"):
                    np.testing.assert_array_equal(getattr(a, key), getattr(b, key), err_msg=f"{name} {key}")
            self.assertEqual(was.doc["materials"], now.doc["materials"])

    def test_boxes_grow_and_shape_and_hardpoint_counts_stay(self) -> None:
        for old, new in ((self.was, self.now), *((self.was["pieces"][p], self.now["pieces"][p]) for p in ("drum", "frame"))):
            for key in ("aabb_min", "aabb_max"):
                np.testing.assert_allclose(new[key], np.array(old[key]) * S, atol=1e-3)
        for old, new in zip(self.was["collision"]["pieces"], self.now["collision"]["pieces"], strict=True):
            self.assertEqual((len(old["shapes"]), len(old["hit_volumes"]), old["sections"]), (len(new["shapes"]), len(new["hit_volumes"]), new["sections"]))
        for key, value in self.was["hardpoints"].items():
            if isinstance(value, list):
                self.assertEqual(len(self.now["hardpoints"][key]), len(value), key)


def station_source_name(name: str) -> str:
    return source.ASSET_ID + name.removeprefix(station.ASSET_ID)


if __name__ == "__main__":
    unittest.main()
