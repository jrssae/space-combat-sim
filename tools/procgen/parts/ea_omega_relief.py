"""What the Omega's drum wears in paint: the lattices, pipes, vents and door frames on its faces that the triangle budget has no room for,
drawn from their measured outlines (``ea_omega_data/drum_relief.json``, ``tools/refview/omega_relief.py``) as light shapes on
a slightly darker skin, the higher a part stands the lighter, with a soft shadow beside each; only the deep recesses are black. One quarter is measured (starboard, upper arm); the other three wear its mirror images. The paint lies on
whatever part of the drum has its face there, so a lattice's built bars are light where the picture has them. Frame and numbers as
``parts/ea_omega.py``'s; only at rest (the arms up and down), as the ship is built.
"""

from __future__ import annotations

import dataclasses
from collections.abc import Callable, Sequence
from functools import cache

import numpy as np

from ..core.portable_math import hypot
from ..core.textures import Marking
from . import ea_omega_loft as loft

PX_M = 0.25  # the drawings' own grid
LINE = 0.03  # the shade of the shadow beside a part
SKIN, SKIN_COVER = 0.55, 0.6  # an open face between its parts: a shade under the parts' own, and how far it covers the plating
BLACK = 0.03  # a deep recess, as a share of the hull's gray; what is this dark, the shadows too, is matte metal that no sun lights
FACING = 0.9


@dataclasses.dataclass(frozen=True)
class Edges:
    """How the parts are drawn: how softly each ends, a texel and a half so that a slanting bar has no steps, and the shadow beside a low
    part and a high one: how wide, how strong, and how softly it ends."""

    soft_m: float = 1.2
    line_m: tuple[float, float] = (0.1, 0.7)
    line_soft_m: float = 2.0
    line_share: tuple[float, float] = (0.35, 1.0)


@dataclasses.dataclass(frozen=True)
class Face:
    """A flat side of the drum, seen square on: ``normal`` (x, y) and how far out along it the face lies (``at``), what is measured and
    painted on it (``span`` up the face, ``z`` along the ship, ``reach`` below and above it), its floors (each a shade and an outline; none:
    the plating shows between the parts), and the heights painted darkest and lightest."""

    normal: tuple[float, float]
    at: float
    span: tuple[float, float]
    z: tuple[float, float]
    reach: tuple[float, float]
    heights: tuple[float, float]
    floors: tuple[tuple[float, tuple[tuple[float, float], ...]], ...] = ()
    darkest: float = 0.6

    def local(self, points: np.ndarray) -> np.ndarray:
        """Points as (along the ship, up the face, out of it)."""
        nx, ny = np.asarray(self.normal) / hypot(*self.normal)
        x, y, z = points[..., 0], points[..., 1], points[..., 2]
        return np.stack([z, nx * y - ny * x, nx * x + ny * y - self.at], axis=-1)


def _box(z0: float, z1: float, y0: float, y1: float) -> tuple[tuple[float, float], ...]:
    return ((z0, y0), (z1, y0), (z1, y1), (z0, y1))


FORE, AFT = 546.2, 871.4
_PIT = ((567.6, -5.6), (579.5, -19.0), (653.7, -19.0), (653.7, 19.0), (579.5, 19.0), (567.6, 5.6))
_DOORWAY = ((606.4, 73.0), (639.1, 73.0), (639.1, 78.5), (632.7, 85.9), (611.6, 85.9), (606.4, 78.5))
_DOORS = ((0.95, _box(600.4, 645.0, 70.6, 90.3)), (BLACK, _DOORWAY))  # the hangar's lit door plates


def _aft(ring: tuple[tuple[float, float], ...]) -> tuple[tuple[float, float], ...]:
    """An outline's twin aft of the drum's middle."""
    return tuple((FORE + AFT - z, y) for z, y in reversed(ring))


FACES = {
    "trough": Face((1.0, 1.0), 169.0, (42.0, 85.0), (558.0, 860.0), (-4.5, 5.0), (0.8, 2.4), ((SKIN, _box(560.0, 857.7, 42.2, 84.8)),)),
    "upright": Face((1.0, 0.0), 91.1, (110.0, 135.5), (552.0, 866.0), (-1.5, 5.0), (0.8, 1.9), ((SKIN, _box(554.0, 863.6, 110.9, 134.6)),)),
    "lower": Face((0.757, -0.653), 2.74, (108.0, 134.0), (550.0, 868.0), (-1.5, 5.0), (0.5, 2.0), ((SKIN, _box(552.5, 863.9, 110.0, 132.5)),)),
    "hub_slope": Face((0.691, 0.723), 65.46, (-17.0, 9.0), (550.0, 868.0), (-3.0, 5.0), (0.5, 2.0), ((SKIN, _box(552.2, 863.4, -14.0, 6.0)),)),
    "arm_foot": Face((1.0, 0.0), 24.6, (54.0, 74.6), (FORE, AFT), (-1.0, 14.0), (0.5, 4.0), ((BLACK, _box(548.0, 870.0, 54.0, 74.6)),)),
    "flank": Face((1.0, 0.0), 60.5, (-0.6, 32.5), (548.0, 870.0), (-3.0, 12.0), (0.5, 4.0),
                  ((BLACK, _PIT), (BLACK, _aft(_PIT)), (SKIN, _box(670.2, 747.6, -12.7, 12.7)))),
    "neck": Face((1.0, 0.0), 25.1, (185.0, 208.6), (FORE, AFT), (-1.0, 26.0), (1.0, 12.0), ((BLACK, _box(566.0, 852.0, 185.0, 208.6)),)),
    "clamps": Face((1.0, 0.0), 69.4, (223.5, 243.4), (FORE, AFT), (-1.0, 16.0), (1.0, 6.0)),
    "door_fore": Face((0.51, 0.86), 242.8, (70.0, 91.0), (599.0, 646.5), (-2.5, 1.5), (-1.6, 0.0), _DOORS),
    "door_aft": Face((0.51, 0.86), 242.8, (70.0, 91.0), (FORE + AFT - 646.5, FORE + AFT - 599.0), (-2.5, 1.5), (-1.6, 0.0),
                     tuple((tone, _aft(ring)) for tone, ring in _DOORS)),
    "upper": Face((0.876, 0.484), 163.45, (188.5, 216.5), (FORE, AFT), (-1.5, 16.0), (0.5, 4.0), ((SKIN, _box(549.0, 868.6, 190.0, 215.6)),)),
    "band": Face((1.0, 0.0), 37.9, (269.0, 289.5), (FORE, AFT), (-3.0, 8.0), (0.5, 3.0), ((SKIN, _box(549.0, 868.6, 270.0, 288.6)),)),
    "roof_slope": Face((0.735, 0.679), 224.06, (187.0, 203.5), (FORE, AFT), (-1.5, 6.0), (-0.5, 1.5), darkest=0.7),
    "roof": Face((0.0, 1.0), 305.2, (-22.5, 0.6), (FORE, AFT), (-1.5, 6.0), (0.5, 3.0)),
}


def drawn(face: Face, shapes: Sequence[Sequence[float]], edges: Edges = Edges(), holes: Sequence[Sequence[tuple[float, float]]] = ()) -> np.ndarray:
    """One face's picture, a row per step up it and a column per step along the ship: each point's paint (its shade, a share of the hull's
    gray, times its cover), its cover, where the skin is kept from the edge band, and how much of a hollow it is. What lies in one of the ``holes`` ends at its rim."""
    columns, rows = (int(np.ceil((hi - lo) / PX_M)) + 1 for lo, hi in (face.z, face.span))
    z, y = face.z[0] + PX_M * np.arange(columns), face.span[0] + PX_M * np.arange(rows)
    gz, gy = np.meshgrid(z, y)
    out = np.zeros((rows, columns, 4))

    def within(ring: np.ndarray, soft_m: float, grow_m: float = 0.0) -> tuple[tuple[slice, slice], np.ndarray]:
        """The part of the picture round a convex outline, and how much of each point is inside it."""
        lo, hi = ring.min(0) - grow_m - soft_m, ring.max(0) + grow_m + soft_m
        at = slice(*np.searchsorted(y, (lo[1], hi[1]))), slice(*np.searchsorted(z, (lo[0], hi[0])))
        beyond = np.full(gz[at].shape, -np.inf)
        for a, b in zip(ring, np.roll(ring, -1, 0), strict=True):
            along = (b - a) / max(float(hypot(*(b - a))), 1e-9)
            beyond = np.maximum(beyond, (gz[at] - a[0]) * along[1] - (gy[at] - a[1]) * along[0])
        return at, 0.5 - (beyond - grow_m) / soft_m

    def fill(ring: np.ndarray, tone: float, grow_m: float = 0.0, cover: float = 1.0, soft_m: float = edges.soft_m, strength: float = 1.0) -> None:
        at, inside = within(ring, soft_m, grow_m)
        on = np.clip(inside, 0.0, strength)[..., None]
        if hole is not None:
            on = on * hole[at][..., None]
        out[at] += (np.asarray((tone * cover, cover, 1.0, float(tone <= BLACK))) - out[at]) * on

    hole: np.ndarray | None = None
    for tone, ring in face.floors:
        fill(np.asarray(ring, dtype=float), tone, cover=SKIN_COVER if tone == SKIN else 1.0)
    openings = []
    for ring in (np.asarray(h, dtype=float) for h in holes):
        inside = np.zeros((rows, columns))
        at, share = within(ring, edges.soft_m)
        inside[at] = np.clip(share, 0.0, 1.0)
        openings.append((ring.min(0), ring.max(0), inside))
    low, high = face.heights
    (thin, wide), (faint, strong) = edges.line_m, edges.line_share
    for top, *flat in sorted(shapes, key=lambda row: row[0]):
        ring, height = np.asarray(flat, dtype=float).reshape(-1, 2), float(np.clip((top - low) / (high - low), 0.0, 1.0))
        hole = next((inside for lo, hi, inside in openings if np.all(ring.mean(0) > lo) and np.all(ring.mean(0) < hi)), None)
        fill(ring, LINE, thin + (wide - thin) * height, soft_m=edges.line_soft_m, strength=faint + (strong - faint) * height)
        fill(ring, face.darkest + (1.0 - face.darkest) * height)
    return out


@cache
def drawing(name: str) -> np.ndarray:
    return drawn(FACES[name], loft.region("drum_relief")["faces"][name])


def sampled(grid: np.ndarray, c: np.ndarray, r: np.ndarray) -> np.ndarray:
    """A picture between its steps, at columns ``c`` and rows ``r``."""
    c0, r0 = np.minimum(c.astype(int), grid.shape[1] - 2), np.minimum(r.astype(int), grid.shape[0] - 2)
    c, r = (c - c0)[:, None], (r - r0)[:, None]
    return (grid[r0, c0] * (1.0 - c) + grid[r0, c0 + 1] * c) * (1.0 - r) + (grid[r0 + 1, c0] * (1.0 - c) + grid[r0 + 1, c0 + 1] * c) * r


def paint(points: np.ndarray, normals: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """The shade and the cover of the drum's paint at each point (0 where none is), where its skin is kept from the edge band, and its hollows."""
    found = np.zeros((len(points), 4))
    folded, facing = np.array(points, dtype=float), np.array(normals, dtype=float)
    for axis in range(2):  # every quarter as the starboard upper one
        facing[:, axis] *= np.where(folded[:, axis] < 0.0, -1.0, 1.0)
        folded[:, axis] = np.abs(folded[:, axis])
    for name, face in FACES.items():
        nx, ny = np.asarray(face.normal) / hypot(*face.normal)
        at = face.local(folded)
        on = np.flatnonzero((facing[:, 0] * nx + facing[:, 1] * ny > FACING) & (at[:, 0] >= face.z[0]) & (at[:, 0] <= face.z[1])
                            & (at[:, 1] >= face.span[0]) & (at[:, 1] <= face.span[1]) & (at[:, 2] >= face.reach[0]) & (at[:, 2] <= face.reach[1]))
        if not len(on):
            continue
        found[on] = sampled(drawing(name), (at[on, 0] - face.z[0]) / PX_M, (at[on, 1] - face.span[0]) / PX_M)
    return found[:, 0] / np.maximum(found[:, 1], 1e-6), found[:, 1], found[:, 2], found[:, 3]


def pictures(names: Sequence[str], gray: tuple[float, float, float], paint: Callable[[np.ndarray, np.ndarray], tuple[np.ndarray, ...]],
             finer: Callable[[np.ndarray, np.ndarray], np.ndarray] | None = None) -> list[tuple[str, Marking]]:
    """``paint`` on each of the parts named, light in the hull's ``gray``; ``finer`` as ``Marking.picture``'s."""
    def picture(points: np.ndarray, normals: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
        shade, cover, skin, hollow = paint(points, normals)
        return shade[:, None] * np.asarray(gray), cover, hollow, skin

    drawn = Marking.picture("", picture, finer)
    return [(name, drawn) for name in names]


def markings(names: Sequence[str], gray: tuple[float, float, float]) -> list[tuple[str, Marking]]:
    """The paint on each of the drum's parts, light in the hull's ``gray``."""
    return pictures(names, gray, paint)


__all__ = ["Edges", "FACES", "Face", "drawing", "drawn", "markings", "paint", "pictures", "sampled"]
