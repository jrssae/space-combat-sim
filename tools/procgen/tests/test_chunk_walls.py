"""``core/chunk_walls``: an open chunk gets an inner wall, torn edges, and plates that leave nothing to look through; on made-up pieces, on
the capital framework's test hull, and on the pieces of every capital built in ``assets/generated``."""

from __future__ import annotations

import json
import shutil
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np

from tools.procgen.assets import capital_test_cruiser as ctc
from tools.procgen.core import chunk_openings, chunk_pieces, coplanar, hidden_faces, open_skin
from tools.procgen.core.chunk_walls import PANEL_DEPTHS, TORN_SURFACE, closing, closing_faces, open_edges, unfit, wall_depth
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Material, Mesh, box
from tools.procgen.core.glb import GlbPrimitive, read_glb

BUILT = Path(__file__).resolve().parents[3] / "assets" / "generated"
MAT = Material("m", (0.5, 0.5, 0.5))
DEPTH = 1.5
TEST_OPTIONS = {"atlas_px": 512, "detail_px": 128, "spacing": 2.0}
LOOK_PIXELS = 300  # across a piece's longest side
MOST_TRIANGLES = 1.5  # a hull's closed pieces over their skins alone
SMALL_HULL = 3000  # but this many triangles of torn metal are few on any hull: a small platform is mostly edges
LOOK_EVERY = 2  # of the 74 directions
OPEN_SHARE = 0.01  # of a piece's outline may show open: slivers in deep folds, and what falls between the pixels


def tris_of(mesh: Mesh) -> np.ndarray:
    return mesh.vertices[mesh.faces]


def facing(tris: np.ndarray) -> np.ndarray:
    return chunk_openings.normals_of(tris)


def tube(length: float = 60.0) -> np.ndarray:
    """A 40 by 40 m box with no ends (its faces across z left out)."""
    tris = tris_of(box((40.0, 40.0, length), MAT))
    return tris[np.abs(facing(tris)[:, 2]) < 0.5]


def close(tris: np.ndarray, depth: float = DEPTH) -> np.ndarray:
    return closing_faces(tris, depth)[0]


def flickers(tris: np.ndarray) -> int:
    mesh = Mesh(tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), np.zeros(len(tris), dtype=np.int64), (MAT,))
    return len(coplanar.flicker_hits([("chunk", mesh)], hidden_faces.GAP_M - 0.002, pieces=True))


def looks(skin: np.ndarray, torn: np.ndarray) -> tuple[float, float]:
    """The most of a piece's outline, as a share, in which an eye outside sees nothing but faces turned away, where the piece vanishes; and
    in which it sees the back of the skin before anything else."""
    tris = np.concatenate([skin, torn])
    px_m = max(0.2, float(np.ptp(tris.reshape(-1, 3), axis=0).max()) / LOOK_PIXELS)
    normal, is_skin = facing(tris), np.arange(len(tris)) < len(skin)

    def solid(some: np.ndarray, size: tuple[int, int]) -> int:
        some = some.reshape(size)  # a seam one pixel wide is the grid's
        return int((some[1:-1, 1:-1] & some[:-2, 1:-1] & some[2:, 1:-1] & some[1:-1, :-2] & some[1:-1, 2:]).sum())

    def look(way: np.ndarray) -> tuple[float, float]:
        flat, depth, size, _ = open_skin._seen_along(tris, way, px_m)
        side = open_skin._along(normal, way)
        front, back, inside = (open_skin._nearest(flat, depth, np.flatnonzero(some), size)[0] for some in (side < 0.0, side > 0.0, (side > 0.0) & is_skin))
        outline = max(int((np.isfinite(front) | np.isfinite(back)).sum()), 1)
        return solid(np.isfinite(back) & ~np.isfinite(front), size) / outline, solid(inside < front - 0.5, size) / outline

    with ThreadPoolExecutor(4) as pool:
        views = list(pool.map(look, open_skin.lattice(1)[::LOOK_EVERY]))
    return tuple(max(v[k] for v in views) for k in range(2))


def read_piece(path: Path) -> tuple[np.ndarray, np.ndarray]:
    """A built piece's skin and the torn metal that closes it."""
    skin, torn = [np.zeros((0, 3, 3))], [np.zeros((0, 3, 3))]
    for p in read_glb(path).primitives:
        (torn if p.material == TORN_SURFACE else skin).append(p.positions.astype(float)[p.indices.reshape(-1, 3)])
    return np.concatenate(skin), np.concatenate(torn)


def crossings(tris: np.ndarray, start: np.ndarray, way: np.ndarray) -> list[tuple[float, float]]:
    """Every face a ray meets: how far along, and the side it is met from (below 0: its front)."""
    out = []
    for (a, b, c), n in zip(tris, facing(tris), strict=True):
        slope = float(n @ way)
        if abs(slope) < 1e-9:
            continue
        t = float(n @ (a - start)) / slope
        p = start + t * way
        inside = all(float(np.cross(q - o, p - o) @ n) >= 0.0 for o, q in ((a, b), (b, c), (c, a)))
        if t > 0.0 and inside:
            out.append((t, slope))
    return sorted(out)


class ClosingTests(unittest.TestCase):
    def test_an_open_tube_is_watertight_once_closed(self) -> None:
        skin = tube()
        self.assertEqual(len(open_edges(skin)), 8, "four edges at each end")
        self.assertEqual(len(open_edges(np.concatenate([skin, close(skin)]))), 0)

    def test_from_inside_the_far_side_shows_its_front(self) -> None:
        skin = tube()
        start, way = np.array([0.3, 0.7, 0.0]), np.array([1.0, 0.01, 0.02])
        self.assertGreater(crossings(skin, start, way)[0][1], 0.0, "open: the skin is seen from behind, so it is not drawn")
        t, side = crossings(np.concatenate([skin, close(skin)]), start, way)[0]
        self.assertLess(side, 0.0)
        self.assertAlmostEqual(t, 20.0 - DEPTH - 0.3, delta=0.05, msg="the wall stands its depth in from the skin")

    def test_the_rim_faces_out_of_the_opening_and_its_teeth_stay_short(self) -> None:
        torn = close(tube())
        self.assertLess(float(np.abs(torn[..., :2]).max()), 20.0 + 1e-6, "nothing stands out past the sides")
        self.assertGreater(float(np.abs(torn[..., 2]).max()), 30.1, "the lip is jagged")
        self.assertLess(float(np.abs(torn[..., 2]).max()), 30.0 + DEPTH)
        volume = lambda t: float(np.einsum("ij,ij->", t[:, 0], np.cross(t[:, 1], t[:, 2]))) / 6.0  # noqa: E731
        shell = (40.0**2 - 37.0**2) * 60.0
        self.assertAlmostEqual(volume(np.concatenate([tube(), torn])) / shell, 1.0, delta=0.05, msg="every new face the right way round")

    def test_a_break_with_many_small_edges_has_teeth_as_large(self) -> None:
        turn = np.linspace(0.0, 2.0 * np.pi, 241)[:-1]
        ring = np.stack([20.0 * np.cos(turn), 20.0 * np.sin(turn), np.full(240, 30.0)], axis=1)
        a, b = ring, np.roll(ring, -1, axis=0)
        low = np.array([1.0, 1.0, -1.0])
        skin = np.concatenate([np.stack([a, a * low, b * low], axis=1), np.stack([a, b * low, b], axis=1)])
        torn = close(skin)
        self.assertEqual(len(open_edges(np.concatenate([skin, torn]))), 0)
        self.assertGreater(float(np.abs(torn[..., 2]).max()), 30.0 + 0.5 * DEPTH)

    def test_a_closed_part_is_left_alone(self) -> None:
        self.assertEqual(len(close(tris_of(box((10.0, 10.0, 10.0), MAT)))), 0)

    def test_an_opening_nobody_sees_costs_nothing(self) -> None:
        """A block with no bottom, sunk into a closed one."""
        block = tris_of(box((20.0, 20.0, 20.0), MAT))
        fitting = tris_of(box((10.0, 6.0, 10.0), MAT, center=(0.0, 12.0, 0.0)))
        chunk = np.concatenate([block, fitting[facing(fitting)[:, 1] > -0.5]])
        self.assertEqual(len(open_edges(chunk)), 4)
        self.assertEqual(len(close(chunk)), 0)

    def test_a_narrow_opening_gets_a_plate_and_no_wall(self) -> None:
        block = tris_of(box((3.0, 3.0, 20.0), MAT))
        chunk = block[facing(block)[:, 2] < 0.5]
        torn = close(chunk)
        self.assertEqual(len(torn), 4)
        self.assertEqual(len(open_edges(np.concatenate([chunk, torn]))), 0)

    def test_the_wall_runs_on_behind_a_hole_under_a_fitting(self) -> None:
        """A tube with a 10 m hole in its top, under a box without a bottom that covers it."""
        tris = tris_of(box((40.0, 40.0, 60.0), MAT))
        n = facing(tris)
        sides = tris[(np.abs(n[:, 2]) < 0.5) & (n[:, 1] < 0.5)]
        cut = [np.array(p) for p in (((-20, 30), (20, 30), (20, 5), (-20, 5)), ((-20, -5), (20, -5), (20, -30), (-20, -30)),
                                     ((-20, 5), (-5, 5), (-5, -5), (-20, -5)), ((5, 5), (20, 5), (20, -5), (5, -5)))]  # fmt: skip
        top = np.array([[(p[k][0], 20.0, p[k][1]) for k in t] for p in cut for t in ((0, 1, 2), (0, 2, 3))], dtype=float)
        cover = tris_of(box((14.0, 6.0, 14.0), MAT, center=(0.0, 22.0, 0.0)))
        chunk = np.concatenate([sides, top, cover[facing(cover)[:, 1] > -0.5]])
        hit = crossings(np.concatenate([chunk, close(chunk)]), np.array([0.4, 0.0, 0.7]), np.array([0.001, 1.0, 0.002]))[0]
        self.assertAlmostEqual(hit[0], 20.0 - DEPTH, delta=0.2)
        self.assertLess(hit[1], 0.0)

    def test_a_thin_plate_keeps_its_wall_inside_it(self) -> None:
        tris = tris_of(box((40.0, 1.0, 60.0), MAT))
        tris = tris[facing(tris)[:, 2] < 0.5]
        torn = close(tris)
        self.assertEqual(len(open_edges(np.concatenate([tris, torn]))), 0)
        self.assertLess(float(np.abs(torn[..., 1]).max()), 0.5 + 1e-6)

    def test_faces_that_meet_without_sharing_corners_are_not_an_opening(self) -> None:
        # The end of the tube shut by two halves whose common corners lie in the middle of the tube's edges.
        halves = [np.array([[x0, -20.0, 30.0], [x1, -20.0, 30.0], [x1, 20.0, 30.0], [x0, 20.0, 30.0]]) for x0, x1 in ((-20.0, 0.0), (0.0, 20.0))]
        cap = np.array([h[list(k)] for h in halves for k in ((0, 1, 2), (0, 2, 3))])
        self.assertEqual(len(open_edges(np.concatenate([tube(), cap]))), 4, "the far end only")

    def test_solids_that_touch_along_an_edge_close_apart(self) -> None:
        two = np.concatenate([tube(), tube() + np.array([40.0, 40.0, 0.0])])
        self.assertEqual(len(open_edges(np.concatenate([two, close(two)]))), 0)

    def test_a_wall_that_would_lie_in_another_face_moves_off_it(self) -> None:
        shelf = np.array([[-15.0, 20.0 - DEPTH, 20.0], [-15.0, 20.0 - DEPTH, -20.0], [15.0, 20.0 - DEPTH, 20.0]])
        self.assertGreater(facing(shelf[None])[0, 1] * -1.0, 0.9, "it faces down, as the wall under the tube's top does")
        chunk = np.concatenate([tube(), shelf[None]])
        self.assertEqual((flickers(chunk), flickers(np.concatenate([chunk, close(chunk)]))), (0, 0))

    def test_a_small_panel_in_the_open_gets_a_back(self) -> None:
        size = 0.4 * PANEL_DEPTHS * DEPTH
        corners = size * np.array([[-0.5, 0.0, 0.5], [0.5, 0.0, 0.5], [0.5, 0.0, -0.5], [-0.5, 0.0, -0.5]])
        panel = np.array([corners[[0, 1, 2]], corners[[0, 2, 3]]])
        torn = close(panel)
        self.assertEqual(len(torn), 2)
        np.testing.assert_allclose(facing(torn)[:, 1], -facing(panel)[:, 1])

    def test_the_same_chunk_closes_the_same_way_every_time(self) -> None:
        tris = tube().astype(np.float32)
        part = GlbPrimitive(tris.reshape(-1, 3), np.repeat(facing(tris), 3, axis=0), np.zeros((3 * len(tris), 2)), np.arange(3 * len(tris)), "hull")
        a, b = closing([part], DEPTH), closing([part], DEPTH)
        self.assertEqual(a.positions.tobytes() + a.indices.tobytes(), b.positions.tobytes() + b.indices.tobytes())
        self.assertEqual(a.material, TORN_SURFACE)
        self.assertEqual((float(a.uv[:, 0].min()), float(a.uv[:, 0].max())), (0.0, 1.0), "u tells the wall from the lip")

    def test_the_depth_follows_the_hulls_length(self) -> None:
        self.assertEqual([wall_depth(x) for x in (350.0, 500.0, 600.0, 750.0, 1000.0, 2400.0)], [1.0, 1.0, 1.2, 1.5, 2.0, 2.0])


class DoubledSkinTests(unittest.TestCase):
    def test_no_back_covers_a_skin_right_behind_it(self) -> None:
        """A body with a lining laid just over it, turned inward: seen from outside the lining has no face, and needs no back there."""
        body = tris_of(box((40.0, 40.0, 60.0), MAT))
        for apart in (0.0, 0.03, 0.15):
            lining = tris_of(box((40.0 + 2.0 * apart, 40.0 + 2.0 * apart, 60.0), MAT))
            lining = lining[facing(lining)[:, 0] > 0.5][:, ::-1]
            torn = close(np.concatenate([body, lining]))
            on = torn[facing(torn)[:, 0] > 0.5] if len(torn) else torn
            self.assertEqual(len(on), 0, f"{apart} m apart")

    def test_the_wall_of_a_lining_does_not_come_out_through_the_skin(self) -> None:
        """A tube with a lining half a meter in, turned inward: the lining's own wall would stand outside the tube."""
        tris = tris_of(box((39.0, 39.0, 60.0), MAT))
        lining = tris[np.abs(facing(tris)[:, 2]) < 0.5][:, ::-1]
        torn = close(np.concatenate([tube(), lining]))
        self.assertLess(float(np.abs(torn.mean(axis=1)[:, :2]).max()), 20.0 + 1e-6)


class PieceTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls._tmp.cleanup)
        cls.dir = Path(cls._tmp.name) / ctc.ASSET_ID
        cls.dir.mkdir()
        ctc.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))

    def check_hull(self, folder: Path) -> None:
        chunks = json.loads((folder / "hardpoints.json").read_text(encoding="utf-8"))["chunks"]
        skins = torns = 0
        for name in chunk_pieces.files(chunks):
            path = folder / name
            skin, torn = read_piece(path)
            skins, torns = skins + len(skin), torns + len(torn)
            if len(open_edges(skin)):
                gone, backs = looks(skin, torn)
                self.assertLess(gone, OPEN_SHARE, f"{path.name} vanishes from some side")
                self.assertLess(backs, OPEN_SHARE, f"{path.name} shows the back of its skin")
            if not len(torn):
                continue
            self.assertEqual(len(unfit(torn, skin)), 0, f"{path.name}: a new face lies in the plane of the skin's")
            self.assertIn("force_disable_compression=true", Path(f"{path}.import").read_text(encoding="utf-8"), "the torn edges keep to the skin's exactly")
        if torns > SMALL_HULL:
            self.assertLessEqual((skins + torns) / skins, MOST_TRIANGLES, folder.name)

    def test_the_test_hulls_pieces_are_closed(self) -> None:
        self.check_hull(self.dir)

    def test_every_built_capitals_pieces_are_closed(self) -> None:
        for name in chunk_pieces.hulls():
            if (BUILT / name / "hardpoints.json").is_file():
                with self.subTest(name):
                    self.check_hull(BUILT / name)

    def test_the_pieces_step_alone_gives_the_bakes_files(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            again = Path(tmp) / ctc.ASSET_ID
            shutil.copytree(self.dir, again)
            counts = chunk_pieces.redo(again)
            self.assertGreater(sum(torn for _, torn in counts.values()), 0)
            for path in sorted(self.dir.iterdir()):
                self.assertEqual(path.read_bytes(), (again / path.name).read_bytes(), path.name)

    def test_the_ancients_pieces_stay_as_they_are(self) -> None:
        for name, torn in (("ea_omega", True), ("ea_asimov", True), ("raider_strike_carrier", True), ("vorlon_destroyer", False),
                           ("shadow_battlecrab", False), ("shadow_battlecrab_2000", False), ("shadow_scout", False)):  # fmt: skip
            self.assertEqual(chunk_pieces.torn_metal(name), torn, name)


if __name__ == "__main__":
    unittest.main()
