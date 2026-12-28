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
from tools.procgen.parts import minbari_sharlin_halls as bay
from tools.procgen.parts import minbari_sharlin_hull as hull
from tools.procgen.parts import minbari_sharlin_paint as paint
from tools.procgen.parts import minbari_sharlin_source as source
from tools.procgen.styles.minbari_sharlin import HIGHLIGHT, minbari_sharlin
from tools.procgen.tests import beam_checks
from tools.procgen.tests.budget_table import read_budgets
from tools.refview import compare, hull_gates
from tools.refview import minbari_sharlin_guns as sweep

MIN_IOU, CONTROL_MARGIN = 0.98, 0.08  # the model's own faces are drawn, so far above the fleet's 0.90; a wrong hull must fall this far below that
LOOSE_M = 1.5  # the model's own pieces hang together within this; the windows' panes float a little off the skin


def _inside(points: np.ndarray, corners: np.ndarray) -> np.ndarray:
    """How far inside a convex outline each point (x, y) lies; below 0 outside."""
    out = np.full(len(points), np.inf)
    middle = corners.mean(axis=0)
    for a, b in zip(corners, np.roll(corners, -1, axis=0), strict=True):
        way = np.array([b[1] - a[1], a[0] - b[0]]) / np.hypot(*(b - a))
        way = way if way @ (middle - a) > 0.0 else -way
        out = np.minimum(out, (points - a) @ way)
    return out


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

    def test_the_mouth_is_a_hexagon_wider_than_tall_between_the_four_small_prongs(self) -> None:
        corners = bay.outline(bay.MOUTH)
        self.assertEqual(len(corners), 6)
        self.assertGreater(np.ptp(corners[:, 0]), 1.5 * np.ptp(corners[:, 1]))
        prongs = self.own["stalk_2"].reshape(-1, 3)
        prongs = prongs[prongs[:, 2] > bay.plate_z(prongs[:, 1]) - 3.0]  # where they stand on the plate
        for side in (1.0, -1.0):
            for up in (1.0, -1.0):
                self.assertTrue(((side * prongs[:, 0] > 0.0) & (up * (prongs[:, 1] - bay.MID_Y) > 0.0)).any(), "a prong at each corner")
        off = np.min(-_inside(prongs[:, :2], bay.outline(bay.MOUTH, bay.RIM_M)))
        self.assertGreater(float(off), 0.5, "each clear of the rim")

    def test_nothing_stands_in_the_mouth_and_nothing_beside_it_is_cut_in_half(self) -> None:
        rim = bay.outline(bay.MOUTH, bay.RIM_M)
        for name in ("bow", "stalk_2"):
            p = self.own[name].reshape(-1, 3)
            self.assertLess(float(_inside(p[p[:, 2] < 340.0][:, :2], rim).max()), 0.0, f"{name} keeps off the rim")
        bars = self.own["bow"][(self.own["bow"][..., 2] - bay.plate_z(self.own["bow"][..., 1])).min(axis=1) < -22.0]  # they stand out before the block
        bars = bars[np.abs(bars[..., 0]).max(axis=1) < 10.0][..., 1]
        self.assertFalse(((bars.min(axis=1) > -228.0) & (bars.max(axis=1) < -183.0)).any(), "no scrap of a bar that is gone")
        panes = paint.panes()["bow"][..., :3]
        self.assertGreater(len(panes), 60, "the bow's windows are lit")
        self.assertLess(float(_inside(panes.reshape(-1, 3)[:, :2], rim).max()), 0.0, "no window on the rim or under it")
        tall = np.ptp(panes[..., 1], axis=1)
        self.assertLess(float(np.ptp(tall)), 0.35, "none is cut")

    def test_the_upper_prongs_are_closed_all_round_by_the_mouth(self) -> None:
        """The model has slits there; no line from outside to a prong's middle passes its skin."""
        faces = self.own["stalk_2"]
        off = faces[..., 2] - bay.plate_z(faces[..., 1])
        for (x, y), _ in bay.SLITS:
            for at in (-40.0, -15.0, -3.0):
                cut = off - at
                met = np.zeros(120, dtype=bool)
                for f, d in zip(faces[(cut.min(axis=1) < 0.0) & (cut.max(axis=1) > 0.0)], cut[(cut.min(axis=1) < 0.0) & (cut.max(axis=1) > 0.0)], strict=True):
                    ends = [f[i] + (f[j] - f[i]) * d[i] / (d[i] - d[j]) for i, j in ((0, 1), (1, 2), (2, 0)) if d[i] * d[j] < 0.0]
                    line = np.linspace(ends[0], ends[-1], 40)[:, :2] - (x, y)
                    near = np.hypot(*line.T) < 7.0
                    met[(np.degrees(np.arctan2(line[near, 1], line[near, 0])) // 3.0).astype(int) % 120] = True
                self.assertEqual(list(np.flatnonzero(~met) * 3), [], f"open at these degrees, {at} m from the plate")

    def test_the_rib_holes_are_the_models_own(self) -> None:
        """Round the two aftmost holes of each side lies as much skin as in the model, as round the others: no hall, no mouth, nothing cut away."""
        shell = np.concatenate([self.own["shell"], self.own["rib_r"], self.own["rib_l"]])
        places = np.array([(a, b, 1.0 - a - b) for a in np.linspace(0.05, 0.95, 10) for b in np.linspace(0.05, 0.95, 10) if a + b < 1.0])

        def skin(faces: np.ndarray, at: tuple[float, float, float]) -> float:
            area = 0.5 * np.linalg.norm(np.cross(faces[:, 1] - faces[:, 0], faces[:, 2] - faces[:, 0]), axis=1)
            inside = (np.abs(np.einsum("wk,fkc->fwc", places, faces) - at) < 20.0).all(axis=2)
            return float((area * inside.mean(axis=1)).sum())

        for side in (1.0, -1.0):
            for x, y, z in ((126.9, -105.0, 892.0), (130.3, -107.1, 811.7)):
                self.assertGreater(skin(shell, (side * x, y, z)), 0.7 * skin(self.model[..., :3], (side * x, y, z)))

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
