"""What is painted on the Centauri Sentri's hull beyond its plating, placed as the stills place it and drawn here from its own curves:

* **gold panels** on the wing roots, a pointed star that runs under the pod's sides and across the gun fairings, and on the pod's back,
  narrowing to a point aft;
* **the scroll** on each wing's top, gold on the purple: a ring curling in on itself, a neck, a body that sweeps aft and outboard to a foot;
* **small scrolls** in the hull's purple on the gold, one on each wing root and a pair on the pod;
* **smudges**, soft and dark, along the crescent.

Shapes are plan views in the authored frame (x to starboard, z aft, meters), mirrored to port.
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass

import numpy as np

from ..core.portable_math import hypot
from ..core.textures import value_noise
from .centauri_sentri_hull import ARC_CENTER_Z

Points = Sequence[tuple[float, float]]
SOFT_M = 0.012  # an edge fades over about a texel
SMUDGE_COVER = 0.4  # how much of the paint a smudge hides at its darkest

# The wing-root panel, (x, z).
ROOT_PANEL = ((0.0, 7.0), (0.0, 9.0), (1.1, 9.75), (4.68, 12.4), (4.0, 8.42), (5.95, 9.2), (5.2, 7.1), (5.0, 6.5))
# The pod's panel: its half width along z; full width ahead of the first station.
POD_PANEL_FROM_Z = 8.46
POD_PANEL = ((9.75, 1.12), (14.2, 0.0))

# The scroll on a wing, (z, x): the ring's two strokes and the neck, each a line with its width; the thin slits cut in them; the body's and the
# toe's outlines.
RING = ((7.68, 9.2, 0.42), (7.3, 9.24, 0.42), (6.95, 9.1, 0.40), (6.62, 8.8, 0.36), (6.5, 8.45, 0.33), (6.6, 8.08, 0.33), (6.9, 7.78, 0.33),
        (7.3, 7.7, 0.30), (7.55, 7.85, 0.26), (7.56, 8.15, 0.26), (7.45, 8.38, 0.36), (7.3, 8.42, 0.42))  # fmt: skip
RING_BACK = ((7.82, 7.72, 0.22), (8.05, 8.0, 0.28), (8.15, 8.4, 0.30), (8.07, 8.8, 0.30), (7.86, 9.12, 0.28))
NECK = ((6.85, 9.2, 0.35), (6.78, 9.45, 0.3), (6.75, 9.8, 0.45))
SLITS = (((7.58, 7.55, 0.07), (7.76, 7.95, 0.07)), ((7.62, 8.9, 0.07), (7.78, 9.35, 0.07)))
BODY = ((5.95, 9.72), (6.2, 9.62), (6.55, 9.68), (6.7, 9.5), (6.95, 9.45), (7.0, 9.72), (7.2, 9.82), (7.5, 9.84), (7.9, 9.75), (8.25, 9.55), (8.55, 9.2),
        (8.75, 8.7), (8.85, 8.2), (8.85, 7.8), (8.78, 7.52), (8.9, 7.75), (8.97, 8.2), (8.92, 8.8), (8.75, 9.35), (8.5, 9.75), (8.3, 10.1), (8.0, 10.35),
        (7.2, 10.75), (6.5, 11.1), (5.6, 11.45), (5.48, 11.45), (5.6, 11.0), (5.68, 10.8), (6.28, 10.48), (6.1, 10.2))  # fmt: skip
TOE = ((5.6, 10.65), (5.58, 10.35), (5.65, 10.1), (5.8, 9.82), (6.1, 10.42))
RING_MIDDLE = (7.3, 8.5)
SMALL_SCALE = 0.27


@dataclass(frozen=True)
class SmallScroll:
    """Where a small scroll stands, starboard: its ring's middle (x, z), how far it is turned from the wing's (clockwise from above), and
    whether it is first flipped fore and aft."""

    at: tuple[float, float]
    turn_deg: float
    flipped: bool = False


ROOT_SCROLL = SmallScroll((2.6, 8.98), -22.0, flipped=True)
POD_SCROLL = SmallScroll((0.38, 9.98), 95.0)
POD_SPIKE = ((9.55, 0.0, 0.01), (9.8, 0.0, 0.05), (10.25, 0.0, 0.07))  # the stroke the pod's pair meets at, (z, x, width)


def _soft(inset: np.ndarray) -> np.ndarray:
    return np.clip(0.5 + inset / (2.0 * SOFT_M), 0.0, 1.0)


def _outline(a: np.ndarray, b: np.ndarray, line: Points) -> np.ndarray:
    """How deep each point lies within a closed outline, negative outside it."""
    inside, near = np.zeros(len(a), dtype=bool), np.full(len(a), np.inf)
    for (a0, b0), (a1, b1) in zip(line, (*line[1:], line[0]), strict=True):
        da, db = a1 - a0, b1 - b0
        t = np.clip(((a - a0) * da + (b - b0) * db) / (da * da + db * db), 0.0, 1.0)
        near = np.minimum(near, hypot(a - a0 - t * da, b - b0 - t * db))
        if db:
            inside ^= ((b0 > b) != (b1 > b)) & (a < a0 + (b - b0) * da / db)
    return np.where(inside, near, -near)


def _smooth(line: Sequence[tuple[float, float, float]], steps: int = 6) -> np.ndarray:
    """A curve through a stroke's points and widths."""
    q, out = np.array([line[0], *line, line[-1]]), []
    for a, b, c, d in zip(q, q[1:], q[2:], q[3:], strict=False):
        for t in np.arange(steps) / steps:
            out.append(0.5 * (2.0 * b + (c - a) * t + (2.0 * a - 5.0 * b + 4.0 * c - d) * t * t + (3.0 * b - a - 3.0 * c + d) * t * t * t))
    return np.array([*out, q[-1]])


def _stroke(a: np.ndarray, b: np.ndarray, line: np.ndarray) -> np.ndarray:
    """How deep each point lies within a round-ended stroke whose width changes along it."""
    out = np.full(len(a), -np.inf)
    for (a0, b0, w0), (a1, b1, w1) in zip(line[:-1], line[1:], strict=True):
        da, db = a1 - a0, b1 - b0
        t = np.clip(((a - a0) * da + (b - b0) * db) / max(da * da + db * db, 1e-12), 0.0, 1.0)
        out = np.maximum(out, 0.5 * (w0 + t * (w1 - w0)) - hypot(a - a0 - t * da, b - b0 - t * db))
    return out


def _curved(line: Points, corner_deg: float = 50.0, steps: int = 4) -> Points:
    """A closed outline with smooth curves through its gentle bends; where it turns by more than ``corner_deg`` it keeps its corner."""
    q = np.array(line)
    n = len(q)
    way = np.roll(q, -1, axis=0) - q
    turn = np.degrees(np.arctan2(way[:, 1], way[:, 0]))
    sharp = np.abs((turn - np.roll(turn, 1) + 180.0) % 360.0 - 180.0) > corner_deg
    out = []
    for i in range(n):
        b, c = q[i], q[(i + 1) % n]
        a, d = b if sharp[i] else q[i - 1], c if sharp[(i + 1) % n] else q[(i + 2) % n]
        for t in np.arange(steps) / steps:
            out.append(tuple(0.5 * (2.0 * b + (c - a) * t + (2.0 * a - 5.0 * b + 4.0 * c - d) * t * t + (3.0 * b - a - 3.0 * c + d) * t * t * t)))
    return tuple(out)


_BODY, _TOE = _curved(BODY), _curved(TOE)
_STROKES = tuple(_smooth(line) for line in (RING, RING_BACK, NECK))


def scroll(z: np.ndarray, x: np.ndarray) -> np.ndarray:
    """How deep each point lies within the wing's scroll."""
    inset = np.maximum.reduce([*(_stroke(z, x, line) for line in _STROKES), _outline(z, x, _BODY), _outline(z, x, _TOE)])
    return np.minimum(inset, -np.maximum.reduce([_stroke(z, x, np.array(line)) for line in SLITS]))


def _small_scroll(z: np.ndarray, x: np.ndarray, place: SmallScroll) -> np.ndarray:
    """The wing's scroll at the small size, where ``place`` puts it."""
    across, aft = (x - place.at[0]) / SMALL_SCALE, (z - place.at[1]) / SMALL_SCALE
    c, s = np.cos(np.radians(place.turn_deg)), np.sin(np.radians(place.turn_deg))
    across, aft = c * across + s * aft, c * aft - s * across
    return SMALL_SCALE * scroll(RING_MIDDLE[0] + (-aft if place.flipped else aft), RING_MIDDLE[1] + across)


def _up(normals: np.ndarray) -> np.ndarray:
    return (normals[:, 1] > 0.2).astype(float)


def scroll_cover(a: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """The gold scroll on each wing's top (authored frame)."""
    out, x = np.zeros(len(a)), np.abs(a[:, 0])
    near = np.flatnonzero((x > 7.3) & (x < 11.7) & (a[:, 2] > 5.3) & (a[:, 2] < 9.2) & (normals[:, 1] > 0.2))
    out[near] = _soft(scroll(a[near, 2], x[near]))
    return out


def root_cover(a: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """The gold panel on each wing root, also across the gun fairing."""
    return _soft(_outline(np.abs(a[:, 0]), a[:, 2], ROOT_PANEL)) * _up(normals)


def pod_cover(a: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """The gold on the pod's back, narrowing to a point aft."""
    x, z = np.abs(a[:, 0]), a[:, 2]
    half = np.interp(z, [p[0] for p in POD_PANEL], [p[1] for p in POD_PANEL], left=99.0)
    return _soft(np.minimum(half - x, z - POD_PANEL_FROM_Z)) * _up(normals)


def small_cover(a: np.ndarray, normals: np.ndarray, place: SmallScroll) -> np.ndarray:
    """The small purple scrolls that stand on the gold, one a side."""
    return _soft(_small_scroll(a[:, 2], np.abs(a[:, 0]), place)) * _up(normals)


def spike_cover(a: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """The stroke between the pod's two small scrolls."""
    return _soft(_stroke(a[:, 2], a[:, 0], np.array(POD_SPIKE))) * _up(normals)


def smudge_cover(a: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """How dark the skin is smudged, in soft clouds drawn out along the crescent's arc."""
    x, z = np.abs(a[:, 0]), a[:, 2] - ARC_CENTER_Z
    reach, along = hypot(x, z), 10.0 * np.arctan2(x, z)
    clouds = sum(share * value_noise(np.column_stack([reach / wide, along / long, np.full(len(a), 0.37)]), 1.0, 211 + k)
                 for k, (wide, long, share) in enumerate(((0.9, 2.6, 0.6), (0.35, 0.9, 0.4))))
    return SMUDGE_COVER * np.clip((clouds - 0.52) / 0.3, 0.0, 1.0)


def dull_cover(a: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """Where the paint has lost its polish: long streaks along the crescent's arc, which break a highlight up as the stills show it."""
    x, z = np.abs(a[:, 0]), a[:, 2] - ARC_CENTER_Z
    reach, along = hypot(x, z), 10.0 * np.arctan2(x, z)
    streaks = sum(share * value_noise(np.column_stack([reach / wide, along / long, np.full(len(a), 0.71)]), 1.0, 311 + k)
                  for k, (wide, long, share) in enumerate(((0.45, 2.4, 0.6), (0.16, 1.1, 0.4))))
    return np.clip((streaks - 0.42) / 0.3, 0.0, 1.0)


__all__ = ["POD_SCROLL", "ROOT_SCROLL", "SmallScroll", "dull_cover", "pod_cover", "root_cover", "scroll", "scroll_cover", "small_cover", "smudge_cover",
           "spike_cover"]
