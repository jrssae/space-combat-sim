"""The capitals' far meshes (M10-T89): a light skin of every piece, its outline kept, its paint baked from the piece's maps.

A small made-up hull (a body, a box buried in it, a thin fin and a mast) checks the shape rules, the paint and the manifest
entry; the test cruiser checks that every capital build writes one for each piece.
"""

from __future__ import annotations

import json
import math
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import numpy as np

from tools.procgen.assets import capital_test_cruiser as ctc
from tools.procgen.core import civilian as cv
from tools.procgen.core import far_backing
from tools.procgen.core import far_floor as ff
from tools.procgen.core import far_levels
from tools.procgen.core import far_mesh as fm
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.context import BuildContext
from tools.procgen.core.decimate import decimate
from tools.procgen.core.far_levels import FarLevel
from tools.procgen.core.geometry import Material, Mesh, box
from tools.procgen.core.glb import GlbPrimitive, read_glb, write_glb
from tools.procgen.core.image import read_png, write_png
from tools.procgen.core.isosurface import edge_faults
from tools.procgen.core.uv_atlas import charts_of, pack
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds

PAINT_PX = 64
RED, GREY = (200, 30, 20), (90, 90, 90)
GLOW = (255, 220, 120)
TOP_UV, SIDE_UV, LAMP_UV = (0.25, 0.25), (0.75, 0.75), (0.25, 0.75)
LENGTH = 200.0
LAMP_AT = (0.0, 0.0, -LENGTH / 2)  # the bow's face glows


def _hull() -> Mesh:
    m = Material("hull", (0.5, 0.5, 0.5))
    return Mesh.concatenate([
        box((40.0, 30.0, LENGTH), m),
        box((20.0, 10.0, 60.0), m, (0.0, 0.0, 20.0)),  # buried: no part of the outline or the paint
        box((1.5, 30.0, 60.0), m, (0.0, 30.0, 10.0)),  # a fin, thinner than a grid cell (2 m)
        box((2.0, 50.0, 2.0), m, (0.0, -40.0, -60.0)),  # a mast
    ])


def _write_piece(folder: Path) -> dict:
    """The hull as a piece's glb with its maps; each face reads one texel: the tops red, the bow's face glowing, the rest grey."""
    mesh = _hull()
    corners = mesh.vertices[mesh.faces]
    normal = mesh.face_normals()
    uv = np.tile(np.array(SIDE_UV), (len(corners), 1))
    uv[normal[:, 1] > 0.9] = TOP_UV
    uv[(normal[:, 2] < -0.9) & (np.abs(corners[:, :, 2].mean(axis=1) - LAMP_AT[2]) < 0.1)] = LAMP_UV
    primitive = GlbPrimitive(corners.reshape(-1, 3), np.repeat(normal, 3, axis=0), np.repeat(uv, 3, axis=0),
                             np.arange(len(corners) * 3), "hull")
    write_glb(folder / "toy.glb", [primitive], "toy")
    half = PAINT_PX // 2
    albedo = np.full((PAINT_PX, PAINT_PX, 3), GREY, dtype=np.uint8)
    albedo[:half, :half] = RED
    emissive = np.zeros((PAINT_PX, PAINT_PX, 3), dtype=np.uint8)
    emissive[half:, :half] = GLOW
    orm = np.full((PAINT_PX, PAINT_PX, 3), (255, 150, 60), dtype=np.uint8)
    normal_map = np.full((PAINT_PX, PAINT_PX, 3), (128, 128, 255), dtype=np.uint8)
    for key, image in (("albedo", albedo), ("emissive", emissive), ("orm", orm), ("normal", normal_map)):
        write_png(folder / f"toy_{key}.png", image)
    surface = {"name": "hull", "blend": False, "transmittance": 0.0, "emissive_strength": 4.0,
               **{key: f"toy_{key}.png" for key in ("albedo", "normal", "orm", "emissive")},
               "world_detail": {"albedo": "detail.png", "normal": "detail_n.png", "tile_m": 16.0, "px": 64}}
    return {"file": "toy.glb", "triangles": int(len(corners)), "surfaces": [surface]}


class FarMeshTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name)
        cls.entry = _write_piece(cls.dir)
        cls.lod, cls.files = fm.build_far(cls.dir, cls.entry, 400, fm.far_from_m(LENGTH), LENGTH, cells=96)
        far = read_glb(cls.dir / cls.lod["file"]).primitives[0]
        cls.positions = np.asarray(far.positions, dtype=float)
        cls.faces = np.asarray(far.indices, dtype=np.int64).reshape(-1, 3)

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def test_budget_and_class_numbers(self) -> None:
        self.assertLessEqual(self.lod["triangles"], 2 * 400, "at most twice the asked triangles (BUDGET_STEPS)")
        self.assertEqual(len(self.faces), self.lod["triangles"])
        self.assertEqual(fm.far_triangles("capital"), 3000, "an Omega-size hull: about 3 k (maintainer, 2026-11-26)")
        self.assertLess(fm.far_triangles("cruiser"), fm.far_triangles("capital"))
        self.assertGreater(fm.far_triangles("dreadnought"), fm.far_triangles("capital"))
        self.assertAlmostEqual(fm.far_from_m(1714.3), 13543.0, delta=1.0)

    def test_outline_kept(self) -> None:
        iou = self.lod["outline_iou"]
        self.assertGreaterEqual(iou["top"], fm.OUTLINE_MIN)
        self.assertGreaterEqual(iou["side"], fm.OUTLINE_MIN)
        # Seen from ahead the toy is mostly its fin and mast edge on, each drawn about a cell (2 m) thick: a real hull's front
        # is mostly body.
        self.assertGreaterEqual(iou["front"], 0.9)

    def test_the_outline_floor_follows_the_swap(self) -> None:
        """Q145: the further out a far mesh swaps in, the fewer pixels its hull covers there and the lower its outline floor: the
        generator's own 0.95 for a near swap, down to 0.80. Any hull swapping at the same lengths gets the same floor."""
        floors = [ff.outline_floor(LENGTH, k * LENGTH) for k in (1.0, 4.0, fm.FAR_FROM_LENGTHS, 16.0, 40.0, 100.0)]
        self.assertEqual(floors, sorted(floors, reverse=True))
        self.assertEqual((floors[0], floors[-1]), (fm.OUTLINE_MIN, ff.FLOOR_LOWEST))
        self.assertAlmostEqual(ff.outline_floor(LENGTH, fm.far_from_m(LENGTH)), 0.918, delta=0.001, msg="today's swap, 195 px")
        self.assertEqual(ff.outline_floor(1714.3, fm.far_from_m(1714.3)), ff.outline_floor(38.0, fm.far_from_m(38.0)))

    def test_a_far_mesh_without_its_fin_fails_the_large_shapes(self) -> None:
        # The toy's front is mostly its fin and mast edge on (``test_outline_kept``), so the top and side views carry this check.
        full = ff.full_shape(self.dir, self.entry)
        cover = ff.shape_cover(full, (self.positions, self.faces))
        self.assertGreaterEqual(min(cover["top"], cover["side"]), ff.SHAPE_MIN)
        fin = self.positions[self.faces][:, :, 1].mean(axis=1) > 18.0  # the fin stands from y 15 to 45
        self.assertLess(ff.shape_cover(full, (self.positions, self.faces[~fin]))["side"], ff.SHAPE_MIN)

    def test_thin_parts_kept_and_buried_parts_gone(self) -> None:
        lo, hi = self.positions.min(axis=0), self.positions.max(axis=0)
        self.assertGreater(hi[1], 40.0, "the fin (up to y 40) is still there")
        self.assertLess(lo[1], -55.0, "most of the mast (down to y -65) is still there")
        self.assertEqual(edge_faults(self._welded()), 0, "the skin is closed")

    def _welded(self) -> np.ndarray:
        _, index = np.unique(np.round(self.positions, 4), axis=0, return_inverse=True)
        return index.reshape(-1, 3)

    def test_paint_follows_facing(self) -> None:
        albedo = read_png(self.dir / f"toy_far_albedo.png")
        emissive = read_png(self.dir / f"toy_far_emissive.png")
        far = read_glb(self.dir / self.lod["file"]).primitives[0]
        uv = np.asarray(far.uv, dtype=float).reshape(-1, 3, 2).mean(axis=1)
        normal = np.asarray(far.normals, dtype=float)[::3]
        centre = self.positions.reshape(-1, 3, 3).mean(axis=1)
        px = np.clip((uv * albedo.shape[0]).astype(int), 0, albedo.shape[0] - 1)
        colour = albedo[px[:, 1], px[:, 0]].astype(float)
        top = (normal[:, 1] > 0.9) & (np.abs(centre[:, 1] - 15.0) < 3.0)
        side = (np.abs(normal[:, 0]) > 0.9) & (np.abs(centre[:, 0]) > 15.0)
        self.assertTrue(top.any() and side.any())
        self.assertGreater(colour[top, 0].mean(), 1.5 * colour[top, 1].mean(), "the body's top bakes red")
        self.assertLess(abs(colour[side, 0].mean() - colour[side, 1].mean()), 20.0, "its sides bake grey")
        bow = (normal[:, 2] < -0.9) & (centre[:, 2] < -LENGTH / 2 + 3.0)
        glow = emissive[px[bow, 1], px[bow, 0]].astype(float).sum(axis=1)
        self.assertGreater(glow.mean(), 100.0, "the bow's face keeps its glow")

    def test_the_edge_band_is_baked_into_the_far_maps(self) -> None:
        """Q109's v5.1: a surface whose band the hull shader cuts from its ``band`` map gets it painted on its far mesh, as the near
        one shows it, and the darkening of its world-space tile with it."""
        values = {"albedo": np.full((3, 3), 0.5), "orm": np.full((3, 3), 0.6), "emissive": np.zeros((3, 3)),
                  "band": np.array([[0.2, 0.0, 0.0], [0.8, 0.0, 0.0], [0.2, 0.0, 0.0]])}
        band = {"threshold": 0.5, "shade": 0.3, "rough": 0.1}
        out = fm.with_edge_band(values, np.array([0, 0, 1]), [{"name": "hull", "edge_band": band, "band": "b.png"}, {"name": "other"}])
        np.testing.assert_allclose(out["albedo"][:, 0], [0.15, 0.5, 0.5])
        np.testing.assert_allclose(out["orm"][:, 1], [0.7, 0.6, 0.6])
        np.testing.assert_allclose(out["orm"][:, 0], [0.6, 0.6, 0.6], err_msg="the occlusion is left alone")
        self.assertEqual(values["albedo"][0, 0], 0.5, "the input is left alone")
        tiled = fm.with_edge_band(values, np.array([0, 0, 1]), [{"name": "hull", "edge_band": band, "band": "b.png", "world_detail": {"mean": 0.8}},
                                                                {"name": "other"}])
        np.testing.assert_allclose(tiled["albedo"][:, 0], [0.12, 0.4, 0.5], err_msg="darkened by the tile's mean, as the near hull at range")
        far = fm._far_surface({"name": "hull", "albedo": "a", "normal": "n", "orm": "o", "emissive": "e", "edge_band": band, "band": "b.png"}, "far")
        self.assertNotIn("edge_band", far, "the far mesh draws plain")
        self.assertNotIn("band", far)

    def test_manifest_entry_and_files(self) -> None:
        manifest_io.validate_mesh_section({**{k: v for k, v in self.lod.items() if k not in ("from_m", "margin_m")}, "lods": []})
        section = {**{k: v for k, v in self.lod.items() if k not in ("from_m", "margin_m")}, "lods": [self.lod]}
        with self.assertRaisesRegex(ValueError, "no lighter than the mesh"):
            manifest_io.validate_mesh_section(section)
        self.assertEqual(self.lod["from_m"], fm.far_from_m(LENGTH))
        self.assertAlmostEqual(self.lod["margin_m"], fm.FAR_MARGIN_SHARE * self.lod["from_m"], places=1)
        surface = self.lod["surfaces"][0]
        self.assertNotIn("world_detail", surface, "no detail tile on the far mesh")
        self.assertEqual(surface["emissive_strength"], 4.0, "the glow's strength is the hull's")
        for key in ("albedo", "orm", "emissive", "normal"):
            self.assertTrue((self.dir / surface[key]).is_file(), key)
            self.assertTrue((self.dir / (surface[key] + ".import")).is_file(), key)
        self.assertTrue(all(Path(f).is_file() for f in self.files))
        self.assertLessEqual(self.lod["atlas_px"], fm.ATLAS_PX)

    def test_same_input_same_far_mesh(self) -> None:
        with tempfile.TemporaryDirectory() as other:
            folder = Path(other)
            entry = _write_piece(folder)
            lod, _ = fm.build_far(folder, entry, 400, fm.far_from_m(LENGTH), LENGTH, cells=96)
            self.assertEqual(lod, self.lod)
            self.assertEqual((folder / lod["file"]).read_bytes(), (self.dir / self.lod["file"]).read_bytes())

    def test_held_tips_stay_and_the_standard_far_mesh_may_wear_them(self) -> None:
        # A thin blade standing up from a body, thinned to far fewer triangles than it wants.
        m = Material("hull", (0.5, 0.5, 0.5))
        parts = [box((40.0, 30.0, LENGTH), m), box((3.0, 90.0, 20.0), m, (0.0, 60.0, 0.0))]
        corners = Mesh.concatenate(parts)
        corners = corners.vertices[corners.faces]
        uv, owner = np.zeros((len(corners), 3, 2)), np.zeros(len(corners), dtype=np.int64)
        cell = 2.0
        samples = fm.sample(corners, uv, owner, cell / fm.SAMPLES_PER_CELL)
        v, f, _grid, _open, _seen = fm.skin(corners, samples, cell)
        tips = fm.outermost(v)
        self.assertGreater(len(tips), 8)
        self.assertIn(v[:, 1].max(), v[tips, 1])
        held = fm.held_points(v)
        self.assertTrue(set(tips) < set(held), "points round the tips are held too")
        self.assertLess(len(held), len(v) / 10)
        held_v, held_f = decimate(v, f, 60, held)
        self.assertLess(len(held_f), len(f) / 10)
        for tip in v[tips]:
            self.assertLess(float(np.linalg.norm(held_v - tip, axis=1).min()), 1e-9)
        self.assertEqual(edge_faults(held_f), edge_faults(f))
        plain_v, _plain_f = decimate(v, f, 60)
        self.assertGreater(max(float(np.linalg.norm(plain_v - t, axis=1).min()) for t in v[tips]), 0.0)

    def test_paint_by_area_lets_a_large_face_outweigh_many_small_ones(self) -> None:
        # Nine tiny bright faces and one large dark one in the same bucket.
        corners = [[[0.0, 0.0, 0.0], [4.0, 0.0, 0.0], [0.0, 4.0, 0.0]]]
        corners += [[[1.0, 1.0, 0.0], [1.1, 1.0, 0.0], [1.0, 1.1, 0.0]]] * 9
        owner = np.array([0] + [1] * 9)
        means = {}
        for by_area in (False, True):
            samples = fm.sample(np.array(corners), np.zeros((10, 3, 2)), owner, 8.0, by_area)
            bright = (samples.surface == 1).astype(float)[:, None] * np.ones(3)
            baked = fm.bake(np.array([[1.0, 1.0, 0.0]]), np.array([[0.0, 0.0, 1.0]]), samples,
                            {"albedo": bright, "orm": bright, "emissive": bright}, 10.0, np.zeros(3))
            means[by_area] = float(baked["albedo"][0, 0])
        self.assertGreater(means[False], 0.5)
        self.assertLess(means[True], 0.02)

    def test_a_place_with_nothing_near_it_shows_no_drive(self) -> None:
        """It takes the piece's mean paint, but none of the drive's light: a face with some goes on the drive's surface."""
        corners = np.array([[[0.0, 0.0, 0.0], [4.0, 0.0, 0.0], [0.0, 4.0, 0.0]]])
        samples = fm.sample(corners, np.zeros((1, 3, 2)), np.ones(1, dtype=np.int64), 1.0)
        bright = np.ones((len(samples.position), 3))
        maps = {"albedo": bright, "orm": bright, "emissive": bright, fm.DRIVE_SURFACE: bright}
        near, far = (fm.bake(np.array([[x, 1.0, 0.0]]), np.array([[0.0, 0.0, 1.0]]), samples, maps, 2.0, np.zeros(3)) for x in (1.0, 900.0))
        self.assertGreater(float(near[fm.DRIVE_SURFACE].min()), 0.5)
        self.assertEqual(float(far[fm.DRIVE_SURFACE].max()), 0.0)
        self.assertGreater(float(far["albedo"].min()), 0.5)

    def test_the_grid_scales_with_the_hull_down_to_half(self) -> None:
        """A hull of 240 m and more keeps the full grid; a smaller one's has fewer cells along its length, never under half (a fine grid
        on a small hull holds details no far triangle budget follows)."""
        self.assertEqual(fm.grid_cells(1714.0), fm.GRID_CELLS)
        self.assertEqual(fm.grid_cells(258.5), fm.GRID_CELLS)
        self.assertEqual(fm.grid_cells(121.6), 195)
        self.assertEqual(fm.grid_cells(60.0), fm.MIN_GRID_CELLS)
        self.assertEqual(fm.grid_cells(8.0), fm.MIN_GRID_CELLS)
        lengths = [8.0, 60.0, 100.0, 121.6, 158.5, 200.0, 240.0, 500.0]
        cells = [fm.grid_cells(length) for length in lengths]
        self.assertEqual(cells, sorted(cells), "a longer hull never gets a coarser grid")
        self.assertTrue(all(fm.MIN_GRID_CELLS <= c <= fm.GRID_CELLS for c in cells))

    def test_a_civilian_hull_has_its_far_mesh_unless_the_option_is_off(self) -> None:
        with tempfile.TemporaryDirectory() as other:
            folder = Path(other)
            manifest = {"mesh": _write_piece(folder), "dimensions_m": {"length": LENGTH}}
            self.assertEqual(cv.add_far_mesh(BuildContext(folder, seed=1, options={"far_mesh": False}), manifest, "small_craft"), [])
            self.assertNotIn("lods", manifest["mesh"])
            self.assertEqual([p.name for p in folder.iterdir() if "far" in p.name], [])

    def test_piece_shares(self) -> None:
        shares = fm.piece_shares({"hull": {"mesh": {"triangles": 9000}}, "drum": {"mesh": {"triangles": 1000}}}, 3000)
        self.assertEqual(shares, {"hull": 2700, "drum": 300})
        self.assertEqual(fm.piece_shares({"hull": {"mesh": {"triangles": 9900}}, "ring": {"mesh": {"triangles": 10}}}, 3000)["ring"],
                         fm.MIN_PIECE_TRIANGLES)

    def _levels(self, folder: Path, **asked: object) -> tuple[dict, list[Path]]:
        entry = _write_piece(folder)
        entry["triangles"] = 5000  # as a real piece, heavier than its levels
        manifest = {"dimensions_m": {"length": LENGTH}, "pieces": {"hull": {"mesh": entry}}}
        return manifest["pieces"]["hull"]["mesh"], fm.add_far_meshes(folder, manifest, "fighter", cells=96, triangles=400, **asked)

    def test_two_levels(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            mesh, files = self._levels(folder, levels=(FarLevel(4.0, 1200, 128, "mid"), FarLevel()))
            near, far = mesh["lods"]
            self.assertEqual((near["file"], far["file"]), ("toy_mid.glb", "toy_far.glb"), "nearest first")
            self.assertEqual((near["from_m"], far["from_m"]), (fm.far_from_m(LENGTH, 4.0), fm.far_from_m(LENGTH)))
            self.assertGreater(near["triangles"], far["triangles"])
            self.assertEqual(far_levels.problems(mesh["lods"]), [])
            self.assertTrue(all(path.is_file() for path in files))
            self.assertEqual((folder / far["file"]).read_bytes(), (self.dir / self.lod["file"]).read_bytes(), "the far mesh is cut from the whole piece")
            self.assertEqual(far, self.lod)

    def test_a_level_keeps_faces_whole_and_takes_the_marks(self) -> None:
        """The box round the fin's side puts its two triangles over the skin, in the authored frame; the far mesh stays as it was."""
        mark = {"normal": [1.0, 0.0, 0.0], "up": [0.0, 1.0, 0.0], "position": [20.0, 0.0, 0.0], "height_m": 8.0, "colour": [1.0, 1.0, 1.0],
                "placard": {"colour": [1.0, 1.0, 1.0]}}
        with tempfile.TemporaryDirectory() as a, tempfile.TemporaryDirectory() as b:
            for folder in (a, b):
                (Path(folder) / "hardpoints.json").write_text(json.dumps({"marks": [mark], "mark_atlas": {"widths": [0.6]}}), encoding="utf-8")
            plain = self._levels(Path(a), levels=(FarLevel(4.0, 1200, 128, "mid"), FarLevel()))[0]["lods"]
            fin_side = ((0.7, 14.0, -21.0), (0.8, 46.0, 41.0))
            asked = self._levels(Path(b), levels=(FarLevel(4.0, 1200, 128, "mid", kept=(fin_side,), marks=True), FarLevel()))[0]["lods"]
            self.assertEqual(asked[0]["triangles"], plain[0]["triangles"] + 2)
            self.assertEqual(asked[1], plain[1])
            corners = np.asarray(read_glb(Path(b) / "toy_mid.glb").primitives[0].positions, dtype=float).reshape(-1, 3)
            proud = 0.5 * LENGTH / 128
            self.assertEqual(int(np.isclose(corners[:, 0], 0.75 + proud, atol=1e-3).sum()), 6, "off the skin by half a cell")
            bright = [int((read_png(Path(folder) / "toy_mid_albedo.png")[..., :3].min(axis=2) > 200).sum()) for folder in (a, b)]
            self.assertEqual(bright[0], 0)
            self.assertGreater(bright[1], 20, "the board's paint")
            with self.assertRaisesRegex(ValueError, "no face"):
                self._levels(Path(a), levels=(FarLevel(kept=(((90.0, 0.0, 0.0), (91.0, 1.0, 1.0)),)),))

    def test_the_standard_level_is_byte_identical(self) -> None:
        with tempfile.TemporaryDirectory() as a, tempfile.TemporaryDirectory() as b:
            plain, files = self._levels(Path(a))
            asked, same = self._levels(Path(b), levels=(FarLevel(fm.FAR_FROM_LENGTHS, 400, 96, fm.FAR_SUFFIX),))
            self.assertEqual(plain["lods"], [self.lod])
            self.assertEqual(asked["lods"], plain["lods"])
            self.assertEqual([p.name for p in files], [p.name for p in same])
            self.assertEqual([p.read_bytes() for p in files], [p.read_bytes() for p in same])

    def test_levels_out_of_order_or_overlapping_are_refused(self) -> None:
        def level(from_m: float, triangles: int) -> dict:
            return {"file": "x.glb", "from_m": from_m, "margin_m": 0.1 * from_m, "triangles": triangles}

        def refused(*lods: dict) -> str:
            section = {**self.lod, "triangles": 90_000, "lods": list(lods)}
            with self.assertRaises(ValueError) as raised:
                manifest_io.validate_mesh_section(section)
            return str(raised.exception)

        manifest_io.validate_mesh_section({**self.lod, "triangles": 90_000, "lods": [level(7000.0, 24_000), level(13_500.0, 3700)]})
        self.assertIn("farther out", refused(level(13_500.0, 24_000), level(7000.0, 3700)))
        self.assertIn("is whole", refused(level(7000.0, 24_000), level(8000.0, 3700)))
        self.assertIn("no lighter than lods[0]", refused(level(7000.0, 3700), level(13_500.0, 3700)))

    def test_one_mesh_hull_and_other_file_names(self) -> None:
        """A hull drawn as one mesh (the strike carrier) lists its far mesh in its own ``mesh``; a suffix keeps the far mesh's files
        apart from names the piece already uses (Babylon 5's farthest section tier is called ``far``)."""
        with tempfile.TemporaryDirectory() as other:
            folder = Path(other)
            manifest = {"mesh": _write_piece(folder), "dimensions_m": {"length": LENGTH}}
            files = fm.add_far_mesh(folder, manifest, "small_craft", cells=96)
            lod = manifest["mesh"]["lods"][0]
            self.assertEqual(lod["file"], "toy_far.glb")
            self.assertEqual(lod["from_m"], fm.far_from_m(LENGTH))
            self.assertLessEqual(lod["triangles"], 2 * fm.far_triangles("small_craft"))
            self.assertTrue(all(Path(f).is_file() for f in files))
            lod, files = fm.build_far(folder, _write_piece(folder), 400, fm.far_from_m(LENGTH), LENGTH, cells=96, suffix="distant")
            self.assertEqual(lod["file"], "toy_distant.glb")
            self.assertEqual({Path(f).name for f in files if not str(f).endswith(".import")},
                             {"toy_distant.glb", *(f"toy_distant_{key}.png" for key in ("albedo", "normal", "orm", "emissive"))})

    def test_many_charts_get_a_larger_atlas(self) -> None:
        """A small hull's skin of many charts that the smallest atlas cannot hold with their gutters gets a larger one."""
        m = Material("hull", (0.5, 0.5, 0.5))
        bits = Mesh.concatenate([box((1.0, 1.0, 1.0), m, (3.0 * (i % 20), 3.0 * (i // 20), 0.0)) for i in range(400)])
        charts = charts_of(bits, fm.CHART_ANGLE_DEG)
        area = float(len(charts))
        with self.assertRaises(ValueError):
            pack(charts, math.sqrt(area / (fm.ATLAS_FILL * fm.MIN_ATLAS_PX ** 2)), fm.MIN_ATLAS_PX, fm.GUTTER_PX)
        packed = fm._packed(charts, area, fm.MIN_ATLAS_PX, fm.ATLAS_PX)
        self.assertGreater(packed.atlas_px, fm.MIN_ATLAS_PX)
        self.assertLessEqual(packed.atlas_px, fm.ATLAS_PX)

    def test_closing_fills_narrow_gaps(self) -> None:
        solid = np.zeros((9, 9, 9), dtype=bool)
        solid[2:7, 2:7, 2:4] = True
        solid[2:7, 2:7, 5:7] = True  # a one-cell slot between two slabs
        self.assertTrue(fm.closed(solid, 1)[4, 4, 4])
        self.assertFalse(fm.closed(solid, 1)[0, 0, 0])


class DriveSurfaceTests(unittest.TestCase):
    """The light of a drive with no plume stays apart on the far mesh, so the game dims it there too."""

    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name)
        entry = _write_piece(cls.dir)
        cls.plain, _ = fm.build_far(cls.dir, entry, 400, fm.far_from_m(LENGTH), LENGTH, cells=96)
        cls.maps = {p.name: p.read_bytes() for p in cls.dir.glob("toy_far_*.png")}
        cls.plain_glb = read_glb(cls.dir / cls.plain["file"])
        # The same hull with the glowing faces on a surface of their own.
        whole = read_glb(cls.dir / "toy.glb").primitives[0]
        faces = np.asarray(whole.indices).reshape(-1, 3)
        lit = np.isclose(np.asarray(whole.uv)[faces].mean(axis=1), LAMP_UV).all(axis=1)
        write_glb(cls.dir / "toy.glb", [GlbPrimitive(np.asarray(whole.positions), np.asarray(whole.normals), np.asarray(whole.uv), faces[mine].reshape(-1), name)
                                        for name, mine in (("hull", ~lit), ("drive", lit))], "toy")
        entry["surfaces"].append({**entry["surfaces"][0], "name": "drive"})
        cls.lod, _ = fm.build_far(cls.dir, entry, 400, fm.far_from_m(LENGTH), LENGTH, cells=96)

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def test_the_lit_faces_go_on_the_drives_surface_and_no_light_stays_on_the_hull(self) -> None:
        self.assertEqual([s["name"] for s in self.lod["surfaces"]], ["hull", "drive"])
        self.assertEqual(self.lod["surfaces"][0]["emissive"], self.lod["surfaces"][1]["emissive"], "one set of maps")
        glow = read_png(self.dir / "toy_far_emissive.png").max(axis=2)
        light = {}
        for p in read_glb(self.dir / self.lod["file"]).primitives:
            uv = np.asarray(p.uv, float)[np.asarray(p.indices).reshape(-1, 3)].mean(axis=1)
            at = np.clip((uv * glow.shape[::-1]).astype(int), 0, np.array(glow.shape[::-1]) - 1)
            light[p.material] = glow[at[:, 1], at[:, 0]]
        self.assertEqual(int(light["hull"].max()), 0, "a coasting ship's far mesh is dim everywhere")
        self.assertGreater(int(light["drive"].max()), 100)
        self.assertLess(len(light["drive"]), len(light["hull"]), "and only the faces round it are on it")

    def test_the_skin_and_its_paint_are_as_without_it(self) -> None:
        self.assertEqual(self.lod["triangles"], self.plain["triangles"])
        self.assertEqual(self.lod["outline_iou"], self.plain["outline_iou"])
        self.assertEqual([p.material for p in self.plain_glb.primitives], ["hull"], "a hull without one keeps its one surface")
        for name, was in self.maps.items():
            self.assertEqual((self.dir / name).read_bytes(), was, name)
        points, faces = ff.far_shape(self.dir, self.lod)
        self.assertEqual(len(faces), self.lod["triangles"], "the checks see both surfaces")
        self.assertEqual(len(points), 3 * len(faces))


def _one_sided_band(steps: int = 96) -> np.ndarray:
    """The corners of a barrel's outside alone, open at both ends and facing out: a habitat band's skin, with nothing behind it."""
    a, z = np.linspace(0.0, 2.0 * np.pi, steps + 1), np.linspace(-60.0, 60.0, 13)
    r = 100.0 - 0.004 * z ** 2
    at = np.stack([r * np.cos(a)[:, None], r * np.sin(a)[:, None], np.broadcast_to(z, (steps + 1, len(z)))], axis=-1)
    p, q, s, t = at[:-1, :-1], at[1:, :-1], at[1:, 1:], at[:-1, 1:]
    return np.concatenate([np.stack([p, q, s], axis=2).reshape(-1, 3, 3), np.stack([p, s, t], axis=2).reshape(-1, 3, 3)])


class BareSkinTests(unittest.TestCase):
    """A skin drawn on one side only gets a back before its far mesh is cut, or the build stops."""

    def test_tunnels_counts_the_handles_of_a_closed_skin(self) -> None:
        corner = np.vstack([np.zeros(3), np.eye(3)])
        solid = np.array([[0, 2, 1], [0, 1, 3], [0, 3, 2], [1, 2, 3]])
        self.assertEqual(fm.tunnels(corner, solid), 0)
        self.assertEqual(fm.tunnels(np.vstack([corner, corner + 5.0]), np.vstack([solid, solid + 4])), 0, "two solids")
        k = np.arange(9)
        right, up = k // 3 * 3 + (k + 1) % 3, (k + 3) % 9  # a 3 by 3 sheet joined to itself both ways
        ring = np.concatenate([np.column_stack([k, right, up]), np.column_stack([right, (right + 3) % 9, up])])
        self.assertEqual(fm.tunnels(np.zeros((9, 3)), ring), 1)

    def test_a_bare_band_needs_a_back(self) -> None:
        corners = _one_sided_band()
        cell = 2.0
        bare = fm.sample(corners, np.zeros((len(corners), 3, 2)), np.zeros(len(corners), dtype=np.int64), cell / fm.SAMPLES_PER_CELL)
        sieve = fm.skin(corners, bare, cell)
        self.assertGreater(fm.tunnels(*sieve[:2]), 20, "cut as it is, it is full of holes")
        ring = fm.skin(corners, far_backing.with_backs(corners, bare, cell), cell)
        self.assertEqual(fm.tunnels(*ring[:2]), 1, "with a back to it, a ring has its one hole")
        self.assertEqual(edge_faults(ring[1]), edge_faults(np.zeros((0, 3), dtype=np.int64)), "and it is closed")
        self.assertLess(abs(np.linalg.norm(ring[0][:, :2], axis=1).max() - 100.0), cell, "its outside stays where it was")

    def test_an_open_lattice_thins_by_its_own_shells(self) -> None:
        """Rails and crossed bars thinner than a cell: thinned as they are they keep their outline, which a skin round them fattens."""
        m = Material("hull", (0.5, 0.5, 0.5))
        bars = [box((1.0, 1.0, 200.0), m, (x, y, 0.0)) for x in (-10.0, 10.0) for y in (-10.0, 10.0)] + [box((20.0, 1.0, 1.0), m, (0.0, y, z)) for y in (-10.0, 10.0) for z in range(-95, 100, 10)]
        mesh = Mesh.concatenate([*bars, box((0.5, 0.5, 0.5), m, (0.0, 0.0, 0.0))])
        corners, cell = mesh.vertices[mesh.faces], 1.6
        samples = fm.sample(corners, np.zeros((len(corners), 3, 2)), np.zeros(len(corners), dtype=np.int64), 0.5 * cell)
        full, iou = (mesh.vertices, mesh.faces), {}
        for how in (fm.own_shells, fm.skin):
            vertices, faces, *_ = how(corners, samples, cell)
            iou[how.__name__] = min(fm.outline_iou(full, (vertices, faces), 200).values())
            if how is fm.own_shells:
                self.assertEqual(len(faces), 12 * len(bars), "every bar, and not the crumb between them")
        self.assertGreater(iou["own_shells"], 0.99)
        self.assertLess(iou["skin"], fm.OUTLINE_MIN)

    def test_a_sieve_is_refused_and_told_what_it_needs(self) -> None:
        with tempfile.TemporaryDirectory() as tmp, mock.patch.object(fm, "tunnels", return_value=fm.MAX_TUNNELS + 1):
            folder = Path(tmp)
            with self.assertRaisesRegex(ValueError, "far_backing.with_backs"):
                fm.build_far(folder, _write_piece(folder), 400, fm.far_from_m(LENGTH), LENGTH, cells=96)

    def test_a_far_mesh_heavier_than_its_piece_is_dropped_with_its_files(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            light, heavy = ({"file": f"{n}_far.glb", "triangles": count, "surfaces": [{key: f"{n}_far_{key}.png" for key in fm.MAP_KEYS}]}
                            for n, count in (("a", 90), ("b", 100)))
            files = [folder / name for lod in (light, heavy) for name in (lod["file"], *lod["surfaces"][0].values())]
            for path in files:
                path.write_bytes(b"x")
            manifest = {"pieces": {"a": {"mesh": {"triangles": 100, "lods": [light]}}, "b": {"mesh": {"triangles": 100, "lods": [heavy]}}}}
            left = fm.without_heavier(folder, manifest, files)
            self.assertEqual(left, files[:len(files) // 2])
            self.assertEqual(sorted(folder.iterdir()), sorted(left), "the heavy one's files are gone")
            self.assertEqual(manifest["pieces"]["b"]["mesh"]["lods"], [])
            self.assertEqual(manifest["pieces"]["a"]["mesh"]["lods"], [light])


class CapitalBuildTests(unittest.TestCase):
    """Every capital build writes a far mesh for each piece (``core/capital.build``)."""

    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name)
        cls.out = ctc.build(BuildContext(cls.dir, seed=42, options={"atlas_px": 512, "detail_px": 128, "spacing": 2.0}))

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def test_every_piece_has_a_far_level(self) -> None:
        manifest = json.loads((self.dir / "manifest.json").read_text())
        manifest_io.validate_manifest(manifest)
        shares = fm.piece_shares(manifest["pieces"], fm.far_triangles(ctc.SHIP_CLASS))
        for name, piece in manifest["pieces"].items():
            lods = piece["mesh"]["lods"]
            if name == "rotor":  # a plain ring of 176 triangles: its far mesh came out heavier, so it has none
                self.assertEqual(lods, [], name)
                self.assertEqual(list(self.dir.glob("*rotor_far*")), [], "nor files of one")
                self.assertEqual([p for p in self.out.files if "rotor_far" in Path(p).name], [])
                continue
            self.assertEqual(len(lods), 1, name)
            self.assertLessEqual(lods[0]["triangles"], 2 * shares[name], name)
            self.assertTrue((self.dir / lods[0]["file"]).is_file(), name)
            self.assertIn(Path(self.dir / lods[0]["file"]), [Path(p) for p in self.out.files], name)
        self.assertEqual(manifest["mesh"]["lods"], manifest["pieces"]["hull"]["mesh"]["lods"], "the top-level mesh is the hull's")
        assert_far_mesh_holds(self, self.dir, manifest["pieces"]["hull"]["mesh"], manifest["dimensions_m"]["length"])

    def test_option_leaves_it_out(self) -> None:
        with tempfile.TemporaryDirectory() as other:
            out = ctc.build(BuildContext(Path(other), seed=42, options={"atlas_px": 256, "detail_px": 64, "spacing": 4.0,
                                                                          "far_mesh": False}))
            self.assertEqual(out.manifest["pieces"]["hull"]["mesh"]["lods"], [])


if __name__ == "__main__":
    unittest.main()
