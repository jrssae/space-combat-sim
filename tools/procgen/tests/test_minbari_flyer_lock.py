"""The Minbari Flyer's docking lock: on its back, a low ring that a ship's collar fits, with nothing over its face, and room between the craft
and the White Star's belly when the two are mated (``parts/dock_lock.py``, ``parts/isa_whitestar_collar.py``). From the parts; nothing is built."""

from __future__ import annotations

import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import minbari_flyer as mf
from tools.procgen.assets.ea_shuttles import origin_of
from tools.procgen.core import civilian as cv
from tools.procgen.core.context import BuildContext
from tools.procgen.parts import dock_lock
from tools.procgen.parts import isa_whitestar_collar as collar
from tools.procgen.parts import minbari_flyer as mp


class MinbariFlyerLockTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.parts = {p.name: p.part for p in mf.CRAFT.assemble(mf.CRAFT.look.style)}
        cls.xyz = np.concatenate([p.mesh.vertices for p in cls.parts.values()])
        ((cls.name, cls.at, cls.out),) = mf.CRAFT.docks(cls.parts)

    def test_it_looks_up_from_the_middle_of_the_back(self) -> None:
        self.assertEqual((self.name, tuple(self.out)), ("dorsal_lock", (0.0, 1.0, 0.0)))
        self.assertEqual(self.at[0], 0.0)
        crown = max(float(r[:, 1].max()) for r in mp.rings_of("fuselage"))
        self.assertTrue(0.03 < self.at[1] - crown < 0.12, "a low ring, not a turret")

    def test_its_ring_is_a_collars_size_and_nothing_stands_over_its_face(self) -> None:
        far = np.hypot(self.xyz[:, 0], self.xyz[:, 2] - self.at[2])
        near = self.xyz[far < 1.05 * dock_lock.RADIUS_M]
        self.assertAlmostEqual(float(near[:, 1].max()), self.at[1], places=6)
        face = self.xyz[(np.abs(self.xyz[:, 1] - self.at[1]) < 1e-6)]
        self.assertAlmostEqual(float(np.hypot(face[:, 0], face[:, 2] - self.at[2]).max()), (collar.SLEEVES[-1][1] - 0.05) * (1.0 + dock_lock.LOBE_DEPTH), places=3)

    def test_mated_no_part_of_it_comes_near_the_belly(self) -> None:
        """The belly by the port is flat across and never lower than 0.9 m under the skin at the port, as far as the Flyer reaches."""
        rises = float(self.xyz[:, 1].max()) - self.at[1]
        self.assertGreater(collar.REACH_M - rises - 0.9, 1.5)

    def test_the_crafts_origin_does_not_move_for_it(self) -> None:
        self.assertEqual(mf.CRAFT.add_ons, (mp.LOCK,))
        sampled = cv.sample_pieces(mf.CRAFT.assemble(mf.CRAFT.look.style), BuildContext(Path(), seed=42), 0.25)
        bare = cv.centroid([s for s in sampled if s.piece.name != mp.LOCK])
        np.testing.assert_array_equal(origin_of(mf.CRAFT, sampled), bare)
        self.assertGreater(float(np.abs(cv.centroid(sampled) - bare).max()), 0.01, "counted, it would")


if __name__ == "__main__":
    unittest.main()
