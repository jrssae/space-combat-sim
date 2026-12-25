"""``core/standard_paint.py``: a standard piece baked once and drawn by every hull that carries it."""

from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.core import civilian as cv
from tools.procgen.core.geometry import box
from tools.procgen.core.glb import read_glb
from tools.procgen.core.image import read_png
from tools.procgen.core.standard_paint import ROW_STEP_PX, standard_paint
from tools.procgen.core.textured_mesh import TexturedPart, pack_parts, write_textured_mesh
from tools.procgen.styles.ea_civilian import EA_CIVILIAN

ATLAS_PX, TEXEL_M = 256, 0.1
STYLE = cv.at_texel(EA_CIVILIAN, TEXEL_M)
CRATE = box((3.0, 2.0, 4.0), EA_CIVILIAN.material("hull_panel"))


def crate_paint(**kw):
    return standard_paint([TexturedPart(CRATE, (0, 0, 0), (), "crate")], STYLE, ATLAS_PX, kw.get("texel", TEXEL_M), 42, {"low": 1})


class StandardPaintTests(unittest.TestCase):
    def test_the_copies_of_two_hulls_share_the_pieces_texels(self) -> None:
        paint = crate_paint()
        self.assertEqual(paint.rows % ROW_STEP_PX, 0)
        seen = []
        with tempfile.TemporaryDirectory() as tmp:
            for name, size, places in (("a", 5.0, [(9.0, 0.0, 0.0)]), ("b", 8.0, [(20.0, 3.0, 1.0), (-20.0, 3.0, 1.0)])):
                hull = TexturedPart(box((size, size, size), EA_CIVILIAN.material("hull")), (1, 2, 3), (), "hull")
                copies = [TexturedPart(CRATE.translated(at), (4, 5, 6), (), f"crate_{k}", standard="crate") for k, at in enumerate(places)]
                _, section = write_textured_mesh(Path(tmp), name, [hull, *copies], STYLE, ATLAS_PX, 0.2, seed=len(name) + int(size), occlusion=False,
                                                 normal_scale=1, grid=False, standard=paint)
                self.assertEqual(section["triangles"], 12 * (1 + len(places)))
                self.assertGreater(section["atlas_fill"], paint.packed.packed.fill, "the piece's rows count as filled")
                uv = read_glb(Path(tmp) / f"{name}.glb").primitives[0].uv
                foot = paint.rows / ATLAS_PX
                self.assertTrue((uv[:, 1] < foot).any() and (uv[:, 1] > foot).any(), "copies on the piece's rows, the hull below")
                seen.append({key: read_png(Path(tmp) / f"{name}_{key}.png")[: paint.rows] for key in ("albedo", "normal", "orm")})
        for key in seen[0]:
            np.testing.assert_array_equal(seen[0][key], seen[1][key], err_msg=key)
        self.assertGreater(float(seen[0]["albedo"].std()), 0.5, "the rows are painted")

    def test_without_the_paint_a_copy_has_charts_of_its_own(self) -> None:
        packed = pack_parts([TexturedPart(CRATE, (0, 0, 0), (), "crate_1", standard="crate")], ATLAS_PX, TEXEL_M)
        self.assertTrue(packed.face_own.all())

    def test_what_does_not_match_is_said(self) -> None:
        with self.assertRaises(ValueError):
            crate_paint(texel=0.001)
        paint = crate_paint()
        self.assertRaises(KeyError, paint.face_uv01, "barrel")
        other = TexturedPart(CRATE.translated((0.0, 0.0, 0.0)).concatenate([CRATE, CRATE]), (0, 0, 0), (), "x", standard="crate")
        with self.assertRaises(ValueError):
            pack_parts([other, TexturedPart(CRATE, (0, 0, 0), (), "hull")], ATLAS_PX, TEXEL_M, standard=paint)
        with tempfile.TemporaryDirectory() as tmp, self.assertRaises(ValueError):
            write_textured_mesh(Path(tmp), "a", [TexturedPart(CRATE, (0, 0, 0), (), "hull")], STYLE, 512, TEXEL_M, occlusion=False,
                                normal_scale=1, standard=paint)


if __name__ == "__main__":
    unittest.main()
