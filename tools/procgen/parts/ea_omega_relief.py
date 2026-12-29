"""What the Omega's drum wears in paint: the lattices, pipes, vents and door frames on its faces that the triangle budget has no room for,
drawn from their measured outlines (``ea_omega_data/drum_relief.json``, ``tools/refview/omega_relief.py``) as light shapes on dark floors, the
higher a part stands the lighter. One quarter is measured (starboard, upper arm); the other three wear its mirror images. The paint lies on
whatever part of the drum has its face there, so a lattice's built bars are light where the picture has them. Frame and numbers as
``parts/ea_omega.py``'s; only at rest (the arms up and down), as the ship is built.
"""

from __future__ import annotations

import dataclasses
from collections.abc import Sequence
from functools import cache

import numpy as np

from ..core.textures import Marking
from . import ea_omega_loft as loft

PX_M = 0.25  # the drawings' own grid
SOFT_M = 0.8  # a texel of the drum's maps: every edge fades over it, so thin bars come out even
EDGE_M, EDGE = 0.6, 0.06  # the dark line round every part, and its shade
BLACK, DARK, DIM = 0.03, 0.09, 0.25  # floors, as shares of the hull's gray: a deep trough, a recess, the edge band's own shade
HOLLOW = (0.1, 0.3)  # the shades between which a floor turns from a hollow into plating
FACING = 0.9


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
    darkest: float = 0.3

    def local(self, points: np.ndarray) -> np.ndarray:
        """Points as (along the ship, up the face, out of it)."""
        nx, ny = np.asarray(self.normal) / np.hypot(*self.normal)
        x, y, z = points[..., 0], points[..., 1], points[..., 2]
        return np.stack([z, nx * y - ny * x, nx * x + ny * y - self.at], axis=-1)


def _box(z0: float, z1: float, y0: float, y1: float) -> tuple[tuple[float, float], ...]:
    return ((z0, y0), (z1, y0), (z1, y1), (z0, y1))


FORE, AFT = 546.2, 871.4
_PIT = ((567.6, -5.6), (579.5, -19.0), (653.7, -19.0), (653.7, 19.0), (579.5, 19.0), (567.6, 5.6))
_DOORWAY = ((606.4, 73.0), (639.1, 73.0), (639.1, 78.5), (632.7, 85.9), (611.6, 85.9), (606.4, 78.5))
_DOORS = ((0.95, _box(600.4, 645.0, 70.6, 90.3)), (DARK, _DOORWAY))  # the hangar's lit door plates


def _aft(ring: tuple[tuple[float, float], ...]) -> tuple[tuple[float, float], ...]:
    """An outline's twin aft of the drum's middle."""
    return tuple((FORE + AFT - z, y) for z, y in reversed(ring))


FACES = {
    "trough": Face((1.0, 1.0), 169.0, (42.0, 85.0), (558.0, 860.0), (-4.5, 5.0), (0.8, 2.4), ((BLACK, _box(560.0, 857.7, 42.2, 84.8)),), 0.13),
    "upright": Face((1.0, 0.0), 91.1, (110.0, 135.5), (552.0, 866.0), (-1.5, 5.0), (0.8, 1.9), ((DARK, _box(554.0, 863.6, 110.9, 134.6)),), 0.16),
    "lower": Face((0.757, -0.653), 2.74, (108.0, 134.0), (550.0, 868.0), (-1.5, 5.0), (0.5, 2.0), ((DARK, _box(552.5, 863.9, 110.0, 132.5)),)),
    "hub_slope": Face((0.691, 0.723), 65.46, (-17.0, 9.0), (550.0, 868.0), (-3.0, 5.0), (0.5, 2.0), ((DARK, _box(552.2, 863.4, -14.0, 6.0)),)),
    "arm_foot": Face((1.0, 0.0), 24.6, (54.0, 74.6), (FORE, AFT), (-1.0, 14.0), (0.5, 4.0), ((DARK, _box(548.0, 870.0, 54.0, 74.6)),)),
    "flank": Face((1.0, 0.0), 60.5, (-0.6, 32.5), (548.0, 870.0), (-3.0, 12.0), (0.5, 4.0),
                  ((DARK, _PIT), (DARK, _aft(_PIT)), (DARK, _box(670.2, 747.6, -12.7, 12.7)))),
    "neck": Face((1.0, 0.0), 25.1, (185.0, 208.6), (FORE, AFT), (-1.0, 26.0), (1.0, 12.0), ((DARK, _box(566.0, 852.0, 185.0, 208.6)),)),
    "clamps": Face((1.0, 0.0), 69.4, (223.5, 243.4), (FORE, AFT), (-1.0, 16.0), (1.0, 6.0)),
    "door_fore": Face((0.51, 0.86), 242.8, (70.0, 91.0), (599.0, 646.5), (-2.5, 1.5), (-1.6, 0.0), _DOORS),
    "door_aft": Face((0.51, 0.86), 242.8, (70.0, 91.0), (FORE + AFT - 646.5, FORE + AFT - 599.0), (-2.5, 1.5), (-1.6, 0.0),
                     tuple((tone, _aft(ring)) for tone, ring in _DOORS)),
    "upper": Face((0.876, 0.484), 163.45, (188.5, 216.5), (FORE, AFT), (-1.5, 16.0), (0.5, 4.0), ((DARK, _box(549.0, 868.6, 190.0, 215.6)),)),
    "band": Face((1.0, 0.0), 37.9, (269.0, 289.5), (FORE, AFT), (-3.0, 8.0), (0.5, 3.0), ((DIM, _box(549.0, 868.6, 270.0, 288.6)),)),
    "roof_slope": Face((0.735, 0.679), 224.06, (187.0, 203.5), (FORE, AFT), (-1.5, 6.0), (-0.5, 1.5), darkest=0.7),
    "roof": Face((0.0, 1.0), 305.2, (-22.5, 0.6), (FORE, AFT), (-1.5, 6.0), (0.5, 3.0)),
}


@cache
def drawing(name: str) -> tuple[np.ndarray, np.ndarray]:
    """One face's picture, a row per step up it and a column per step along the ship: each point's shade (a share of the hull's gray) and
    how much of the plating it covers."""
    face = FACES[name]
    columns, rows = (int(np.ceil((hi - lo) / PX_M)) + 1 for lo, hi in (face.z, face.span))
    z, y = face.z[0] + PX_M * np.arange(columns), face.span[0] + PX_M * np.arange(rows)
    shade, cover = np.zeros((rows, columns)), np.zeros((rows, columns))

    def fill(ring: np.ndarray, tone: float, grow_m: float = 0.0) -> None:
        lo, hi = ring.min(0) - grow_m - SOFT_M, ring.max(0) + grow_m + SOFT_M
        r, c = slice(*np.searchsorted(y, (lo[1], hi[1]))), slice(*np.searchsorted(z, (lo[0], hi[0])))
        gz, gy = np.meshgrid(z[c], y[r])
        if not gz.size:
            return
        out = np.full(gz.shape, -np.inf)
        for a, b in zip(ring, np.roll(ring, -1, 0), strict=True):
            along = (b - a) / max(float(np.hypot(*(b - a))), 1e-9)
            out = np.maximum(out, (gz - a[0]) * along[1] - (gy - a[1]) * along[0])
        on = np.clip(0.5 - (out - grow_m) / SOFT_M, 0.0, 1.0)
        shade[r, c] += (tone - shade[r, c]) * np.where(cover[r, c] > 0.0, on, 1.0 * (on > 0.0))
        cover[r, c] = np.maximum(cover[r, c], on)

    for tone, ring in face.floors:
        fill(np.asarray(ring, dtype=float), tone)
    low, high = face.heights
    for top, *flat in sorted(loft.region("drum_relief")["faces"][name], key=lambda row: row[0]):
        ring = np.asarray(flat, dtype=float).reshape(-1, 2)
        fill(ring, EDGE, EDGE_M)
        fill(ring, face.darkest + (1.0 - face.darkest) * float(np.clip((top - low) / (high - low), 0.0, 1.0)))
    return shade, cover


def paint(points: np.ndarray, normals: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The shade and the cover of the drum's paint at each point (0 where none is)."""
    shade, cover = np.zeros(len(points)), np.zeros(len(points))
    folded, facing = np.array(points, dtype=float), np.array(normals, dtype=float)
    for axis in range(2):  # every quarter as the starboard upper one
        facing[:, axis] *= np.where(folded[:, axis] < 0.0, -1.0, 1.0)
        folded[:, axis] = np.abs(folded[:, axis])
    for name, face in FACES.items():
        nx, ny = np.asarray(face.normal) / np.hypot(*face.normal)
        at = face.local(folded)
        on = np.flatnonzero((facing[:, 0] * nx + facing[:, 1] * ny > FACING) & (at[:, 0] >= face.z[0]) & (at[:, 0] <= face.z[1])
                            & (at[:, 1] >= face.span[0]) & (at[:, 1] <= face.span[1]) & (at[:, 2] >= face.reach[0]) & (at[:, 2] <= face.reach[1]))
        if not len(on):
            continue
        tones, covers = drawing(name)
        c, r = (at[on, 0] - face.z[0]) / PX_M, (at[on, 1] - face.span[0]) / PX_M
        c0, r0 = np.minimum(c.astype(int), tones.shape[1] - 2), np.minimum(r.astype(int), tones.shape[0] - 2)
        c, r = c - c0, r - r0
        for out, grid in ((shade, tones), (cover, covers)):
            out[on] = (grid[r0, c0] * (1.0 - c) + grid[r0, c0 + 1] * c) * (1.0 - r) + (grid[r0 + 1, c0] * (1.0 - c) + grid[r0 + 1, c0 + 1] * c) * r
    return shade, cover


def markings(names: Sequence[str], gray: tuple[float, float, float]) -> list[tuple[str, Marking]]:
    """The paint on each of the drum's parts, light in the hull's ``gray``."""
    def picture(points: np.ndarray, normals: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
        shade, cover = paint(points, normals)
        return shade[:, None] * np.asarray(gray), cover, cover * np.clip((HOLLOW[1] - shade) / (HOLLOW[1] - HOLLOW[0]), 0.0, 1.0)

    drawn = Marking.picture("", picture)
    return [(name, drawn) for name in names]


__all__ = ["FACES", "Face", "drawing", "markings", "paint"]
