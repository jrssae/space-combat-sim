"""What is painted and lit on the Drazi Stormfalcon's hull, in the manner of the show's Sunhawk (nothing of its stills is copied; every
pattern is drawn here):

* **plating:** a few dark joints round the bow and the body and along them, blotches, and soft streaks along the ship;
* **bulb:** uneven orange cells in a darker red web, both glowing. It is on the hull's ``drive`` surface, so the game can raise the light;
* **bow:** rows of dim windows on the three blocks in its frame;
* **bay:** the light of the roof lamps on its walls and deck, and the three launch lanes.

Frame and numbers as ``parts/drazi_stormfalcon_hull.py``'s.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass

import numpy as np

from ..core.markings import Marking, Vec3
from ..core.portable_math import hypot
from . import drazi_stormfalcon_bay as bay
from . import drazi_stormfalcon_hull as hull
from .centauri_primus_marks import _hash, _noise

Cover = Callable[[np.ndarray, np.ndarray], np.ndarray]
SOFT_M = 0.35

# --- the plating -------------------------------------------------------------------------------------------------------------------
RINGS_Z = (34.0, 74.0, 141.0, 181.0, 231.0, 276.0, 318.0)  # the joints round the fore hull
JOINT_HALF_M = 0.45
# Joints along it: from and to (z), and the bearing round the hull's middle, degrees up from the beam; the same to port.
RUNS = ((34.0, 141.0, 28.0), (74.0, 181.0, -32.0), (141.0, 231.0, 58.0), (181.0, 318.0, 20.0), (231.0, 356.0, -30.0), (276.0, 356.0, 50.0))
MIDDLE_Y = ((0.0, 19.0), (150.0, 30.0), (357.0, 40.0))  # the height of the fore hull's middle by z


def _soft(depth_m: np.ndarray) -> np.ndarray:
    return np.clip(0.5 + depth_m / (2.0 * SOFT_M), 0.0, 1.0)


def joints(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The dark joints between the fore hull's big plates."""
    z = p[:, 2]
    off = np.min([np.abs(z - at) for at in RINGS_Z], axis=0)
    out = _soft(JOINT_HALF_M - off)
    y = p[:, 1] - np.interp(z, *np.array(MIDDLE_Y).T)
    r = hypot(p[:, 0], y)
    bearing = np.degrees(np.arctan2(y, np.abs(p[:, 0])))
    for a, b, at in RUNS:
        out = np.maximum(out, _soft(JOINT_HALF_M - np.abs(bearing - at) * np.pi / 180.0 * r) * (z > a) * (z < b))
    return out * ~bay.in_hall(p, 0.4)


def grime(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Soft dark blotches some thirty meters across, and streaks that run along the ship."""
    blotch = 0.6 * _noise(p * np.array([1.0, 1.0, 0.6]), 27.0, 3) + 0.4 * _noise(p, 9.0, 4)
    streak = _noise(p * np.array([1.0, 1.0, 0.05]), 2.8, 5)
    return (0.6 * np.clip((blotch - 0.42) / 0.4, 0.0, 1.0) + 0.4 * np.clip((streak - 0.52) / 0.36, 0.0, 1.0)) * ~bay.in_hall(p, 0.4)


# --- the bulb ----------------------------------------------------------------------------------------------------------------------
CELL_M, WEB_HALF_M, CELL_SOFT_M = 9.5, 1.0, 0.5
CLOSED = 0.12  # the share of the cells the web has grown over


def cells(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """How deep each point lies in one of the bulb's glowing cells, 0 in the web to 1: the cells round points strewn in space, cut by
    the bulb's skin, so they come out uneven."""
    out = np.zeros(len(p))
    at = np.flatnonzero(p[:, 2] > hull.PANELS_Z[1])
    if not len(at):
        return out
    q = p[at] * np.array([1.0, 1.0, 0.8]) / CELL_M
    low = np.floor(q).astype(np.int64)
    first, second = np.full(len(at), 1e9), np.full(len(at), 1e9)
    seed_1, seed_2 = np.zeros((len(at), 3)), np.zeros((len(at), 3))
    closed = np.zeros(len(at))
    for step in np.ndindex(3, 3, 3):
        cell = low + np.array(step) - 1
        seed = cell + np.stack([0.1 + 0.8 * _hash(*cell.T, np.full(len(at), 81 + k)) for k in range(3)], axis=1)
        far = ((q - seed) ** 2).sum(axis=1)
        nearest, next_one = far < first, (far >= first) & (far < second)
        second = np.where(nearest, first, np.where(next_one, far, second))
        seed_2 = np.where(nearest[:, None], seed_1, np.where(next_one[:, None], seed, seed_2))
        first = np.where(nearest, far, first)
        seed_1 = np.where(nearest[:, None], seed, seed_1)
        closed = np.where(nearest, _hash(*cell.T, np.full(len(at), 91)), closed)
    apart = np.sqrt(((seed_2 - seed_1) ** 2).sum(axis=1))
    edge_m = CELL_M * (second - first) / (2.0 * apart)
    ragged = 0.8 * (_noise(p[at], 3.0, 7) - 0.5)
    out[at] = np.clip((edge_m + ragged - WEB_HALF_M) / CELL_SOFT_M, 0.0, 1.0) * (closed > CLOSED)
    return out


def web(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The bulb's red between the cells, a little uneven."""
    return (p[:, 2] > hull.PANELS_Z[1]) * (1.0 - cells(p, n)) * (0.75 + 0.5 * (_noise(p, 11.0, 12) - 0.5))


# --- the bay -----------------------------------------------------------------------------------------------------------------------
LANE_HALF_M, LINE_HALF_M = 7.4, 0.22


def bay_light(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The hall lit from its roof lamps: bright along the roof and in pools on the deck, dying away toward the mouth."""
    q, way = bay.local(p), n @ bay.AXES.T
    inside = bay.in_hall(p, 0.4) & (q[:, 2] < 0.0) & ((q[:, 0] * way[:, 0] < 0.1) | (np.abs(way[:, 1]) > 0.5) | (np.abs(way[:, 2]) > 0.5))
    x = np.min([np.abs(q[:, 0] - at) for at in bay.WAYS_OUT_X], axis=0)
    drop = bay.HALF_H - q[:, 1]
    deep = np.clip(-q[:, 2] / 30.0, 0.0, 1.0)
    return inside / (1.0 + (x * x + drop * drop) / 110.0) * (0.15 + 0.85 * deep)


def deck_lines(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The edges of the three launch lanes and a bar behind the mouth, painted on the deck."""
    q = bay.local(p)
    deck = bay.in_hall(p, 0.2) & (np.abs(q[:, 1] + bay.HALF_H) < 0.15) & (n @ bay.UPWARD > 0.9) & (q[:, 2] < -1.0)
    off = np.min([np.abs(np.abs(q[:, 0] - at) - LANE_HALF_M) for at in bay.BERTHS_X], axis=0)
    line = np.maximum(_soft(LINE_HALF_M - off) * (np.mod(q[:, 2], 9.0) < 6.0), _soft(2.0 * LINE_HALF_M - np.abs(q[:, 2] + 3.0)))
    return deck * line


# --- the windows on the bow --------------------------------------------------------------------------------------------------------
WINDOWS_Z = (102.2, 117.9)  # the tops of the three raised blocks in the bow's frame
PANE_M, MULLION_M = 2.6, 0.55


def windows(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Rows of panes on the three blocks, which splay a little toward the stern: two rows on the middle one, one on each side."""
    x, z = np.abs(p[:, 0]), p[:, 2]
    back = z - 103.0
    across = np.maximum(np.minimum(x - 0.5 * MULLION_M, 2.2 + 0.023 * back - x), np.minimum(x - 10.3 - 0.046 * back, 11.5 + 0.085 * back - x))
    along = np.minimum(z - WINDOWS_Z[0], WINDOWS_Z[1] - z)
    step = np.mod(z - WINDOWS_Z[0], PANE_M)
    pane = np.minimum(step, PANE_M - step) - 0.5 * MULLION_M
    return _soft(np.minimum(np.minimum(across, along), pane) * 1.5) * (n[:, 1] > 0.6) * (p[:, 1] > 45.0)


# --- what the hull's maps bake --------------------------------------------------------------------------------------------------------
@dataclass(frozen=True)
class Trims:
    """The paints laid over the hull (linear), and how strongly the wear covers it."""

    joint: Vec3
    dirt: Vec3
    line: Vec3
    glass: Vec3
    grime: float


@dataclass(frozen=True)
class Lights:
    """The colors (linear) and strengths of what glows; the bulb's are those at its brightest."""

    cell: tuple[Vec3, float]
    web: tuple[Vec3, float]
    bay: tuple[Vec3, float]
    window: tuple[Vec3, float]


GRIMY = ("bow", "body", "waist_hull", "waist", "keel", "keel_root", "cage", "bulb_frame", "conduit", "wing_r", "wing_l", "gun_pod_r", "gun_pod_l", "outer_pod_r", "outer_pod_l", "spine", "spine_fins_r",
         "spine_fins_l", "blisters_r", "blisters_l")  # fmt: skip


def markings(trims: Trims, lights: Lights) -> tuple[tuple[str, Marking], ...]:
    """The hull's marks by module."""
    out = [(key, Marking.paint(key, trims.joint, joints, placed=True)) for key in ("bow", "body")]
    out += [(key, Marking.paint(key, trims.dirt, lambda p, n: trims.grime * grime(p, n), placed=True)) for key in GRIMY]
    out.append(("bow", Marking.paint("bow", trims.line, deck_lines, placed=True)))
    out += [("bow", Marking.paint("bow", trims.glass, windows, placed=True)), ("bow", Marking.glow("bow", *lights.window, windows))]
    out += [("bulb", Marking.glow("bulb", *lights.cell, cells)), ("bulb", Marking.glow("bulb", *lights.web, web))]
    out += [(key, Marking.glow(key, *lights.bay, bay_light)) for key in ("bow", "bay_fittings")]
    return tuple(out)


__all__ = ["Lights", "Trims", "bay_light", "cells", "deck_lines", "grime", "joints", "markings", "web", "windows"]
