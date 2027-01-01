"""The Drakh carrier (``assets/drakh_carrier.py``): its size and sections, the snout's beam, the six turning gun pods and their
models, the forty recesses, the drive, its budget and far mesh, its collision, and its outline against the source model. The
hull is built once for the whole module."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS, BUILD_ALONE, NEEDS_SOURCE, PEAK_MB
from tools.procgen.assets import drakh_carrier as carrier
from tools.procgen.core import capital as cap
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.core.context import BuildContext
from tools.procgen.parts import capital as cp
from tools.procgen.parts import capital_gun_rigs as rigs
from tools.procgen.parts import drakh_carrier_body as body
from tools.procgen.parts import drakh_carrier_guns as guns
from tools.procgen.parts import drakh_carrier_hull as hull
from tools.procgen.parts import drakh_carrier_paint as paint
from tools.procgen.styles import drakh_carrier as look
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds
from tools.refview import compare, drakh_carrier_measure, hull_gates

TEST_OPTIONS = {"atlas_px": 1024, "detail_px": 128, "spacing": 12.0}
SECTIONS = ("bow", "belly", "stern", "arm_r", "arm_l")
SIZE_M = (2156.0, 1065.0, 7000.0)  # the model's box: across, tall, long
MIN_IOU = 0.90
MAX_SHAPES = 96
SIDE_CLEAR_M = 10.0  # a pod comes no nearer than this to the ship's middle plane
PORT = np.array([-1.0, 1.0, 1.0])


class DrakhCarrierBuild(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / carrier.ASSET_ID
        cls.out = carrier.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))
        cls.offset = np.array(cls.manifest["centroid_offset"])
        cls.parts = [(m.name, m.part.mesh) for m in cp.with_twins(carrier.modules())] + guns.at_rest(look.pod_style())

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def authored(self, point: list[float]) -> np.ndarray:
        """A built point in the generator's frame (the horns' tips at z 0)."""
        return np.array(point) + self.offset

    def test_built_and_covered(self) -> None:
        manifest_io.validate_manifest(self.manifest)
        cover = self.manifest["collision"]["coverage"]
        self.assertEqual(cover["covered"], 1.0, "no place of the skin without a shape near it")
        self.assertGreaterEqual(cover["within_reach"], 0.97, "and the shapes keep to the skin")
        self.assertLessEqual(sum(len(p["shapes"]) for p in self.manifest["collision"]["pieces"]), MAX_SHAPES)

    def test_size_and_frame(self) -> None:
        lo, hi = (self.authored(self.manifest[k]) for k in ("aabb_min", "aabb_max"))
        # The model's height is to the top of its bow pods, which are models of their own here.
        top = max(hi[1], max(pod["middle"][1] + 0.5 * pod["thick"] for pod in guns.pods().values()))
        for got, want in zip((hi[0] - lo[0], top - lo[1], hi[2] - lo[2]), SIZE_M, strict=True):
            self.assertAlmostEqual(got, want, delta=0.02 * want)
        self.assertLess(lo[2], 0.02 * SIZE_M[2], "the horns point to -z")
        self.assertAlmostEqual(lo[0], -hi[0], delta=2.0, msg="mirrored about the center line")

    def test_the_sections(self) -> None:
        self.assertEqual(tuple(s["name"] for s in self.manifest["sections"]), SECTIONS)
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.manifest["sections"]), 1.0, places=9)
        self.assertEqual([s["name"] for s in self.manifest["sections"] if s.get("blast_energy_j", 0.0) > 0.0], ["stern"])
        self.assertEqual(sorted(c["name"] for c in self.hp["chunks"]), sorted(SECTIONS), "each breaks off on its own")
        self.assertEqual(list(self.manifest["pieces"]), [cap.HULL_PIECE], "the pods that turn are models of their own")
        self.assertEqual([s["name"] for s in self.manifest["mesh"]["sections"]], list(carrier.HULL_SLICES), "drawn in four slices")

    def test_one_beam_in_the_snout_and_six_pods_as_the_loadout_has_them(self) -> None:
        self.assertEqual(loadout.problems(self.hp, loadout.read(), carrier.ASSET_ID), [])
        beam = [w for w in self.hp["weapons"] if "rides" not in w]
        self.assertEqual(len(beam), 1)
        at = self.authored(beam[0]["position"])
        self.assertAlmostEqual(at[0], 0.0, places=6, msg="on the middle line, so it needs no crossing")
        self.assertEqual((beam[0]["forward"], beam[0]["section"], beam[0]["arc_deg"]), ([0.0, 0.0, -1.0], "bow", hull.BEAM_SWING_DEG))
        self.assertLess(abs(float(hull.body_field().fn(at[None])[0])), 2.0, "it starts on the mouth's floor")
        self.assertGreater(float(hull.body_field().fn((at + (0.0, 0.0, -hull.MOUTH_DEEP_M - 5.0))[None])[0]), 0.0, "with nothing ahead of it")
        pods = self.hp["gun_houses"]
        self.assertEqual(sorted(w["name"] for w in pods), sorted(guns.mount_name(n, s) for n in guns.RIGS for s in (1.0, -1.0)))
        for w in pods:
            name = w["name"].removeprefix("pod_")[:-2]
            self.assertEqual((w["rig"], w["section"], w["turn_dps"]), (guns.RIGS[name], guns.SECTION_OF[name], guns.TURN_DPS))
            on = [b for b in self.hp["weapons"] if b.get("rides") == w["name"]]
            self.assertEqual([(b["kind"], b["weapon"], b["section"], b["past_own_hull"]) for b in on], [("beam", guns.WEAPON, w["section"], True)])
            self.assertAlmostEqual(float(np.linalg.norm(np.subtract(on[0]["position"], w["position"]))), guns.reach(name), delta=2.0, msg="from its barrels' ends")
            self.assertEqual(w["arc"], guns.ARCS[name])
            side = 1.0 if w["name"].endswith("_r") else -1.0
            np.testing.assert_allclose(self.authored(w["position"]), np.asarray(guns.pods()[name]["middle"]) * (side, 1.0, 1.0), atol=0.01)
            np.testing.assert_allclose(w["rig_up"], guns.frame_of(guns.pods()[name], side)[1][:, 1], atol=1e-9)
        self.assertEqual((len(self.hp["weapons"]), len(self.hp["seats"])), (7, 6), "no light gun, no interceptor")
        self.assertEqual(hull_gates.mounts_off_seats(self.hp), [])
        self.assertEqual(hull_gates.doubled_seats(self.hp), [])

    def test_forty_raiders_hang_in_recesses_with_room_for_each(self) -> None:
        cradles = self.hp["cradles"]
        self.assertEqual(len(cradles), 40)
        self.assertEqual(self.hp["bays"], [], "they hang outside: no bay")
        across, tall, long = hull.CRAFT_SIZE_M
        for c in cradles:
            self.assertEqual((c["craft"], c["section"], c["hangs"], c["release"]), (hull.CRAFT, "belly", True, [0.0, -1.0, 0.0]))
            self.assertGreaterEqual(c["recess_m"][0], across + 20.0, "room either side")
            self.assertGreaterEqual(c["recess_m"][2], long + 20.0, "room fore and aft")
            at = self.authored(c["position"])
            self.assertGreater(float(hull.body_field().fn(at[None])[0]), 0.0, "its middle hangs outside the skin")
            roof = hull.HANG_M + hull.RECESS_DEPTH_M
            self.assertGreater(float(hull.body_field().fn((at + (0.0, roof - 5.0, 0.0))[None])[0]), 0.0, "under a recess, not the flat belly")
            self.assertLess(float(hull.body_field().fn((at + (0.0, roof + 5.0, 0.0))[None])[0]), 0.0, "right under the recess's roof")
        places = np.array([self.authored(c["position"]) for c in cradles])
        for i in range(len(places)):
            apart = np.abs(places - places[i])
            clear = (apart[:, 0] >= across + 20.0) | (apart[:, 2] >= long + 20.0)
            clear[i] = True
            self.assertTrue(bool(clear.all()), f"{cradles[i]['name']} has no neighbor in its way")

    def test_the_drive_is_on_the_arms_and_it_opens_its_own_point(self) -> None:
        self.assertEqual([(e["share"], e["section"]) for e in self.hp["engines"]], [(0.5, "arm_r"), (0.5, "arm_l")])
        jump = self.hp["jump_point"]
        self.assertGreater(self.manifest["aabb_min"][2] - jump["position"][2], max(SIZE_M[:2]), "the horns clear of a mouth as far from its rim as the hull is wide")

    def test_inside_the_dreadnoughts_budget_with_a_low_set_and_a_far_mesh(self) -> None:
        budget, mesh = self.manifest["budget"], self.manifest["mesh"]
        self.assertEqual(budget["class"], "dreadnought")
        self.assertEqual(over_budget("dreadnought", budget["triangles"], texture_mb([carrier.ATLAS_PX], 1024), low_set_mb([carrier.ATLAS_PX], 1024)), [])
        for file in mesh["surfaces"][0]["detail"]["low"].values():
            self.assertTrue((self.dir / file).is_file(), file)
        assert_far_mesh_holds(self, self.dir, mesh, self.hp["length_m"])

    def test_it_is_one_hull_that_does_not_flicker(self) -> None:
        self.assertEqual(hull_gates.one_hull([mesh.vertices[mesh.faces] for _, mesh in self.parts]), [])
        self.assertEqual(hull_gates.flicker_scan({"LOD0": self.parts})["LOD0"], [])

    def test_the_outline_is_the_source_models(self) -> None:
        found = compare.compare_shapes(drakh_carrier_measure.load(), np.concatenate([mesh.vertices[mesh.faces] for _, mesh in self.parts]), SIZE_M[2])
        for view, score in found.views.items():
            self.assertGreaterEqual(score.iou, MIN_IOU, view)
        for side, ratio in found.ratios.items():
            self.assertAlmostEqual(ratio, 1.0, delta=0.02, msg=side)


class DrakhCarrierGloss(unittest.TestCase):
    """The wet skin (no hull build): glossy scales with dull rims, on the back, the flanks, and the belly."""

    def test_a_scale_is_glossy_in_its_middle_and_dull_at_its_rim(self) -> None:
        for normal, across in (((0.0, 1.0, 0.0), 0), ((1.0, 0.0, 0.0), 1)):
            run = np.zeros((200, 3))
            run[:, 2] = 3000.0
            run[:, across] = np.linspace(0.0, 2.0 * paint.SCALE_M, len(run))
            rims = paint.scale_rims(run, np.tile(normal, (len(run), 1)))
            self.assertGreater(float((rims == 0.0).mean()), 0.6, "most of a scale is glossy")
            self.assertEqual(float(rims.max()), 1.0, "with a dull rim round it")

    def test_the_belly_wears_the_same_skin_as_the_back(self) -> None:
        across, along = np.meshgrid(np.linspace(-450.0, 450.0, 61), np.linspace(2000.0, 4400.0, 161))
        below = np.column_stack([across.ravel(), np.full(across.size, -300.0), along.ravel()])
        down = np.tile((0.0, -1.0, 0.0), (len(below), 1))
        for cover in (paint.scale_seams, paint.scale_shades, paint.scale_rims, paint.scale_wear):
            np.testing.assert_array_equal(cover(below, down), cover(below, -down), err_msg=cover.__name__)
        striped = (paint.bands(below, down).reshape(across.shape) > 0.5).mean(axis=0)
        self.assertGreater(float(striped.min()), 0.2, "the dark bands cross the whole belly, none fades out in the middle")
        flat = paint.recess_shade(below, down) == 0.0
        self.assertTrue(flat.any())
        self.assertEqual(float(paint.matte(below[flat], down[flat]).max()), 0.0, "between the recesses it is as glossy as the back")
        self.assertAlmostEqual(look.GLOSS + look.FINISH["matte"], look.ROUGHNESS)


class DrakhCarrierPods(unittest.TestCase):
    """The gun pods as models of their own, and their arcs swept against the hull (no hull build)."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.necks = {pod["name"]: hull.neck_field(pod) for pod in body.table()["pods"]}

    def test_a_model_a_kind_with_the_pod_turning_and_the_barrels_tilting(self) -> None:
        style = look.pod_style()
        for name, asset in guns.RIGS.items():
            self.assertIn(asset, ASSETS)
            self.assertIs(NEEDS_SOURCE[asset], carrier.missing)
            rig = guns.rig(name, style)
            self.assertEqual([(n.name, n.parent) for n in rig.nodes], [("yaw", "mount"), ("pitch", "yaw")])
            self.assertEqual((rig.volley, len(rig.pitch_muzzles)), (2, 2))
            pod = guns.pods()[name]
            self.assertLess(float(guns.pod_field(name).fn(np.array([rig.trunnion]))[0]), -5.0, "the pin lies inside the pod's nose")
            for k, muzzle in enumerate(rig.pitch_muzzles):
                measured = pod["barrels"][k]
                length = float(np.linalg.norm(np.subtract(measured["muzzle"], measured["root"])))
                root_z = (np.asarray(measured["root"]) - np.asarray(pod["middle"])) @ guns.frame_of(pod)[1][:, 2]
                self.assertAlmostEqual(rig.trunnion[2] + muzzle[2], root_z - length, places=6, msg="the barrel keeps its measured length")
                self.assertAlmostEqual(muzzle[0], 0.0, places=9, msg="in the pod's middle plane, so one model serves both sides")
            shapes = guns.shapes(name)
            self.assertEqual((len(shapes[rigs.TILTING]), len(shapes[rigs.TURNING])), (2, 1))

    def test_every_pose_of_every_arc_is_clear_of_the_hull_the_necks_and_the_beam(self) -> None:
        whole = hull.body_field()
        mouth_z = float(hull.mouth()[0][2])
        for name, pod in guns.pods().items():
            arc = guns.ARCS[name]
            for bearing in np.arange(arc["from_deg"], arc["to_deg"] + 0.1, 15.0):
                for tilt in np.linspace(arc["tilt_deg"][0], arc["tilt_deg"][1], 4):
                    at = guns.posed(name, float(bearing), float(tilt))
                    label = f"{name} at {bearing:.0f}, {tilt:.0f}"
                    self.assertGreater(float(whole.fn(at).min()), 20.0, f"{label}: the hull")
                    for other, neck in self.necks.items():
                        if other != name:
                            self.assertGreater(float(neck.fn(at).min()), 20.0, f"{label}: the neck of {other}")
                        self.assertGreater(float(neck.fn(at * PORT).min()), 20.0, f"{label}: the port neck of {other}")
                    # Its own neck ends inside it: what counts is the pod well off its middle, and its barrels.
                    ends = at[np.linalg.norm(at - np.asarray(pod["middle"]), axis=1) > 0.75 * pod["thick"]]
                    self.assertGreater(float(self.necks[name].fn(ends).min()), 2.0, f"{label}: its own neck")
                    self.assertGreater(float(at[:, 0].min()), SIDE_CLEAR_M, f"{label}: it stays on its own side")
                    self.assertGreater(float(at[:, 2].min()), mouth_z + SIDE_CLEAR_M, f"{label}: it stays behind the mouth the beam leaves")

    def test_no_two_pods_can_touch(self) -> None:
        def poses(name: str, side: float) -> list[np.ndarray]:
            arc = guns.ARCS[name]
            return [guns.posed(name, float(b), float(t), side) for b in np.arange(arc["from_deg"], arc["to_deg"] + 0.1, 15.0)
                    for t in np.linspace(arc["tilt_deg"][0], arc["tilt_deg"][1], 3)]  # fmt: skip

        for (a, side_a), (b, side_b) in ((("stern_upper", 1.0), ("stern_upper", -1.0)), (("stern_upper", 1.0), ("stern_lower", 1.0))):
            least = np.inf
            for one in poses(a, side_a):
                lo, hi = one.min(axis=0) - 60.0, one.max(axis=0) + 60.0
                for other in poses(b, side_b):
                    near = other[np.all((other > lo) & (other < hi), axis=1)]
                    if len(near):
                        least = min(least, float(np.sqrt(((one[::2, None, :] - near[None, :, :]) ** 2).sum(axis=-1)).min()))
            self.assertGreater(least, 15.0, f"{a} and {b}")

    def test_the_source_model_is_fetched(self) -> None:
        self.assertEqual(carrier.missing(), "", "the model is in git under LFS: CI's jobs fetch it")
        self.assertIn(carrier.ASSET_ID, ASSETS)
        self.assertIs(NEEDS_SOURCE[carrier.ASSET_ID], carrier.missing)
        self.assertIn(carrier.ASSET_ID, BUILD_ALONE)
        self.assertIn(carrier.ASSET_ID, PEAK_MB)


if __name__ == "__main__":
    unittest.main()
