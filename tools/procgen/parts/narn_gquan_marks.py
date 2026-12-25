"""What is painted and lit on the Narn G'Quan's hull, in the manner of the show's stills (nothing of them is copied; the zigzags are drawn
here):

* **zigzags:** dark brown bands edged with tan over a dull red, on the hull, the arms and the stern's wings, inside a bare metal rim;
* **green band:** across the hull amidships, with three red dots and a red hook on it;
* **tubes:** burnt red caps on the bow's two tubes, and behind them broken red stripes that fade out aft;
* **machinery:** the trenches' shade, the slats and stains of the reactor's house, the magazine dome's lobes, the nozzles' plates;
* **wear:** blotches in the paint, streaks along the ship and soot by the trenches;
* **lights:** small white lamps round the rim, the lit grids in the two pods, the amber cells of the stern's lower bulkhead, red lamps over
  and under the stern, four white lamps under the lower pod, the halls' lamps. The nozzles are dark: their light at full
  thrust is data for the game (:func:`thrust_light`).

Frame and numbers as ``parts/narn_gquan_hull.py``'s. Every pattern is mirrored to port, and the upper and the lower side wear the same.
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
from . import narn_gquan_hull as hull
from . import narn_gquan_shade as shade
from . import narn_gquan_source as source
from .centauri_primus_marks import _fade, _hash, _hit, _noise

Cover = Callable[[np.ndarray, np.ndarray], np.ndarray]
Line = tuple[tuple[float, float], ...]
SOFT_M = 0.6  # an edge fades over two texels
TAN_HALF_M = 1.15  # half the width of the tan lines

# --- the plan of the hull: z along the ship, x off the middle ----------------------------------------------------------------------
RIM = ((0.0, 66.8), (452.0, 210.6), (665.0, 210.6), (1080.0, 80.0))  # the outer edge
RIM_M, TRENCH_EDGE_M = 14.5, 12.5  # the bare metal along the rim, and along the trenches
FIELD_Z = (92.0, 985.0)
# The painted field's inner and outer edges by z: along the trenches' bare edges, and to the middle line between the trenches.
INNER = ((0.0, 79.3), (301.0, 79.3), (316.0, 95.2), (484.0, 95.2), (497.0, 95.2), (497.1, 50.0), (621.0, 50.0), (621.1, 109.8), (822.0, 109.8), (838.0, 91.4), (1100.0, 91.4))
# The two trenches as outlines (z, x), past the middle line and the ship's ends.
TRENCHES = (((-50.0, -99.0), (-50.0, 66.8), (303.0, 66.8), (318.0, 82.7), (484.5, 82.7), (484.5, -99.0)), ((634.1, -99.0), (634.1, 97.3), (819.8, 97.3), (836.2, 78.9), (1150.0, 78.9), (1150.0, -99.0)))
GREEN_Z = (452.0, 509.0)
# The dark bands: corners by z and by how far across the field they lie (0 at its inner edge, 1 at its outer).
DARK: tuple[Line, ...] = (
    ((108.0, 0.0), (120.0, 0.0), (127.0, 0.6), (122.0, 1.0), (112.0, 1.0), (116.0, 0.6)),
    ((136.0, 0.0), (150.0, 0.0), (159.0, 0.55), (154.0, 1.0), (139.0, 1.0), (146.0, 0.5)),
    ((172.0, 0.0), (191.0, 0.0), (203.0, 0.5), (195.0, 1.0), (176.0, 1.0), (186.0, 0.5)),
    ((219.0, 1.0), (209.0, 0.55), (221.0, 0.22), (238.0, 0.34), (229.0, 0.62), (241.0, 1.0)),
    ((246.0, 0.0), (270.0, 0.0), (289.0, 0.45), (275.0, 1.0), (252.0, 1.0), (265.0, 0.5)),
    ((306.0, 0.0), (362.0, 0.0), (389.0, 0.40), (386.0, 0.90), (371.0, 0.42), (336.0, 0.36), (340.0, 0.60), (361.0, 0.72), (347.0, 0.90), (311.0, 0.62), (321.0, 0.34), (300.0, 0.16)),
    ((384.0, 0.0), (453.0, 0.0), (453.0, 0.12), (418.0, 0.30), (441.0, 0.60), (424.0, 1.0), (402.0, 1.0), (412.0, 0.60), (391.0, 0.20)),
    ((453.0, 0.36), (437.0, 0.40), (449.0, 0.72), (453.0, 0.72)),
    ((521.0, 0.0), (603.0, 0.0), (612.0, 0.26), (572.0, 0.30), (566.0, 0.50), (603.0, 0.66), (588.0, 1.0), (523.0, 1.0), (537.0, 0.80), (561.0, 0.76), (531.0, 0.56), (541.0, 0.24), (513.0, 0.16)),
    ((618.0, 1.0), (606.0, 0.80), (634.0, 0.44), (622.0, 0.10), (642.0, 0.0), (694.0, 0.0), (706.0, 0.34), (662.0, 0.30), (658.0, 0.54), (693.0, 0.66), (675.0, 1.0)),
    ((716.0, 0.0), (770.0, 0.0), (792.0, 0.46), (772.0, 0.74), (753.0, 0.32), (729.0, 0.36), (737.0, 0.64), (757.0, 0.80), (738.0, 1.0), (701.0, 1.0), (712.0, 0.62), (704.0, 0.24)),
    ((824.0, 0.0), (858.0, 0.0), (874.0, 0.6), (852.0, 1.0), (834.0, 1.0), (848.0, 0.5)),
    ((886.0, 0.0), (916.0, 0.0), (927.0, 1.0), (902.0, 1.0)),
)
BARE: tuple[Line, ...] = (((786.0, 0.0), (800.0, 0.0), (824.0, 1.0), (809.0, 1.0)),)  # a strip of bare metal across the quarters
DOTS = ((471.0, 108.0), (467.0, 131.0), (491.0, 129.0))  # the red dots on the green (z, x)
DOT_M = 9.8
HOOK: Line = ((466.0, 156.0), (484.0, 146.0), (499.0, 156.0), (499.0, 184.0), (490.0, 178.0), (488.0, 162.0), (480.0, 157.0), (474.0, 163.0), (474.0, 181.0))
# The arms' and the wings' bands: corners by x and by how far from the leading edge to the trailing edge they lie.
ARM_DARK: tuple[Line, ...] = (
    ((58.0, 0.2), (92.0, 0.12), (104.0, 0.4), (88.0, 0.58), (100.0, 1.0), (62.0, 1.0), (73.0, 0.62), (54.0, 0.46)),
    ((122.0, 0.0), (160.0, 0.0), (150.0, 0.4), (176.0, 0.7), (161.0, 1.0), (124.0, 1.0), (138.0, 0.66), (112.0, 0.35)),
    ((186.0, 0.0), (214.0, 0.0), (227.0, 0.5), (206.0, 0.62), (213.0, 1.0), (184.0, 1.0), (193.0, 0.5)),
    ((239.0, 0.3), (262.0, 0.0), (287.0, 0.0), (270.0, 0.45), (285.0, 0.8), (266.0, 1.0), (241.0, 1.0), (256.0, 0.6)),
    ((302.0, 0.0), (325.0, 0.0), (333.0, 0.5), (318.0, 1.0), (298.0, 1.0), (311.0, 0.5)),
)
WING_DARK: tuple[Line, ...] = (
    ((116.0, 0.07), (150.0, 0.07), (157.0, 0.3), (133.0, 0.42), (112.0, 0.24)),
    ((112.0, 0.5), (134.0, 0.56), (128.0, 0.74), (150.0, 0.93), (113.0, 0.93)),
    ((172.0, 0.07), (207.0, 0.07), (192.0, 0.36), (219.0, 0.56), (197.0, 0.93), (172.0, 0.93), (184.0, 0.62), (164.0, 0.4)),
    ((227.0, 0.07), (250.0, 0.07), (263.0, 0.5), (241.0, 0.93), (219.0, 0.93), (237.0, 0.5)),
    ((272.0, 0.07), (299.0, 0.07), (289.0, 0.48), (309.0, 0.93), (282.0, 0.93), (268.0, 0.5)),
    ((319.0, 0.1), (335.0, 0.1), (330.0, 0.9), (317.0, 0.9)),
)
POD_DARK: tuple[Line, ...] = (((470.0, 31.0), (492.0, 31.0), (503.0, 44.0), (489.0, 54.0), (466.0, 54.0), (478.0, 43.0)), ((522.0, 31.0), (549.0, 31.0), (541.0, 43.0), (556.0, 54.0), (528.0, 54.0), (518.0, 44.0)))
POD_PAINT_Z = (452.0, 566.0)


def _soft(depth_m: np.ndarray, soft_m: float = SOFT_M) -> np.ndarray:
    return np.clip(0.5 + depth_m / (2.0 * soft_m), 0.0, 1.0)


def _inside(a: np.ndarray, b: np.ndarray, line: np.ndarray, reach: float = 9.0) -> np.ndarray:
    """How deep points lie within a closed line, negative outside it; no further off than ``reach`` is told apart."""
    out = np.full(len(a), -reach)
    near = np.flatnonzero((a > line[:, 0].min() - reach) & (a < line[:, 0].max() + reach) & (b > line[:, 1].min() - reach) & (b < line[:, 1].max() + reach))
    if not len(near):
        return out
    a, b = a[near], b[near]
    inside, far = np.zeros(len(a), dtype=bool), np.full(len(a), reach)
    for (x0, y0), (x1, y1) in zip(line, np.roll(line, -1, axis=0), strict=True):
        crosses = (y0 > b) != (y1 > b)
        inside ^= crosses & (a < x0 + (b - y0) * (x1 - x0) / (y1 - y0 if y1 != y0 else 1.0))
        dx, dy = x1 - x0, y1 - y0
        t = np.clip(((a - x0) * dx + (b - y0) * dy) / max(dx * dx + dy * dy, 1e-12), 0.0, 1.0)
        far = np.minimum(far, hypot(a - x0 - t * dx, b - y0 - t * dy))
    out[near] = np.where(inside, far, -far)
    return out


def _deepest(a: np.ndarray, b: np.ndarray, lines: list[np.ndarray]) -> np.ndarray:
    out = np.full(len(a), -9.0)
    for line in lines:
        out = np.maximum(out, _inside(a, b, line))
    return out


def _across(points: tuple[tuple[float, float], ...], at: np.ndarray) -> np.ndarray:
    """How far off the middle an outline lies at each z, its slope taken out: multiply a gap across the ship by it to have it square on."""
    z, x = np.array(points).T
    slope = np.gradient(np.interp(np.arange(0.0, 1101.0), z, x))
    return 1.0 / np.sqrt(1.0 + np.interp(at, np.arange(0.0, 1101.0), np.clip(slope, -0.4, 0.4)) ** 2)


def _off_trench(x: np.ndarray, z: np.ndarray) -> np.ndarray:
    """How far points of the hull's plan lie from the nearer trench, m (40 at most)."""
    return -np.max([_inside(z, x, np.array(line), 40.0) for line in TRENCHES], axis=0)


@functools.lru_cache(maxsize=1)
def _hull_lines() -> dict[str, list[np.ndarray]]:
    """The hull's bands in meters: (z, x) corners."""
    iz, ix = np.array(INNER).T
    rz, rx = np.array(RIM).T

    def metric(line: Line) -> np.ndarray:
        q = np.array(line)
        a, b = np.interp(q[:, 0], iz, ix), np.interp(q[:, 0], rz, rx) - RIM_M
        v = np.where(q[:, 1] <= 0.0, -0.4, np.where(q[:, 1] >= 1.0, 1.4, q[:, 1]))  # an end on the field's edge runs on past it
        return np.column_stack([q[:, 0], a + v * (b - a)])

    return {"dark": [metric(q) for q in DARK], "bare": [metric(q) for q in BARE]}


@functools.lru_cache(maxsize=2)
def edges(name: str) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """The starboard upper arm's or the starboard wing's plan: x, and where its leading and its trailing edge lie (z)."""
    soup = next(p for e, p in source.drawn() if e["name"] == name and e["box"][0] > 0.0 and e["box"][4] > 0.0)[..., :3]
    a, b = soup.reshape(-1, 3), np.roll(soup, -1, axis=1).reshape(-1, 3)
    xs = np.linspace(a[:, 0].min() + 0.05, a[:, 0].max() - 0.05, 120)
    lead, trail = np.empty(120), np.empty(120)
    for k, x in enumerate(xs):
        cuts = (a[:, 0] - x) * (b[:, 0] - x) < 0.0
        z = a[cuts, 2] + (x - a[cuts, 0]) / (b[cuts, 0] - a[cuts, 0]) * (b[cuts, 2] - a[cuts, 2])
        lead[k], trail[k] = z.min(), z.max()
    return xs, lead, trail


@functools.lru_cache(maxsize=2)
def _plan_lines(name: str) -> list[np.ndarray]:
    """The arm's or the wing's bands in meters: (x, z) corners."""
    xs, lead, trail = edges(name)
    out = []
    for line in ARM_DARK if name == "strut" else WING_DARK:
        q = np.array(line)
        a, b = np.interp(q[:, 0], xs, lead), np.interp(q[:, 0], xs, trail)
        v = np.where(q[:, 1] <= 0.0, -0.3, np.where(q[:, 1] >= 1.0, 1.3, q[:, 1]))
        out.append(np.column_stack([q[:, 0], a + v * (b - a)]))
    return out


class Paint:
    """Which paint each point wears, 0 to 1 for each of the colors laid over the bare metal. The last points asked for are kept, since every
    color of a part is asked for in turn."""

    def __init__(self, key: str) -> None:
        self.key = key
        self._last: tuple[object, dict[str, np.ndarray]] = (None, {})

    def cover(self, color: str) -> Cover:
        def of(p: np.ndarray, n: np.ndarray) -> np.ndarray:
            tag = (len(p), *(p[[0, len(p) // 2, -1]].reshape(-1).tolist() if len(p) else ()))
            if self._last[0] != tag:
                self._last = (tag, self._fields(p, n))
            return self._last[1].get(color, np.zeros(len(p)))

        return of

    def _fields(self, p: np.ndarray, n: np.ndarray) -> dict[str, np.ndarray]:
        if self.key.startswith("strut"):
            return self._arm(p, n)
        if self.key.startswith("wing"):
            return self._wing(p, n)
        if self.key.startswith("pod"):
            return self._pod(p, n)
        return self._hull(p, n)

    @staticmethod
    def _banded(field: np.ndarray, dark: np.ndarray, extra: np.ndarray | None = None) -> dict[str, np.ndarray]:
        """Red with dark bands and the tan lines round them, all inside a field (how deep in it each point lies, m)."""
        on = _soft(field)
        line = np.abs(dark) if extra is None else np.minimum(np.abs(dark), np.abs(extra))
        return {"red": on, "dark": on * _soft(dark), "tan": on * _soft(TAN_HALF_M - line)}

    def _hull(self, p: np.ndarray, n: np.ndarray) -> dict[str, np.ndarray]:
        x, z = np.abs(p[:, 0]), p[:, 2]
        lines = _hull_lines()
        to_rim = (np.interp(z, *np.array(RIM).T) - x) * _across(RIM, z) - RIM_M
        to_trench = _off_trench(x, z) - TRENCH_EDGE_M
        flat = np.abs(n[:, 1]) > 0.35
        field = np.where(flat, np.minimum(np.minimum(to_rim, to_trench), np.minimum(z - FIELD_Z[0], FIELD_Z[1] - z)), -9.0)
        bare = _deepest(z, x, lines["bare"])
        field = np.minimum(field, -bare)
        green = np.minimum(z - GREEN_Z[0], GREEN_Z[1] - z)
        out = self._banded(field, np.minimum(_deepest(z, x, lines["dark"]), -green), green)
        on = _soft(field)
        dots = np.max([DOT_M - hypot(z - a, x - b) for a, b in DOTS], axis=0)
        hook = _inside(z, x, np.array(HOOK))
        out["green"] = on * _soft(green)
        out["on_green"] = on * _soft(np.maximum(dots, hook))
        out["tan"] = np.maximum(out["tan"], on * _soft(0.6 * TAN_HALF_M - np.abs(hook)))
        return out

    def _arm(self, p: np.ndarray, n: np.ndarray) -> dict[str, np.ndarray]:
        x, z = np.abs(p[:, 0]), p[:, 2]
        xs, lead, trail = edges("strut")
        outward = n[:, 1] * np.sign(p[:, 1]) > 0.25
        front, back = z - np.interp(x, xs, lead), np.interp(x, xs, trail) - z
        rim = np.clip(7.0 * (190.0 - x) / 110.0, 0.0, 7.0)  # bare metal along the front edge, running out along the arm
        out = self._banded(np.where(outward, np.minimum(front - rim, back + 2.0), -9.0), _deepest(x, z, _plan_lines("strut")))
        out["soot"] = np.where(outward, 0.0, 1.0)
        return out

    def _wing(self, p: np.ndarray, n: np.ndarray) -> dict[str, np.ndarray]:
        x, z = np.abs(p[:, 0]), p[:, 2]
        out = self._banded(np.full(len(p), 5.0), _deepest(x, z, _plan_lines("wing")))
        flat = np.abs(n[:, 1]) > 0.35
        return {k: v if k == "red" else v * flat for k, v in out.items()}

    def _pod(self, p: np.ndarray, n: np.ndarray) -> dict[str, np.ndarray]:
        x, z = np.abs(p[:, 0]), p[:, 2]
        outward = n[:, 1] * np.sign(p[:, 1]) > 0.25
        field = np.where(outward, np.minimum(np.minimum(z - POD_PAINT_Z[0], POD_PAINT_Z[1] - z), x - 30.0), -9.0)
        out = self._banded(field, _deepest(z, x, [np.array(q) for q in POD_DARK]))
        out["soot"] = np.where(outward & ((z < POD_PAINT_Z[0]) | (z > POD_PAINT_Z[1])), 0.0, 1.0) * (1.0 - out["red"])
        return out


# --- the wear ----------------------------------------------------------------------------------------------------------------------
def grime(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Soft dark blotches a few dozen meters across, and streaks that run along the ship."""
    blotch = 0.6 * _noise(p * np.array([1.0, 1.0, 0.7]), 21.0, 3) + 0.4 * _noise(p, 8.0, 4)
    streak = _noise(p * np.array([1.0, 1.0, 0.055]), 2.6, 5)
    return np.clip((blotch - 0.42) / 0.40, 0.0, 1.0) * 0.6 + np.clip((streak - 0.52) / 0.36, 0.0, 1.0) * 0.6


FADE_M = (12.0, 5.5)  # the plates that faded apart: along and across the ship


def faded(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The paint worn plate by plate, each by its own amount, and scuffed a few meters at a time."""
    side = np.where(np.abs(n[:, 1]) > 0.35, p[:, 0], p[:, 1])
    row = np.floor(side / FADE_M[1])
    along = p[:, 2] / FADE_M[0] + 0.5 * _hash(row, row, np.full(len(p), 31))
    plate = _hash(np.floor(along), row, np.full(len(p), 32))
    scuff = np.clip((_noise(p * np.array([1.0, 1.0, 0.45]), 2.2, 33) - 0.36) / 0.4, 0.0, 1.0)
    return 0.55 * plate**1.6 + 0.6 * scuff


def soot(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Dirt on the hull's skin toward the trenches."""
    x, z = np.abs(p[:, 0]), p[:, 2]
    off = np.maximum(_off_trench(x, z), 0.0)
    return np.clip(1.0 - off / 26.0, 0.0, 1.0) ** 1.5 * (0.35 + 0.65 * _noise(p, 6.0, 9)) * (np.abs(n[:, 1]) > 0.35)


def _lanes(p: np.ndarray, count: int) -> tuple[np.ndarray, np.ndarray]:
    """The lanes along a bow tube: which one each point lies in, counted round the tube, and how far across it (0 to 1)."""
    ax, ay = hull.CAP_AT
    turn = (np.arctan2(p[:, 1] - ay, np.abs(p[:, 0]) - ax) / (2.0 * np.pi) + 0.5) * count
    lane = np.minimum(np.floor(turn), count - 1.0)
    return lane, turn - lane


STRIPE_LANES, STRIPE_M, STRIPE_END_Z = 16, 21.0, 262.0


def tube_stripes(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """What is left of the red on the bow's two tubes: whole at the cap, then narrow stripes along them that taper to both ends, fewer and
    fainter aft."""
    lane, across = _lanes(p, STRIPE_LANES)
    tag = lambda k: np.full(len(p), k)  # noqa: E731
    run = (p[:, 2] - hull.CAP_Z) / STRIPE_M + _hash(lane, tag(3), tag(41))
    piece = np.floor(run)
    along = run - piece
    gone = np.clip((p[:, 2] - hull.CAP_Z - 6.0) / (STRIPE_END_Z - hull.CAP_Z - 6.0), 0.0, 1.0)
    there = _hash(lane, piece, tag(42)) > 0.30 + 0.62 * gone
    wide = (0.15 + 0.10 * (1.0 - gone) ** 4 + 0.13 * _hash(lane, piece, tag(43))) * np.sqrt(np.clip(4.0 * along * (0.86 - along) / 0.74, 0.0, 1.0))  # half its lane's share
    lane_m = 2.0 * np.pi * 11.0 / STRIPE_LANES
    stripe = there * _soft((wide - np.abs(across - 0.5 - 0.16 * (_hash(lane, piece, tag(44)) - 0.5))) * lane_m, 0.45) * (wide > 0.02) * (1.0 - 0.75 * gone)
    collar = _soft(8.0 + 12.0 * (_noise(p * np.array([1.0, 1.0, 0.16]), 3.2, 8) - 0.35) - (p[:, 2] - hull.CAP_Z), 1.2)
    worn = 0.62 + 0.38 * _noise(p * np.array([1.0, 1.0, 0.12]), 3.0, 8)
    return np.maximum(stripe, collar) * worn * (np.abs(n[:, 2]) < 0.7)


def scorched(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Burn marks on the red caps: a ring round the lens, tongues drawn back from it, and blotches."""
    ax, ay = hull.CAP_AT
    x, y = np.abs(p[:, 0]) - ax, p[:, 1] - ay
    off = np.maximum(hypot(x, y) - hull.LENS_R, 0.0)
    turn = np.arctan2(y, x)
    tongue = _noise(np.column_stack([3.2 * np.cos(turn), 3.2 * np.sin(turn), 0.05 * off + np.sign(p[:, 0]) * 7.0]), 1.0, 51)
    ring = np.clip(1.0 - off / (1.5 + 13.0 * np.clip(tongue - 0.36, 0.0, 1.0)), 0.0, 1.0)
    blotch = np.clip((0.6 * _noise(p, 5.0, 52) + 0.4 * _noise(p, 1.7, 53) - 0.535) / 0.12, 0.0, 1.0)
    streak = np.clip((_noise(p * np.array([1.0, 1.0, 0.14]), 1.9, 54) - 0.60) / 0.14, 0.0, 1.0)
    return (p[:, 2] < hull.CAP_Z + 4.0) * np.clip(np.maximum(np.sqrt(ring), np.maximum(0.9 * blotch, 0.75 * streak)), 0.0, 1.0)


# --- the machinery -----------------------------------------------------------------------------------------------------------------
SLAT_Z, SLAT_PITCH_M, SLAT_HALF_M, SLAT_Y = 763.0, 8.4, 2.3, (19.5, 43.0)  # the dark slats across the reactor house's sides
DOME_Z, DOME_GAPS_DEG = 418.6, (-146.0, -104.0, -62.0, -20.0, 21.0, 63.0, 131.0, 173.0)  # the magazine dome's axis, and the bearings of the hollows between its raised ribs


def slats(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Six dark slats over each of the reactor house's sides."""
    k = np.round((p[:, 2] - SLAT_Z) / SLAT_PITCH_M)
    on = (k >= 0.0) & (k <= 5.0) & (np.abs(p[:, 0]) > 27.5) & (np.abs(n[:, 0]) > 0.4) & (p[:, 0] * n[:, 0] > 0.0)
    return on * _soft(SLAT_HALF_M - np.abs(p[:, 2] - SLAT_Z - SLAT_PITCH_M * k), 0.4) * _soft(np.minimum(p[:, 1] - SLAT_Y[0], SLAT_Y[1] - p[:, 1]), 0.5)


def house_stain(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Red-orange stains on the house: along its aft edge and in runs down its sides."""
    on = (p[:, 1] > 20.9) & (p[:, 2] > 748.0) & (p[:, 2] < 822.0) & (np.abs(p[:, 0]) > 25.0)
    aft = np.clip((p[:, 2] - 806.0) / 15.0, 0.0, 1.0)
    run = np.clip((_noise(p * np.array([1.0, 0.18, 1.0]), 3.4, 61) - 0.50) / 0.25, 0.0, 1.0)
    return on * np.clip(0.9 * aft * (0.35 + 0.65 * _noise(p, 4.0, 62)) + 0.45 * run * (0.3 + 0.7 * aft), 0.0, 1.0)


def dome_stain(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The same stain over the root of the upper engine, where it swells out of the trench between the house's two halves."""
    along = np.clip((p[:, 2] - 742.0) / 40.0, 0.0, 1.0) * np.clip((884.0 - p[:, 2]) / 28.0, 0.0, 1.0)
    side = np.clip((np.abs(p[:, 0]) - 6.0) / 14.0, 0.0, 1.0)
    patch = np.clip((0.55 * _noise(p * np.array([1.0, 1.0, 0.45]), 11.0, 63) + 0.45 * _noise(p * np.array([1.0, 1.0, 0.2]), 3.0, 64) - 0.43) / 0.12, 0.0, 1.0)
    return along * (0.25 + 0.75 * side) * patch * (p[:, 1] > 16.0)


def dome_gaps(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Black down the middle of the hollows between the magazine dome's ribs, upper and lower side."""
    r = hypot(p[:, 0], p[:, 2] - DOME_Z)
    turn = np.arctan2(p[:, 2] - DOME_Z, p[:, 0]) / (2.0 * np.pi)
    off = np.min([np.abs(turn - at / 360.0 - np.round(turn - at / 360.0)) for at in DOME_GAPS_DEG], axis=0) * 2.0 * np.pi * r
    on = (r < 50.0) & (r > 9.0) & (np.abs(p[:, 1]) > 8.0)
    return on * _soft(4.2 * np.clip((r - 9.0) / 28.0, 0.0, 1.0) - off, 0.7)


def throat_plates(p: np.ndarray, n: np.ndarray, name: str) -> np.ndarray:
    """The dark joints of the plates inside a nozzle, and the burn toward its floor: what shows of it when no engine runs."""
    inside, reach, up = _in_throat(p, n, name)
    ax, ay = hull.ENGINES[name]
    turn = (np.arctan2(p[:, 1] - ay, p[:, 0] - ax) / (2.0 * np.pi) + 0.5) * 24.0
    m = 2.0 * np.pi * np.maximum(reach, 0.15) * hull.THROAT_R[0] / 24.0
    joint = _soft(0.42 - np.abs(turn - np.round(turn)) * m, 0.4)
    hoop = np.min([np.abs(np.where(up > 0.6, up - at, reach * hull.THROAT_R[0] - at)) for at in (6.0, 11.5)], axis=0)
    return inside * np.clip(np.maximum(np.maximum(joint, _soft(0.4 - hoop, 0.4)), 0.68 * _fade(-up / 9.0) * _fade(-((reach / 0.9) ** 2)) + 0.25 * _noise(p, 2.4, 71)), 0.0, 1.0)


def machinery_shade(key: str) -> Cover:
    """The painted dark on a module's machinery (``narn_gquan_shade.py``), its insides and the painted hull left out."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        dark = shade.shade(p, n)
        if key == "halls":
            middle = np.where(p[:, 1] < -1.9, hull.HALLS["low"], hull.HALLS["top"])
            outside = (np.abs(p[:, 1] - middle) > hull.HALL_HALF_H + 0.3) | (np.abs(p[:, 0]) > hull.HALL_HALF_W + 0.3)
            return dark * outside * (p[:, 2] > hull.HALL_MOUTH_Z + 0.6)
        if key in hull.ENGINES:
            return dark * ~_in_throat(p, n, key)[0] * np.clip((1052.0 - p[:, 2]) / 12.0, 0.45, 1.0)
        if key.startswith("hull"):
            step = (n[:, 2] < -0.65) & (p[:, 2] > 815.0) & (p[:, 2] < 840.0)  # turned from most light already: dark only far down
            return dark * (np.abs(n[:, 1]) < 0.35) * (_off_trench(np.abs(p[:, 0]), p[:, 2]) < 1.5) * np.where(step, np.clip((shade.depth(p) - 14.0) / 16.0, 0.0, 1.0), 1.0)
        return dark

    return cover


# --- the light ---------------------------------------------------------------------------------------------------------------------
@dataclass(frozen=True)
class Lights:
    """The colors (linear) and strengths of what burns on the hull."""

    window: tuple[Vec3, float]  # the rim's lamps
    window_glow: float  # the soft light round each, a share of its own strength
    amber: tuple[Vec3, float]  # the stern bulkhead's cells
    bay: tuple[Vec3, float]
    red_lamp: tuple[Vec3, float]  # its radius, m
    red_core: tuple[Vec3, float]
    pod_lamp: tuple[Vec3, float]


# The rim's lamps in two kinds of rows: loose clusters along most of it, and a dense lattice over the middle third. Each: from and to (z), the
# pitch, a lamp's size, the rows' heights, how many groups of five and how many lamps of a group burn, and how far each second row is shifted.
LAMPS = (
    ((120.0, 262.0), 6.2, (1.9, 0.75), (-4.6, -1.2), 0.62, 0.75, 0.0),
    ((262.0, 520.0), 3.3, (1.75, 0.72), (-5.6, -3.9, -2.2, -0.5), 0.92, 0.70, 0.5),
    ((520.0, 760.0), 6.2, (1.9, 0.75), (-4.6, -1.2), 0.62, 0.75, 0.0),
)
PANE_OFF_M = 0.15


@functools.lru_cache(maxsize=1)
def panes() -> dict[str, np.ndarray]:
    """The rim's lamps as thin panes on the hull, by module: real faces, so they stay sharp where a texel is as big as a lamp is high."""
    out: dict[str, np.ndarray] = {}
    rz, rx = np.array(RIM).T
    for key in ("hull_prow_r", "hull_core", "hull_quarter_r"):
        tris = np.concatenate([p for _, p in hull.regions()[key][1]])[..., :3]
        box = tris.min(axis=(0, 1)), tris.max(axis=(0, 1))
        tris = tris[(np.abs(tris[..., 1]).min(axis=1) < 9.0) & (tris[..., 0].max(axis=1) > 60.0)]
        faces = []
        for (z0, z1), pitch, size, rows, grouped, burning, shift in LAMPS:
            for row, y in enumerate(rows):
                z = np.arange(z0, z1, pitch) + shift * pitch * (row % 2)
                cell = np.round(z / pitch).astype(int)
                group = _hash(cell // 5, np.full(len(cell), row), np.full(len(cell), 11)) < grouped  # clusters with dark gaps between them
                lit = group & (_hash(cell, np.full(len(cell), row), np.full(len(cell), 12)) < burning) & (z > box[0][2] + 3.0) & (z < box[1][2] - 3.0)
                if not lit.any():
                    continue
                corners = [np.column_stack([np.interp(z[lit] + dz, rz, rx) + 20.0, np.full(lit.sum(), y + dy), z[lit] + dz])
                           for dz, dy in ((-0.5 * size[0], -0.5 * size[1]), (0.5 * size[0], -0.5 * size[1]), (0.5 * size[0], 0.5 * size[1]), (-0.5 * size[0], 0.5 * size[1]))]  # fmt: skip
                start = np.stack(corners, axis=1).reshape(-1, 3)
                far = _hit(tris, start, np.tile([-1.0, 0.0, 0.0], (len(start), 1))).reshape(-1, 4)
                good = np.isfinite(far).all(axis=1) & (np.ptp(np.where(np.isfinite(far), far, 1e6), axis=1) < 2.5)
                quad = (start - np.where(np.isfinite(far), far, 0.0).reshape(-1)[:, None] * np.array([1.0, 0.0, 0.0])).reshape(-1, 4, 3)[good]
                if not len(quad):
                    continue
                n = np.cross(quad[:, 1] - quad[:, 0], quad[:, 3] - quad[:, 0])
                n /= np.sqrt((n * n).sum(axis=1, keepdims=True))
                n = np.where(n[:, :1] < 0.0, -n, n)
                quad = quad + PANE_OFF_M * n[:, None]
                for a, b, c in ((0, 2, 1), (0, 3, 2)):
                    f = np.concatenate([quad[:, [a, b, c]], np.repeat(n[:, None], 3, axis=1)], axis=2)
                    m = np.cross(f[:, 1, :3] - f[:, 0, :3], f[:, 2, :3] - f[:, 0, :3])
                    f = np.where(((m * n).sum(axis=1) < 0.0)[:, None, None], f[:, ::-1], f)
                    faces.append(f)
        found = np.concatenate(faces)
        flip = np.array([-1.0, 1.0, 1.0, -1.0, 1.0, 1.0])
        port = (found * flip)[:, ::-1]
        if key == "hull_core":
            out[key] = np.concatenate([found, port])
        else:
            out[key], out[key[:-1] + "l"] = found, port
    return out


def pane_glow(key: str) -> Cover:
    """Soft light on the hull round a module's lamps. From afar a pane is thinner than a pixel and drops out; this light lies in the maps,
    which are filtered, so the row keeps its brightness."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        middles = panes()[key][..., :3].mean(axis=1)
        out, reach = np.zeros(len(p)), 3.0
        near = np.flatnonzero((np.abs(p[:, 1] + 3.0) < 9.0) & (np.abs(p[:, 0]) > 85.0))
        near = near[np.argsort(p[near, 2], kind="stable")]
        z = p[near, 2]
        for m in middles:
            i, j = np.searchsorted(z, (m[2] - reach, m[2] + reach))
            d = p[near[i:j]] - m
            out[near[i:j]] = np.maximum(out[near[i:j]], np.clip(1.0 - np.sqrt((d * d).sum(axis=1)) / reach, 0.0, 1.0) ** 2)
        return out

    return cover


AMBER_Y, AMBER_X, AMBER_PITCH_M = (-49.0, -12.0), 88.0, 4.0  # the lit part of the stern's lower bulkhead


def amber(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The lit cells of the lower bulkhead between the trench's aft arms: tall windows between posts, two decks, some of them dim."""
    y, x = p[:, 1], p[:, 0]
    on = (n[:, 2] > 0.9) & (np.abs(p[:, 2] - 634.1) < 1.5) & (y > AMBER_Y[0]) & (y < AMBER_Y[1]) & (np.abs(x) < AMBER_X)
    u = x / AMBER_PITCH_M
    v = (y - AMBER_Y[0]) / (0.25 * (AMBER_Y[1] - AMBER_Y[0]))
    i, j = np.floor(u), np.floor(v)
    pane = _soft(np.minimum(u - i, i + 1.0 - u) * AMBER_PITCH_M - 0.7) * _soft(np.minimum(v - j, j + 1.0 - v) * 9.25 - 0.9)
    return on * (0.12 + 0.88 * pane * (0.25 + 0.75 * _hash(i + 100.0, j, np.full(len(p), 21))))


def bay_light(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The halls lit from their roof lamps: bright along the roof and in pools on the deck, dying away toward the mouth."""
    middle = np.where(p[:, 1] < -1.9, hull.HALLS["low"], hull.HALLS["top"])
    y = p[:, 1] - middle
    inside = (np.abs(y) < hull.HALL_HALF_H + 0.3) & (np.abs(p[:, 0]) < hull.HALL_HALF_W + 0.3) & (p[:, 2] > hull.HALL_MOUTH_Z + 0.5) & (p[:, 2] < hull.HALL_WALL_Z + 0.5)
    inward = (y * n[:, 1] + p[:, 0] * n[:, 0] * 0.35 < 0.1) | (np.abs(n[:, 2]) > 0.5)
    x = np.minimum(np.abs(p[:, 0] - 6.0), np.abs(p[:, 0] + 6.0))
    drop = hull.HALL_HALF_H - y
    reach = 1.0 / (1.0 + ((x * x + drop * drop) / 90.0))
    deep = np.clip((p[:, 2] - hull.HALL_MOUTH_Z) / 55.0, 0.0, 1.0)
    return inside * inward * reach * (0.18 + 0.82 * deep)


LANE_M = 0.35


def deck_lines(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The launch lane's edges and its dashed middle, and the outline of each standing place, painted on the halls' decks."""
    middle = np.where(p[:, 1] < -1.9, hull.HALLS["low"], hull.HALLS["top"])
    deck = (np.abs(p[:, 1] - middle + hull.HALL_HALF_H) < 0.15) & (n[:, 1] > 0.9) & (p[:, 2] > hull.HALL_MOUTH_Z) & (p[:, 2] < hull.HALL_WALL_Z)
    x, z = np.abs(p[:, 0]), p[:, 2]
    line = _soft(LANE_M - np.abs(x - hull.LANE_HALF_M + 0.6), 0.1)
    line = np.maximum(line, _soft(LANE_M - x, 0.1) * (np.mod(z, 12.0) < 7.0))
    for at in hull.BERTH_Z:
        line = np.maximum(line, _soft(LANE_M - np.abs(np.abs(z - at) - 0.5 * hull.BERTH_M[2]), 0.1) * (x > hull.LANE_HALF_M - 0.6))
    return deck * line


def _in_throat(p: np.ndarray, n: np.ndarray, name: str) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Which points lie in a nozzle's throat, how far off its axis (1 at the floor's rim), and how far up from its floor (m)."""
    ax, ay = hull.ENGINES[name]
    (floor, mouth), (r0, r1) = hull.THROAT_Z, hull.THROAT_R
    dx, dy, up = p[:, 0] - ax, p[:, 1] - ay, p[:, 2] - floor
    reach = hypot(dx, dy)
    inward = dx * n[:, 0] + dy * n[:, 1] < 0.0
    on_floor = (n[:, 2] > 0.7) & (np.abs(up) < 1.0)
    inside = (up > -1.0) & (p[:, 2] < mouth - 0.2) & (reach < r0 + (r1 - r0) * np.clip(up / (mouth - floor), 0.0, 1.0) + 1.5) & (inward | on_floor)
    return inside, reach / r0, np.maximum(up, 0.0)


# The red lamps: over the stern on the trench's edge, and under it on the lower engines' flanks (starboard; port mirrored).
RED_TOP, RED_LOW = (102.0, 46.5, 750.0), (68.0, -38.0, 700.0)
POD_LAMPS = ((11.0, 548.0), (11.0, 584.0))  # under the lower pod (x, z)


def points_on(lights: Lights) -> Callable[[str], list[cp.Hardpoint]]:
    """The lights and engines a module of the hull carries."""

    def lamp(name: str, at: tuple[float, float, float], way: tuple[float, float, float]) -> list[cp.Hardpoint]:
        return [fittings.tip_light(f"lamp_{name}", at, way, *lights.red_lamp), fittings.tip_light(f"lamp_{name}_core", at, way, *lights.red_core)]

    def points(key: str) -> list[cp.Hardpoint]:
        if key in hull.ENGINES:
            ax, ay = hull.ENGINES[key]
            (floor, mouth), (floor_r, mouth_r) = hull.THROAT_Z, hull.THROAT_R
            throat = cp.throat(mouth_r, mouth_r, round(floor_r / mouth_r, 3), round(mouth - floor, 2))
            return [cp.Hardpoint(key, cp.ENGINE, (ax, ay, mouth), hull.AHEAD, hull.UP, {"share": 0.34 if key == "engine_top" else 0.33, "radius_m": mouth_r, "throat": throat})]
        side = 1.0 if key.endswith("_r") else -1.0
        if key.startswith("hull_quarter"):
            x, y, z = RED_TOP
            return lamp(f"red_top{key[-2:]}", (side * x, y, z), hull.UP)
        if key == "solids_reactor":
            x, y, z = RED_LOW
            return [h for s, t in ((1.0, "r"), (-1.0, "l")) for h in lamp(f"red_low_{t}", (s * x, y, z), (s, 0.0, 0.0))]
        if key == "pod_low":
            return [fittings.tip_light(f"lamp_pod_{k}_{t}", (s * x, pod_under(x, z), z), (0.0, -1.0, 0.0), *lights.pod_lamp, 0.6) for k, (x, z) in enumerate(POD_LAMPS) for s, t in ((1.0, "r"), (-1.0, "l"))]
        return []

    return points


@functools.lru_cache(maxsize=8)
def pod_under(x: float, z: float) -> float:
    """The height of the lower pod's underside at a place."""
    tris = next(p for e, p in source.drawn() if e["name"] == "pod" and e["box"][1] < 0.0)[..., :3]
    far = _hit(tris, np.array([[x, -120.0, z]]), np.array([[0.0, 1.0, 0.0]]))[0]
    return float(-120.0 + far) if np.isfinite(far) else -80.0


@dataclass(frozen=True)
class Trims:
    """The colors laid over the hull's bare metal (linear), and how strongly the wear lies on them."""

    red: Vec3
    dark: Vec3
    green: Vec3
    tan: Vec3
    dirt: Vec3
    black: Vec3
    line: Vec3  # the halls' deck lines
    grime: float
    soot: float
    fade: float
    tube: Vec3  # the stripes along the bow's tubes
    burn: Vec3
    stain: Vec3


HULLS = ("hull_core", "hull_prow_r", "hull_prow_l", "hull_quarter_r", "hull_quarter_l", "fittings_core")
ARMS = ("strut_top_r", "strut_top_l", "strut_low_r", "strut_low_l")
WINGS = ("wing_r", "wing_l")
PODS = ("pod_top", "pod_low")
MACHINERY = ("tube_r", "tube_l", "halls", "solids_bow", "fittings_bow", "solids_magazine", "fittings_magazine", "solids_reactor", "fittings_reactor", "engine_top", "engine_r", "engine_l",
             "fittings_engine_top", "fittings_engine_r", "fittings_engine_l", "hull_core", "hull_prow_r", "hull_prow_l", "hull_quarter_r", "hull_quarter_l")  # fmt: skip
PLAIN = ("wing_pod_r", "wing_pod_l", "tail_r", "tail_l")


def markings(trims: Trims, lights: Lights) -> tuple[tuple[str, Marking], ...]:
    """What the hull's maps bake."""
    out = []

    def times(strength: float, cover: Cover) -> Cover:
        return lambda p, n: strength * cover(p, n)

    for key in (*HULLS, *ARMS, *WINGS, *PODS):
        paint = Paint(key)
        layers = [("red", trims.red), ("dark", trims.dark)]
        if key in HULLS:
            layers += [("green", trims.green), ("on_green", trims.red)]
        layers.append(("tan", trims.tan))
        if key in ARMS or key in PODS:
            layers.append(("soot", trims.black))
        out += [(key, Marking.paint(key, color, paint.cover(name), placed=True)) for name, color in layers]
    out += [(key, Marking.paint(key, trims.dirt, times(trims.grime, grime), placed=True)) for key in (*HULLS, *ARMS, *WINGS, *PODS, *PLAIN)]
    out += [(key, Marking.paint(key, trims.dirt, times(trims.fade, faded), placed=True)) for key in (*HULLS, *ARMS, *WINGS, *PODS, *PLAIN)]
    out += [(key, Marking.paint(key, trims.dirt, times(trims.soot, soot), placed=True)) for key in HULLS]
    out += [(key, Marking.paint(key, trims.tube, tube_stripes, placed=True)) for key in ("tube_r", "tube_l")]
    out += [(key, Marking.paint(key, trims.burn, scorched, placed=True)) for key in ("tube_r", "tube_l")]
    out.append(("halls", Marking.paint("halls", trims.line, deck_lines, placed=True)))
    out += [("solids_reactor", Marking.paint("solids_reactor", color, cover, placed=True)) for color, cover in ((trims.stain, house_stain), (trims.burn, slats))]
    out.append(("solids_magazine", Marking.paint("solids_magazine", trims.burn, dome_gaps, placed=True)))
    out.append(("engine_top", Marking.paint("engine_top", trims.stain, dome_stain, placed=True)))
    out += [(name, Marking.paint(name, trims.burn, lambda p, n, name=name: throat_plates(p, n, name), placed=True)) for name in hull.ENGINES]
    out += [(key, Marking.paint(key, trims.burn, machinery_shade(key), placed=True)) for key in MACHINERY]
    color, strength = lights.window
    out += [(key, Marking.glow(key, color, lights.window_glow * strength, pane_glow(key))) for key in panes()]
    out.append(("hull_core", Marking.glow("hull_core", *lights.amber, amber)))
    out += [(key, Marking.glow(key, *lights.bay, bay_light)) for key in ("halls", "fittings_halls")]
    return tuple(out)


__all__ = ["DARK", "Lights", "Paint", "RED_LOW", "RED_TOP", "RIM", "Trims", "amber", "bay_light", "deck_lines", "edges", "grime", "markings", "pane_glow",
           "panes", "points_on", "soot"]
