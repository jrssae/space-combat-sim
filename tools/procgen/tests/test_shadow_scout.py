"""``shadow_scout`` on the capital framework, measured from its source model (under Git LFS;
docs/assets-capital/ships/shadow_scout.md): the spec holds together, the hull keeps the model's shape but for the pit in its back, it
is one piece inside its class budget, its one gun stands clear of the head and carries the loadout's weapon, nothing on it lights or
opens, and the skin is the battlecrab's at rest.

The modules are drawn once; no asset is built here (the build's own checks are the framework's).
"""

from __future__ import annotations

import functools
import unittest

import numpy as np

from tools.procgen.assets import ASSETS, NEEDS_SOURCE
from tools.procgen.assets import shadow_scout as scout
from tools.procgen.core import capital as cap
from tools.procgen.core import loadout
from tools.procgen.core.budgets import CLASS_BUDGETS
from tools.procgen.parts import capital as cp
from tools.procgen.parts import shadow_scout_hull as hull
from tools.procgen.styles import shadow_battlecrab as crab_look
from tools.procgen.styles import shadow_craft as look
from tools.refview import compare, hull_gates


@functools.lru_cache(maxsize=1)
def _whole() -> tuple[cp.Module, ...]:
    return tuple(cp.with_twins(scout.modules()))


@unittest.skipIf(scout.missing(), scout.missing())
class ShadowScoutTest(unittest.TestCase):
    def test_it_is_registered_and_waits_for_its_source_model(self) -> None:
        self.assertIs(ASSETS[scout.ASSET_ID], scout.build)
        self.assertIn(scout.ASSET_ID, NEEDS_SOURCE)

    def test_the_spec_holds_together_and_names_no_jump_point(self) -> None:
        spec = scout.spec()
        self.assertEqual(cap.problems(spec), [])
        self.assertIsNone(spec.jump_point)
        self.assertAlmostEqual(sum(s.hull_share for s in cap.all_sections(spec)), 1.0, places=6)
        self.assertEqual({s.name for s in cap.all_sections(spec)}, {"head", "body", "upper_r", "upper_l", "lower_r", "lower_l"})

    def test_it_is_two_hundred_meters_of_the_models_shape(self) -> None:
        points, faces, _ = hull.shell()
        self.assertAlmostEqual(float(np.ptp(points[:, 2])), hull.LENGTH_M, delta=2.0)
        result = compare.compare_shapes(hull.reference(), points[faces], hull.LENGTH_M)
        self.assertEqual(compare.judge({n: v.iou for n, v in result.views.items()}, result.ratios), [])
        self.assertGreater(min(v.iou for v in result.views.values()), 0.97)
        self.assertLessEqual(len(faces), CLASS_BUDGETS[scout.SHIP_CLASS].triangles)

    def test_the_hull_is_one_piece_and_the_pit_in_its_back_is_filled(self) -> None:
        self.assertEqual(hull_gates.one_hull([m.part.mesh.vertices[m.part.mesh.faces] for m in _whole()]), [])
        model = hull.reference().reshape(-1, 3)
        points, _, _ = hull.shell()
        pit = lambda p: float(p[hull.in_back_pit(p, 0.5)][:, 1].min())  # noqa: E731
        self.assertGreater(pit(points), pit(model) + 2.0, "the show's ship has none there")

    def test_its_one_gun_stands_clear_in_the_heads_cleft(self) -> None:
        guns = [h for m in _whole() for h in m.hardpoints if h.kind == cp.TURRET]
        self.assertEqual([h.name for h in guns], ["bolt_head"])
        self.assertEqual((guns[0].params["weapon"], guns[0].params["traverse_deg"]), (hull.GUN_WEAPON, 180.0))
        self.assertEqual((tuple(guns[0].up), guns[0].params["elevation_deg"][0]), ((0.0, 0.0, -1.0), 90.0 - hull.GUN_SWING_DEG), "a cone round the bow")
        points, _, _ = hull.shell()
        gap = float(np.linalg.norm(points - np.array(guns[0].position), axis=1).min())
        self.assertTrue(0.3 < gap < 6.0, f"{gap:.1f} m from the skin: out of it and still at the head")

    def test_it_carries_its_loadout(self) -> None:
        built = {"weapons": [{"name": h.name, "weapon": h.params["weapon"], "kind": h.kind} for m in _whole() for h in m.hardpoints if h.kind == cp.TURRET]}
        self.assertEqual(loadout.problems(built, loadout.read(), scout.ASSET_ID), [])

    def test_nothing_on_it_lights_or_opens(self) -> None:
        kinds = {h.kind for m in _whole() for h in m.hardpoints}
        self.assertEqual(kinds & {cp.ENGINE, cp.BAY, cp.DOOR, cp.LIGHT}, set())

    def test_its_skin_is_the_battlecrabs_and_rests_dark(self) -> None:
        skin = look.SCOUT
        for name in ("shine_colour", "hide_share", "hide_roughness", "shine_limit", "web_shine", "hide_colour", "ambient_share", "cell_relief"):
            self.assertEqual(getattr(skin, name), getattr(crab_look.SKIN, name), name)
        self.assertLess(skin.cell_m, 0.5 * crab_look.SKIN.cell_m, "as many cells across the smaller body")
        self.assertGreater(skin.web_width, crab_look.SKIN.web_width, "in a wider net")
        self.assertLess(skin.wet_roughness, crab_look.SKIN.wet_roughness, "and no duller for it")
        self.assertEqual(skin.glow_energy, 0.0, "no jump point weapon, no veins")
        self.assertEqual(set(scout.spec().style.surface["shadow_skin"]), set(crab_look.SKIN.to_json()))


if __name__ == "__main__":
    unittest.main()
