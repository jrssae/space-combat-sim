"""``centauri_vorchan`` (304 m) and ``centauri_vorchan_ii`` (608 m): one hull at two sizes on the capital framework, drawn with its source
model's own faces (under Git LFS; docs/assets-capital/ships/centauri_vorchan.md). Files, size, the sections, the guns on the model's
own seats, the mines' drop, the engines, collision coverage, the keel gun's free line past the beak, the class budget, the low set and
the far mesh, the outline against the source model, no flicker, bleed or loose part, and the larger ship as the smaller one twice as big.

The expected numbers are typed in from the docs page. Only the Vorchan is built: the Vorchan II's modules are held against its.
"""

from __future__ import annotations

import functools
import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS, NEEDS_SOURCE, PEAK_MB
from tools.procgen.assets import centauri_vorchan as vo
from tools.procgen.core import capital as cap
from tools.procgen.core import collision as col
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Mesh
from tools.procgen.parts import capital as cp
from tools.procgen.parts import centauri_vorchan_hull as hull
from tools.procgen.parts import centauri_vorchan_source as source
from tools.procgen.styles.centauri_vorchan import vorchan_style
from tools.procgen.tests.budget_table import read_budgets
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds
from tools.refview import compare, hull_gates

TEST_OPTIONS = {"atlas_px": 2048, "detail_px": 128, "spacing": 2.0}  # 16 301 charts do not fit 1 024 px; the build itself samples every meter
LENGTH, SPAN, HEIGHT = 304.0, 392.5, 253.5
SECTIONS = ("beak", "neck", "reactor", "pontoon_r", "pontoon_l", "pod_r", "pod_l", "wing_r", "wing_l", "engine", "fin_top", "fin_keel")
WING_GUNS_X = (95.3, 129.9, 158.6)  # the model's own, out from the center line
MIN_IOU = 0.97  # the model's own faces are drawn, so far above the fleet's 0.90


@functools.lru_cache(maxsize=1)
def _modules() -> list[cp.Module]:
    return vo.modules()


def _parts() -> list[tuple[str, Mesh]]:
    return [(m.name, m.part.mesh) for m in cp.with_twins(_modules())]


class VorchanBuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / vo.ASSET_ID
        cls.out = vo.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))
        cls.offset = np.array(cls.manifest["centroid_offset"])
        cls.weapons = {w["name"]: w for w in cls.hp["weapons"]}

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def authored(self, point: list[float]) -> np.ndarray:
        """A built point in the generator's frame (the beak's tip at z 0)."""
        return np.array(point) + self.offset

    def test_built_and_covered(self) -> None:
        self.assertEqual(self.out.warnings, (), "the collision covers the hull")
        manifest_io.validate_manifest(self.manifest)
        cover = self.manifest["collision"]["coverage"]
        self.assertEqual((cover["covered"], cover["within_reach"]), (1.0, 1.0))
        self.assertLessEqual(sum(len(p["shapes"]) for p in self.manifest["collision"]["pieces"]), 130)

    def test_size_and_frame(self) -> None:
        dims = self.manifest["dimensions_m"]
        for got, want in ((dims["length"], LENGTH), (dims["span"], SPAN), (dims["height"], HEIGHT)):
            self.assertAlmostEqual(got, want, delta=0.005 * want)
        lo, hi = (self.authored(self.manifest[k]) for k in ("aabb_min", "aabb_max"))
        self.assertAlmostEqual(lo[2], 0.0, delta=0.2, msg="the beak's tip points to -z")
        self.assertAlmostEqual(lo[0], -hi[0], places=2, msg="mirrored about the center line")

    def test_the_sections(self) -> None:
        self.assertEqual(tuple(s["name"] for s in self.manifest["sections"]), SECTIONS)
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.manifest["sections"]), 1.0, places=9)
        self.assertEqual([s["name"] for s in self.manifest["sections"] if s.get("blast_energy_j", 0.0) > 0.0], ["reactor"])
        self.assertEqual(sorted(c["name"] for c in self.hp["chunks"]), sorted(SECTIONS), "each breaks off on its own")
        self.assertEqual(list(self.manifest["pieces"]), [cap.HULL_PIECE], "nothing on it turns")

    def test_the_accelerators_are_fixed_straight_ahead_on_top_and_keel(self) -> None:
        for name, up in (("accelerator_top", 1.0), ("accelerator_keel", -1.0)):
            w = self.weapons[name]
            self.assertEqual((w["weapon"], w["kind"], w["section"], w["barrels"]), ("centauri_plasma_accelerator", "turret", "reactor", 2))
            self.assertEqual((w["forward"], w["up"][1]), ([0.0, 0.0, -1.0], up), name)
            self.assertEqual((w["traverse_deg"], [abs(e) for e in w["elevation_deg"]]), (0.0, [0.0, 0.0]), f"{name} does not turn")
            self.assertAlmostEqual(self.authored(w["position"])[0], 0.0, places=3)

    def test_three_light_guns_in_each_wing_swing_thirty_degrees(self) -> None:
        guns = [w for w in self.hp["weapons"] if w["weapon"] == "centauri_light_particle"]
        self.assertEqual(sorted(round(w["position"][0], 1) for w in guns), sorted([s * x for s in (-1.0, 1.0) for x in WING_GUNS_X]))
        for w in guns:
            self.assertEqual((w["forward"], w["traverse_deg"], w["elevation_deg"], w["barrels"]), ([0.0, 0.0, -1.0], 30.0, [-30.0, 30.0], 1))
            self.assertEqual(w["section"], "wing_r" if w["position"][0] > 0.0 else "wing_l", f"{w['name']} is lost with its wing")

    def test_every_gun_stands_on_the_models_own_seat(self) -> None:
        self.assertEqual(len(self.hp["seats"]), 8)
        self.assertEqual(hull_gates.mounts_off_seats(self.hp), [])
        self.assertEqual(hull_gates.doubled_seats(self.hp), [])
        for w in self.hp["weapons"]:
            if w["kind"] == "turret":
                seat = min(self.hp["seats"], key=lambda s: float(np.linalg.norm(np.subtract(s["position"], w["position"]))))
                self.assertGreater(float(np.dot(seat["forward"], w["forward"])), np.cos(np.radians(30.0)), f"{w['name']} rests within its swing")

    def test_the_mounts_are_the_loadouts(self) -> None:
        for asset_id in (vo.ASSET_ID, vo.ASSET_ID_II):  # the larger ship's mounts are the smaller one's, by its own test
            self.assertEqual(loadout.problems(self.hp, loadout.read(), asset_id), [])

    def test_the_mines_drop_aft_from_the_tail_between_the_engines(self) -> None:
        self.assertEqual(sorted({w["kind"] for w in self.hp["weapons"]}), ["mine", "turret"], "no missiles: the model has no launcher")
        (mine,) = [w for w in self.hp["weapons"] if w["kind"] == "mine"]
        self.assertEqual((mine["weapon"], mine["section"], mine["forward"]), ("centauri_guided_mine", "engine", [0.0, 0.0, 1.0]))
        np.testing.assert_allclose(self.authored(mine["position"]), [0.0, 0.0, LENGTH], atol=1e-3)

    def test_two_engines_in_the_stern_and_the_lights(self) -> None:
        engines = self.hp["engines"]
        self.assertEqual([(e["share"], e["exhaust"], e["section"]) for e in engines], [(0.5, [0.0, 0.0, 1.0], "engine")] * 2)
        self.assertEqual(sorted(round(e["position"][0], 2) for e in engines), [-30.25, 30.25])
        self.assertEqual(sorted(light["role"] for light in self.hp["lights"]), ["beacon", "port", "starboard", "top"])
        port = next(light for light in self.hp["lights"] if light["role"] == "port")
        self.assertLess(port["position"][0], -180.0, "red on the port wing's tip")

    def test_the_vorchan_opens_no_jump_point(self) -> None:
        self.assertNotIn("jump_point", self.hp)

    def test_inside_the_cruiser_budget_with_a_low_set_and_a_far_mesh(self) -> None:
        budget, mesh = self.manifest["budget"], self.manifest["mesh"]
        self.assertEqual(budget["class"], "cruiser")
        self.assertLessEqual(budget["triangles"], read_budgets()["cruiser"].triangles)
        self.assertEqual(over_budget("cruiser", budget["triangles"], texture_mb([4096], 1024), low_set_mb([4096], 1024)), [])
        for file in mesh["surfaces"][0]["detail"]["low"].values():
            self.assertTrue((self.dir / file).is_file(), file)
        assert_far_mesh_holds(self, self.dir, mesh, self.hp["length_m"])

    def test_it_wears_a_plum_coat_softer_than_the_fleets(self) -> None:
        surface = self.manifest["mesh"]["surfaces"][0]
        self.assertEqual(surface["coat"], {"share": 0.5, "roughness": 0.7})
        r, g, b = vorchan_style().style.material("hull").albedo
        self.assertTrue(b > r > 2.0 * g, "plum: violet paint, which the warm star turns redder")


class VorchanShapeTests(unittest.TestCase):
    def test_the_source_model_is_fetched(self) -> None:
        self.assertEqual(source.missing(), "", "the model is in git under LFS: CI's jobs fetch it")
        for asset_id in (vo.ASSET_ID, vo.ASSET_ID_II):
            self.assertIn(asset_id, ASSETS)
            self.assertIs(NEEDS_SOURCE[asset_id], vo.missing)
            self.assertIn(asset_id, PEAK_MB)

    def test_a_file_lfs_has_not_fetched_is_named(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "model.stl"
            self.assertIn("not on this machine", source.missing(path))
            path.write_bytes(source.LFS_POINTER + b"v1\n")
            self.assertIn("git lfs pull", source.missing(path))

    def test_the_outline_is_the_source_models(self) -> None:
        ref, _ = source.reference()
        found = compare.compare_shapes(ref, np.concatenate([m.vertices[m.faces] for _, m in _parts()]), LENGTH)
        for view, score in found.views.items():
            self.assertGreaterEqual(score.iou, MIN_IOU, view)
        for side, ratio in found.ratios.items():
            self.assertAlmostEqual(ratio, 1.0, delta=0.01, msg=side)

    def test_one_hull_with_no_flicker_or_bleed(self) -> None:
        parts = _parts()
        self.assertEqual(hull_gates.one_hull([m.vertices[m.faces] for _, m in parts]), [])
        self.assertEqual(hull_gates.flicker_scan({"LOD0": parts})["LOD0"], [])
        self.assertEqual(hull_gates.bleed_scan(parts), [])

    def test_the_wings_have_the_floor_seen_through_their_slots(self) -> None:
        """The liner between a wing's two skins: a thin share of it shows, and without it the eye falls through the wing."""
        floors = [tris for entry, tris in zip(source.entries(), source.drawn(), strict=True) if entry["name"] == "wing_floor"]
        self.assertEqual(len(floors), 1, "one a side, the port one its twin")
        self.assertGreater(len(floors[0]), 100)

    def test_both_accelerators_lines_of_fire_miss_the_ships_own_collision(self) -> None:
        """A fixed gun holds its fire while its line ahead enters its own ship's shapes, and the beak's tip droops into the keel gun's."""
        shapes = [s for m in cp.with_twins(_modules()) for s in m.shapes if not m.name.startswith("turret_")]
        for key in ("turret_top", "turret_keel"):
            (gun,) = [h for h in hull.gun_points(key) if h.kind == cp.TURRET]
            x, y, z = gun.position
            ahead = np.arange(z - gun.params["barrel_m"], -20.0, -0.25)
            line = np.column_stack([np.full(len(ahead), x), np.full(len(ahead), y), ahead])
            self.assertGreater(float(col.gaps(shapes, line).min()), 0.05, key)

    def test_the_vorchan_ii_is_the_vorchan_twice_as_big_and_opens_its_own_jump_points(self) -> None:
        small, big = _modules(), vo.modules(vo.ASSET_ID_II)
        self.assertEqual([m.name for m in big], [m.name for m in small])
        for a, b in zip(small, big, strict=True):
            np.testing.assert_allclose(b.part.mesh.vertices, 2.0 * a.part.mesh.vertices, atol=1e-6, err_msg=a.name)
            for p, q in zip(a.hardpoints, b.hardpoints, strict=True):
                np.testing.assert_allclose(q.position, 2.0 * np.array(p.position), atol=0.15, err_msg=p.name)  # a lamp stands a hand off its part
                for name, value in p.params.items():
                    self.assertEqual(q.params[name], [2.0 * v for v in value] if name == "mouth_m" else value if not name.endswith("_m") else round(2.0 * value, 3), name)
        spec = vo.spec(vo.ASSET_ID_II)
        self.assertEqual(cap.problems(spec), [])
        self.assertIsNone(vo.spec().jump_point, "the Vorchan uses gates")
        self.assertGreater(spec.jump_point.ahead_m, 0.0, "ahead of the beak")

    def test_the_same_hull_every_time(self) -> None:
        first = [m.part.mesh for m in _modules()]
        for cached in (source.drawn, hull._pieces, vo._drawn):
            cached.cache_clear()
        again = [m.part.mesh for m in vo.modules()]
        for a, b in zip(first, again, strict=True):
            np.testing.assert_array_equal(a.vertices, b.vertices)
            np.testing.assert_array_equal(a.faces, b.faces)


if __name__ == "__main__":
    unittest.main()
