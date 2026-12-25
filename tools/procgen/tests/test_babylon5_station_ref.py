"""The Babylon 5 station built from a reference model: the FBX reader, the choice of what stays whole and the atlas on small made-up
inputs, the way the asset is left out where its model is missing, and, on a machine that has the model, a quick build (the real
geometry with small maps, no collision shapes and nothing for far away) and, where the asset is generated, its far meshes and map
sizes. ``test_station_ref_points`` covers its collision shapes and hardpoints."""

from __future__ import annotations

import contextlib
import importlib.util
import io
import json
import struct
import tempfile
import unittest
import zlib
from pathlib import Path
from unittest import mock

import numpy as np

from tools.procgen import assets
from tools.procgen.__main__ import main
from tools.procgen.assets import babylon5_station_ref as station
from tools.procgen.core import collision as col
from tools.procgen.core import fbx
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.context import DEFAULT_OUT_ROOT
from tools.procgen.core.glb import read_glb
from tools.procgen.core.image import read_png
from tools.procgen.core.sections import cuts_from_planes
from tools.procgen.parts import station_ref as ref
from tools.procgen.parts import station_ref_maps as ref_maps
from tools.procgen.parts import station_tiers as names_8k
from tools.procgen.tests.build_cache import shared_build

HAS_PIL = importlib.util.find_spec("PIL") is not None
WHY_NOT = station.missing()
SHRINK = 16  # the quick build's maps are this many times smaller
# The wireframe's meshes' triangles together: the thinning stops short of a capital's 6 000 on this hull, whose skin is full of
# small holes.
WIRE_TRIANGLES_MAX = 8000


# --- a tiny FBX file -------------------------------------------------------------------------------------------------------
def _prop(value: object) -> bytes:
    if isinstance(value, np.ndarray):
        kind = {"f8": b"d", "i4": b"i"}[value.dtype.str[1:]]
        raw = zlib.compress(value.tobytes())
        return kind + struct.pack("<III", value.size, 1, len(raw)) + raw
    if isinstance(value, str):
        raw = value.encode("latin1")
        return b"S" + struct.pack("<I", len(raw)) + raw
    if isinstance(value, float):
        return b"D" + struct.pack("<d", value)
    return b"L" + struct.pack("<q", value)


def _node(at: int, name: str, props: tuple = (), nodes: tuple = ()) -> bytes:
    """A node's bytes when it starts at ``at`` in the file (its header says where it ends)."""
    values = b"".join(_prop(p) for p in props)
    head = 13 + len(name)
    body = values
    for child in nodes:
        body += _node(at + head + len(body), *child)
    if nodes:
        body += b"\0" * 13
    return struct.pack("<IIIB", at + head + len(body), len(props), len(values), len(name)) + name.encode() + body


def _file(nodes: tuple) -> bytes:
    out = fbx.MAGIC + b"\x1a\x00" + struct.pack("<I", 7400)
    for node in nodes:
        out += _node(len(out), *node)
    return out + b"\0" * 13


def _layer(name: str, data: str, values: np.ndarray, index: tuple = ()) -> tuple:
    return (name, (0,), (("MappingInformationType", ("ByPolygonVertex",)), (data, (values,)), *index))


def _toy_fbx() -> bytes:
    """One object of a square and a triangle in two materials, turned a quarter about x, scaled by 2 and moved."""
    points = np.array([[0, 0, 0], [1, 0, 0], [1, 1, 0], [0, 1, 0], [2, 0, 0]], dtype="<f8")
    corners = np.array([0, 1, 2, -4, 1, 4, -3], dtype="<i4")
    uv = np.array([[0, 0], [1, 0], [1, 1], [0, 1]], dtype="<f8")
    geometry = ("Geometry", (10, "toy\0\x01Geometry", "Mesh"), (
        ("Vertices", (points.reshape(-1),)),
        ("PolygonVertexIndex", (corners,)),
        _layer("LayerElementNormal", "Normals", np.tile([0.0, 0.0, 1.0], 7)),
        _layer("LayerElementUV", "UV", uv.reshape(-1), (("UVIndex", (np.array([0, 1, 2, 3, 0, 1, 2], dtype="<i4"),)),)),
        ("LayerElementMaterial", (0,), (("Materials", (np.array([0, 1], dtype="<i4"),)),)),
    ))
    placed = tuple(("P", (f"Lcl {what}", "", "", "A", *v)) for what, v in
                   (("Translation", (10.0, 0.0, 0.0)), ("Rotation", (90.0, 0.0, 0.0)), ("Scaling", (2.0, 2.0, 2.0))))
    objects = (geometry, ("Model", (20, "Toy\0\x01Model", "Mesh"), (("Properties70", (), placed),)),
               ("Material", (30, "paint\0\x01Material", "")), ("Material", (31, "lamp\0\x01Material", "")))
    links = tuple(("C", ("OO", a, b)) for a, b in ((20, 0), (10, 20), (30, 20), (31, 20)))
    return _file((("Objects", (), objects), ("Connections", (), links)))


class FbxTests(unittest.TestCase):
    def test_a_mesh_is_read_placed_and_split_into_triangles(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "toy.fbx"
            path.write_bytes(_toy_fbx())
            meshes = fbx.read_meshes(path)
        self.assertEqual(list(meshes), ["Toy"])
        toy = meshes["Toy"]
        self.assertEqual(toy.materials, ("paint", "lamp"))
        self.assertEqual(sorted(toy.material.tolist()), [0, 0, 1], "a square and a triangle")
        self.assertEqual(sorted(toy.vertex[toy.material == 1][0].tolist()), [1, 2, 4])
        # Scaled by 2, y turned onto z, then moved along x.
        np.testing.assert_allclose(toy.positions.reshape(-1, 3).min(axis=0), [10.0, 0.0, 0.0], atol=1e-9)
        np.testing.assert_allclose(toy.positions.reshape(-1, 3).max(axis=0), [14.0, 0.0, 2.0], atol=1e-9)
        np.testing.assert_allclose(toy.normals, np.broadcast_to([0.0, -1.0, 0.0], (3, 3, 3)), atol=1e-9)
        p = toy.positions
        faces = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
        self.assertTrue((np.einsum("ij,ij->i", faces, toy.normals[:, 0]) > 0.0).all(), "wound as their normals face")
        corner = {tuple(np.round(x, 6)): tuple(uv) for x, uv in zip(p.reshape(-1, 3), toy.uvs.reshape(-1, 2)) if x[0] < 12.0}
        self.assertEqual(corner[(10.0, 0.0, 2.0)], (0.0, 1.0), "each corner keeps its own UV")

    def test_a_file_of_another_kind_is_refused(self) -> None:
        with self.assertRaises(ValueError):
            fbx.parse(b"; FBX 7.4.0 project file")

    def test_a_concave_polygon_is_cut_inside_its_outline(self) -> None:
        arrow = np.array([[0, 0, 0], [4, -2, 0], [1, 0, 0], [4, 2, 0]], dtype=float)  # a fan from its first corner is right
        notch = np.roll(arrow, 1, axis=0)  # and from its second is not
        ell = np.array([[0, 0, 0], [3, 0, 0], [3, 1, 0], [1, 1, 0], [1, 3, 0], [0, 3, 0]], dtype=float)
        for name, points, area in (("arrow", arrow, 2.0), ("notch", notch, 2.0), ("ell", np.roll(ell, 2, axis=0), 5.0)):
            corners, owner = fbx.triangulate(points, np.array([len(points) - 1]))
            p = points[corners]
            signed = 0.5 * np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])[:, 2]
            self.assertEqual((len(corners), owner.tolist()), (len(points) - 2, [0] * (len(points) - 2)), name)
            self.assertTrue((signed > 0.0).all(), f"{name}: every triangle wound as the polygon")
            self.assertAlmostEqual(float(signed.sum()), area, msg=f"{name}: no triangle outside the outline")


class PlacementTests(unittest.TestCase):
    """Numbers and choices that need no model."""

    def test_everything_follows_the_wide_cylinders_five_miles(self) -> None:
        ends = ref.to_station(np.array([[ref.WIDE_FORE_X, ref.AXIS_Y, ref.AXIS_Z], [ref.WIDE_AFT_X, ref.AXIS_Y, ref.AXIS_Z]]))
        self.assertAlmostEqual(float(ends[1, 2] - ends[0, 2]), 5.0 * 1609.344, places=6)
        self.assertAlmostEqual(station.LENGTH_M, 20_547.0, delta=20.0)
        rim = ref.WIDE_R * ref.M_PER_UNIT
        self.assertAlmostEqual(ref.DRUM_SPIN_RAD_S**2 * rim, 9.80665, places=9, msg="1 g on its skin")
        self.assertAlmostEqual(ref.DRUM_SPIN_RAD_S, 0.0914, places=4)

    def test_the_models_bow_points_to_the_stations_minus_z_and_its_hand_is_kept(self) -> None:
        bow, up, right = ref.turned(np.array([[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]]))
        np.testing.assert_allclose([bow, up, right], [[0, 0, -1], [0, 1, 0], [1, 0, 0]])
        np.testing.assert_allclose(np.cross(right, up), -bow)

    def test_the_sections_and_tiers_are_the_8_km_stations(self) -> None:
        for piece, names, tiers in (("drum", names_8k.DRUM_SECTIONS, names_8k.DRUM_TIERS),
                                    ("frame", names_8k.FRAME_SECTIONS, names_8k.FRAME_TIERS)):
            cuts = station.section_cuts(piece)
            self.assertEqual([c.name for c in cuts], list(names))
            table = station.PIECES[piece][2]
            self.assertEqual(list(table), list(names[:-1]), "a plane after every section but the last")
            self.assertEqual([s for t in station.PIECES[piece][4] for s in t.sections], list(names))
            self.assertIs(station.PIECES[piece][4], tiers)

    def test_short_parts_and_slivers_stay_whole_and_long_shells_are_cut(self) -> None:
        cuts = cuts_from_planes(("a", "b", "c"), (1000.0, 3000.0))
        parts = {
            "inside": ((1200.0, 1400.0), 1),
            "short, over a plane, mostly ahead of it": ((600.0, 1100.0), 0),
            "short, over a plane, mostly behind it": ((900.0, 1500.0), 1),
            "long, a sliver over each plane": ((1000.0 - ref.SLIVER_M, 3000.0 + ref.SLIVER_M), 1),
            "long, well over a plane": ((1500.0, 3500.0), ref.CUT),
            "the length of the piece": ((0.0, 5000.0), ref.CUT),
            "long, in an open end": ((3000.0, 9000.0), 2),
        }
        lo, hi = np.array([span for span, _ in parts.values()]).T
        for name, want, got in zip(parts, [home for _, home in parts.values()], ref.part_homes(lo, hi, cuts), strict=True):
            self.assertEqual(got, want, name)

    def test_triangles_sharing_a_corner_are_one_part(self) -> None:
        t = np.array([[0, 0, 0], [1, 0, 0], [0, 1, 0]], dtype=float)
        chain = [t, t + [1.0, 0.0, 0.0], t + [5.0, 0.0, 0.0], t + [6.0, 0.0, 0.0], t + [9.0, 0.0, 0.0]]
        self.assertEqual(ref.part_of_face(np.array(chain)).tolist(), [0, 0, 1, 1, 2])

    def test_the_map_budget_per_set(self) -> None:
        # As imported, at full size; only the set in use is loaded. The far meshes' own maps come on top, as everywhere.
        total = 0.0
        for atlas in (station.DRUM_ATLAS, station.FRAME_ATLAS):
            w, h = atlas.size
            glow = (w // ref_maps.GLOW_SHRINK, h // ref_maps.GLOW_SHRINK)
            orm = (w // station.ORM_SHRINK, h // station.ORM_SHRINK)
            total += station.map_mb({"albedo": (w, h), "orm": orm, "normal": (ref_maps.FLAT_PX,) * 2, "emissive": glow})
        self.assertLessEqual(total, station.MAP_BUDGET_MB)

    def test_the_atlas_cells_and_swatches_lie_apart_inside_it(self) -> None:
        for atlas in (station.DRUM_ATLAS, station.FRAME_ATLAS):
            taken = np.zeros((atlas.size[1] // 16, atlas.size[0] // 16), dtype=int)
            cells = [(s.at, s.size) for s in atlas.sources.values()] + [(lamp.at, (ref_maps.SWATCH_PX,) * 2) for lamp in atlas.lamps.values()]
            for (x, y), (w, h) in cells:
                self.assertTrue(x + w <= atlas.size[0] and y + h <= atlas.size[1])
                taken[y // 16 : (y + h) // 16, x // 16 : (x + w) // 16] += 1
            self.assertEqual(int(taken.max()), 1)

    def test_the_hull_is_repainted_and_the_solar_panels_keep_their_colours(self) -> None:
        for atlas in (station.DRUM_ATLAS, station.FRAME_ATLAS):
            for name, source in atlas.sources.items():
                expected = None if name == "Solar_Panel_Material" else station.BAY_PAINT if name == "Cobra_Bays_Material" else station.HULL_PAINT
                self.assertEqual(source.paint, expected, name)
        self.assertLess(station.BAY_PAINT.gain, station.HULL_PAINT.gain, "the bays' floods already light them white")


class MapTests(unittest.TestCase):
    def test_a_repaint_brightens_the_grey_and_gives_the_blue_its_hue(self) -> None:
        import colorsys  # noqa: PLC0415

        from tools.procgen.core.color import srgb_to_linear  # noqa: PLC0415

        paint = ref_maps.Paint(gain=3.0, hue=246.0, sat=0.38, blue_share=0.8)
        image = np.array([[[68, 68, 70], [64, 64, 104], [255, 40, 24]]], dtype=np.uint8)
        grey, blue, red = (srgb_to_linear(c / 255.0) for c in ref_maps.repaint(image, paint)[0].astype(float))
        np.testing.assert_allclose(grey, srgb_to_linear(image[0, 0] / 255.0) * 3.0, rtol=0.03)
        np.testing.assert_allclose(red, np.minimum(srgb_to_linear(image[0, 2] / 255.0) * 3.0, 1.0), atol=0.01, err_msg="not blue: grey's gain")
        h, s, _ = colorsys.rgb_to_hsv(*(ref_maps.repaint(image, paint)[0, 1] / 255.0))
        self.assertAlmostEqual(h * 360.0, 246.0, delta=2.0)
        self.assertAlmostEqual(s, 0.38, delta=0.03)
        self.assertAlmostEqual(float(blue @ ref_maps.LUMA), 0.8 * 3.0 * ref_maps.GREY_Y, delta=0.01, msg="the map's median blue")
        self.assertLess(float(blue @ ref_maps.LUMA), float(grey @ ref_maps.LUMA), "darker than the grey, as in the references")
        np.testing.assert_allclose(blue / blue.sum(), ref_maps.blue_paint(paint) / ref_maps.blue_paint(paint).sum(), atol=0.01)

    def test_shinier_paint_is_smoother_and_more_metallic_and_glass_is_neither_rough_nor_metal(self) -> None:
        spec = np.array([[0, 64, 128, 255]], dtype=np.uint8)
        orm = ref_maps.orm_from_spec(spec)[0].astype(int)
        self.assertEqual(orm[:, 0].tolist(), [255] * 4, "no occlusion")
        self.assertTrue((np.diff(orm[:, 1]) <= 0).all() and (np.diff(orm[:, 2]) >= 0).all())
        self.assertEqual(orm[0].tolist(), [255, 204, 38])
        self.assertEqual(orm[3].tolist(), [255, 102, 128], "full from half way up")
        glass = ref_maps.orm_from_spec(spec, np.zeros_like(spec))[0]
        self.assertEqual(glass.tolist(), [[255, 51, 0]] * 4)
        np.testing.assert_array_equal(ref_maps.orm_from_spec(spec, np.full_like(spec, 255))[0], orm)

    def test_lacquer_lies_on_the_blue_plates_the_map_draws_bright_and_leaves_the_grey(self) -> None:
        gloss = station.HULL_PAINT.gloss
        assert gloss is not None
        self.assertIsNone(station.BAY_PAINT.gloss, "the bays' floods already light them white")
        spec = np.array([[40, 60, 90, 40, 90]], dtype=np.uint8)
        image = np.array([[[64, 64, 104]] * 3 + [[68, 68, 70]] * 2], dtype=np.uint8)
        plain = ref_maps.orm_from_spec(spec)
        out = ref_maps.lacquer(plain, spec, image, gloss)[0].astype(int)
        np.testing.assert_array_equal(out[3:], plain[0, 3:], err_msg="the grey")
        np.testing.assert_array_equal(out[:, 2], plain[0, :, 2], err_msg="the metal, and so the colour")
        self.assertEqual(out[0, :2].tolist(), [255, round(gloss.rough[0] * 255.0)], "a dull plate")
        self.assertEqual(out[2, :2].tolist(), [0, round(gloss.rough[1] * 255.0)], "a lacquered one")
        self.assertTrue(0 < out[1, 0] < 255)

    def test_the_gutters_take_their_charts_colour_and_the_charts_keep_theirs(self) -> None:
        image = np.zeros((37, 64, 3), dtype=np.uint8)
        mask = np.zeros((37, 64), dtype=bool)
        mask[4:20, 4:20], mask[4:20, 40:60] = True, True
        image[4:20, 4:20], image[4:20, 40:60] = (200, 10, 10), (10, 10, 200)
        out = ref_maps.fill_gutters(image, mask)
        np.testing.assert_array_equal(out[mask], image[mask])
        self.assertEqual(out[10, 2].tolist(), [200, 10, 10])
        self.assertEqual(out[10, 62].tolist(), [10, 10, 200])
        self.assertGreater(int(out[~mask].sum(axis=1).min()), 150, "no black left")
        self.assertEqual(int(ref_maps.fill_gutters(image, np.zeros_like(mask)).max()), 200, "nothing to fill from: as it was")

    def test_a_materials_uvs_land_in_its_cell_and_a_lamps_on_its_swatch(self) -> None:
        plan = ref_maps.AtlasPlan((1024, 512), {"paint": ref_maps.Source("", "", (512, 0), (512, 256))}, {"lamp": ref_maps.Lamp((0, 256), (9, 9, 9))})
        uvs = np.array([[[0, 0], [1, 0], [0, 1]], [[0.3, 0.3]] * 3], dtype=float)
        mesh = fbx.FbxMesh("toy", np.zeros((2, 3, 3)), np.zeros((2, 3, 3)), uvs, np.zeros((2, 3), dtype=int), np.array([0, 1]), ("paint", "lamp"))
        paint, lamp = ref_maps.atlas_uvs(plan, mesh) * plan.size
        np.testing.assert_allclose(paint, [[512, 256], [1024, 256], [512, 0]], err_msg="the model's v runs up, the atlas's down")
        self.assertTrue(((lamp > [0, 256]) & (lamp < [ref_maps.SWATCH_PX, 256 + ref_maps.SWATCH_PX])).all())
        self.assertGreater(float(np.ptp(lamp, axis=0).min()), 0.0, "not one point: the importer makes tangents from it")

    @unittest.skipUnless(HAS_PIL, "Pillow is not installed")
    def test_the_covered_pixels_are_the_triangles(self) -> None:
        mask = ref_maps.covered(np.array([[[0.25, 0.25], [0.75, 0.25], [0.25, 0.75]]]), (64, 64))
        self.assertTrue(mask[20, 20] and not mask[40, 40] and not mask[5, 5])
        self.assertAlmostEqual(float(mask.mean()), 0.125, delta=0.02)


class LeftOutTests(unittest.TestCase):
    """Where the model is missing or was never fetched."""

    def setUp(self) -> None:
        self.enterContext(mock.patch.object(station, "MODEL_FILE", station.MODEL_DIR / "not_here.fbx"))
        # Nothing is built here, so the NumPy guard (tested in test_numpy_check) stays out of the way on any NumPy.
        self.enterContext(mock.patch("tools.numpy_check.problems", return_value=[]))

    def _run(self, *argv: str) -> tuple[int, str, str]:
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = main(list(argv))
        return code, out.getvalue(), err.getvalue()

    def test_an_unfetched_lfs_pointer_counts_as_missing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            pointer = Path(tmp) / "Babylon5FBX.fbx"
            pointer.write_bytes(station.LFS_POINTER + b"v1\noid sha256:0\nsize 1\n")
            with mock.patch.object(station, "MODEL_FILE", pointer):
                self.assertIn("Git LFS pointer", station.missing())

    def test_list_leaves_it_out_and_says_why(self) -> None:
        code, out, err = self._run("list")
        self.assertEqual(code, 0)
        self.assertNotIn(station.ASSET_ID, out.split())
        self.assertIn("nav_buoy", out.split())
        self.assertIn(f"skipped {station.ASSET_ID}: its reference model is not on this machine", err)

    def test_build_all_goes_on_without_it(self) -> None:
        with mock.patch.dict(assets.ASSETS, {station.ASSET_ID: station.build}, clear=True), tempfile.TemporaryDirectory() as tmp:
            for jobs in ("1", "4"):
                code, _, err = self._run("build", "all", "--out", tmp, "--jobs", jobs)
                self.assertEqual(code, 0)
                self.assertIn("skipped", err)
            self.assertEqual(list(Path(tmp).iterdir()), [])

    def test_asked_for_by_name_it_fails_with_the_reason(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            code, _, err = self._run("build", station.ASSET_ID, "--out", tmp)
        self.assertEqual(code, 1)
        self.assertIn("its reference model is not on this machine", err)


def _sections(entry: dict) -> dict[str, tuple[np.ndarray, np.ndarray]]:
    """Each written section's box, in the piece's frame."""
    return {s["name"]: (np.add(s["origin"], s["aabb_min"]), np.add(s["origin"], s["aabb_max"])) for s in entry["mesh"]["sections"]}


def quick_build() -> Path:
    """The quick build's folder, made once a process: small maps, a box for collision, no hardpoints and no far meshes."""
    boxes = col.section({name: [col.box(name, (0.0, 0.0, 0.0), (1.0, 1.0, 1.0))] for name in station.PIECES})  # the real take minutes
    with mock.patch.object(station, "collision_section", return_value=boxes), mock.patch.object(station, "hardpoints", return_value={}):
        return shared_build(station.ASSET_ID, station.build_at, options={"far_mesh": False}, args=(SHRINK,)).out_dir


@unittest.skipIf(WHY_NOT, WHY_NOT)
class StationRefBuildTests(unittest.TestCase):
    """The quick build."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.dir = quick_build()
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.pieces = cls.manifest["pieces"]
        cls.model = fbx.read_meshes(station.MODEL_FILE)

    def test_the_output_contract(self) -> None:
        manifest_io.validate_manifest(self.manifest)
        self.assertEqual(list(self.pieces), ["drum", "frame"])
        for name, piece in self.pieces.items():
            manifest_io.validate_mesh_section(piece["mesh"])
            names = {f"hull_{t['name']}" for t in piece["mesh"]["tiers"]}
            self.assertEqual({s["name"] for s in piece["mesh"]["surfaces"]}, names)
            self.assertEqual({p.material for p in read_glb(self.dir / piece["mesh"]["file"]).primitives}, names)
            for surface in piece["mesh"]["surfaces"]:
                # The station's hull shader, which sums its floods, over the atlas alone.
                self.assertEqual(surface["world_detail"], {"shader": "station", "tiles": False, "lacquer": True})
                for key in ("albedo", "normal", "orm", "emissive"):
                    for file in (surface[key], surface["detail"]["low"][key]):
                        self.assertTrue((self.dir / file).is_file() and (self.dir / f"{file}.import").is_file(), file)
        frame_groups = {g["kind"]: g["section"] for g in self.pieces["frame"]["props"]["groups"]}
        self.assertEqual(frame_groups, {"cargo_door_leaf_starboard": "bow_ring", "cargo_door_leaf_port": "bow_ring"}, "the cargo doors")
        self.assertEqual(self.pieces["drum"]["props"]["groups"][0]["section"], "waist", "the Cobra bays' doors and halls")
        sections = {g["kind"]: g["section"] for g in self.pieces["drum"]["props"]["groups"]}
        self.assertEqual((sections["airlock_leaf_upper"], sections["airlock_leaf_lower"]), ("aperture", "aperture"), "the inner doors")
        drum = self.pieces["drum"]
        self.assertEqual((drum["axis"], drum["spin_rad_s"]), ([0.0, 0.0, 1.0], ref.DRUM_SPIN_RAD_S))
        self.assertEqual(drum["pivot"], station.drum_pivot())
        self.assertEqual(self.manifest["source"]["license"], "CC0")

    def test_every_section_is_there_in_plane_order_drawn_with_its_tiers_surface(self) -> None:
        for name, piece in self.pieces.items():
            mesh, cuts = piece["mesh"], station.section_cuts(name)
            self.assertEqual([s["name"] for s in mesh["sections"]], [c.name for c in cuts])
            for a, b in zip(mesh["sections"], mesh["sections"][1:]):
                self.assertEqual(a["z1"], b["z0"])
                self.assertLess(a["origin"][2], b["origin"][2])
            self.assertIsNone(mesh["sections"][0]["z0"])
            self.assertIsNone(mesh["sections"][-1]["z1"])
            surface_of = {s: f"hull_{t['name']}" for t in mesh["tiers"] for s in t["sections"]}
            for s in mesh["sections"]:
                primitives = read_glb(self.dir / s["file"]).primitives
                self.assertEqual([p.material for p in primitives], [surface_of[s["name"]]], "one draw a section")
                self.assertEqual(len(primitives[0].indices) // 3, s["triangles"] - s.get("interior_triangles", 0) + s["skirt_triangles"])
            lined = [s["name"] for s in mesh["sections"] if "interior_file" in s]
            self.assertEqual(lined, {"drum": ["aperture"], "frame": ["bow", "bow_ring"]}[name], "its bay's walls are a mesh of their own")

    def test_no_triangle_is_lost(self) -> None:
        for name, piece in self.pieces.items():
            source = [self.model[o] for o in station.PIECES[name][0]]
            count = sum(len(m.material) for m in source)
            if name == "drum":  # the launch hatches opened: their panels gone, the plate round them cut
                self.assertAlmostEqual(piece["mesh"]["triangles"] / count, 1.0, delta=0.02)
                count = piece["mesh"]["triangles"]
            if name == "frame":  # the grid's bays opened: the skin cut round them, what lay inside gone, a collar added
                self.assertAlmostEqual(piece["mesh"]["triangles"] / count, 1.0, delta=0.01)
                self.assertGreater(sum(b["cut"] + b["removed"] for b in piece["grid_bays"]), 0, "the bays took triangles out")
                count = piece["mesh"]["triangles"]
            self.assertEqual(piece["mesh"]["triangles"], count)
            written = sum(s["triangles"] for s in piece["mesh"]["sections"])
            self.assertGreaterEqual(written, count)
            self.assertLess(written, 1.03 * count, "only the long shells are cut")
            # Less the faces the model drew twice in one plane, whose hidden parts went (test_station_ref_flicker).
            area = sum(station._areas(m.positions).sum() for m in source) * ref.M_PER_UNIT**2 - piece["hidden_faces"]["area_m2"]
            # The opened hatches take some 50,000 m2 off the drum's; the bulkhead sunk under the cargo bay's floor some 4,000 m2 off
            # the frame's, and the grid's 17 bays (their openings less their collars) some 22,000 m2.
            self.assertAlmostEqual(sum(t["area_m2"] for t in piece["mesh"]["tiers"]) / area, 1.0, delta={"drum": 1e-3, "frame": 2e-4}.get(name, 5e-5))
            drawn = 0.0
            for s in piece["mesh"]["sections"]:
                inside = s.get("interior_triangles", 0)
                for file, count in ((s["file"], s["triangles"] - inside), *([(s["interior_file"], inside)] if inside else [])):
                    p = read_glb(self.dir / file).primitives[0]
                    faces = p.positions.astype(float)[p.indices.reshape(-1, 3)][:count]  # the skirts follow the hull's
                    drawn += float(station._areas(faces).sum())
            self.assertAlmostEqual(drawn / area, 1.0, delta={"drum": 1e-3, "frame": 2e-4}.get(name, 1e-4), msg=f"{name}: the sections cover the piece once")

    def test_the_size_and_the_axis(self) -> None:
        wide = ref.to_station(self.model["Main_Cylinder"].positions.reshape(-1, 3))
        wide = wide[wide[:, 2] > 1500.0 * station.LENGTH_M / station.PLANES_LENGTH_M]
        self.assertAlmostEqual(float(np.ptp(wide[:, 2])), ref.WIDE_CYLINDER_M, delta=0.5)
        self.assertAlmostEqual(float(np.hypot(wide[:, 0], wide[:, 1]).max()), ref.WIDE_R * ref.M_PER_UNIT, delta=0.5)
        np.testing.assert_allclose(wide.min(axis=0)[:2] + wide.max(axis=0)[:2], [0.0, 0.0], atol=0.2, err_msg="on the axis")
        length = self.manifest["aabb_max"][2] - self.manifest["aabb_min"][2]
        self.assertAlmostEqual(length / 20_547.0, 1.0, delta=0.01)
        self.assertAlmostEqual(self.manifest["aabb_min"][2], -0.5 * station.LENGTH_M, delta=0.5, msg="the origin is half way along")
        drum = self.pieces["drum"]
        np.testing.assert_allclose(np.add(drum["aabb_min"], drum["aabb_max"]), [0.0, 0.0, 0.0], atol=1.0, err_msg="the drum on its pivot")

    def test_the_bow_is_at_minus_z(self) -> None:
        frame = _sections(self.pieces["frame"])
        bow, reactor = frame["bow"], frame["reactor"]
        self.assertAlmostEqual(float(bow[0][2]), -0.5 * station.LENGTH_M, delta=0.5)
        self.assertAlmostEqual(float(reactor[1][2]), 0.5 * station.LENGTH_M, delta=0.5)
        self.assertGreater(float(frame["vanes_1"][1][1]), 2500.0, "a vane's tip stands high")
        self.assertLess(_sections(self.pieces["drum"])["aperture"][0][2], 0.0, "the docking tunnel is the drum's front")

    def test_the_maps(self) -> None:
        for name, piece in self.pieces.items():
            atlas = station.PIECES[name][5]
            surface = piece["mesh"]["surfaces"][0]
            albedo, orm, low, glow = (read_png(self.dir / f) for f in (surface["albedo"], surface["orm"], surface["detail"]["low"]["albedo"],
                                                                        surface["emissive"]))
            self.assertEqual(albedo.shape[:2], tuple(n // SHRINK for n in reversed(atlas.size)))
            self.assertEqual(orm.shape[:2], tuple(n // station.ORM_SHRINK for n in albedo.shape[:2]), "a mip level below the color")
            self.assertEqual(low.shape[0], albedo.shape[0] // station.LOW_SHRINK)
            self.assertLess(float((albedo.max(axis=2) < 8).mean()), 0.05, "no black gutters left: they are half of the model's maps")
            self.assertEqual(bool(glow.any()), bool(atlas.lamps))


BUILT = DEFAULT_OUT_ROOT / station.ASSET_ID / manifest_io.MANIFEST_NAME


def _built() -> dict:
    """The full build's manifest, when one by this generator is here."""
    made = json.loads(BUILT.read_text(encoding="utf-8")) if BUILT.is_file() else {}
    return made if made.get("generator_version") == station.GENERATOR_VERSION else {}


@unittest.skipUnless(_built(), "babylon5_station_ref is not built on this machine")
class FullBuildTests(unittest.TestCase):
    """What only the full-size build shows, read from the generated asset."""

    def test_the_far_levels_wireframes_and_maps_stay_inside_their_budgets(self) -> None:
        manifest = _built()
        pieces = manifest["pieces"].values()
        self.assertEqual(len(manifest["far"]["areas_m2"]), len(manifest["far"]["directions"]))
        self.assertLessEqual(sum(p["mesh"]["wire"]["triangles"] for p in pieces), WIRE_TRIANGLES_MAX)
        self.assertLessEqual(sum(station.map_mb(p["mesh"]["map_size"]) for p in pieces), station.MAP_BUDGET_MB)
        full = sum(p["mesh"]["triangles"] for p in pieces)
        for name, piece in manifest["pieces"].items():
            far, wire = piece["mesh"]["lods"][0], piece["mesh"]["wire"]
            self.assertEqual((far["from_m"], far["margin_m"]), (station.FAR_FROM_M, 0.1 * station.FAR_FROM_M), name)
            # The thinning may double the ask to keep the outline, and lands within a few percent of its target.
            self.assertLessEqual(far["triangles"], 2.05 * station.FAR_LEVEL_TRIANGLES * piece["mesh"]["triangles"] / full, name)
            self.assertGreater(min(far["outline_iou"].values()), 0.9, name)
            self.assertEqual(far["surfaces"][0]["world_detail"], {"shader": "station", "tiles": False, "lacquer": True}, "drawn as its sections are")
            self.assertLessEqual(far["atlas_px"], station.FAR_LEVEL_ATLAS_PX)
            self.assertEqual(piece["mesh"]["outline"]["source"], wire["file"], "the unknown contact's outline is the wireframe's")
            self.assertEqual(set(piece["mesh"]["shadow_lod_m"]), {s["name"] for s in piece["mesh"]["sections"]})
            self.assertEqual(piece["mesh"]["map_size"]["orm"], [n // station.ORM_SHRINK for n in piece["mesh"]["map_size"]["albedo"]])


if __name__ == "__main__":
    unittest.main()
