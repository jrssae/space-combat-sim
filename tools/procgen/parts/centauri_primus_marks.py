"""What is painted and lit on the Centauri Primus's hull, placed as the stills and the reference renders place it:

* **emblem:** the Centauri crest in gold on each inner wing, above and below, drawn here from its curves: a ring open towards the bow
  round a hook, under a crescent that sweeps aft and outboard into a forked tail;
* **windows:** rows of thin lit slits in a dark band round the forward hull's edges and along the prongs' outer flanks;
* **mottling:** darker blotches in the red paint;
* **bay:** the docking bay's light, strongest at its back, and its four lamps;
* **engines:** the four throats' light;
* **tip lights:** a point at each prong's long rod and each tail fin's hook.

Frame and numbers as ``parts/centauri_primus_hull.py``'s.
"""

from __future__ import annotations

import functools
from collections.abc import Callable
from dataclasses import dataclass

import numpy as np

from ..core.markings import Marking, Vec3
from ..core.portable_math import hypot
from . import capital as cp
from . import capital_fittings as fittings
from . import centauri_primus_hull as hull
from . import centauri_primus_source as source

Cover = Callable[[np.ndarray, np.ndarray], np.ndarray]
SOFT_M = 0.35  # an edge fades over a texel

# --- the emblem --------------------------------------------------------------------------------------------------------------------
# Traced from render (6) straightened to the wing's plan, in units of the ring's radius from its middle: u outboard, v aft. That render
# draws it a third longer than wide, render (8) round; it stands here a little long.
EMBLEM_AT, EMBLEM_R = (280.0, 696.0), (21.0, 24.0)  # the ring's middle on a wing (x, z), and its radius across and along the ship, m
RING_IN, HOOK_OUT = 0.60, 0.29
SLIT, STEM = (-0.03, 0.09), (0.09, 0.33)  # the thin gap through the ring towards the bow, and the hook's stem beside it: from u to u
OUTER = ((-1.01, -0.86), (-1.30, -0.58), (-1.47, -0.27), (-1.61, 0.42), (-1.47, 1.17), (-1.11, 1.86), (-0.50, 2.39), (0.32, 2.84), (0.98, 3.18))  # the ribbon's outer curve, from its point to its tail
FORK = ((1.01, 2.31), (0.60, 2.02), (1.08, 1.29), (0.78, 1.06))  # where the tail is cut
INNER = ((0.78, 1.06), (0.47, 1.27), (0.16, 1.37), (-0.19, 1.36), (-0.81, 0.98), (-1.16, 0.42), (-1.24, -0.11), (-1.01, -0.86))
TRIANGLE = ((1.21, 1.27), (1.21, 2.27), (0.72, 1.97))  # cut off the forked tail
TAB = ((0.27, 0.80), (0.46, 0.80), (0.56, 1.10), (0.40, 1.24))  # joins the ring to the ribbon but for a hair


@functools.lru_cache(maxsize=1)
def _ribbon() -> tuple[tuple[float, float], ...]:
    """The ribbon's outline, its two long sides drawn as smooth curves through their points."""

    def smooth(points: tuple[tuple[float, float], ...], steps: int = 6) -> list[tuple[float, float]]:
        q = np.array([points[0], *points, points[-1]])
        out = []
        for a, b, c, d in zip(q, q[1:], q[2:], q[3:], strict=False):
            for t in np.arange(steps) / steps:
                out.append(tuple(0.5 * (2.0 * b + (c - a) * t + (2.0 * a - 5.0 * b + 4.0 * c - d) * t * t + (3.0 * b - a - 3.0 * c + d) * t * t * t)))
        return [*out, points[-1]]

    return (*smooth(OUTER), *FORK[:-1], *smooth(INNER)[:-1])


def _inside(a: np.ndarray, b: np.ndarray, line: tuple[tuple[float, float], ...]) -> np.ndarray:
    """How deep points lie within a closed line, negative outside it."""
    inside, near = np.zeros(len(a), dtype=bool), np.full(len(a), np.inf)
    for (x0, y0), (x1, y1) in zip(line, (*line[1:], line[0]), strict=True):
        crosses = (y0 > b) != (y1 > b)
        inside ^= crosses & (a < x0 + (b - y0) * (x1 - x0) / (y1 - y0 if y1 != y0 else 1.0))
        dx, dy = x1 - x0, y1 - y0
        t = np.clip(((a - x0) * dx + (b - y0) * dy) / max(dx * dx + dy * dy, 1e-12), 0.0, 1.0)
        near = np.minimum(near, hypot(a - x0 - t * dx, b - y0 - t * dy))
    return np.where(inside, near, -near)


def _soft(depth_m: np.ndarray) -> np.ndarray:
    return np.clip(0.5 + depth_m / (2.0 * SOFT_M), 0.0, 1.0)


def emblem(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The crest on each inner wing, above and below."""
    out = np.zeros(len(p))
    u, v = (np.abs(p[:, 0]) - EMBLEM_AT[0]) / EMBLEM_R[0], (p[:, 2] - EMBLEM_AT[1]) / EMBLEM_R[1]
    near = np.flatnonzero((np.abs(u) < 1.8) & (v > -1.2) & (v < 3.4) & (np.abs(n[:, 1]) > 0.9))
    if not len(near):
        return out
    a, b = u[near], v[near]
    reach = hypot(a, b)
    ring = np.minimum(1.0 - reach, reach - RING_IN)
    slit = np.minimum(np.minimum(a - SLIT[0], SLIT[1] - a), -0.2 - b)
    ring = np.minimum(ring, -slit)
    stem = np.minimum(np.minimum(a - STEM[0], STEM[1] - a), np.minimum(-b, b + 0.5 * (1.0 + RING_IN)))
    hook = np.maximum(HOOK_OUT - reach, stem)
    line = np.maximum(_inside(a, b, _ribbon()), np.maximum(_inside(a, b, TRIANGLE), _inside(a, b, TAB)))
    out[near] = _soft(EMBLEM_R[0] * np.maximum(np.maximum(ring, hook), line))
    return out


# --- the windows -------------------------------------------------------------------------------------------------------------------
@dataclass(frozen=True)
class Windows:
    """The rows' look: the share of windows lit."""

    lit: float = 0.7
    rows: tuple[float, ...] = (-7.6, -4.2, 3.4, 6.8)  # each row's height, m: two decks of two
    pitch_m: float = 7.0
    size_m: tuple[float, float] = (3.7, 1.15)
    group: int = 7  # after so many windows one is left out


BAND_HALF_M = 9.4  # half the height of the dark band round the rim's rows


def _hash(*keys: np.ndarray) -> np.ndarray:
    """An even spread of 0 to 1 from whole numbers, the same on every machine."""
    h = np.zeros(len(keys[0]), dtype=np.uint64)
    for k in keys:
        h = (h ^ (np.asarray(k, dtype=np.int64).astype(np.uint64) + np.uint64(0x9E3779B97F4A7C15))) * np.uint64(0xBF58476D1CE4E5B9)
        h ^= h >> np.uint64(29)
    return (h >> np.uint64(12)).astype(float) / float(1 << 52)


@functools.lru_cache(maxsize=1)
def _rim() -> tuple[np.ndarray, np.ndarray]:
    """The forward hull's outline from above, starboard, from beside the prong round to the wing, and the way along it (m)."""
    soup = next(p for e, p in source.drawn() if e["name"] == "body")[..., :3].reshape(-1, 3)
    p = soup[(np.abs(soup[:, 1]) < 14.0) & (soup[:, 0] > 130.0) & (soup[:, 2] < 540.0) & (soup[:, 0] < 217.0)]
    p = np.unique(np.round(p[:, [0, 2]], 1), axis=0)
    bearing = np.arctan2(p[:, 0] - 131.0, -(p[:, 1] - 560.0))
    far = {}
    for q, b in zip(p, np.round(bearing, 2), strict=True):  # of points on one bearing the outermost
        r = float(hypot(q[0] - 131.0, q[1] - 560.0))
        if r > 20.0 and r > far.get(float(b), (0.0,))[0]:
            far[float(b)] = (r, q)
    line = np.array([far[b][1] for b in sorted(far)] + [(216.4, 580.0)])  # straight from there to the wing's root
    return line, np.concatenate([[0.0], np.cumsum(hypot(np.diff(line[:, 0]), np.diff(line[:, 1])))])


def _along_rim(p: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """How far along the outline points lie, and how far off it."""
    line, way = _rim()
    x, z = np.abs(p[:, 0]), p[:, 2]
    best, at = np.full(len(p), np.inf), np.zeros(len(p))
    for k in range(len(line) - 1):
        d = line[k + 1] - line[k]
        t = np.clip(((x - line[k, 0]) * d[0] + (z - line[k, 1]) * d[1]) / max(float(d @ d), 1e-9), 0.0, 1.0)
        off = hypot(x - line[k, 0] - t * d[0], z - line[k, 1] - t * d[1])
        closer = off < best
        best[closer], at[closer] = off[closer], (way[k] + t * (way[k + 1] - way[k]))[closer]
    return at, best


PANE_OFF_M = 0.12  # how far a window's pane stands off the hull


def _hit(tris: np.ndarray, start: np.ndarray, way: np.ndarray) -> np.ndarray:
    """How far along ``way`` each ray first meets the triangles; infinite where it misses."""
    a, e1, e2 = tris[:, 0], tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    out = np.full(len(start), np.inf)
    for k, (o, d) in enumerate(zip(start, way, strict=True)):
        h = np.cross(d, e2)
        det = (e1 * h).sum(axis=1)
        with np.errstate(divide="ignore", invalid="ignore"):
            s = o - a
            u = (s * h).sum(axis=1) / det
            q = np.cross(s, e1)
            v = (q * d).sum(axis=1) / det
            t = (q * e2).sum(axis=1) / det
            ok = (np.abs(det) > 1e-9) & (u >= -1e-6) & (v >= -1e-6) & (u + v <= 1.0 + 1e-6) & (t > 0.0)
        if ok.any():
            out[k] = t[ok].min()
    return out


def _laid(tris: np.ndarray, corners: np.ndarray, out_way: np.ndarray) -> np.ndarray:
    """Panes, (n, 4, 3) round each, laid on the faces behind them, looked for from 30 m out along ``out_way``; (m, 3, 6), each corner's
    place and the pane's normal. A pane that misses the hull at a corner, or bends over an edge of it, is left out."""
    ways = np.repeat(out_way, 4, axis=0)
    flat = corners.reshape(-1, 3) + 30.0 * ways
    far = _hit(tris, flat, -ways)
    laid = (flat - np.where(np.isfinite(far), far, 0.0)[:, None] * ways + PANE_OFF_M * ways).reshape(-1, 4, 3)
    depth = far.reshape(-1, 4)
    good = np.isfinite(depth).all(axis=1) & (np.ptp(np.where(np.isfinite(depth), depth, 1e6), axis=1) < 1.5)
    laid, out_way = laid[good], out_way[good]
    faces = np.concatenate([laid[:, [0, 1, 2]], laid[:, [0, 2, 3]]])
    n = np.cross(faces[:, 1] - faces[:, 0], faces[:, 2] - faces[:, 0])
    n /= np.maximum(np.sqrt((n * n).sum(axis=1, keepdims=True)), 1e-12)
    back = (n * np.concatenate([out_way, out_way])).sum(axis=1) < 0.0
    faces[back], n[back] = faces[back][:, ::-1], -n[back]
    return np.concatenate([faces, np.repeat(n[:, None], 3, axis=1)], axis=2)


def _lit(cell: np.ndarray, row: int, side: int, tag: int, w: Windows) -> np.ndarray:
    full = lambda v: np.full(len(cell), v)  # noqa: E731
    return (_hash(cell, full(row), full(side), full(tag)) < w.lit) & (np.mod(cell + 3 * tag, w.group + 1) != 0)


@functools.lru_cache(maxsize=2)
def panes(w: Windows) -> dict[str, np.ndarray]:
    """The lit windows as thin panes on the hull, by module: rows round the forward hull's edge and along each prong's outer flank. Real
    faces, so they stay sharp where the maps' texels are as big as a window is high."""
    shells = {(e["name"], np.sign(round(e["box"][0] + e["box"][3]))): p[..., :3] for e, p in source.drawn() if e["name"] in ("body", "prong")}
    half_l, half_h = 0.5 * w.size_m[0], 0.5 * w.size_m[1]
    out: dict[str, np.ndarray] = {}
    line, way = _rim()
    cells = np.arange(1, int(way[-1] / w.pitch_m) - 1)
    ends = [np.stack([np.interp((cells + 0.5) * w.pitch_m + d, way, line[:, k]) for k in (0, 1)], axis=1) for d in (-half_l, half_l)]
    run = ends[1] - ends[0]
    normal = np.stack([-run[:, 1], run[:, 0]], axis=1) / hypot(run[:, 0], run[:, 1])[:, None]
    middle = 0.5 * (ends[0] + ends[1])
    normal *= np.where(((middle - np.array([131.0, 560.0])) * normal).sum(axis=1) < 0.0, -1.0, 1.0)[:, None]
    strip = (np.abs(middle[:, 0] - 170.0) < 6.5) & (middle[:, 1] < 440.0)  # the red strip runs down over the edge there
    rim = []
    for side in (1, -1):
        turn = np.array([side, 1.0, 1.0])
        for row, y in enumerate(w.rows):
            keep = _lit(cells, row, side, 1, w) & ~strip
            quad = np.stack([np.stack([e[keep, 0], np.full(keep.sum(), y + dy), e[keep, 1]], axis=1) for e, dy in ((ends[0], -half_h), (ends[1], -half_h), (ends[1], half_h), (ends[0], half_h))], axis=1)
            rim.append(_laid(shells["body", 0.0], quad * turn, np.stack([normal[keep, 0], np.zeros(keep.sum()), normal[keep, 1]], axis=1) * turn))
        cell = np.arange(int(302.0 / w.pitch_m), int(394.0 / w.pitch_m))
        flank = []
        for row, y in enumerate(w.rows):
            z = (cell[_lit(cell, row, side, 2, w)] + 0.5) * w.pitch_m
            quad = np.stack([np.stack([np.full(len(z), side * 130.0), np.full(len(z), y + dy), z + dz], axis=1) for dz, dy in ((-half_l, -half_h), (half_l, -half_h), (half_l, half_h), (-half_l, half_h))], axis=1)
            flank.append(_laid(shells["prong", float(side)], quad, np.tile([float(side), 0.0, 0.0], (len(z), 1))))
        out["prong_r" if side > 0 else "prong_l"] = np.concatenate(flank)
    return {**out, "body": np.concatenate(rim)}


GLOW_REACH_M = 1.5  # how far the soft light round a window reaches


def window_glow(key: str, w: Windows) -> Cover:
    """Soft light on the hull round a module's windows. From afar a pane is thinner than a pixel, and drops out here and there; this light
    lies in the maps, which are filtered, so the rows keep their brightness and do not flicker."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        faces = panes(w)[key][..., :3]
        out = np.zeros(len(p))
        lo, hi = faces.min(axis=(0, 1)) - GLOW_REACH_M, faces.max(axis=(0, 1)) + GLOW_REACH_M
        near = np.flatnonzero(((p > lo) & (p < hi)).all(axis=1))
        near = near[np.argsort(p[near, 2], kind="stable")]
        z = p[near, 2]
        for a, b, c in faces:
            mid, along, up = 0.5 * (a + c), b - a, c - b
            size = np.sqrt([along @ along, up @ up])
            if abs(along @ up) > 0.1 * size[0] * size[1]:
                continue  # the pane's other half: only the one whose middle corner is the pane's own gives its sides
            reach = 0.5 * float(np.abs(along)[2] + np.abs(up)[2]) + GLOW_REACH_M
            i, j = np.searchsorted(z, (mid[2] - reach, mid[2] + reach))
            at = near[i:j]
            d = p[at] - mid
            u, v = np.abs(d @ (along / size[0])) - 0.5 * size[0], np.abs(d @ (up / size[1])) - 0.5 * size[1]
            off = hypot(np.maximum(u, 0.0), np.maximum(v, 0.0))
            flat = np.abs(d @ np.cross(along, up) / (size[0] * size[1])) < 1.0
            out[at] = np.maximum(out[at], flat * np.clip(1.0 - off / GLOW_REACH_M, 0.0, 1.0) ** 2)
        return out

    return cover


def window_band(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The dark band the rim's windows sit in."""
    out = np.zeros(len(p))
    near = np.flatnonzero((np.abs(n[:, 1]) < 0.5) & (p[:, 2] < 566.0) & (np.abs(p[:, 0]) > 137.0) & (np.abs(p[:, 1]) < BAND_HALF_M + 1.0))
    if len(near):
        _, off = _along_rim(p[near])
        out[near] = _soft(BAND_HALF_M - np.abs(p[near, 1])) * (off < 3.0)
    return out


# --- the paint ---------------------------------------------------------------------------------------------------------------------
def _noise(p: np.ndarray, cell_m: float, seed: int) -> np.ndarray:
    """Smooth noise in space, 0 to 1."""
    q = p / cell_m
    low = np.floor(q).astype(np.int64)
    t = q - low
    t = t * t * (3.0 - 2.0 * t)
    out = np.zeros(len(p))
    for i in range(8):
        c = np.array([(i >> k) & 1 for k in range(3)])
        w = np.prod(np.where(c == 1, t, 1.0 - t), axis=1)
        out += w * _hash(*(low + c).T, np.full(len(p), seed))
    return out


def mottling(size_m: float, share: float, seed: int = 0) -> Cover:
    """Soft blotches about ``size_m`` across over ``share`` of the paint, longer along the ship than across it."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        q = p * np.array([1.0, 1.0, 0.6])
        field = 0.65 * _noise(q, size_m, seed) + 0.35 * _noise(q, 0.45 * size_m, seed + 1)
        edge = 0.5 + 0.55 * (0.5 - share)
        return np.clip((field - edge) / 0.22 + 0.5, 0.0, 1.0)

    return cover


# --- the light ---------------------------------------------------------------------------------------------------------------------
def _fade(x: np.ndarray) -> np.ndarray:
    """e to the power ``x``, the same bits on every machine (``core/portable_math``)."""
    return np.expm1(x) + 1.0


BAY_POOL = (0.0, 596.0, 46.0, 50.0)  # the pool of light on the bay's floor and roof: its middle's x and z, and its reach across and along


def _bay_frames(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """What the dark frames between the bay's plates leave of the light."""
    size, frame_m = np.array([31.0, 24.0]), 1.4
    flat = np.abs(n[:, 1]) > 0.5
    along = np.where(flat, p[:, 2] - hull.BAY_MOUTH_Z, p[:, 1] + 100.0 * size[1] + 0.5 * size[1])
    q = np.stack([p[:, 0] + 0.5 * size[0], along], axis=1)
    cell = np.floor(q / size)
    to_frame = np.minimum(q - cell * size, (cell + 1.0) * size - q).min(axis=1)
    return 0.5 + 0.5 * np.clip((to_frame - 0.5 * frame_m) / 1.2, 0.0, 1.0)


def _bay_pool(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """How strongly the light inside the bay falls on its walls: a pool on the floor and the roof, and the back wall's middle."""
    x0, z0, a, b = BAY_POOL
    flat = np.abs(n[:, 1]) > 0.5
    pool = _fade(-(((p[:, 0] - x0) / a) ** 2) - ((p[:, 2] - z0) / b) ** 2)
    wall = _fade(-((p[:, 0] / 46.0) ** 2) - ((np.abs(p[:, 1]) - 4.0) / 15.0) ** 2)
    side = 0.25 * _fade(-(((p[:, 2] - z0) / b) ** 2))
    return 0.03 + 0.97 * np.where(flat, pool, np.where(n[:, 2] < -0.7, wall, side))


def bay_light(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The docking bay lit from inside: deep orange that dies away to near black at its edges and its mouth."""
    return hull.in_bay(p, n) * _bay_pool(p, n) * _bay_frames(p, n)


def bay_core(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The brighter amber where that light is strongest."""
    return hull.in_bay(p, n) * _bay_pool(p, n) ** 4 * _bay_frames(p, n)


def bay_strips(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The lit strips along the lips of the bay's floor and roof."""
    x = np.abs(p[:, 0])
    strip = _soft(1.0 - np.abs(p[:, 2] - hull.BAY_MOUTH_Z - 5.0)) * _soft(np.minimum(x - 6.0, 40.0 - x)) * (np.abs(n[:, 1]) > 0.5)
    return hull.in_bay(p, n) * strip


def _in_throat(p: np.ndarray, n: np.ndarray, name: str) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Which points lie in an engine's throat (its floor, and walls that face its middle, not the housing's outside), how far off its
    axis (1 at half its height), and how far up from its floor (m)."""
    x, floor, mouth, half_w, half_h = hull.ENGINES[name]
    dx, up = np.abs(p[:, 0]) - x, p[:, 2] - floor
    faces_in = dx * n[:, 0] * np.sign(p[:, 0]) + p[:, 1] * n[:, 1] < 0.0
    on_floor = (n[:, 2] > 0.7) & (np.abs(up) < 1.0)
    inside = (up > -1.0) & (p[:, 2] < mouth - 0.3) & (np.maximum(np.abs(dx) / half_w, np.abs(p[:, 1]) / half_h) < 1.05) & (faces_in | on_floor)
    return inside, hypot(dx, p[:, 1]) / half_h, np.maximum(up, 0.0)


def engine_core(name: str) -> Cover:
    """An engine's hot middle: a round spot on its throat's floor."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        inside, reach, up = _in_throat(p, n, name)
        return inside * _fade(-((reach / 0.75) ** 2)) * _fade(-up / 3.0)

    return cover


def engine_halo(name: str) -> Cover:
    """The light round it: over the rest of the floor and up the throat's inside, fading to the mouth."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        inside, reach, up = _in_throat(p, n, name)
        return inside * (0.12 + 0.88 * _fade(-((reach / 1.5) ** 2)) * _fade(-up / 9.0))

    return cover


GLOW_AFT = 0.5  # how far astern of an engine's mouth its glow, its heart and the haze round them stand, in half heights of the throat
# The tips the lights stand at: each prong's long rod, and the foremost point of each tail fin's hook.
PRONG_TIP = (115.97, 6.9, 0.0)


@functools.lru_cache(maxsize=1)
def fin_hook() -> tuple[float, float, float]:
    """The upper starboard fin's hook."""
    soup = next(p for e, p in source.drawn() if e["name"] == "fin" and e["box"][0] > 0.0 and e["box"][1] > 0.0)[..., :3].reshape(-1, 3)
    high = soup[soup[:, 1] > 110.0]
    return tuple(float(v) for v in high[high[:, 2].argmin()])  # type: ignore[return-value]


@dataclass(frozen=True)
class Lights:
    """The colors (linear) and strengths of what burns on the hull."""

    window: tuple[Vec3, float]
    windows: Windows
    window_glow: float  # the soft light round each window, a share of the window's own strength
    bay: tuple[Vec3, float]
    bay_lamp: Vec3
    engine_core: tuple[Vec3, float]
    engine_halo: tuple[Vec3, float]
    prong_tip: tuple[Vec3, float]  # its radius, m
    prong_core: tuple[Vec3, float]  # the hot point in its middle; none at 0
    fin_tip: tuple[Vec3, float]
    engine_glow: tuple[Vec3, float]  # the ball of light in each engine's throat and its radius in half heights of the throat
    engine_heart: tuple[Vec3, float]  # the whiter middle of that ball, likewise
    engine_haze: tuple[Vec3, float]  # the faint glow round the mouth, likewise
    bay_core: tuple[Vec3, float]
    bay_strip: tuple[Vec3, float]


@dataclass(frozen=True)
class Trims:
    """What is painted over the hull's own paint, linear colors: the crests' gold, the red's darker blotches and the wings' gray border;
    the blotches' size (m), the share of the red they cover, and how strongly they lie on it (on the bow deck, on the rest)."""

    gold: Vec3
    dark_red: Vec3  # on the wings and the bow deck
    dark_flank: Vec3  # on the prongs and the fins
    gray: Vec3
    blotch_m: float
    blotch_share: float
    blotch: float
    deck_blotch: float


def points_on(lights: Lights) -> Callable[[str], list[cp.Hardpoint]]:
    """The lights and engines a module of the hull carries."""

    def points(key: str) -> list[cp.Hardpoint]:
        side = 1.0 if key.endswith("_r") else -1.0
        tag = key[-1]
        if key.startswith("prong_rods"):
            x, y, z = PRONG_TIP
            clear = 1.0 + lights.prong_core[1]  # the whole core stands ahead of the rod, whose end would show as a dark notch in it
            return [fittings.tip_light(f"tip_prong_{name}{tag}", (side * x, y, z), hull.AHEAD, *light, clear_m=clear) for name, light in (("", lights.prong_tip), ("core_", lights.prong_core)) if light[1] > 0.0]
        if key.startswith("fin_"):
            up = 1.0 if "_top_" in key else -1.0
            x, y, z = fin_hook()
            return [fittings.tip_light(f"tip_{key}", (side * x, up * y, z), hull.AHEAD, *lights.fin_tip)]
        if key.startswith("engine_"):
            name = key[:-2]
            x, _, mouth, half_w, half_h = hull.ENGINES[name]
            engine = cp.Hardpoint(key, cp.ENGINE, (side * x, 0.0, mouth), hull.AHEAD, hull.UP, {"share": 0.25, "radius_m": half_w})
            # A light point is flat and faces the eye. These sit close on the nozzle, so they do not float free of it seen from the side;
            # the glow and its heart are narrow enough to clear the throat's rim from astern, and the haze is too faint for its cut to show.
            balls, at = (("glow", lights.engine_glow), ("heart", lights.engine_heart), ("haze", lights.engine_haze)), (side * x, 0.0, mouth + GLOW_AFT * half_h)
            return [engine, *(fittings.tip_light(f"{ball}_{key}", at, (0.0, 0.0, 1.0), color, radius * half_h, 0.0, drive=True) for ball, (color, radius) in balls)]
        if key == "bay":
            return [fittings.tip_light(f"bay_lamp_{'top' if y > 0 else 'low'}_{'r' if x > 0 else 'l'}", (x, y, 500.8), hull.AHEAD, lights.bay_lamp, 1.6) for x in (-58.4, 58.4) for y in (-18.6, 18.6)]
        return []

    return points


BLOTCHED = ("prong_r", "prong_l", "prong_rods_r", "prong_rods_l", "edge_tube_r", "edge_tube_l", "bay", "spike", "fin_top_r", "fin_top_l", "fin_low_r", "fin_low_l")
FLANKS = ("prong", "fin", "spike")  # these wear the flank red
WINGS = ("wing_inner_r", "wing_inner_l", "wing_outer_r", "wing_outer_l")


def on_red(cover: Cover, key: str) -> Cover:
    """The cover kept to a module's red faces."""

    def kept(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        out = cover(p, n)
        if key.startswith("wing_"):
            out = out * (np.abs(n[:, 1]) > (0.9995 if "inner" in key else 0.9))
        elif key == "bay":
            out = out * ((p[:, 1] * n[:, 1] > 0.0) & (np.abs(n[:, 1]) > 0.5) & (np.abs(p[:, 1]) > 12.0))
        return out

    return kept


PLATE_M, PLATE_SEAM_M = (33.0, 41.0), 0.7  # the wings' big plates, across and along the ship, and the dark line between them


def wing_plates(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Big plates on the wings' red, each a little darker than the next, every second row set over by half, and the line between them."""
    a, b = np.abs(p[:, 0]) / PLATE_M[0], p[:, 2] / PLATE_M[1]
    row = np.floor(a)
    b = b + 0.5 * np.mod(row, 2.0)
    cell = np.floor(b)
    edge = np.minimum(np.minimum(a - row, row + 1.0 - a) * PLATE_M[0], np.minimum(b - cell, cell + 1.0 - b) * PLATE_M[1])
    shade = 0.25 + 0.35 * _hash(row, cell, np.full(len(p), 3))
    return np.maximum(shade, 0.7 * _soft(0.5 * PLATE_SEAM_M - edge))


BORDER_M = ((21.0, 11.0), (17.0, 8.0))  # the outer wing's gray border along its leading and its trailing edge: at its root and its tip


def _evened(line: np.ndarray, reach: int = 6) -> np.ndarray:
    """A line's corners rounded off: each point the mean of those round it, the ends carried on straight."""
    steps = np.arange(1, reach + 1)
    ends = line[0] - (line[1] - line[0]) * steps[::-1], line[-1] + (line[-1] - line[-2]) * steps
    long = np.concatenate([ends[0], line, ends[1]])
    return np.mean([long[k : k + len(line)] for k in range(2 * reach + 1)], axis=0)


@functools.lru_cache(maxsize=1)
def _wing_edges() -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """The outer wing from above, starboard: x, and where its leading and its trailing edge lie (z)."""
    soup = next(p for e, p in source.drawn() if e["name"] == "wing_outer" and e["box"][0] > 0.0)[..., :3]
    a, b = soup.reshape(-1, 3), np.roll(soup, -1, axis=1).reshape(-1, 3)
    xs = np.linspace(a[:, 0].min() + 0.05, a[:, 0].max() - 0.05, 60)
    lead, trail = np.empty(60), np.empty(60)
    for k, x in enumerate(xs):
        cuts = (a[:, 0] - x) * (b[:, 0] - x) < 0.0
        z = a[cuts, 2] + (x - a[cuts, 0]) / (b[cuts, 0] - a[cuts, 0]) * (b[cuts, 2] - a[cuts, 2])
        lead[k], trail[k] = z.min(), z.max()
    return xs, _evened(lead), _evened(trail)


def wing_border(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The gray border round the outer wing's red: an even band along both edges, narrowing to the tip."""
    xs, lead, trail = _wing_edges()
    x, out = np.abs(p[:, 0]), np.zeros(len(p))
    share = np.clip((x - xs[0]) / (xs[-1] - xs[0]), 0.0, 1.0)
    for line, sign, (root, tip) in zip((lead, trail), (1.0, -1.0), BORDER_M, strict=True):
        slope = _evened(np.gradient(line, xs))
        off = sign * (p[:, 2] - np.interp(x, xs, line)) / np.sqrt(1.0 + np.interp(x, xs, slope) ** 2)
        out = np.maximum(out, _soft(root + (tip - root) * share - off))
    return out


BAND_PAINT = (0.004, 0.004, 0.005)


def markings(trims: Trims, lights: Lights) -> tuple[tuple[str, Marking], ...]:
    """What the hull's maps bake: the red's mottling and the wings' plates, the gray border, the emblems, the windows' dark band and the soft
    light round them, and the bay's and engines' light."""
    gold, dark_red, gray = trims.gold, trims.dark_red, trims.gray
    soft = mottling(trims.blotch_m, trims.blotch_share)

    def blotches(strength: float) -> Cover:
        return lambda p, n: strength * soft(p, n)

    out = [(key, Marking.paint(key, trims.dark_flank if key.startswith(FLANKS) else dark_red, on_red(blotches(trims.deck_blotch if key == "bay" else trims.blotch), key), placed=True)) for key in BLOTCHED]
    out += [(key, Marking.paint(key, dark_red, on_red(wing_plates, key), placed=True)) for key in WINGS]
    out += [(key, Marking.paint(key, gray, wing_border, placed=True)) for key in ("wing_outer_r", "wing_outer_l")]
    out += [(key, Marking.paint(key, gold, emblem, placed=True)) for key in ("wing_inner_r", "wing_inner_l")]
    out += [("body", Marking.paint("body", BAND_PAINT, window_band, placed=True))]
    color, strength = lights.window
    out += [(key, Marking.glow(key, color, lights.window_glow * strength, window_glow(key, lights.windows))) for key in ("body", "prong_r", "prong_l")]
    out += [("bay", Marking.glow("bay", *lights.bay, bay_light)), ("bay", Marking.glow("bay", *lights.bay_core, bay_core)), ("bay", Marking.glow("bay", *lights.bay_strip, bay_strips))]
    for name in hull.ENGINES:
        for key in (f"{name}_r", f"{name}_l"):
            out += [(key, Marking.glow(key, *lights.engine_halo, engine_halo(name))), (key, Marking.glow(key, *lights.engine_core, engine_core(name)))]
    return tuple(out)


__all__ = ["EMBLEM_AT", "EMBLEM_R", "GLOW_AFT", "Lights", "Trims", "Windows", "bay_core", "bay_light", "bay_strips", "emblem", "engine_core", "engine_halo", "fin_hook", "markings", "mottling", "panes", "points_on", "window_band", "window_glow", "wing_border", "wing_plates"]
