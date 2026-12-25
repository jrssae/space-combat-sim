"""``drazi_sunhawk`` (197 m): the Drazi Sunhawk on the capital framework, drawn with its source model's own faces (under Git LFS;
docs/assets-capital/ships/drazi_sunhawk.md): every shell closed, and what it shares with the Warbird (``drazi_hawk_checks.py``): its
outline, size, sections, the three-barreled beam, the pod guns, the twelve racks, the drive and the jets, the class budget and the far mesh."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.assets import ASSETS
from tools.procgen.assets import drazi_sunhawk as sunhawk
from tools.procgen.core import shell_close
from tools.procgen.parts import drazi_sunhawk_hull, drazi_sunhawk_source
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


class SunhawkBuildTests(HawkBuildChecks, unittest.TestCase):
    asset, size_m, unit = sunhawk, (197.0, 141.9, 45.0), 1.0


class SunhawkLayoutTests(HawkLayoutChecks, unittest.TestCase):
    asset, hull, source, lit = sunhawk, drazi_sunhawk_hull, drazi_sunhawk_source, "bulb"

    def test_registered_and_its_source_is_fetched(self) -> None:
        self.assertEqual(self.source.missing(), "", "the model is in git under LFS: CI's jobs fetch it")
        self.assertNotIn(self.asset.ASSET_ID, ASSETS, "it is not in the game yet, so no build makes it")


if __name__ == "__main__":
    unittest.main()
