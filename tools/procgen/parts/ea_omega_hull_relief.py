"""What the Omega's spines and command block wear in paint: the launch cells and the pipes of the flanks' bays, light on black; the hatches,
grilles and vents of the slopes; the recesses' pipes; the rail's grille. Drawn as the drum's (``parts/ea_omega_relief.py``) from measured
outlines (``ea_omega_data/hull_relief.json``, ``tools/refview/omega_hull_relief.py``), for what the triangle budget has no room for. One
quarter is measured where the four are alike; the recesses above and below are each their own.
"""

from __future__ import annotations

import dataclasses
from collections.abc import Sequence
from functools import cache

import numpy as np

from ..core.textures import Marking
from . import ea_omega_loft as loft
from . import ea_omega_relief as relief

Vec = tuple[float, float, float]
Ring = tuple[tuple[float, float], ...]
FACING = 0.85
FINER = 2.0  # the painted sides' texels, as many to one of the hull's: their pipes are a meter wide


@dataclasses.dataclass(frozen=True)
class Side:
    """One flat side of the hull, seen square on: which way it looks (``out``) and which way is up on it, how far out it lies (``at``), what
    is painted on it (``z`` along the ship, ``span`` up it, ``reach`` below and above it), its floors, the heights painted darkest and
    lightest, the axes (x, y) it is mirrored over, the holes whose slats end at their rims, and its edges (``relief.Edges``)."""

    out: Vec
    up: Vec
    at: float
    z: tuple[float, float]
    span: tuple[float, float]
    reach: tuple[float, float]
    heights: tuple[float, float]
    floors: tuple[tuple[float, Ring], ...] = ()
    mirrored: tuple[bool, bool] = (False, False)
    holes: tuple[Ring, ...] = ()
    edges: relief.Edges = relief.Edges(soft_m=0.7, line_m=(0.05, 0.4), line_soft_m=1.0)
    darkest: float = 0.6

    def local(self, points: np.ndarray) -> np.ndarray:
        """Points as (along the ship, up the side, out of it)."""
        out, up = (np.asarray(a) / np.linalg.norm(a) for a in (self.out, self.up))
        return np.stack([points[..., 2], points @ up, points @ out - self.at], axis=-1)

    def folded(self, points: np.ndarray, normals: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        """Points and normals brought over to the quarter this side is measured in."""
        points, normals = np.array(points, dtype=float), np.array(normals, dtype=float)
        for axis in (a for a in range(2) if self.mirrored[a]):
            normals[:, axis] *= np.where(points[:, axis] < 0.0, -1.0, 1.0)
            points[:, axis] = np.abs(points[:, axis])
        return points, normals

    def faces(self, normals: np.ndarray) -> np.ndarray:
        """Whether each normal looks this side's way."""
        return normals @ (np.asarray(self.out) / np.linalg.norm(self.out)) > FACING


def _stadium(z0: float, z1: float, y0: float, y1: float, steps: int = 8) -> Ring:
    """A slot with round ends."""
    r, y = 0.5 * (y1 - y0), 0.5 * (y0 + y1)
    turn = np.linspace(-0.5 * np.pi, 0.5 * np.pi, steps + 1)
    right = [(z1 - r + r * float(np.cos(a)), y + r * float(np.sin(a))) for a in turn]
    return (*right, *((z0 + r - r * float(np.cos(a)), y - r * float(np.sin(a))) for a in turn))


def _cut_box(z0: float, z1: float, y0: float, y1: float, cut: float) -> Ring:
    """A box with its corners cut."""
    return ((z0 + cut, y0), (z1 - cut, y0), (z1, y0 + cut), (z1, y1 - cut), (z1 - cut, y1), (z0 + cut, y1), (z0, y1 - cut), (z0, y0 + cut))


_box = relief._box
_X, _Y, _QUARTERS = (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), (True, True)
RIM = 0.9  # the vents' raised rims
# The launch cells' caps are red: the wide shadows of the valves on them darken their middles.
CELL_EDGES = relief.Edges(soft_m=0.7)
# The slopes are open plating: their parts are drawn thin and soft, or they read as stickers.
SLOPE_EDGES = relief.Edges(soft_m=0.7, line_m=(0.0, 0.15), line_soft_m=0.9, line_share=(0.25, 0.6))


def _slope(z: tuple[float, float], vent_z: float, grille_z: float) -> Side:
    vent, grille = _stadium(vent_z + 0.9, vent_z + 33.4, -18.1, -8.7), _cut_box(grille_z, grille_z + 24.8, -14.9, 1.4, 3.5)
    return Side((21.0, 30.0, 0.0), (-30.0, 21.0, 0.0), 71.0, z, (-22.0, 10.0), (-3.0, 8.0), (0.0, 3.0),
                ((RIM, _stadium(vent_z, vent_z + 34.3, -19.0, -7.8)), (relief.BLACK, vent), (relief.BLACK, grille)), _QUARTERS, (vent, grille), SLOPE_EDGES)


def _bay(z: tuple[float, float], *floors: Ring) -> Side:
    """The flank's upper bay (its mirror image is the lower one): pipes on black between two rails."""
    return Side(_X, _Y, 59.0, z, (19.5, 44.0), (-2.0, 8.0), (0.0, 4.0), tuple((relief.BLACK, f) for f in floors), _QUARTERS)


def _cells(z: tuple[float, float], *floors: Ring) -> Side:
    """The flank's middle bay: the launch cells on black, and the slatted boxes between them."""
    return Side(_X, _Y, 62.0, z, (-0.6, 19.5), (-3.5, 17.0), (0.0, 3.0), tuple((relief.BLACK, f) for f in floors), _QUARTERS, edges=CELL_EDGES)


def _recess(sign: float) -> Side:
    return Side((0.0, sign, 0.0), _X, 58.0, (938.0, 1216.0), (-23.5, 23.5), (-1.5, 10.5), (0.0, 4.0), ((relief.SKIN, _box(945.0, 1206.5, -18.5, 18.5)),))


SIDES = {
    "aft_bay": _bay((938.0, 1215.0), _box(941.0, 1212.5, 22.8, 43.0)),
    "aft_cells": _cells((912.0, 1213.0), _box(976.0, 1061.3, -0.6, 19.5), _box(1061.3, 1098.7, 9.6, 19.5), _box(1098.7, 1185.5, -0.6, 19.5),
                        _box(941.0, 976.0, 14.6, 19.5), _box(1185.5, 1212.5, 13.0, 19.5)),
    "aft_slope": _slope((912.0, 1243.0), 1038.2, 964.1),
    "aft_top": _recess(1.0),
    "aft_keel": _recess(-1.0),
    "fore_bay": _bay((358.0, 477.0), _box(360.0, 474.6, 22.8, 43.0)),
    "fore_cells": _cells((358.0, 502.0), _box(373.6, 459.4, -0.6, 19.5), _box(459.4, 474.6, 14.6, 19.5)),
    "fore_slope": _slope((358.0, 502.0), 364.9, 447.9),
    "command": Side(_X, _Y, 75.0, (328.0, 372.0), (-0.6, 8.0), (-2.0, 5.0), (-1.5, 1.5), mirrored=_QUARTERS),
}


@cache
def drawing(name: str) -> np.ndarray:
    """One side's picture, as the drum's (``relief.drawn``)."""
    side = SIDES[name]
    return relief.drawn(side, loft.region("hull_relief")["faces"][name], side.edges, side.holes)


def _on(side: Side, points: np.ndarray, normals: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Which of the points lie on a side, and where on it."""
    points, normals = side.folded(points, normals)
    at = side.local(points)
    return np.flatnonzero(side.faces(normals) & np.all([(at[:, k] >= lo) & (at[:, k] <= hi) for k, (lo, hi) in enumerate((side.z, side.span, side.reach))], axis=0)), at


def paint(points: np.ndarray, normals: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """As ``relief.paint``: the shade and the cover of the paint at each point, where its skin is kept from the edge band, and its hollows."""
    found = np.zeros((len(points), 4))
    for name, side in SIDES.items():
        near = np.flatnonzero((points[:, 2] >= side.z[0]) & (points[:, 2] <= side.z[1]))
        on, at = _on(side, points[near], normals[near])
        if len(on):
            found[near[on]] = relief.sampled(drawing(name), (at[on, 0] - side.z[0]) / relief.PX_M, (at[on, 1] - side.span[0]) / relief.PX_M)
    return found[:, 0] / np.maximum(found[:, 1], 1e-6), found[:, 1], found[:, 2], found[:, 3]


def finer(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """How many texels each point asks for one of the hull's: more where the paint lies."""
    texels = np.ones(len(points))
    for side in SIDES.values():
        texels[_on(side, points, normals)[0]] = FINER
    return texels


def markings(names: Sequence[str], gray: tuple[float, float, float]) -> list[tuple[str, Marking]]:
    """The paint on each of the parts named, light in the hull's ``gray``."""
    return relief.pictures(names, gray, paint, finer)


__all__ = ["FINER", "SIDES", "Side", "drawing", "finer", "markings", "paint"]
