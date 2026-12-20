"""What the Brakiri Avioki wears over its base coat (docs/assets-capital/ships/brakiri_avioki.md): the brick courses, the yellow bands, the
emblem and the lit windows. All of it is drawn here as distances on the hull; nothing is copied from a picture.

* **Courses** (:class:`Bricks`): staggered courses of plates, each a shade of its own. They lie level round the bow and the fins, run
  along the spine, the rails, the struts and the pods, and follow the ring hull's outline out along the wings, so they turn every corner
  without a break (:func:`chart_of`).
* **Bands**: one near the upper fin's tip, two near the lower one's, one round each pod's waist.
* **Emblem**: a dark disc on the upper band with our own drawing of the Brakiri mark, a square loop whose top is doubled, its whole side
  towards the bow on both flanks.
* **Windows**: loose clusters of lit panes sitting in the courses.

Frame: the Avioki's own (x to starboard, y up, z aft; meters).
"""

from __future__ import annotations

import functools
from collections.abc import Callable, Sequence
from dataclasses import dataclass, replace

import numpy as np

from ..core.portable_math import hypot
from ..core.seams import Feature, Relief, SeamLayout, _keyed_hash, _smooth
from ..core.textures import Marking
from . import brakiri_avioki_source as source

Cover = Callable[[np.ndarray, np.ndarray], np.ndarray]
Chart = tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]  # along a course, across the courses, the meters a step across is, the chart's key
CHUNK = 200_000  # points a polyline's distance is taken for at once


@dataclass(frozen=True)
class Courses:
    """How the bricks are drawn: their length and width (m), the shade change from brick to brick (``tone``), the share painted in
    the second olive (``second``), and how dark (of the style's line)
    and wide (m) a joint is; ``panel`` is how dark the long lines between the big panels are."""

    long_m: float = 28.0
    wide_m: float = 6.0
    tone: float = 0.25
    second: float = 0.25
    sheen: float = 0.05
    joint: float = 0.45
    joint_m: float = 0.9
    panel: float = 0.9


# --- where a point lies in the courses ----------------------------------------------------------------------------------------------
def _nearest(points: np.ndarray, line: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Each point's place along a polyline, its distance from it and on which side of it it lies (+1 to the left of its way)."""
    start, step = line[:-1], np.diff(line, axis=0)
    size = np.sqrt((step**2).sum(axis=1))
    run = np.concatenate([[0.0], np.cumsum(size)])
    along, away, side = np.empty(len(points)), np.empty(len(points)), np.empty(len(points))
    for k in range(0, len(points), CHUNK):
        q = points[k : k + CHUNK].astype(np.float32)
        best = np.full(len(q), np.inf, dtype=np.float32)
        at, hand = np.zeros(len(q), dtype=np.float32), np.ones(len(q), dtype=np.float32)
        for s, d, m, r in zip(start.astype(np.float32), step.astype(np.float32), size.astype(np.float32), run[:-1].astype(np.float32), strict=True):
            if m < 1e-6:
                continue
            dx, dy = q[:, 0] - s[0], q[:, 1] - s[1]
            t = np.clip((dx * d[0] + dy * d[1]) / (m * m), 0.0, 1.0)
            off = (dx - t * d[0]) ** 2 + (dy - t * d[1]) ** 2
            near = off < best
            best = np.where(near, off, best)
            at = np.where(near, r + t * m, at)
            hand = np.where(near, np.where(d[0] * dy - d[1] * dx >= 0.0, 1.0, -1.0), hand)
        along[k : k + CHUNK], away[k : k + CHUNK], side[k : k + CHUNK] = at, np.sqrt(best), hand
    return along, away, side


def _outline_at(y: float) -> float:
    """How far along the ring hull's outline the fin at height ``y`` starts: the fins' courses go on from there."""
    line = source.line("ring_outer")
    run = np.concatenate([[0.0], np.cumsum(np.sqrt((np.diff(line, axis=0) ** 2).sum(axis=1)))])
    own = np.flatnonzero(line[:, 0] < 40.0)
    return float(run[own[np.argmin(np.abs(line[own, 1] - y))]])


def _outline_x(x: float) -> float:
    """How far along the ring hull's outline its roof is ``x`` from the middle."""
    line = source.line("ring_outer")
    run = np.concatenate([[0.0], np.cumsum(np.sqrt((np.diff(line, axis=0) ** 2).sum(axis=1)))])
    own = np.flatnonzero(line[:, 1] > 220.0)
    return float(run[own[np.argmin(np.abs(line[own, 0] - x))]])


def _tube(p: np.ndarray, line: np.ndarray, radius: float) -> Chart:
    """Courses along a tube whose middle follows (x, y, z) points by z; they join two by two where it narrows."""
    x, y, z = np.abs(p[:, 0]), p[:, 1], p[:, 2]
    dx, dy = x - np.interp(z, line[:, 2], line[:, 0]), y - np.interp(z, line[:, 2], line[:, 1])
    turn = np.arctan2(dx, dy)
    scale = np.maximum(hypot(dx, dy) / radius, 0.03)
    joined = np.clip(np.ceil(np.log2(0.5 / scale)), 0.0, 4.0)
    return z, turn * radius, scale, joined.astype(np.int64)


STRUT_FROM_M = 200.0  # the struts' middle line starts this far aft, inside the bow, so the bow's courses run on into both


def _strut(p: np.ndarray, n: np.ndarray) -> Chart:
    """Courses along a strut, which sweeps out and aft from the bow's foot: side by side over its top and its underside, by its middle
    line seen from above, and level on its flanks, as the bow's are."""
    flat = np.concatenate([[[0.0, STRUT_FROM_M], [0.0, 300.0]], source.line("strut")[:, [0, 2]], [[268.0, 596.0], [290.0, 640.0]]])
    along, away, side = _nearest(np.column_stack([np.abs(p[:, 0]), p[:, 2]]), flat)
    roof = np.abs(n[:, 1]) > hypot(n[:, 0], n[:, 2])
    return STRUT_FROM_M + along, np.where(roof, -side * away, p[:, 1]), np.ones(len(p)), roof.astype(np.int64) + 2 * (roof & (n[:, 1] > 0.0))


def _wrap(key: str, p: np.ndarray) -> np.ndarray:
    """How a level course goes round an upright part's edges: its way is z less this share of how far the surface has come in from the
    flank (:func:`_half_width`). It is 1 at the front edge and -1 at a fin's back edge, so a course goes on round both, and 0 where the
    part joins the hull behind or below."""
    if key == "bow":
        return 1.0 - _smooth(np.clip((p[:, 2] - 30.0) / 130.0, 0.0, 1.0))
    lead, trail = source.line("fin_lead"), source.line("fin_trail")
    fore, aft = np.interp(p[:, 1], lead[:, 0], lead[:, 1]), np.interp(p[:, 1], trail[:, 0], trail[:, 1])
    root = FIN_ROOTS_Y[0] if key == "fin_top" else FIN_ROOTS_Y[1]
    return np.clip(1.0 - 2.0 * (p[:, 2] - fore) / (aft - fore), -1.0, 1.0) * _smooth(np.clip(np.abs(p[:, 1] - root) / 60.0, 0.0, 1.0))


@functools.lru_cache(maxsize=4)
def _widths(key: str) -> tuple[np.ndarray, np.ndarray]:
    """Heights on an upright part and how far out its flanks stand there."""
    corners = source.hull()[..., :3].reshape(-1, 3)
    ahead = corners[:, 2] < 150.0
    own = corners[ahead if key == "bow" else ~ahead & (np.abs(corners[:, 0]) < 60.0)]
    at = np.arange(-660.0, 680.0, 20.0)
    wide = np.array([np.abs(own[np.abs(own[:, 1] - y) < 20.0, 0]).max(initial=0.0) for y in at])
    return at, wide


def _half_width(key: str, y: np.ndarray) -> np.ndarray:
    return np.interp(y, *_widths(key))


def _level(key: str, p: np.ndarray, n: np.ndarray, shift: float = 0.0) -> Chart:
    """Level courses round an upright part, without a break at its front and back edges, and fore and aft over its flat top and foot."""
    x = np.abs(p[:, 0])
    roof = np.abs(n[:, 1]) > np.maximum(np.abs(n[:, 0]), np.abs(n[:, 2]))
    along = np.where(roof, p[:, 2], p[:, 2] + _wrap(key, p) * (x - _half_width(key, p[:, 1])))
    return along, np.where(roof, x, p[:, 1] + shift), np.ones(len(p)), roof.astype(np.int64) + 2 * (roof & (n[:, 1] > 0.0))


def _stretch(key: str, p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """How fast a level course's way runs over the surface: slower where it turns an edge, so the joints there keep their width."""
    if key not in ("bow", "fin_top", "fin_keel"):
        return np.ones(len(p))
    gx = _wrap(key, p) * np.sign(p[:, 0])
    on = gx * n[:, 0] + n[:, 2]
    return np.clip(np.sqrt(np.maximum(gx * gx + 1.0 - on * on, 0.0)), 0.15, 1.0)


RIM_FACING = 0.75  # the ring hull's sides that face ahead or aft more than this wear courses of their own
FIN_ROOTS_Y = (300.0, -40.0)  # where the fins' own courses start


def _ring(p: np.ndarray, n: np.ndarray) -> Chart:
    """Courses fore and aft round the ring hull and out along the wings, by the outline of both; the ring's inside by its own."""
    q = np.column_stack([np.abs(p[:, 0]), p[:, 1]])
    along, away, _ = _nearest(q, source.line("ring_outer"))
    within = hypot(q[:, 0] / 84.0, (q[:, 1] - 138.0) / 126.0) < 1.0
    own = within & (n[:, 0] * p[:, 0] + n[:, 1] * (p[:, 1] - 138.0) < 0.0)
    if own.any():
        a, _, _ = _nearest(q[own], source.line("ring_inner"))
        along[own] = a
    rim = np.abs(n[:, 2]) > RIM_FACING
    z = np.where(rim, away + 1000.0 * np.sign(n[:, 2]), p[:, 2])
    # The roof dips between the rails, where the outline folds in on itself: plain courses fore and aft there, on from the outline's.
    roof = ~own & (q[:, 0] < ROOF_M) & (p[:, 1] > 220.0)
    along = np.where(roof, _outline_x(ROOF_M) + np.sign(_outline_x(0.0) - _outline_x(ROOF_M)) * (ROOF_M - q[:, 0]), along)
    z = np.where(roof & rim, p[:, 1] + 1000.0 * np.sign(n[:, 2]), z)
    edge = rim & (q[:, 0] > 105.0)  # the wings' blunt front and back: level courses
    z, along = np.where(edge, q[:, 0] + 2000.0 * np.sign(n[:, 2]), z), np.where(edge, p[:, 1] + 3000.0, along)
    return z, along, np.ones(len(p)), own.astype(np.int64) + 2 * rim


SPINE_R, RAIL_R, POD_R = 48.0, 11.0, 26.0
ROOF_M = 72.0  # how far out from the middle the ring hull's roof dips between the rails


def chart_of(key: str, p: np.ndarray, n: np.ndarray) -> Chart:
    """Where each point of a module lies in its courses."""
    if key in ("spine", "reactor"):
        return _tube(p, np.array([[0.0, 137.7, 0.0], [0.0, 137.5, 780.0], [0.0, 131.5, 1000.0]]), SPINE_R)
    if key == "rail_r":
        return _tube(p, source.line("rail"), RAIL_R)
    if key == "pod_r":
        along, across, scale, joined = _tube(p, source.line("pod"), POD_R)
        back = np.abs(n[:, 2]) > 0.85
        return np.where(back, 3000.0 + p[:, 0], along), np.where(back, p[:, 1], across), np.where(back, 1.0, scale), np.where(back, 9, joined)
    if key == "strut_r":
        return _strut(p, n)
    if key in ("ring", "wing_r"):
        return _ring(p, n)
    if key in ("fin_top", "fin_keel"):
        at = 303.0 if key == "fin_top" else -42.0
        return _level(key, p, n, _outline_at(at) - at)
    return _level(key, p, n)


@dataclass(frozen=True)
class Bricks(Feature):
    """Staggered courses of plates: a joint round each, its own shade and sheen."""

    key: str = "bow"
    courses: Courses = Courses()
    shades: bool = False  # the shades alone (level 3) or the joints alone (level 2)

    def _paint_all(self, p: np.ndarray, n: np.ndarray, line_m: float, depth_m: float, out: Relief, ok: np.ndarray) -> None:
        brick, edge = bricks(self.key, p, n, self.courses)
        c = self.courses
        if self.shades:
            inside = np.clip(edge / SHADE_FADE_M, 0.0, 1.0) * calm(self.key, p, n)
            tone = c.tone + (BAND_TONE - c.tone) * _banded(self.key, p)
            out.tint *= 1.0 + inside * tone * (2.0 * _keyed_hash(brick, 401) - 1.0)
            out.rough += c.sheen * (2.0 * _keyed_hash(brick, 607) - 1.0)
            return
        s = _smooth(1.0 - edge / (0.5 * c.joint_m)) * calm(self.key, p, n)
        out.height -= depth_m * self.depth * s
        out.line[:] = np.maximum(out.line, self.dark * s)
        if c.panel > 0.0 and self.key in PANELED:
            out.line[:] = np.maximum(out.line, c.panel * panel_lines(self.key, p, n, c) * calm(self.key, p, n) * (1.0 - _banded(self.key, p)))


PANELED = ("bow", "spine", "strut_r", "ring", "fin_top", "fin_keel", "wing_r")
PANEL_M, PANEL_LINE_M, PANEL_SHARE = (170.0, 48.0), 1.1, 0.4  # the big panels: eight courses high; how wide their lines are, and how many show
BAND_TONE = 0.07  # the yellow bands stay evener than the plates
SHADE_FADE_M = 1.6  # a brick's own shade fades in over this much from its edge, so no brick has a hard outline
CALM_M, CALM_FACING = 14.0, 0.2  # how wide the plain strip is where the courses change their way, in meters and in the normal's lean


def calm(key: str, p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """0 where courses change their way (round the fins' roots, where the ring hull's sides turn to face ahead or aft, where flanks turn
    into a roof or a foot, round the pods' backs), 1 well off it: the courses fade out there and no patch of them shows an edge."""
    up = np.abs(n[:, 1])
    if key in ("bow", "fin_top", "fin_keel"):
        turn = np.abs(up - np.maximum(np.abs(n[:, 0]), np.abs(n[:, 2]))) / 0.15
    elif key == "strut_r":
        turn = np.abs(up - hypot(n[:, 0], n[:, 2])) / 0.15
    elif key == "pod_r":
        turn = np.abs(np.abs(n[:, 2]) - 0.85) / 0.06
    else:
        turn = np.ones(len(p))
    turn = _smooth(np.clip(turn, 0.0, 1.0))
    if key not in ("ring", "wing_r", "fin_top", "fin_keel"):
        return turn
    flank = np.clip((np.abs(n[:, 0]) - 0.6) / 0.25, 0.0, 1.0)  # on the flanks the fins' courses go on from the ring's
    root = np.minimum(np.abs(p[:, 1] - FIN_ROOTS_Y[0]), np.abs(p[:, 1] - FIN_ROOTS_Y[1])) / CALM_M
    out = np.where(np.abs(p[:, 0]) < 60.0, np.maximum(flank, np.clip(root, 0.0, 1.0)), 1.0)
    if key in ("ring", "wing_r"):
        out = np.minimum(out, np.clip(np.abs(np.abs(n[:, 2]) - RIM_FACING) / CALM_FACING, 0.0, 1.0))
    return np.minimum(_smooth(out), turn)


def panel_lines(key: str, p: np.ndarray, n: np.ndarray, courses: Courses) -> np.ndarray:
    """The few long lines between big panels, 0..1: round some of the cells of a much coarser set of courses."""
    cell, edge = bricks(key, p, n, replace(courses, long_m=PANEL_M[0], wide_m=PANEL_M[1]))
    return _smooth(np.clip(1.0 - edge / (0.5 * PANEL_LINE_M), 0.0, 1.0)) * (_keyed_hash(cell, 809) < PANEL_SHARE)


def _banded(key: str, p: np.ndarray) -> np.ndarray:
    """1 on a yellow band, 0 off it."""
    places = {"fin_top": (1, TOP_BANDS), "fin_keel": (1, KEEL_BANDS), "pod_r": (2, POD_BANDS)}.get(key)
    return np.zeros(len(p)) if places is None else bands(*places)(p, p)


SMALLER = {"rail_r": 0.6, "pod_r": 0.6}  # the bricks' size on the slimmer parts


def bricks(key: str, p: np.ndarray, n: np.ndarray, courses: Courses) -> tuple[np.ndarray, np.ndarray]:
    """The brick each point lies on and its distance to the brick's nearest edge (m)."""
    size = SMALLER.get(key, 1.0)
    along, across, scale, chart = chart_of(key, p, n)
    wide = size * courses.wide_m * np.where(chart < 5, 2.0 ** np.where(key in ("spine", "reactor", "rail_r", "pod_r"), chart, 0), 1.0)
    long_m = size * courses.long_m
    row = np.floor(across / wide).astype(np.int64)
    rowed = (row + 4096) * 16 + chart
    start = _keyed_hash(rowed, 71) * long_m  # every course starts at a place of its own
    cell = np.floor((along + start) / long_m).astype(np.int64)
    key_ = rowed * 65536 + cell + 1024
    inside = along + start - cell * long_m
    at = (0.3 + 0.4 * _keyed_hash(key_, 73)) * long_m  # each length is cut in two at a place of its own
    first = inside < at
    ends = np.where(first, np.minimum(inside, at - inside), np.minimum(inside - at, long_m - inside))
    ends = ends / _stretch(key, p, n)
    v = across - row * wide
    return key_ * 2 + first, np.minimum(ends, np.minimum(v, wide - v) * scale)


JOINT_DEPTH = 0.2  # of the baker's seam: the courses are painted on, hardly cut


def layout(key: str, courses: Courses) -> SeamLayout:
    """The courses a module is drawn with."""
    return SeamLayout.of([Bricks(level=2, dark=courses.joint, depth=JOINT_DEPTH, key=key, courses=courses),
                          Bricks(level=3, key=key, courses=courses, shades=True, depth=0.0, dark=0.0)])


# --- covers: how much of a paint lies on each point, 0..1 ---------------------------------------------------------------------------
def second_olive(key: str, courses: Courses, bare: Cover | None = None) -> Cover:
    """The bricks painted in the second olive, some of them thinly; none where ``bare`` covers."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        brick, edge = bricks(key, p, n, courses)
        out = np.where(_keyed_hash(brick, 211) < courses.second, 0.6 * _keyed_hash(brick, 223), 0.0) * np.clip(edge / SHADE_FADE_M, 0.0, 1.0) * calm(key, p, n)
        return out if bare is None else out * (1.0 - bare(p, n))

    return cover


def _soft(inside_m: np.ndarray, soft_m: float = 0.8) -> np.ndarray:
    """1 where ``inside_m`` is above zero, over an edge three texels wide: narrower, a slanting edge shows its texels as steps."""
    return np.clip(0.5 + inside_m / (2.0 * soft_m), 0.0, 1.0)


# The bands, as heights on the fins and z on the pods. The fins' are on course joints.
TOP_BANDS, KEEL_BANDS, POD_BANDS = ((478.0, 598.0),), ((-492.0, -426.0), (-588.0, -534.0)), ((640.0, 678.0),)


def bands(axis: int, places: Sequence[tuple[float, float]]) -> Cover:
    return lambda p, n: np.max([_soft(np.minimum(p[:, axis] - lo, hi - p[:, axis])) for lo, hi in places], axis=0)


EMBLEM_Y, EMBLEM_R = 538.0, 48.0
# The mark's line in the disc (its radius 1; x towards the bow, y up) and half its width.
MARK = ((-0.46, 0.5), (0.36, 0.5), (0.5, 0.36), (0.5, -0.36), (0.34, -0.52), (-0.32, -0.52), (-0.46, -0.38), (-0.46, 0.2), (0.22, 0.2))
MARK_HALF = 0.07


def emblem_z() -> float:
    """The middle of the upper fin at the emblem's height."""
    lead, trail = source.line("fin_lead"), source.line("fin_trail")
    top = lead[:, 0] > 0.0
    return 0.5 * float(np.interp(EMBLEM_Y, lead[top, 0], lead[top, 1]) + np.interp(EMBLEM_Y, trail[top, 0], trail[top, 1]))


def emblem(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The mark, our own drawing: a dark disc, and left out of it one line that runs from the open end of the top bar round the bow's
    side and the foot, up the short side behind and back under the top bar."""
    at = np.column_stack([(emblem_z() - p[:, 2]) / EMBLEM_R, (p[:, 1] - EMBLEM_Y) / EMBLEM_R])
    away = np.full(len(at), np.inf)
    for start, end in zip(MARK[:-1], MARK[1:], strict=True):
        a, way = np.asarray(start), np.asarray(end) - np.asarray(start)
        t = np.clip(((at - a) @ way) / (way @ way), 0.0, 1.0)
        off = at - a - t[:, None] * way
        away = np.minimum(away, hypot(off[:, 0], off[:, 1]))
    return _soft(EMBLEM_R * (1.0 - hypot(at[:, 0], at[:, 1]))) * (1.0 - _soft(EMBLEM_R * (MARK_HALF - away))) * (np.abs(n[:, 0]) > 0.6)


# --- the windows ---------------------------------------------------------------------------------------------------------------------
WINDOW_PITCH_M = (14.0, 12.0)  # along the hull and up it: a pane in every second course
@dataclass(frozen=True)
class Cluster:
    """Lit panes scattered on a flank: the middle and the reach (z, y; m), how many, the share of them standing alone, in pairs and in
    threes, and whether they spread evenly or gather towards the middle."""

    at: tuple[float, float]
    reach: tuple[float, float]
    panes: int
    runs: tuple[float, float, float] = (0.35, 0.4, 0.25)
    even: bool = False


ALONE = (0.6, 0.34, 0.06)
# Read off 02.jpg and Pasted image (4): loose singles and pairs over most of the bow, short runs on the spine.
CLUSTERS: dict[str, tuple[Cluster, ...]] = {
    "bow": (Cluster((112.0, 138.0), (92.0, 88.0), 24, ALONE, True), Cluster((128.0, 172.0), (48.0, 24.0), 6, ALONE)),
    "spine": (Cluster((420.0, 141.0), (112.0, 20.0), 16), Cluster((552.0, 138.0), (54.0, 20.0), 6)),
    "ring": (Cluster((770.0, 196.0), (74.0, 48.0), 13), Cluster((800.0, 128.0), (56.0, 26.0), 5)),
    "fin_top": (Cluster((800.0, 356.0), (60.0, 36.0), 9), Cluster((784.0, 424.0), (50.0, 36.0), 8)),
    "fin_keel": (Cluster((800.0, -98.0), (58.0, 34.0), 7), Cluster((808.0, -190.0), (50.0, 52.0), 11), Cluster((800.0, -300.0), (46.0, 56.0), 9),
                 Cluster((806.0, -384.0), (36.0, 26.0), 3)),
}  # fmt: skip


def window_cells(key: str, seed: int) -> tuple[tuple[int, int], ...]:
    """The lit panes of one flank: singles and short runs in the courses. No run touches the next in its own course, and an even
    cluster's keep clear of each other's corners too, so they never close up to a block."""
    rng = np.random.default_rng(seed)
    cells: set[tuple[int, int]] = set()
    for c in CLUSTERS[key]:
        count = 0
        for _ in range(60 * c.panes):
            if count >= c.panes:
                break
            if c.even:
                dz, dy = c.reach[0] * rng.uniform(-1.0, 1.0), c.reach[1] * rng.uniform(-1.0, 1.0)
            else:
                dz, dy = 0.5 * c.reach[0] * rng.standard_normal(), 0.5 * c.reach[1] * rng.standard_normal()
            run = 1 + int(rng.choice(3, p=c.runs))
            i, j = int(np.floor((c.at[0] + dz) / WINDOW_PITCH_M[0])), int(np.floor((c.at[1] + dy) / WINDOW_PITCH_M[1]))
            own = {(i + k, j) for k in range(run)}
            rows = (-1, 0, 1) if c.even else (0,)
            near = {(i + k, j + r) for k in range(-1, run + 1) for r in rows}
            if abs(dz) < c.reach[0] and abs(dy) < c.reach[1] and not near & cells and abs((i + run - 0.5) * WINDOW_PITCH_M[0] - c.at[0]) < c.reach[0]:
                cells |= own
                count += run
    return tuple(sorted(cells))


@dataclass(frozen=True)
class Windows:
    """The panes: their size (m), light and strength."""

    pane_m: tuple[float, float] = (5.2, 4.0)
    strength: float = 1.7


def windows(panes: Windows, colour: tuple[float, float, float]) -> list[tuple[str, Marking]]:
    out = []
    for k, key in enumerate(CLUSTERS):
        for side in (1.0, -1.0):
            cells = window_cells(key, 3100 + 10 * k + int(side > 0.0))
            out.append((key, Marking.window_cells(key, (0.0, 0.0, 0.0), (0.0, 0.0, 1.0), (0.0, 1.0, 0.0), (side, 0.0, 0.0), WINDOW_PITCH_M, panes.pane_m, colour, panes.strength, cells, 2.0)))
    return out


BRICKED = ("bow", "spine", "reactor", "rail_r", "strut_r", "ring", "fin_top", "fin_keel", "wing_r", "pod_r")


def markings(courses: Courses, panes: Windows, paint: dict[str, tuple[float, float, float]], engine: Cover) -> tuple[tuple[str, Marking], ...]:
    """Every paint laid over the base coat, by the module it belongs to; a starboard module's lies on its port twin too. ``paint`` has the
    ``second`` olive, the ``yellow``, the ``emblem`` and the ``window`` light; ``engine`` covers the pods' throats, which stay bare."""
    coats: list[tuple[str, tuple[float, float, float], Cover]] = [(key, paint["second"], second_olive(key, courses, engine if key == "pod_r" else None)) for key in BRICKED]
    coats += [("fin_top", paint["yellow"], bands(1, TOP_BANDS)), ("fin_top", paint["emblem"], emblem),
              ("fin_keel", paint["yellow"], bands(1, KEEL_BANDS)), ("pod_r", paint["yellow"], bands(2, POD_BANDS))]
    out = []
    for key, colour, cover in coats:
        for name in (key, f"{key[:-2]}_l") if key.endswith("_r") else (key,):
            out.append((name, Marking.paint(name, colour, cover, placed=True)))
    return (*out, *windows(panes, paint["window"]))


__all__ = ["BRICKED", "CLUSTERS", "EMBLEM_R", "EMBLEM_Y", "KEEL_BANDS", "POD_BANDS", "TOP_BANDS", "Bricks", "Courses", "Windows", "bricks", "chart_of", "emblem_z", "layout", "markings",
           "window_cells"]
