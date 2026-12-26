"""``vorlon_fighter``: files, the class budget with the half-size low set and the far mesh, the shape against its source model (outlines and
sections), whole shells, the port side the starboard's mirror, the petals' hinges as the game turns them, the hardpoints contract (one
gravity drive, one muzzle fed from four tendrils, the loadout, no running lights), collision coverage, mass and inertia, determinism."""

from __future__ import annotations

import hashlib
import json
import multiprocessing
import tempfile
import unittest
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS, NEEDS_SOURCE
from tools.procgen.assets import faction_fighter as kit
from tools.procgen.assets import vorlon_fighter as vf
from tools.procgen.assets.starfury_aurora import centre
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import CLASS_BUDGETS
from tools.procgen.core.context import AssetOutputs, BuildContext
from tools.procgen.core.coplanar import flicker_hits
from tools.procgen.core.geometry import Mesh
from tools.procgen.core.obj import read_obj
from tools.procgen.parts import vorlon_fighter as parts
from tools.procgen.parts import vorlon_fighter_source as source
from tools.procgen.styles.vorlon_fighter import SHEEN
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds
from tools.refview import compare, sections

ROOT = Path(__file__).resolve().parents[3]
SMALL = {"atlas_px": 1024, "spacing": 0.3}  # a quick build: the design is the same, the maps are small
PETALS = ("petal_tl", "petal_tr", "petal_bl", "petal_br")
PLANES = (("tendrils", 2, 4.0), ("lobes", 2, 20.0), ("petals", 2, 27.0), ("arms", 2, 32.5), ("the middle", 0, 0.0))


def built(out_dir: Path) -> AssetOutputs:
    return vf.build(BuildContext(out_dir, seed=42, options=SMALL))


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def inside_box(points: np.ndarray, c: dict, inflate: float) -> np.ndarray:
    """Points inside a hardpoints collision box grown by ``inflate`` meters."""
    basis = np.array([c["basis"][k] for k in ("x", "y", "z")]).T if "basis" in c else np.eye(3)
    return np.all(np.abs((points - np.array(c["position"])) @ basis) <= 0.5 * np.array(c["size"]) + inflate, axis=1)


@unittest.skipIf(source.missing(), source.missing())
class VorlonFighterTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        root = Path(cls._tmp.name)
        cls.dir_a, cls.dir_b = root / "a", root / "b"
        with ProcessPoolExecutor(2, mp_context=multiprocessing.get_context("spawn")) as pool:  # two runs that share nothing
            cls.out_a, _ = pool.map(built, (cls.dir_a, cls.dir_b))
        cls.manifest = manifest_io.read_manifest(cls.dir_a)
        cls.placed, cls.offset = centre(vf.build_parts(BuildContext(cls.dir_a, seed=42), SMALL["spacing"]))
        cls.samples = np.concatenate([p.samples.positions for p in cls.placed if p.samples is not None])
        cls.hp = json.loads((cls.dir_a / "hardpoints.json").read_text(encoding="utf-8"))

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def mesh(self, name: str) -> Mesh:
        return next(p.part.mesh for p in self.placed if p.part.name == name)

    # --- files, budget -------------------------------------------------------------------------------------
    def test_it_is_registered_and_every_file_is_listed(self) -> None:
        self.assertIs(ASSETS[vf.ASSET_ID], vf.build)
        self.assertIn(vf.ASSET_ID, NEEDS_SOURCE)
        self.assertEqual({p.name for p in self.dir_a.iterdir()}, {p.name for p in self.out_a.files})
        for entry in self.hp["chunks"]:
            self.assertTrue((self.dir_a / entry["mesh"]).is_file())

    def test_it_is_inside_the_fighter_budget_with_a_far_mesh_that_keeps_the_outline(self) -> None:
        self.assertEqual((self.manifest["budget"]["class"], self.manifest["budget"]["over"]), ("fighter", []))
        self.assertLess(self.manifest["mesh"]["triangles"], CLASS_BUDGETS["fighter"].triangles)
        self.assertEqual(len(self.manifest["mesh"]["lods"]), 1)
        assert_far_mesh_holds(self, self.dir_a, self.manifest["mesh"], self.manifest["dimensions_m"]["length"])

    def test_the_drive_is_a_surface_of_its_own(self) -> None:
        self.assertEqual({s["name"] for s in self.manifest["mesh"]["surfaces"]}, {"hull", "drive"})
        slot = np.array([[0.5 * sum(parts.SLOT_RADII_M), 0.0, parts.DRIVE_Z], [0.0, 0.0, parts.DRIVE_Z], [1.5, 0.0, 30.0]])
        glow = parts.drive_glow(slot, slot)
        self.assertEqual((float(glow[0]), float(glow[2])), (1.0, 0.0), "lit in the slots, dark ahead of the stern")
        self.assertLess(float(glow[1]), 0.05, "and in the ring's middle")

    def test_the_skin_wears_the_vorlon_sheen_near_and_far_but_not_the_drive(self) -> None:
        mesh = self.manifest["mesh"]
        for entry in (mesh, *mesh["lods"]):
            worn = {s["name"]: s.get("sheen") for s in entry["surfaces"]}
            self.assertEqual(worn, {"hull": SHEEN.to_json(), "drive": None})
            self.assertGreater(entry["surfaces"][0]["glint_fade"], 0.0, "no white dots along the rims and tendrils")
            self.assertEqual(entry["surfaces"][0]["matte"] > 0.0, entry is not mesh, "the far mesh's flat faces do not flash")
        self.assertEqual(SHEEN.variant_share, 0.2)
        inside = [p.part.mesh.materials[k].name for p in self.placed if p.part.name in PETALS for k in np.unique(p.part.mesh.face_material)]
        self.assertEqual(inside.count("vf_petal_inside"), 4, "each petal is blue on its inner side")

    def test_the_prongs_its_pilot_sees_are_the_tendrils_and_nothing_else(self) -> None:
        found = [s["prongs"] for s in self.manifest["mesh"]["surfaces"] if "prongs" in s]
        self.assertEqual(len(found), 1, "on the skin, not on the drive")
        where = found[0]
        self.assertNotIn("prongs", self.manifest["mesh"].get("far", {}))

        def shown(p: np.ndarray) -> np.ndarray:
            off, ahead = np.abs(p[:, :2]), where["from_z"] - p[:, 2]
            return (ahead > 0.0) & (off.min(axis=1) <= where["half_m"]) & (off.max(axis=1) >= where["out_m"] - where["narrows"] * ahead)

        for p in self.placed:
            at = p.samples.positions
            if p.part.name == "tendril_top":  # it has faded where its underside is highest, past which the pilot would see its end
                under = at[(at[:, 2] < where["from_z"]) & (p.samples.normals[:, 1] < -0.5)]
                self.assertLess(where["over_from_z"], float(under[under[:, 1].argmax(), 2]) + 0.5)
                self.assertLess(where["over_whole_z"], where["over_from_z"])
            if p.part.name.startswith("tendril_"):
                self.assertTrue(shown(at[at[:, 2] < where["whole_z"]]).all(), p.part.name)
            else:  # where the lobes end a hand's breadth of their skin may count, before the prongs have come in
                strays = at[shown(at)]
                self.assertTrue((strays[:, 2] > where["from_z"] - 0.5).all(), p.part.name)

    def test_invalid_options_are_refused(self) -> None:
        with self.assertRaisesRegex(ValueError, "spacing"):
            vf.build(BuildContext(self.dir_a / "bad", seed=42, options={**SMALL, "spacing": 0.0}))

    # --- the shape -----------------------------------------------------------------------------------------
    def test_it_draws_the_models_own_shape(self) -> None:
        model = source.reference()[0]
        whole = Mesh.concatenate(p.part.mesh for p in self.placed)
        shape = whole.vertices[whole.faces] + self.offset
        result = compare.compare_shapes(model, shape, source.LENGTH_M)
        self.assertEqual(compare.judge({n: v.iou for n, v in result.views.items()}, result.ratios), [])
        self.assertGreater(min(v.iou for v in result.views.values()), 0.98)
        solid = np.concatenate(list(source.repaired().values()))
        for name, axis, at in PLANES:
            window = (-13.5, 13.5, -13.5, 13.5) if axis == 2 else (-0.2, 36.2, -6.0, 6.0)
            score = sections.section_score(solid, shape, sections.SectionPlane(name, axis, at, window), 0.04)
            self.assertGreater(score.iou, 0.95, f"{name} at {at}")

    def test_every_shell_is_whole_and_no_two_faces_flicker(self) -> None:
        for name, tris in source.shells().items():
            corners, face = np.unique(tris.reshape(-1, 3).round(5), axis=0, return_inverse=True)
            face = face.reshape(-1, 3)
            sides, count = np.unique(np.sort(np.concatenate([face[:, [0, 1]], face[:, [1, 2]], face[:, [2, 0]]]), axis=1), axis=0, return_counts=True)
            self.assertTrue(len(corners) and len(sides) and np.all(count % 2 == 0), name)
        self.assertEqual(flicker_hits([(p.part.name, p.part.mesh) for p in self.placed], gap_m=0.0055, min_area_m2=0.02, pieces=True), [])

    def test_the_samples_are_centered_and_mirror_symmetric(self) -> None:
        np.testing.assert_allclose(self.samples.mean(axis=0), [0.0, 0.0, 0.0], atol=1e-6)
        key = lambda a: a[np.lexsort((a[:, 2], a[:, 1], a[:, 0]))]  # noqa: E731
        np.testing.assert_allclose(key(self.samples), key(self.samples * np.array([-1.0, 1.0, 1.0])), atol=1e-6)

    # --- the petals ----------------------------------------------------------------------------------------
    def test_the_petals_close_round_their_hinges_as_the_game_turns_them(self) -> None:
        self.assertEqual([c["name"] for c in self.hp["chunks"]], list(vf.CHUNK_ORDER))
        joints = {c["name"]: np.array(c["joint"]) + self.offset for c in self.hp["chunks"]}
        fold = json.loads((ROOT / "data" / "ships" / "wing_folds.json").read_text(encoding="utf-8"))["vorlon_fighter"]
        self.assertEqual(set(fold["parts"]), set(PETALS))
        for name in PETALS:
            theta = source.DIAGONALS[name[-2:]]
            at, axis = parts.hinge(theta)
            np.testing.assert_allclose(joints[name], at, atol=1e-3)
            given = np.array(fold["parts"][name]["axis"], dtype=float)
            np.testing.assert_allclose(given / np.linalg.norm(given), axis, atol=1e-6)
            self.assertEqual(fold["parts"][name]["deg"], parts.CLOSED_DEG)
            shut = parts.closed(source.shells()[name].reshape(-1, 3), theta)
            self.assertLess(float(np.abs(shut[:, :2]).max()), 6.2, "12 m across when closed")
            for other, solid in source.shells().items():
                if other == "body" or other.startswith(("lobe", "tendril")):
                    self.assertFalse(vf.bleed.inside(shut, solid).any(), f"{name} closed is clear of {other}")

    # --- hardpoints ----------------------------------------------------------------------------------------
    def test_one_muzzle_stands_where_the_four_tendrils_beams_meet(self) -> None:
        self.assertEqual([m["name"] for m in self.hp["muzzles"]], ["meeting"])
        meeting = np.array(self.hp["muzzles"][0]["position"])
        np.testing.assert_allclose(meeting, self.hp["meeting_point"]["position"])
        tips = np.array([e["position"] for e in self.hp["emitters"]])
        np.testing.assert_allclose(tips.mean(axis=0)[:2], meeting[:2], atol=0.02)
        for entry in self.hp["emitters"]:
            points = self.mesh(entry["name"]).vertices
            self.assertLess(float(np.linalg.norm(points - np.array(entry["position"]), axis=1).min()), 0.6, "on the tendril's tip")
        self.assertEqual(loadout.problems(self.hp, loadout.read(), vf.ASSET_ID), [])

    def test_one_gravity_drive_no_jets_and_no_running_lights(self) -> None:
        self.assertEqual([(p["name"], p["side"]) for p in self.hp["pods"]], [("l", "left"), ("r", "right")])
        self.assertEqual(self.hp["rcs"], [])
        self.assertEqual(set(self.hp["nav_lights"]), {"cabin", "cabin_range_m", "cabin_color"})
        mains = np.array([p["main"]["position"] for p in self.hp["pods"]])
        np.testing.assert_allclose(mains.mean(axis=0)[:2], self.hp["center_of_mass"][:2], atol=1e-3)
        np.testing.assert_allclose(np.array(self.hp["cockpit_camera"]["position"]) + self.offset, parts.EYE, atol=1e-4)

    def test_collision_covers_the_surface_and_leaves_the_gaps_free(self) -> None:
        shapes = self.hp["collision"]
        self.assertEqual({c["type"] for c in shapes}, {"box"})
        self.assertEqual(len({c["name"] for c in shapes}), len(shapes))
        self.assertLessEqual(len(shapes), 48)
        covered = np.any([inside_box(self.samples, c, 0.2) for c in shapes], axis=0)
        self.assertGreaterEqual(float(covered.mean()), 0.96)
        free = np.array([(0.0, 0.0, 5.0), (0.0, 11.0, 27.0), (11.0, 0.0, 27.0)]) - self.offset
        self.assertFalse(np.any([inside_box(free, c, 0.0) for c in shapes]))

    def test_mass_and_inertia_come_from_the_showing_skin(self) -> None:
        area = vf.showing_area(self.placed, SMALL["spacing"])
        self.assertAlmostEqual(self.hp["mass_kg"], area * kit.AREAL_DENSITY_KG_M2, delta=kit.MASS_ROUND_KG)
        ix, iy, iz = self.hp["inertia_estimate_kg_m2"]
        self.assertAlmostEqual(ix / iy, 1.0, delta=0.01)
        self.assertLess(iz, ix)

    # --- determinism ---------------------------------------------------------------------------------------
    def test_same_seed_gives_byte_identical_output(self) -> None:
        for path in sorted(self.dir_a.iterdir()):
            self.assertEqual(sha256(path), sha256(self.dir_b / path.name), path.name)
        self.assertGreater(len(read_obj(self.dir_a / "vorlon_fighter.obj").vertices), 1000)


if __name__ == "__main__":
    unittest.main()
