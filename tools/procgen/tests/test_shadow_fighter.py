"""``shadow_fighter``: files, the class budget with the far mesh, the shape against its source model, one closed shell mirrored in x, the
skin's numbers near and far, the hardpoints contract (one ball just clear of the snout's rim, a drive with no nozzle and no jet, the
loadout, no lights), collision coverage, mass and inertia, determinism."""

from __future__ import annotations

import hashlib
import json
import multiprocessing
import re
import tempfile
import unittest
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS, NEEDS_SOURCE
from tools.procgen.assets import faction_fighter as kit
from tools.procgen.assets import shadow_fighter as sf
from tools.procgen.assets.starfury_aurora import centre
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import CLASS_BUDGETS
from tools.procgen.core.context import AssetOutputs, BuildContext
from tools.procgen.parts import shadow_fighter_hull as hull
from tools.procgen.styles import shadow_craft as look
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds
from tools.refview import compare, hull_gates

ROOT = Path(__file__).resolve().parents[3]
SMALL = {"spacing": 0.3}  # a quick build: the design is the same
BALL_RADIUS_M = 1.3  # as the game draws it (assets/weapons/shadow_fighter_ball.tres)


def built(out_dir: Path) -> AssetOutputs:
    return sf.build(BuildContext(out_dir, seed=42, options=SMALL))


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


@unittest.skipIf(sf.missing(), sf.missing())
class ShadowFighterTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        root = Path(cls._tmp.name)
        cls.dir_a, cls.dir_b = root / "a", root / "b"
        with ProcessPoolExecutor(2, mp_context=multiprocessing.get_context("spawn")) as pool:  # two runs that share nothing
            cls.out_a, _ = pool.map(built, (cls.dir_a, cls.dir_b))
        cls.manifest = manifest_io.read_manifest(cls.dir_a)
        cls.placed, cls.offset = centre(sf.build_parts(BuildContext(cls.dir_a, seed=42), SMALL["spacing"]))
        cls.samples = np.concatenate([p.samples.positions for p in cls.placed if p.samples is not None])
        cls.hp = json.loads((cls.dir_a / "hardpoints.json").read_text(encoding="utf-8"))

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def test_it_is_registered_and_every_file_is_listed(self) -> None:
        self.assertIs(ASSETS[sf.ASSET_ID], sf.build)
        self.assertIn(sf.ASSET_ID, NEEDS_SOURCE)
        self.assertEqual({p.name for p in self.dir_a.iterdir()}, {p.name for p in self.out_a.files})
        for entry in self.hp["chunks"]:
            self.assertTrue((self.dir_a / entry["mesh"]).is_file())

    def test_it_is_inside_the_fighter_budget_with_a_far_mesh_that_keeps_the_outline(self) -> None:
        self.assertEqual((self.manifest["budget"]["class"], self.manifest["budget"]["over"]), ("fighter", []))
        self.assertLess(self.manifest["mesh"]["triangles"], CLASS_BUDGETS["fighter"].triangles)
        assert_far_mesh_holds(self, self.dir_a, self.manifest["mesh"], self.manifest["dimensions_m"]["length"])

    def test_it_wears_the_shadow_skin_near_and_far(self) -> None:
        mesh = self.manifest["mesh"]
        for entry in (mesh, *mesh["lods"]):
            self.assertEqual([s.get("shadow_skin") for s in entry["surfaces"]], [look.FIGHTER.to_json()])

    def test_the_shader_knows_every_number_of_the_skin(self) -> None:
        known = set()
        for name in ("hull_shadow_skin.gdshaderinc", "hull_shadow_skin_inside.gdshader"):
            known |= set(re.findall(r"^uniform \w+ (\w+) =", (ROOT / "assets" / "shaders" / name).read_text(encoding="utf-8"), re.M))
        self.assertEqual(set(look.FIGHTER.to_json()) - known, set())

    def test_invalid_options_are_refused(self) -> None:
        with self.assertRaisesRegex(ValueError, "spacing"):
            sf.build(BuildContext(self.dir_a / "bad", seed=42, options={"spacing": 0.0}))

    def test_it_draws_the_models_own_shape_as_one_mirrored_shell(self) -> None:
        points, faces, _ = hull.shell()
        result = compare.compare_shapes(hull.reference(), points[faces], hull.LENGTH_M)
        self.assertEqual(compare.judge({n: v.iou for n, v in result.views.items()}, result.ratios), [])
        self.assertGreater(min(v.iou for v in result.views.values()), 0.96)
        self.assertEqual(hull_gates.one_hull([points[faces]]), [])
        _, count = np.unique(np.sort(np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]]), axis=1), axis=0, return_counts=True)
        self.assertTrue(np.all(count == 2), "a closed shell")
        key = lambda a: a[np.lexsort((a[:, 2], a[:, 1], a[:, 0]))]  # noqa: E731
        np.testing.assert_allclose(key(points), key(points * np.array([-1.0, 1.0, 1.0])), atol=1e-6)
        np.testing.assert_allclose(self.samples.mean(axis=0), [0.0, 0.0, 0.0], atol=1e-6)

    def test_the_ball_forms_just_clear_of_the_snouts_rim(self) -> None:
        self.assertEqual([m["name"] for m in self.hp["muzzles"]], ["snout"])
        at = np.array(self.hp["muzzles"][0]["position"]) + self.offset
        points, _, _ = hull.shell()
        gap = float(np.linalg.norm(points - at, axis=1).min()) - BALL_RADIUS_M
        self.assertGreater(gap, 0.0, "the ball is not in the hull")
        self.assertLess(gap, 0.6, "nor away from it")
        self.assertEqual(self.hp["muzzles"][0]["direction"], [0.0, 0.0, -1.0])
        self.assertEqual(loadout.problems(self.hp, loadout.read(), sf.ASSET_ID), [])

    def test_its_drive_has_no_jet_and_the_ship_no_light(self) -> None:
        self.assertEqual([(p["name"], p["side"]) for p in self.hp["pods"]], [("l", "left"), ("r", "right")])
        self.assertEqual(self.hp["rcs"], [])
        self.assertNotIn("nav_lights", self.hp)
        mains = np.array([p["main"]["position"] for p in self.hp["pods"]])
        np.testing.assert_allclose(mains.mean(axis=0)[0], self.hp["center_of_mass"][0], atol=1e-3)
        np.testing.assert_allclose(np.array(self.hp["cockpit_camera"]["position"]) + self.offset, sf.EYE, atol=1e-3)

    def test_collision_covers_the_surface(self) -> None:
        shapes = self.hp["collision"]
        self.assertEqual(len({c["name"] for c in shapes}), len(shapes))
        self.assertLessEqual(len(shapes), 48)
        self.assertEqual([c["name"] for c in self.hp["chunks"]], list(hull.CHUNKS))

    def test_mass_and_inertia_come_from_the_hull(self) -> None:
        self.assertGreater(self.hp["mass_kg"], 0.0)
        self.assertAlmostEqual(self.hp["mass_kg"] % kit.MASS_ROUND_KG, 0.0)
        ix, iy, iz = self.hp["inertia_estimate_kg_m2"]
        self.assertAlmostEqual(ix / iy, 1.0, delta=0.4)
        self.assertLess(iz, ix, "longer than it is wide")

    def test_same_seed_gives_byte_identical_output(self) -> None:
        for path in sorted(self.dir_a.iterdir()):
            self.assertEqual(sha256(path), sha256(self.dir_b / path.name), path.name)


if __name__ == "__main__":
    unittest.main()
