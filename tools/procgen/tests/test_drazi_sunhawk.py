"""``drazi_sunhawk`` (350 m): the Drazi Sunhawk on the capital framework, drawn with its source model's own faces (under Git LFS;
docs/assets-capital/ships/drazi_sunhawk.md): every shell closed, and what it shares with the Warbird (``drazi_hawk_checks.py``): its
outline, size, sections, the three-barreled beam, the pod guns, the twelve racks, the drive and the jets, the class budget and the far mesh. Its own: where its paint goes, the bulb's
cells and the satin finish."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.assets import drazi_sunhawk as sunhawk
from tools.procgen.core import shell_close
from tools.procgen.parts import drazi_hawk_paint, drazi_sunhawk_hull, drazi_sunhawk_source
from tools.procgen.parts import drazi_sunhawk_marks as marks
from tools.procgen.styles.drazi_sunhawk import ENAMEL, GLINT, LIGHTS, ROUGHNESS, SKIN, drazi_sunhawk
from tools.procgen.styles.drazi_sunhawk import marks as paint
from tools.procgen.tests.drazi_hawk_checks import HawkBuildChecks, HawkLayoutChecks


class ShellCloseTests(unittest.TestCase):
    def test_an_open_box_is_closed_with_the_corners_it_has(self) -> None:
        c = np.array([[x, y, z] for x in (0.0, 1.0) for y in (0.0, 1.0) for z in (0.0, 1.0)])
        quads = ((0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3))
        whole = np.array([[c[q[i]] for i in t] for q in quads for t in ((0, 1, 2), (0, 2, 3))])
        volume = lambda t: float(np.einsum("ij,ij->i", t[:, 0], np.cross(t[:, 1], t[:, 2])).sum() / 6.0)  # noqa: E731
        opened = whole[:-2]
        self.assertEqual((shell_close.open_edges(whole), shell_close.open_edges(opened)), (0, 4))
        closed = shell_close.closed(opened)
        self.assertEqual(len(closed), len(whole), "two faces fill a square hole")
        self.assertAlmostEqual(abs(volume(closed)), 1.0, places=6)
        self.assertEqual(len({tuple(np.round(p, 6)) for p in closed.reshape(-1, 3)}), 8, "no corner of its own")
        mixed = np.concatenate([whole[:4], whole[4:6][:, ::-1], whole[6:]])
        for name, given in {"inside out": opened[:, ::-1], "one side wound against the rest": mixed}.items():
            mended = shell_close.closed(given)
            self.assertEqual((len(mended), shell_close.open_edges(mended)), (len(whole), 0), name)
            self.assertAlmostEqual(volume(mended - 0.5), 1.0, places=6, msg=f"{name}: it looks out all round")


class SunhawkBuildTests(HawkBuildChecks, unittest.TestCase):
    asset, size_m, unit = sunhawk, (350.0, 252.1, 79.9), 350.0 / 197.0


class SunhawkLayoutTests(HawkLayoutChecks, unittest.TestCase):
    asset, hull, source, lit = sunhawk, drazi_sunhawk_hull, drazi_sunhawk_source, "bulb"

    def _cover(self, cover: drazi_hawk_paint.Cover, places: list[tuple[float, float, float]], way: tuple[float, float, float]) -> list[float]:
        """What ``cover`` paints at places on a ship of 197 m, on faces that look ``way``."""
        return cover(np.array(places) * drazi_sunhawk_hull.UNIT, np.tile(way, (len(places), 1))).round(2).tolist()

    def test_the_twelve_racks_are_the_dark_bars_of_the_yellow_band(self) -> None:
        unit = drazi_sunhawk_hull.UNIT
        racks = [shell for shell in drazi_sunhawk_source.shells()["racks"] if np.ptp(shell[..., 2]) > 10.0 * unit]
        self.assertEqual(len(racks), 12)
        for rack in racks:
            self.assertEqual(set(marks.role("racks", rack, unit)), {"bar"})
            z = np.array([rack[..., 2].min(), rack[..., 2].max()]) / unit
            self.assertTrue(marks.BAND_Z[0] < z[0] and z[1] < marks.BAND_Z[1], "the band is wider than a bar is long")
        painted = [m for m in self.spec.markings if m[1].kind == "paint" and m[1].colour == paint().yellow]
        self.assertEqual([part for part, _ in painted], ["fuselage_waist"])

    def test_the_prow_is_red_and_its_edge_torn(self) -> None:
        axis, up, prow = drazi_hawk_paint.AXIS_Y, (0.0, 1.0, 0.0), marks.prow(drazi_sunhawk_hull.UNIT)
        self.assertEqual(self._cover(prow, [(0.0, axis + 4.0, 12.0), (0.0, axis + 7.0, 24.0), (0.0, axis + 8.0, 31.0), (0.0, axis, 90.0)], up), [1.0, 1.0, 0.0, 0.0])
        turn = np.linspace(0.0, 2.0 * np.pi, 200, endpoint=False)
        edge = self._cover(prow, [(8.0 * np.cos(a), axis + 8.0 * np.sin(a), 27.5) for a in turn], up)
        self.assertTrue(0.2 < float(np.mean(edge)) < 0.8, "some teeth reach here and some do not")

    def test_a_red_panel_and_a_lamp_lie_on_the_outer_face_of_every_pod(self) -> None:
        unit = drazi_sunhawk_hull.UNIT
        for pod, side in (("pod_r", 1.0), ("pod_low", -1.0)):
            x, y, out = marks.POD_X[pod], marks.POD_Y[pod], (0.0, side, 0.0)
            at = [(x, y + side * 3.7, 80.0), (-x, y + side * 3.7, 105.0), (x + 3.0, y + side * 3.7, 80.0), (x, y - side * 3.7, 80.0)]
            self.assertEqual(self._cover(marks.panel(pod, unit), at, out), [1.0, 1.0, 0.0, 0.0], pod)
            self.assertEqual(self._cover(marks.lamp(pod, unit), [(x, y + side * 4.3, marks.LAMP_Z), at[0]], out), [1.0, 0.0], pod)

    def test_the_bulb_glows_in_cells_longer_than_wide_in_a_dimmer_web(self) -> None:
        mesh = self.modules["bulb"].part.mesh
        at = mesh.vertices[mesh.faces].mean(axis=1)
        cells, web = marks.cells(at, at), marks.web(at, at)
        np.testing.assert_allclose(cells + web, 1.0)
        self.assertTrue(0.3 < float(cells.mean()) < 0.6)
        step = lambda way: float(np.abs(marks.cells(at + np.array(way), at) - cells).mean())  # noqa: E731
        self.assertLess(step((0.0, 0.0, 2.0)), 0.8 * step((2.0, 0.0, 0.0)), "it changes slower along the ship")
        self.assertGreater(LIGHTS.cell[1], LIGHTS.web[1])

    def test_its_plating_is_satin_plate_by_plate_and_does_not_flare_edge_on(self) -> None:
        look = drazi_sunhawk()
        rough = {role: look.style.materials[role].roughness_value for role in ("hull", "pod", "bar", "tip", "cap")}
        self.assertEqual(rough, {"hull": ROUGHNESS, "pod": ROUGHNESS, "bar": ENAMEL, "tip": ENAMEL, "cap": ENAMEL})
        self.assertGreater(SKIN.sheen, 0.08, "one plate shines a little more than the next")
        self.assertEqual(look.surface["glint"], GLINT)


if __name__ == "__main__":
    unittest.main()
