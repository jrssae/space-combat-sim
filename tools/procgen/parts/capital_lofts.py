"""Rounded shells for capital hulls: a skin through a row of outlines, smooth round its curves and hard at its edges.

``capital_solids.convex`` is flat faced: a rounded edge built of it shows its facets. A shell here is drawn through rings of points (every
ring the same count, joined point to point), its normals shared wherever two faces meet at a shallow angle and split where they meet at
a sharp one, so a rounded edge reads round and a corner stays hard. Bands of paint are cut into it exactly (:data:`Cut`), so no ring has
to stand where a stripe ends.

The shell's volume and collision are the convex hulls of its ``spans``: outlines simple enough for a collision hull (``octagon``).
"""

from __future__ import annotations

import dataclasses
from collections import defaultdict
from collections.abc import Callable, Sequence

import numpy as np

from ..core import collision as col
from ..core.geometry import Material, Mesh, basis_from_z
from ..styles import Style
from .capital import SKIN_HULL, Module, module
from .solids import Solid, lathe_solid, union

Cut = tuple[int, float]  # an axis and where the shell is cut across it
Paint = Callable[[np.ndarray, np.ndarray], str]  # a face's middle and its normal to its paint's role
SMOOTH_DEG = 40.0
MIN_AREA_M2 = 1e-5


def rounded(half: float, top: float, bottom: float, r_top: float, r_low: float | None = None, steps: int = 5) -> list[tuple[float, float]]:
    """A box ``half`` wide either side of the axis with rounded corners, counter-clockwise from the lower right one's end."""
    low = r_top if r_low is None else r_low
    out = []
    for cx, cy, r, start in ((half - r_top, top - r_top, r_top, 0.0), (-half + r_top, top - r_top, r_top, 90.0),
                             (-half + low, bottom + low, low, 180.0), (half - low, bottom + low, low, 270.0)):
        out += [(cx + r * np.cos(np.radians(a)), cy + r * np.sin(np.radians(a))) for a in np.linspace(start, start + 90.0, steps + 1)]
    return out


def octagon(half: float, top: float, bottom: float, r_top: float, r_low: float | None = None) -> list[tuple[float, float]]:
    """:func:`rounded`'s outline for collision: each round corner cut by the one straight edge that touches its arc."""
    low = r_top if r_low is None else r_low
    ct, cl = r_top * (2.0 - np.sqrt(2.0)), low * (2.0 - np.sqrt(2.0))
    return [(half, top - ct), (half - ct, top), (-half + ct, top), (-half, top - ct), (-half, bottom + cl), (-half + cl, bottom), (half - cl, bottom),
            (half, bottom + cl)]


def ring(outline: Sequence[tuple[float, float]], z: float) -> np.ndarray:
    """An outline in (x, y) standing at ``z``."""
    return np.array([(x, y, z) for x, y in outline])


def split(tris: np.ndarray, axis: int, value: float) -> np.ndarray:
    """Triangles cut along a plane, so that none crosses it."""
    d = tris[:, :, axis] - value
    crossing = (d.min(axis=1) < -1e-6) & (d.max(axis=1) > 1e-6)
    out = [tris[~crossing]]
    for t, h in zip(tris[crossing], d[crossing], strict=True):
        above: list[np.ndarray] = []
        below: list[np.ndarray] = []
        for i in range(3):
            p, q, a, b = t[i], t[(i + 1) % 3], h[i], h[(i + 1) % 3]
            if a >= -1e-6:
                above.append(p)
            if a <= 1e-6:
                below.append(p)
            if min(a, b) < -1e-6 and max(a, b) > 1e-6:
                u = a / (a - b)
                m = p + u * (q - p)
                m[axis] = value
                above.append(m)
                below.append(m)
        out += [np.array([[poly[0], poly[k], poly[k + 1]] for k in range(1, len(poly) - 1)]) for poly in (above, below) if len(poly) >= 3]
    return np.concatenate(out)


def shaded(tris: np.ndarray, roles: Sequence[str], style: Style, smooth_deg: float = SMOOTH_DEG) -> Mesh:
    """Triangles as a mesh, its normals smooth over every edge its two faces meet at in less than ``smooth_deg``."""
    normals = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    normals /= np.linalg.norm(normals, axis=1, keepdims=True)
    keys, corner = np.unique(np.round(tris.reshape(-1, 3), 4), axis=0, return_inverse=True)
    corner = corner.reshape(-1, 3)
    edges: dict[tuple[int, int], list[int]] = defaultdict(list)
    for f, (a, b, c) in enumerate(corner.tolist()):
        for i, j in ((a, b), (b, c), (c, a)):
            edges[(min(i, j), max(i, j))].append(f)
    flat_cos = np.cos(np.radians(smooth_deg))
    joined: dict[int, list[tuple[int, int]]] = defaultdict(list)  # at each point, the pairs of faces that share their normal there
    for (i, j), faces in edges.items():
        if len(faces) == 2 and float(normals[faces[0]] @ normals[faces[1]]) > flat_cos:
            joined[i].append((faces[0], faces[1]))
            joined[j].append((faces[0], faces[1]))
    vertices: list[np.ndarray] = []
    index = np.zeros_like(corner)
    around: dict[int, list[tuple[int, int]]] = defaultdict(list)
    for f, row in enumerate(corner.tolist()):
        for k, v in enumerate(row):
            around[v].append((f, k))
    for v, users in around.items():
        group = {f: f for f, _ in users}

        def root(f: int, group: dict[int, int] = group) -> int:
            while group[f] != f:
                f = group[f]
            return f
        for a, b in joined[v]:
            group[root(a)] = root(b)
        made: dict[int, int] = {}
        for f, k in users:
            r = root(f)
            if r not in made:
                made[r] = len(vertices)
                vertices.append(keys[v])
            index[f, k] = made[r]
    names = sorted(set(roles))
    materials: tuple[Material, ...] = tuple(style.material(n) for n in names)
    return Mesh(np.array(vertices), index, np.array([names.index(r) for r in roles], dtype=np.int64), materials)


def skin(rings: Sequence[np.ndarray], closed: tuple[bool, bool] = (True, True)) -> np.ndarray:
    """The triangles through ``rings``, capped at the ends that are ``closed``, facing out."""
    tris: list[np.ndarray] = []
    for a, b in zip(rings, rings[1:], strict=False):
        n = len(a)
        for i in range(n):
            j = (i + 1) % n
            tris += [np.array([a[i], a[j], b[j]]), np.array([a[i], b[j], b[i]])]
    for r, wanted, first in ((rings[0], closed[0], True), (rings[-1], closed[1], False)):
        if wanted:
            c = r.mean(axis=0)
            tris += [np.array([c, r[(i + 1) % len(r)], r[i]] if first else [c, r[i], r[(i + 1) % len(r)]]) for i in range(len(r))]
    out = np.array(tris)
    area = 0.5 * np.linalg.norm(np.cross(out[:, 1] - out[:, 0], out[:, 2] - out[:, 0]), axis=1)
    out = out[area > MIN_AREA_M2]
    volume = np.einsum("ij,ij->", out[:, 0], np.cross(out[:, 1], out[:, 2]))
    return out if volume > 0.0 else out[:, ::-1]


def hull_solid(points: np.ndarray) -> Solid:
    """The inside of a point set's convex hull."""
    faces = col.hull_faces(points)
    normals, offsets = faces.normals, faces.offsets
    return Solid(lambda p, margin: np.all(p @ normals.T - offsets < -margin, axis=1), (points.min(axis=0), points.max(axis=0)))


def shell(name: str, rings: Sequence[np.ndarray], style: Style, paint: Paint | str, spans: Sequence[np.ndarray], cuts: Sequence[Cut] = (),
          closed: tuple[bool, bool] = (True, True), skin_kind: str = SKIN_HULL, smooth_deg: float = SMOOTH_DEG, fine: float = 1.0,
          covered: bool = True) -> Module:
    """A smooth skin through ``rings`` as a part: ``paint`` names each face's role, ``cuts`` are where the paint changes, and ``spans``
    are the point sets whose convex hulls are its volume and its collision (none for a small fitting shots pass through)."""
    tris = skin(rings, closed)
    for axis, value in cuts:
        tris = split(tris, axis, value)
    normals = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    keep = 0.5 * np.linalg.norm(normals, axis=1) > MIN_AREA_M2
    tris, normals = tris[keep], normals[keep]
    normals /= np.linalg.norm(normals, axis=1, keepdims=True)
    middles = tris.mean(axis=1)
    roles = [paint] * len(tris) if isinstance(paint, str) else [paint(c, n) for c, n in zip(middles, normals, strict=True)]
    shapes = [col.hull(f"{name}_{k}" if len(spans) > 1 else name, np.asarray(p, dtype=float)) for k, p in enumerate(spans)] if covered else []
    solid = union(*[hull_solid(np.asarray(p, dtype=float)) for p in spans]) if spans else None
    out = module(name, shaded(tris, roles, style, smooth_deg), shapes or [col.box(name, middles.mean(axis=0), (1.0, 1.0, 1.0))], solid=solid, skin=skin_kind,
                 fine=fine)
    return out if covered else greeble(out)


def bored(m: Module, start: Sequence[float], end: Sequence[float], bore: Sequence[tuple[float, float]]) -> Module:
    """A round body laid from ``start`` toward ``end`` with its hole left out of its volume: ``bore`` is the hole's radius by distance from
    ``start``, so the wall inside a bell counts as skin and not as buried."""
    a = np.asarray(start, dtype=float)
    hole = lathe_solid(bore).transformed(basis_from_z(np.asarray(end, dtype=float) - a), a)
    whole = m.solid
    assert whole is not None, f"{m.name} has no volume to bore"
    return dataclasses.replace(m, solid=Solid(lambda p, margin: whole.contains(p, margin) & ~hole.contains(p, -margin), whole.bounds()))


def bell_hits(name: str, start: Sequence[float], end: Sequence[float], closed: tuple[float, float], open_: Sequence[tuple[float, float, float, float]],
              sectors: int = 6) -> tuple[col.Shape, ...]:
    """A bell's collision in few pieces: a drum from ``start`` to where the hole begins (``closed``: its end and radius), then rings of
    sectors round the hole (``open_``: from, to, inner and outer radius)."""
    a, axis = np.asarray(start, dtype=float), np.asarray(end, dtype=float) - np.asarray(start, dtype=float)
    deep, r = closed
    out = [col.hull(f"{name}_0", col.prism_points(a, axis, [(0.0, r), (deep, r)], 12))]
    for k, (d0, d1, inner, outer) in enumerate(open_):
        out += col.ring_sectors(f"{name}_{k + 1}", a, axis, inner, outer, d0, d1, sectors)
    return tuple(out)


def greeble(m: Module) -> Module:
    """A part shots pass through: drawn and painted, without collision."""
    return dataclasses.replace(m, shapes=(), covered=False)


def between(outlines: Sequence[tuple[float, Sequence[tuple[float, float]]]]) -> list[np.ndarray]:
    """The point sets between each two of a row of (z, outline): a shell's ``spans``."""
    return [np.concatenate([ring(a, za), ring(b, zb)]) for (za, a), (zb, b) in zip(outlines, outlines[1:], strict=False)]


__all__ = ["Cut", "SMOOTH_DEG", "bell_hits", "between", "bored", "greeble", "hull_solid", "octagon", "ring", "rounded", "shaded", "shell", "skin", "split"]
