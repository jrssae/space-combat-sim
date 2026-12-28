"""The solids the Centauri blockade platform is drawn from: closed boxes, lofts, turned bodies, and bars with their faces turned outward and
their edges rounded or hard, gathered in a :class:`Solids`.

They are written in the platform's own frame, in ring radii: ``x`` ahead, ``y`` to port, ``z`` up, from the middle of the turning ring.
:func:`place` turns that to the authored frame in meters.
"""

from __future__ import annotations

from collections.abc import Sequence

import numpy as np

from ..core.portable_math import hypot
from .narn_station_solids import Heap, rings

Point = Sequence[float]
RING_M = 100.0 / 3.24  # the turning ring's radius: the platform is 100 m wide over its gun pods
SAME_CORNER_M = 0.02


def place(p: np.ndarray | Point) -> np.ndarray:
    """Points of the platform's own frame in the authored frame, meters."""
    q = np.asarray(p, dtype=float)
    return RING_M * np.stack([-q[..., 1], q[..., 2], -q[..., 0]], axis=-1)


def turn(axis: str, degrees: float) -> np.ndarray:
    """A turn about one of the frame's axes."""
    c, s = float(np.cos(np.radians(degrees))), float(np.sin(np.radians(degrees)))
    rows = {"x": ((1, 0, 0), (0, c, -s), (0, s, c)), "y": ((c, 0, s), (0, 1, 0), (-s, 0, c)), "z": ((c, -s, 0), (s, c, 0), (0, 0, 1))}
    return np.array(rows[axis], dtype=float)


def rounded(tris: np.ndarray, crease_deg: float) -> np.ndarray:
    """Triangles (n, 3, 3) with a normal at each corner, (n, 3, 6), rounded over the edges that bend less than ``crease_deg``."""
    cross = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    size = np.linalg.norm(cross, axis=1, keepdims=True)
    unit = cross / np.maximum(size, 1e-12)
    _, corner = np.unique(np.round(tris.reshape(-1, 3) / SAME_CORNER_M).astype(np.int64), axis=0, return_inverse=True)
    corner = corner.ravel()
    normals = np.repeat(unit, 3, axis=0)
    order = np.argsort(corner, kind="stable")
    limit = np.cos(np.radians(crease_deg))
    for group in np.split(order, np.flatnonzero(np.diff(corner[order])) + 1):
        faces = group // 3
        near = (unit[faces] @ unit[faces].T) > limit
        normals[group] = near @ cross[faces]
    normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-12)
    return np.concatenate([tris, normals.reshape(-1, 3, 3)], axis=2)


def _round_frame(axis: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    u = np.cross((0.0, 0.0, 1.0) if abs(axis[2]) < 0.9 else (1.0, 0.0, 0.0), axis)
    u /= np.linalg.norm(u)
    return u, np.cross(axis, u)


class Solids(Heap):
    """A module's solids. Every ``solid`` one is also a collision hull. A subclass draws in a frame of its own with another ``place``."""

    place = staticmethod(place)

    def loft(self, loops: Sequence[Sequence[Point]], role: str, crease_deg: float = 1.0, solid: bool = False) -> None:
        """A closed body over loops of as many points each."""
        at = [self.place(loop) for loop in loops]
        tris = rings(at)
        self.solids.append(tris)
        self.add(rounded(tris, crease_deg), role, np.concatenate(at) if solid else None)

    def box(self, middle: Point, half: Point, role: str, turned: np.ndarray | None = None, solid: bool = False) -> None:
        r = np.eye(3) if turned is None else turned
        flat = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
        self.loft([(np.array([(a, b, c) for a, b in flat]) * half) @ r.T + middle for c in (-1, 1)], role, solid=solid)

    def lathe(self, profile: Sequence[tuple[float, float]], role: str, sides: int, at: Point = (0.0, 0.0, 0.0), axis: Point = (0.0, 0.0, 1.0),
              crease_deg: float = 35.0, solid: bool = False) -> None:  # fmt: skip
        """A body turned about ``axis`` through ``at``: (radius, height) from its lower end to its upper one, both ends flat."""
        way = np.asarray(axis, dtype=float) / np.linalg.norm(axis)
        u, v = _round_frame(way)
        a = 2.0 * np.pi * np.arange(sides) / sides
        circle = np.cos(a)[:, None] * u + np.sin(a)[:, None] * v
        self.loft([np.asarray(at) + r * circle + h * way for r, h in profile], role, crease_deg, solid)

    def rod(self, a: Point, b: Point, radius: float, role: str, sides: int = 8, end: float | None = None, solid: bool = False) -> None:
        """A round bar from ``a`` to ``b``, ``end`` wide there."""
        way = np.asarray(b, dtype=float) - np.asarray(a, dtype=float)
        self.lathe([(radius, 0.0), (radius if end is None else end, float(np.linalg.norm(way)))], role, sides, a, way, solid=solid)

    def ball(self, middle: Point, radius: float, role: str, sides: int = 12, solid: bool = False) -> None:
        rise = np.radians(np.linspace(-80.0, 80.0, sides // 2 + 1))
        self.lathe([(radius * float(np.cos(q)), radius * float(np.sin(q))) for q in rise], role, sides, middle, solid=solid)

    def hoop(self, section: Sequence[tuple[float, float]], role: str, sides: int, crease_deg: float = 35.0) -> None:
        """A ring about the upright axis whose cut is the convex ``section``, (radius, height)."""
        a = 2.0 * np.pi * np.arange(sides + 1) / sides
        loops = [self.place([(r * np.cos(q), r * np.sin(q), h) for r, h in section]) for q in a]
        loops[-1] = loops[0]
        tris = rings(loops, (False, False))
        self.solids.append(tris)
        self.add(rounded(tris, crease_deg), role)

    def beam(self, a: Point, b: Point, wide: float, high: float, up: Point, role: str) -> None:
        """A square bar from ``a`` to ``b``, ``high`` along ``up``."""
        p, q = np.asarray(a, dtype=float), np.asarray(b, dtype=float)
        way = (q - p) / np.linalg.norm(q - p)
        across = np.cross(up, way)
        across /= np.linalg.norm(across)
        self.box(0.5 * (p + q), (0.5 * wide, 0.5 * high, 0.5 * float(np.linalg.norm(q - p))), role, np.stack([across, np.cross(way, across), way], axis=1))

    def hull(self, points: np.ndarray | Sequence[Point]) -> None:
        """A collision hull round some points of the platform's frame."""
        self.hulls.append(self.place(points).reshape(-1, 3))


def reach(points: np.ndarray) -> np.ndarray:
    """How far points of the platform's frame lie from the ring's axis."""
    return hypot(points[..., 0], points[..., 1])


__all__ = ["RING_M", "Solids", "place", "reach", "rounded", "turn"]
