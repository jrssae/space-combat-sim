"""``ea_omega``'s drum: the long slanted troughs are open, and every face the triangle budget leaves bare wears its lattice and machinery in
paint, light on dark (``parts/ea_omega_relief.py``), on all four quarters alike.
"""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.core.bleed import split_hard_corners
from tools.procgen.core.geometry import Mesh
from tools.procgen.core.textured_mesh import TexturedPart, atlas_of
from tools.procgen.core.textures import bake_maps
from tools.procgen.parts import ea_omega_hub as hub
from tools.procgen.parts import ea_omega_loft as loft
from tools.procgen.parts import ea_omega_relief as relief
from tools.procgen.styles.ea_omega import ea_omega as ea_omega_style

TROUGH_DEEP_M = 3.0
QUARTERS = [(sx, sy) for sx in (1.0, -1.0) for sy in (1.0, -1.0)]
CELL_M, CELLS = 33.1, 9  # the slanted trough's crossed braces: how far apart they stand, how many
FIRST_Z = 576.7


class DrumReliefTests(unittest.TestCase):
    def test_the_slanted_troughs_are_open(self) -> None:
        """No face over a trough's floor: it was once closed by a lid flush with its rim."""
        table = next(s for s in loft.region("drum_hub")["shells"] if s["name"] == "hub_bar_c")
        tris = loft.shell_triangles(table)
        face = relief.FACES["trough"]
        flat = face.local(tris)
        facing = np.cross(flat[:, 1] - flat[:, 0], flat[:, 2] - flat[:, 0])
        facing /= np.linalg.norm(facing, axis=1, keepdims=True)
        rim = float(flat[..., 2].max())
        self.assertGreater(rim, TROUGH_DEEP_M, "the rim stands over the floor")
        for k in range(CELLS):
            for up in (48.0, 63.5, 79.0):
                at = np.array([FIRST_Z + k * CELL_M, up])
                a, b, c = (flat[:, i, :2] - at for i in range(3))
                turns = np.stack([p[:, 0] * q[:, 1] - p[:, 1] * q[:, 0] for p, q in ((a, b), (b, c), (c, a))])
                over = np.all(turns > 0.0, axis=0) | np.all(turns < 0.0, axis=0)
                outward = over & (facing[:, 2] > 0.5)
                self.assertTrue(outward.any(), "there is a floor")
                self.assertLess(float(flat[outward][..., 2].max()), rim - TROUGH_DEEP_M, f"cell {k + 1} is open")

    def test_every_face_wears_light_parts_on_its_floor(self) -> None:
        for name, face in relief.FACES.items():
            shade, cover = relief.drawing(name)
            painted = cover > 0.99
            self.assertGreater(float((painted & (shade > 0.6)).mean()), 0.05, f"{name}: light parts")
            self.assertGreater(float((painted & (shade < 0.3)).mean()), 0.04 if face.floors else 0.003, f"{name}: dark round them")
            self.assertLessEqual(float(shade.max()), 1.0, name)

    def test_the_four_quarters_wear_the_same_paint(self) -> None:
        rng = np.random.default_rng(1)
        for name, face in relief.FACES.items():
            n = np.asarray(face.normal) / np.hypot(*face.normal)
            low, high = max(face.span[0], 0.0) if name == "flank" else face.span[0], min(face.span[1], 0.0) if name == "roof" else face.span[1]
            z, up = rng.uniform(*face.z, 200), rng.uniform(low, high, 200)
            points = np.stack([face.at * n[0] - up * n[1], face.at * n[1] + up * n[0], z], axis=1)
            normals = np.tile([*n, 0.0], (len(points), 1))
            shade, cover = relief.paint(points, normals)
            self.assertTrue(cover.any(), name)
            for sx, sy in QUARTERS:
                turn = np.array([sx, sy, 1.0])
                for got, want in zip(relief.paint(points * turn, normals * turn), (shade, cover), strict=True):
                    np.testing.assert_allclose(got, want, atol=1e-9, err_msg=name)
            self.assertFalse(relief.paint(points, -normals)[1].any(), f"{name}: nothing on what faces inward")

    def test_the_trough_is_baked_with_its_braces(self) -> None:
        """On the maps themselves, at the drum's own texels: the braces' crossings light, the floor between them near black and matte metal (any
        other dark paint shines gray in the sun), no edge band."""
        style = ea_omega_style().style
        for module in hub.modules(style):
            if not module.name.startswith("hub_bar_c_"):
                continue
            mesh = split_hard_corners(Mesh(module.part.mesh.vertices, module.part.mesh.faces, module.part.mesh.face_material, module.part.mesh.materials))
            marks = tuple(m for _, m in relief.markings((module.name,), style.material("hull").albedo))
            atlas = atlas_of([TexturedPart(mesh, (0, 0, 0), marks, module.name)], 1024, 0.8, style=style)
            self.assertLess(atlas.texel_m, 1.0)
            maps, b = bake_maps(atlas, style, seed=42, occlusion=False, normal_scale=1), atlas.buffers
            at = relief.FACES["trough"].local(np.abs(b.position))
            floor = b.filled & (np.abs(at[..., 2]) < 0.2) & (np.abs(b.normal[..., 2]) < 0.1) & (at[..., 0] > 562.0) & (at[..., 0] < 855.0)
            light = maps["albedo"].astype(float).mean(axis=2)
            self.assertGreater(int(maps["band"][floor & (at[..., 1] > 45.0) & (at[..., 1] < 82.0)].min()), 127, "the edge band keeps off the floor")
            deep = np.zeros_like(floor)
            shade, cover = relief.paint(b.position[floor], b.normal[floor])
            deep[floor] = (shade < 0.06) & (cover > 0.99)
            self.assertGreater(int(deep.sum()), 1000)
            self.assertGreater(float(maps["orm"][deep][:, 2].mean()), 220.0, "a hollow is metal")
            self.assertGreater(float(maps["orm"][deep][:, 1].mean()), 215.0, "and matte")
            for k in range(CELLS):
                along = np.abs(at[..., 0] - FIRST_Z - k * CELL_M)
                node = floor & (along < 1.0) & (np.abs(at[..., 1] - 63.5) < 1.0)
                self.assertGreater(float(light[node].mean()), 70.0, f"{module.name}: crossing {k + 1}")
                between = floor & (along > 12.5) & (along < 13.5) & (np.abs(at[..., 1] - 63.5) > 8.0) & (np.abs(at[..., 1] - 63.5) < 9.0)
                self.assertLess(float(light[between].mean()), 45.0, f"{module.name}: between the braces of cell {k + 1}")
                self.assertLess(float(maps["orm"][node][:, 2].mean()), 120.0, "a brace is paint")


if __name__ == "__main__":
    unittest.main()
