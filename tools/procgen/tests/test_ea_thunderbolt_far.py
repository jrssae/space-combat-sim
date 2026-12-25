"""``ea_thunderbolt``'s far mesh: the outline and the large shapes it keeps, and the wing's color it still takes."""

from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ea_thunderbolt as bolt
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.context import BuildContext
from tools.procgen.core.image import read_png
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds
from tools.procgen.tests.test_ea_thunderbolt import MISSING, SMALL


@unittest.skipIf(MISSING, MISSING)
class ThunderboltFarMeshTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name)
        cls.out = bolt.build(BuildContext(cls.dir, seed=42, options={**SMALL, "far_mesh": True}))
        cls.mesh = manifest_io.read_manifest(cls.dir)["mesh"]
        cls.lod = cls.mesh["lods"][0]

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def test_it_keeps_the_open_wings_and_the_thin_fins(self) -> None:
        assert_far_mesh_holds(self, self.dir, self.mesh, bolt.LENGTH_M)
        self.assertLess(self.lod["triangles"], 0.2 * self.mesh["triangles"])
        self.assertIn(self.lod["file"], {p.name for p in self.out.files})

    def test_the_stripes_stay_a_mask_the_wings_color_goes_on(self) -> None:
        livery = self.mesh["livery"]
        self.assertEqual(self.lod["livery"], {key: livery[key] for key in ("hull_paint", "stripe_paint")})
        albedo = read_png(self.dir / self.lod["surfaces"][0]["albedo"])
        self.assertEqual(albedo.shape[2], 4)
        mask = albedo[..., 3] > 200
        self.assertTrue(0.01 < float(mask.mean()) < 0.5)
        color = albedo[mask][:, :3].astype(np.float64)
        self.assertGreater(float((color[:, 0] - color[:, 2]).mean()), 40.0, "red where the mask is")


if __name__ == "__main__":
    unittest.main()
