"""``vorlon_destroyer`` (the Vorlon transport, 100 m) on the capital framework, from its source model (under Git LFS;
docs/assets-capital/ships/vorlon_destroyer.md). The spec holds together inside its class budget, the outline is the model's with the petals
open and closed, the petals are one shape turned round four hinges, the beams and the drive are where the decisions put them, and the lights
lie where the ship has them.

The modules are drawn once; no asset is built here (the build's own checks are the framework's).
"""

from __future__ import annotations

import functools
import unittest

import numpy as np

from tools.procgen.assets import ASSETS, NEEDS_SOURCE
from tools.procgen.assets import vorlon_destroyer as vt
from tools.procgen.core import capital as cap
from tools.procgen.core import loadout
from tools.procgen.core.budgets import CLASS_BUDGETS
from tools.procgen.parts import capital as cp
from tools.procgen.parts import vorlon_destroyer_hull as hull
from tools.procgen.parts import vorlon_destroyer_source as source
from tools.procgen.parts.vorlon_ship import SWING_DEG
from tools.procgen.styles import vorlon_destroyer as look
from tools.procgen.tests import beam_checks
from tools.refview import compare


@functools.lru_cache(maxsize=1)
def _spec() -> cap.CapitalSpec:
    return vt.spec()


@functools.lru_cache(maxsize=1)
def _modules() -> list[cp.Module]:
    return cp.with_twins(_spec().modules)


def _tris(petals: bool) -> np.ndarray:
    return np.concatenate([m.part.mesh.vertices[m.part.mesh.faces] for m in _modules() if (m.section in hull.PETALS) == petals])


def _around(tris: np.ndarray) -> np.ndarray:
    return np.concatenate([source.turned(tris, 90.0 * k) for k in range(4)])


@unittest.skipIf(vt.missing(), vt.missing())
class VorlonDestroyerTest(unittest.TestCase):
    def test_it_is_registered_and_waits_for_the_source_model(self) -> None:
        self.assertIs(ASSETS[vt.ASSET_ID], vt.build)
        self.assertIn(vt.ASSET_ID, NEEDS_SOURCE)

    def test_the_spec_holds_together_inside_its_class(self) -> None:
        self.assertEqual(cap.problems(_spec()), [])
        self.assertAlmostEqual(sum(s.hull_share for s in cap.all_sections(_spec())), 1.0, places=6)
        self.assertLessEqual(sum(len(m.part.mesh.faces) for m in _modules()), CLASS_BUDGETS[vt.SHIP_CLASS].triangles)

    def test_its_outline_is_the_models_with_the_petals_open_and_closed(self) -> None:
        ours = _tris(False), _tris(True)
        shut = _around(source.shut(np.concatenate(source.petal())))
        for name, model, mine in (("open", source.widened(source.file_petal(True)), ours[1]), ("closed", source.file_petal(False), shut)):
            result = compare.compare_shapes(np.concatenate([source.body(), _around(model)]), np.concatenate([ours[0], mine]), source.LENGTH_M)
            self.assertEqual(compare.judge({n: v.iou for n, v in result.views.items()}, result.ratios), [], name)
            self.assertGreater(min(v.iou for v in result.views.values()), 0.96, name)

    def test_the_petals_widen_to_eighteen_meters_and_draw_in_to_about_ten(self) -> None:
        leaf = source.petal()[0].reshape(-1, 3)
        along = np.hypot(leaf[:, 0] - source.HINGE_OUT_M, leaf[:, 2] - source.HINGE_Z)
        horns = leaf[along > along.max() - 0.05]
        self.assertAlmostEqual(np.ptp(horns[:, 1]), source.HORNS_M, delta=1.0)
        self.assertAlmostEqual(np.ptp(source.shut(horns)[:, 1]), 9.8, delta=0.5)
        self.assertLess(np.hypot(*source.shut(leaf)[:, :2].T).max(), 11.0, "closed, they lie on the hull")

    def test_each_petal_hangs_on_its_own_hinge_and_closes_toward_the_hull(self) -> None:
        pieces = {p.name: p for p in _spec().pieces if p.name in hull.PETALS}
        self.assertEqual(set(pieces), set(hull.PETALS))
        for name, piece in pieces.items():
            self.assertEqual((piece.closed_deg, piece.closed_width, piece.move_s), (source.CLOSED_DEG, source.CLOSED_WIDTH, hull.MOVE_S))
            points = np.concatenate([m.part.mesh.vertices for m in _modules() if m.section == name]) - piece.pivot
            axis, turn = np.asarray(piece.axis), np.radians(piece.closed_deg)
            closed = points * np.cos(turn) + np.cross(axis, points) * np.sin(turn) + np.multiply.outer(points @ axis, axis) * (1.0 - np.cos(turn))
            reach = [np.hypot(*(p + piece.pivot)[:, :2].T).max() for p in (points, closed)]
            self.assertGreater(reach[0], 30.0, name)
            self.assertLess(reach[1], 17.0, f"{name}, before it draws in")
            self.assertAlmostEqual(float(np.abs(axis @ np.asarray(piece.pivot))), 0.0, places=6, msg="it draws in evenly on both sides")

    def test_its_beams_meet_midway_between_the_prongs_tips(self) -> None:
        points = {h.name: h for m in _modules() for h in m.hardpoints}
        emitters = [h for h in points.values() if h.kind == cp.EMITTER]
        self.assertEqual({h.name for h in emitters}, {"emitter_top", "emitter_bottom", "emitter_r", "emitter_l"})
        np.testing.assert_allclose(np.mean([h.position for h in emitters], axis=0)[:2], (0.0, 0.0), atol=1e-3)
        for h in emitters:
            self.assertLess(h.position[2], 0.3, "at the very tip, so the point is between the ends, not ahead of them")
            self.assertGreater(float(np.dot(h.forward, np.subtract(_spec().meeting_point.position, h.position))), 0.0)
        beam = points["main_beam"]
        self.assertEqual((tuple(beam.position), beam.params["arc_deg"]), (hull.MEETING_POINT, SWING_DEG))
        self.assertEqual(beam_checks.check(self, vt.ASSET_ID, _modules()), 1)
        built = {"weapons": [{"name": "main_beam", "weapon": beam.params["weapon"], "kind": beam.kind}]}
        self.assertEqual(loadout.problems(built, loadout.read(), vt.ASSET_ID), [])

    def test_the_ring_is_the_drive_lit_in_its_slots_alone(self) -> None:
        drives = [h for m in _modules() for h in m.hardpoints if h.kind == cp.ENGINE]
        self.assertEqual(len(drives), 1)
        out, z = 3.4, 98.05
        at = lambda deg: (out * np.cos(np.radians(deg)), out * np.sin(np.radians(deg)), z)  # noqa: E731
        lit = hull.drive_glow(np.array([at(0.0), at(22.5), at(11.25), (0.0, 0.0, 100.0), (6.0, 0.0, 90.0)]), np.tile([0.0, 0.0, 1.0], (5, 1)))
        side = hull.drive_glow(np.array([(4.3, 0.0, z)]), np.array([(1.0, 0.0, 0.0)]))
        self.assertEqual(float(side[0]), 0.0, "none on the stern's side")
        self.assertGreater(float(lit[:2].min()), 0.9)
        self.assertLess(float(lit[2:].max()), 0.3)

    def test_one_in_five_is_red_and_the_petals_glow_faintly_under_their_blotches(self) -> None:
        surface = _spec().style.surface
        self.assertEqual(surface["sheen"]["variant_share"], 0.2)
        self.assertEqual(surface["sheen"]["variant_all"], 0.0)
        self.assertEqual(vt.spec(red=True).style.surface["sheen"]["variant_all"], 1.0)
        self.assertGreater(surface["pattern_dims_glow"], 0.5)
        self.assertLess(look.PETAL_GLOW[1], 0.1 * look.DRIVE_GLOW[1])


if __name__ == "__main__":
    unittest.main()
