"""The hull as its pilot sees it (``core/cockpit_hull.py``): the view's faces and no others, on the hull's own paint."""

from __future__ import annotations

import contextlib
import io
import tempfile
import unittest
from functools import cache
from pathlib import Path

import numpy as np

from tools.procgen import __main__ as cli
from tools.procgen import build
from tools.procgen.core import cockpit_hull as ch
from tools.procgen.core import geometry as g
from tools.procgen.core.context import AssetOutputs
from tools.procgen.core.geometry import Mesh
from tools.procgen.core.glb import GlbMesh, GlbPrimitive, read_glb, write_glb
from tools.procgen.core.obj import write_obj
from tools.procgen.styles.earthforce import EARTHFORCE

ROOT = Path(__file__).resolve().parents[3] / "assets" / "generated"
GREY = EARTHFORCE.material("hull")
FRAME = EARTHFORCE.material("canopy_frame")


def drawn(primitive: GlbPrimitive, values: np.ndarray) -> np.ndarray:
    return np.asarray(values, dtype=float)[primitive.indices.astype(np.int64)].reshape(-1, 3, values.shape[1])


def facing(tris: np.ndarray) -> np.ndarray:
    """The faces' areas times the way they face."""
    return 0.5 * np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])


def textured(mesh: Mesh, zone: float | None = None) -> GlbPrimitive:
    """A mesh as the textured one holds it: a vertex a corner, its UV a simple function of where it is."""
    points = mesh.vertices[mesh.faces].reshape(-1, 3)
    colors = None if zone is None else np.tile([zone, 0.0, 0.0, 1.0], (len(points), 1))
    return GlbPrimitive(points, np.repeat(mesh.face_normals(), 3, axis=0), uv_at(points), np.arange(len(points)), "hull", colors=colors)


def uv_at(points: np.ndarray) -> np.ndarray:
    return 0.5 + points[..., :2] * 0.1 + points[..., 2:] * 0.05


class CutTests(unittest.TestCase):
    def setUp(self) -> None:
        self.hull = g.box((2.0, 1.0, 3.0), GREY)
        self.window = g.box((0.5, 0.3, 0.4), FRAME, center=(0.0, 0.7, -1.0))
        self.whole = Mesh.concatenate([self.hull, self.window])

    def folder(self, view: Mesh, zone: float | None = None) -> Path:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        out = Path(tmp.name)
        write_obj(out / "thing.obj", view, "thing")
        write_glb(out / "thing.glb", [textured(self.whole, zone)], "thing")
        (out / ch.INTERIOR).write_text("", encoding="utf-8")
        return out

    def built(self, view: Mesh, zone: float | None = None) -> GlbMesh:
        out = self.folder(view, zone)
        files = ch.write(out, "thing", "thing.glb")
        self.assertEqual([p.name for p in files], ["thing_cockpit.glb", "thing_cockpit.glb.import"])
        self.assertIn("force_disable_compression=true", files[1].read_text(encoding="utf-8"))
        return read_glb(files[0])

    def test_the_canopy_goes_and_the_rest_keeps_its_paint_from_both_sides(self) -> None:
        mesh = self.built(self.whole, zone=0.02)
        self.assertEqual([p.material for p in mesh.primitives], ["hull"], "the hull's own surface, so the game finds its material")
        hull = mesh.primitives[0]
        tris = drawn(hull, hull.positions)
        self.assertEqual(len(tris), 2 * len(self.hull.faces))
        self.assertLessEqual(float(np.abs(tris).max(axis=(0, 1))[1]), 0.5 + 1e-6, "nothing of the window stands over the box")
        np.testing.assert_allclose(hull.uv, uv_at(hull.positions), atol=1e-5)
        np.testing.assert_allclose(hull.colors[:, 0], 0.02, atol=1e-6, err_msg="and its livery zone")
        np.testing.assert_allclose(facing(tris).sum(axis=0), 0.0, atol=1e-5)
        toward = np.einsum("ij,ij->i", facing(tris), drawn(hull, hull.normals).mean(axis=1))
        self.assertTrue((toward > 0.0).all(), "each side is lit from its own side")
        outward = np.einsum("ij,ij->i", facing(tris), tris.mean(axis=1))
        self.assertEqual(int((outward > 0.0).sum()), len(self.hull.faces))

    def test_a_face_the_view_cuts_is_cut_with_its_paint(self) -> None:
        top = np.flatnonzero(self.whole.face_normals()[:, 1] > 0.9)[0]
        a, b, c = self.whole.vertices[self.whole.faces[top]]
        middle = 0.5 * (a + b)
        piece = Mesh(np.array([a, middle, c]), np.array([[0, 1, 2]]), np.array([0]), (GREY,))
        gone = Mesh(np.array([middle, b, c]), np.array([[0, 1, 2]]), np.array([0]), (FRAME,))
        hull = self.built(Mesh.concatenate([piece, gone])).primitives[0]
        tris = drawn(hull, hull.positions)
        self.assertEqual(len(tris), 2)
        np.testing.assert_allclose(np.sort(tris[0], axis=0), np.sort(np.array([a, middle, c]), axis=0), atol=2e-5)
        np.testing.assert_allclose(hull.uv, uv_at(hull.positions), atol=1e-4)

    def test_a_sheet_with_a_back_of_its_own_gets_no_second_one(self) -> None:
        sheet = Mesh(np.array([[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0]]), np.array([[0, 1, 2], [2, 1, 0]]), np.array([0, 0]), (GREY,))
        self.whole = sheet
        self.assertEqual(len(self.built(sheet).primitives[0].indices), 6)

    def test_a_face_that_is_not_on_the_hull_is_an_error(self) -> None:
        stray = g.box((0.2, 0.2, 0.2), GREY, center=(5.0, 0.0, 0.0))
        out = self.folder(Mesh.concatenate([self.whole, stray]))
        with self.assertRaisesRegex(ValueError, "12 faces that are not on the textured hull"):
            ch.write(out, "thing", "thing.glb")

    def test_the_build_adds_it_to_a_hull_with_a_cabin_only(self) -> None:
        out = self.folder(self.whole)
        outputs = AssetOutputs("thing", out, {"mesh": {"file": "thing.glb"}}, (out / "thing.glb",))
        self.assertIn(out / "thing_cockpit.glb", build.add_cockpit_hull(outputs).files)
        (out / ch.INTERIOR).unlink()
        self.assertIs(build.add_cockpit_hull(outputs), outputs)

    def test_the_command_adds_it_to_built_hulls(self) -> None:
        out = self.folder(self.whole)
        with contextlib.redirect_stderr(io.StringIO()) as said:
            self.assertEqual(cli.main(["cockpit", "nothing", "--out", str(out)]), 1)
        self.assertIn("nothing is not a built hull with a cabin", said.getvalue())


class BuiltHullTests(unittest.TestCase):
    """Every built ship with a cabin (``assets/generated``)."""

    @staticmethod
    @cache
    def ships() -> list[Path]:
        return [folder for folder in sorted(ROOT.iterdir()) if ch.wanted(folder)]

    def test_every_cockpit_view_is_the_approved_one_on_the_hulls_own_maps(self) -> None:
        self.assertGreaterEqual(len(self.ships()), 20)
        for folder in self.ships():
            with self.subTest(ship=folder.name):
                view = ch.shown(folder / f"{folder.name}.obj")
                hull = read_glb(folder / f"{folder.name}.glb")
                seen = read_glb(folder / ch.file_name(folder.name))
                self.assertLessEqual({p.material for p in seen.primitives}, {p.material for p in hull.primitives})
                tris = np.concatenate([drawn(p, p.positions) for p in seen.primitives])
                for turned in (False, True):  # each face of the view is there from both sides
                    missing = ch.same_faces(view, tris, turned) < 0
                    self.assertLess(float(np.linalg.norm(facing(view[missing]), axis=1).sum()), 1e-6)
                more = (ch.same_faces(tris, view) < 0) & (ch.same_faces(tris, view, turned=True) < 0)
                self.assertEqual(int(more.sum()), 0, "a face that the view did not have")
                self.assertTrue(all((p.uv >= 0.0).all() and (p.uv <= 1.0).all() for p in seen.primitives))

    def test_a_canopy_left_in_would_be_seen(self) -> None:
        view = ch.shown(ROOT / "starfury_aurora" / "starfury_aurora.obj")
        hull = read_glb(ROOT / "starfury_aurora" / "starfury_aurora.glb")
        whole = np.concatenate([drawn(p, p.positions) for p in hull.primitives])
        self.assertGreater(int((ch.same_faces(whole, view) < 0).sum()), 400)


if __name__ == "__main__":
    unittest.main()
