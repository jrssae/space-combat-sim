"""The generic hull harness's negative controls (M10-T99; docs/howto-capital-ship.md, section 7), on a small made-up hull: a spine
with a ring, an open frame and a round tube on it. The reference against itself must pass; a solid box, a stack of boxes and a slab
in each shaped piece's place must fail the fill check by ``CONTROL_MARGIN``, and a group moved off the hull must be found floating.
Then the whole region score: the reference as its own build passes, a build of boxes fails."""

from __future__ import annotations

import contextlib
import io
import unittest

import numpy as np

from tools.refview import hull_controls as hc
from tools.refview import hull_score as hs


def bar(lo: tuple[float, float, float], hi: tuple[float, float, float]) -> np.ndarray:
    return hs.box_triangles(np.asarray(lo, float), np.asarray(hi, float))


def ring(r_mid: float = 10.0, r_tube: float = 2.0, z: float = 0.0, n: int = 48, m: int = 12) -> np.ndarray:
    """A torus round the z axis at ``z``: a piece of round section a box cannot stand in for."""
    u, v = np.linspace(0, 2 * np.pi, n, endpoint=False), np.linspace(0, 2 * np.pi, m, endpoint=False)
    p = np.array([[((r_mid + r_tube * np.cos(b)) * np.cos(a), (r_mid + r_tube * np.cos(b)) * np.sin(a), z + r_tube * np.sin(b)) for b in v]
                  for a in u])
    out = []
    for i in range(n):
        for j in range(m):
            a, b, c, d = p[i, j], p[(i + 1) % n, j], p[(i + 1) % n, (j + 1) % m], p[i, (j + 1) % m]
            out += [(a, b, c), (a, c, d)]
    return np.array(out)


def frame(at: tuple[float, float, float] = (12.0, -10.0, 40.0), side: float = 20.0, length: float = 40.0, w: float = 1.5) -> np.ndarray:
    """An open square frame: four bars along its length and a square of bars at each end (a truss bay)."""
    x0, y0, z0 = at
    bars = [bar((x0 + x, y0 + y, z0), (x0 + x + w, y0 + y + w, z0 + length)) for x in (0.0, side - w) for y in (0.0, side - w)]
    for z in (z0, z0 + length - w):
        bars += [bar((x0, y0, z), (x0 + side, y0 + w, z + w)), bar((x0, y0 + side - w, z), (x0 + side, y0 + side, z + w)),
                 bar((x0, y0, z), (x0 + w, y0 + side, z + w)), bar((x0 + side - w, y0, z), (x0 + side, y0 + side, z + w))]
    return np.concatenate(bars)


def tube(r: float = 8.0, z0: float = -80.0, length: float = 30.0, n: int = 32) -> np.ndarray:
    """An open round tube along z (an engine can)."""
    a = np.linspace(0, 2 * np.pi, n + 1)
    out = []
    for i in range(n):
        p0, p1 = (r * np.cos(a[i]), r * np.sin(a[i])), (r * np.cos(a[i + 1]), r * np.sin(a[i + 1]))
        q = [(p0[0], p0[1], z0), (p1[0], p1[1], z0), (p1[0], p1[1], z0 + length), (p0[0], p0[1], z0 + length)]
        out += [(q[0], q[1], q[2]), (q[0], q[2], q[3])]
    return np.array(out, float)


def box_of(tris: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    pts = tris.reshape(-1, 3)
    return pts.min(0), pts.max(0)


SPINE = bar((-3.0, -3.0, -90.0), (3.0, 3.0, 90.0))
PIECES = {1: ring(), 2: frame(), 3: tube()}


class FillControlTests(unittest.TestCase):
    def test_each_shaped_piece_passes_as_itself_and_every_stand_in_fails_by_the_margin(self) -> None:
        for pid, piece in PIECES.items():
            lo, hi = box_of(piece)
            scores = hc.fill_controls(piece, lo, hi)
            with self.subTest(piece=pid):
                self.assertEqual([s.name for s in scores], ["reference", "solid box", "box stack", "slab"])
                self.assertTrue(all(s.ok for s in scores), hc.report(scores))
                self.assertEqual(scores[0].score, 1.0)
                for s in scores[1:]:
                    self.assertLessEqual(s.score, hs.SHELL_IOU - hc.CONTROL_MARGIN, f"{s.name} only just fails: {s.score}")

    def test_a_control_that_only_just_fails_is_reported_broken(self) -> None:
        """The Omega's lesson: a box at 0.599 against 0.6 proves little, so it does not count as a control that works."""
        piece = bar((0.0, 0.0, 0.0), (10.0, 10.0, 30.0))
        lo, hi = box_of(piece)
        box = next(s for s in hc.fill_controls(piece, lo, hi) if s.name == "solid box")
        self.assertGreater(box.score, hs.SHELL_IOU - hc.CONTROL_MARGIN)
        self.assertFalse(box.ok, "a box-shaped piece is not worth shaping: its own box passes")

    def test_the_stack_hugs_the_piece_slice_by_slice(self) -> None:
        piece = tube()
        lo, hi = box_of(piece)
        stack = hc.box_stack(piece, lo, hi, axis=0)
        self.assertEqual(len(stack), 3 * 12, "three closed boxes")
        np.testing.assert_allclose(box_of(stack)[0], lo, atol=0.2)
        np.testing.assert_allclose(box_of(stack)[1], hi, atol=0.2)

    def test_the_slab_is_thin_across_the_shortest_side(self) -> None:
        s = hc.slab(np.zeros(3), np.array([40.0, 10.0, 20.0])).reshape(-1, 3)
        self.assertAlmostEqual(float(np.ptp(s[:, 1])), 2.0, msg="a fifth of the 10 m side")
        self.assertAlmostEqual(float(s[:, 1].min()), 4.0, msg="in its middle")
        self.assertAlmostEqual(float(np.ptp(s[:, 0])), 40.0)


class FloatingControlTests(unittest.TestCase):
    def test_a_group_moved_off_the_hull_is_found_floating(self) -> None:
        fin = bar((3.0, -1.0, 0.0), (15.0, 1.0, 10.0))
        scores = hc.floating_control(SPINE, fin)
        self.assertTrue(all(s.ok for s in scores), hc.report(scores))
        self.assertEqual(scores[0].score, 0.0, "seated on the spine it is one hull")
        self.assertGreaterEqual(scores[1].score, 0.05 + hc.FLOAT_MARGIN_M)


def spec_for(cams: list[dict]) -> dict:
    pieces = [dict(id=pid, region="mid", lo=box_of(t)[0].tolist(), hi=box_of(t)[1].tolist(), build="MODEL") for pid, t in PIECES.items()]
    pieces.append(dict(id=0, region="structure", lo=box_of(SPINE)[0].tolist(), hi=box_of(SPINE)[1].tolist(), build="MODEL"))
    return {"pieces": pieces, "harness": {"regions": {"mid": {"piece_regions": ["mid"], "cameras": cams, "strict_min": 0.7}}}}


class RegionScoreTests(unittest.TestCase):
    """The whole score on the made-up hull, at a small camera size so it stays quick."""

    CAMS = [dict(name="side", az=90.0, el=0.0, centre=[0.0, 0.0, 0.0], view_m=200.0, pass_max=0.05),
            dict(name="quarter", az=35.0, el=-20.0, centre=[0.0, 0.0, 0.0], view_m=200.0, pass_max=0.05)]

    def setUp(self) -> None:
        self.ref = np.concatenate([SPINE, *PIECES.values()])
        self.comp = np.concatenate([np.zeros(len(SPINE), int)] + [np.full(len(t), pid) for pid, t in PIECES.items()])
        self._render = hs.render
        hs.render = lambda rasterize, tris, cam, px=700: self._render(rasterize, tris, cam, px=160)

    def tearDown(self) -> None:
        hs.render = self._render

    def score(self, build: np.ndarray, own: dict[int, np.ndarray], cams: list[dict] | None = None, **harness: float) -> tuple[bool, dict]:
        spec = spec_for(self.CAMS if cams is None else cams)
        spec["harness"].update(harness)
        with contextlib.redirect_stdout(io.StringIO()):
            return hs.score_regions(spec, self.ref, self.comp, build, set(PIECES), own, np.array([], int))

    def test_the_reference_scored_against_itself_passes(self) -> None:
        ok, report = self.score(self.ref, dict(PIECES))
        self.assertTrue(ok, report)
        self.assertEqual(report["mid"]["fill"], 1.0)
        self.assertTrue(all(r["box_fails"] for r in report["mid"]["fill_pieces"]), "every shaped piece's own box fails")

    def test_a_smaller_hulls_spec_sets_its_own_tolerances(self) -> None:
        """A build standing 1.2 m behind the reference, seen side on, passes at the 1.7 km hull's 1.5 m and fails at a spec's own
        0.5 m."""
        off = np.array([1.2, 0.0, 0.0])  # along the side camera's view: the outline stays, only the depth moves
        moved, own = self.ref + off, {pid: t + off for pid, t in PIECES.items()}
        cams = lambda report: max(c["total"] for c in report["mid"]["cameras"])  # noqa: E731
        side = self.CAMS[:1]
        _, loose = self.score(moved, own, side, strict_m=1.5)
        _, tight = self.score(moved, own, side, tol_m=0.5, strict_m=0.5)
        self.assertLessEqual(cams(loose), 0.05)
        self.assertGreater(cams(tight), 0.05, "the depth tolerance is the spec's")
        self.assertEqual(loose["mid"]["strict_model"], 1.0)
        self.assertLess(tight["mid"]["strict_model"], 0.5, "and so is the strict share's reach")

    def test_a_build_of_boxes_fails(self) -> None:
        boxes = {pid: hc.solid_box(*box_of(t)) for pid, t in PIECES.items()}
        ok, report = self.score(np.concatenate([SPINE, *boxes.values()]), boxes)
        self.assertFalse(ok)
        self.assertEqual(report["mid"]["fill"], 0.0, report["mid"]["fill_pieces"])


if __name__ == "__main__":
    unittest.main()
