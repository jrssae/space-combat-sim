"""What is painted and lit on the Explorer, in the manner of the show's stills (nothing of them is copied; every pattern is drawn here):

* **arc panels:** yellow and red stripes at 45 degrees, straight on one half of each panel and bent on the other, a black band round the
  middle with the ship's name on the first pair, and a lamp's warm pool under each band. A flood lamp stands out on an arm over each name
  and lights it with the panel round it;
* **bow hall:** the same stripes on its sides, thin ones over its floor and roof;
* **fighter bays:** yellow and red checks on the walls, thin stripes on the roof, lane lines on the deck, dark toward the back;
* **corner tanks:** three rings of red and white checks each;
* **dome:** blue-gray checks and rows of cream windows over the lips of its tiers;
* **engine pods:** orange grills in front. The nozzles are dark: the game lights them under thrust;
* **wheel:** plates in rays, a paler rim; **wear:** soft dirt and streaks over all of it;
* **lamps:** white points on the tips of some antennas.

Frame and numbers as ``parts/ea_explorer_hull.py``'s.
"""

from __future__ import annotations

import functools
from collections.abc import Callable
from dataclasses import dataclass

import numpy as np

from ..core.markings import Marking, Vec3
from ..core.portable_math import hypot
from ..styles import Style
from . import capital as cp
from . import capital_fittings as fittings
from . import capital_lofts as lofts
from . import capital_solids as cs
from . import ea_explorer_hull as hull
from . import ea_explorer_middle as middle
from . import ea_explorer_source as source
from .capital_hull import HullRoles
from .centauri_primus_marks import _hash, _noise
from .ea_hyperion_marks import FLOOD_LAMP, Flood
from .ea_nova_marks import FLOOD_RGB, _linear

Cover = Callable[[np.ndarray, np.ndarray], np.ndarray]
SOFT_M = 0.35  # an edge fades over a texel or so of the finest paint


def _soft(inside: np.ndarray, soft: float = SOFT_M) -> np.ndarray:
    """1 well inside an edge and 0 well outside, from how far inside a point is (m)."""
    return np.clip(inside / soft + 0.5, 0.0, 1.0)


def _stripes(phase: np.ndarray, pitch: float, share: float, soft: float = SOFT_M) -> np.ndarray:
    """Stripes across ``phase`` (m), each ``share`` of the pitch wide."""
    t = phase / pitch
    off = np.abs(t - np.floor(t) - 0.5) * pitch
    return _soft(0.5 * share * pitch - off, soft)


def _checks(u: np.ndarray, v: np.ndarray, size: tuple[float, float], soft: float = SOFT_M) -> np.ndarray:
    """A chessboard's dark squares; ``u`` and ``v`` in m."""
    a, b = u / size[0], v / size[1]
    i, j = np.floor(a), np.floor(b)
    edge = np.minimum(np.minimum(a - i, i + 1.0 - a) * size[0], np.minimum(b - j, j + 1.0 - b) * size[1])
    dark = np.mod(i + j, 2.0) < 0.5
    return np.where(dark, 0.5 + np.clip(edge / soft, 0.0, 0.5), 0.5 - np.clip(edge / soft, 0.0, 0.5))


# --- the arc panels ----------------------------------------------------------------------------------------------------------------
BAND_HALF_M = 24.5
ARC = ((24.5, 0.0), (83.0, 58.9), (159.0, 139.0), (220.0, 212.0), (263.7, 279.8))  # height off the middle line, and the way along the arc
STRIPE_M, RED_SHARE = 76.0, 0.5  # a red and a yellow stripe along the ship
KNEE_M, KNEE_SLOPE = 118.0, -0.35  # where the bent half's stripes turn, and how they run on
PANEL_Z = ((427.5, 663.5), (721.0, 909.0), (967.0, 1154.0), (1212.0, 1448.0))


def panel_red(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The red stripes. The starboard panels are the port ones turned half round, so the lower half is bent to port and the upper to starboard."""
    x, y, z = p.T
    s = np.interp(np.abs(y), *np.array(ARC).T)
    bent = x * y > 0.0
    phase = np.where(bent & (s > KNEE_M), z + KNEE_M + KNEE_SLOPE * (s - KNEE_M), z + s)
    return _stripes(phase, STRIPE_M, RED_SHARE) * (np.abs(y) > BAND_HALF_M)


def panel_band(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The black band round the middle of each panel, on its outer side."""
    return _soft(BAND_HALF_M - 0.2 - np.abs(p[:, 1])) * (p[:, 0] * n[:, 0] > 0.0)


def panel_rim(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The bare edge round each panel's outer face, a little of it."""
    out = np.zeros(len(p))
    for a, b in PANEL_Z:
        out = np.maximum(out, _soft(2.6 - np.abs(p[:, 2] - b)))
        if a > 500.0:
            out = np.maximum(out, _soft(2.6 - np.abs(p[:, 2] - a)))
    return out


# --- the hall and the bays ---------------------------------------------------------------------------------------------------------
HALL_STRIPE_M, HALL_THIN_M = 34.0, 14.0


def _hall_sides(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    return hull.in_hall(p, n) & (np.abs(n[:, 0]) > 0.4) & (np.abs(n[:, 2]) < 0.5)


def hall_red(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Stripes that climb into the hall along its sides, and thin ones across its floor and roof."""
    climb = np.where(np.abs(n[:, 0]) > 0.9, p[:, 1], np.sign(p[:, 1]) * (69.7 + hypot(np.abs(p[:, 0]) - 266.0, np.abs(p[:, 1]) - 69.7)))
    side = _stripes(p[:, 2] - climb, HALL_STRIPE_M, 0.5, 0.8)
    flat = _stripes(p[:, 2], HALL_THIN_M, 0.55, 0.8)
    flat_on = hull.in_hall(p, n) & (np.abs(n[:, 1]) > 0.9)
    return np.where(_hall_sides(p, n), side, np.where(flat_on, flat, 0.0))


def hall_dark(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The hall's shade: darker the deeper, the floor and the roof more than the sides, and black at the back."""
    deep = np.clip((p[:, 2] - hull.HALL_Z[0]) / (hull.HALL_Z[1] - hull.HALL_Z[0]), 0.0, 1.0)
    base = np.where(np.abs(n[:, 1]) > 0.9, 0.45, 0.0)
    return hull.in_hall(p, n) * np.where(n[:, 2] < -0.5, 0.985, np.clip(base + 1.35 * deep * (1.6 - 0.6 * deep), 0.0, 0.95))


RIB_Z, RIB_STEP_M, RIB_LONG_M, RIB_M = 413.2, 73.965, 19.8, 24.0  # the hall's ribs: the first one's front, how far apart, how long and how deep


def _on_rib(p: np.ndarray) -> np.ndarray:
    """Whether a point is on a rib of the hall, off the antennas that run past it."""
    along = p[:, 2] - RIB_Z
    at = (along > -0.5) & (along < 6.0 * RIB_STEP_M) & (np.mod(along + 0.5, RIB_STEP_M) < RIB_LONG_M + 1.0)
    return at & ~hull.in_octagon(p[:, 0], p[:, 1], hull.HALL_IN, -RIB_M) & hull.in_octagon(p[:, 0], p[:, 1], hull.HALL_IN, 2.0)


def rib_red(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The wall's stripes run on over the ribs."""
    climb = np.where(np.abs(p[:, 1]) < 69.7, p[:, 1], np.sign(p[:, 1]) * (69.7 + hypot(np.abs(p[:, 0]) - 266.0, np.abs(p[:, 1]) - 69.7)))
    return _on_rib(p) * np.where(np.abs(p[:, 1]) < 118.0, _stripes(p[:, 2] - climb, HALL_STRIPE_M, 0.5, 0.8), _stripes(p[:, 2], HALL_THIN_M, 0.55, 0.8))


def rib_dark(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    deep = np.clip((p[:, 2] - hull.HALL_Z[0]) / (hull.HALL_Z[1] - hull.HALL_Z[0]), 0.0, 1.0)
    return _on_rib(p) * np.clip(np.where(np.abs(p[:, 1]) > 118.0, 0.45, 0.0) + 1.35 * deep * (1.6 - 0.6 * deep), 0.0, 0.95)


BAY_CHECK_M = 11.6


def _bay_frame(p: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Where points lie off the middle of the nearer bay."""
    low = p[:, 1] < 0.5 * (hull.BAYS["bay_top"][1] + hull.BAYS["bay_low"][1])
    return p[:, 0] - hull.BAYS["bay_top"][0], p[:, 1] - np.where(low, hull.BAYS["bay_low"][1], hull.BAYS["bay_top"][1])


def bay_red(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Checks on the bay's sides, up round the slopes, and thin stripes across its roof."""
    x, y = _bay_frame(p)
    up = np.where(np.abs(n[:, 0]) > 0.9, y, np.sign(y) * (18.5 + hypot(np.abs(x) - 74.05, np.abs(y) - 18.5)))
    wall = (np.abs(n[:, 0]) > 0.4) & (np.abs(n[:, 2]) < 0.5)
    roof = (n[:, 1] < -0.9)
    return hull.in_bay(p, n) * np.where(wall, _checks(up + 100.0 * BAY_CHECK_M, p[:, 2] - hull.BAY_Z[0], (BAY_CHECK_M, BAY_CHECK_M + 1.0)), np.where(roof, _stripes(p[:, 2], 6.5, 0.5), 0.0))


def bay_plain(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The deck and the back wall, bare gray."""
    return hull.in_bay(p, n) * ((n[:, 1] > 0.9) | (n[:, 2] < -0.5))


def bay_dark(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The bay's shade toward its back, and its roof in shadow."""
    deep = np.clip((p[:, 2] - hull.BAY_Z[0] - 28.0) / 60.0, 0.0, 1.0)
    return hull.in_bay(p, n) * np.clip(np.where(n[:, 1] < -0.9, 0.35, 0.0) + 0.6 * deep, 0.0, 0.75)


def bay_lines(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The launch lanes' edges and dashed middles on the deck."""
    x, _ = _bay_frame(p)
    out = np.zeros(len(p))
    for lane in hull.LANES:
        off = np.abs(x - lane)
        out = np.maximum(out, np.maximum(_soft(0.6 - np.abs(off - 11.0), 0.5), _soft(0.5 - off, 0.5) * (np.mod(p[:, 2], 11.0) < 6.5)))
    return hull.in_bay(p, n) * (n[:, 1] > 0.9) * out


def bay_light(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The light of the lamps along the bay's roof on its walls and deck."""
    x, y = _bay_frame(p)
    drop = hull.BAY_IN[3][1] - 5.0 - y
    near = np.min([(x - at) ** 2 for at in (-36.0, -12.0, 12.0, 36.0)], axis=0) + drop * drop
    return (hull.in_octagon(x, y, hull.BAY_IN, 1.0) & (p[:, 2] > hull.BAY_Z[0] + 0.2) & (p[:, 2] < hull.BAY_Z[1] + 1.0)) * 1.0 / (1.0 + near / 420.0)


# --- the tanks and the dome --------------------------------------------------------------------------------------------------------
TANK_BANDS, TANK_CHECK_M, TANK_CHECKS = (47.0, 112.0, 177.0), 9.6, 26  # the rings' middles behind the tank's nose


@functools.lru_cache(maxsize=1)
def _tanks() -> np.ndarray:
    """Every corner tank's axis and nose: x, y, z."""
    return np.array([[0.5 * (e["box"][0] + e["box"][3]), 0.5 * (e["box"][1] + e["box"][4]), e["box"][2]] for e in source.entries() if e["name"] == "tank"])


def _on_tank(p: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """How far behind its tank's nose a point is, its turn round the tank (0 to 1), and its distance off the axis."""
    tanks = _tanks()
    which = np.zeros(len(p), dtype=int)
    best = np.full(len(p), np.inf)
    for k, (x, y, z) in enumerate(tanks):
        far = (p[:, 0] - x) ** 2 + (p[:, 1] - y) ** 2 + 1e6 * ((p[:, 2] < z - 1.0) | (p[:, 2] > z + 312.0))
        which, best = np.where(far < best, k, which), np.minimum(far, best)
    d = p - tanks[which]
    return d[:, 2], np.arctan2(d[:, 1], d[:, 0]) / (2.0 * np.pi) + 0.5, hypot(d[:, 0], d[:, 1])


def tank_bands(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The white ground of the checked rings."""
    z, _, _ = _on_tank(p)
    return np.max([_soft(TANK_CHECK_M - np.abs(z - at)) for at in TANK_BANDS], axis=0)


def tank_red(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The red squares, two rows a ring."""
    z, turn, r = _on_tank(p)
    around = turn * TANK_CHECKS * TANK_CHECK_M
    return np.max([_soft(TANK_CHECK_M - np.abs(z - at)) * _checks(around, z - at + 10.0 * TANK_CHECK_M, (TANK_CHECK_M, TANK_CHECK_M)) for at in TANK_BANDS], axis=0)


def tank_seams(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The seams of the tank's plates: rings along it and meridians over its nose."""
    z, turn, r = _on_tank(p)
    ring = np.abs(z / 32.5 - np.round(z / 32.5)) * 32.5
    side = np.abs(turn * 16.0 - np.round(turn * 16.0)) * 2.0 * np.pi * r / 16.0
    return np.maximum(_soft(0.5 - ring), _soft(0.45 - side) * (z < 34.0))


DOME_AT = (0.0, 448.0)
DOME_TIERS = ((128.8, 140.5, 206.6), (140.6, 149.0, 198.7), (149.5, 163.8, 190.9), (164.1, 170.4, 179.2), (170.7, 185.6, 171.8), (185.9, 192.2, 156.3), (192.5, 206.0, 147.3), (206.0, 250.0, 128.0))
DOME_SQUARES = 24
BAND_ROWS, WINDOW_ROWS = (0, 1), (4, 6)  # the tiers with a lit band over their lips, and those with a row of windows


def _on_dome(p: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    dx, dz = p[:, 0] - DOME_AT[0], p[:, 2] - DOME_AT[1]
    return hypot(dx, dz), np.arctan2(dz, dx) / (2.0 * np.pi) + 0.5


def dome_checks(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The darker squares of the dome's chessboard, one row a tier."""
    r, turn = _on_dome(p)
    row = np.zeros(len(p))
    for k, (low, _, _) in enumerate(DOME_TIERS):
        row = np.where(p[:, 1] > low - 0.02, k, row)
    size = 2.0 * np.pi * np.maximum(r, 1.0) / DOME_SQUARES
    a = turn * DOME_SQUARES
    i = np.floor(a)
    edge = np.minimum(a - i, i + 1.0 - a) * size
    dark = np.mod(i + row, 2.0) < 0.5
    return (n[:, 1] > 0.1) * np.where(dark, 0.5 + np.clip(edge / 0.8, 0.0, 0.5), 0.5 - np.clip(edge / 0.8, 0.0, 0.5))


def dome_windows(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The two cream bands over the dome's lowest lips, and the rows of windows above them."""
    r, turn = _on_dome(p)
    out = np.zeros(len(p))
    for k in BAND_ROWS:
        low, _, lip = DOME_TIERS[k]
        out = np.maximum(out, _soft(2.0 - np.abs(p[:, 1] - low - 2.4), 0.6) * (np.abs(r - lip) < 8.0))
    for k in WINDOW_ROWS:
        low, _, lip = DOME_TIERS[k]
        count = round(2.0 * np.pi * lip / 13.0)
        t = turn * count
        pane = _soft(4.9 - np.abs(t - np.floor(t) - 0.5) * 2.0 * np.pi * r / count, 0.6)
        up = p[:, 1] - low
        out = np.maximum(out, 0.5 * _soft(1.0 - np.abs(up - 1.5), 0.6) * pane * (np.abs(r - lip) < 8.0) * (0.75 + 0.25 * _hash(np.floor(t), np.full(len(p), k))))
    return out * (n[:, 1] > 0.05)


# --- the stern, the wheel and the wear ---------------------------------------------------------------------------------------------
def slat_cells(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The dark cells of the engine pods' grills."""
    a, b = p[:, 0] / 11.0, p[:, 1] / 11.0
    b = b + 0.5 * np.mod(np.floor(a), 2.0)
    edge = np.minimum(np.minimum(a - np.floor(a), np.floor(a) + 1.0 - a), np.minimum(b - np.floor(b), np.floor(b) + 1.0 - b)) * 11.0
    return np.clip(_soft(edge - 2.2, 1.6) * 0.75 + 0.5 * np.clip((p[:, 2] - 5440.0) / 60.0, 0.0, 1.0), 0.0, 0.95)


def _on_wheel(p: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    dx, dy = p[:, 0] - middle.WHEEL_AT[0], p[:, 1] - middle.WHEEL_AT[1]
    return hypot(dx, dy), np.arctan2(dy, dx) / (2.0 * np.pi) + 0.5, p[:, 2] - middle.WHEEL_AT[2]


RAYS = 54


def wheel_plates(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The wheel's plates in rays, each a little apart in tone, with dark joints."""
    r, turn, z = _on_wheel(p)
    t = turn * RAYS
    i = np.mod(np.round(t), RAYS)
    ring = np.floor((r - 200.0) / 21.0) + 40.0 * np.floor((z + 200.0) / 24.0) * (np.abs(n[:, 2]) < 0.5)
    tone = 0.5 * _hash(np.floor(t), ring, np.full(len(p), 5)) * (_hash(np.floor(t), ring, np.full(len(p), 6)) < 0.55)
    joint = _soft(0.45 - np.abs(t - np.round(t)) * 2.0 * np.pi * r / RAYS, 0.5) * np.where(np.mod(i, 3.0) < 0.5, 0.8, 0.45)
    return np.clip(np.maximum(tone, joint), 0.0, 1.0)


def wheel_grooves(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The dark rings: the step beside the bore, the step under the belts and the waist between them."""
    r, _, z = _on_wheel(p)
    step = (r > 277.0) & (r < 288.0) & (np.abs(z) < 125.0) & (np.abs(z) > 110.0)
    under = _soft(2.2 - np.abs(r - 330.5), 0.8) * (np.abs(z) > 100.0)
    waist = (r < middle.BELT_R - 3.0) & (np.abs(z) < 36.0) & (r > 325.0)
    return np.maximum(np.maximum(0.9 * step, 0.85 * under), 0.7 * waist)


def wheel_rim(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The paler ring beside the bore and the pale band outside the step."""
    r, _, z = _on_wheel(p)
    return np.maximum((r > 262.0) & (r < 278.0) & (np.abs(z) > 120.0), 0.8 * ((r > 333.0) & (r < 352.0) & (np.abs(z) > 100.0))) * 1.0


def throat_plates(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The burn inside the nozzles toward their floors."""
    out = np.zeros(len(p))
    for name in (*(f"{k}_{s}" for k in (*hull.OUTER, *hull.MAIN) for s in "rl"),):
        x, y = hull.axis_of(name)
        (floor, mouth), (_, mouth_r), _, ahead = hull.throat_of(name)
        d = p[:, :2] - (x, y)
        r = hypot(d[:, 0], d[:, 1])
        inside = (r < mouth_r + 1.0) & (p[:, 2] > ahead + 10.0) & (((d * n[:, :2]).sum(axis=1) < 0.0) | (n[:, 2] > 0.3))
        out = np.maximum(out, inside * np.clip(1.0 - (p[:, 2] - floor) / (mouth - floor), 0.25, 1.0))
    return 0.85 * out


def dirt(size: float, seed: int, low: float = 0.5) -> Cover:
    """Soft dirt in patches a few times ``size`` across, drawn out along the ship."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        q = p * np.array([1.0, 1.0, 0.45])
        v = 0.55 * _noise(q, size, seed) + 0.3 * _noise(q, 0.37 * size, seed + 1) + 0.15 * _noise(p, 0.13 * size, seed + 2)
        return np.clip((v - low) / 0.22, 0.0, 1.0)

    return cover


def specks(cell: float, seed: int, share: float) -> Cover:
    """Chips and small scuffs: hard-edged little blotches."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        return np.clip((_noise(p, cell, seed) * 0.6 + _noise(p, 0.45 * cell, seed + 1) * 0.4 - (1.0 - share)) / 0.06, 0.0, 1.0)

    return cover


# --- the lights --------------------------------------------------------------------------------------------------------------------
@dataclass(frozen=True)
class Lights:
    """The colors (linear) and strengths of what burns on the hull."""

    dome: tuple[Vec3, float]
    bay: tuple[Vec3, float]
    flood: tuple[Vec3, float]
    tip: tuple[Vec3, float]  # its radius, m


# A lamp under each panel's band shines down its lower half: how far under the middle and off the panel it stands, and its reach.
FLOOD_Y, FLOOD_OUT_M, FLOOD_REACH_M = -20.0, 16.0, 150.0
TIPS = 8  # how many antenna tips carry a lamp


def _floods() -> list[tuple[str, tuple[float, float, float], tuple[float, float, float]]]:
    """Every panel lamp: the module it lights, where it is and the way it shines."""
    out = []
    for side, tag in ((1.0, "r"), (-1.0, "l")):
        for a, b in PANEL_Z:
            out.append((f"panels_{tag}", (side * (341.6 + FLOOD_OUT_M), FLOOD_Y, 0.5 * (a + b)), (-side * 0.62, -1.0, 0.0)))
    return out


@functools.lru_cache(maxsize=1)
def _tips() -> list[tuple[np.ndarray, np.ndarray]]:
    """The antenna tips that carry a lamp: the longest whips above and below, then the long booms ahead."""
    found = []
    for e in source.entries():
        if e["name"] != "antenna":
            continue
        lo, hi = np.array(e["box"][:3]), np.array(e["box"][3:])
        axis = int(np.argmax(hi - lo))
        middle_at = 0.5 * (lo + hi)
        tip = middle_at.copy()
        way = np.zeros(3)
        way[axis] = (1.0 if middle_at[1] > 0.0 else -1.0) if axis == 1 else -1.0 if middle_at[2] < 800.0 else 1.0
        tip[axis] = hi[axis] if way[axis] > 0.0 else lo[axis]
        found.append((axis, float((hi - lo)[axis]), tip, way))
    whips = sorted((f for f in found if f[0] == 1), key=lambda f: (-round(abs(f[2][1]), 1), f[2][2], f[2][0]))
    booms = sorted((f for f in found if f[0] == 2 and f[3][2] < 0.0), key=lambda f: (round(f[2][2], 1), f[2][1], f[2][0]))
    return [(f[2], f[3]) for f in (*whips[: TIPS - 2], *booms[:2])]


PANEL_X = 341.6
NAME_Z, NAME_HEIGHT_M, NAME_INK = 545.5, 27.0, (0.80, 0.80, 0.78)
# The lamp over the name on an arm out of the panel: its pool lies on the name and on the stripes above and under the band.
NAME_LAMP_Y, NAME_LAMP_OUT_M, NAME_LAMP_M, NAME_ARM_M = 36.0, 52.0, 6.0, 3.2
NAME_FLOOD = Flood(
    "flood_name", (PANEL_X + NAME_LAMP_OUT_M, NAME_LAMP_Y, NAME_Z), (PANEL_X, -12.0, NAME_Z), 74.0, 15.0, 340.0, FLOOD_RGB, 0.9, parts=("panels",), section="panels_r",
    bracket=((PANEL_X - 5.0, NAME_LAMP_Y, NAME_Z - 0.5 * NAME_ARM_M), (PANEL_X + NAME_LAMP_OUT_M + 1.0, NAME_LAMP_Y + NAME_ARM_M, NAME_Z + 0.5 * NAME_ARM_M)),
)  # fmt: skip
ARM = HullRoles(side="steel", deck="steel", keel="steel", cap="steel")


def lamps(s: Style) -> list[cp.Module]:
    """The names' flood lamps on their arms (starboard; their port twins follow). Shots pass through them."""
    f = NAME_FLOOD
    light = fittings.lamp(f"{f.name}_r", "flood", FLOOD_LAMP, f.range_m, NAME_LAMP_M, f.strength).mounted(f.lamp, tuple(f.direction()))
    arm = cs.box(f"{f.name}_arm_r", *f.bracket, s, ARM, skin=cp.SKIN_FITTING)
    return [lofts.greeble(m).in_section(f.section).on_side(cp.RIGHT) for m in (light, arm)]


def points_on(lights: Lights) -> Callable[[str], list[cp.Hardpoint]]:
    """The lights, engines, braking engines, bays and lettering a module of the hull carries."""

    def points(key: str) -> list[cp.Hardpoint]:
        if key.startswith("nozzles"):
            side = key[-2:]
            out = []
            for name, share in ((f"engine_main{side}", 0.23), *((f"{k}{side}", 0.09) for k in hull.OUTER)):
                x, y = hull.axis_of(name)
                (floor, mouth), (floor_r, mouth_r), lip, ahead = hull.throat_of(name)
                out.append(cp.Hardpoint(name, cp.ENGINE, (x, y, mouth), hull.AHEAD, hull.UP, {"share": share, "radius_m": mouth_r, "throat": cp.throat(mouth_r, mouth_r, round(floor_r / mouth_r, 3), round(mouth - floor, 2)), "housing": cp.housing(lip, round(mouth - ahead, 1))}))  # fmt: skip
            return out
        if key == "bays":
            return hull.bay_points(lights.bay[0])
        if key == "tubes":
            return hull.retro_points()
        if key.startswith("panels"):
            side = 1.0 if key.endswith("_r") else -1.0
            at, out = (side * (PANEL_X + 0.15), 0.0, NAME_Z), (side, 0.0, 0.0)
            return [fittings.hull_mark(f"mark_name{key[-2:]}", at, out, hull.UP, NAME_HEIGHT_M, colour=NAME_INK, text="name", stretch=1.15, glow=NAME_FLOOD.glow(at, out, hull.UP, side))]
        if key == "fittings_bow":
            return [fittings.tip_light(f"lamp_tip_{k}", tip, way, *lights.tip) for k, (tip, way) in enumerate(_tips())]
        return []

    return points


@dataclass(frozen=True)
class Trims:
    """The colors laid over the hull's own (linear)."""

    red: Vec3
    red_dull: Vec3  # inside the panels, the hall and the bays
    black: Vec3
    white: Vec3
    tank_red: Vec3
    dome_dark: Vec3
    dirt: Vec3
    rust: Vec3
    pale: Vec3
    deck: Vec3
    line: Vec3


def markings(trims: Trims, lights: Lights) -> tuple[tuple[str, Marking], ...]:
    """What the hull's maps bake."""
    out: list[tuple[str, Marking]] = []

    def paint(key: str, color: Vec3, cover: Cover, strength: float = 1.0) -> None:
        out.append((key, Marking.paint(key, color, cover if strength == 1.0 else lambda p, n: strength * cover(p, n), placed=True)))

    def on_paint(cover: Cover) -> Cover:
        """Only the panels' painted faces, not their thin edges."""
        return lambda p, n: cover(p, n) * (np.abs(n[:, 2]) < 0.3)

    for key in ("panels_r", "panels_l"):
        paint(key, trims.red, on_paint(panel_red))
        paint(key, trims.black, on_paint(panel_band))
        paint(key, trims.pale, on_paint(panel_rim), 0.8)
        paint(key, trims.dirt, dirt(38.0, 11), 0.30)
        paint(key, trims.rust, dirt(9.0, 14, 0.56), 0.35)
        paint(key, trims.dirt, specks(5.0, 17, 0.36), 0.35)
    paint("hull_bow", trims.red_dull, hall_red)
    paint("hull_bow", trims.dirt, dirt(30.0, 21), 0.3)
    paint("hull_bow", trims.black, hall_dark)
    paint("fittings_bow", trims.red_dull, rib_red)
    paint("fittings_bow", trims.black, rib_dark)
    paint("bays", trims.red_dull, bay_red)
    paint("bays", trims.deck, bay_plain)
    paint("bays", trims.line, bay_lines)
    paint("bays", trims.dirt, dirt(12.0, 23), 0.25)
    paint("bays", trims.black, bay_dark)
    for key in ("tanks_r", "tanks_l"):
        paint(key, trims.dirt, tank_seams, 0.5)
        paint(key, trims.dirt, dirt(14.0, 25, 0.46), 0.35)
        paint(key, trims.white, tank_bands)
        paint(key, trims.tank_red, tank_red)
        paint(key, trims.dirt, specks(3.4, 27, 0.38), 0.4)
    paint("dome", trims.dome_dark, dome_checks)
    paint("dome", trims.dirt, dirt(20.0, 29), 0.25)
    for key in ("fittings_slats_r", "fittings_slats_l"):
        paint(key, trims.black, slat_cells)
    for key in ("nozzles_r", "nozzles_l"):
        paint(key, trims.black, throat_plates)
    paint("wheel", trims.pale, wheel_rim, 0.55)
    paint("wheel", trims.dirt, wheel_plates, 0.42)
    paint("wheel", trims.black, wheel_grooves)
    paint("wheel", trims.dirt, dirt(26.0, 31), 0.32)
    for key in ("truss", "blocks", "pods_r", "pods_l", "stern", "tubes", "belly_tanks", "collar", "vanes", "fittings_hangar"):
        paint(key, trims.dirt, dirt(34.0, 33), 0.35)
    out.append(("dome", Marking.glow("dome", *lights.dome, dome_windows)))
    out += [(key, Marking.glow(key, *lights.bay, bay_light)) for key in ("bays", "fittings_bays")]
    f = NAME_FLOOD
    for side, sx in (("r", 1.0), ("l", -1.0)):
        out.append((f"panels_{side}", Marking.flood(f"panels_{side}", (sx * f.lamp[0], *f.lamp[1:]), tuple(f.direction(sx)), f.outer_deg, f.inner_deg, f.range_m, _linear(f.colour), f.strength)))
    color, strength = lights.flood
    out += [(key, Marking.flood(key, at, way, 58.0, 16.0, FLOOD_REACH_M, color, strength)) for key, at, way in _floods()]
    return tuple(out)


__all__ = ["Lights", "NAME_FLOOD", "NAME_Z", "PANEL_Z", "TANK_BANDS", "Trims", "bay_light", "dirt", "lamps", "markings", "panel_band", "panel_red", "points_on", "specks", "tank_red"]
