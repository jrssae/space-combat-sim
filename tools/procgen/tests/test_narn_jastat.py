"""``narn_jastat`` (2 000 m): the Narn station of five blades round an open ring, drawn with its source model's own blade (under Git LFS;
docs/assets-capital/ships/narn_jastat.md): its outline against the model's beside hulls that must fail it, the baked red light with its
shadows, and as built its size, sections, the open ring and the gaps between the blades, its lights, the class budget and the far mesh."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS, BUILD_ALONE, NEEDS_SOURCE, PEAK_MB
from tools.procgen.assets import narn_jastat as jastat
from tools.procgen.core import capital as cap
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Material, Mesh
from tools.procgen.parts import narn_jastat_blade as blade
from tools.procgen.parts import narn_jastat_guns as guns
from tools.procgen.parts import narn_jastat_hull as hull
from tools.procgen.parts import narn_jastat_light as light
from tools.procgen.parts import narn_jastat_marks as marks
from tools.procgen.parts import narn_jastat_source as source
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds, assert_walls_inside, glb_triangles
from tools.refview import compare, hull_gates

TEST_OPTIONS = {"atlas_px": 1024, "detail_px": 128, "spacing": 10.0}
SECTIONS = ("core", "hub", "ring", *hull.BLADES)
MIN_IOU, CONTROL_MARGIN = 0.93, 0.02


def soup(tris: np.ndarray) -> Mesh:
    """Triangles as a mesh the scans read."""
    return Mesh(tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), np.zeros(len(tris), dtype=int), (Material("gray", (0.5, 0.5, 0.5)),))


def solid_at(points: np.ndarray) -> np.ndarray:
    """Which points lie in one of the station's collision hulls."""
    out = np.zeros(len(points), dtype=bool)
    for m in jastat.modules():
        for shape in m.shapes:
            out |= (points @ np.asarray(shape.faces.normals).T <= np.asarray(shape.faces.offsets)).all(axis=1)
    return out


def ring_of_points(out_m: float, height_m: float, blades: np.ndarray) -> np.ndarray:
    """Places ``out_m`` from the hub's axis, at angles counted in blades from the one ahead."""
    return np.array([source.turn(k) @ np.array([0.0, height_m, -out_m]) for k in blades])


class JastatBuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / jastat.ASSET_ID
        jastat.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.mesh = cls.manifest["pieces"][cap.HULL_PIECE]["mesh"]
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def test_size_sections_and_collision(self) -> None:
        manifest_io.validate_manifest(self.manifest)
        tris = glb_triangles(self.dir / self.mesh["file"])
        self.assertAlmostEqual(2.0 * np.hypot(tris[..., 0], tris[..., 2]).max(), jastat.SPAN_M, delta=8.0, msg="across the circle round the tips")
        self.assertEqual(sorted(s["name"] for s in self.manifest["sections"]), sorted(SECTIONS))
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.manifest["sections"]), 1.0, places=9)
        self.assertEqual({s["name"] for s in self.manifest["sections"] if s.get("blast_energy_j", 0.0) > 0.0}, {"core"})
        self.assertGreater(self.manifest["collision"]["coverage"]["covered"], 0.99)
        self.assertEqual(self.hp["engines"], [], "it never moves")

    def test_a_beacon_on_the_mast_and_lights_on_every_blade(self) -> None:
        tips = [p for p in self.hp["lights"] if p["role"] == "tip"]
        blinking = [p for p in tips if p.get("blink")]
        self.assertEqual(len(blinking), 2, "the beacon and its core")
        top = float(glb_triangles(self.dir / self.mesh["file"])[..., 1].max())
        self.assertTrue(all(p["position"][1] > top for p in blinking), "over everything else")
        for k in range(source.BLADES):
            mine = [p for p in tips if (np.array(p["position"]) @ source.turn(k))[2] < -300.0]
            red = [p for p in mine if p["colour"][0] > 3.0 * p["colour"][2]]
            self.assertGreaterEqual(len(red), 4, f"red ones on blade {k}")
            self.assertGreaterEqual(len(mine) - len(red), 4, f"white ones on blade {k}")

    def test_ten_mounts_on_the_models_own_places(self) -> None:
        mounts = [w for w in self.hp["weapons"] if w["kind"] == "turret"]
        lasers = {w["name"]: w for w in self.hp["weapons"] if w["kind"] == "beam"}
        self.assertEqual((len(mounts), len(lasers), len(self.hp["weapons"]), len(self.hp["seats"])), (10, 10, 20, 10))
        for w in mounts:  # the laser's lens stands on the crown of its mount's dome
            lens = lasers[w["name"].replace("gun_", "laser_")]
            np.testing.assert_allclose(np.subtract(lens["position"], w["position"]), guns.LENS_M * np.array(w["up"]), atol=1e-3)
            self.assertEqual(lens["weapon"], guns.LASER)
            self.assertAlmostEqual(float(np.dot(lens["forward"], w["forward"])), np.cos(np.radians(guns.WATCH_DEG)), places=4)
            self.assertAlmostEqual(float(np.dot(lens["forward"], w["up"])), np.sin(np.radians(guns.WATCH_DEG)), places=4)
        self.assertEqual({(w["weapon"], w["barrels"], w["rig"]) for w in mounts}, {(guns.CANNON, 2, guns.TURRET_ID)})
        self.assertEqual(hull_gates.mounts_off_seats(self.hp), [])
        self.assertEqual(hull_gates.doubled_seats(self.hp), [])
        for k in range(source.BLADES):
            heights = sorted(float(p[1]) for w in mounts if (p := np.array(w["position"]) @ source.turn(k))[2] < -700.0)
            self.assertEqual(len(heights), 2, f"one over and one under blade {k}")
            self.assertAlmostEqual(heights[0], -heights[1], places=2)

    def test_inside_the_capital_budget_with_a_far_mesh_that_holds(self) -> None:
        budget = self.manifest["budget"]
        self.assertEqual(budget["class"], "capital")
        self.assertEqual(over_budget("capital", budget["triangles"], texture_mb([jastat.ATLAS_PX], 1024), low_set_mb([jastat.ATLAS_PX], 1024)), [])
        assert_far_mesh_holds(self, self.dir, self.mesh, self.hp["length_m"])

    def test_the_walls_at_the_cuts_stand_inside_the_hull(self) -> None:
        assert_walls_inside(self, self.dir, cap.all_modules(jastat.spec()))

    def test_the_files_the_game_draws_do_not_flicker(self) -> None:
        near = [("file", soup(glb_triangles(self.dir / self.mesh["file"])))]
        far = [(lod["file"], soup(glb_triangles(self.dir / lod["file"]))) for lod in self.mesh["lods"]]
        self.assertEqual(hull_gates.flicker_scan({"LOD0": near, "far": far}), {"LOD0": [], "far": []})


class JastatLayoutTests(unittest.TestCase):
    def test_the_spec_has_no_problems(self) -> None:
        self.assertEqual(cap.problems(jastat.spec()), [])

    def test_the_outline_is_the_source_models_and_a_wrong_hull_fails(self) -> None:
        model, _ = source.reference()
        drawn = {m.name: m.part.mesh.vertices[m.part.mesh.faces] for m in jastat.modules()}
        score = lambda *without: compare.compare_shapes(model, np.concatenate([t for n, t in drawn.items() if not n.startswith(without)]) if without else np.concatenate(list(drawn.values())), jastat.SPAN_M)  # noqa: E731
        whole = score()
        for view, s in whole.views.items():
            self.assertGreaterEqual(s.iou, MIN_IOU, view)
        for side, ratio in whole.ratios.items():
            self.assertAlmostEqual(ratio, 1.0, delta=0.02, msg=side)
        self.assertLess(score("slab_port").views["top"].iou, whole.views["top"].iou - CONTROL_MARGIN, "the top view must see a missing blade")
        self.assertLess(score("ring", "core", "mast", "crown").views["side"].iou, whole.views["side"].iou - CONTROL_MARGIN, "the side view must see a missing hub")

    def test_the_ring_is_open_and_so_are_the_gaps_between_the_blades(self) -> None:
        heights = np.arange(-160.0, 161.0, 8.0)
        column = lambda out, blades: np.concatenate([ring_of_points(out, y, np.array(blades)) for y in heights])  # noqa: E731
        # Straight down between two spokes, inside the ring and clear of the crown.
        self.assertFalse(solid_at(column(95.0, [0.0, 1.0, 2.0, 3.0, 4.0])).any(), "the ring's opening")
        for out in (260.0, 340.0, 480.0, 640.0, 850.0):
            self.assertFalse(solid_at(column(out, [0.5, 1.5, 2.5, 3.5, 4.5])).any(), f"between the blades, {out:.0f} m out")
        self.assertTrue(solid_at(ring_of_points(150.0, 0.0, np.arange(0.0, 5.0, 0.05))).all(), "the ring itself is solid all round")
        self.assertTrue(solid_at(ring_of_points(500.0, 10.0, np.arange(5.0))).all(), "and so is every blade")
        self.assertTrue(solid_at(ring_of_points(408.7, 0.0, np.arange(0.5, 5.0))).all(), "and every link")

    def test_five_blades_alike(self) -> None:
        by_name = {m.name: m for m in jastat.modules()}
        first = by_name["slab_ahead"].part.mesh.vertices
        for k, name in enumerate(hull.BLADES):
            own = by_name[f"slab_{name.removeprefix('blade_')}"].part.mesh.vertices
            self.assertLess(float(np.abs(own @ source.turn(k) - first).max()), 1e-6, name)

    def test_the_red_light_casts_the_machinerys_shadows(self) -> None:
        # Over the deck beside the gun's place the center lamp shines freely; the skin behind the ridge's block and the slab see nothing.
        y = blade.ground(18.0, 745.0) + 0.05
        lit = light.red(np.array([[18.0, y, -745.0]]), np.array([[0.0, 1.0, 0.0]]))
        self.assertGreater(float(lit[0]), 0.15)
        x, out = (g.ravel() for g in np.meshgrid(np.arange(-56.0, 57.0, 7.0), np.arange(590.0, 690.0, 6.0)))
        p = np.array([(a, blade.ground(a, o) + 0.05, -o) for a, o in zip(x, out, strict=True)])
        n = np.array([blade.on_skin(a, o).out for a, o in zip(x, out, strict=True)])
        there = light.red(p, n)
        self.assertGreater(float((there > 0.25).mean()), 0.15, "much of the machinery is lit")
        self.assertGreater(float((there < 0.05).mean()), 0.15, "and much lies in shadow")
        slab = np.array([(150.0, blade.ground(150.0, 640.0) + 0.05, -640.0)])
        self.assertLess(float(light.red(slab, np.array([[0.0, 1.0, 0.0]]))[0]), 0.05, "the painted fields stay out of it")

    def test_the_fields_leave_the_stone_and_the_machinery_bare(self) -> None:
        up = np.array([[0.0, 1.0, 0.0]])
        at = lambda x, out: float(marks.field(np.array([[x, 40.0, -out]]), up)[0])  # noqa: E731
        for x, out in ((90.0, 460.0), (150.0, 640.0), (190.0, 800.0), (60.0, 340.0)):
            self.assertGreater(at(x, out), 0.9, f"painted at {x}, {out}")
        for x, out in ((90.0, 414.0), (90.0, 528.0), (5.0, 460.0), (40.0, 700.0), (float(blade.edge_x(640.0)) - 3.0, 640.0)):
            self.assertLess(at(x, out), 0.1, f"bare at {x}, {out}")

    def test_registered_and_its_source_is_fetched(self) -> None:
        self.assertEqual(source.missing(), "", "the model is in git under LFS: CI's jobs fetch it")
        self.assertIs(ASSETS[jastat.ASSET_ID], jastat.build)
        self.assertIn(jastat.ASSET_ID, BUILD_ALONE, "a 4 096 px atlas: built alone")
        self.assertIn(jastat.ASSET_ID, PEAK_MB)
        self.assertIs(NEEDS_SOURCE[jastat.ASSET_ID], jastat.missing)


if __name__ == "__main__":
    unittest.main()
