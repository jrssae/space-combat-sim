"""``centauri_primus`` before it is built (``test_centauri_primus.py`` has the files): the outline against the source model beside hulls that
must fail it, the wings alike on both sides, no flicker, bleed or loose part, the marks in their places, the turrets' models, and the rules
of its source and its paint."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.assets import ASSETS, BUILD_ALONE, NEEDS_SOURCE, PEAK_MB
from tools.procgen.assets import centauri_primus as primus
from tools.procgen.core import capital as cap
from tools.procgen.core import collision as col
from tools.procgen.parts import capital as cp
from tools.procgen.parts import capital_gun_rigs as rigs
from tools.procgen.parts import centauri_primus_guns as guns
from tools.procgen.parts import centauri_primus_hull as hull
from tools.procgen.parts import centauri_primus_marks as marks
from tools.procgen.parts import centauri_primus_source as source
from tools.procgen.styles.centauri_primus import GROOVE_PROUD_M, LIGHTS, centauri_primus, trims, turret_style
from tools.procgen.tests.budget_table import read_budgets
from tools.refview import centauri_primus_guns as found
from tools.refview import compare, hull_gates

LENGTH_M, SPAN_M, HEIGHT_M = 1670.0, 935.1, 299.3  # the source model's box
MIN_IOU, CONTROL_MARGIN = 0.985, 0.1  # the model's own faces are drawn, so far above the fleet's 0.90; a wrong hull must fall this far below that


def topmost(faces: np.ndarray, x: np.ndarray, z: np.ndarray, up: int) -> tuple[np.ndarray, np.ndarray]:
    """The face an eye above (``up`` 1) or below (-1) meets first at each point of a grid, -1 for none, and how far up it is met."""
    face, height = np.full(len(x), -1), np.full(len(x), -np.inf)
    a, b, c = faces[:, 0, :3], faces[:, 1, :3], faces[:, 2, :3]
    det = (b[:, 0] - a[:, 0]) * (c[:, 2] - a[:, 2]) - (c[:, 0] - a[:, 0]) * (b[:, 2] - a[:, 2])
    order = np.argsort(z, kind="stable")
    for k in np.flatnonzero(np.abs(det) > 1e-6):
        lo, hi = np.searchsorted(z[order], (faces[k, :, 2].min(), faces[k, :, 2].max()))
        at = order[lo:hi]
        at = at[(x[at] >= faces[k, :, 0].min()) & (x[at] <= faces[k, :, 0].max())]
        u = ((x[at] - a[k, 0]) * (c[k, 2] - a[k, 2]) - (c[k, 0] - a[k, 0]) * (z[at] - a[k, 2])) / det[k]
        v = ((b[k, 0] - a[k, 0]) * (z[at] - a[k, 2]) - (x[at] - a[k, 0]) * (b[k, 2] - a[k, 2])) / det[k]
        y = up * (a[k, 1] + u * (b[k, 1] - a[k, 1]) + v * (c[k, 1] - a[k, 1]))
        on = (u >= 0.0) & (v >= 0.0) & (u + v <= 1.0) & (y > height[at])
        face[at[on]], height[at[on]] = k, y[on]
    return face, height


class PrimusLayoutTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.modules = cp.with_twins(primus.modules())
        cls.parts = [(m.name, m.part.mesh) for m in cls.modules]
        cls.shells = [(e, np.asarray(s)[..., :3]) for e, s in source.drawn()]
        tris, shell = source.reference()
        cls.plain = tris[~np.isin(shell, list(found.driver_shells()))]  # the model without the mass driver this ship does not carry
        turrets = np.concatenate([m.vertices[m.faces] for name, m in guns.at_rest(turret_style()) if "small_low" not in name])  # which the model leaves off
        cls.own = np.concatenate([*(s for _, s in cls.shells), turrets])

    def test_the_spec_has_no_problems(self) -> None:
        self.assertEqual(cap.problems(primus.spec()), [])

    def test_the_class_sets_its_triangles(self) -> None:
        self.assertLessEqual(sum(len(mesh.faces) for _, mesh in self.parts), read_budgets()["capital"].triangles)

    def test_the_outline_is_the_source_models_and_a_wrong_hull_fails(self) -> None:
        score = compare.compare_shapes(self.plain, self.own, LENGTH_M)
        for view, s in score.views.items():
            self.assertGreaterEqual(s.iou, MIN_IOU, view)
        for side, ratio in score.ratios.items():
            self.assertAlmostEqual(ratio, 1.0, delta=0.005, msg=side)
        without = lambda names: np.concatenate([s for e, s in self.shells if e["name"] not in names])  # noqa: E731
        controls = {"top": without(("wing_inner", "wing_outer", "edge_tube")), "side": without(("fin", "fin_rod", "prong", "prong_rod")), "front": without(("fin", "wing_outer", "wing_inner", "edge_tube", "tip_fin"))}
        for view, wrong in controls.items():
            self.assertLess(compare.compare_shapes(self.plain, wrong, LENGTH_M).views[view].iou, MIN_IOU - CONTROL_MARGIN, f"the {view} view must see what is missing")

    def test_the_rounded_parts_keep_to_the_model(self) -> None:
        """Rounder parts get more faces, not another shape: each stays within 3 m of the model's own shell and near its volume."""
        tris, shell = source.reference()
        volume = lambda t: abs(float(np.einsum("ij,ij->", t[:, 0], np.cross(t[:, 1], t[:, 2])))) / 6.0  # noqa: E731
        for e, own in self.shells:
            if e["name"] in ("spike", *source.CURVED) and e["box"][3] > 0.0:
                model = tris[shell == e["id"]]
                self.assertAlmostEqual(volume(own) / volume(model), 1.0, delta=0.05, msg=e["name"])
                middle = 0.5 * (model.min(axis=(0, 1)) + model.max(axis=(0, 1)))
                for z in (middle[2] - 5.0, middle[2] + 5.0):
                    a, b = (compare.clip_slab(t, 2, z - 1.0, z + 1.0) for t in (model, own))
                    np.testing.assert_allclose(b.max(axis=(0, 1)), a.max(axis=(0, 1)), atol=3.0, err_msg=e["name"])

    def test_it_is_one_hull(self) -> None:
        self.assertEqual(hull_gates.one_hull([mesh.vertices[mesh.faces] for _, mesh in self.parts], gap_m=marks.PANE_OFF_M + 0.02), [], "nothing hangs free but the thin windows")

    def test_nothing_on_it_flickers_or_bleeds(self) -> None:
        self.assertEqual(hull_gates.flicker_scan({"LOD0": self.parts})["LOD0"], [])
        self.assertEqual(hull_gates.bleed_scan(self.parts), [])
        for kind in guns.KINDS:
            own = [(f"{node.name}_{part}", mesh) for node in guns.rig(kind, turret_style()).nodes for part, mesh in node.meshes]
            self.assertEqual(hull_gates.flicker_scan({"LOD0": own})["LOD0"], [], kind)
            self.assertEqual(hull_gates.bleed_scan(own), [], kind)

    def test_the_two_sides_wings_wear_the_same_paint(self) -> None:
        """Red, gray, gold or border: what an eye above or below a wing sees at a point is what it sees at the point mirrored. One panel
        face gone gray to port must fail it."""
        x, z = (g.ravel() for g in np.meshgrid(np.arange(100.0, 470.0, 1.5), np.arange(560.0, 1010.0, 1.5)))
        style, covers = centauri_primus().style, {}
        for key, mark in marks.markings(trims(), LIGHTS):
            if key.startswith("wing_"):
                covers.setdefault(key, []).append(mark)

        def seen(side: int, up: int, gray: int = -1) -> np.ndarray:
            color, height = np.zeros((len(x), 3)), np.full(len(x), -np.inf)
            for name in ("wing_inner", "wing_outer"):
                key = f"{name}_{'r' if side > 0 else 'l'}"
                faces = np.concatenate([np.asarray(s) for _, s in hull.regions()[key][1]])
                roles = np.concatenate([hull.roles_of(part, s) for part, s in hull.regions()[key][1]])
                albedo = np.array([style.material(r).albedo for r in roles])
                if gray >= 0 and name == "wing_inner":
                    panel = np.flatnonzero((roles == "red") & (up * faces[:, 0, 4] > 0.9))
                    area = np.abs(np.cross(faces[panel, 1, :3] - faces[panel, 0, :3], faces[panel, 2, :3] - faces[panel, 0, :3])[:, 1])
                    albedo[panel[np.argsort(-area)[gray]]] = style.material("hull").albedo
                face, y = topmost(faces, side * x, z, up)
                hit = np.flatnonzero((face >= 0) & (y > height))
                p, f = np.stack([side * x[hit], up * y[hit], z[hit]], axis=1), faces[face[hit], :, :3]
                n = np.cross(f[:, 1] - f[:, 0], f[:, 2] - f[:, 0])
                n /= np.linalg.norm(n, axis=1, keepdims=True)
                out = albedo[face[hit]]
                for mark in covers[key]:
                    lies = np.asarray(mark.params["cover"](p, n))[:, None]
                    out = out * (1.0 - lies) + lies * np.asarray(mark.colour)
                color[hit], height[hit] = out, y[hit]
            return color

        differ = lambda a, b: float((np.abs(a - b).max(axis=1) > 0.02).sum()) * 1.5**2  # noqa: E731 (m2)
        for up in (1, -1):
            starboard, port = seen(1, up), seen(-1, up)
            self.assertGreater(int((starboard.max(axis=1) > 0.0).sum()), 20000, "most of the wing is looked at")
            self.assertLess(differ(starboard, port), 60.0, "above" if up > 0 else "below")
            self.assertGreater(differ(starboard, seen(-1, up, gray=0)), 300.0, "a gray face in the red is seen")

    def test_the_two_sides_wings_have_the_same_top_and_bottom(self) -> None:
        """No hole on one side: over the inner wings the hull is met as high to port as to starboard."""
        x, z = (g.ravel() for g in np.meshgrid(np.arange(205.0, 345.0, 1.5), np.arange(560.0, 1010.0, 1.5)))
        near = [(e, np.asarray(s)) for e, s in source.drawn() if e["name"] in ("wing_inner", "fitting", "body") and e["box"][2] < 1060.0 and e["box"][5] > 560.0]
        for up in (1, -1):
            starboard, port = (topmost(np.concatenate([s for _, s in near]), side * x, z, up)[1] for side in (1, -1))
            self.assertLess(int((np.abs(starboard - port) > 1.0).sum()), 30, "above" if up > 0 else "below")
            holed = topmost(np.concatenate([s for e, s in near if e["id"] != source.MIRRORED[-1] or e["box"][0] > 0.0]), -x, z, up)[1]
            if up > 0:
                self.assertGreater(int((np.abs(starboard - holed) > 1.0).sum()), 300, "without the recess's floor to port it sees the hole")

    def test_a_prongs_grooves_sink_under_its_skin(self) -> None:
        """Seen from the gap between the prongs the strips stand proud of the prong's side; moved out by the depth the shader sinks them from
        afar, they are behind it. ``topmost`` looks along y, so the ship lies on its side here: up is toward the gap."""
        prong = [(e["name"] == "groove", np.stack([s[..., 1], -s[..., 0], s[..., 2]], axis=2)) for e, s in self.shells
                 if s[..., 0].min() > 60.0 and s[..., 2].min() < 900.0]
        strips, skin = (np.concatenate([s for groove, s in prong if groove == want]) for want in (True, False))
        out = np.cross(strips[:, 1] - strips[:, 0], strips[:, 2] - strips[:, 0])
        long = strips[(out[:, 1] > 0.7 * np.linalg.norm(out, axis=1)) & (np.ptp(strips[..., 2], axis=1) > 5.0)]
        weights = np.random.default_rng(7).dirichlet((1.0, 1.0, 1.0), (20, len(long)))
        at = np.einsum("nfk,fkc->nfc", weights, long).reshape(-1, 3)
        ground = topmost(skin, at[:, 0], at[:, 2], 1)[1]
        for sunk, least, most in ((0.0, 0.9, 1.0), (GROOVE_PROUD_M, 0.0, 0.1)):
            lines = topmost(strips - (0.0, sunk, 0.0), at[:, 0], at[:, 2], 1)[1]
            seen = float((lines > ground).mean())
            self.assertTrue(least <= seen <= most, f"sunk {sunk} m: {seen:.3f} of the lines still show")
        # Their first meters lie wholly inside the prong, and are shallower.
        deep = topmost(strips, at[:, 0], at[:, 2], 1)[1] + topmost(strips, at[:, 0], at[:, 2], -1)[1]
        self.assertGreater(float(deep[at[:, 2] > 310.0].min()), 2.0 * GROOVE_PROUD_M - 0.05, "both sides sink as far: further than the middle turns a strip inside out")

    def test_the_emblems_and_the_window_light_lie_on_the_hull(self) -> None:
        x, r = marks.EMBLEM_AT[0], marks.EMBLEM_R[0]
        ring = np.array([[side * (x + 0.8 * r), up * 10.2, marks.EMBLEM_AT[1]] for side in (1, -1) for up in (1, -1)])
        out = np.array([[0.0, up, 0.0] for _ in (1, -1) for up in (1, -1)], dtype=float)
        self.assertEqual(marks.emblem(ring, out).tolist(), [1.0] * 4, "on both wings, above and below")
        self.assertEqual(marks.emblem(ring - (0.0, 0.0, 40.0), out).tolist(), [0.0] * 4)
        for key, faces in marks.panes(LIGHTS.windows).items():
            glow = marks.window_glow(key, LIGHTS.windows)
            middle, n = 0.5 * (faces[:, 0, :3] + faces[:, 2, :3]), faces[:, 0, 3:]
            near = glow(middle - marks.PANE_OFF_M * n, n)
            self.assertGreater(float(near.min()), 0.99, f"{key}: under each window")
            self.assertEqual(float(glow(middle + (0.0, 0.0, 900.0), n).max()), 0.0)


class PrimusRulesTests(unittest.TestCase):
    def test_registered_and_its_source_is_fetched(self) -> None:
        self.assertEqual(source.missing(), "", "the model is in git under LFS: CI's jobs fetch it")
        self.assertIs(ASSETS[primus.ASSET_ID], primus.build)
        self.assertIn(primus.ASSET_ID, BUILD_ALONE, "a 4 096 px atlas: built alone")
        self.assertIn(primus.ASSET_ID, PEAK_MB)
        self.assertIs(ASSETS[guns.KINDS[guns.BIG].rig], primus.build_big_turret)
        self.assertIs(ASSETS[guns.KINDS[guns.SMALL].rig], primus.build_small_turret)
        for asset in (primus.ASSET_ID, *(k.rig for k in guns.KINDS.values())):
            self.assertIs(NEEDS_SOURCE[asset], primus.missing)

    def test_the_mass_driver_is_left_off_but_kept_apart_for_the_second_model(self) -> None:
        names = {e["name"] for e in source.table()["shells"]}
        driver = [e for e in source.table()["shells"] if e["name"].startswith("driver")]
        self.assertEqual({e["id"] for e in driver}, set(found.driver_shells()))
        self.assertEqual(len(driver), 133)
        self.assertFalse([e for e in source.entries() if e["name"].startswith(("driver", "turret_"))])
        self.assertTrue(names)

    def test_a_turrets_model_is_its_numbers(self) -> None:
        for kind, k in guns.KINDS.items():
            rig = guns.rig(kind, turret_style())
            self.assertEqual([n.name for n in rig.nodes], ["yaw", "pitch"])
            self.assertEqual((rig.traverse_deg, rig.arc_deg), (180.0, 360.0))
            self.assertEqual((rig.extra["min_elevation_deg"], rig.extra["max_elevation_deg"]), k.tilt)
            a, b = np.array(rig.pitch_muzzles)
            np.testing.assert_allclose(a * (-1.0, 1.0, 1.0), b, atol=0.01, err_msg="two barrels side by side, level at rest")

    def test_a_turrets_collision_is_its_housing_and_its_barrels(self) -> None:
        for kind in guns.KINDS:
            rig, shapes = guns.rig(kind, turret_style()), guns.shapes(kind)
            for node, piece in zip(rig.nodes, (rigs.TURNING, rigs.TILTING), strict=True):
                col.check_budget(rig.asset_id, list(shapes[piece]))
                corners = np.concatenate([m.vertices[m.faces] for _, m in node.meshes]) - np.asarray(node.origin)
                points = np.einsum("wk,fkc->wfc", [(a, b, 1.0 - a - b) for a in np.linspace(0, 1, 5) for b in np.linspace(0, 1, 5) if a + b <= 1.0], corners).reshape(-1, 3)
                self.assertLess(col.gaps(shapes[piece], points).max(), 1.6, f"{rig.asset_id} {piece}: all of it is solid")
                self.assertLess(col.nearest_distance(col.outer_surface(shapes[piece], 3.0), points, 12.0).max(), 9.0, f"{rig.asset_id} {piece}: and little else")
            ahead = min(float(s.bounds()[0][2]) for s in shapes[rigs.TILTING])
            self.assertGreater(ahead, min(m[2] for m in rig.pitch_muzzles), "a shot starts ahead of its own barrel's shape")

    def test_a_prongs_light_stands_whole_ahead_of_its_rod(self) -> None:
        """The rod's end inside the white core shows as a dark notch from the side; past the halo's edge the light would float free."""
        for key in ("prong_rods_r", "prong_rods_l"):
            halo, core = marks.points_on(LIGHTS)(key)
            for light in (halo, core):
                ahead = marks.PRONG_TIP[2] - light.position[2]
                self.assertGreater(ahead, core.params["radius_m"], key)
                self.assertLess(ahead, halo.params["radius_m"], key)

    def test_the_red_keeps_its_color_in_the_light(self) -> None:
        red, gray = (centauri_primus().style.material(k) for k in ("red", "hull"))
        self.assertGreater(red.metallic, 0.5, "its sheen is its own color, not the star's")
        self.assertGreater(red.roughness, gray.roughness)
        self.assertGreater(red.albedo[0], 2.5 * max(red.albedo[1:]))


if __name__ == "__main__":
    unittest.main()
