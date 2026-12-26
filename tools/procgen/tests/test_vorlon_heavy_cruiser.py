"""``vorlon_heavy_cruiser`` (1 528 m) on the capital framework, from its source model (under Git LFS;
docs/assets-capital/ships/vorlon_heavy_cruiser.md). The spec holds together inside its class budget, the outline is the model's, the four
claws never move, the beams, the drive and the fighters' openings are where the decisions put them, nothing of an opening shows on the hull at
rest, and the band and the mark are painted while the teeth, the band and the mark stay out of the living skin.

The modules are drawn once; no asset is built here (the build's own checks are the framework's).
"""

from __future__ import annotations

import functools
import unittest

import numpy as np

from tools.procgen.assets import ASSETS, NEEDS_SOURCE
from tools.procgen.assets import vorlon_destroyer as transport
from tools.procgen.assets import vorlon_heavy_cruiser as vc
from tools.procgen.core import capital as cap
from tools.procgen.core import loadout
from tools.procgen.core.budgets import CLASS_BUDGETS
from tools.procgen.parts import capital as cp
from tools.procgen.parts import vorlon_heavy_cruiser_hull as hull
from tools.procgen.parts import vorlon_heavy_cruiser_paint as paint
from tools.procgen.parts import vorlon_heavy_cruiser_source as source
from tools.procgen.parts.vorlon_ship import SWING_DEG
from tools.procgen.styles import vorlon_heavy_cruiser as look
from tools.procgen.tests import beam_checks
from tools.refview import compare, hull_gates
from tools.refview.sections import cut_segments

FIGHTER_R_M = 8.5  # a Vorlon fighter with its petals folded, corner to corner across, halved

NEAR_M = 3.0  # a corner of ours this near one of the model's is that corner


@functools.lru_cache(maxsize=1)
def _spec() -> cap.CapitalSpec:
    return vc.spec()


@functools.lru_cache(maxsize=1)
def _modules() -> dict[str, cp.Module]:
    return {m.name: m for m in cp.with_twins(_spec().modules)}


def _tris(m: cp.Module) -> np.ndarray:
    return m.part.mesh.vertices[m.part.mesh.faces]


def _points(kind: str) -> list[cp.Hardpoint]:
    return [h for m in _modules().values() for h in m.hardpoints if h.kind == kind]


@unittest.skipIf(vc.missing(), vc.missing())
class VorlonHeavyCruiserTest(unittest.TestCase):
    def test_it_is_registered_and_waits_for_the_source_model(self) -> None:
        self.assertIs(ASSETS[vc.ASSET_ID], vc.build)
        self.assertIn(vc.ASSET_ID, NEEDS_SOURCE)

    def test_the_spec_holds_together_inside_its_class_in_three_sections(self) -> None:
        self.assertEqual(cap.problems(_spec()), [])
        self.assertAlmostEqual(sum(s.hull_share for s in cap.all_sections(_spec())), 1.0, places=6)
        self.assertLessEqual(sum(len(m.part.mesh.faces) for m in _modules().values()), CLASS_BUDGETS[vc.SHIP_CLASS].triangles)
        self.assertEqual(len(_spec().pieces), 1, "nothing on it moves: the claws and the small body on top are the hull's")
        self.assertEqual(len(_spec().pieces[0].slices), 3)

    def test_its_outline_is_the_models(self) -> None:
        ours = np.concatenate([_tris(m) for m in _modules().values()])
        result = compare.compare_shapes(source.reference(), ours, source.LENGTH_M)
        self.assertEqual(compare.judge({n: v.iou for n, v in result.views.items()}, result.ratios), [])
        self.assertGreater(min(v.iou for v in result.views.values()), 0.98)

    def test_every_shell_of_the_model_is_drawn(self) -> None:
        """Outlines do not see a strut or a tooth's backing that lies between the claws: every corner of the
        model's starboard side has one of ours by it."""
        ours = np.unique(np.concatenate([_tris(m).reshape(-1, 3) for m in _modules().values()]).round(1), axis=0)
        model = np.unique(source.reference().reshape(-1, 3).round(1), axis=0)
        model = model[model[:, 0] > 1.0]  # the ship is this side and its mirror image
        ours = ours[np.argsort(ours[:, 2])]
        first, last = np.searchsorted(ours[:, 2], model[:, 2] - NEAR_M), np.searchsorted(ours[:, 2], model[:, 2] + NEAR_M)
        lone = [p for p, i, j in zip(model, first, last, strict=True) if i == j or float(np.linalg.norm(ours[i:j] - p, axis=1).min()) > NEAR_M]
        self.assertEqual(len(lone), 0, f"corners with none of ours by them, such as {lone[:2]}")

    def test_no_wall_at_a_cut_stands_outside_the_thin_lobes(self) -> None:
        tris = np.concatenate([_tris(m) for m in _modules().values()])
        (piece,) = _spec().pieces
        self.assertEqual(hull_gates.open_walls(tris, piece.slice_z, held=piece.walls_inside), dict.fromkeys(piece.slice_z, 0.0))

    def test_no_two_parts_flicker(self) -> None:
        self.assertEqual(hull_gates.flicker_scan({"LOD0": [(name, m.part.mesh) for name, m in _modules().items()]})["LOD0"], [])

    def test_the_side_pods_come_out_of_their_lobes_along_a_smooth_line(self) -> None:
        """In the model a pod's nose lies in its lobe's skin for thirty meters and shows there as a row of teeth."""
        drawn = hull.drawn()
        ys = np.arange(-9.13, 9.5, 1.0)

        def outermost(soup: np.ndarray, z: float) -> np.ndarray:
            cut = cut_segments(soup[..., :3], 2, z)
            a, b = cut[None, :, 0], cut[None, :, 1]
            hit = (a[..., 1] - ys[:, None]) * (b[..., 1] - ys[:, None]) < 0.0
            t = (ys[:, None] - a[..., 1]) / np.where(hit, b[..., 1] - a[..., 1], 1.0)
            return np.where(hit, a[..., 0] + t * (b[..., 0] - a[..., 0]), -np.inf).max(axis=1)

        zs = np.arange(1070.01, 1130.0, 1.0)
        out = np.array([outermost(drawn["side_pod"], z) - outermost(drawn["lobe_side"], z) for z in zs])
        first = zs[(out > 0.0).argmax(axis=0)]
        fore = int(first.argmin())
        back = np.concatenate([np.diff(first[: fore + 1]), -np.diff(first[fore:])])  # how far it runs back again on its way to its foremost place
        self.assertLess(float(back.max()), 1.5, f"it comes out at {np.round(first).tolist()}")
        self.assertGreater(float(out[-1].min()), 4.0, "it stands out aft as the model's does")

    def test_the_hall_is_dark_and_does_not_show_from_outside(self) -> None:
        style = _spec().style.style
        self.assertLess(max(style.material("hall").albedo), 0.03, "near black")
        walls = _tris(_modules()["hall_r"]).mean(axis=1)
        glow = paint.hall_glow(walls, np.zeros_like(walls))
        self.assertLess(float(glow[walls[:, 0] < 135.0].max()), 0.02, "none at the back")
        self.assertGreater(float(glow.max()), 0.3, "a little near the rim")
        (light,) = [h for h in _points(cp.LIGHT) if h.name == "bay_r_light"]
        self.assertGreater(light.position[0], 150.0)
        self.assertLess(light.params["energy"], 1.0)
        cover = _modules()["hall_cover_r"].part.mesh
        faces = cover.vertices[cover.faces]
        self.assertEqual({cover.materials[k].name for k in np.unique(cover.face_material)}, {"vc_skin"})
        out = np.cross(faces[:, 1] - faces[:, 0], faces[:, 2] - faces[:, 0])
        self.assertGreater(float((out * (faces.mean(axis=1) - [150.0, hull.OPENING_Y, hull.OPENING_Z])).sum(axis=1).min()), 0.0, "it looks outward")
        self.assertFalse(hull.in_hall(faces.mean(axis=1)).any())

    def test_its_beams_meet_in_the_middle_between_the_claws_ends(self) -> None:
        emitters = _points(cp.EMITTER)
        self.assertEqual({h.name for h in emitters}, {"emitter_upper_r", "emitter_upper_l", "emitter_lower_r", "emitter_lower_l"})
        np.testing.assert_allclose(np.mean([h.position for h in emitters], axis=0), hull.MEETING_POINT, atol=1.5)
        for h in emitters:
            nearest = np.linalg.norm(_tris(_modules()[f"claw_{h.name[8:]}"]).reshape(-1, 3) - h.position, axis=1).min()
            self.assertLess(nearest, 2.0, "a beam starts on its claw")
        (beam,) = _points(cp.BEAM)
        self.assertEqual((tuple(beam.position), beam.params["arc_deg"]), (hull.MEETING_POINT, SWING_DEG))
        self.assertEqual(beam_checks.check(self, vc.ASSET_ID, list(_modules().values())), 1)
        built = {"weapons": [{"name": "main_beam", "weapon": beam.params["weapon"], "kind": beam.kind}]}
        self.assertEqual([p for p in loadout.problems(built, loadout.read(), vc.ASSET_ID) if "bay" not in p and "launch" not in p], [])

    def test_the_drive_shines_in_the_four_scoops_alone(self) -> None:
        drives = _points(cp.ENGINE)
        self.assertEqual(len(drives), 4)
        self.assertAlmostEqual(sum(d.params["share"] for d in drives), 1.0)
        x, y = hull.SCOOP_AT
        floor = np.array([(sx * x, sy * y, hull.SCOOP_FLOOR_Z) for sx in (1, -1) for sy in (1, -1)])
        self.assertGreater(float(paint.drive_glow(floor, np.zeros((4, 3))).min()), 0.4)
        away = np.array([(0.0, 0.0, 1528.0), (0.0, 80.0, 1430.0), (100.0, 0.0, 1430.0), (x + 25.0, y + 15.0, 1470.0)])
        self.assertEqual(float(paint.drive_glow(away, np.tile([0.7, 0.7, 0.1], (4, 1))).max()), 0.0, "none on the skin round them")
        stern = _modules()["stern"].part.mesh
        lit = {stern.materials[k].drive for k in np.unique(stern.face_material)}
        self.assertEqual(lit, {True, False}, "the scoops alone are dimmed with the thrust")
        faces = stern.vertices[stern.faces]
        n = np.cross(faces[:, 1] - faces[:, 0], faces[:, 2] - faces[:, 0])
        glow = paint.drive_glow(faces.mean(axis=1), n / np.linalg.norm(n, axis=1)[:, None])
        skin = ~np.array([stern.materials[k].drive for k in stern.face_material])
        self.assertEqual(float(glow[skin].max()), 0.0, "none on the skin round their rims")
        self.assertGreater(float((glow[~skin] > 0.0).mean()), 0.7)

    def test_six_fighters_wait_behind_the_side_lobes(self) -> None:
        bays = _points(cp.BAY)
        self.assertEqual(sorted(b.name for b in bays), ["bay_l", "bay_r"])
        self.assertEqual(sum(b.params["capacity"] for b in bays), 6)
        self.assertEqual({b.params["craft"] for b in bays}, {"vorlon_fighter"})
        for bay in bays:
            self.assertAlmostEqual(abs(float(bay.forward[0])), 1.0, places=6, msg="straight out to its side")
            self.assertAlmostEqual(bay.params["mouth_m"][0], 20.0, delta=2.0)
        self.assertEqual({d.params["kind"] for d in _points(cp.DOOR)}, {"skin"})

    def test_nothing_of_an_opening_shows_on_the_hull_at_rest(self) -> None:
        plain, ready = source.shells()["lobe_side"], hull.drawn()["lobe_side"]
        area = lambda s: 0.5 * np.linalg.norm(np.cross(s[:, 1, :3] - s[:, 0, :3], s[:, 2, :3] - s[:, 0, :3]), axis=1).sum()  # noqa: E731
        self.assertAlmostEqual(area(ready) / area(plain), 1.0, delta=0.002)
        self.assertGreater(len(ready), len(plain), "only closer corners")
        near = ready.reshape(-1, 6)
        near = near[(np.hypot(near[:, 1] - hull.OPENING_Y, near[:, 2] - hull.OPENING_Z) < 24.0) & (near[:, 3] > 0.0)]
        self.assertLess(float(near[:, 0].max() - near[:, 0].min()), 12.0, "whole and smooth where it will form")
        hall = hull.hall()
        rim = np.unique(np.round(hall[hall[..., 0] > 160.0][:, :3], 3), axis=0)
        outer = near[np.linalg.norm(near[:, None, 1:3] - rim[None, :, 1:3], axis=2).argmin(axis=0), 0]
        self.assertLess(float((rim[:, 0] - outer).max()), 0.0, "the hall ends under the skin")
        self.assertTrue(np.all(hull.in_hall(hall[..., :3].mean(axis=1)) | (hall[..., 0].mean(axis=1) > hull.MOUTH_X - 6.0)))
        skin = hull.in_hall(ready[..., :3].mean(axis=1))
        self.assertFalse(skin.any(), "and no face of the skin is drawn as the hall's")

    def test_a_folded_fighter_fits_through_the_opening_and_the_hall(self) -> None:
        way = np.column_stack([np.linspace(120.0, 260.0, 60), np.full(60, hull.OPENING_Y), np.full(60, hull.OPENING_Z)])
        for m in _modules().values():
            if m.name.endswith("_l") or not m.shapes:
                continue
            for shape in m.shapes:
                points = np.asarray(shape.points, dtype=float)
                if points[:, 0].max() < 115.0 or abs(points[:, 2] - hull.OPENING_Z).min() > 60.0 and np.ptp(points[:, 2]) < 60.0:
                    continue
                self.assertGreater(_clearance(points, way), FIGHTER_R_M, f"{m.name}: {shape.name}")

    def test_the_band_and_the_mark_are_painted_and_wear_no_blotches(self) -> None:
        x, z = paint.MARK_AT
        up = np.tile([0.0, 1.0, 0.0], (400, 1))
        rng = np.random.default_rng(1)
        spots = np.column_stack([x + rng.uniform(-31, 31, 400), np.full(400, 70.0), z + rng.uniform(-31, 31, 400)])
        covered = float((paint.mark(spots, up) > 0.5).mean())
        self.assertGreater(covered, 0.15)
        self.assertLess(covered, 0.6)
        self.assertGreater(float(paint.band(spots, up).min()), 0.99, "the mark lies on the band")
        (dull,) = [m for name, m in paint.markings() if name == "root_upper_r" and m.kind == "finish" and m.params.get("metal")]
        self.assertAlmostEqual(_spec().style.style.material("claw").metallic + dull.params["metal"], 0.0, msg="no skin under it")
        tail = np.array([[100.0, 35.0, 1480.0], [100.0, 35.0, 1300.0]])
        self.assertEqual(paint.ends(tail, np.tile([0.0, 0.0, 1.0], (2, 1))).tolist(), [1.0, 0.0], "the tails' cut ends are dull")
        surface = _spec().style.surface
        self.assertEqual(surface["skin_metal"], look.SKIN_METAL)
        style = _spec().style.style
        for role in ("lining", "leaf", "knob", "hall"):
            self.assertEqual(style.material(role).metallic, 0.0, role)
        for role in ("skin", "claw", "root"):
            self.assertGreater(style.material(role).metallic, look.SKIN_METAL, role)

    def test_the_spine_and_the_aft_lobes_carry_dark_plain_bands(self) -> None:
        up = np.array([[0.0, 1.0, 0.0]])
        def dark(part: str, *at: float) -> float:
            covers = [m.params["cover"] for name, m in paint.markings() if name == part and m.kind == "paint" and m.colour == look.DARK]
            return max((float(c(np.array([at]), up)[0]) for c in covers), default=0.0)

        for part, y in (("lobe_top", 112.0), ("lobe_bottom", -112.0)):
            self.assertGreater(dark(part, 0.0, y, 880.0), 0.9, "ahead of the gray band's end")
            self.assertEqual(dark(part, 0.0, y, 1000.0), 0.0)
        self.assertGreater(dark("crest", 0.0, 172.0, 1122.0), 0.9, "on the small body on top")
        self.assertGreater(dark("crest", 10.0, 178.0, 1220.0), 0.9, "and a line down each side of it")
        self.assertEqual(dark("crest", 0.0, 178.0, 1220.0), 0.0)
        for part in ("body", "inner_lobe_in_upper_r", "inner_lobe_out_lower_l"):
            self.assertGreater(dark(part, 20.0, 30.0, 652.0), 0.9, "round the head")
        self.assertGreater(dark("bulb", 100.0, 60.0, 1270.0), 0.9, "a patch on each aft lobe")
        self.assertGreater(dark("bulb", -100.0, 60.0, 1270.0), 0.9)
        self.assertEqual(dark("bulb", 0.0, 90.0, 1270.0), 0.0)
        plain = [(name, m) for name, m in paint.markings() if m.kind == "finish" and m.params.get("metal")]
        for part in {name for name, m in paint.markings() if m.kind == "paint" and m.colour == look.DARK}:
            self.assertTrue(any(name == part for name, _ in plain), f"{part}: no blotches on it")

    def test_pale_ribs_cross_the_claws_skin_and_leave_the_teeth_alone(self) -> None:
        rng = np.random.default_rng(4)
        z = rng.uniform(100.0, 820.0, 4000)
        inner, top, outer, low = paint.claw_edges(z)
        for lo, hi, least, most in ((0.03, 0.3, 0.3, 0.75), (0.65, 1.0, -1.0, 0.0)):
            u = rng.uniform(lo, hi, len(z))
            p = np.column_stack([inner + u * (outer - inner), top + u * (low - top), z])
            share = float((paint.ribs(p, np.tile([0.0, 1.0, 0.0], (len(z), 1))) > 0.4).mean())
            self.assertGreater(share, least)
            self.assertLessEqual(share, most)
        for kind, tris in source.teeth().items():
            at = tris[..., :3].mean(axis=1)
            self.assertLess(float((paint.ribs(at, np.tile([0.0, 1.0, 0.0], (len(at), 1)) * np.sign(at[:, 1:2])) > 0.05).mean()), 0.01, kind)
        ribbed = {name for name, m in paint.markings() if m.kind == "paint" and m.colour == look.RIB}
        self.assertEqual(ribbed, {f"{part}_{where}_{side}" for part in ("claw", "root") for where in ("upper", "lower") for side in "rl"})

    def test_a_red_ships_drive_shines_in_its_own_shade(self) -> None:
        light = _spec().style.surface["variant_light"]
        self.assertGreater(light[0], 3.0 * light[1], "ember, not yellow")
        self.assertGreater(light[1], light[2])

    def test_it_shares_the_transports_skin(self) -> None:
        mine, other = _spec().style.surface["sheen"], transport.spec().style.surface["sheen"]
        same = {k for k in mine if mine[k] == other[k]}
        self.assertEqual(set(mine) - same, {"pattern_scale_m", "pattern_dark", "pattern_edge"}, "only its blotches are its own: larger, and softer")
        self.assertEqual(mine["variant_share"], 0.2)
        self.assertEqual(vc.spec(red=True).style.surface["sheen"]["variant_all"], 1.0)


def _clearance(points: np.ndarray, way: np.ndarray) -> float:
    """How near a convex hull's points' span comes to a line of places, by a few steps of Gilbert's walk."""
    best = np.inf
    for p in way:
        at = points[int(np.linalg.norm(points - p, axis=1).argmin())].copy()
        for _ in range(60):
            gap = at - p
            far = points[int((points @ gap).argmin())]
            step = far - at
            t = float(np.clip(-(gap @ step) / max(float(step @ step), 1e-12), 0.0, 1.0))
            if t <= 1e-6:
                break
            at += t * step
        best = min(best, float(np.linalg.norm(at - p)))
    return best


if __name__ == "__main__":
    unittest.main()
