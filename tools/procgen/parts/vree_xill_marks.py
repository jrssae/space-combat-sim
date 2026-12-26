"""What is painted and lit on the Vree Xill's hull (``parts/vree_xill_hull.py``), in the manner of the show's stills (nothing of them is
copied; every pattern is drawn here). A saucer's plating runs round its middle, so every pattern is laid out by how far a point lies from
the ship's upright and how far round from the bow.

Covers take points and normals in the authored frame and give 0 to 1 (``core/markings.py``).
"""

from __future__ import annotations

from collections.abc import Callable

import numpy as np

from ..core.markings import Marking
from ..styles import vree_xill as colors
from . import vree_xill_source as source
from .centauri_primus_marks import _hash, _noise

Cover = Callable[[np.ndarray, np.ndarray], np.ndarray]
PITCH_DEG = 360.0 / 25.0  # the rim blocks, the belly's rods and the pairs of lanes all come this far round


def polar(p: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """How far points lie from the upright (m), and how far round from the bow to starboard (degrees, 0 to 360)."""
    return source.reach(p), np.mod(np.degrees(np.arctan2(p[..., 0], source.MIDDLE_Z - p[..., 2])), 360.0)


def soft(depth_m: np.ndarray, edge_m: float = 0.35) -> np.ndarray:
    """An edge ``edge_m`` wide: 0 outside to 1 inside, by the depth from it."""
    return np.clip(0.5 + depth_m / edge_m, 0.0, 1.0)


def ring(inner_m: float, outer_m: float, edge_m: float = 0.35, wander_m: float = 0.0, below: float = np.inf, above: float = -np.inf) -> Cover:
    """A ring round the upright between two radii and two heights, its edges ``edge_m`` soft and wandering by ``wander_m``."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        r, _ = polar(p)
        if wander_m > 0.0:
            r = r + wander_m * (2.0 * _noise(p, 2.2 * wander_m + 1.0, 31) - 1.0)
        return soft(np.minimum(r - inner_m, outer_m - r), edge_m) * (p[:, 1] < below) * (p[:, 1] > above)

    return cover


# --- the plating ----------------------------------------------------------------------------------------------------------------------
PLATE_M, PLATE_RUN_M = 9.5, 17.0  # a plate's depth outward and about its length round
JOINT_HALF_M = 0.16


def _plates(p: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """The row and the plate each point lies on, and its distance (m) from the row's and from the plate's own edge."""
    r, turn = polar(p)
    row = np.floor(r / PLATE_M).astype(np.int64)
    count = np.maximum(np.round(2.0 * np.pi * (row + 0.5) * PLATE_M / PLATE_RUN_M / 5.0).astype(np.int64) * 5, 5)
    along = np.mod(turn / 360.0 * count + 0.5 * np.mod(row, 2), count)
    plate = np.floor(along).astype(np.int64)
    from_row = np.minimum(r - row * PLATE_M, (row + 1) * PLATE_M - r)
    from_side = np.minimum(along - plate, plate + 1 - along) * 2.0 * np.pi * r / count
    return row, plate, from_row, from_side


def joints(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The thin dark lines between the plates."""
    _, _, one, two = _plates(p)
    return 0.55 * np.clip(1.5 - np.minimum(one, two) / JOINT_HALF_M, 0.0, 1.0)


def plate_tone(share: float, seed: int) -> Cover:
    """Whole plates a shade of their own, a ``share`` of them, each by its own amount."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        row, plate, _, _ = _plates(p)
        pick, much = _hash(row, plate, np.full(len(p), seed)), _hash(row, plate, np.full(len(p), seed + 1))
        return (pick < share) * (0.1 + 0.3 * much)

    return cover


def streaks(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Soft darker streaks that run outward over the top, as if smeared."""
    r, turn = polar(p)
    around = np.column_stack([np.cos(np.radians(turn)) * 16.0, np.sin(np.radians(turn)) * 16.0, r / 34.0])
    fine = np.column_stack([np.cos(np.radians(turn)) * 60.0, np.sin(np.radians(turn)) * 60.0, r / 22.0])
    return 0.75 * np.clip(1.7 * (0.65 * _noise(around, 1.0, 41) + 0.35 * _noise(fine, 1.0, 42)) - 0.55, 0.0, 1.0)


# --- the drive's lanes ----------------------------------------------------------------------------------------------------------------
LANE_RIBS_M, RIB_LIT, LANE_HEEL_M = 7.6, 0.66, 4.6  # from rib to rib, the share between two that shines, and the lanes' straight edge from their pair's middle
LANE_INNER_M = {"top": 146.1, "belly": 121.3}  # where a lane is narrowest
LANE_NARROW_M, LANE_WIDENS = 2.8, 7.4 / 55.6


def lane_place(p: np.ndarray, side: str) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Which lane a point lies in (0 to 49), how far out along it (m, from its narrow end) and how far across (0 to 1)."""
    r, turn = polar(p)
    pair = np.round(turn / PITCH_DEG)
    off = np.radians(turn - pair * PITCH_DEG)
    out, aside = r * np.cos(off) - LANE_INNER_M[side], r * np.sin(off)
    lane = np.mod(pair, 25).astype(np.int64) * 2 + (aside > 0.0)
    return lane, out, (np.abs(aside) - LANE_HEEL_M) / np.maximum(LANE_NARROW_M + LANE_WIDENS * out, 1.0)


def lanes(side: str, seed: int) -> Cover:
    """The blue light in the lanes: dark ribs across it, small cells of uneven brightness between them, and one lane of a pair duller."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        lane, out, across = lane_place(p, side)
        rib = np.floor(out / LANE_RIBS_M).astype(np.int64)
        within = np.abs(out / LANE_RIBS_M - rib - 0.5)
        bar = np.clip((0.5 * RIB_LIT - within) / 0.07 + 0.5, 0.0, 1.0)
        width = np.maximum(LANE_NARROW_M + LANE_WIDENS * out, 1.0)
        cells = np.maximum(np.round(width / 2.2), 1.0)
        cell = np.clip(np.floor(across * cells), 0, cells - 1).astype(np.int64)
        speck = _hash(lane, rib, cell, np.full(len(p), seed))
        shade = 0.62 + 0.38 * np.sin(np.pi * np.clip(across, 0.0, 1.0))
        whole = np.where(np.mod(lane, 2) == 1, 1.0, 0.55) * (0.75 + 0.25 * _hash(lane, np.full(len(p), seed + 1)))
        ends = np.clip((out + 8.0) / 14.0, 0.25, 1.0)
        return np.clip(whole * shade * ends * (0.42 + 0.58 * bar) * (0.55 + 0.45 * speck * speck + 0.9 * (speck > 0.94)), 0.0, 1.0)

    return cover


# --- the hub and the rim ---------------------------------------------------------------------------------------------------------------
WINDOWS, WINDOW_FIRST_DEG, WINDOW_HALF_DEG = 16, 0.0, 5.1
WINDOW_Y = (-67.4, -61.4)
PORT_PITCH_DEG, PORT_HALF_DEG, PORT_M, PORT_FLOOR_Y = 7.2, 1.35, (214.6, 218.4), -29.63


def spill(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """What the windows throw on the hub's collar round them."""
    r, turn = polar(p)
    pitch = 360.0 / WINDOWS
    away = np.abs(np.mod(turn - window_first() + 0.5 * pitch, pitch) - 0.5 * pitch)
    side = np.maximum(np.radians(away - WINDOW_HALF_DEG) * r, 0.0)
    high = np.maximum(np.maximum(WINDOW_Y[0] - p[:, 1], p[:, 1] - WINDOW_Y[1]), 0.0)
    return np.exp(-(side * side + high * high) / 3.2) * (r > 38.0)


def window_first() -> float:
    """How far round from the bow the first window sits, degrees."""
    turns = [float(polar(q.reshape(-1, 3).mean(axis=0)[None])[1][0]) for q in source.shells()["window"]]
    return min(turns)


def dashes(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The pale dash on the floor of every sunk port in the rim's lower face."""
    r, turn = polar(p)
    away = np.abs(np.mod(turn + 0.5 * PORT_PITCH_DEG, PORT_PITCH_DEG) - 0.5 * PORT_PITCH_DEG)
    inside = np.minimum(np.minimum(r - PORT_M[0], PORT_M[1] - r), np.radians(PORT_HALF_DEG - away) * r)
    return soft(inside - 0.4, 0.5) * (np.abs(p[:, 1] - PORT_FLOOR_Y) < 0.25)


def markings() -> tuple[tuple[str, Marking], ...]:
    """The hull's marks by module."""
    paint = colors.paint
    lit = colors.LIGHTS
    coat = lambda key, srgb, cover: (key, Marking.paint(key, paint(srgb), cover, placed=True))  # noqa: E731
    glow = lambda key, light, cover: (key, Marking.glow(key, light[0], light[1], cover))  # noqa: E731
    rims = ("rim_fore_r", "rim_fore_l", "rim_aft_r", "rim_aft_l")
    on_top = lambda cover: lambda p, n: cover(p, n) * (n[:, 1] > 0.2)  # noqa: E731
    below = lambda cover: lambda p, n: cover(p, n) * (n[:, 1] < -0.2)  # noqa: E731
    out: list[tuple[str, Marking]] = []
    for key in ("dome", "core", "drive_top", *rims):
        out += [coat(key, colors.SMUDGE, on_top(streaks)), coat(key, colors.JOINT, on_top(plate_tone(0.3, 51))), coat(key, colors.PALE, on_top(plate_tone(0.16, 61))),
                coat(key, colors.JOINT, on_top(joints))]  # fmt: skip
    out += [coat(key, colors.NIGHT, ring(30.0, 50.0, 9.0, 3.0, above=0.0)) for key in ("dome", "core")]  # the dark ring round the dish
    out += [coat("core", colors.NIGHT, ring(109.6, 124.0, 1.2, above=0.0)), coat("drive_top", colors.NIGHT, ring(120.0, 126.5, 1.5, above=0.0))]  # and the one at the dome's foot
    out += [coat("drive_belly", colors.EDGE, ring(99.0, 101.7, 0.5, 0.9)), coat("drive_belly", colors.EDGE, ring(185.4, 187.0, 0.5, 0.5))]
    for key in rims:
        out += [coat(key, colors.PALE, ring(248.6, 251.0, 0.5, above=-7.6)), coat(key, colors.EDGE, ring(187.0, 188.7, 0.5, 0.5, below=-37.0)),
                coat(key, colors.EDGE, dashes), glow(key, lit.dash, dashes)]  # fmt: skip
    for key in ("core", "drive_belly", *rims):
        out.append(coat(key, colors.DARK, below(plate_tone(0.35, 71))))
    out += [glow("lanes_top", lit.lane, lanes("top", 81)), glow("lanes_belly", lit.lane, lanes("belly", 91)), glow("battery", lit.spill, spill)]
    return tuple(out)


__all__ = ["PITCH_DEG", "dashes", "joints", "lane_place", "lanes", "markings", "plate_tone", "polar", "ring", "spill", "streaks"]
