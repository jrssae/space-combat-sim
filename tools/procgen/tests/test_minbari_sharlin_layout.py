"""``minbari_sharlin`` before it is built (``test_minbari_sharlin.py`` has the files): the outline against the source model beside hulls that
must fail it, no flicker, bleed or loose part, the beams' arcs as the sweep finds them, the paint's places and the rules of its source."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.assets import ASSETS, BUILD_ALONE, NEEDS_SOURCE, PEAK_MB
from tools.procgen.assets import minbari_sharlin as sharlin
from tools.procgen.core import capital as cap
from tools.procgen.parts import capital as cp
from tools.procgen.parts import minbari_sharlin_guns as guns
from tools.procgen.parts import minbari_sharlin_hull as hull
from tools.procgen.parts import minbari_sharlin_source as source
from tools.procgen.styles.minbari_sharlin import HIGHLIGHT, minbari_sharlin
from tools.procgen.tests import beam_checks
from tools.procgen.tests.budget_table import read_budgets
from tools.refview import compare, hull_gates
from tools.refview import minbari_sharlin_guns as sweep

MIN_IOU, CONTROL_MARGIN = 0.98, 0.08  # the model's own faces are drawn, so far above the fleet's 0.90; a wrong hull must fall this far below that
LOOSE_M = 1.5  # the model's own pieces hang together within this; the windows' panes float a little off the skin


class SharlinLayoutTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.modules = cp.with_twins(sharlin.modules())
        cls.parts = [(m.name, m.part.mesh) for m in cls.modules]
        cls.model = source.reference()[0]
        cls.own = {name: np.asarray(faces)[..., :3] for name, faces in source.drawn().items()}

    def test_the_spec_has_no_problems_and_keeps_to_its_class(self) -> None:
        self.assertEqual(cap.problems(sharlin.spec()), [])
        self.assertLessEqual(sum(len(mesh.faces) for _, mesh in self.parts), read_budgets()["capital"].triangles)

    def test_the_outline_is_the_source_models_and_a_wrong_hull_fails(self) -> None:
        score = compare.compare_shapes(self.model, np.concatenate(list(self.own.values())), sharlin.LENGTH_M)
        for view, s in score.views.items():
            self.assertGreaterEqual(s.iou, MIN_IOU, view)
        for side, ratio in score.ratios.items():
            self.assertAlmostEqual(ratio, 1.0, delta=0.005, msg=side)
        without = lambda *names: np.concatenate([f for name, f in self.own.items() if not name.startswith(names)])  # noqa: E731
        for view, wrong in {"side": without("dorsal", "ventral"), "front": without("ventral", "pod"), "top": without("shell")}.items():
            self.assertLess(compare.compare_shapes(self.model, wrong, sharlin.LENGTH_M).views[view].iou, MIN_IOU - CONTROL_MARGIN, f"the {view} view must see what is missing")

    def test_it_is_one_hull(self) -> None:
        self.assertEqual(hull_gates.one_hull([mesh.vertices[mesh.faces] for _, mesh in self.parts], gap_m=LOOSE_M), [])

    def test_nothing_on_it_flickers_or_bleeds(self) -> None:
        self.assertEqual(hull_gates.flicker_scan({"LOD0": self.parts})["LOD0"], [])
        self.assertEqual(hull_gates.bleed_scan(self.parts), [])

    def test_the_arcs_are_what_the_hull_leaves_clear(self) -> None:
        points = sweep.hull_points()
        for seat in guns.seats():
            self.assertLessEqual(seat.arc_deg, sweep.cone(seat, points), seat.name)
            self.assertGreater(seat.arc_deg, 15.0 if seat.name == "small_dish" else 23.0, seat.name)  # the dish's bowl stands round its feed

    def test_every_beam_starts_on_the_hull(self) -> None:
        self.assertEqual(beam_checks.check(self, "minbari_sharlin", self.modules), 21, "nineteen beams, and the second bulb of each stern pair")

    def test_a_beam_leaves_each_kind_of_bulb_that_has_one(self) -> None:
        kinds = [s.kind for s in guns.seats()]
        self.assertEqual((kinds.count(guns.MAIN), kinds.count(guns.SMALL)), (6, 13))
        self.assertEqual((guns.KINDS[guns.MAIN].range_m, guns.KINDS[guns.SMALL].range_m), (9000.0, 3000.0))
        self.assertEqual({s.module for s in guns.seats() if s.kind == guns.MAIN}, {"stalk_1", "pod_r", "pod_l", "stalk_8_r", "stalk_8_l"})

    def test_the_drives_places_lie_within_their_parts(self) -> None:
        for module, (name, at, _share) in hull.DRIVE.items():
            p = hull.regions()[module].faces[..., :3].reshape(-1, 3)
            near = p[np.abs(p - np.array(at)).max(axis=1) < 90.0]
            self.assertTrue(len(near), name)
            self.assertTrue(bool(((p.min(axis=0) <= at) & (p.max(axis=0) >= at)).all()), name)


class SharlinRulesTests(unittest.TestCase):
    def test_registered_and_its_source_is_fetched(self) -> None:
        self.assertEqual(source.missing(), "", "the model is in git under LFS: CI's jobs fetch it")
        self.assertIs(ASSETS[sharlin.ASSET_ID], sharlin.build)
        self.assertIn(sharlin.ASSET_ID, BUILD_ALONE, "a 4 096 px atlas: built alone")
        self.assertIn(sharlin.ASSET_ID, PEAK_MB)
        self.assertIs(NEEDS_SOURCE[sharlin.ASSET_ID], sharlin.missing)

    def test_its_highlight_is_blue_and_its_paint_has_none_of_its_own(self) -> None:
        red, green, blue = HIGHLIGHT["color"]
        self.assertTrue(blue > 2.0 * green and green > red, "blue, a little toward violet")
        self.assertGreater(minbari_sharlin().style.material("hull").albedo[2], minbari_sharlin().style.material("hull").albedo[0])


if __name__ == "__main__":
    unittest.main()
