"""The Vree Xill's rim dress: hundreds of small white lights in loose clusters, each on the end of a thin barrel that stands out of the open
gallery's back wall, and a pair of longer dark barrels in the notch of every rim block. Decoration alone: no gun, and shots pass through it.
The source model has none of it; the show's stills do. Everything is placed by a hash, so it is the same in every build.
"""

from __future__ import annotations

import functools

import numpy as np

from ..core.geometry import Material, Mesh
from ..styles import Style
from . import vree_xill_source as source
from .centauri_primus_marks import _hash

CLUSTERS, PITCH_DEG = 25, 360.0 / 25.0
WALL_M = 213.4  # a little inside the gallery's back wall
BARREL_HALF_M, LAMP_HALF_M, LAMP_DEEP_M = 0.26, (0.52, 0.66), 1.3  # half thickness; a light's half width and half height; how deep it is
LOW_SHARE = 0.4  # of the lights burn low
PATCH_M = 2.5
APART_DEG = 0.45  # between the middles of two lights side by side: the widest is 0.32 of a degree
SPIKE_FROM_M, SPIKE_TO_M, SPIKE_ASIDE_M = 242.0, 251.6, 2.1
HIGH_Y, LOW_Y, BLOCK_Y = -10.25, -20.75, -15.3  # above the blocks, below them, and their middle
STRING_Y = (-12.0, -14.4, -16.8, -19.2)
CLEAR_DEG = 4.3  # a rim block reaches this far to each side: only the high and low rows cross it


def _draw(k: int, i: int) -> float:
    return float(_hash(np.array([k]), np.array([i]), np.array([97]))[0])


@functools.lru_cache(maxsize=1)
def places() -> tuple[tuple[float, float, float], ...]:
    """Every light: how far round from the bow (degrees), its height and how far out its tip is."""
    out: list[tuple[float, float, float]] = []
    for k in range(CLUSTERS):
        base, draw = k * PITCH_DEG, functools.partial(_draw, k)
        # Strings: two or three upright rows of two to four lights in the open part between two blocks.
        strings = 3 + (draw(0) > 0.35) + (draw(0) > 0.75)
        spots = sorted(CLEAR_DEG + (PITCH_DEG - 2.0 * CLEAR_DEG) * (i + 0.15 + 0.7 * draw(1 + i)) / strings for i in range(strings))
        for i, at in enumerate(spots):
            first, many = int(draw(10 + i) * 2.0), 2 + int(draw(20 + i) * 2.6)
            for j in range(first, min(first + many, len(STRING_Y))):
                out.append((base + at + 0.3 * (draw(130 + 4 * i + j) - 0.5), STRING_Y[j], 246.0 - 2.1 * j + 1.6 * draw(160 + 4 * i + j)))
        # Twice round each stretch, over the block and beside it: a pair close under the upper rim, and two to five in a row along the
        # gallery's floor.
        for half in (0, 1):
            pair, apart = 0.5 * (half + draw(70 + 200 * half)) * PITCH_DEG, 0.9 + 0.7 * draw(71 + 200 * half)
            out += [(base + pair + s * apart, HIGH_Y, 245.6 + 1.2 * draw(72 + 200 * half + i)) for i, s in enumerate((-0.5, 0.5))]
            row, many = 0.5 * (half + draw(80 + 200 * half)) * PITCH_DEG, 2 + int(draw(81 + 200 * half) * 3.99)
            out += [(base + row + 0.62 * (i - 0.5 * many) + 0.2 * draw(82 + 200 * half + i), LOW_Y, 235.5 + 1.5 * draw(90 + 200 * half + i)) for i in range(many)]
    return _apart(out)


def _apart(lights: list[tuple[float, float, float]]) -> tuple[tuple[float, float, float], ...]:
    """The lights without those that would grow into an earlier one at their own height, where two clusters meet."""
    kept: list[tuple[float, float, float]] = []
    for turn, y, tip in lights:
        if all(y != other or abs((turn - at + 180.0) % 360.0 - 180.0) >= APART_DEG for at, other, _ in kept):
            kept.append((turn, y, tip))
    return tuple(kept)


def _bar(turn_deg: float, y: float, aside: float, half: tuple[float, float], inner: float, outer: float, sides: int = 4) -> tuple[np.ndarray, np.ndarray]:
    """A closed bar of ``sides`` sides along the way out from the upright: its triangles, and a place for each on one small patch of the
    atlas, which all the bars of a paint share: hundreds of thin strips of their own would take a quarter of the hull's texels."""
    turn = np.radians(turn_deg)
    out, side, up = np.array([np.sin(turn), 0.0, -np.cos(turn)]), np.array([np.cos(turn), 0.0, np.sin(turn)]), np.array([0.0, 1.0, 0.0])
    middle = np.array([0.0, y, source.MIDDLE_Z]) + aside * side
    ways = 2.0 * np.pi * (np.arange(sides) + 0.5) / sides
    round_m = np.stack([np.cos(ways), np.sin(ways)], axis=1) / (np.cos(np.pi / sides) if sides == 4 else 1.0)
    skin = round_m[:, :1] * half[0] * side + round_m[:, 1:] * half[1] * up
    a, b = middle + inner * out + skin, middle + outer * out + skin
    after = [(i + 1) % sides for i in range(sides)]
    faces = [t for i, j in enumerate(after) for t in ((a[i], a[j], b[j]), (a[i], b[j], b[i]))]
    faces += [t for i in range(1, sides - 1) for t in ((a[0], a[i + 1], a[i]), (b[0], b[i], b[i + 1]))]
    patch = PATCH_M * np.array([[(0.0, 0.0), (1.0, 0.0), (1.0, 1.0)], [(0.0, 0.0), (1.0, 1.0), (0.0, 1.0)]])
    soup, places = np.array(faces), patch[np.arange(len(faces)) % 2]
    cross = np.cross(soup[:, 1] - soup[:, 0], soup[:, 2] - soup[:, 0])
    # Wound to face away from the bar's own middle line.
    outward = ((soup.mean(axis=1) - 0.5 * (a.mean(axis=0) + b.mean(axis=0))) * cross).sum(axis=1)
    return (soup, places) if outward.sum() > 0.0 else (soup[:, ::-1], places[:, ::-1])


def _mesh(bars: list[tuple[np.ndarray, np.ndarray]], material: Material) -> Mesh:
    soup, places = np.concatenate([b[0] for b in bars]), np.concatenate([b[1] for b in bars])
    none = np.zeros(len(soup), dtype=int)
    return Mesh(soup.reshape(-1, 3), np.arange(3 * len(soup)).reshape(-1, 3), none, (material,), none, places)


def _quarter(turn_deg: float) -> str:
    turn = turn_deg % 360.0
    return ("fore_r", "aft_r", "aft_l", "fore_l")[int(turn // 90.0)]


def meshes(s: Style) -> dict[str, Mesh]:
    """The dress of each of the rim's quarters (``fore_r`` and so on)."""
    bars: dict[str, dict[str, list[tuple[np.ndarray, np.ndarray]]]] = {}
    add = lambda turn, role, bar: bars.setdefault(_quarter(turn), {}).setdefault(role, []).append(bar)  # noqa: E731
    square = (BARREL_HALF_M, BARREL_HALF_M)
    for i, (turn, y, tip) in enumerate(places()):
        size = 0.75 + 0.5 * _draw(i, 201)
        add(turn, "rim_barrel", _bar(turn, y, 0.0, square, WALL_M, tip - LAMP_DEEP_M + 0.1))
        add(turn, "rim_light_low" if _draw(i, 202) < LOW_SHARE else "rim_light", _bar(turn, y, 0.0, (LAMP_HALF_M[0] * size, LAMP_HALF_M[1] * size), tip - LAMP_DEEP_M, tip, 6))
    for k in range(CLUSTERS):
        for side in (-SPIKE_ASIDE_M, SPIKE_ASIDE_M):
            turn = k * PITCH_DEG + 1e-6 * side  # the bow's pair parts to its own sides
            add(turn, "steel_low", _bar(k * PITCH_DEG, BLOCK_Y, side, square, SPIKE_FROM_M, SPIKE_TO_M - 0.4 * _draw(k, 95)))
    return {quarter: Mesh.concatenate([_mesh(own[role], s.material(role)) for role in sorted(own)]) for quarter, own in sorted(bars.items())}


__all__ = ["CLUSTERS", "meshes", "places"]
