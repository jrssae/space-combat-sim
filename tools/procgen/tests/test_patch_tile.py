"""``styles/patch_skin.PatchTile`` (M10-T68, Q109): the Omega's near-range plating, laid by the game as a world-space detail tile."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.core.color import srgb_to_linear
from tools.procgen.styles.patch_skin import PatchSkin, PatchTile


class PatchTileTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.tile = PatchTile()
        cls.maps = cls.tile.maps(256, 16.0, 3)

    def _effective(self, maps: dict) -> np.ndarray:
        """What the tile multiplies the paint by once blended at its alpha."""
        f = srgb_to_linear(maps["albedo"][..., 0] / 255.0)
        return 1.0 - maps["albedo"][..., 3] / 255.0 * (1.0 - f)

    def test_two_maps_whole_factor(self) -> None:
        """Q109's v5.2: the whole multiply factor in the colour, alpha 1 (a blend at half alpha halved the plates' shades), the
        fine features laid at half strength inside it."""
        self.assertEqual(self.maps["albedo"].shape, (256, 256, 4))
        self.assertEqual(self.maps["normal"].shape, (256, 256, 3))
        self.assertTrue(np.all(self.maps["albedo"][..., 3] == 255))
        self.assertEqual(self.tile.alpha, 0.5)

    def test_every_seed_darkens_by_the_same_mean(self) -> None:
        for seed in (0, 5, 99):
            self.assertAlmostEqual(float(self._effective(self.tile.maps(256, 16.0, seed)).mean()), self.tile.mean(), delta=0.003)

    def test_its_contrast_falls_off_with_size(self) -> None:
        """Q109's v5 and the maintainer's "more visible plate patches" (2026-12-02): the grain, chips and plates up to a few metres
        show up close, and a block's mean varies less the bigger the block, so the tile evens out at range."""
        e = self.tile.maps(1024, 16.0, 7)
        f = srgb_to_linear(e["albedo"][..., 0] / 255.0)
        spread = [float(f.reshape(1024 // b, b, 1024 // b, b).mean(axis=(1, 3)).std()) for b in (8, 32, 128, 256)]
        self.assertTrue(all(a > b for a, b in zip(spread, spread[1:])), spread)
        self.assertLess(spread[-1], 0.5 * float(f.std()), "4 m blocks evener")
        self.assertGreater(float(f.std()), 0.04, "the grain and chips show up close")

    def test_its_plates_are_two_crisp_darker_shades(self) -> None:
        """Q109's v5.2 (Grey_Base's plates span about 0.8 to 1.2 of its median): two fixed darker shades, each over its share of
        the tile, none lighter than the paint, and each edge a step one texel wide, not a blur."""
        centres = (np.arange(512) + 0.5) / 32.0
        plates = self.tile._plates(*np.meshgrid(centres, centres), 1.0 / 32.0, 16.0, np.random.default_rng(0))
        self.assertLessEqual(float(plates.max()), 1.0)
        for share, shade in self.tile.plates:
            self.assertAlmostEqual(float((np.abs(plates - shade) < 1e-6).mean()), share, delta=0.03)
        edge = (plates < 1.0 - 1e-6) & (np.abs(plates - 0.80) > 1e-6) & (np.abs(plates - 0.62) > 1e-6)
        self.assertLess(float(edge.mean()), 0.06, "only the edges' one texel lies between the shades")
        lone = PatchTile(plates=((0.2, 0.7),))._plates(*np.meshgrid(centres, centres), 1.0 / 32.0, 16.0, np.random.default_rng(1))
        self.assertGreater(float(np.abs(lone[:, 2:] - lone[:, :-2]).max()), 0.95 * 0.3, "the whole shade within two texels")

    def test_its_plates_reach_grey_bases_depth(self) -> None:
        """Q109's v5.2: at a quarter metre the tile spans about as far below its median as Grey_Base's plates do."""
        f = srgb_to_linear(self.tile.maps(1024, 16.0, 7)["albedo"][..., 0] / 255.0)
        quarter = f.reshape(64, 16, 64, 16).mean(axis=(1, 3))
        self.assertLess(float(np.percentile(quarter, 5) / np.median(f)), 0.75)

    def test_the_tile_tiles_turned_and_mirrored(self) -> None:
        """The game turns and mirrors each 16 m cell its own way: whichever two orientations meet, the edge columns differ no more
        than any two neighbouring columns (its grain), and smoothed (its mottling) no more than twice as much: under one grey
        level of the multiply factor, which meets its border only in value, not in slope."""
        a = self.maps["albedo"][..., 0].astype(float)
        smooth = sum(np.roll(a, (dy, dx), (0, 1)) for dy in range(-2, 3) for dx in range(-2, 3)) / 25.0
        turns = [np.rot90(a, k)[:, ::m] for k in range(4) for m in (1, -1)]
        soft = [np.rot90(smooth, k)[:, ::m] for k in range(4) for m in (1, -1)]
        inside = float(np.abs(np.diff(a, axis=1)).mean())
        inside_soft = float(np.abs(np.diff(soft[0], axis=1)).mean())
        for i in range(8):
            for j in range(8):
                self.assertLess(float(np.abs(turns[i][:, -1] - turns[j][:, 0]).mean()), 1.5 * inside, (i, j))
                self.assertLess(float(np.abs(soft[i][:, -1] - soft[j][:, 0]).mean()), 2.0 * inside_soft, (i, j))

    def test_the_weave_covers_the_tile_in_many_tones(self) -> None:
        """Long rectangles across each other in tones of their own: no bare paint, a wider spread than the loose plates', the same mean
        whatever the seed, and still even at range."""
        weave = PatchTile(weave=(0.42, 1.0), target_mean=0.70)
        for seed in (0, 5):
            f = self._effective(weave.maps(256, 16.0, seed))
            self.assertAlmostEqual(float(f.mean()), 0.70, delta=0.01)
            metre = [g.reshape(16, 16, 16, 16).mean(axis=(1, 3)) for g in (f, self._effective(self.tile.maps(256, 16.0, seed)))]
            self.assertGreater(*(1.0 / k * float(m.std() / m.mean()) for k, m in zip((1.5, 1.0), metre, strict=True)), "bolder at a meter")
        centres = (np.arange(256) + 0.5) / 8.0
        plates = weave._weave(*np.meshgrid(centres, centres), 1.0 / 8.0, 32.0, np.random.default_rng(0))
        self.assertGreater(len(np.unique(np.round(plates, 3))), 20, "each rectangle a tone of its own")

    def test_a_skin_without_a_tile_lays_none(self) -> None:
        self.assertIsNone(PatchSkin().detail_tile(256, 0))
        self.assertIsNotNone(PatchSkin(tile_m=16.0, tile=PatchTile()).detail_tile(64, 0))


if __name__ == "__main__":
    unittest.main()
