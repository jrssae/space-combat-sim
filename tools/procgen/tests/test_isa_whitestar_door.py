"""The White Star's bay door: shut, nobody can tell where it is, and open, its plates stand clear of the way out.

The seam is checked for what could give it away: a point one side has and the other lacks, another normal, another paint, two faces in one
plane, a gap one can look through. The plates are checked to be that same skin, in the same places, when they take its place."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import isa_whitestar as star
from tools.procgen.core import civilian, coplanar
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.geometry import Mesh
from tools.procgen.core.glb import read_glb
from tools.procgen.core.image import read_png
from tools.procgen.core.textured_mesh import TexturedPart, phase_steps, write_textured_mesh
from tools.procgen.parts import isa_whitestar_door as door
from tools.procgen.parts import isa_whitestar_bay as bay
from tools.procgen.parts import isa_whitestar_hull as hull
from tools.procgen.parts import isa_whitestar_leaves as leaves
from tools.procgen.parts import isa_whitestar_source as source
from tools.procgen.styles import isa_whitestar as look
from tools.procgen.tests.build_cache import shared_build
from tools.procgen.tests.test_isa_whitestar import TEST_OPTIONS
from tools.refview import raster
from tools.refview.compare import clip_slab

PLATES = ("skin", "lip", "wall")
# Every plane the door is cut out of the tail along: (axis, where, what else bounds the cut).
CUTS = ((0, -bay.HALF_X), (0, bay.HALF_X), (2, bay.MOUTH_Z), (0, -bay.WALL_X), (0, bay.WALL_X), (1, bay.WALL_TOP))
NEAR_M = 1e-4
FOOT_Y = 4.7  # just under the deck's face at the cabin's foot
PAINT_TEXEL_M = 0.16  # near the ship's own 0.127
# Ways to look at the stern: from astern, above, below and both sides.
WAYS = ((0, 0, -1), (0.3, -0.4, -1), (-0.5, -0.3, -1), (0.4, 0.5, -1), (-0.2, 0.8, -1), (0.1, -1, -0.2), (-1, -0.3, -0.5), (1, 0.2, -0.6), (0, -1, 0.3), (0.1, 1, -0.3))
VIEW_M, PIXEL_M = 11.0, 0.05  # half the picture's width, about the door


def open_edges(tris: np.ndarray) -> np.ndarray:
    """The edges only one face has, (n, 2, k), by where their ends lie."""
    _, at = np.unique(np.round(tris[..., :3].reshape(-1, 3) / 1e-3).astype(np.int64), axis=0, return_inverse=True)
    at = at.reshape(-1, 3)
    pairs = np.sort(np.concatenate([at[:, [k, (k + 1) % 3]] for k in range(3)]), axis=1)
    ends = np.concatenate([tris[:, [k, (k + 1) % 3]] for k in range(3)])
    _, back, count = np.unique(pairs, axis=0, return_inverse=True, return_counts=True)
    return ends[count[back.reshape(-1)] == 1]


def on_a_cut(edges: np.ndarray) -> np.ndarray:
    """Which edges run along one of the planes the door is cut along."""
    return np.any([(np.abs(edges[..., axis] - at) < 1e-3).all(axis=1) for axis, at in CUTS], axis=0)


def under_the_cabin(edges: np.ndarray) -> np.ndarray:
    """The deck's end at the mouth: the cabin's wall stands on it, and the hall begins where it ran on. Nobody sees it."""
    middle = edges[..., :3].mean(axis=1)
    return (np.abs(edges[..., 2] - bay.MOUTH_Z) < 1e-3).all(axis=1) & (middle[:, 1] > 4.6) & (middle[:, 1] < 4.9)


def corners(primitive) -> np.ndarray:  # noqa: ANN001
    """A glb surface's faces: each corner's place, normal and place on the atlas."""
    at = np.concatenate([primitive.positions, primitive.normals, primitive.uv], axis=1)
    return at[np.asarray(primitive.indices).reshape(-1, 3)].astype(float)


class SeamTests(unittest.TestCase):
    """The build as the game loads it, on a small atlas."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.dir = shared_build(star.ASSET_ID, star.build, options=TEST_OPTIONS).out_dir
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.offset = np.asarray(cls.manifest["centroid_offset"], dtype=float)
        cls.entry = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))["doors"][0]
        cls.surfaces = {p.material: corners(p) for p in read_glb(cls.dir / cls.manifest["mesh"]["file"]).primitives if len(p.indices)}
        for tris in cls.surfaces.values():
            tris[..., :3] += cls.offset
        cls.maps = {key: read_png(cls.dir / f"{star.ASSET_ID}_{key}.png")[..., :3].astype(float) for key in ("orm", "emissive", "normal")}
        cls.shut = cls.surfaces["door"]
        cls.door = np.concatenate([cls.surfaces["door"], cls.surfaces["door_lamps"]])
        cls.hull = np.concatenate([cls.surfaces["hull"], cls.surfaces["lamps"]])
        edges = open_edges(cls.door)
        edges = edges[on_a_cut(edges)]
        cls.seam = edges[~under_the_cabin(edges)]

    def partners(self) -> tuple[np.ndarray, np.ndarray]:
        """Each corner of the seam on the door's side, and the corner of the hull at the same place whose normal is nearest."""
        mine, near = self.seam.reshape(-1, 8), self.hull.reshape(-1, 8)
        near = near[np.any([np.abs(near[:, axis] - at) < 1e-3 for axis, at in CUTS], axis=0)]
        off = np.linalg.norm(mine[:, None, :3] - near[None, :, :3], axis=2)
        turned = np.linalg.norm(mine[:, None, 3:6] - near[None, :, 3:6], axis=2)
        return mine, near[np.where(off < 1e-3, turned, 1e3 + off).argmin(axis=1)]

    def test_the_hull_has_the_very_points_and_normals_of_the_door_along_every_cut(self) -> None:
        self.assertGreater(len(self.seam), 150, "the whole outline of the door")
        mine, theirs = self.partners()
        self.assertLess(np.linalg.norm(mine[:, :3] - theirs[:, :3], axis=1).max(), NEAR_M, "a point only one side has opens a crack")
        self.assertLess(np.linalg.norm(mine[:, 3:6] - theirs[:, 3:6], axis=1).max(), 1e-3, "another normal draws a line")

    def test_the_hull_has_no_point_on_the_seam_that_the_door_lacks(self) -> None:
        lines, points = self.seam[..., :3], self.hull.reshape(-1, 8)[:, :3]
        a, way = lines[:, 0], lines[:, 1] - lines[:, 0]
        length = np.linalg.norm(way, axis=1)
        points = np.unique(np.round(points[np.any([np.abs(points[:, axis] - at) < 1e-3 for axis, at in CUTS], axis=0)], 5), axis=0)
        along = np.einsum("ik,pik->pi", way / length[:, None], points[:, None] - a[None])
        off = np.linalg.norm(points[:, None] - a[None] - along[..., None] * (way / length[:, None])[None], axis=2)
        inside = (off < 5e-4) & (along > 2e-3) & (along < length[None] - 2e-3)
        self.assertEqual(int(inside.sum()), 0, "a hull corner in the middle of one of the door's edges")

    def test_no_other_part_of_the_hull_touches_the_door_from_inside(self) -> None:
        """An edge that ends at the skin's back shows through it as a row of dots."""
        points = np.unique(np.round(self.hull.reshape(-1, 8)[:, :3], 4), axis=0)
        cuts = np.any([np.abs(points[:, axis] - at) < 1e-3 for axis, at in CUTS], axis=0)
        points = points[~cuts & (np.abs(points[:, 0]) < bay.HALF_X) & (points[:, 2] > bay.MOUTH_Z)]
        self.assertEqual([tuple(p) for p in points if _off(p, self.door) < 0.06], [])

    def test_nothing_but_the_paint_differs_across_the_seam(self) -> None:
        """The maps beside the paint are flat here, so the tangents, which differ from chart to chart, turn nothing."""
        for tris in (self.door, np.concatenate(self.partners())[None]):
            uv = tris[..., 6:].reshape(-1, 2)
            for key, want, most in (("normal", (128.0, 128.0, 255.0), 1.01), ("emissive", (0.0, 0.0, 0.0), 0.01)):
                self.assertLess(np.abs(_at(self.maps[key], uv) - want).max(), most, key)
        mine, theirs = (_at(self.maps["orm"], side[:, 6:]) for side in self.partners())
        self.assertLess(np.abs(mine - theirs).max(), 6.0, "as rough and as metallic")

    def test_the_door_is_one_piece_with_no_cut_between_plates(self) -> None:
        edges = np.concatenate([self.shut[:, [k, (k + 1) % 3], :3] for k in range(3)])
        self.assertFalse((np.abs(edges[..., 2] - leaves.HINGE_Z) < 1e-3).all(axis=1).any(), "an edge where the lower lip turns")
        for (x, z), (x1, z1) in zip(leaves.FOOT[:-1], leaves.FOOT[1:], strict=True):
            way = np.array([z1 - z, x - x1]) / np.hypot(z1 - z, x - x1)
            on = np.abs((np.abs(edges[..., 0]) - x) * way[0] + (edges[..., 2] - z) * way[1]) < 1e-3
            deck = (edges[..., 1] > 4.0) & (np.abs(edges[..., 0]) > x - 0.01) & (np.abs(edges[..., 0]) < x1 + 0.01)
            self.assertFalse((on & deck).all(axis=1).any(), "an edge along the skin's front edge")

    def test_no_two_faces_of_the_door_and_the_hull_lie_in_one_plane(self) -> None:
        near = self.hull[self.hull[..., 2].max(axis=1) > bay.MOUTH_Z - 4.0]
        parts = [(name, _mesh(tris)) for name, tris in (("door", self.door), ("hull", near))]
        self.assertEqual(coplanar.flicker_hits(parts), [])

    def test_from_every_side_the_eye_meets_the_model_s_own_tail(self) -> None:
        """What a line of sight meets first, in the hull with its shut door and in the model with no bay in it: a crack, a step, a sunken
        edge or a look into the hall would all show as another depth."""
        whole = np.concatenate([soup[..., :3] for k, soup in source.soups().items() if k < source.FIRST[source.LIGHTS]])
        built = np.concatenate([tris[..., :3] for tris in self.surfaces.values()])
        for way in WAYS:
            (want, at), (got, _) = (_seen(t[t[..., 2].max(axis=1) > 160.0], np.asarray(way, dtype=float)) for t in (whole, built))
            tail = np.isfinite(want) & (at[..., 2] > bay.MOUTH_Z)
            self.assertGreater(int(tail.sum()), 20000)
            self.assertLess(float((np.abs(np.where(tail, got, 0.0) - np.where(tail, want, 0.0)) > 0.03).sum()) / float(tail.sum()), 0.0004, f"seen along {way}: the share of the tail that differs")

    def test_the_plates_shine_and_are_netted_like_the_hull(self) -> None:
        self.assertEqual(tuple(p["plate"] for p in self.entry["plates"]), PLATES)
        self.assertAlmostEqual(self.entry["mesh"]["texel_m"], self.manifest["mesh"]["texel_m"], places=3, msg="as fine as the hull's")
        for key in ("world_detail", "sheen"):
            skins = [next(s for s in m["surfaces"] if s["name"] == "hull") for m in (self.entry["mesh"], self.manifest["mesh"])]
            self.assertEqual(skins[0][key], skins[1][key], key)


class PaintTests(unittest.TestCase):
    """The door, the skin round it and the plates, painted on an atlas of their own: on the small one of the other tests a texel is 4 m."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.tmp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.tmp.cleanup)
        coats: dict[str, list] = {}
        for key, marking in star.markings():
            coats.setdefault(key, []).append(marking)
        skins = [m.part for m in star.spec().modules if m.part.name == "door" or m.part.name.removesuffix("_r").removesuffix("_l") == "tail"]
        cls.hull = cls.painted("hull", [TexturedPart(s.mesh, phase_steps(s.name, False), tuple(coats[s.name]), s.name) for s in skins])
        cls.plates = cls.painted("plates", [p for p in door.pieces(np.zeros(3))[0] if p.name.endswith("_hull") and not p.name.startswith(door.RIM)])

    @classmethod
    def painted(cls, name: str, parts: list[TexturedPart]) -> dict[str, tuple[np.ndarray, np.ndarray]]:
        """Each surface's faces, and the color each face corner wears just inside the face."""
        write_textured_mesh(Path(cls.tmp.name), name, parts, civilian.at_texel(look.white_star().style, PAINT_TEXEL_M), atlas_px=1024, texel_m=PAINT_TEXEL_M,
                            occlusion=False, normal_scale=1, grid=False)  # fmt: skip
        colors = read_png(Path(cls.tmp.name) / f"{name}_albedo.png")[..., :3].astype(float)
        out = {}
        for p in read_glb(Path(cls.tmp.name) / f"{name}.glb").primitives:
            if len(p.indices):
                tris = corners(p)
                out[p.material] = (tris, colors)
        return out

    def test_the_paint_runs_on_over_the_seam(self) -> None:
        (mine, colors), (theirs, _) = self.hull["door"], self.hull["hull"]
        edges, theirs = open_edges(mine), theirs.reshape(-1, 8)
        edges = edges[on_a_cut(edges)].reshape(-1, 8)
        off = np.linalg.norm(edges[:, None, :3] - theirs[None, :, :3], axis=2) + np.linalg.norm(edges[:, None, 3:6] - theirs[None, :, 3:6], axis=2)
        met = off.min(axis=1) < 0.05
        self.assertGreater(int(met.sum()), 150)
        self.alike(_at(colors, edges[met, 6:]), _at(colors, theirs[off.argmin(axis=1)[met], 6:]))

    def test_the_plates_wear_the_paint_of_the_shut_door(self) -> None:
        (shut, colors), (faces, own) = self.hull["door"], self.plates["hull"]
        ours, theirs = [], []
        for tri in faces[_area(faces) > 0.4]:
            hit = _under(tri[:, :3].mean(axis=0), _normal(tri[None])[0], shut)
            if hit is not None:
                ours.append(_at(own, tri[:, 6:].mean(axis=0)))
                theirs.append(_at(colors, hit))
        self.assertGreater(len(ours), 200)
        self.alike(np.array(ours), np.array(theirs))

    def alike(self, ours: np.ndarray, theirs: np.ndarray) -> None:
        step, other = (float(np.median(np.abs(ours - np.roll(theirs, by, axis=0)).mean(axis=1))) for by in (0, len(ours) // 3))
        self.assertLess(step, 4.0, "of 255: the same paint on both")
        self.assertLess(step, 0.35 * other, "and nearer than two places are to each other")


class PlateTests(unittest.TestCase):
    """The door's three pieces on their way."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.cut = hull.tail()
        cls.plates = {p.name: p for p in leaves.door(cls.cut).plates}

    def test_open_every_plate_is_clear_of_the_way_out(self) -> None:
        for plate in self.plates.values():
            tris = bay.posed(plate, 1.0)[..., :3]
            # The hall's section, and a fighter's own beyond the mouth: a body 0.7 m to each side of the middle, wings up to 3.7 m.
            for half, low, high in ((3.7, 0.9, 5.6), (0.7, -1.6, 5.6)):
                way = tris
                for axis, lo, hi in ((0, -half, half), (1, low, high), (2, bay.MOUTH_Z, 230.0)):
                    way = _cut(way, axis, lo, hi)
                self.assertEqual(len(way), 0, f"{plate.name} stands in the way")

    def test_every_way_begins_shut_and_ends_open(self) -> None:
        self.assertEqual(tuple(self.plates), PLATES)
        for plate in self.plates.values():
            shares = [step[0] for step in plate.way]
            self.assertEqual((shares[0], shares[-1]), (0.0, 1.0), plate.name)
            self.assertEqual(sorted(set(shares)), shares, plate.name)
            move, turn = bay.pose(plate, 0.0)
            self.assertEqual((float(np.abs(move).max()), float(np.abs(turn - np.eye(3)).max())), (0.0, 0.0), plate.name)

    def test_the_pieces_move_as_one_and_ease_in_and_out(self) -> None:
        """No piece waits for another, none jumps, and none starts or stops at speed."""
        for plate in self.plates.values():
            at = np.array([bay.posed(plate, t)[..., :3].reshape(-1, 3) for t in np.linspace(0.0, 1.0, leaves.STEPS + 1)])
            gone = np.linalg.norm(np.diff(at, axis=0), axis=2).max(axis=1)
            self.assertGreater(float(gone.min()), 0.0, f"{plate.name} stands still on its way")
            self.assertLess(float(max(gone[0], gone[-1])), 0.25 * float(gone.max()), f"{plate.name} starts or stops at once")
            self.assertLess(float(np.abs(np.diff(gone)).max()), 0.35 * float(gone.max()), f"{plate.name} jerks")

    def test_the_skin_slides_clear_between_the_upper_wing_and_the_cabin(self) -> None:
        still = np.concatenate([s[..., :3] for s in self.cut.shells.values()])
        still = still[still[..., 2].max(axis=1) > 150.0]
        for t in (0.1, 0.2, 0.35, 0.5, 0.7, 0.85, 1.0):
            moved = bay.posed(self.plates["skin"], t)[..., :3] * [0.998, 1.0, 1.0]
            met = _crossings(moved, still)
            # The cabin's foot stands in the deck, shut as well: what the skin's thickness meets there, below its face, is not seen.
            met = met[(met[:, 1] > FOOT_Y) | (met[:, 2] > leaves.FOOT[0][1] + 0.1)]
            self.assertEqual(len(met), 0, f"it cuts the hull at {t}: {met[:3]}")

    def test_every_piece_is_a_solid_plate(self) -> None:
        """Beside its outer face each has an inner one, turned the other way, a hand's breadth or more behind it in the middle."""
        for name, turn in (("skin", 1.0), ("lip", -1.0)):
            plate = self.plates[name]
            outer, inner = plate.soup[: plate.skin], plate.soup[plate.skin : len(plate.soup) - plate.metal]
            z = 190.0
            y = [float(leaves._heights(part, np.zeros(1), np.array([z]), turn)[0]) for part in (outer, inner[inner[:, 0, 4] * turn < -0.3])]
            self.assertGreater(turn * (y[0] - y[1]), 0.1, name)

    def test_the_shut_door_is_the_models_tail_and_nothing_is_lost(self) -> None:
        """Cut out, the door and what is left of each shell have the model's whole area, but for the sunken way the hall takes the place of."""
        soups, cut = source.soups(), self.cut
        aft = lambda t: t[t[..., 2].min(axis=1) > bay.MOUTH_Z + 0.5]  # noqa: E731
        want = sum(float(_area(bay.split(soups[k], 2, bay.MOUTH_Z)[1]).sum()) for k in bay.BAR)
        left = sum(float(_area(bay.split(cut.shells[k], 2, bay.MOUTH_Z)[1]).sum()) for k in bay.BAR)
        bar = aft(cut.shut)
        bar = bar[(bar[..., 1].min(axis=1) > 0.3) & (bar[..., 1].max(axis=1) < 3.2) & (bar[..., 2].min(axis=1) > 188.0)]
        self.assertGreater(left + float(_area(bar).sum()), 0.98 * want)


def _crossings(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """Where an edge of one soup runs through a face of the other."""
    out = [np.zeros((0, 3))]
    for lines, tris in ((a, b), (b, a)):
        ends = np.concatenate([lines[:, [k, (k + 1) % 3]] for k in range(3)])
        lo, hi = tris.min(axis=(0, 1)), tris.max(axis=(0, 1))
        ends = ends[(ends.max(axis=1) > lo).all(axis=1) & (ends.min(axis=1) < hi).all(axis=1)]
        if not len(ends):
            continue
        faces = tris[(tris.max(axis=1) > ends.min(axis=(0, 1))).all(axis=1) & (tris.min(axis=1) < ends.max(axis=(0, 1))).all(axis=1)]
        for part in np.array_split(ends, len(ends) // 400 + 1):
            p, way = part[:, None, 0], (part[:, 1] - part[:, 0])[:, None]
            e, f, s = faces[:, 1] - faces[:, 0], faces[:, 2] - faces[:, 0], p - faces[:, 0]
            h = np.cross(way, f[None])
            det = (h * e).sum(axis=-1)
            det = np.where(np.abs(det) < 1e-12, np.inf, det)
            q = np.cross(s, e)
            u, v, t = (s * h).sum(axis=-1) / det, (way * q).sum(axis=-1) / det, (f * q).sum(axis=-1) / det
            i, j = np.nonzero((u > 0.0) & (v > 0.0) & (u + v < 1.0) & (t > 0.0) & (t < 1.0))
            out.append(part[i, 0] + t[i, j][:, None] * (part[i, 1] - part[i, 0]))
    return np.concatenate(out)


def _mesh(tris: np.ndarray) -> Mesh:
    return Mesh(tris[..., :3].reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), np.zeros(len(tris), dtype=int), (star.look.white_star().style.material("hull"),))


def _normal(tris: np.ndarray) -> np.ndarray:
    n = np.cross(tris[:, 1, :3] - tris[:, 0, :3], tris[:, 2, :3] - tris[:, 0, :3])
    return n / np.maximum(np.linalg.norm(n, axis=1), 1e-12)[:, None]


def _area(tris: np.ndarray) -> np.ndarray:
    return 0.5 * np.linalg.norm(np.cross(tris[:, 1, :3] - tris[:, 0, :3], tris[:, 2, :3] - tris[:, 0, :3]), axis=1)


def _cut(tris: np.ndarray, axis: int, lo: float, hi: float) -> np.ndarray:
    return clip_slab(tris, axis, lo, hi) if len(tris) else tris


def _shares(point: np.ndarray, tris: np.ndarray, way: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """For each face the point's shares of its corners along a way, and how far off the face lies that way."""
    a, e, f = tris[:, 0, :3], tris[:, 1, :3] - tris[:, 0, :3], tris[:, 2, :3] - tris[:, 0, :3]
    h = np.cross(way, f)
    det = np.einsum("ij,ij->i", e, h)
    det = np.where(np.abs(det) < 1e-12, np.inf, det)
    s = point - a
    u = np.einsum("ij,ij->i", s, h) / det
    q = np.cross(s, e)
    v = np.sum(q * way, axis=1) / det
    return np.column_stack([1.0 - u - v, u, v]), np.einsum("ij,ij->i", f, q) / det


def _seen(tris: np.ndarray, way: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """What the eye meets first along a way, over a square about the door: how far off (infinite where nothing is), and where."""
    way = way / np.linalg.norm(way)
    right = np.cross(way, (0.0, 1.0, 0.0) if abs(way[1]) < 0.9 else (0.0, 0.0, 1.0))
    right /= np.linalg.norm(right)
    up, middle, size = np.cross(right, way), np.array([0.0, 2.0, 184.0]), int(2.0 * VIEW_M / PIXEL_M)
    at = tris - middle
    screen = np.stack([(at @ right + VIEW_M) / PIXEL_M, (at @ up + VIEW_M) / PIXEL_M, at @ way], axis=-1)
    inside = (screen[..., :2].max(axis=1) > 0).all(axis=1) & (screen[..., :2].min(axis=1) < size).all(axis=1)
    far = raster.rasterize(screen[inside], size, size)[0]
    y, x = np.mgrid[0:size, 0:size]
    flat = np.where(np.isfinite(far), far, 0.0)
    return far, middle + (x * PIXEL_M - VIEW_M)[..., None] * right + (y * PIXEL_M - VIEW_M)[..., None] * up + flat[..., None] * way


def _off(point: np.ndarray, tris: np.ndarray) -> float:
    """How far a point lies off the nearest face it stands over."""
    n = _normal(tris)
    shares, _ = _shares(point, tris, n)
    away = np.abs(np.einsum("ij,ij->i", point - tris[:, 0, :3], n))
    return float(away[(shares >= -1e-3).all(axis=1)].min(initial=np.inf))


def _under(point: np.ndarray, normal: np.ndarray, tris: np.ndarray) -> np.ndarray | None:
    """The atlas place of the face the point lies on, or nothing."""
    shares, far = _shares(point, tris, normal)
    on = np.flatnonzero((shares >= -1e-4).all(axis=1) & (np.abs(far) < 2e-3) & (_normal(tris) @ normal > 0.99))
    return None if not len(on) else shares[on[0]] @ tris[on[0], :, 6:]


def _at(image: np.ndarray, uv: np.ndarray) -> np.ndarray:
    at = np.clip((uv * image.shape[0]).astype(int), 0, image.shape[0] - 1)
    return image[at[..., 1], at[..., 0]]


if __name__ == "__main__":
    unittest.main()
