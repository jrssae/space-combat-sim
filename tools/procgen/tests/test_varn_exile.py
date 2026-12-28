"""``varn_exile`` (950 m): the exile ship on the capital framework, drawn with its source model's own faces (under Git LFS;
docs/assets-capital/ships/varn_exile.md). Files, size, sections, the plasma and light guns, the eight drives, its own jump point,
collision coverage, the class budget, the low set and the far mesh, the outline against the source model, no flicker, bleed or loose
part, the three ships it comes apart into, and the paint and lights."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS, NEEDS_SOURCE, PEAK_MB
from tools.procgen.assets import varn_exile as exile
from tools.procgen.core import capital as cap
from tools.procgen.core import collision as col
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.core.context import BuildContext
from tools.procgen.core.glb import read_glb
from tools.procgen.parts import capital as cp
from tools.procgen.parts import varn_exile_hull as hull
from tools.procgen.parts import varn_exile_paint as paint
from tools.procgen.parts import varn_exile_source as source
from tools.procgen.parts import varn_exile_split as split
from tools.procgen.styles.varn_exile import exile_style, lights, painted
from tools.procgen.tests import crossing_checks
from tools.procgen.tests.budget_table import read_budgets
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds
from tools.refview import compare, hull_gates

TEST_OPTIONS = {"atlas_px": 2048, "detail_px": 128, "spacing": 6.0}  # its many shells do not fit a smaller atlas
SECTIONS = (
    *("upper_bridge", "upper_core", "upper_hull_r", "upper_hull_l", "upper_gun_r", "upper_gun_l"),
    *("lower_bridge", "lower_hull_r", "lower_hull_l", "lower_gun_r", "lower_gun_l"),
)
SIZE_M = (928.0, 812.9, 950.0)  # the model's box: across, tall, long, its corner guns moved ahead
PLASMA_AT = (327.5, 373.0)  # a corner gun's line off the middle, across and up or down
PIECE_SHARES = {"upper": 0.5, "corner": 0.2, "bridge": 0.3}
MIN_IOU = 0.97


class VarnExileBuild(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / exile.ASSET_ID
        cls.out = exile.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def test_built_and_covered(self) -> None:
        manifest_io.validate_manifest(self.manifest)
        cover = self.manifest["collision"]["coverage"]
        self.assertEqual([w.split(":")[0] for w in self.out.warnings], ["collision coverage"], "only the brackets between the hulls stand free")
        self.assertGreater(cover["covered"], 0.965)
        self.assertLess(cover["worst_gap_m"], 25.0, "no drive or gun without a hull")
        self.assertEqual(cover["within_reach"], 1.0)
        self.assertLessEqual(sum(len(p["shapes"]) for p in self.manifest["collision"]["pieces"]), 160)

    def test_size_and_frame(self) -> None:
        dims = self.manifest["dimensions_m"]
        for got, want in zip((dims["span"], dims["height"], dims["length"]), SIZE_M, strict=True):
            self.assertAlmostEqual(got, want, delta=0.005 * want)  # the lamps stand out a little
        lo, hi = (np.array(self.manifest[k]) + self.manifest["centroid_offset"] for k in ("aabb_min", "aabb_max"))
        self.assertAlmostEqual(lo[2], 0.0, delta=0.2, msg="the bow points to -z")
        self.assertAlmostEqual(lo[0], -hi[0], places=2, msg="mirrored about the center line")

    def test_the_sections(self) -> None:
        self.assertEqual(tuple(s["name"] for s in self.manifest["sections"]), SECTIONS)
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.manifest["sections"]), 1.0, places=9)
        self.assertEqual([s["name"] for s in self.manifest["sections"] if s.get("blast_energy_j", 0.0) > 0.0], ["upper_core"])
        self.assertEqual({c["name"] for c in self.hp["chunks"]}, set(SECTIONS), "each breaks off on its own")
        self.assertEqual(list(self.manifest["pieces"]), [cap.HULL_PIECE], "nothing on it turns")

    def test_each_of_its_three_ships_has_sections_guns_and_drives_of_its_own(self) -> None:
        self.assertEqual(sorted(n for own in hull.PIECES.values() for n in own), sorted(SECTIONS), "no section in two of them")
        share = {s["name"]: s["hull_share"] for s in self.manifest["sections"]}
        for piece, (plasma, light, drives) in {"upper": (2, 4, 4), "corner": (1, 2, 2), "bridge": (1, 2, 2)}.items():
            own = hull.PIECES[piece]
            self.assertAlmostEqual(sum(share[n] for n in own), PIECE_SHARES[piece], places=9, msg=piece)
            guns = [w["weapon"] for w in self.hp["weapons"] if w["section"] in own]
            self.assertEqual((guns.count(hull.PLASMA), guns.count(hull.LIGHT)), (plasma, light), piece)
            self.assertEqual(sum(e["section"] in own for e in self.hp["engines"]), drives, piece)

    def test_the_lower_two_are_ships_of_their_own_cut_from_the_whole(self) -> None:
        cradles = {c["name"]: c for c in self.hp["cradles"]}
        self.assertEqual(tuple(cradles), split.LOWER)
        drawn = {m: self._triangles(self.dir / f"varn_exile{m}.glb") for m in ("", "_far")}
        for name, cradle in cradles.items():
            folder = self.dir / name
            manifest, points = manifest_io.read_manifest(folder), json.loads((folder / "hardpoints.json").read_text(encoding="utf-8"))
            self.assertEqual((cradle["craft"], cradle["joined"], tuple(cradle["sections"])), (f"varn_exile_{name}", True, hull.PIECES[name]))
            self.assertAlmostEqual(cradle["hull_share"], PIECE_SHARES[name], places=9)
            self.assertEqual([v % 16.0 for v in cradle["position"]], [0.0] * 3, "whole tiles of the plating off the ship's own middle")
            self.assertEqual([s["name"] for s in manifest["sections"]], [s for s in SECTIONS if s in hull.PIECES[name]])
            self.assertAlmostEqual(sum(s["hull_share"] for s in manifest["sections"]), 1.0, places=6)
            whole = {w["name"]: w for w in self.hp["weapons"]}
            for gun in points["weapons"]:
                np.testing.assert_allclose(np.add(gun["position"], cradle["position"]), whole[gun["name"]]["position"], atol=0.001)
            self.assertNotIn("jump_point", points, "only the upper one opens a jump point")
            box = [np.add(manifest[k], cradle["position"]) for k in ("aabb_min", "aabb_max")]
            for entry in manifest["collision"]["pieces"]:
                self.assertTrue((np.add(entry["aabb_min"], cradle["position"]) >= box[0] - 40.0).all() and (np.add(entry["aabb_max"], cradle["position"]) <= box[1] + 40.0).all())
            for surface in manifest["mesh"]["surfaces"]:
                self.assertTrue((folder / surface["albedo"]).resolve().is_file(), "it wears the whole ship's maps")
        parted = json.loads((self.dir / split.PARTED / "manifest.json").read_text(encoding="utf-8"))["pieces"]
        self.assertEqual(set(parted), {"upper", "upper_corner", "upper_bridge"})
        for far, total in drawn.items():
            count = {n: self._triangles(self.dir / n / f"varn_exile_{n}{far}.glb") for n in split.LOWER}
            left = {n: self._triangles(self.dir / split.PARTED / f"varn_exile_{n}{far}.glb") for n in parted}
            self.assertEqual(left["upper"] + sum(count.values()), total, "every face is on one of the three")
            self.assertEqual({n: left[f"upper_{n}"] - left["upper"] for n in split.LOWER}, count)

    def test_the_three_weigh_what_the_ship_weighs(self) -> None:
        cradles = self.hp["cradles"]
        self.assertTrue(all(0.1 < c["mass_kg"] / self.hp["mass_kg"] < 0.4 for c in cradles))
        left = np.array(self.hp["inertia_estimate_kg_m2"]) - np.sum([c["inertia_kg_m2"] for c in cradles], axis=0)
        self.assertTrue((left > 0.2 * np.array(self.hp["inertia_estimate_kg_m2"])).all(), "what is left still has turning of its own")

    @staticmethod
    def _triangles(path: Path) -> int:
        return sum(len(p.indices) // 3 for p in read_glb(path).primitives)

    def test_the_plasma_guns_stand_at_the_corners_and_the_light_guns_in_the_hoods(self) -> None:
        plasma = [w for w in self.hp["weapons"] if w["weapon"] == hull.PLASMA]
        self.assertEqual({(np.sign(w["position"][0]), np.sign(w["position"][1])) for w in plasma}, {(x, y) for x in (-1, 1) for y in (-1, 1)})
        for w in plasma:
            np.testing.assert_allclose(np.abs(w["position"][:2]), PLASMA_AT, atol=1.0)
            self.assertEqual((w["kind"], w["barrels"]), ("turret", 1))
        self.assertEqual((len(self.hp["weapons"]), len(self.hp["seats"])), (12, 12), "no other gun, no interceptor, no beam")
        self.assertEqual(hull_gates.mounts_off_seats(self.hp), [])
        self.assertEqual(hull_gates.doubled_seats(self.hp), [])
        self.assertEqual(self.hp["bays"], [], "the model shows no bay")

    def test_its_plasma_shots_cross_ahead_clear_of_its_own_hull(self) -> None:
        names = [w["name"] for w in self.hp["weapons"] if w["weapon"] == hull.PLASMA]
        crossing_checks.check(self, self.dir, self.manifest, self.hp, names, limited=[])

    def test_eight_drives_the_lights_and_its_own_jump_point(self) -> None:
        self.assertEqual([(e["share"], e["exhaust"]) for e in self.hp["engines"]], [(0.125, [0.0, 0.0, 1.0])] * 8)
        self.assertEqual(sorted(light["role"] for light in self.hp["lights"]), ["beacon", "port", "starboard", "top"])
        port = next(light for light in self.hp["lights"] if light["role"] == "port")
        self.assertLess(port["position"][0], -400.0, "red on the port flank")
        self.assertAlmostEqual(self.manifest["aabb_min"][2] - self.hp["jump_point"]["position"][2], 950.0, delta=1.0, msg="a length ahead of the bow")

    def test_inside_the_capital_budget_with_a_low_set_and_a_far_mesh(self) -> None:
        budget, mesh = self.manifest["budget"], self.manifest["mesh"]
        self.assertEqual(budget["class"], "capital")
        self.assertEqual(over_budget("capital", budget["triangles"], texture_mb([exile.ATLAS_PX], 1024), low_set_mb([exile.ATLAS_PX], 1024)), [])
        for file in mesh["surfaces"][0]["detail"]["low"].values():
            self.assertTrue((self.dir / file).is_file(), file)
        assert_far_mesh_holds(self, self.dir, mesh, self.hp["length_m"])

    def test_its_paint_and_its_lights_import_with_the_better_compression(self) -> None:
        for key in ("albedo", "emissive", "normal", "orm"):
            for name in (key, f"{key}_low"):
                sidecar = (self.dir / f"{exile.ASSET_ID}_{name}.png.import").read_text(encoding="utf-8")
                self.assertEqual("compress/high_quality=true" in sidecar, key in exile.FINE_MAPS, name)


class VarnExileLayout(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.modules = cp.with_twins(exile.modules())
        cls.parts = [(m.name, m.part.mesh) for m in cls.modules]

    def test_the_model_sets_its_size_and_the_class_its_triangles(self) -> None:
        lamps = {m.name for m in exile.light_modules()}
        own = np.concatenate([mesh.vertices for name, mesh in self.parts if name not in lamps])
        for got, want in zip(np.ptp(own, axis=0), SIZE_M, strict=True):
            self.assertAlmostEqual(float(got), want, delta=1.0)
        self.assertLessEqual(sum(len(mesh.faces) for _, mesh in self.parts), read_budgets()["capital"].triangles)

    def test_every_shell_is_closed_so_each_ship_is_whole_by_itself(self) -> None:
        for entry, soup in source.shells():
            corners = np.round(soup[..., :3], 4).reshape(-1, 3)
            _, at = np.unique(corners, axis=0, return_inverse=True)
            faces = at.reshape(-1, 3)
            edges = np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]])
            edges = edges[edges[:, 0] != edges[:, 1]]
            ways, count = np.unique(edges, axis=0, return_counts=True)
            back = {(int(b), int(a)): int(n) for (a, b), n in zip(ways, count, strict=True)}
            self.assertTrue(all(back.get((int(a), int(b))) == n for (a, b), n in zip(ways, count, strict=True)), f"{entry['module']} {entry['id']} is open")

    def test_its_collision_hulls_fit_the_budget(self) -> None:
        for m in self.modules:
            col.check_budget(m.name, list(m.shapes), exile.BUDGET)

    def test_it_is_one_hull_that_does_not_flicker(self) -> None:
        self.assertEqual(hull_gates.one_hull([mesh.vertices[mesh.faces] for _, mesh in self.parts]), [])
        self.assertEqual(hull_gates.flicker_scan({"LOD0": self.parts})["LOD0"], [])
        self.assertEqual(hull_gates.bleed_scan(self.parts), [])

    def test_the_outline_is_the_source_models(self) -> None:
        found = compare.compare_shapes(source.reference()[0], np.concatenate([mesh.vertices[mesh.faces] for _, mesh in self.parts]), SIZE_M[2])
        for view, score in found.views.items():
            self.assertGreaterEqual(score.iou, MIN_IOU, view)
        for side, ratio in found.ratios.items():
            self.assertAlmostEqual(ratio, 1.0, delta=0.01, msg=side)

    def test_the_source_model_is_fetched(self) -> None:
        self.assertEqual(source.missing(), "", "the model is in git under LFS: CI's jobs fetch it")
        self.assertIn(exile.ASSET_ID, ASSETS)
        self.assertIs(NEEDS_SOURCE[exile.ASSET_ID], exile.missing)
        self.assertIn(exile.ASSET_ID, PEAK_MB)

    def test_violet_gray_plates_and_dark_struts(self) -> None:
        plates = np.array(painted("hull"))
        self.assertGreater(plates[2], 1.5 * plates[0], "violet-gray in the star's warm light: the paint is bluer than it looks")
        self.assertAlmostEqual(plates[0], plates[1], delta=0.1 * plates[0])
        style = exile_style().style
        for name in ("steel", "hull_dark", "barrel"):
            self.assertLess(float(np.sum(style.material(name).albedo)), 0.8 * float(plates.sum()), f"{name} is darker than the hull")

    def test_the_window_rows_are_long_and_lit_alike_on_both_sides(self) -> None:
        for module in ("upper_hull_r", "upper_gun_r"):
            box, ends = paint.flank(module)
            along, high = paint.window_row(module)
            self.assertGreater(along[-1] - along[0], 0.85 * (ends[1] - ends[0]), "the row runs along the whole flank")
            self.assertGreaterEqual(len(along), 25)
            cover = paint.window_light(module)
            wall = np.array([[box[1, 0], high, z] for z in (*along, *(along[:-1] + 0.5 * paint.DASH_PITCH_M))])
            out = np.tile((1.0, 0.0, 0.0), (len(wall), 1))
            light = cover(wall, out)
            np.testing.assert_array_equal(light, cover(wall * (-1.0, 1.0, 1.0), -out))
            self.assertGreater(float(light[: len(along)].mean()), 0.8, "most windows are lit")
            self.assertEqual(float(light[len(along) :].max()), 0.0, "and dark between")

    def test_the_windows_are_mint_and_not_white(self) -> None:
        own = lights()
        seen = np.array(own.window_mint) * own.window
        self.assertLess(seen[0], 0.35 * seen[1], "green well over red, so the picture does not burn it out to white")
        self.assertLess(seen[2], seen[1])
        self.assertLess(float(seen.max()), 1.0)

    def test_the_drives_are_hottest_astern(self) -> None:
        middle, radius = paint._drive("upper_gun_r")
        ends = np.array([middle + (0.0, 0.0, radius), middle - (0.0, 0.0, radius), middle + (0.0, 0.0, 6.0 * radius)])
        glow = paint.ball_light("upper_gun_r")(ends, np.tile((0.0, 0.0, 1.0), (3, 1)))
        self.assertGreater(glow[0], 2.0 * glow[1])
        self.assertEqual(glow[2], 0.0)


if __name__ == "__main__":
    unittest.main()
