"""The Warlock's paint (``parts/ea_warlock_paint.py``, ``styles/ea_warlock.py``): the diamonds on the armor, the boom's trim, the baked light
and the marks, each tried on points of the hull without a build."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.core.hull_decals import flood_light
from tools.procgen.core.markings import FLOOD_GREY
from tools.procgen.core.seams import Relief
from tools.procgen.parts import ea_warlock_fore as fore
from tools.procgen.parts import ea_warlock_guns as guns
from tools.procgen.parts import ea_warlock_paint as paint
from tools.procgen.styles.ea_warlock import LAMP_GREEN, LAMP_RED, WINDOW_AMBER, WINDOW_WHITE, ea_warlock, trim_paints

UP = np.array([[0.0, 1.0, 0.0]])
ACROSS_M = paint.Lattice().across_m


class DiamondTests(unittest.TestCase):
    def test_a_diamond_stands_on_its_point_along_the_ship(self) -> None:
        middle = np.array([[0.5 * ACROSS_M, 120.0, 0.0]])  # a diamond's middle: half a diamond to the side of a seams' crossing
        key, edge = paint.diamond(middle, UP, ACROSS_M)
        self.assertAlmostEqual(float(edge[0]), 0.5 * ACROSS_M / np.sqrt(2.0), places=6, msg="its edges lie half its side from its middle")
        for step in ((0.4 * ACROSS_M, 0.0, 0.0), (0.0, 0.0, 0.4 * ACROSS_M)):
            self.assertEqual(paint.diamond(middle + step, UP, ACROSS_M)[0][0], key[0], "from point to point it is as long as it is wide")
        for step in ((0.6 * ACROSS_M, 0.0, 0.0), (0.0, 0.0, 0.6 * ACROSS_M), (0.3 * ACROSS_M, 0.0, 0.3 * ACROSS_M)):
            self.assertNotEqual(paint.diamond(middle + step, UP, ACROSS_M)[0][0], key[0])

    def test_a_leaning_plate_wears_its_diamonds_in_its_own_plane(self) -> None:
        lean = np.array([[0.861, 0.509, 0.0]])
        along = np.array([[0.509, -0.861, 0.0]])  # down the plate
        at = np.array([[90.0, 60.0, 400.0]])
        _, edge = paint.diamond(at + np.linspace(0.0, 3.0 * ACROSS_M, 200)[:, None] * along, np.repeat(lean, 200, axis=0), ACROSS_M)
        self.assertGreater(float(edge.max()), 0.45 * ACROSS_M / np.sqrt(2.0), "whole diamonds down the plate")
        self.assertLess(float(edge.min()), 0.05)
        self.assertNotEqual(paint.diamond(at, lean, ACROSS_M)[0][0], paint.diamond(at, UP, ACROSS_M)[0][0], "the roof's diamonds are others")

    def test_the_seams_are_darker_and_the_shades_stay_calm(self) -> None:
        seams, shades = paint.armor().groups[0][2]
        self.assertEqual((seams.level, shades.level, shades.shades), (2, 3, True))
        across = np.stack([np.linspace(0.0, ACROSS_M, 400), np.full(400, 120.0), np.zeros(400)], axis=1)
        n = np.repeat(UP, 400, axis=0)
        out = Relief.flat(400)
        seams._paint_all(across, n, 1.0, 1.0, out, np.ones(400, dtype=bool))
        self.assertAlmostEqual(float(out.tint.min()), 1.0 - paint.SEAM_DARK, places=2)
        self.assertGreater(float(np.mean(out.tint > 0.999)), 0.6, "most of a diamond is its own paint")
        field = np.stack([g.ravel() for g in np.meshgrid(np.linspace(0.0, 400.0, 160), [120.0], np.linspace(0.0, 400.0, 160))], axis=1)
        out = Relief.flat(len(field))
        shades._paint_all(field, np.repeat(UP, len(field), axis=0), 1.0, 1.0, out, np.ones(len(field), dtype=bool))
        lattice = paint.Lattice()
        self.assertGreater(float(out.tint.min()), (1.0 - lattice.tone) * (1.0 - lattice.dark) - 1e-6)
        self.assertLess(float(out.tint.max()), 1.0 + lattice.tone + 1e-6)
        self.assertLess(float(out.tint.std()), 0.12, "a calm lattice, never a checkerboard")


class TrimAndLightTests(unittest.TestCase):
    def test_the_booms_tip_is_yellow_and_a_red_band_follows(self) -> None:
        on_boom = np.array([[0.0, -62.0, 10.0], [0.0, -62.0, 0.5 * sum(paint.BAND_Z)], [0.0, -62.0, 100.0], [0.0, 40.0, 10.0]])
        n = np.repeat(UP, len(on_boom), axis=0)
        np.testing.assert_array_equal(paint.boom_tip(on_boom, n), [1.0, 0.0, 0.0, 0.0])
        np.testing.assert_array_equal(paint.boom_band(on_boom, n), [0.0, 1.0, 0.0, 0.0])
        trim = trim_paints()
        self.assertGreater(trim["yellow"][0], trim["yellow"][2], "yellow")
        self.assertGreater(trim["red"][0], 2.0 * trim["red"][1], "red")

    def test_a_pods_recess_glows_round_its_dark_tubes(self) -> None:
        ahead = np.array([[0.0, 0.0, -1.0]])
        tube = np.array([[guns.POD_TUBE_X[0], guns.POD_TUBE_Y[0], fore.LID_Z]])
        self.assertEqual(float(paint.tube_lids(tube, ahead)[0]), 1.0)
        self.assertEqual(float(paint.pod_light(tube, ahead)[0]), 0.0, "a tube is dark")
        wall = np.array([[0.5 * sum(paint.POD_X), paint.POD_Y[0] + 1.0, 0.5 * sum(paint.POD_Z)]])
        if float(paint._from_tube(wall)[0]) > paint.RIM_M + 3.0:
            self.assertEqual(float(paint.pod_light(wall, ahead)[0]), 1.0, "the back wall is the brightest")
            self.assertLess(float(paint.pod_light(wall, UP)[0]), 0.2, "the side walls only catch it")

    def test_the_flanks_bars_are_white_rows_with_dark_between(self) -> None:
        x, z = 0.5 * sum(paint.SLATS_X), 0.5 * sum(paint.SLATS_Z)
        rows = np.stack([np.full(200, x), np.linspace(paint.SLATS_Y[0] + 0.01, paint.SLATS_Y[1] - 0.01, 200), np.full(200, z)], axis=1)
        out_r = paint.flank_bars(rows, np.repeat([[1.0, 0.0, 0.0]], 200, axis=0))
        self.assertAlmostEqual(float(out_r.mean()), paint.BAR_M / (paint.BAR_M + paint.BAR_GAP_M), delta=0.1)
        self.assertEqual(float(paint.flank_bars(rows, np.repeat([[-1.0, 0.0, 0.0]], 200, axis=0)).max()), 0.0, "only on the slats' outer face")
        self.assertEqual(float(paint.flank_bars(rows * (-1.0, 1.0, 1.0), np.repeat([[-1.0, 0.0, 0.0]], 200, axis=0)).mean()), float(out_r.mean()), "the same to port")

    def test_the_marks_and_the_lamps(self) -> None:
        points = {p.name: p for p in paint.points(LAMP_RED, LAMP_GREEN, [(1.0, 160.0, 700.0)])}
        self.assertEqual(sorted(points), sorted(["mark_name_r", "mark_name_l", "mark_emblem_r", "mark_emblem_l", "tip_bow", "tip_hood", "tip_mast_1",
                                                 *(f"tip_roof_{k}_{s}" for k in (1, 2) for s in "rl")]))
        self.assertGreater(points["mark_emblem_r"].position[2], points["mark_name_r"].position[2], "the emblem aft of the name")
        self.assertAlmostEqual(points["mark_name_r"].position[0], -points["mark_name_l"].position[0])

    def test_each_name_stands_in_the_pool_of_a_lamp_over_it(self) -> None:
        points = {p.name: p for p in paint.points(LAMP_RED, LAMP_GREEN)}
        pools = [m for name, m in paint.markings(trim_paints(), WINDOW_WHITE, WINDOW_AMBER) if name == "hangar_works" and m.kind == "flood"]
        self.assertEqual(len(pools), 2, "one a side")
        for side, sign in (("r", 1.0), ("l", -1.0)):
            mark = points[f"mark_name_{side}"]
            glow = mark.params["glow"]
            at = np.array([[0.0, 0.0, 0.0], [15.0, 0.0, 0.0], [-15.0, 0.0, 0.0], [30.0, 0.0, 0.0]])
            pool = flood_light(at, np.ones((4, 3)), glow, FLOOD_GREY)[:, 0] * glow["strength"]
            self.assertGreater(float(pool[0]), 0.7, "bright on its middle")
            self.assertAlmostEqual(float(pool[1]), float(pool[2]), msg="as much to the one end as to the other")
            self.assertTrue(0.3 < pool[1] / pool[0] < 0.7 and pool[3] < 0.1, "and falling off along it, never an even sign")
            self.assertGreater(glow["lamp"][2], 8.0, "the lamp stands well off the plate")
            self.assertGreater(sign * mark.position[0], 0.0)
        s = ea_warlock().style
        self.assertLess(sum(len(m.part.mesh.faces) for m in paint.lamps(s)) * 2, 60, "a few triangles")
        self.assertFalse(any(m.shapes for m in paint.lamps(s)), "shots pass through the arm")

    def test_the_fleets_gray_on_a_calm_tile(self) -> None:
        style = ea_warlock().style
        hull_gray, plate = style.material("hull").albedo, style.material("hull_panel").albedo
        self.assertLess(max(hull_gray) - min(hull_gray), 0.1, "a gray")
        self.assertGreater(hull_gray[2], hull_gray[0], "a cool one")
        self.assertLess(abs(hull_gray[1] - plate[1]), 0.06, "the armor and the plating differ by a shade, not a color")


if __name__ == "__main__":
    unittest.main()
