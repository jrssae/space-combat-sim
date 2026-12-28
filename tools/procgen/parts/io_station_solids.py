"""Drawing tools of the transfer station at Io: a :class:`Heap` gathers faces with their normals and one paint role each, and hands over a module.

Round things turn about the z axis; an angle runs from starboard (+x) over the top (+y), in degrees. ``turned`` draws a band round the axis from a
section (radius, z) that is walked with the outside on its left hand, seen with the radius to the right and z up.
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass, field

import numpy as np

from ..core import collision as col
from ..styles import Style
from . import capital as cp
from .centauri_primus_hull import mesh_of

Point = Sequence[float]
AXIS = np.array([0.0, 0.0, 1.0])


def unit(v: np.ndarray | Point) -> np.ndarray:
    v = np.asarray(v, dtype=float)
    return v / np.maximum(np.sqrt((v * v).sum(axis=-1, keepdims=True)), 1e-12)


def out(degrees: np.ndarray | float) -> np.ndarray:
    """The way out from the axis at an angle."""
    a = np.radians(degrees)
    return np.stack([np.cos(a), np.sin(a), np.zeros_like(a)], axis=-1)


def on(radius: np.ndarray | float, degrees: np.ndarray | float, z: np.ndarray | float) -> np.ndarray:
    """A place by its distance from the axis, its angle and how far aft it lies."""
    radius, degrees, z = np.broadcast_arrays(np.asarray(radius, dtype=float), np.asarray(degrees, dtype=float), np.asarray(z, dtype=float))
    return out(degrees) * radius[..., None] + AXIS * z[..., None]


def frame(degrees: float) -> np.ndarray:
    """The axes at an angle, as rows: out, round (toward greater angles), aft."""
    o = out(degrees)
    return np.array([o, np.cross(AXIS, o), AXIS])


def outline_of(points: Sequence[Point]) -> np.ndarray:
    """A flat outline from its first quarter's corners (x, y both positive, from starboard to the top), mirrored to all four."""
    q = np.asarray(points, dtype=float)
    half = np.concatenate([q, q[::-1] * (-1.0, 1.0)])
    whole = np.concatenate([half, -half])
    keep = np.abs(whole - np.roll(whole, 1, axis=0)).max(axis=1) > 1e-6
    return whole[keep]


@dataclass
class Heap:
    """The faces of one module, their paint roles, and its collision shapes and hardpoints."""

    soup: list[np.ndarray] = field(default_factory=list)
    roles: list[np.ndarray] = field(default_factory=list)
    shapes: list[col.Shape] = field(default_factory=list)
    points: list[cp.Hardpoint] = field(default_factory=list)

    # --- faces ---------------------------------------------------------------------------------------------------------------------
    def add(self, places: np.ndarray, normals: np.ndarray, role: str | np.ndarray) -> None:
        """Triangles (n, 3, 3) with their corners' normals; each is turned to look the way its normals do, and slivers are left out."""
        places, normals = np.asarray(places, dtype=float).reshape(-1, 3, 3), np.asarray(normals, dtype=float).reshape(-1, 3, 3)
        cross = np.cross(places[:, 1] - places[:, 0], places[:, 2] - places[:, 0])
        size = np.sqrt((cross * cross).sum(axis=1))
        back = (cross * normals.sum(axis=1)).sum(axis=1) < 0.0
        places[back], normals[back] = places[back][:, ::-1], normals[back][:, ::-1]
        keep = size > 1e-5
        names = np.full(len(places), role, dtype=object) if isinstance(role, str) else np.asarray(role, dtype=object)
        self.soup.append(np.concatenate([places, unit(normals)], axis=2)[keep])
        self.roles.append(names[keep])

    def flat(self, corners: np.ndarray | Sequence[Point], role: str, looks: Point) -> None:
        """A flat convex face that looks more or less along ``looks``."""
        c = np.asarray(corners, dtype=float)
        tris = np.array([[c[0], c[k], c[k + 1]] for k in range(1, len(c) - 1)])
        n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]).sum(axis=0)
        n = unit(n if n @ np.asarray(looks, dtype=float) >= 0.0 else -n)
        self.add(tris.copy(), np.broadcast_to(n, tris.shape).copy(), role)

    def body(self, loops: Sequence[np.ndarray], role: str, first: str | None = "", last: str | None = "") -> None:
        """A closed flat-faced body over loops of as many corners each; ``first`` and ``last`` paint its ends (None: that end is left open)."""
        loops = [np.asarray(q, dtype=float) for q in loops]
        middle = np.mean([q.mean(axis=0) for q in loops], axis=0)
        for a, b in zip(loops, loops[1:], strict=False):
            core = 0.5 * (a.mean(axis=0) + b.mean(axis=0))
            for k in range(len(a)):
                m = (k + 1) % len(a)
                quad = np.array([a[k], a[m], b[m], b[k]])
                self.flat(quad, role, quad.mean(axis=0) - core)
        for loop, paint in ((loops[0], first), (loops[-1], last)):
            if paint is not None:
                self.flat(loop, paint or role, loop.mean(axis=0) - middle)

    def block(self, at: Point, axes: np.ndarray, half: Point, role: str, bevel: float = 0.0, top: str = "", bottom: bool = True) -> None:
        """A box round ``at`` with its half sizes along the rows of ``axes``; the last axis is its up, where it is ``bevel`` smaller all round."""
        at, axes = np.asarray(at, dtype=float), np.asarray(axes, dtype=float)
        ring = np.array([(1, 1), (-1, 1), (-1, -1), (1, -1)], dtype=float)
        low = at + (ring * (half[0], half[1])) @ axes[:2] - half[2] * axes[2]
        high = at + (ring * (half[0] - bevel, half[1] - bevel)) @ axes[:2] + half[2] * axes[2]
        self.body([low, high], role, "" if bottom else None, top or role)

    def bar(self, a: Point, b: Point, radius: float, role: str, sides: int = 6, end: float | None = None, caps: bool = True) -> None:
        """A round bar from one place to another, its sides drawn smooth."""
        a, b = np.asarray(a, dtype=float), np.asarray(b, dtype=float)
        way = unit(b - a)
        side = unit(np.cross(way, (0.0, 1.0, 0.0) if abs(way[1]) < 0.9 else (1.0, 0.0, 0.0)))
        turn = 2.0 * np.pi * np.arange(sides + 1) / sides
        round_ = np.cos(turn)[:, None] * side + np.sin(turn)[:, None] * np.cross(way, side)
        self._sheet(np.stack([a + radius * round_, b + (radius if end is None else end) * round_]), np.stack([round_, round_]), role)
        if caps:
            self.flat((a + radius * round_)[:-1], role, -way)
            self.flat((b + (radius if end is None else end) * round_)[:-1], role, way)

    def pipe(self, places: Sequence[Point], radius: float, role: str, sides: int = 6) -> None:
        """Bars from place to place, with a ball's worth of overlap at the bends; every other one is a hair thinner, so no two sides share a plane there."""
        p = np.asarray(places, dtype=float)
        for k, (a, b) in enumerate(zip(p, p[1:], strict=False)):
            way = 0.6 * radius * unit(b - a)
            self.bar(a - way, b + way, radius * (1.0 - 0.04 * (k % 2)), role, sides)

    def lathe(self, at: Point, way: Point, profile: Sequence[tuple[float, float, str]], sides: int = 12, smooth: bool = False) -> None:
        """A body turned about the line from ``at`` along ``way``: (distance, radius, role of the band that starts there)."""
        at, way = np.asarray(at, dtype=float), unit(way)
        side = unit(np.cross(way, (0.0, 1.0, 0.0) if abs(way[1]) < 0.9 else (1.0, 0.0, 0.0)))
        turn = 2.0 * np.pi * np.arange(sides + 1) / sides
        round_ = np.cos(turn)[:, None] * side + np.sin(turn)[:, None] * np.cross(way, side)
        slopes = [unit(np.array([d1 - d0, r0 - r1])) for (d0, r0, _), (d1, r1, _) in zip(profile, profile[1:], strict=False)]
        for k, ((d0, r0, role), (d1, r1, _)) in enumerate(zip(profile, profile[1:], strict=False)):
            ends = []
            for other in (k - 1, k + 1):
                near = smooth and 0 <= other < len(slopes) and float(slopes[k] @ slopes[other]) > 0.6
                ends.append(unit(slopes[k] + slopes[other]) if near else slopes[k])
            rows = np.stack([at + d * way + r * round_ for d, r in ((d0, r0), (d1, r1))])
            self._sheet(rows, np.stack([n[0] * round_ + n[1] * way for n in ends]), role)

    def _sheet(self, rows: np.ndarray, normals: np.ndarray, role: str | np.ndarray) -> None:
        """A grid of places (rows, columns, 3) as faces; ``role`` one word, or one for each cell (rows - 1, columns - 1)."""
        a, b, c, d = (rows[:-1, :-1], rows[:-1, 1:], rows[1:, 1:], rows[1:, :-1])
        na, nb, nc, nd = (normals[:-1, :-1], normals[:-1, 1:], normals[1:, 1:], normals[1:, :-1])
        cells = a.shape[0] * a.shape[1]
        names = np.broadcast_to(np.asarray(role, dtype=object), a.shape[:2]).reshape(cells)
        for tri, nor in (((a, b, c), (na, nb, nc)), ((a, c, d), (na, nc, nd))):
            self.add(np.stack(tri, axis=2).reshape(-1, 3, 3).copy(), np.stack(nor, axis=2).reshape(-1, 3, 3).copy(), names)

    def turned(self, section: Sequence[tuple[float, float]], roles: Sequence[str], angles: np.ndarray, smooth: bool = False) -> None:
        """A band round the axis: the section's stretches in ``roles``, at each of ``angles``. ``smooth`` rounds the bends it has under 35 degrees."""
        p = np.asarray(section, dtype=float)
        step = np.diff(p, axis=0)
        flat = unit(np.stack([-step[:, 1], step[:, 0]], axis=1))
        round_ = out(angles)
        for k, role in enumerate(roles):
            ends = []
            for other in (k - 1, k + 1):
                near = smooth and 0 <= other < len(roles) and float(flat[k] @ flat[other]) > 0.82
                ends.append(unit(flat[k] + flat[other]) if near else flat[k])
            rows = np.stack([p[j, 0] * round_ + p[j, 1] * AXIS for j in (k, k + 1)])
            self._sheet(rows, np.stack([n[0] * round_ + n[1] * AXIS for n in ends]), role)

    def between(self, inner: np.ndarray, outer: np.ndarray, z: float, role: str, aft: bool) -> None:
        """The flat face across the axis between two outlines round it, each seen whole from the axis; it looks aft or ahead."""
        rings = []
        for ring in (inner, outer):
            turn = np.degrees(np.arctan2(ring[:, 1], ring[:, 0])) % 360.0
            first = int(np.argmin(turn))
            rings.append((np.roll(ring, -first, axis=0), np.sort(turn)))
        (a, ta), (b, tb) = rings
        ta, tb = np.append(ta, ta[0] + 360.0), np.append(tb, tb[0] + 360.0)
        a, b = np.vstack([a, a[:1]]), np.vstack([b, b[:1]])
        looks = AXIS if aft else -AXIS
        i = j = 0
        tris = []
        while i < len(a) - 1 or j < len(b) - 1:
            if j == len(b) - 1 or (i < len(a) - 1 and ta[i + 1] <= tb[j + 1]):
                tris.append([a[i], a[i + 1], b[j]])
                i += 1
            else:
                tris.append([a[i], b[j + 1], b[j]])
                j += 1
        flat = np.array(tris)
        places = np.concatenate([flat, np.full((*flat.shape[:2], 1), z)], axis=2)
        self.add(places, np.broadcast_to(looks, places.shape).copy(), role)

    def walls(self, outline: np.ndarray, z0: float, z1: float, role: str | Sequence[str], inside: bool = False, other: np.ndarray | None = None) -> None:
        """The sides of an outline pulled along the axis, seen from outside or from ``inside``; ``other`` is its shape at ``z1`` if not the same."""
        end = outline if other is None else other
        area = float((outline[:, 0] * np.roll(outline[:, 1], -1) - outline[:, 1] * np.roll(outline[:, 0], -1)).sum())
        for k in range(len(outline)):
            m = (k + 1) % len(outline)
            way = outline[m] - outline[k]
            looks = np.array([way[1], -way[0], 0.0]) * (1.0 if (area > 0.0) != inside else -1.0)
            quad = [(*outline[k], z0), (*outline[m], z0), (*end[m], z1), (*end[k], z1)]
            self.flat(quad, role if isinstance(role, str) else role[k], looks)

    # --- what stops shots and craft --------------------------------------------------------------------------------------------------
    def solid(self, corners: np.ndarray) -> None:
        """A convex collision body round corners."""
        self.shapes.append(col.hull(f"part_{len(self.shapes)}", np.asarray(corners, dtype=float).reshape(-1, 3), strict=False))

    def solid_box(self, at: Point, axes: np.ndarray, half: Point) -> None:
        signs = np.array([(x, y, z) for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)], dtype=float)
        self.solid(np.asarray(at, dtype=float) + (signs * np.asarray(half, dtype=float)) @ np.asarray(axes, dtype=float))

    def solid_bar(self, a: Point, b: Point, radius: float) -> None:
        self.shapes.append(col.capsule_between(f"part_{len(self.shapes)}", a, b, radius))

    def solid_sectors(self, section: Sequence[tuple[float, float]], start: float, end: float, count: int) -> None:
        """A band round the axis as convex pieces, its hole left open."""
        edges = np.linspace(start, end, count + 1)
        p = np.asarray(section, dtype=float)
        for a, b in zip(edges[:-1], edges[1:], strict=True):
            self.solid(np.concatenate([on(p[:, 0], np.full(len(p), t), p[:, 1]) for t in (a, 0.5 * (a + b), b)]))

    # --- handing over ------------------------------------------------------------------------------------------------------------------
    def triangles(self) -> np.ndarray:
        """Every face as (n, 3, 3) places."""
        return np.concatenate(self.soup)[..., :3]

    def module(self, name: str, section: str, style: Style, skin: str = cp.SKIN_HULL, fine: float = 1.0) -> cp.Module:
        """The heap as a module of a damage section; one without a shape of its own is drawn but lets shots through."""
        mesh = mesh_of(np.concatenate(self.soup), np.concatenate(self.roles), style)
        shapes = [s.renamed(f"{name}_{k:02d}") for k, s in enumerate(self.shapes)]
        area = mesh.area()
        part = cp.Part(name, mesh, {}, [], round(area * cp.AREAL_DENSITY_KG_M2, 1), "")
        return cp.Module(part, tuple(shapes), tuple(self.points), None, cp.LONE, fine, section, skin, covered=bool(shapes))


__all__ = ["AXIS", "Heap", "frame", "on", "out", "outline_of", "unit"]
