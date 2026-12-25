"""``drakh_raider`` (200 m): the Drakh raider on the capital framework, drawn with its source model's own faces (under Git LFS;
docs/assets-capital/ships/drakh_raider.md): its outline against the model's beside hulls that must fail it, and as built its size, sections,
the one beam in the nose tip, the grip its carrier holds it by, the drive's lights in materials of their own, the class budget and the far mesh."""

from __future__ import annotations

import json
import unittest

import numpy as np

from tools.procgen.assets import ASSETS, NEEDS_SOURCE, PEAK_MB
from tools.procgen.assets import drakh_raider as raider
from tools.procgen.core import capital as cap
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.parts import drakh_raider_paint as paint
from tools.procgen.parts import drakh_raider_source as source
from tools.procgen.styles.drakh_raider import LIGHTS, paints
from tools.procgen.tests import beam_checks
from tools.procgen.tests.build_cache import shared_build
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds
from tools.refview import compare, hull_gates

TEST_OPTIONS = {"atlas_px": 1024, "detail_px": 128, "spacing": 1.5}
LENGTH_M, SPAN_M, HEIGHT_M = 199.9, 102.0, 97.15
BLADES = ("blade_top", "blade_low_r", "blade_low_l", "blade_high_r", "blade_high_l")
SECTIONS = ("nose", "neck", "core", "stern", *BLADES)
MIN_IOU, CONTROL_MARGIN = 0.97, 0.05


class DrakhRaiderBuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.dir = shared_build(raider.ASSET_ID, raider.build, options=TEST_OPTIONS).out_dir
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.mesh = cls.manifest["pieces"][cap.HULL_PIECE]["mesh"]
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))

    def test_size_sections_and_collision(self) -> None:
        manifest_io.validate_manifest(self.manifest)
        for key, want in (("length", LENGTH_M), ("span", SPAN_M), ("height", HEIGHT_M)):
            self.assertAlmostEqual(self.manifest["dimensions_m"][key], want, delta=0.3, msg=key)
        self.assertEqual(sorted(s["name"] for s in self.manifest["sections"]), sorted(SECTIONS))
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.manifest["sections"]), 1.0, places=9)
        self.assertEqual([s["name"] for s in self.manifest["sections"] if s.get("blast_energy_j", 0.0) > 0.0], ["core"])
        self.assertEqual(sorted(c["name"] for c in self.hp["chunks"]), sorted(SECTIONS), "each breaks off on its own")
        self.assertGreater(self.manifest["collision"]["coverage"]["covered"], 0.97)

    def test_one_beam_locked_ahead_at_the_nose_tip_built_to_the_loadout(self) -> None:
        self.assertEqual(loadout.problems(self.hp, json.loads(loadout.LOADOUTS.read_text(encoding="utf-8")), raider.ASSET_ID), [])
        (beam,) = self.hp["weapons"]
        self.assertEqual((beam["kind"], beam["section"], tuple(beam["forward"]), beam["arc_deg"], beam["crosses_ahead"]), ("beam", "nose", (0.0, 0.0, -1.0), 0.0, True))
        self.assertAlmostEqual(beam["position"][2], self.manifest["aabb_min"][2], delta=0.2, msg="at the very tip")
        self.assertEqual(hull_gates.mounts_off_seats(self.hp, ("beam",), 0.15), [])
        self.assertEqual(hull_gates.doubled_seats(self.hp), [])

    def test_the_carrier_holds_it_by_its_top_blades_crest(self) -> None:
        grip = next(s for s in self.hp["seats"] if s.get("role") == "grip")
        self.assertEqual((grip["section"], tuple(grip["forward"]), grip["position"][0]), ("blade_top", (0.0, 1.0, 0.0), 0.0))

    def test_no_engine_bay_port_or_jump_point(self) -> None:
        self.assertEqual((self.hp["engines"], self.hp["bays"], self.hp.get("docking_ports", []), self.hp.get("jump_point")), ([], [], [], None))

    def test_inside_the_cruiser_budget_with_a_far_mesh_that_holds(self) -> None:
        budget = self.manifest["budget"]
        self.assertEqual(budget["class"], "cruiser")
        self.assertEqual(over_budget("cruiser", budget["triangles"], texture_mb([raider.ATLAS_PX], 1024), low_set_mb([raider.ATLAS_PX], 1024)), [])
        assert_far_mesh_holds(self, self.dir, self.mesh, self.hp["length_m"])


class DrakhRaiderLayoutTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.spec = raider.spec()
        cls.modules = {m.name: m for m in cap.all_modules(cls.spec)}

    def test_the_spec_has_no_problems(self) -> None:
        self.assertEqual(cap.problems(self.spec), [])

    def test_its_beam_starts_on_the_hull(self) -> None:
        self.assertEqual(beam_checks.check(self, raider.ASSET_ID, list(self.modules.values())), 1)

    def test_the_drives_lights_are_materials_of_their_own_and_shine_as_at_full_thrust(self) -> None:
        drive = {name for name, m in self.modules.items() if any("_drive" in x.name for x in m.part.mesh.materials)}
        self.assertEqual({n.split("_")[0] for n in drive}, {"dome", "scoop", "blade"})
        for name, module in self.modules.items():
            mesh = module.part.mesh
            middle = mesh.vertices[mesh.faces].mean(axis=1)
            lit = np.zeros(len(middle))
            for parts, role, cover in paint.GLOWS:
                if name in parts and LIGHTS[role][1] > 1.0:
                    lit = np.maximum(lit, cover(middle, np.zeros_like(middle)))
            on_drive = np.array(["_drive" in m.name for m in mesh.materials])[mesh.face_material]
            self.assertLess(float(lit[~on_drive].max(initial=0.0)), 0.35, f"{name}: the strong light is on the drive's material alone")
        self.assertLess(max(LIGHTS[role][1] for role in ("blue", "spill")), 0.2, "what is always lit is dim")

    def test_the_stripes_are_dark_and_as_wide_as_the_skin_between_them(self) -> None:
        coats = paints()
        light = {role: float(np.dot(coats[role], (0.2126, 0.7152, 0.0722))) for role in ("pale", "olive", "black")}
        self.assertLess(light["black"], 0.03 * light["pale"])
        self.assertLess(light["black"], 0.05 * light["olive"])
        mesh = self.modules["blade_top"].part.mesh
        middle = mesh.vertices[mesh.faces].mean(axis=1)
        flank = middle[(middle[:, 2] > 95.0) & (middle[:, 2] < 185.0)]
        self.assertTrue(0.25 < float(paint.blade_lines(flank, np.zeros_like(flank)).mean()) < 0.6)

    def test_the_outline_is_the_source_models_and_a_wrong_hull_fails(self) -> None:
        model = source.reference()[0]
        faces = {name: m.part.mesh.vertices[m.part.mesh.faces] for name, m in self.modules.items()}
        score = lambda without=(): compare.compare_shapes(model, np.concatenate([f for n, f in faces.items() if n not in without]), raider.LENGTH_M)  # noqa: E731
        whole = score()
        for view, s in whole.views.items():
            self.assertGreaterEqual(s.iou, MIN_IOU, view)
        for side, ratio in whole.ratios.items():
            self.assertAlmostEqual(ratio, 1.0, delta=0.01, msg=side)
        for view, missing in {"side": ("blade_top",), "front": ("blade_low_r",), "top": ("blade_high_r", "blade_low_r")}.items():
            self.assertLess(score(missing).views[view].iou, MIN_IOU - CONTROL_MARGIN, f"the {view} view must see what is missing")

    def test_no_two_faces_lie_in_one_plane_and_flicker(self) -> None:
        parts = [(name, m.part.mesh) for name, m in self.modules.items()]
        self.assertEqual(hull_gates.flicker_scan({"L": parts})["L"], [])

    def test_registered_and_its_source_is_fetched(self) -> None:
        self.assertEqual(source.missing(), "", "the model is in git under LFS: CI's jobs fetch it")
        self.assertIs(ASSETS[raider.ASSET_ID], raider.build)
        self.assertIn(raider.ASSET_ID, PEAK_MB)
        self.assertIs(NEEDS_SOURCE[raider.ASSET_ID], raider.missing)


if __name__ == "__main__":
    unittest.main()
