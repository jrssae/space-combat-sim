"""``ea_earthforce_one`` (410 m): the president's ship on the capital framework, with its source model's machinery (under Git LFS). Its outline against
the model's beside a hull that must fail it, its sections and class budget, fifteen blocks of windows, the wings' colors, its seal, its red lights, its
unarmed hull, its collision, its far mesh, one connected hull, and no flicker."""

from __future__ import annotations

import json
import unittest

import numpy as np

from tools.procgen.assets import ASSETS, NEEDS_SOURCE, PEAK_MB
from tools.procgen.assets import ea_earthforce_one as ship
from tools.procgen.core import capital as cap
from tools.procgen.core import hull_decals, loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.parts import ea_earthforce_one as hull
from tools.procgen.parts import ea_earthforce_one_marks as marks
from tools.procgen.parts import ea_earthforce_one_source as source
from tools.procgen.tests.build_cache import shared_build
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds
from tools.refview import compare, hull_gates

TEST_OPTIONS = {"atlas_px": 2048, "detail_px": 128, "spacing": 2.5}
SECTIONS = {"saucer", "back_disc", "forward_body", *(f"{part}_{q}" for part in ("column", "wing") for q in hull.QUARTERS)}
SAUCER_M, SPAN_M = 247.0, 442.6
MIN_IOU, CONTROL_MARGIN = 0.97, 0.03
PANE_PROUD_M = 0.07


class EarthforceOneParts(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.spec = ship.spec()
        cls.modules = {m.name: m for m in cap.all_modules(cls.spec)}

    def test_the_section_model_holds_together(self) -> None:
        self.assertEqual(cap.problems(self.spec), [])
        self.assertEqual({s.name for s in cap.all_sections(self.spec)}, SECTIONS)
        self.assertAlmostEqual(sum(s.hull_share for s in cap.all_sections(self.spec)), 1.0)

    def test_registered_and_its_source_is_fetched(self) -> None:
        self.assertEqual(source.missing(), "", "the model is in git under LFS: CI's jobs fetch it")
        self.assertIs(ASSETS[ship.ASSET_ID], ship.build)
        self.assertIn(ship.ASSET_ID, PEAK_MB)
        self.assertIs(NEEDS_SOURCE[ship.ASSET_ID], ship.missing)

    def test_from_ahead_the_outline_is_the_models_and_one_without_its_saucer_fails(self) -> None:
        """From ahead alone: along the ship the television ship's proportions are not the model's."""
        model = np.concatenate([s.tris for s in source.shells()]) * source.M_PER_U
        faces = {name: m.part.mesh.vertices[m.part.mesh.faces] for name, m in self.modules.items()}
        score = lambda without: compare.compare_shapes(model, np.concatenate([f for n, f in faces.items() if n not in without]), ship.LENGTH_M).views["front"].iou  # noqa: E731
        self.assertGreaterEqual(score(()), MIN_IOU)
        self.assertLess(score(("saucer", "window_band")), MIN_IOU - CONTROL_MARGIN)

    def test_the_saucers_size(self) -> None:
        v = self.modules["saucer"].part.mesh.vertices
        self.assertAlmostEqual(float(np.ptp(v[:, 0])), SAUCER_M, delta=1.5)

    def test_fifteen_blocks_of_windows_go_round_the_rim(self) -> None:
        mesh = self.modules["window_band"].part.mesh
        pane = [m.name.endswith("_pane") for m in mesh.materials]
        lit = np.asarray(pane)[mesh.face_material]
        middle = mesh.vertices[mesh.faces[lit]].mean(axis=1)
        turn = np.sort(np.degrees(np.arctan2(middle[:, 0], middle[:, 1])) % 360.0)
        gaps = np.diff(turn, append=turn[0] + 360.0)
        self.assertEqual(int((gaps > 4.0).sum()), 15)

    def test_only_the_upright_wings_port_sides_are_blue_and_both_sides_of_the_level_ones(self) -> None:
        for q, axis, blue in (("top", 0, {-1.0}), ("low", 0, {-1.0}), ("port", 1, {-1.0, 1.0}), ("starboard", 1, {-1.0, 1.0})):
            mesh = self.modules[f"wing_{q}"].part.mesh
            on = np.array([m.name.endswith("_wing_blue") for m in mesh.materials])[mesh.face_material]
            t = mesh.vertices[mesh.faces[on]]
            n = np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0])
            flat = np.abs(n[:, axis]) > 0.9 * np.linalg.norm(n, axis=1)
            side = np.sign(n[:, axis][flat])
            np.testing.assert_array_equal(side, np.sign(t[:, :, axis].mean(axis=1)[flat]), f"{q}: the paint looks outward")
            self.assertEqual({float(s) for s in np.unique(side)}, blue, q)

    def test_one_seal_in_its_own_light_and_no_name(self) -> None:
        images = [h for m in self.modules.values() for h in m.hardpoints if h.name.startswith("mark_")]
        self.assertEqual([h.name for h in images], ["mark_seal"])
        image = hull_decals.IMAGES[hull_decals.SEAL]()
        self.assertEqual(int(image[0, 0, 3]), 0, "round")
        lamp = marks.flood()
        self.assertLess(np.linalg.norm(np.array(images[0].position) - np.array(lamp.lamp)), lamp.range_m)

    def test_one_hull_without_flicker(self) -> None:
        named = [(m.name, m.part.mesh) for m in self.modules.values()]
        apart = hull_gates.one_hull([mesh.vertices[mesh.faces] for _, mesh in named])
        self.assertEqual([x for x in apart if x[0] > PANE_PROUD_M], [], "only the window panes stand off the hull, by a hand's width")
        self.assertEqual(hull_gates.flicker_scan({"near": named})["near"], [])


class EarthforceOneBuild(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.dir = shared_build(ship.ASSET_ID, ship.build, options=TEST_OPTIONS).out_dir
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.hardpoints = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))

    def test_the_files_are_valid_and_the_size_is_right(self) -> None:
        manifest_io.validate_manifest(self.manifest)
        for key, want in (("length", ship.LENGTH_M), ("span", SPAN_M), ("height", SPAN_M)):
            self.assertAlmostEqual(self.manifest["dimensions_m"][key], want, delta=0.5, msg=key)
        self.assertEqual({c["name"] for c in self.hardpoints["chunks"]}, SECTIONS, "each breaks off on its own")
        self.assertGreater(self.manifest["collision"]["coverage"]["covered"], 0.97)

    def test_the_hull_stays_inside_its_class_and_its_far_mesh_holds_the_outline(self) -> None:
        atlas = [p.atlas_px for p in ship.PIECES]
        self.assertEqual(over_budget(ship.SHIP_CLASS, self.manifest["budget"]["triangles"], texture_mb(atlas, 1024), low_set_mb(atlas, 1024)), [])
        mesh = self.manifest["pieces"][cap.HULL_PIECE]["mesh"]
        assert_far_mesh_holds(self, self.dir, mesh, self.hardpoints["length_m"])

    def test_it_is_unarmed_and_its_four_columns_share_the_thrust(self) -> None:
        self.assertEqual(loadout.problems(self.hardpoints, json.loads(loadout.LOADOUTS.read_text(encoding="utf-8")), ship.ASSET_ID), [])
        self.assertEqual((self.hardpoints["weapons"], self.hardpoints["bays"]), ([], []))
        self.assertNotIn("jump_point", self.hardpoints)
        self.assertEqual({e["section"]: e["share"] for e in self.hardpoints["engines"]}, {f"column_{q}": 0.25 for q in hull.QUARTERS})
        self.assertEqual([s["name"] for s in self.manifest["sections"] if s.get("blast_energy_j", 0.0) > 0.0], ["saucer"])

    def test_every_wing_has_two_steady_red_lights(self) -> None:
        for q in hull.QUARTERS:
            own = [x["role"] for x in self.hardpoints["lights"] if x["section"] == f"wing_{q}"]
            self.assertEqual(sorted(own), ["beacon", "beacon", "tip", "tip"], q)


if __name__ == "__main__":
    unittest.main()
