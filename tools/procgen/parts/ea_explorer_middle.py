"""The Explorer's middle, drawn here after the show's stills at the source model's sizes: the toothed wheel that turns round the truss, the
fixed collar it runs on, and two pairs of thin vanes right behind it, over and under the ship. The model has a closed drum and a module with
four broad vanes there (``parts/ea_explorer_source.py`` leaves them out).

Frame: ``parts/ea_explorer_hull.py``'s, x to starboard, y up, z aft; meters.
"""

from __future__ import annotations

import functools
from collections.abc import Sequence

import numpy as np

from ..core.curved_refine import skinned

WHEEL_AT = (0.0, 1.0, 3168.0)  # the truss's middle line, and the middle of the wheel along the ship
WHEEL_R, BELT_R, WAIST_R, BORE_R = 380.0, 358.0, 332.0, 258.0  # over the teeth (the model's drum over its ribs), the belts, the waist, the bore
WHEEL_HALF_M = 142.0  # half its length, over the teeth
SIDES, TEETH, TOOTH_M = 96, 18, 17.0  # the teeth of one row, and how wide each is
# Half the wheel's outline from the bore to the waist: the radius and how far off the middle. The other half is its mirror image.
OUTLINE = ((BORE_R, 118.0), (266.0, 126.0), (276.0, 126.0), (279.0, 119.0), (286.0, 119.0), (290.0, 134.0), (330.0, 121.0), (331.0, 115.0), (351.0, 107.0), (BELT_R, 98.0), (BELT_R, 40.0),
           (351.0, 34.0), (WAIST_R, 32.0))  # fmt: skip
TOOTH = ((316.0, 118.0), (324.0, 138.0), (368.0, 142.0), (WHEEL_R, 131.0), (WHEEL_R, 50.0), (372.0, 44.0), (350.0, 44.0), (350.0, 104.0))  # the last corner is the L's inner one
COLLAR = ((220.0, -92.0), (226.0, -100.0), (240.0, -100.0), (245.0, -92.0), (245.0, 92.0), (240.0, 100.0), (226.0, 100.0), (220.0, 92.0))
PADS, PAD_R, PAD_HALF = 12, (243.0, 256.0), (9.0, 80.0)  # the shoes the wheel runs on: their reach, and half their width and length
TUBE_AT, LONGERON_AT, DECK_Y = (173.0, 41.0), (143.0, 103.0), 103.0  # what the collar hangs on (off the middle line)
VANE_Z, VANE_HALF_X, VANE_HALF_Z = (3405.0, 3505.0), 6.0, 28.0
VANE_TIP_Y = 1262.9  # the model's
SADDLE_Z, SADDLE_HALF_X, SADDLE_Y = (3362.0, 3548.0), 152.0, (98.0, 122.0)


def _soup(tris: np.ndarray, crease_deg: float = 25.0) -> np.ndarray:
    return np.concatenate(skinned(tris, crease_deg).corners(), axis=2)


def lathe(outline: Sequence[tuple[float, float]], middle: Sequence[float], sides: int = SIDES) -> np.ndarray:
    """A closed outline (radius, along the ship) turned round the ship's axis, its faces looking out."""
    p = np.asarray(outline, dtype=float)
    q = np.roll(p, -1, axis=0)
    if float((p[:, 0] * q[:, 1] - q[:, 0] * p[:, 1]).sum()) > 0.0:
        p = p[::-1]
    turn = 2.0 * np.pi * np.arange(sides) / sides
    rings = np.stack([p[:, None, 0] * np.cos(turn), p[:, None, 0] * np.sin(turn), np.broadcast_to(p[:, None, 1], (len(p), sides))], axis=2) + np.asarray(middle)
    a, b = rings, np.roll(rings, -1, axis=0)
    c, d = np.roll(b, -1, axis=1), np.roll(a, -1, axis=1)
    return np.concatenate([np.stack([a, b, c], axis=2).reshape(-1, 3, 3), np.stack([a, c, d], axis=2).reshape(-1, 3, 3)])


def slab(corners: Sequence[tuple[float, float]], along: np.ndarray, across: np.ndarray, thick: np.ndarray, middle: Sequence[float], half: float) -> np.ndarray:
    """A flat outline (in ``along`` and ``across``, seen whole from its last corner) as a plate ``half`` thick either way, closed, facing out."""
    p = np.asarray(corners, dtype=float)
    ring = np.asarray(middle) + p[:, :1] * along + p[:, 1:] * across
    lo, hi = ring - half * thick, ring + half * thick
    n = len(p)
    faces = []
    for k in range(n):
        j = (k + 1) % n
        faces += [(lo[k], lo[j], hi[j]), (lo[k], hi[j], hi[k])]
    for k in range(n - 2):
        faces += [(hi[-1], hi[k], hi[k + 1]), (lo[-1], lo[k + 1], lo[k])]
    tris = np.array(faces)
    q = tris - tris.mean(axis=(0, 1))
    return tris if float((q[:, 0] * np.cross(q[:, 1], q[:, 2])).sum()) > 0.0 else tris[:, ::-1]


def box(lo: Sequence[float], hi: Sequence[float]) -> np.ndarray:
    """A box between two corners."""
    (x0, y0, z0), (x1, y1, z1) = lo, hi
    ex, ey, ez = np.eye(3)
    return slab(((x0, y0), (x1, y0), (x1, y1), (x0, y1)), ex, ey, ez, (0.0, 0.0, 0.5 * (z0 + z1)), 0.5 * (z1 - z0))


def beam(a: Sequence[float], b: Sequence[float], half: tuple[float, float]) -> np.ndarray:
    """A square beam between two points of one cross section: half its height in that plane and half its depth along the ship."""
    a, b = np.asarray(a, dtype=float), np.asarray(b, dtype=float)
    way = b - a
    length = float(np.sqrt(way @ way))
    way /= length
    side = np.array([-way[1], way[0], 0.0])
    return slab(((0.0, -half[0]), (length, -half[0]), (length, half[0]), (0.0, half[0])), way, side, np.array([0.0, 0.0, 1.0]), a, half[1])


@functools.lru_cache(maxsize=1)
def wheel() -> list[tuple[str, np.ndarray]]:
    """The turning wheel by part: its body and its two rows of teeth, one over the gaps of the other."""
    whole = [*OUTLINE, *((r, -z) for r, z in reversed(OUTLINE))]
    teeth = []
    for row, sign in enumerate((-1.0, 1.0)):
        for k in range(TEETH):
            turn = 2.0 * np.pi * (k + 0.5 * row) / TEETH
            out, side = np.array([np.cos(turn), np.sin(turn), 0.0]), np.array([-np.sin(turn), np.cos(turn), 0.0])
            teeth.append(slab([(r, sign * z) for r, z in TOOTH], out, np.array([0.0, 0.0, 1.0]), side, WHEEL_AT, 0.5 * TOOTH_M))
    return [("wheel", _soup(lathe(whole, WHEEL_AT))), ("tooth", np.concatenate([_soup(t) for t in teeth]))]


@functools.lru_cache(maxsize=1)
def collar() -> list[tuple[str, np.ndarray]]:
    """The fixed ring inside the wheel, its shoes, and the beams that hold it on the truss's tubes and longerons."""
    x0, y0, z0 = WHEEL_AT
    shoes = []
    for k in range(PADS):
        turn = 2.0 * np.pi * (k + 0.5) / PADS
        out = np.array([np.cos(turn), np.sin(turn), 0.0])
        shoes.append(beam(np.array(WHEEL_AT) + PAD_R[0] * out, np.array(WHEEL_AT) + PAD_R[1] * out, PAD_HALF))
    beams = []
    for z in (z0 - 62.0, z0 + 62.0):
        for sx in (-1.0, 1.0):
            for sy in (-1.0, 1.0):
                for (x, y), half in ((TUBE_AT, 10.0), (LONGERON_AT, 8.0)):
                    foot = np.array([sx * x, y0 + sy * y])
                    out = foot - (x0, y0)
                    out /= np.sqrt(out @ out)
                    tip = np.array([x0, y0]) + 224.0 * out
                    beams.append(beam((*foot, z), (*tip, z), (half, 9.0)))
                beams.append(beam((sx * 62.0, y0 + sy * DECK_Y, z), (sx * 62.0, y0 + sy * 215.0, z), (8.0, 8.5)))
        beams += [beam((-LONGERON_AT[0], y0 + sy * DECK_Y, z), (LONGERON_AT[0], y0 + sy * DECK_Y, z), (7.0, 7.5)) for sy in (-1.0, 1.0)]
    return [("collar", _soup(lathe(COLLAR, WHEEL_AT))), ("shoe", np.concatenate([_soup(t) for t in shoes])), ("collar_beam", np.concatenate([_soup(t) for t in beams]))]


@functools.lru_cache(maxsize=1)
def vanes() -> list[tuple[str, np.ndarray]]:
    """The two pairs of vanes and the saddles they stand on, over and under the truss."""
    fins, saddles = [], []
    y0 = WHEEL_AT[1]
    for sy in (-1.0, 1.0):
        lo, hi = sorted((y0 + sy * SADDLE_Y[0], y0 + sy * SADDLE_Y[1]))
        saddles.append(box((-SADDLE_HALF_X, lo, SADDLE_Z[0]), (SADDLE_HALF_X, hi, SADDLE_Z[1])))
        for z in VANE_Z:
            half = VANE_HALF_Z
            foot, tip = sy * 112.0, sy * VANE_TIP_Y
            shape = ((-half, foot), (half, foot), (half, tip - sy * 9.0), (half - 9.0, tip), (-half + 9.0, tip), (-half, tip - sy * 9.0))
            ex, ey, ez = np.eye(3)
            fins.append(slab(shape, ez, ey, ex, (0.0, 0.0, z), VANE_HALF_X))
            for foot, reach, x, dz in ((115.0, 172.0, 24.0, 40.0), (117.0, 236.0, 14.0, 34.5)):
                a, b = sorted((sy * foot, sy * reach))
                saddles.append(box((-x, a, z - dz), (x, b, z + dz)))
    return [("vane", np.concatenate([_soup(t) for t in fins])), ("saddle", np.concatenate([_soup(t) for t in saddles]))]


__all__ = ["BELT_R", "BORE_R", "COLLAR", "PADS", "TEETH", "VANE_TIP_Y", "VANE_Z", "WAIST_R", "WHEEL_AT", "WHEEL_HALF_M", "WHEEL_R", "beam", "box", "collar", "lathe", "slab", "vanes", "wheel"]
