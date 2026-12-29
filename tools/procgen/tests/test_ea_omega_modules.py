"""``ea_omega`` (M10-T68): the Omega's modules at rest and turned, built once: the lone sensor boom, the bay's launch path and hall, nothing
floating, the drum's pose, the open-frame bow, the skin rework, and the 90 % rule against the Agamemnon model (docs/agent-workflow.md,
"STL fidelity"; Q103): three silhouettes and the sizes, each part's sections, and the open-frame bow's face sweeps and depth map. Split
from ``test_ea_omega_build`` to stay under about 5 minutes a file.
"""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.assets import ea_omega as eo
from tools.procgen.core import floating, shell_close
from tools.procgen.core.bleed import split_hard_corners
from tools.procgen.core.geometry import Mesh
from tools.procgen.core.textured_mesh import TexturedPart, atlas_of, pack_parts
from tools.procgen.core.textures import bake_maps
from tools.procgen.parts import capital as cp
from tools.procgen.parts import ea_omega_engines as engines
from tools.procgen.parts import ea_omega_fidelity as fid
from tools.procgen.parts import ea_omega_marks as marks
from tools.procgen.styles.ea_capital import DEFAULT_LOOK, ea_capital
from tools.procgen.styles.ea_omega import ea_omega as ea_omega_style
from tools.procgen.tests import beam_checks
from tools.procgen.tests import omega_fixture as fx
from tools.procgen.tests.omega_fixture import DRUM_SECTIONS, FLOAT_GAP_M, LENGTH, REFERENCE
from tools.refview.sections import PASS_IOU, section_score


def setUpModule() -> None:  # noqa: N802 - unittest's hook
    fx.cache_modules()


def tearDownModule() -> None:  # noqa: N802 - unittest's hook
    fx.uncache_modules()


class OmegaModuleTests(unittest.TestCase):
    def test_the_sensor_boom_is_one_sided(self) -> None:
        boom = [m for m in eo.modules() if m.name == "sensor_boom"]
        self.assertEqual(len(boom), 1)
        self.assertEqual(boom[0].side, cp.LONE)
        self.assertLess(float(boom[0].part.mesh.bounds()[1][0]), 0.0, "it hangs to port")
        self.assertNotIn("sensor_boom_l", [m.name for m in cp.with_twins(eo.modules())])

    def test_the_forward_thrusters_are_deep_cups_open_to_the_bow(self) -> None:
        """Nothing closes either oval's mouth: looking aft down its slot the first face is the floor, as deep as the Agamemnon's, and
        the slot's walls and floor wear the dark paint of an opening."""
        parts = {m.name: m.part.mesh for m in cp.with_twins(eo.modules()) if m.name.startswith("retro_")}
        self.assertEqual(sorted(parts), ["retro_l", "retro_r"])
        for name, mesh in parts.items():
            tris = mesh.vertices[mesh.faces]
            for y in fx.OVAL_LOOKS_Y:
                x = fx.OVAL_X if name == "retro_r" else -fx.OVAL_X
                depth, face, _ = fx.first_face_aft(tris, x, y)
                self.assertAlmostEqual(depth, fx.OVAL_FLOOR_Z, delta=2.0, msg=f"{name} at height {y}")
                self.assertTrue(mesh.materials[int(mesh.face_material[face])].name.endswith("_bore"), f"{name}'s floor")
            middle = tris.mean(axis=1)
            normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
            inward = normal[:, 0] * (np.sign(middle[:, 0]) * fx.OVAL_X - middle[:, 0]) > 0.5 * np.linalg.norm(normal, axis=1)
            inner = inward & (np.abs(np.abs(tris[..., 0]) - fx.OVAL_X).max(axis=1) < 5.0)  # the slot's long walls, turned to its middle
            self.assertGreater(int(inner.sum()), 10)
            self.assertTrue(all(mesh.materials[int(i)].name.endswith("_bore") for i in np.unique(mesh.face_material[inner])), f"{name}'s walls")

    def test_the_launch_path_ahead_of_the_bay_is_clear(self) -> None:
        """Nothing of the hull stands in the mouth's way out to the bow (T17 launches through it)."""
        hw, hh = 0.5 * eo.om.BAY_MOUTH[0], 0.5 * eo.om.BAY_MOUTH[1]
        lo, hi = np.array([-hw, eo.om.BAY_Y - hh, -1.0]), np.array([hw, eo.om.BAY_Y + hh, eo.om.BAY_MOUTH_Z - 0.01])
        for m in cp.with_twins(eo.modules()):
            if m.name.startswith("bay_fore"):
                continue
            corners = m.part.mesh.vertices[m.part.mesh.faces]  # a face, not a part's box: the face's fittings are one part a section
            ahead = np.all((corners.max(axis=1) > lo) & (corners.min(axis=1) < hi), axis=1)
            self.assertFalse(bool(ahead.any()), f"{m.name} stands ahead of the bay")

    def test_a_small_yellow_lamp_stands_at_the_tip_of_each_post_round_the_bay(self) -> None:
        """Four posts reach out ahead of the bay's corners; each carries one lamp on its foremost end, in the bay's own section, so that the
        two go together, and out of the way of what flies through the mouth."""
        lamps = [(m, h) for m in cp.with_twins(eo.modules()) for h in m.hardpoints if h.params.get("role") == "tip"]
        self.assertEqual(sorted(h.name for _, h in lamps), ["tip_post_low_l", "tip_post_low_r", "tip_post_top_l", "tip_post_top_r"])
        bay = next(m for m in eo.modules() if m.name == "bay_fore")
        hw, hh = 0.5 * eo.om.BAY_MOUTH[0], 0.5 * eo.om.BAY_MOUTH[1]
        corners = set()
        for m, h in lamps:
            x, y, z = (float(v) for v in h.position)
            corners.add((x > 0.0, y > eo.om.BAY_Y))
            self.assertEqual(m.section, bay.section, h.name)
            self.assertEqual(h.params["colour"], list(marks.TIP_PALE), "the Nova's warm yellow")
            points = m.part.mesh.vertices[m.part.mesh.faces].reshape(-1, 3)
            post = points[np.hypot(points[:, 0] - x, points[:, 1] - y) < 1.5]
            tip = float(post[:, 2].min())
            self.assertLess(tip, eo.om.BAY_MOUTH_Z - 50.0, f"{h.name}: on a post, well ahead of the mouth")
            self.assertAlmostEqual(tip - z, 1.0, delta=0.1, msg=f"{h.name}: just past the post's tip, so that the post never hides it")
            end = post[post[:, 2] < tip + 0.1]
            np.testing.assert_allclose(0.5 * (end.min(0) + end.max(0))[:2], (x, y), atol=0.05, err_msg=f"{h.name}: on the post's middle")
            self.assertGreater(abs(y - eo.om.BAY_Y), hh + h.params["radius_m"], f"{h.name}: beside the way out")
            self.assertLess(abs(x), hw + 1.0, h.name)
            self.assertTrue(0.8 <= h.params["radius_m"] <= 1.6, f"{h.name}: about as wide as its post")
        self.assertEqual(len(corners), 4, "one at each corner")

    def test_shots_fly_down_the_hall_to_its_back_wall(self) -> None:
        """The hall is open to its back wall (413 m, the Agamemnon's): no collision but the hall's own stands in it."""
        hw, hh = 0.5 * eo.om.BAY_MOUTH[0] - 1.0, 0.5 * eo.om.BAY_MOUTH[1] - 1.0
        grid = np.meshgrid(np.linspace(-hw, hw, 9), eo.om.BAY_Y + np.linspace(-hh, hh, 5),
                           np.arange(eo.om.BAY_MOUTH_Z + 1.0, eo.om.BAY_MOUTH_Z + eo.om.BAY_DEPTH - 1.0, 4.0), indexing="ij")
        points = np.stack([g.ravel() for g in grid], 1)
        for m in cp.with_twins(eo.modules()):
            if m.name.startswith("bay_fore"):
                continue
            for shape in m.shapes:
                self.assertFalse(bool((shape.distance(points) < 1e-6).any()), f"{shape.name} stands in the hall")

    def test_the_bay_mouth_is_walled_and_nothing_of_the_block_stands_in_the_hall(self) -> None:
        """Walls run from the hole in the bow's face to the hall's front, facing in; behind it the block has no face in the hall,
        where one turned away would be seen through."""
        block = next(m for m in eo.modules() if m.name == "bay_fore_frame").part.mesh
        tris = block.vertices[block.faces]
        normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
        inward = (normal[:, :2] * (tris.mean(axis=1)[:, :2] - (0.0, eo.om.BAY_Y))).sum(axis=1) < 0.0
        front, mouth = float(tris[..., 2].min()), eo.om.BAY_MOUTH_Z
        throat = inward & (np.abs(tris[..., 2].min(axis=1) - front) < 0.05) & (np.abs(tris[..., 2].max(axis=1) - mouth) < 0.05)
        reach = np.abs(tris[throat].reshape(-1, 3)).max(axis=0)
        np.testing.assert_allclose(reach[:2], 0.5 * np.array(eo.om.BAY_MOUTH), atol=0.4)
        area = 0.5 * np.sqrt((normal[throat] ** 2).sum(axis=1)).sum()
        self.assertGreater(float(area), 170.0 * (mouth - front), "all the way round the mouth")
        half = 0.5 * np.array(eo.om.BAY_MOUTH) - 0.5
        inside = (np.abs(tris[..., 0]) < half[0]) & (np.abs(tris[..., 1] - eo.om.BAY_Y) < half[1]) & (tris[..., 2] > mouth + 0.05)
        self.assertFalse(bool(inside.any()), "nothing of the block in the hall")
        # Its own skin round the hall stays whole: the slanted corners, on which the hall's housing would show red.
        table = next(t for t in eo.om.loft.region("bow_face")["shells"] if t["name"] == "bow_block")
        skin, kinds = eo.om.loft.shell_parts(table)
        areas = []
        for corners in (skin[kinds == eo.om.loft.OUTER], tris):
            n = np.cross(corners[:, 1] - corners[:, 0], corners[:, 2] - corners[:, 0])
            size = np.maximum(np.sqrt((n * n).sum(axis=1)), 1e-9)
            slanted = np.all(np.abs(n[:, :2]) > 0.4 * size[:, None], axis=1) & (corners[..., 2].max(axis=1) > mouth + 1.0)
            areas.append(0.5 * float(size[slanted].sum()))
        self.assertAlmostEqual(areas[1], areas[0], delta=0.01 * areas[0])

    def test_every_beam_starts_on_the_hull(self) -> None:
        self.assertEqual(beam_checks.check(self, "ea_omega", cp.with_twins(eo.modules())), 6)

    def test_the_bow_housings_blocks_are_closed(self) -> None:
        """The housing's plan has an inward corner: each block of it still has every side."""
        for k, (tris, _) in enumerate(eo.pods.housing()):
            self.assertEqual(shell_close.open_edges(tris, 1e-3), 0, f"block {k}")

    def test_nothing_floats(self) -> None:
        """The drawn hull is one piece (reviews 11 and 12): every part joins the rest through parts that touch (cut in or within
        5 cm), so no group of parts touching only each other stands off the hull."""
        tris = np.concatenate([m.part.mesh.vertices[m.part.mesh.faces] for m in cp.with_twins(eo.modules())])
        loose = [(round(d, 3), lo.round(1).tolist(), (hi - lo).round(2).tolist()) for d, lo, hi, _ in floating.loose_groups(tris, FLOAT_GAP_M)]
        self.assertEqual(loose, [], "groups off the hull: (distance, corner, size)")

    def test_no_turret_stands_in_its_own_line_of_fire(self) -> None:
        """A turret's line of fire starts a little over its pivot; a shape of its own that it entered from there would keep it silent
        for good (the game takes a line as blocked by the hull it enters from outside)."""
        lift = 1.5  # `LINE_LIFT_M` of the native guns
        for seat in eo.guns.seats():
            up, ahead = np.array(seat.up), np.array(seat.forward)
            across = np.cross(up, ahead)
            start = seat.pivot + lift * up
            shapes = eo.guns.seat_module(seat, eo.style().style).shapes
            outside = [s for s in shapes if float(s.distance(start[None])[0]) > 1e-6]
            for turn in np.radians(np.arange(0.0, 360.0, 15.0)):
                for tilt in np.radians((-3.0, 0.0, 30.0)):
                    way = np.cos(tilt) * (np.cos(turn) * ahead + np.sin(turn) * across) + np.sin(tilt) * up
                    line = start + np.linspace(0.0, 40.0, 161)[:, None] * way
                    for shape in outside:
                        self.assertGreater(float(shape.distance(line).min()), 0.0, f"{shape.name} at {np.degrees(turn):.0f}, {np.degrees(tilt):.0f}")

    def test_a_ring_face_closes_round_another_end(self) -> None:
        """The command block's front is a ring round the bow block (``ea_omega_loft.ring_face``): the outer face less the inner."""
        def square(r: float) -> np.ndarray:
            return np.array([(-r, -r), (r, -r), (r, r), (-r, r)], dtype=float)

        tris = eo.om.loft.ring_face(square(5.0), square(2.0), 10.0, facing_aft=False)
        area = 0.5 * np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
        self.assertAlmostEqual(float(-area[:, 2].sum()), 100.0 - 16.0, places=6)
        self.assertTrue(bool((area[:, 2] < 0.0).all()), "it faces the bow")
        self.assertTrue(bool(np.allclose(tris[:, :, 2], 10.0)))

    def test_the_drum_rests_with_its_arms_up_and_down(self) -> None:
        """The kit's pose (M10-T68): both arms built where they stand, the starboard-built one up; turned to 0 the port arm
        is the starboard one's twin, the same modules only turned."""
        rest = [m for m in eo.modules() if m.section in DRUM_SECTIONS]
        self.assertTrue(rest and all(m.side == cp.LONE for m in rest))
        self.assertEqual({m.section for m in rest}, set(DRUM_SECTIONS))
        top = [m for m in rest if m.section == "hangar_r"]
        self.assertGreater(min(float(m.part.mesh.bounds()[0][1]) for m in top), 50.0, "hangar_r stands above the hub (its foot 54 m up, the spec's)")
        flat = [m for m in cp.with_twins(eo.modules(drum_deg=0.0)) if m.section in DRUM_SECTIONS]
        self.assertEqual(len(rest), len(flat), "the same modules, only turned")

    def test_the_bow_is_the_kits_open_frame(self) -> None:
        """M10-T68 (Q62, Q103; the spec-first rebuild): the bow block framing the bay, the bay's hall, the three-panel shields, the
        face's fittings and the interior modules are there."""
        names = {m.name for m in cp.with_twins(eo.modules())}
        self.assertTrue({"bay_fore_frame", "bay_fore", "shield_lower_r", "shield_mid_l", "shield_upper_r", "bow_fittings_bow"} <= names)
        for name in eo.bow.INTERIOR_MODULES:
            self.assertIn(name, names)
        self.assertNotIn("command_head", names, "no solid plate round the bay")


@unittest.skipUnless(REFERENCE.is_file(), "the Agamemnon model in the ship's frame is gitignored (references/, on the maintainer's machine)")
class OmegaSectionTests(unittest.TestCase):
    """The 90 % rule against the Agamemnon (Q103): three silhouettes and the sizes, each part's sections (IoU >= 0.90, or an
    exemption with its reason) and the bow face's floors."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.stl = np.load(REFERENCE)
        mesh = Mesh.concatenate([m.part.mesh for m in cp.with_twins(eo.modules())])
        cls.model = mesh.vertices[mesh.faces]

    def test_silhouettes_and_sizes(self) -> None:
        from tools.refview import compare  # noqa: PLC0415

        comparison = compare.compare_shapes(self.stl, self.model, LENGTH)
        self.assertEqual(compare.judge({k: v.iou for k, v in comparison.views.items()}, comparison.ratios), [])

    def test_every_part_passes(self) -> None:
        for part, planes in fid.PLANES.items():
            with self.subTest(part=part):
                failures = [f"{p.name} {s.iou:.3f}" for p in planes if (s := section_score(self.stl, self.model, p)).iou < PASS_IOU
                            and p.name not in fid.EXEMPT]
                self.assertEqual(failures, [], f"{part}: sections under {PASS_IOU}")

    def test_the_bow_face_holds_its_floors(self) -> None:
        """T66's sweeps and depth map over the open-frame bow (M10-T68, as the Nova's): each sweep's mean IoU (the x cuts by face
        depth) and the face's depth agreement, both halls scored as closed at the build's back wall."""
        from tools.refview import fidelity  # noqa: PLC0415

        plug = fx.box(*fid.BAY_PLUG)
        stl, model = np.concatenate([self.stl, plug]), np.concatenate([self.model, plug])
        for axis, (span, step, window) in fid.FACE_SWEEPS.items():
            by_depth = fid.FACE_BY_DEPTH[axis]
            scores = fidelity.sweep(stl, model, "xyz".index(axis), span, step, 1.0, window, outline=not by_depth, face=by_depth)
            with self.subTest(axis=axis):
                self.assertGreaterEqual(float(np.mean([s.iou for s in scores])), fid.FACE_MEAN_IOU[axis])
        maps = [fidelity.depth_map(m, "front", fid.FACE_BOX, 1.0) for m in (stl, model)]
        summary = fidelity.depth_diff(*maps, fidelity.DEFAULT_TOLERANCE_M, 1.0).summary
        self.assertGreaterEqual(summary["within_tolerance"], fid.FACE_DEPTH["within_tolerance"])
        self.assertLessEqual(summary["mean_abs_depth_diff_m"], fid.FACE_DEPTH["mean_abs_depth_diff_m"])

    def test_every_exemption_names_a_plane_and_a_reason(self) -> None:
        names = {p.name for planes in fid.PLANES.values() for p in planes}
        for name, reason in fid.EXEMPT.items():
            self.assertIn(name, names)
            self.assertGreater(len(reason), 20, name)


class OmegaSkinTests(unittest.TestCase):
    """The skin rework (the maintainer, 2026-11-29, Q109): satin-matte light grey metal, the plate mosaic, a dark crease band,
    no band paint along the plates' triangles and no board behind the name letter; the Omega's alone."""

    def test_satin_matte_metal_that_reads_neutral_in_the_games_light(self) -> None:
        from tools.procgen.styles.ea_omega import ea_omega  # noqa: PLC0415

        style = ea_omega().style
        for role in ("hull", "hull_panel", "hull_dark"):
            m = style.material(role)
            self.assertAlmostEqual(m.metallic, 0.25, places=6, msg=role)
            self.assertGreaterEqual(m.roughness, 0.65, role)
            self.assertLessEqual(m.albedo[0], m.albedo[2], f"{role}: no warmer than neutral (the key star is warm)")
            # The game's star gives back 0.65 to 0.67 as much blue as red, and the show's lit plates read 0.84 to 1.00.
            if role != "hull_dark":  # too dark to show a hue
                self.assertTrue(1.28 < m.albedo[2] / m.albedo[0] < 1.53, f"{role}: neither blue nor yellow in the game's light")
        self.assertGreater(style.material("hull").albedo[1], 4.0 * style.material("hull_dark").albedo[1], "near-black recesses")
        self.assertGreaterEqual(float(style.extra["crease_band_m"]), 1.8, "two texels or more on the hull's 0.9 m atlas")

    def test_the_skin_is_the_omegas_alone(self) -> None:
        plain = ea_capital(DEFAULT_LOOK, finish="soft").style
        self.assertNotIn("crease_band_m", plain.extra, "the fleet's soft finish keeps no crease band")

    def test_only_the_floods_and_the_rungs_are_baked_beyond_the_plating(self) -> None:
        painted = {m.kind: {name for name, other in eo.markings() if other.kind == m.kind} for _, m in eo.markings()}
        self.assertEqual(set(painted), {"flood", "rect"}, "no edge band paint (its diagonals read as strips across the command section)")
        self.assertEqual(painted["rect"], {name for name, _ in marks.LADDER_PARTS}, "decals on the tail beam alone")
        self.assertEqual(len({m.params["strength"] for _, m in eo.markings() if m.kind == "flood"}), 1, "one strength: where two pools meet the bake takes the stronger one's for both")

    def test_the_tail_beams_rungs_are_painted_light_on_dark(self) -> None:
        """On both cheeks and the bars behind the opening, both sides: every rung light where it stands, every gap near black, and the hull's edge
        band (which darkens parts this narrow whole) kept off them. Read as the game reads it, through the drawn triangles' own UVs, so
        that a texel painted for the wrong place shows."""
        style = ea_omega_style().style
        fittings = {m.name: m.part.mesh for m in engines.modules(style)}
        rng = np.random.default_rng(5)
        for name, sx in marks.LADDER_PARTS:
            whole = fittings[name]
            tris = whole.vertices[whole.faces]  # what stands at the opening alone, so that a small atlas has the hull's texels
            near = (tris[..., 2].max(1) > marks.LADDER_Z[0]) & (tris[..., 2].min(1) < marks.LADDER_Z[1]) & (np.abs(tris[..., 1]).max(1) < 16.0)
            piece = split_hard_corners(Mesh(whole.vertices, whole.faces[near], whole.face_material[near], whole.materials))
            part = [TexturedPart(piece, (0, 0, 0), tuple(m for owner, m in eo.markings() if owner == name), name)]
            atlas, packed = atlas_of(part, 1024, 1.0, style=style), pack_parts(part, 1024, 1.0)
            self.assertLess(atlas.texel_m, 1.1, f"{name}: at the hull's own texels")
            maps = bake_maps(atlas, style, seed=42, occlusion=False, normal_scale=1)
            light = maps["albedo"].astype(float).mean(axis=2)
            corners = packed.mesh.vertices[packed.mesh.faces]
            normal = np.cross(corners[:, 1] - corners[:, 0], corners[:, 2] - corners[:, 0])
            outward = np.flatnonzero(normal[:, 0] * sx > 0.9 * np.linalg.norm(normal, axis=1))
            weights = rng.dirichlet((1.0, 1.0, 1.0), (len(outward), 6000))
            at = np.einsum("tnc,tcx->tnx", weights, corners[outward]).reshape(-1, 3)
            texel = (np.einsum("tnc,tcx->tnx", weights, packed.face_uv01[outward]).reshape(-1, 2) * 1024).astype(int)
            shown, band = light[texel[:, 1], texel[:, 0]], maps["band"][texel[:, 1], texel[:, 0]]
            y, z = np.abs(at[:, 1]), at[:, 2]
            for lo, hi in ((25.0, 40.0), (76.0, 78.0)):
                on = (np.abs(at[:, 0]) > lo) & (np.abs(at[:, 0]) < hi) & (y < marks.LADDER_Y - 1.0) & (z > marks.LADDER_Z[0] + 1.0) & (z < marks.LADDER_Z[1] - 1.0)
                self.assertGreater(int(band[on].min()), 127, f"{name}: no edge band over the rungs")
                for k in range(marks.RUNGS):
                    middle = marks.RUNG_Z + k * marks.RUNG_PITCH_M
                    rung, gap = on & (np.abs(z - middle) < 0.2), on & (np.abs(z - middle - 0.5 * marks.RUNG_PITCH_M) < 0.2)
                    self.assertGreater(int(rung.sum()), 20)
                    self.assertGreater(float((shown[rung] > 50.0).mean()), 0.98, f"{name}: rung {k + 1}, whole across the face")
                    if k + 1 < marks.RUNGS:
                        self.assertGreater(float((shown[gap] < 40.0).mean()), 0.98, f"{name}: the gap behind rung {k + 1}")

    def test_the_cross_frame_before_the_bars_keeps_its_plain_paint(self) -> None:
        self.assertEqual({part for part, _ in eo.markings() if part.startswith("engine_fittings")}, {"engine_fittings_engine_r", "engine_fittings_engine_l"})

    def test_the_name_letter_is_painted_on_the_panel_itself(self) -> None:
        modules = eo.modules()
        panel = next(m for m in modules if m.name == "shield_lower_r")
        mark = next(h for m in modules for h in m.hardpoints if h.name == "mark_initial_r")
        tris = panel.part.mesh.vertices[panel.part.mesh.faces]
        gap = float(floating._point_triangle(np.asarray([mark.position], dtype=float), tris).min())
        self.assertLess(gap, 0.2, "on the lower panel's face, no board under it")

    def test_hard_corners_are_shaded_flat(self) -> None:
        """The bleed-through pass (Q109's v4): a box welded for its chart read as a balloon; its corners are split now, and what
        still shares a normal across 30 degrees is a curve's chained facets, a few percent of the vertices at most."""
        from tools.procgen.core.bleed import smoothed_corners  # noqa: PLC0415

        mods = cp.with_twins(eo.modules())
        smooth = sum(int(smoothed_corners(m.part.mesh).sum()) for m in mods)
        total = sum(len(m.part.mesh.vertices) for m in mods)
        self.assertLess(smooth / total, 0.05, f"{smooth} of {total} vertices shaded across hard corners")

    def test_the_skin_lays_its_near_tile(self) -> None:
        """Q109's v4: the atlas, at about a metre a texel, keeps no hard-edged pattern (it read as blurred blocks up close); the
        plating is a 32 m tile the game lays in world space."""
        from tools.procgen.styles.ea_omega import ea_omega  # noqa: PLC0415

        skin = ea_omega().skin
        self.assertEqual(skin.patches, ())
        self.assertEqual(skin.tone, 0.0)
        self.assertAlmostEqual(skin.tile_m, 32.0)
        maps = skin.detail_tile(64, 0)
        self.assertIsNotNone(maps)
        self.assertEqual(maps["albedo"].shape, (64, 64, 4))

    def test_the_crease_band_is_cut_in_the_shader(self) -> None:
        """Q109's v5: the atlas holds the band's distance and the hull shader cuts it sharp (``edge_band``), in the approved width and
        shade; the broad tones are soft patches a dozen metres across, smooth at the atlas's texel."""
        from tools.procgen.styles.ea_omega import CREASE_BAND, EDGE_BAND, ea_omega  # noqa: PLC0415

        style = ea_omega()
        self.assertTrue(style.style.extra["crease_band_in_shader"])
        self.assertEqual(style.surface["edge_band"], EDGE_BAND)
        self.assertAlmostEqual(EDGE_BAND["shade"], CREASE_BAND["crease_band_shade"])
        self.assertAlmostEqual(float(style.style.extra["crease_band_m"]), 3.0)
        self.assertGreaterEqual(float(style.style.extra["mottle_m"]), 8.0, "many texels across: no blocks")

    def test_no_two_pieces_can_flicker(self) -> None:
        """M10-T68's z-fighting scan: no two pieces of the drawn hull (within a part or across parts) face the same way within 2 cm
        of each other over an overlap (481 such pairs before the scan, mostly fittings merged into one greeble part), with a margin
        for the game's single-precision meshes (the drum rim's strips sat exactly 2 cm apart and fought once imported)."""
        from tools.procgen.core.coplanar import FLICKER_GAP_M, flicker_hits  # noqa: PLC0415

        hits = flicker_hits([(m.name, m.part.mesh) for m in cp.with_twins(eo.modules())], gap_m=FLICKER_GAP_M + eo.FLICKER_MARGIN_M,
                            pieces=True)
        self.assertEqual([(h.first, h.second, h.area, h.at) for h in hits], [])

    def test_the_emblem_is_painted_on_the_panel_itself(self) -> None:
        modules = eo.modules()
        panel = next(m for m in modules if m.name == "shield_mid_r")
        mark = next(h for m in modules for h in m.hardpoints if h.name == "mark_emblem_r")
        tris = panel.part.mesh.vertices[panel.part.mesh.faces]
        gap = float(floating._point_triangle(np.asarray([mark.position], dtype=float), tris).min())
        self.assertLess(gap, 0.2, "on the vertical panel's face, no backing plate under it")


if __name__ == "__main__":
    unittest.main()
