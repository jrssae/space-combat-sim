"""``shadow_battlecrab`` at its three sizes (1 000, 1 500 and 2 000 m across): one shape on the capital framework, measured from
its source model (under Git LFS; docs/assets-capital/ships/shadow_battlecrab.md). The spec holds together, the sizes are one
shape, the hardpoints are where the decisions put them, the limbs end rounded, the hull is one piece inside its class budget,
the body's collision keeps to its skin, and the skin's numbers reach the manifest's surfaces with the two states at rest.

The modules are drawn once; no asset is built here (the build's own checks are the framework's).
"""

from __future__ import annotations

import functools
import re
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS, NEEDS_SOURCE
from tools.procgen.assets import shadow_battlecrab as crab
from tools.procgen.core import capital as cap
from tools.procgen.core import loadout
from tools.procgen.core.budgets import CLASS_BUDGETS
from tools.procgen.parts import capital as cp
from tools.procgen.parts import shadow_battlecrab_collision as collision
from tools.procgen.parts import shadow_battlecrab_hull as hull
from tools.procgen.parts import shadow_battlecrab_limbs as limbs
from tools.procgen.styles import shadow_battlecrab as look
from tools.procgen.tests import beam_checks
from tools.refview import hull_gates

REPO = Path(__file__).resolve().parents[3]
IDS = (crab.ASSET_ID, crab.ASSET_ID_1500, crab.ASSET_ID_2000)


@functools.lru_cache(maxsize=1)
def _modules() -> list[cp.Module]:
    return crab.modules()


@unittest.skipIf(crab.missing(), crab.missing())
class ShadowBattlecrabTest(unittest.TestCase):
    def test_the_three_sizes_are_registered_and_wait_for_the_source_model(self) -> None:
        for asset_id in IDS:
            self.assertIn(asset_id, ASSETS)
            self.assertIn(asset_id, NEEDS_SOURCE)

    def test_the_spec_holds_together_and_names_no_jump_point(self) -> None:
        spec = crab.spec()
        self.assertEqual(cap.problems(spec), [])
        self.assertIsNone(spec.jump_point)
        self.assertAlmostEqual(sum(s.hull_share for s in cap.all_sections(spec)), 1.0, places=6)

    def test_the_hull_spans_a_thousand_meters_and_fits_its_class(self) -> None:
        vertices = np.concatenate([m.part.mesh.vertices for m in cp.with_twins(_modules())])
        span, height, length = np.ptp(vertices, axis=0)
        self.assertAlmostEqual(span, 1000.0, delta=10.0)
        self.assertAlmostEqual(length, 427.0, delta=5.0)
        self.assertAlmostEqual(height, 207.0, delta=5.0)
        triangles = sum(len(m.part.mesh.faces) for m in cp.with_twins(_modules()))
        self.assertLessEqual(triangles, CLASS_BUDGETS[crab.SHIP_CLASS].triangles)

    def test_the_bigger_hulls_are_the_same_shape_grown(self) -> None:
        small = {m.name: m for m in _modules()}
        for asset_id in IDS[1:]:
            k = crab.SCALE[asset_id]
            for m in crab.modules(asset_id):
                np.testing.assert_allclose(m.part.mesh.vertices, k * small[m.name].part.mesh.vertices, atol=1e-6)
                for grown, own in zip(m.hardpoints, small[m.name].hardpoints, strict=True):
                    np.testing.assert_allclose(grown.position, k * np.asarray(own.position), atol=1e-6)

    def test_the_hardpoints_are_the_decided_ones(self) -> None:
        points = {h.name: h for m in cp.with_twins(_modules()) for h in m.hardpoints}
        self.assertEqual({n for n, h in points.items() if h.kind == cp.BEAM}, {"beam_a", "beam_b"})
        for name in ("beam_a", "beam_b"):
            self.assertEqual(points[name].params["arc_deg"], hull.BEAM_SWING_DEG)
            self.assertEqual(points[name].params["weapon"], "ancient_slicer")
            self.assertEqual(points[name].position[0], 0.0)  # both on the middle line
        self.assertEqual(tuple(points["beam_a"].forward), (0.0, 0.0, -1.0))
        self.assertEqual(tuple(points["beam_b"].forward), (0.0, -1.0, 0.0))
        # A beam starts off the skin, as far as decided, straight out of its mouth.
        field = hull.body_field()
        for name, off in (("beam_a", hull.MOUTH_A_STANDS_OFF_M), ("beam_b", hull.MOUTH_B_STANDS_OFF_M)):
            at, way = np.asarray(points[name].position), np.asarray(points[name].forward)
            self.assertGreater(float(field(at[None, :])[0]), 0.0)
            self.assertAlmostEqual(float(field((at - off * way)[None, :])[0]), 0.0, delta=0.5)
        ball = points["collapse_ball"]
        self.assertEqual(ball.params["role"], "muzzle")
        self.assertGreater(float(hull.body_field()(np.asarray(ball.position)[None, :])[0]), 0.5 * hull.BALL_RADIUS_M)  # off the skin
        exits = [h for n, h in points.items() if n.startswith("fighter_")]
        self.assertEqual(len(exits), 6)
        self.assertTrue(all(h.params["role"] == "fighter_exit" and tuple(h.forward) == (0.0, -1.0, 0.0) for h in exits))
        self.assertFalse(any(h.kind in (cp.ENGINE, cp.BAY, cp.DOOR, cp.LIGHT) for h in points.values()))

    def test_every_beam_starts_on_the_hull_but_the_front_one(self) -> None:
        self.assertEqual(beam_checks.check(self, crab.ASSET_ID, cp.with_twins(_modules())), 2)
        for asset_id in IDS[1:]:  # the lower mouth keeps to the skin on the bigger hulls too
            self.assertLessEqual(beam_checks.off_the_hull(cp.with_twins(crab.modules(asset_id)))["beam_b"], beam_checks.OFF_M)

    def test_it_carries_its_loadout_but_the_fighters_no_one_has_built(self) -> None:
        built = {"weapons": [{"name": h.name, "weapon": h.params["weapon"], "kind": h.kind} for m in _modules() for h in m.hardpoints if h.kind == cp.BEAM]}
        for asset_id in IDS:
            found = loadout.problems(built, loadout.read(), asset_id)
            self.assertEqual(len(found), 1, found)  # they pass out through the skin: marks, not bays
            self.assertIn("bays launch", found[0])

    def test_every_limb_ends_rounded_where_the_model_ends(self) -> None:
        for limb in limbs.limbs():
            share = limbs.sized(limb, np.array([limb.length - limbs.CAP * float(limb.wide[-1]), limb.length - 1e-3, limb.length]))
            self.assertAlmostEqual(float(share[0]), 1.0, places=6)  # full size where the dome starts
            self.assertLess(float(share[1]), 0.1)  # and closed at the tip: neither cut flat ...
            dome = limbs.CAP * float(limb.wide[-1])
            self.assertGreaterEqual(dome, 1.0)  # ... nor a needle: the dome is as long as the limb is wide there
            mesh = limbs.skin(limb, _modules()[0].part.mesh.materials[0])
            self.assertLess(float(np.linalg.norm(mesh.vertices - limb.points[-1], axis=1).min()), 0.05)

    def test_the_hull_is_one_piece(self) -> None:
        parts = [m.part.mesh.vertices[m.part.mesh.faces] for m in cp.with_twins(_modules())]
        self.assertEqual(hull_gates.one_hull(parts), [])

    def test_the_bodys_collision_keeps_to_its_skin(self) -> None:
        field = hull.body_field()
        shapes = [s for m in _modules() if not m.name.startswith("limb_") for s in m.shapes]
        self.assertLessEqual(len(shapes), 110)
        worst = max(collision.stands_off(s, field) for s in shapes)
        self.assertLessEqual(worst, hull.BODY_TOLERANCE_M + 1.0)  # the kept hulls have more corners than the searched ones
        # Both sides collide alike: a hull has its mirror image among them, or lies across the middle line.
        middles = np.array([s.points.mean(axis=0) for s in shapes])
        for shape, middle in zip(shapes, middles, strict=True):
            twin = float(np.linalg.norm(middles - middle * [-1.0, 1.0, 1.0], axis=1).min())
            self.assertTrue(twin < 0.05 or shape.points[:, 0].min() < 0.0 < shape.points[:, 0].max(), shape.name)

    def test_the_skin_keeps_its_size_and_rests_dark(self) -> None:
        small, big = crab.skin(crab.ASSET_ID), crab.skin(crab.ASSET_ID_2000)
        self.assertEqual((small.cell_m, small.cell_step, small.cell_steps, small.glow_cell_m), (big.cell_m, big.cell_step, big.cell_steps, big.glow_cell_m))
        np.testing.assert_allclose(big.glow_origin, 2.0 * np.asarray(small.glow_origin), atol=1e-3)
        np.testing.assert_allclose(big.body_radii, 2.0 * np.asarray(small.body_radii), atol=1e-3)
        surface = crab.spec().style.surface["shadow_skin"]
        self.assertEqual(set(surface), {f.name for f in look.ShadowSkin.__dataclass_fields__.values()})
        self.assertNotIn("vein_glow", surface)  # the two states are a ship's own numbers, at rest unless the game drives them
        self.assertNotIn("phase", surface)
        np.testing.assert_allclose(big.glow_radii, 2.0 * np.asarray(small.glow_radii), atol=1e-3)
        self.assertLess(small.glow_limb_to * max(small.glow_radii), 1.2 * max(small.body_radii))  # the veins end a short way up the limbs
        self.assertLess(max(small.shine_colour) - min(small.shine_colour), 0.03)  # a neutral shine, and
        self.assertGreaterEqual(small.shine_colour[2], small.shine_colour[0])  # never a warm one
        self.assertLess(max(small.shine_colour), 0.08)  # wet skin, not a mirror
        self.assertLess(small.wet_roughness, small.hide_roughness)  # a glossy film over a rougher hide
        self.assertLess(small.shine_limit, 0.8)  # no highlight goes white
        self.assertLess(max(*look.PAINT, *small.hide_colour), 0.01)  # black under it
        self.assertLess(max(small.web_colour), 0.02)  # the net is a dark gray

    def test_the_shader_has_the_styles_numbers(self) -> None:
        source = (REPO / "assets/shaders/hull_shadow_skin.gdshaderinc").read_text(encoding="utf-8")
        numbers = dict(re.findall(r"^uniform \w+ (\w+) = ([^;]+);", source, re.M))
        for name, value in look.ShadowSkin().to_json().items():
            self.assertIn(name, numbers)
            found = [float(v) for v in re.sub(r"^vec3|[()]", "", numbers[name]).split(",")]
            size = len(value) if isinstance(value, list) else 1  # vec3(0.0) is short for three
            np.testing.assert_allclose(np.broadcast_to(found, size), value, atol=1e-9, err_msg=name)


if __name__ == "__main__":
    unittest.main()
