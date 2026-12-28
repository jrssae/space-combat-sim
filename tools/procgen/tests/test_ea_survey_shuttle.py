"""The survey shuttle: its source model and the table made of it, its size and budget, its chunks, the poles and wires that slide in for a
bay, its paint and its cockpit. No build: the pieces."""

from __future__ import annotations

import json
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS, NEEDS_SOURCE
from tools.procgen.assets import ea_survey_shuttle as asset
from tools.procgen.core import civilian as cv
from tools.procgen.core.budgets import CLASS_BUDGETS
from tools.procgen.core.geometry import Mesh
from tools.procgen.parts import ea_survey_cockpit as cockpit
from tools.procgen.parts import ea_survey_shuttle as sp
from tools.procgen.parts import ea_survey_shuttle_source as source

ROOT = Path(__file__).resolve().parents[3]
FOLDS = ROOT / "data" / "ships" / "wing_folds.json"
CREW_HULL_M = 38.0


class SurveyShuttleTable(unittest.TestCase):
    """What needs no source model."""

    def test_it_is_registered_with_its_source(self) -> None:
        self.assertIn(asset.SURVEY_ID, ASSETS)
        self.assertIn(asset.SURVEY_ID, NEEDS_SOURCE)

    def test_the_table_names_the_models_license(self) -> None:
        table = source.table()
        self.assertIn("CC BY-NC-SA", table["_licence"])
        self.assertIn("thing:4381122", table["_licence"])
        self.assertTrue("thing:4381122" in (ROOT / "docs" / "third-party.md").read_text(encoding="utf-8"), "it is credited")

    def test_the_wires_and_poles_slide_and_nothing_else_folds(self) -> None:
        fold = json.loads(FOLDS.read_text(encoding="utf-8"))[asset.SURVEY_ID]["parts"]
        self.assertEqual(set(fold), set(asset.GEAR))
        for name, part in fold.items():
            self.assertEqual(set(part), {"slide"}, name)
            self.assertEqual(part["slide"][0::2], [0, 0], f"{name} goes straight up")


@unittest.skipIf(source.missing(), source.missing())
class SurveyShuttle(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.style = asset.SURVEY_LOOK.style
        cls.authored = sp.assemble(cls.style)
        cls.pieces = cv.with_twins(cls.authored)
        cls.parts = {p.name: p.part for p in cls.pieces}
        cls.fold = json.loads(FOLDS.read_text(encoding="utf-8"))[asset.SURVEY_ID]["parts"]

    def test_its_size_is_the_agreed_one_with_the_crew_shuttles_hull_inside(self) -> None:
        lo, hi = Mesh.concatenate(p.mesh for p in self.parts.values()).bounds()
        self.assertAlmostEqual((hi[2] - lo[2]) * sp.SCALE, sp.LENGTH_M, delta=0.02)
        hull = sp.hull_soup().reshape(-1, 3)
        self.assertAlmostEqual(np.ptp(hull[:, 2]) * sp.SCALE, CREW_HULL_M, delta=0.6)

    def test_it_holds_its_triangle_budget(self) -> None:
        total = sum(len(p.mesh.faces) for p in self.parts.values())
        self.assertGreater(total, 20_000)
        self.assertLess(total, CLASS_BUDGETS["small_craft"].triangles)

    def test_every_chunk_has_a_piece_a_joint_and_hit_volumes(self) -> None:
        self.assertEqual({p.group for p in self.parts.values()}, set(asset.CHUNKS))
        self.assertEqual(set(asset.joints(self.parts)), set(asset.CHUNKS))
        for name, part in self.parts.items():
            self.assertTrue(part.collision, name)

    def test_the_hit_volumes_cover_the_craft_and_stand_little_proud_of_it(self) -> None:
        boxes = {name: [(np.asarray(c.center), np.asarray(c.basis), 0.5 * np.asarray(c.size)) for c in part.collision] for name, part in self.parts.items()}
        every = [box for own in boxes.values() for box in own]
        for name, part in self.parts.items():
            points = part.mesh.vertices
            away = np.min([np.linalg.norm(np.maximum(np.abs((points - c) @ b) - h, 0.0), axis=1) for c, b, h in every], axis=0)
            self.assertLess(np.percentile(away, 95), 0.9, name)
            corners = np.concatenate([c + (np.array(np.meshgrid(*[(-1, 1)] * 3)).reshape(3, -1).T * h) @ b.T for c, b, h in boxes[name]])
            lo, hi = part.mesh.bounds()
            self.assertLess(np.max([lo - corners.min(axis=0), corners.max(axis=0) - hi]), 0.9, name)

    def test_only_the_gears_volumes_are_named_after_it_and_come_last(self) -> None:
        moving = [any(name.startswith(chunk) for chunk in self.fold) for name in self.parts]
        self.assertEqual(moving, [part.group in self.fold for part in self.parts.values()])
        self.assertEqual(moving, sorted(moving), "a far mesh's vertex between two volumes stays with the still one")

    def test_pulled_in_the_gear_is_inside_the_mounts_and_the_box(self) -> None:
        up = {name: part["slide"][1] / sp.SCALE for name, part in self.fold.items()}
        still = min(p.mesh.bounds()[0][1] for p in self.parts.values() if p.group not in self.fold)
        for name in self.fold:
            lo, hi = self.parts[name].mesh.bounds()
            self.assertLess(lo[1], 2.0, f"{name} hangs under the craft in flight")
            self.assertGreater(lo[1] + up[name], still, f"{name} no longer reaches lowest")
            self.assertLess(hi[1] + up[name], sp.POD_Y[1] + 0.06, f"{name} does not come out on top")
        reach = {name: self.parts[name].mesh.bounds()[0][1] for name in self.fold}
        self.assertLess(reach["pole_tips"], reach["poles"])
        self.assertLess(reach["wire_tips"], reach["wires"])

    def test_the_four_poles_and_three_of_the_wires_end_in_lamps_the_switch_can_put_out(self) -> None:
        lit = {name: int(np.sum([part.mesh.materials[k].lamp for k in part.mesh.face_material])) for name, part in self.parts.items()}
        one = len(sp.lamp((0.0, 0.0, 0.0), self.style.material("lamp_amber")).faces)
        self.assertEqual(lit["pole_tips"], 4 * one)
        self.assertEqual(lit["wires"] + lit["wire_tips"], 3 * one)
        self.assertEqual(lit["rails_r"], one)

    def test_the_drums_are_striped_in_two_colors_and_the_nose_carries_a_light_bar(self) -> None:
        _, marks = asset.dress(self.authored, asset.SURVEY_LOOK)
        turn = np.linspace(-np.pi, np.pi, 721)[:-1]
        z = 6.4
        ring = np.column_stack([sp.DRUM_X + sp.DRUM_R * np.cos(turn), sp.DRUM_Y + sp.DRUM_R * np.sin(turn), np.full(len(turn), z)]) * sp.SCALE
        ground, dark = (m.params["cover"](ring, np.zeros_like(ring)) for m in marks["drum_r"])
        self.assertTrue(np.all(ground == 1.0))
        self.assertAlmostEqual(float(np.mean(dark)), 0.5, delta=0.02)
        self.assertEqual(int(np.sum(np.diff(np.concatenate([dark, dark[:1]])) > 0.0)), 8, "eight stripes, the seam between two of them unseen")
        glow = next(m for m in marks["hull_bow"] if m.kind == "windows")
        mesh = self.parts["hull_bow"].mesh
        corners = mesh.vertices[mesh.faces]
        normal = np.cross(corners[:, 1] - corners[:, 0], corners[:, 2] - corners[:, 0])
        normal /= np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-12)
        bar = glow.params["cover"](corners.mean(axis=1) * sp.SCALE, normal) > 0.0
        self.assertGreater(int(bar.sum()), 3)
        self.assertGreater(np.ptp(corners[bar][..., 0]) * sp.SCALE, 5.0, "it runs the window's whole width")

    def test_the_thrusters_stand_on_the_skin(self) -> None:
        hull = sp.hull_soup().reshape(-1, 3)
        for name, position, _way in asset.ports(self.parts):
            self.assertLess(np.linalg.norm(hull - position, axis=1).min(), 4.0, name)

    def test_the_pilot_looks_out_through_the_window(self) -> None:
        entry = next(soup for e, soup in source.drawn() if e["part"] == "hood")
        tris = entry[..., :3]
        glass = tris[sp.roles_of("hood", entry) == "canopy_glass"].reshape(-1, 3)
        port = glass[glass[:, 0] < 0.0]
        self.assertLess(port[:, 0].min(), sp.EYE[0])
        self.assertGreater(port[:, 0].max(), sp.EYE[0])
        self.assertLess(port[:, 1].min(), sp.EYE[1])
        self.assertGreater(port[:, 1].max(), sp.EYE[1])
        self.assertLess(port[:, 2].max(), sp.EYE[2], "the glass is ahead of the eye")
        # No face of the hull but the cockpit's own stands before the eye inside the cabin.
        for e, soup in source.drawn():
            roles = sp.roles_of(e["part"], soup)
            inside = sp.in_cabin(soup[..., :3])
            self.assertTrue(all(str(r).startswith("canopy_") for r in roles[inside]), e["id"])
        self.assertTrue(np.isfinite(cockpit.interior().vertices).all())


if __name__ == "__main__":
    unittest.main()
