"""Compound collision from parts (M7-T03, D73): the convex shapes a physics body is built from, per piece of an asset.

Each part names its shape: a box, a capsule, or the convex hull of its own points. A piece's shapes are merged down to a
budget, written into the manifest's ``collision.pieces`` (the game builds one body per piece from it), and checked against
the render mesh: every render triangle near a shape, no shape far outside the render mesh. The same shapes give the hit
volumes the native core sweeps (boxes and capsules only), so bolts, rams and turrets see what the physics body is.

The budget is chosen for Jolt, not forced by it: Jolt refuses a hull above 256 points, and its cost per contact grows with
the points and with the shapes a body's compound tree holds.

One builder serves every compound hull (M8-T07): the station (M7) and the raiders' strike carrier (M10-T19). A concave part
(a ring, a rim) is cut into convex sectors (:func:`ring_sectors`) so its opening stays open, and a hull built from sampled
skin rather than triangles is checked with :func:`skin_coverage`.
"""

from __future__ import annotations

import functools
import itertools
import math
from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from typing import Any

import numpy as np

from .geometry import mirror_matrix

MAX_SHAPES_PER_PIECE = 128
MAX_HULL_POINTS = 32
ON_FACE_M = 1e-3  # a point this close outside a hull's face plane lies on it (corners rounded to the centimetre)
JSON_DIGITS = 5
BOX, CAPSULE, HULL = "box", "capsule", "hull"
KINDS = (BOX, CAPSULE, HULL)
FLAT = 1e-7  # of a point set's size: thinner than this is no volume
# Distances a hull's corner search compares are rounded to this many decimals (a nanometre) first: two mirrored points lie
# equally far out, and which one the last bit favors differs between machines' matrix products. Rounded, the tie goes to
# the lower index, which np.unique's sorted rows make the same everywhere.
DECIDE_DIGITS = 9


@dataclass(frozen=True)
class Budget:
    """The most shapes one piece's body may hold and the most points one of its hulls may have. ``max_excess_m``, when set:
    how far a joined hull may stand out of the shapes it was built from, so the merge never bridges two parts across open
    space (the Nova's gun masts and fins, M10-T67)."""

    max_shapes: int = MAX_SHAPES_PER_PIECE
    max_hull_points: int = MAX_HULL_POINTS
    max_excess_m: float | None = None

    def __post_init__(self) -> None:
        if self.max_shapes < 1 or self.max_hull_points < 4:
            raise ValueError("a budget needs at least 1 shape and 4 points a hull")


def _vec(v: Sequence[float]) -> np.ndarray:
    return np.asarray(v, dtype=float).reshape(3)


def _r(v: Any, digits: int = JSON_DIGITS) -> list[float]:
    return [round(float(x), digits) + 0.0 for x in np.asarray(v, dtype=float).reshape(-1)]


@dataclass(frozen=True)
class Faces:
    """A convex hull's faces: outward planes ``normals @ p <= offsets``, each face's corners in order, and the edges."""

    normals: np.ndarray
    offsets: np.ndarray
    polygons: tuple[np.ndarray, ...]
    edges: np.ndarray


def _cross(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """``np.cross`` of 3D vectors, to the same bits, without its costly handling of axes: most calls here are on a handful of points."""
    a0, a1, a2, b0, b1, b2 = a[..., 0], a[..., 1], a[..., 2], b[..., 0], b[..., 1], b[..., 2]
    return np.stack((a1 * b2 - a2 * b1, a2 * b0 - a0 * b2, a0 * b1 - a1 * b0), axis=-1)


@functools.lru_cache(maxsize=None)
def _triples(count: int) -> np.ndarray:
    """Every triple of ``count`` points, in order."""
    out = np.array(list(itertools.combinations(range(count), 3)), dtype=int).reshape(-1, 3)
    out.setflags(write=False)
    return out


def hull_faces(points: np.ndarray) -> Faces:
    """The faces of a small point set's convex hull (every triple is tried, so keep it to a budgeted hull's points)."""
    pts = np.asarray(points, dtype=float)
    size = float(np.linalg.norm(pts.max(axis=0) - pts.min(axis=0))) or 1.0
    tol = 1e-6 * size
    triples = _triples(len(pts))
    a, b, c = pts[triples[:, 0]], pts[triples[:, 1]], pts[triples[:, 2]]
    normals = _cross(b - a, c - a)
    lengths = np.linalg.norm(normals, axis=1)
    keep = lengths > FLAT * size * size
    normals, a = normals[keep] / lengths[keep, None], a[keep]
    offsets = np.einsum("ij,ij->i", normals, a)
    side = pts @ normals.T - offsets  # points x planes
    below, above = np.all(side <= tol, axis=0), np.all(side >= -tol, axis=0)
    flat = below & above
    if flat.any() or not (below | above).any():
        raise ValueError("a convex hull needs points that span a volume")
    normals = np.concatenate([normals[below], -normals[above]])
    offsets = np.concatenate([offsets[below], -offsets[above]])
    # One plane per face: the triples of a face with more than three corners all name the same plane.
    keys = np.round(np.column_stack([normals, offsets / size]), 6) + 0.0
    _, first = np.unique(keys, axis=0, return_index=True)
    first = np.sort(first)
    normals, offsets = normals[first], offsets[first]
    polygons, edges = [], set()
    for n, d in zip(normals, offsets):
        on = np.flatnonzero(np.abs(pts @ n - d) <= tol)
        mid = pts[on].mean(axis=0)
        u = _cross(n, np.array([1.0, 0.0, 0.0] if abs(n[0]) < 0.9 else [0.0, 1.0, 0.0]))
        u /= np.linalg.norm(u)
        w = _cross(n, u)
        rel = pts[on] - mid
        ring = on[np.argsort(np.arctan2(rel @ w, rel @ u), kind="stable")]
        polygons.append(ring)
        for i, j in zip(ring, np.roll(ring, -1)):
            edges.add((min(int(i), int(j)), max(int(i), int(j))))
    return Faces(normals, offsets, tuple(polygons), np.array(sorted(edges), dtype=int).reshape(-1, 2))


class TieCut(ValueError):
    """A hull's point budget falls inside a group of equally far points (``convex_points``)."""


def convex_points(points: np.ndarray, max_points: int = MAX_HULL_POINTS, strict: bool = True) -> tuple[np.ndarray, float]:
    """At most ``max_points`` corners of the points' convex hull, and how far the farthest point left out lies outside them.

    Starts from the extremes along the axes and adds the point farthest outside the hull so far, so the corners kept are
    the ones that matter most to the shape. The corners come sorted by (x, y, z): which of two equally far points is added
    first can turn on the last bit, which differs between machines, so the order the search found them in is not kept.

    ``strict``: raise ``TieCut`` when ``max_points`` falls inside a group of equally far points; which of them a hull keeps is
    then arbitrary, so an authored part has to give its hull few enough points to keep every corner. Hulls that approximate a
    mesh or join shapes drop corners by design and are not strict.
    """
    pts = np.unique(np.asarray(points, dtype=float).reshape(-1, 3), axis=0)
    if len(pts) < 4:
        raise ValueError("a convex hull needs at least 4 points")
    size = float(np.linalg.norm(pts.max(axis=0) - pts.min(axis=0)))
    chosen: list[int] = []
    added_at: dict[int, float] = {}
    last = -1.0  # how far outside the last corner the search added was
    for axis in range(3):
        for index in (int(np.argmin(pts[:, axis])), int(np.argmax(pts[:, axis]))):
            if all(np.linalg.norm(pts[index] - pts[other]) > FLAT * size for other in chosen):
                chosen.append(index)
    while True:
        try:
            faces = hull_faces(pts[chosen])
        except ValueError:
            # The corners so far are flat: the point farthest from their plane gives them a volume.
            base = pts[chosen] - pts[chosen].mean(axis=0)
            normal = np.linalg.svd(base)[2][-1]
            away = np.round(np.abs((pts - pts[chosen].mean(axis=0)) @ normal), DECIDE_DIGITS)
            index = int(np.argmax(away))
            if away[index] <= FLAT * size or index in chosen:
                raise ValueError("a convex hull needs points that span a volume") from None
            chosen.append(index)
            continue
        outside = np.round((pts @ faces.normals.T - faces.offsets).max(axis=1), DECIDE_DIGITS)
        outside[chosen] = 0.0  # a corner already kept is on the hull, whatever rounding says: never kept twice
        index = int(np.argmax(outside))
        residual = max(float(outside[index]), 0.0)
        if residual <= 1e-9 * size or len(chosen) >= max_points:
            if strict and residual > 1e-9 * size and residual == last:
                kept = sum(1 for i in chosen if added_at.get(i) == last)
                raise TieCut(f"{max_points} corners cut through {kept + int(np.sum(outside == last))} points {last} m out "
                             f"({kept} kept): give the hull its own points, at most {max_points}")
            return pts[sorted(chosen)], residual  # np.unique sorted the rows, so sorted indices are (x, y, z) order
        chosen.append(index)
        added_at[index] = last = residual


@dataclass(frozen=True)
class Shape:
    """One convex collision shape in its piece's frame. A box has ``size`` (full extents on its basis' axes), a capsule
    ``radius`` and ``height`` (total, along its basis' z), a hull its corner ``points``."""

    name: str
    kind: str
    center: np.ndarray
    basis: np.ndarray
    size: np.ndarray | None = None
    radius: float = 0.0
    height: float = 0.0
    points: np.ndarray | None = None
    faces: Faces | None = None

    @property
    def half_segment(self) -> float:
        return max(0.5 * self.height - self.radius, 0.0)

    def corners(self) -> np.ndarray:
        """Points whose convex hull is the shape (a capsule's: rings on its surface, a little inside it)."""
        if self.kind == HULL:
            return self.points
        if self.kind == BOX:
            signs = np.array(list(itertools.product((-0.5, 0.5), repeat=3)))
            return self.center + (signs * self.size) @ self.basis.T
        local = []
        angles = np.arange(8) * (np.pi / 4.0)
        for sign in (-1.0, 1.0):
            local.append([0.0, 0.0, sign * (self.half_segment + self.radius)])
            for lift in (0.0, np.pi / 4.0):
                ring_r, z = self.radius * np.cos(lift), sign * (self.half_segment + self.radius * np.sin(lift))
                local += [[ring_r * np.cos(t), ring_r * np.sin(t), z] for t in angles]
        return self.center + np.array(local) @ self.basis.T

    def probes(self) -> np.ndarray:
        """Points on the shape's surface, where it reaches farthest: the corners plus each face's and edge's middle."""
        if self.kind == BOX:
            grid = np.array([g for g in itertools.product((-0.5, 0.0, 0.5), repeat=3) if any(g)])
            return self.center + (grid * self.size) @ self.basis.T
        if self.kind == CAPSULE:
            return self.corners()
        mids = [self.points[ring].mean(axis=0) for ring in self.faces.polygons]
        return np.concatenate([self.points, np.array(mids)])

    def bounds(self) -> tuple[np.ndarray, np.ndarray]:
        if self.kind == CAPSULE:
            ends = self.center + np.outer((-self.half_segment, self.half_segment), self.basis[:, 2])
            return ends.min(axis=0) - self.radius, ends.max(axis=0) + self.radius
        corners = self.corners()
        return corners.min(axis=0), corners.max(axis=0)

    def distance(self, points: np.ndarray) -> np.ndarray:
        """How far each point is outside the shape (0 inside or on it)."""
        p = np.asarray(points, dtype=float).reshape(-1, 3)
        if self.kind == BOX:
            q = np.abs((p - self.center) @ self.basis) - 0.5 * self.size
            return np.linalg.norm(np.maximum(q, 0.0), axis=1)
        if self.kind == CAPSULE:
            local = (p - self.center) @ self.basis
            local[:, 2] -= np.clip(local[:, 2], -self.half_segment, self.half_segment)
            return np.maximum(np.linalg.norm(local, axis=1) - self.radius, 0.0)
        out = np.zeros(len(p))
        outside = (p @ self.faces.normals.T - self.faces.offsets).max(axis=1) > ON_FACE_M  # a point on a face is on the shape
        if outside.any():
            out[outside] = self._hull_distance(p[outside])
        return out

    def _hull_distance(self, p: np.ndarray) -> np.ndarray:
        """Outside points' distance to the hull: to the face straight below them, or else to the nearest edge."""
        a, b = self.points[self.faces.edges[:, 0]], self.points[self.faces.edges[:, 1]]
        ab = b - a
        along = np.einsum("pej,ej->pe", p[:, None, :] - a[None], ab)
        t = np.clip(along / np.maximum(np.einsum("ej,ej->e", ab, ab), 1e-300), 0.0, 1.0)
        best = np.linalg.norm(p[:, None, :] - (a[None] + t[:, :, None] * ab[None]), axis=2).min(axis=1)
        for n, d, ring in zip(self.faces.normals, self.faces.offsets, self.faces.polygons):
            corners = self.points[ring]
            sides = _cross(np.roll(corners, -1, axis=0) - corners, n)  # in the face's plane, pointing out of it
            over = np.all(np.einsum("pej,ej->pe", p[:, None, :] - corners[None], sides) <= 0.0, axis=1)
            best[over] = np.minimum(best[over], np.abs(p[over] @ n - d))
        return best

    def transformed(self, rotation: np.ndarray, translation: Sequence[float] = (0.0, 0.0, 0.0)) -> Shape:
        """The shape turned (or mirrored) by ``rotation`` and then moved by ``translation``."""
        r, t = np.asarray(rotation, dtype=float).reshape(3, 3), _vec(translation)
        if self.kind == HULL:
            pts = self.points @ r.T + t
            return Shape(self.name, HULL, pts.mean(axis=0), np.eye(3), points=pts, faces=hull_faces(pts))
        basis = r @ self.basis
        if np.linalg.det(basis) < 0.0:
            basis = basis @ np.diag([-1.0, 1.0, 1.0])  # a mirrored box or capsule is the same shape with one local axis turned
        return Shape(self.name, self.kind, r @ self.center + t, basis, self.size, self.radius, self.height)

    def translated(self, offset: Sequence[float]) -> Shape:
        return self.transformed(np.eye(3), offset)

    def mirrored(self, axis: str = "x") -> Shape:
        """The shape's twin across the plane square to ``axis`` (a starboard part's port twin)."""
        return self.transformed(mirror_matrix(axis))

    def renamed(self, name: str) -> Shape:
        return Shape(name, self.kind, self.center, self.basis, self.size, self.radius, self.height, self.points, self.faces)

    def volume(self) -> float:
        if self.kind == BOX:
            return float(np.prod(self.size))
        if self.kind == CAPSULE:
            return math.pi * self.radius**2 * (self.height - 2.0 * self.radius) + 4.0 / 3.0 * math.pi * self.radius**3
        inside = self.points.mean(axis=0)
        total = 0.0
        for ring in self.faces.polygons:
            v = self.points[ring] - inside
            for k in range(1, len(ring) - 1):
                total += abs(float(np.dot(v[0], np.cross(v[k], v[k + 1])))) / 6.0
        return total

    def surface_points(self, spacing: float) -> np.ndarray:
        """Points over the shape's surface about ``spacing`` apart, its corners and edges among them."""
        if self.kind == CAPSULE:
            return self._capsule_surface(spacing)
        if self.kind == BOX:
            c = self.corners()
            quads = [(0, 1, 3, 2), (4, 5, 7, 6), (0, 1, 5, 4), (2, 3, 7, 6), (0, 2, 6, 4), (1, 3, 7, 5)]
            return np.concatenate([_polygon_points(c[list(q)], spacing) for q in quads])
        return np.concatenate([_polygon_points(self.points[ring], spacing) for ring in self.faces.polygons])

    def _capsule_surface(self, spacing: float) -> np.ndarray:
        half = self.half_segment
        around = max(8, math.ceil(2.0 * math.pi * self.radius / spacing))
        turn = np.arange(around) * (2.0 * math.pi / around)
        rows = [(z, 1.0) for z in np.linspace(-half, half, max(2, math.ceil(2.0 * half / spacing) + 1))]
        for lat in np.linspace(0.0, 0.5 * math.pi, max(2, math.ceil(0.5 * math.pi * self.radius / spacing) + 1))[1:]:
            rows += [(half + self.radius * math.sin(lat), math.cos(lat)), (-half - self.radius * math.sin(lat), math.cos(lat))]
        local = np.array([[self.radius * k * math.cos(t), self.radius * k * math.sin(t), z] for z, k in rows for t in turn])
        return self.center + local @ self.basis.T

    def to_json(self, digits: int = JSON_DIGITS) -> dict[str, Any]:
        """The shape as a manifest entry; a box and a capsule read as a ``hardpoints.json`` collision entry does."""
        if self.kind == HULL:
            # Sorted after rounding: the corners' order then cannot turn on a last bit that differs between machines.
            return {"name": self.name, "type": HULL, "points": sorted(_r(p, digits) for p in self.points)}
        out: dict[str, Any] = {"name": self.name, "type": self.kind, "position": _r(self.center, digits)}
        if self.kind == BOX:
            out["size"] = _r(self.size, digits)
        else:
            out["radius"], out["height"], out["axis"] = round(self.radius, digits), round(self.height, digits), "z"
        out["basis"] = {axis: _r(self.basis[:, k], digits) for k, axis in enumerate("xyz")}
        return out

    def hit_volume(self) -> Shape:
        """The box or capsule the native hit sweep uses for this shape: itself, or the tightest box found around a hull."""
        if self.kind != HULL:
            return self
        best: Shape | None = None
        for basis in (np.eye(3), _principal_axes(self.points)):
            local = self.points @ basis
            lo, hi = local.min(axis=0), local.max(axis=0)
            fitted = box(self.name, basis @ (0.5 * (lo + hi)), hi - lo, basis)
            if best is None or float(np.prod(fitted.size)) < float(np.prod(best.size)) * (1.0 - 1e-9):
                best = fitted
        return best


def _principal_axes(points: np.ndarray) -> np.ndarray:
    """The points' principal axes as a rotation, each axis signed the same way on every run."""
    axes = np.linalg.svd(points - points.mean(axis=0))[2].T.copy()
    for k in range(3):
        if axes[np.argmax(np.abs(axes[:, k])), k] < 0.0:
            axes[:, k] = -axes[:, k]
    if np.linalg.det(axes) < 0.0:
        axes[:, 2] = -axes[:, 2]
    return axes


def _rotation(basis: Sequence[Sequence[float]] | None) -> np.ndarray:
    out = np.eye(3) if basis is None else np.asarray(basis, dtype=float).reshape(3, 3)
    if not np.allclose(out.T @ out, np.eye(3), atol=1e-6) or np.linalg.det(out) < 0.0:
        raise ValueError("a collision shape's basis must be a rotation")
    return out


def box(name: str, center: Sequence[float], size: Sequence[float], basis: Sequence[Sequence[float]] | None = None) -> Shape:
    """A box of full extents ``size`` along the columns of ``basis``."""
    size_v = _vec(size)
    if np.any(size_v <= 0.0):
        raise ValueError(f"box {name!r} needs a positive size")
    return Shape(name, BOX, _vec(center), _rotation(basis), size=size_v)


def capsule(name: str, center: Sequence[float], radius: float, height: float,
            basis: Sequence[Sequence[float]] | None = None) -> Shape:
    """A capsule along the basis' z: ``height`` is its total length, caps included (at least a sphere's)."""
    if radius <= 0.0:
        raise ValueError(f"capsule {name!r} needs a positive radius")
    return Shape(name, CAPSULE, _vec(center), _rotation(basis), radius=float(radius), height=max(float(height), 2.0 * radius))


def box_around(name: str, points: np.ndarray, basis: Sequence[Sequence[float]] | None = None) -> Shape:
    """The tightest box round ``points`` with its sides along ``basis`` (the frame's axes by default; a mirrored frame is
    taken with one axis turned, the same box)."""
    b = np.eye(3) if basis is None else np.asarray(basis, dtype=float).reshape(3, 3)
    b = _rotation(b @ np.diag([-1.0, 1.0, 1.0]) if np.linalg.det(b) < 0.0 else b)
    local = np.asarray(points, dtype=float).reshape(-1, 3) @ b
    lo, hi = local.min(axis=0), local.max(axis=0)
    return box(name, b @ (0.5 * (lo + hi)), np.maximum(hi - lo, 1e-6), b)


def capsule_between(name: str, a: Sequence[float], b: Sequence[float], radius: float) -> Shape:
    """A round bar between two points, its half-sphere ends centred on them."""
    a_v, b_v = _vec(a), _vec(b)
    length = float(np.linalg.norm(b_v - a_v))
    if length == 0.0:
        raise ValueError(f"capsule {name!r} needs two different end points")
    z = (b_v - a_v) / length
    x = np.cross([0.0, 1.0, 0.0] if abs(z[1]) < 0.9 else [1.0, 0.0, 0.0], z)
    x /= np.linalg.norm(x)
    return capsule(name, 0.5 * (a_v + b_v), radius, length + 2.0 * float(radius), np.stack([x, np.cross(z, x), z], axis=1))


def hull(name: str, points: np.ndarray, max_points: int = MAX_HULL_POINTS, strict: bool = True) -> Shape:
    """The convex hull of ``points``, kept to ``max_points`` corners (``strict``: see ``convex_points``)."""
    corners, _ = convex_points(points, max_points, strict)
    return Shape(name, HULL, corners.mean(axis=0), np.eye(3), points=corners, faces=hull_faces(corners))


def from_primitive(primitive: Any, name: str, offset: Sequence[float] = (0.0, 0.0, 0.0)) -> Shape:
    """A part's box or capsule primitive (``parts.Collision``) as a shape, moved by ``-offset`` into the piece's frame."""
    center = _vec(primitive.center) - _vec(offset)
    if primitive.kind == BOX:
        return box(name, center, primitive.size, primitive.basis)
    return capsule(name, center, primitive.radius, primitive.height, primitive.basis)


def shape_for_part(part: Any, offset: Sequence[float] = (0.0, 0.0, 0.0), fit_m: float = 0.5) -> Shape:
    """The shape a part (``parts.Part``) gets when it does not pick one: its own capsule if that holds every point of its
    mesh within ``fit_m`` (a round tank is a capsule, not a faceted hull), else the convex hull of its points."""
    points = np.asarray(part.mesh.vertices, dtype=float) - _vec(offset)
    for primitive in part.collision:
        if primitive.kind == CAPSULE:
            fitted = from_primitive(primitive, part.name, offset)
            if float(fitted.distance(points).max()) <= fit_m:
                return fitted
    return hull(part.name, points, strict=False)  # a mesh's vertices: the hull approximates it, so not strict


def _axis_frame(axis: Sequence[float]) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    z = _vec(axis) / np.linalg.norm(axis)
    x = np.cross([0.0, 1.0, 0.0] if abs(z[1]) < 0.9 else [1.0, 0.0, 0.0], z)
    x /= np.linalg.norm(x)
    return x, np.cross(z, x), z


def ring_sectors(name: str, centre: Sequence[float], axis: Sequence[float], r_inner: float, r_outer: float, z0: float, z1: float,
                 count: int, phase: float = 0.0) -> list[Shape]:
    """A ring (or any hollow round part) as ``count`` convex sectors, so its hole stays open. ``axis`` runs through ``centre``
    and the ring spans ``z0`` to ``z1`` along it. Each sector's outer flats touch the outer radius and its inner face is the
    inner radius' chord, so the whole ring lies inside the sectors."""
    if count < 3 or not 0.0 <= r_inner < r_outer or z1 <= z0:
        raise ValueError("a ring needs three sectors or more, an outer radius past the inner one and a length")
    x, y, z = _axis_frame(axis)
    step = 2.0 * math.pi / count
    reach = r_outer / math.cos(0.25 * step)  # three outer corners a sector: the flats between them touch the outer radius
    c = _vec(centre)
    shapes = []
    for k in range(count):
        a0 = phase + k * step
        rim = [(r_inner, a0), (r_inner, a0 + step), (reach, a0), (reach, a0 + 0.5 * step), (reach, a0 + step)]
        pts = [c + r * (math.cos(a) * x + math.sin(a) * y) + h * z for h in (z0, z1) for r, a in rim]
        shapes.append(hull(f"{name}_{k:02d}", np.array(pts)))
    return shapes


def prism_points(centre: Sequence[float], axis: Sequence[float], rings: Sequence[tuple[float, float]], sides: int = 12,
                 phase: float = 0.0) -> np.ndarray:
    """Corner points for a round part's hull: at each ``(z, radius)`` along ``axis`` a ``sides``-gon whose flats touch the radius."""
    x, y, z = _axis_frame(axis)
    turn = phase + np.arange(sides) * (2.0 * math.pi / sides)
    grow = 1.0 / math.cos(math.pi / sides)
    c = _vec(centre)
    return np.array([c + h * z + r * grow * (math.cos(t) * x + math.sin(t) * y) for h, r in rings for t in turn])


def merge_to_budget(shapes: Sequence[Shape], budget: Budget = Budget()) -> list[Shape]:
    """The shapes, joined pairwise into hulls until they fit the budget. The pair joined is the one whose common bounding
    box adds the least empty space, so neighbours go first and the body grows as little as it can."""
    out = list(shapes)
    rejected: set[tuple[int, int]] = set()
    while len(out) > budget.max_shapes:
        lo = np.array([s.bounds()[0] for s in out])
        hi = np.array([s.bounds()[1] for s in out])
        own = np.prod(hi - lo, axis=1)
        joint = np.prod(np.maximum(hi[:, None], hi[None]) - np.minimum(lo[:, None], lo[None]), axis=2)
        added = joint - own[:, None] - own[None]
        added[np.tril_indices(len(out))] = np.inf
        for flat in np.argsort(added, axis=None):
            i, j = (int(k) for k in np.unravel_index(int(flat), added.shape))
            if not np.isfinite(added[i, j]):
                raise ValueError(f"no two of {len(out)} shapes join within {budget.max_excess_m} m; the budget is {budget.max_shapes}")
            if (id(out[i]), id(out[j])) in rejected:
                continue
            # A joined hull drops corners by design (a capsule's rings alone tie): not strict.
            joined = hull(out[i].name, np.concatenate([out[i].corners(), out[j].corners()]), budget.max_hull_points, strict=False)
            if budget.max_excess_m is None or _stays_within(joined, shapes, budget.max_excess_m):
                break
            rejected.add((id(out[i]), id(out[j])))
        out[i] = joined
        del out[j]
    return out


def _stays_within(joined: Shape, shapes: Sequence[Shape], reach: float) -> bool:
    """Whether every point of the joined hull's surface is within ``reach`` of the shapes it stands in for."""
    lo, hi = joined.bounds()
    near = [s for s in shapes if np.all(s.bounds()[0] <= hi + reach) and np.all(s.bounds()[1] >= lo - reach)]
    return bool(gaps(near, joined.surface_points(reach)).max() <= reach)


def check_budget(name: str, shapes: Sequence[Shape], budget: Budget = Budget()) -> None:
    """Raise unless the piece's shapes fit the budget."""
    if len(shapes) > budget.max_shapes:
        raise ValueError(f"piece {name!r} has {len(shapes)} collision shapes, the budget is {budget.max_shapes}")
    for shape in shapes:
        if shape.kind == HULL and len(shape.points) > budget.max_hull_points:
            raise ValueError(f"hull {shape.name!r} of piece {name!r} has {len(shape.points)} points, the budget is {budget.max_hull_points}")


def piece_entry(name: str, shapes: Sequence[Shape], budget: Budget = Budget()) -> dict[str, Any]:
    """One piece of the manifest's ``collision.pieces``: its shapes inside the budget, the hit volumes fitted to them, and
    the box and sphere that bound them."""
    if not shapes:
        raise ValueError(f"piece {name!r} has no collision shapes")
    merged = merge_to_budget(shapes, budget)
    check_budget(name, merged, budget)
    lo = np.min([s.bounds()[0] for s in merged], axis=0)
    hi = np.max([s.bounds()[1] for s in merged], axis=0)
    mid = 0.5 * (lo + hi)
    reach = max(float(np.linalg.norm(s.probes() - mid, axis=1).max()) for s in merged)
    return {
        "name": name,
        "aabb_min": _r(lo),
        "aabb_max": _r(hi),
        "bound": {"center": _r(mid), "radius": round(reach, JSON_DIGITS)},
        "shapes": [s.to_json() for s in merged],
        "hit_volumes": [s.hit_volume().to_json() for s in merged],
    }


def section(pieces: Mapping[str, Sequence[Shape]], budget: Budget = Budget()) -> dict[str, Any]:
    """The manifest's ``collision`` section: the budget and one entry per piece of the asset, in the order given."""
    return {
        "max_shapes": budget.max_shapes,
        "max_hull_points": budget.max_hull_points,
        "pieces": [piece_entry(name, shapes, budget) for name, shapes in pieces.items()],
    }


def shapes_from_entry(entry: Mapping[str, Any], key: str = "shapes") -> list[Shape]:
    """A piece entry's shapes (or its ``hit_volumes``) read back from the manifest."""
    out = []
    for item in entry[key]:
        if item["type"] == HULL:
            out.append(hull(item["name"], np.array(item["points"]), max(len(item["points"]), 4)))
            continue
        basis = np.column_stack([item["basis"][axis] for axis in "xyz"])
        # Rounded to the manifest's digits, the axes are a hair off a rotation: square them up again.
        u, _, vt = np.linalg.svd(basis)
        basis = u @ vt
        if item["type"] == BOX:
            out.append(box(item["name"], item["position"], item["size"], basis))
        else:
            out.append(capsule(item["name"], item["position"], item["radius"], item["height"], basis))
    return out


def shapes_of(section_entry: Mapping[str, Any]) -> list[Shape]:
    """Every shape of a manifest's ``collision`` section, piece by piece."""
    return [s for piece in section_entry["pieces"] for s in shapes_from_entry(piece)]


def _polygon_points(corners: np.ndarray, spacing: float) -> np.ndarray:
    """Points over a flat convex polygon about ``spacing`` apart: its corners, along its edges and a grid inside."""
    c = np.asarray(corners, dtype=float)
    out = [c]
    for a, b in zip(c, np.roll(c, -1, axis=0), strict=True):
        n = max(1, math.ceil(float(np.linalg.norm(b - a)) / spacing))
        out.append(a + (np.arange(1, n) / n)[:, None] * (b - a))
    normal = np.zeros(3)
    for a, b in zip(c, np.roll(c, -1, axis=0), strict=True):
        normal += np.cross(a - c[0], b - c[0])
    if np.linalg.norm(normal) == 0.0:
        return np.concatenate(out)
    normal /= np.linalg.norm(normal)
    u = (c[1] - c[0]) / np.linalg.norm(c[1] - c[0])
    v = np.cross(normal, u)
    flat = np.stack([(c - c[0]) @ u, (c - c[0]) @ v], axis=1)
    lo, hi = flat.min(axis=0), flat.max(axis=0)
    gu, gv = np.meshgrid(np.arange(lo[0] + 0.5 * spacing, hi[0], spacing), np.arange(lo[1] + 0.5 * spacing, hi[1], spacing), indexing="ij")
    grid = np.stack([gu.ravel(), gv.ravel()], axis=1)
    edge = np.roll(flat, -1, axis=0) - flat
    side = edge[:, 0][None, :] * (grid[:, 1][:, None] - flat[:, 1][None, :]) - edge[:, 1][None, :] * (grid[:, 0][:, None] - flat[:, 0][None, :])
    inside = np.all(side >= 0.0, axis=1) | np.all(side <= 0.0, axis=1)
    out.append(c[0] + grid[inside, 0:1] * u + grid[inside, 1:2] * v)
    return np.concatenate(out)


# --- coverage ---------------------------------------------------------------------------------------------------------------
@dataclass(frozen=True)
class Coverage:
    """How well shapes fit a render mesh: ``max_gap_m`` is the render point farthest outside every shape, ``max_excess_m``
    the shape point farthest from the render surface; each with where it is."""

    step_m: float
    max_gap_m: float
    gap_at: tuple[float, float, float]
    max_excess_m: float
    excess_shape: str

    def check(self, gap_tolerance_m: float, excess_tolerance_m: float) -> None:
        """Raise unless the render mesh is covered within the gap tolerance and no shape strays past the excess one."""
        if self.max_gap_m > gap_tolerance_m:
            raise ValueError(f"render surface at {self.gap_at} is {self.max_gap_m:.3f} m from any collision shape (tolerance {gap_tolerance_m} m)")
        if self.max_excess_m > excess_tolerance_m:
            raise ValueError(f"collision shape {self.excess_shape!r} reaches {self.max_excess_m:.3f} m off the render surface (tolerance {excess_tolerance_m} m)")


def surface_probes(triangles: np.ndarray, step: float) -> np.ndarray:
    """Points on every triangle (``(n, 3, 3)``), no farther apart than about ``step``: its corners and a lattice across it."""
    tris = np.asarray(triangles, dtype=float).reshape(-1, 3, 3)
    a, b, c = tris[:, 0], tris[:, 1], tris[:, 2]
    longest = np.max([np.linalg.norm(b - a, axis=1), np.linalg.norm(c - b, axis=1), np.linalg.norm(a - c, axis=1)], axis=0)
    cuts = np.maximum(np.ceil(longest / step).astype(int), 1)
    out = [np.unique(tris.reshape(-1, 3), axis=0)]
    for n in np.unique(cuts):
        if n == 1:
            continue
        which = cuts == n
        lattice = np.array([(i, j) for i in range(n + 1) for j in range(n + 1 - i) if (i, j) not in ((0, 0), (n, 0), (0, n))]) / n
        u, v = lattice[:, 0][None, :, None], lattice[:, 1][None, :, None]
        out.append((a[which][:, None] * (1.0 - u - v) + b[which][:, None] * u + c[which][:, None] * v).reshape(-1, 3))
    return np.concatenate(out)


def _gaps(points: np.ndarray, shapes: Sequence[Shape], reach: float) -> np.ndarray:
    """Each point's distance to the nearest shape. Shapes are asked only about points near their box; a point near none
    is then measured against them all."""
    gap = np.full(len(points), np.inf)
    for shape in shapes:
        lo, hi = shape.bounds()
        near = np.flatnonzero(np.all((points >= lo - reach) & (points <= hi + reach), axis=1))
        if len(near):
            gap[near] = np.minimum(gap[near], shape.distance(points[near]))
    far = np.flatnonzero(gap > reach)
    for shape in shapes if len(far) else ():
        gap[far] = np.minimum(gap[far], shape.distance(points[far]))
    return gap


def _nearest(points: np.ndarray, cloud: np.ndarray, reach: float) -> np.ndarray:
    """Each point's distance to the nearest point of ``cloud``. The cloud is binned into cells of ``reach`` so a point near
    it looks only at its neighbour cells; a point farther than ``reach`` is measured against the whole cloud."""
    cells = np.floor(cloud / reach).astype(np.int64)
    low = cells.min(axis=0) - 1
    span = cells.max(axis=0) - low + 2

    def key(c: np.ndarray) -> np.ndarray:
        c = c - low
        return (c[..., 0] * span[1] + c[..., 1]) * span[2] + c[..., 2]

    order = np.argsort(key(cells), kind="stable")
    sorted_keys = key(cells)[order]
    around = np.array(list(itertools.product((-1, 0, 1), repeat=3)))
    out = np.full(len(points), np.inf)
    own = np.clip(np.floor(points / reach).astype(np.int64), low, low + span - 1)
    for cell in np.unique(own, axis=0):
        mine = np.flatnonzero(np.all(own == cell, axis=1))
        keys = key(cell + around)
        spans = zip(np.searchsorted(sorted_keys, keys, "left"), np.searchsorted(sorted_keys, keys, "right"))
        found = np.concatenate([order[i:j] for i, j in spans])
        if len(found):
            out[mine] = np.linalg.norm(points[mine][:, None] - cloud[found][None], axis=2).min(axis=1)
    for index in np.flatnonzero(out > reach):
        out[index] = np.linalg.norm(cloud - points[index], axis=1).min()
    return out


def coverage(triangles: np.ndarray, shapes: Sequence[Shape], step: float) -> Coverage:
    """Measure the shapes against the render triangles (``(n, 3, 3)``, the shapes' frame), probed every ``step``: the widest
    gap and the farthest excess. The excess is measured to the probes, so it can read up to ``step`` long."""
    probes = surface_probes(triangles, step)
    gap = _gaps(probes, shapes, 2.0 * step)
    worst = int(np.argmax(gap))
    own = [shape.probes() for shape in shapes]
    off = _nearest(np.concatenate(own), probes, 2.0 * step)
    farthest = int(np.argmax(off))
    owner = int(np.searchsorted(np.cumsum([len(o) for o in own]), farthest, "right"))
    gap_at = tuple(round(float(x), 3) for x in probes[worst])
    return Coverage(step, float(gap[worst]), gap_at, float(off[farthest]), shapes[owner].name)


# --- coverage of sampled skin (the carrier, M10-T19) ---------------------------------------------------------------------
@dataclass(frozen=True)
class SkinCoverage:
    """How shapes sit on a hull known by its sampled skin. ``covered``: the share of skin points within ``tolerance_m`` of a
    shape, ``worst_gap_m`` the farthest one's distance. ``within_reach``: the share of the shapes' joint outer surface within
    ``reach_m`` of the skin, ``worst_excess_m`` the farthest."""

    tolerance_m: float
    covered: float
    worst_gap_m: float
    reach_m: float
    within_reach: float
    worst_excess_m: float

    @property
    def ok(self) -> bool:
        return self.covered >= 1.0 and self.within_reach >= 1.0

    def to_json(self) -> dict[str, float]:
        return {"tolerance_m": round(self.tolerance_m, 4), "covered": round(self.covered, 6), "worst_gap_m": round(self.worst_gap_m, 4),
                "reach_m": round(self.reach_m, 4), "within_reach": round(self.within_reach, 6),
                "worst_excess_m": round(self.worst_excess_m, 4)}  # fmt: skip


def gaps(shapes: Sequence[Shape], points: np.ndarray) -> np.ndarray:
    """Each point's distance to the nearest shape (0 inside one)."""
    p = np.asarray(points, dtype=float).reshape(-1, 3)
    best = np.full(len(p), np.inf)
    for s in shapes:
        lo, hi = s.bounds()
        # Only points near the shape can improve on what they have.
        margin = np.where(np.isfinite(best), best, np.inf)
        near = np.all((p >= lo - margin[:, None]) & (p <= hi + margin[:, None]), axis=1)
        if near.any():
            best[near] = np.minimum(best[near], s.distance(p[near]))
    return best


def _grid_pass(q: np.ndarray, p: np.ndarray, cell: float) -> np.ndarray:
    """Each query's distance to the nearest point in its own grid cell or the 26 round it (infinite when they are empty)."""
    origin = np.minimum(q.min(axis=0), p.min(axis=0)) - cell
    dims = np.floor((np.maximum(q.max(axis=0), p.max(axis=0)) - origin) / cell).astype(np.int64) + 3

    def key(ijk: np.ndarray) -> np.ndarray:
        return (ijk[:, 0] * dims[1] + ijk[:, 1]) * dims[2] + ijk[:, 2]

    p_cell = np.floor((p - origin) / cell).astype(np.int64)
    order = np.argsort(key(p_cell), kind="stable")
    sorted_keys, sorted_points = key(p_cell)[order], p[order]
    q_cell = np.floor((q - origin) / cell).astype(np.int64)
    best = np.full(len(q), np.inf)
    for shift in itertools.product((-1, 0, 1), repeat=3):
        keys = key(q_cell + np.array(shift))
        start, stop = np.searchsorted(sorted_keys, keys, "left"), np.searchsorted(sorted_keys, keys, "right")
        for depth in range(int((stop - start).max(initial=0))):
            has = np.flatnonzero(start + depth < stop)
            d = np.linalg.norm(q[has] - sorted_points[start[has] + depth], axis=1)
            best[has] = np.minimum(best[has], d)
    return best


def _thinned(points: np.ndarray, voxel: float) -> np.ndarray:
    """One point per voxel: enough to measure a distance to within about two voxels."""
    _, first = np.unique(np.floor(points / voxel).astype(np.int64), axis=0, return_index=True)
    return points[np.sort(first)]


def nearest_distance(queries: np.ndarray, points: np.ndarray, cell: float) -> np.ndarray:
    """Each query's distance to the nearest of ``points``: exact within a cell's size, and for a farther query never short and
    at most half as much again (coarser grids over thinned points)."""
    q = np.asarray(queries, dtype=float).reshape(-1, 3)
    p = np.asarray(points, dtype=float).reshape(-1, 3)
    best = np.full(len(q), np.inf)
    todo = np.arange(len(q))
    reach = float(np.linalg.norm(np.maximum(q.max(axis=0), p.max(axis=0)) - np.minimum(q.min(axis=0), p.min(axis=0))))
    size, thinned = float(cell), p
    while len(todo):
        best[todo] = _grid_pass(q[todo], thinned, size)
        todo = todo[best[todo] > size]  # a nearer point can hide outside the 27 cells only beyond one cell's size
        if size > reach:
            break
        size *= 2.0
        thinned = _thinned(p, size / 8.0)
    return best


def outer_surface(shapes: Sequence[Shape], spacing_m: float, touch_m: float = 1e-3) -> np.ndarray:
    """Points on the shapes' joint outer surface: each shape's surface points that no other shape holds or touches (the faces
    two sectors of a ring share are inside the ring, not on it)."""
    boxes = [s.bounds() for s in shapes]
    out = []
    for k, shape in enumerate(shapes):
        own = shape.surface_points(spacing_m)
        lo, hi = own.min(axis=0) - 2.0 * touch_m, own.max(axis=0) + 2.0 * touch_m
        for j, other in enumerate(shapes):
            # Only a point in the other shape's box can be on or in it.
            if j == k or not len(own) or (boxes[j][0] > hi).any() or (boxes[j][1] < lo).any():
                continue
            near = np.flatnonzero(np.all((own >= boxes[j][0] - 2.0 * touch_m) & (own <= boxes[j][1] + 2.0 * touch_m), axis=1))
            if len(near):
                clear = np.ones(len(own), dtype=bool)
                clear[near] = other.distance(own[near]) > touch_m
                own = own[clear]
        out.append(own)
    return np.concatenate(out)


def skin_coverage(shapes: Sequence[Shape], skin: np.ndarray, tolerance_m: float, reach_m: float, spacing_m: float) -> SkinCoverage:
    """Measure ``shapes`` against a hull's skin samples (about ``spacing_m`` apart, which the reach allows for)."""
    gap = gaps(shapes, skin)
    own = outer_surface(shapes, spacing_m)
    excess = np.maximum(nearest_distance(own, skin, max(reach_m, 2.0 * spacing_m)) - spacing_m, 0.0)
    return SkinCoverage(float(tolerance_m), float(np.mean(gap <= tolerance_m)), float(gap.max()), float(reach_m),
                        float(np.mean(excess <= reach_m)), float(excess.max()))
