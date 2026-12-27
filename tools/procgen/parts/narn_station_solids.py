"""Simple closed solids for hulls built from many blocks, such as the Narn stations: boxes, beveled plates on a sloped face, bars, turned
bodies, and stepped masses that need no hidden faces between their steps. A solid is a list of triangles with their normals and one paint
role each; :class:`Heap` gathers them and hands over a module.

Frame of an arm: ``s`` meters out along it, ``t`` to its right and ``w`` up; :func:`place` turns that to the authored frame, where the arm
points ahead (-z).
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass, field

import numpy as np

from ..core import collision as col
from ..styles import Style
from . import Part
from . import capital as cp
from .centauri_primus_hull import mesh_of

Point = Sequence[float]
LAP_M = 8.0  # how far a hanging cell's collision reaches up into what it hangs from
UNSEEN = "unseen"  # the role of a face that closes a solid but that another solid covers: it is not drawn


def place(stw: np.ndarray | Point) -> np.ndarray:
    """Points of an arm's own frame (s, t, w) in the authored frame."""
    p = np.asarray(stw, dtype=float)
    return np.stack([p[..., 1], p[..., 2], -p[..., 0]], axis=-1)


def turned(degrees: float) -> np.ndarray:
    """The turn about the upright axis that carries the arm ahead onto one ``degrees`` to starboard of it."""
    a = np.radians(degrees)
    return np.array([[np.cos(a), 0.0, -np.sin(a)], [0.0, 1.0, 0.0], [np.sin(a), 0.0, np.cos(a)]])


def _unit(v: np.ndarray) -> np.ndarray:
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def flat(tris: np.ndarray) -> np.ndarray:
    """Triangles (n, 3, 3) with their faces' own normals, (n, 3, 6)."""
    tris = np.asarray(tris, dtype=float).reshape(-1, 3, 3)
    n = _unit(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]))
    return np.concatenate([tris, np.repeat(n[:, None], 3, axis=1)], axis=2)


def fan(ring: np.ndarray) -> list[np.ndarray]:
    """A convex polygon as triangles."""
    return [np.stack([ring[0], ring[k], ring[k + 1]]) for k in range(1, len(ring) - 1)]


def rings(loops: Sequence[np.ndarray], caps: tuple[bool, bool] = (True, True)) -> np.ndarray:
    """A closed body drawn over loops of as many points each, its faces turned outward."""
    out: list[np.ndarray] = []
    for a, b in zip(loops, loops[1:], strict=False):
        for k in range(len(a)):
            m = (k + 1) % len(a)
            out += [np.stack([a[k], a[m], b[m]]), np.stack([a[k], b[m], b[k]])]
    if caps[0]:
        out += [t[::-1] for t in fan(np.asarray(loops[0]))]
    if caps[1]:
        out += fan(np.asarray(loops[-1]))
    tris = np.array(out)
    size = np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1)
    tris = tris[size > 1e-6]
    return tris if signed_volume(tris) > 0.0 else tris[:, ::-1]


def signed_volume(tris: np.ndarray) -> float:
    at = tris - tris.mean(axis=(0, 1))
    return float((at[:, 0] * np.cross(at[:, 1], at[:, 2])).sum() / 6.0)


@dataclass
class Heap:
    """The solids of one module: triangles with normals, their roles, and the collision hulls round them (authored frame)."""

    soup: list[np.ndarray] = field(default_factory=list)
    roles: list[np.ndarray] = field(default_factory=list)
    hulls: list[np.ndarray] = field(default_factory=list)
    solids: list[np.ndarray] = field(default_factory=list)  # each convex body's own triangles, for :func:`shut_in`

    def add(self, soup: np.ndarray, role: str | np.ndarray, solid: np.ndarray | None = None) -> None:
        if len(soup):
            self.soup.append(soup if soup.shape[-1] == 6 else flat(soup))
            self.roles.append(np.full(len(soup), role, dtype=object) if isinstance(role, str) else role)
        if solid is not None:
            self.hulls.append(np.asarray(solid, dtype=float).reshape(-1, 3))

    def body(self, loops: Sequence[np.ndarray], role: str, solid: bool = False, end: str | None = None) -> None:
        """A closed body over loops; ``end`` paints the last loop's cap in its own role."""
        tris = rings(loops)
        roles = np.full(len(tris), role, dtype=object)
        if end is not None:
            last = np.asarray(loops[-1])
            n = _unit(np.cross(last[1] - last[0], last[2] - last[0]))
            on = np.abs((tris - last[0]) @ n).max(axis=1) < 1e-6
            roles[on] = end
        corners = np.concatenate([np.asarray(q) for q in loops])
        self.solids.append(tris)
        self.add(tris, roles, corners if solid else None)

    def block(self, lo: Point, hi: Point, role: str, solid: bool = False) -> None:
        """An upright box between two corners of the arm's frame."""
        (s0, t0, w0), (s1, t1, w1) = np.minimum(lo, hi), np.maximum(lo, hi)
        self.body([place([(s0, t0, w), (s1, t0, w), (s1, t1, w), (s0, t1, w)]) for w in (w0, w1)], role, solid)

    def plate(self, corners: np.ndarray, rise: float, bevel: float, role: str, sunk: float = 3.0, solid: bool = False, end: str | None = None) -> None:
        """A beveled plate on a flat four-sided place (authored frame, its corners going round counter-clockwise seen from outside): its foot
        ``sunk`` into the place, its top ``rise`` over it and ``bevel`` smaller all round."""
        c = np.asarray(corners, dtype=float)
        n = _unit(np.cross(c[1] - c[0], c[2] - c[0]) + np.cross(c[2] - c[0], c[3] - c[0]))
        self.body([c - sunk * n, inset(c, bevel) + rise * n], role, solid, end)

    def bar(self, a: Point, b: Point, radius: float, role: str, sides: int = 6, end_radius: float | None = None, solid: bool = False) -> None:
        """A round bar from one point of the authored frame to another."""
        a, b = np.asarray(a, dtype=float), np.asarray(b, dtype=float)
        way = _unit(b - a)
        side = _unit(np.cross(way, (0.0, 1.0, 0.0) if abs(way[1]) < 0.9 else (1.0, 0.0, 0.0)))
        turn = 2.0 * np.pi * np.arange(sides) / sides
        circle = np.cos(turn)[:, None] * side + np.sin(turn)[:, None] * np.cross(way, side)
        self.body([a + radius * circle, b + (radius if end_radius is None else end_radius) * circle], role, solid)

    def turned_body(self, profile: Sequence[tuple[float, float, str]], sides: int, smooth: bool = True) -> None:
        """A closed body turned about the upright axis: (radius, height, role of the band that starts there) from its lower to its upper pole."""
        turn = 2.0 * np.pi * np.arange(sides) / sides
        round_ = np.stack([np.sin(turn), np.zeros(sides), -np.cos(turn)], axis=1)
        for (r0, w0, role), (r1, w1, _) in zip(profile, profile[1:], strict=False):
            slope = _unit(np.array([w1 - w0, r0 - r1]))
            normals = slope[0] * round_ + np.array([0.0, slope[1], 0.0])
            low, high = r0 * round_ + (0.0, w0, 0.0), r1 * round_ + (0.0, w1, 0.0)
            out = []
            for k in range(sides):
                m = (k + 1) % sides
                quad = [(low[k], normals[k]), (low[m], normals[m]), (high[m], normals[m]), (high[k], normals[k])]
                for tri in ((0, 1, 2), (0, 2, 3)):
                    out.append([np.concatenate(quad[i]) for i in tri])
            soup = np.array(out)
            size = np.cross(soup[:, 1, :3] - soup[:, 0, :3], soup[:, 2, :3] - soup[:, 0, :3])
            keep = np.linalg.norm(size, axis=1) > 1e-6
            soup, size = soup[keep], size[keep]
            wrong = (size * soup[..., 3:].mean(axis=1)).sum(axis=1) < 0.0
            soup[wrong] = soup[wrong][:, ::-1]
            self.add(soup if smooth else flat(soup[..., :3]), role)

    def turned(self, degrees: float) -> Heap:
        """The same solids turned about the upright axis."""
        r = turned(degrees)
        return Heap([np.concatenate([s[..., :3] @ r.T, s[..., 3:] @ r.T], axis=-1) for s in self.soup], list(self.roles), [h @ r.T for h in self.hulls], [h @ r.T for h in self.solids])

    def triangles(self) -> int:
        return sum(len(s) for s in self.soup)

    def shells(self) -> np.ndarray:
        """Every triangle, whole."""
        return np.concatenate(self.soup)[..., :3]

    def module(self, name: str, section: str, style: Style, points: Sequence[cp.Hardpoint] = (), skin: str = cp.SKIN_HULL, left_out: np.ndarray | None = None) -> cp.Module:
        """The solids as one module of a damage section, with its hulls as collision; without any, shots pass through it. ``left_out`` marks
        the triangles nobody sees."""
        soup, roles = np.concatenate(self.soup), np.concatenate(self.roles)
        shown = (roles != UNSEEN) & (True if left_out is None else ~left_out)
        soup, roles = soup[shown], roles[shown]
        mesh = mesh_of(soup, roles, style)
        shapes = tuple(col.hull(f"{name}_{k}", np.unique(np.round(h, 3), axis=0), strict=False) for k, h in enumerate(self.hulls))
        return cp.Module(Part(name, mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), ""), shapes, tuple(points), None, cp.LONE, 1.0, section, skin, bool(shapes))


def shut_in(tris: np.ndarray, solids: Sequence[np.ndarray], clear_m: float = 0.02) -> np.ndarray:
    """Which triangles lie wholly inside one of some convex bodies, given by their own triangles: no eye outside sees them, and nothing opens when
    they are left out."""
    low, high = tris.min(axis=1), tris.max(axis=1)
    out = np.zeros(len(tris), dtype=bool)
    for body in solids:
        corners = body.reshape(-1, 3)
        near = np.flatnonzero(((low > corners.min(axis=0)) & (high < corners.max(axis=0))).all(axis=1) & ~out)
        if not len(near):
            continue
        normals = np.unique(np.round(_unit(np.cross(body[:, 1] - body[:, 0], body[:, 2] - body[:, 0])), 9), axis=0)
        off = tris[near].reshape(-1, 3) @ normals.T - (corners @ normals.T).max(axis=0)
        out[near] = (off.max(axis=1) < -clear_m).reshape(-1, 3).all(axis=1)
    return out


def inset(corners: np.ndarray, by: float) -> np.ndarray:
    """A flat convex four-sided place drawn in by ``by`` from each side."""
    c = np.asarray(corners, dtype=float)
    n = _unit(np.cross(c[1] - c[0], c[2] - c[0]))
    out = []
    for k in range(len(c)):
        a, b = _unit(c[k] - c[k - 1]), _unit(c[(k + 1) % len(c)] - c[k])
        inward_a, inward_b = np.cross(n, a), np.cross(n, b)
        bend = 1.0 + float(inward_a @ inward_b)
        out.append(c[k] + by * (inward_a + inward_b) / max(bend, 0.2))
    return np.array(out)


def between(quad: np.ndarray, u: tuple[float, float], v: tuple[float, float]) -> np.ndarray:
    """The part of a four-sided place from ``u[0]`` to ``u[1]`` of its first side's length and ``v[0]`` to ``v[1]`` of its height."""
    a, b, c, d = np.asarray(quad, dtype=float)
    at = lambda x, y: (1 - y) * ((1 - x) * a + x * b) + y * ((1 - x) * d + x * c)  # noqa: E731
    return np.array([at(u[0], v[0]), at(u[1], v[0]), at(u[1], v[1]), at(u[0], v[1])])


@dataclass(frozen=True)
class Steps:
    """A mass whose top and underside go in steps along the arm: its cells' edges, their tops and undersides, and its half width."""

    edges: tuple[float, ...]
    tops: tuple[float, ...]
    lows: tuple[float, ...]
    half: float

    def at(self, s: float) -> tuple[float, float]:
        """The top and underside over one place."""
        k = int(np.clip(np.searchsorted(self.edges, s, side="right") - 1, 0, len(self.tops) - 1))
        return self.tops[k], self.lows[k]

    def lowest_top_of(self, s0: float, s1: float) -> float:
        """How deep its underside surely reaches between two places."""
        held = [self.lows[k] for k in range(len(self.lows)) if self.edges[k] < s1 and self.edges[k + 1] > s0]
        return max(held, default=0.0)

    def part(self, first: int, last: int | None) -> Steps:
        """Some of its cells as a mass of their own."""
        tops, lows = self.tops[first:last], self.lows[first:last]
        return Steps(self.edges[first:first + len(tops) + 1], tops, lows, self.half)

    def draw(self, heap: Heap, side: str, under: str, skin_m: float = 6.0) -> None:
        """One closed body: its two long sides, a top, which what it hangs from covers, and an underside for each cell, and the bare part of each step, so nothing is
        drawn between two cells. A cell's collision reaches ``skin_m`` past its long sides, to the middle of the plates on them, and up into what it hangs from."""
        out: list[np.ndarray] = []
        roles: list[str] = []

        def quad(corners: list[Point], way: Point, role: str) -> None:
            c = place(np.array(corners, dtype=float))
            n = np.cross(c[1] - c[0], c[2] - c[0])
            c = c if n @ place(np.asarray(way, dtype=float)) > 0.0 else c[::-1]
            out.extend([c[[0, 1, 2]], c[[0, 2, 3]]])
            roles.extend([role, role])

        n = len(self.tops)
        for k in range(n):
            s0, s1, top, low = self.edges[k], self.edges[k + 1], self.tops[k], self.lows[k]
            heap.hulls.append(place([(s, t, w) for s in (s0, s1) for t in (-self.half - skin_m, self.half + skin_m) for w in (low, top + LAP_M)]))
            heap.solids.append(rings([place([(s0, -self.half, w), (s1, -self.half, w), (s1, self.half, w), (s0, self.half, w)]) for w in (low, top)]))
            quad([(s0, -self.half, top), (s1, -self.half, top), (s1, self.half, top), (s0, self.half, top)], (0, 0, 1), UNSEEN)
            quad([(s0, -self.half, low), (s1, -self.half, low), (s1, self.half, low), (s0, self.half, low)], (0, 0, -1), under)
            chains = []
            for other, s in ((k - 1, s0), (k + 1, s1)):
                cuts = {low, top}
                if 0 <= other < n:
                    cuts |= {w for w in (self.tops[other], self.lows[other]) if low < w < top}
                chains.append([(s, w) for w in sorted(cuts)])
            for sign in (-1.0, 1.0):
                for tri in _zipped(*chains):
                    c = place(np.array([(s, sign * self.half, w) for s, w in tri]))
                    out.append(c if np.cross(c[1] - c[0], c[2] - c[0])[0] * sign > 0.0 else c[::-1])
                    roles.append(side)
        for k in range(n + 1):
            here = [(self.lows[j], self.tops[j]) if 0 <= j < n else (0.0, 0.0) for j in (k - 1, k)]
            cuts = sorted({w for pair in here for w in pair if pair[0] != pair[1]})
            for a, b in zip(cuts, cuts[1:], strict=False):
                filled = [lo <= a and b <= hi and lo != hi for lo, hi in here]
                if filled[0] != filled[1]:
                    s = self.edges[k]
                    quad([(s, -self.half, a), (s, self.half, a), (s, self.half, b), (s, -self.half, b)], (1.0 if filled[0] else -1.0, 0, 0), side)
        heap.add(np.array(out), np.array(roles, dtype=object))


def _zipped(left: list[tuple[float, float]], right: list[tuple[float, float]]) -> list[tuple]:
    """The strip between two upright chains of points as triangles."""
    out, i, j = [], 0, 0
    while i < len(left) - 1 or j < len(right) - 1:
        if j == len(right) - 1 or (i < len(left) - 1 and left[i + 1][1] <= right[j + 1][1]):
            out.append((left[i], right[j], left[i + 1]))
            i += 1
        else:
            out.append((left[i], right[j], right[j + 1]))
            j += 1
    return out


__all__ = ["UNSEEN", "Heap", "Steps", "between", "fan", "flat", "inset", "place", "rings", "shut_in", "signed_volume", "turned"]
