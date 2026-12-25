"""``drazi_sunhawk`` (197 m): the Drazi Sunhawk on the capital framework, drawn with its source model's own faces (under Git LFS;
docs/assets-capital/ships/drazi_sunhawk.md): every shell closed, its outline the model's beside hulls that must fail it, and as built its size,
sections, the three-barreled beam, the pod guns, the twelve racks, the drive and the jets, the class budget and the far mesh."""

from __future__ import annotations

import json
import unittest

import numpy as np

from tools.procgen.assets import ASSETS, NEEDS_SOURCE, PEAK_MB
from tools.procgen.assets import drazi_sunhawk as sunhawk
from tools.procgen.core import capital as cap
from tools.procgen.core import loadout, shell_close
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.parts import drazi_sunhawk_hull as hull
from tools.procgen.parts import drazi_sunhawk_source as source
from tools.procgen.tests import beam_checks
from tools.procgen.tests.build_cache import shared_build
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds
from tools.refview import compare, hull_gates

TEST_OPTIONS = {"atlas_px": 1024, "detail_px": 128, "spacing": 1.5}
LENGTH_M, SPAN_M, HEIGHT_M = 197.0, 141.9, 45.0
SECTIONS = ("nose", "bridge", "waist", "after", "stern", "pod_low", "pod_r", "pod_l", "wing_r", "wing_l", "gun_pod_r", "gun_pod_l")
MIN_IOU, CONTROL_MARGIN = 0.98, 0.05


class ShellCloseTests(unittest.TestCase):
    def test_an_open_box_is_closed_with_the_corners_it_has(self) -> None:
        c = np.array([[x, y, z] for x in (0.0, 1.0) for y in (0.0, 1.0) for z in (0.0, 1.0)])
        quads = ((0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3))
        whole = np.array([[c[q[i]] for i in t] for q in quads for t in ((0, 1, 2), (0, 2, 3))])
        volume = lambda t: float(np.einsum("ij,ij->i", t[:, 0], np.cross(t[:, 1], t[:, 2])).sum() / 6.0)  # noqa: E731
        opened = whole[:-2]
        self.assertEqual((shell_close.open_edges(whole), shell_close.open_edges(opened)), (0, 4))
        closed = shell_close.closed(opened)
        self.assertEqual(len(closed), len(whole), "two faces fill a square hole")
        self.assertAlmostEqual(abs(volume(closed)), 1.0, places=6)
        self.assertEqual(len({tuple(np.round(p, 6)) for p in closed.reshape(-1, 3)}), 8, "no corner of its own")


class SunhawkBuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.dir = shared_build(sunhawk.ASSET_ID, sunhawk.build, options=TEST_OPTIONS).out_dir
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.mesh = cls.manifest["pieces"][cap.HULL_PIECE]["mesh"]
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))

    def test_size_sections_and_collision(self) -> None:
        manifest_io.validate_manifest(self.manifest)
        for key, want in (("length", LENGTH_M), ("span", SPAN_M), ("height", HEIGHT_M)):
            self.assertAlmostEqual(self.manifest["dimensions_m"][key], want, delta=0.3, msg=key)
        self.assertEqual(sorted(s["name"] for s in self.manifest["sections"]), sorted(SECTIONS))
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.manifest["sections"]), 1.0, places=9)
        self.assertEqual({s["name"] for s in self.manifest["sections"] if s.get("blast_energy_j", 0.0) > 0.0}, {"waist", "after"})
        self.assertGreater(self.manifest["collision"]["coverage"]["covered"], 0.97)

    def test_its_guns_are_the_loadouts_and_stand_on_their_seats(self) -> None:
        self.assertEqual(loadout.problems(self.hp, json.loads(loadout.LOADOUTS.read_text(encoding="utf-8")), sunhawk.ASSET_ID), [])
        self.assertEqual(hull_gates.mounts_off_seats(self.hp, ("beam", "turret", "missile"), 0.15), [])
        self.assertEqual(hull_gates.doubled_seats(self.hp), [])

    def test_the_three_fuselage_barrels_are_one_beam(self) -> None:
        (beam,) = [w for w in self.hp["weapons"] if w["kind"] == "beam"]
        self.assertEqual((beam["section"], tuple(beam["forward"]), beam["arc_deg"], beam["crosses_ahead"]), ("nose", (0.0, 0.0, -1.0), 0.0, True))
        starboard, port = beam["more_tips"]
        self.assertAlmostEqual(beam["position"][0], 0.0, places=6)
        self.assertGreater(starboard[0], 10.0)
        np.testing.assert_allclose(port, np.array(starboard) * (-1.0, 1.0, 1.0), atol=0.02)
        self.assertGreater(starboard[1], beam["position"][1] + 5.0)

    def test_twelve_racks_round_the_waist_fire_outward(self) -> None:
        racks = [w for w in self.hp["weapons"] if w["kind"] == "missile"]
        self.assertEqual((len(racks), {r["section"] for r in racks}), (12, {"waist"}))
        ways = np.array([r["forward"] for r in racks])
        self.assertTrue(np.allclose(ways[:, 2], 0.0))
        apart = np.diff(np.sort(np.degrees(np.arctan2(ways[:, 1], ways[:, 0]))))
        self.assertGreater(float(apart.min()), 10.0, "each its own way")

    def test_the_bulb_is_the_drive_and_the_pods_nozzles_are_jets(self) -> None:
        (drive,) = self.hp["engines"]
        self.assertEqual((drive["section"], drive["share"], drive["exhaust"]), ("stern", 1.0, [0.0, 0.0, 1.0]))
        jets = self.hp["jets"]
        self.assertEqual(sorted(j["section"] for j in jets), ["pod_l", "pod_l", "pod_low", "pod_low", "pod_r", "pod_r"])
        self.assertAlmostEqual(sum(j["position"][0] for j in jets), 0.0, places=2)
        self.assertEqual((self.hp["bays"], self.hp.get("cradles", []), self.hp.get("docking_ports", []), self.hp.get("jump_point")), ([], [], [], None))

    def test_inside_the_cruiser_budget_with_a_far_mesh_that_holds(self) -> None:
        budget = self.manifest["budget"]
        self.assertEqual(budget["class"], "cruiser")
        self.assertEqual(over_budget("cruiser", budget["triangles"], texture_mb([sunhawk.ATLAS_PX], 1024), low_set_mb([sunhawk.ATLAS_PX], 1024)), [])
        assert_far_mesh_holds(self, self.dir, self.mesh, self.hp["length_m"])


class SunhawkLayoutTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.spec = sunhawk.spec()
        cls.modules = {m.name: m for m in cap.all_modules(cls.spec)}

    def test_the_spec_has_no_problems(self) -> None:
        self.assertEqual(cap.problems(self.spec), [])

    def test_its_beam_starts_on_the_hull(self) -> None:
        self.assertEqual(beam_checks.check(self, sunhawk.ASSET_ID, list(self.modules.values())), 1)

    def test_every_shell_is_closed(self) -> None:
        for part, shells in source.shells().items():
            for k, shell in enumerate(shells):
                self.assertEqual(shell_close.open_edges(shell[..., :3]), 0, f"{part} {k}")

    def test_only_the_bulb_is_drawn_in_the_drives_material(self) -> None:
        drive = {name for name, m in self.modules.items() if any("_drive" in x.name for x in m.part.mesh.materials)}
        self.assertEqual(drive, {"bulb"})

    def test_the_outline_is_the_source_models_and_a_wrong_hull_fails(self) -> None:
        model = source.reference()[0]
        faces = {name: m.part.mesh.vertices[m.part.mesh.faces] for name, m in self.modules.items()}
        score = lambda without=(): compare.compare_shapes(model, np.concatenate([f for n, f in faces.items() if n not in without]), hull.LENGTH_M)  # noqa: E731
        whole = score()
        for view, s in whole.views.items():
            self.assertGreaterEqual(s.iou, MIN_IOU, view)
        for side, ratio in whole.ratios.items():
            self.assertAlmostEqual(ratio, 1.0, delta=0.01, msg=side)
        for view, missing in {"side": ("pod_low",), "front": ("gun_pod_r",), "top": ("gun_pod_r",)}.items():
            self.assertLess(score(missing).views[view].iou, MIN_IOU - CONTROL_MARGIN, f"the {view} view must see what is missing")

    def test_no_two_faces_lie_in_one_plane_and_flicker(self) -> None:
        parts = [(name, m.part.mesh) for name, m in self.modules.items()]
        self.assertEqual(hull_gates.flicker_scan({"L": parts})["L"], [])

    def test_registered_and_its_source_is_fetched(self) -> None:
        self.assertEqual(source.missing(), "", "the model is in git under LFS: CI's jobs fetch it")
        self.assertIs(ASSETS[sunhawk.ASSET_ID], sunhawk.build)
        self.assertIn(sunhawk.ASSET_ID, PEAK_MB)
        self.assertIs(NEEDS_SOURCE[sunhawk.ASSET_ID], sunhawk.missing)


if __name__ == "__main__":
    unittest.main()
