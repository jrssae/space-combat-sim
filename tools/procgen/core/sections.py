"""Sections of a big piece (M7-T19, D72): the piece's textured mesh cut across its long axis (z) into slabs, each written as a glb of
its own with its own origin, so the renderer picks a level of detail per section and culls the sections out of view.

The cut runs after the atlas is packed and the normals are made, on the piece's own triangles: a triangle across a cut plane is
clipped exactly (positions, normals and UVs interpolated along its edges), so the sections tile the piece with no gap and no
overlap, a texel lands where it did on the whole piece, and the shading is the same on both sides of a joint.

The importer simplifies each section on its own and does not hold a section's border still, so two neighbours drawn at different
levels can open a hairline crack along their joint. Each section therefore carries a skirt: a short wall in the cut plane hanging
inward from its border (a hair behind the plane, so no hull face that ends there shares it), painted and shaded as the border is, so
a crack shows hull, not space.
"""

from __future__ import annotations

from collections.abc import Callable, Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import numpy as np

from . import hidden_faces
from .glb import GlbPrimitive, write_glb

EPS_M = 1e-6
OPAQUE, GLASS, INTERIOR, DRIVE, DOOR = 0, 1, 2, 3, 4  # a face's kind: which primitive, and which file, it is written to
INTERIOR_SUFFIX = "_in"
SKIRT_M = 6.0  # how far a skirt reaches into the hull: more than a level's chord error near the joint, less than a thin part
SKIRT_SOLID_M = (0.05, 0.1, 0.2, 0.35, *(0.25 * k for k in range(2, 25)))  # the depths a skirt held inside the hull is tried at
SKIRT_INSET_M = 0.1  # and how far behind its cut plane it stands, so it never shares a plane with a hull face that ends there
SOLID_CLEAR_M = 0.01  # a skirt held inside the hull has this much of it ahead and behind


@dataclass(frozen=True)
class DriveFaces:
    """The faces of a piece that hold a drive's light (``Material.drive``): the surface they go on, a flag per face, and the import
    settings of a section that has some."""

    surface: str
    faces: np.ndarray
    sidecar: str


@dataclass(frozen=True)
class SectionCut:
    """One section: the slab of the piece between ``z0`` and ``z1`` (the piece's frame; the first and last open-ended)."""

    name: str
    z0: float
    z1: float


def section_mesh_name(asset_id: str, name: str) -> str:
    return f"{asset_id}_sec_{name}.glb"


def cuts_from_planes(names: Sequence[str], planes: Sequence[float]) -> tuple[SectionCut, ...]:
    """Sections between consecutive cut planes (ascending); the first and the last reach to the piece's ends."""
    if len(names) != len(planes) + 1:
        raise ValueError("one more section than cut planes")
    if any(b <= a for a, b in zip(planes[:-1], planes[1:], strict=True)):
        raise ValueError("cut planes must ascend")
    if len(set(names)) != len(names):
        raise ValueError("section names must be unique")
    edges = [-np.inf, *[float(p) for p in planes], np.inf]
    return tuple(SectionCut(n, a, b) for n, a, b in zip(names, edges[:-1], edges[1:], strict=True))


def _clip(poly: list[np.ndarray], z: float, keep_above: bool) -> list[np.ndarray]:
    """One side of a convex polygon (rows: position, normal, uv) of the plane at ``z``. The point on an edge is computed from its
    endpoints in a fixed order, so two triangles sharing the edge get the same point."""
    out: list[np.ndarray] = []
    n = len(poly)
    for k in range(n):
        a, b = poly[k], poly[(k + 1) % n]
        ina = a[2] >= z - EPS_M if keep_above else a[2] <= z + EPS_M
        inb = b[2] >= z - EPS_M if keep_above else b[2] <= z + EPS_M
        if ina:
            out.append(a)
        if ina != inb:
            p, q = (a, b) if tuple(a) <= tuple(b) else (b, a)
            t = (z - p[2]) / (q[2] - p[2])
            point = p + t * (q - p)
            point[2] = z
            out.append(point)
    return out


@dataclass
class SectionCorners:
    """A section's triangles as corners: positions, normals and UVs (``(n, 3, k)``; beside a UV may stand
    the corner's color, ``glb.fine_colors``), and which are glass."""

    positions: np.ndarray
    normals: np.ndarray
    uvs: np.ndarray
    glass: np.ndarray


def cut_corners(positions: np.ndarray, normals: np.ndarray, uvs: np.ndarray, glass: np.ndarray,
                cuts: Sequence[SectionCut]) -> list[SectionCorners]:
    """The triangles (corner arrays ``(n, 3, 3)``, ``(n, 3, 3)``, ``(n, 3, 2)`` and a glass flag per face) in each section of
    ``cuts``. A triangle within one slab goes whole to it (one in a cut plane to the section above); one across planes is
    clipped into each slab it crosses."""
    planes = np.array([c.z0 for c in cuts[1:]], dtype=float)
    zmin, zmax = positions[:, :, 2].min(axis=1), positions[:, :, 2].max(axis=1)
    lo = np.searchsorted(planes, zmin + EPS_M, side="right")
    hi = np.searchsorted(planes, zmax - EPS_M, side="right")
    whole = hi <= lo
    home = np.where(whole, np.searchsorted(planes, positions[:, :, 2].mean(axis=1), side="right"), -1)
    acc: list[list[tuple[np.ndarray, np.ndarray, np.ndarray, bool]]] = [[] for _ in cuts]
    for f in np.flatnonzero(~whole):
        tri = [np.concatenate([positions[f, k], normals[f, k], uvs[f, k]]) for k in range(3)]
        for s in range(int(lo[f]), int(hi[f]) + 1):
            poly = tri
            if np.isfinite(cuts[s].z0):
                poly = _clip(poly, cuts[s].z0, True)
            if len(poly) >= 3 and np.isfinite(cuts[s].z1):
                poly = _clip(poly, cuts[s].z1, False)
            for j in range(1, len(poly) - 1):
                c = np.array([poly[0], poly[j], poly[j + 1]])
                if np.linalg.norm(np.cross(c[1, :3] - c[0, :3], c[2, :3] - c[0, :3])) < 1e-9:
                    continue
                n = c[:, 3:6] / np.maximum(np.linalg.norm(c[:, 3:6], axis=1, keepdims=True), 1e-12)
                acc[s].append((c[:, :3], n, c[:, 6:], glass[f]))
    out = []
    for s in range(len(cuts)):
        mine = np.flatnonzero(home == s)
        extra = acc[s]
        p = np.concatenate([positions[mine], np.array([e[0] for e in extra]).reshape(-1, 3, 3)])
        n = np.concatenate([normals[mine], np.array([e[1] for e in extra]).reshape(-1, 3, 3)])
        u = np.concatenate([uvs[mine], np.array([e[2] for e in extra]).reshape(-1, 3, uvs.shape[2])])
        g = np.concatenate([glass[mine], np.array([e[3] for e in extra], dtype=glass.dtype)])
        out.append(SectionCorners(p, n, u, g))
    return out


def outline(tris: np.ndarray, z: float) -> np.ndarray:
    """Where the plane at ``z`` cuts ``tris``: directed segments ``(n, 2, 2)`` in x and y, the solid always on the same side."""
    out = []
    for tri in tris[(tris[:, :, 2].min(axis=1) < z) & (tris[:, :, 2].max(axis=1) > z)]:
        ends: dict[bool, np.ndarray] = {}
        for i in range(3):
            p, q = tri[i], tri[(i + 1) % 3]
            if (p[2] < z) != (q[2] < z):
                ends[bool(p[2] < z)] = (p + (z - p[2]) / (q[2] - p[2]) * (q - p))[:2]
        if len(ends) == 2:
            out.append((ends[False], ends[True]))
    return np.asarray(out, dtype=float).reshape(-1, 2, 2)


def within(border: np.ndarray, points: np.ndarray, chunk: int = 4096) -> np.ndarray:
    """Which ``points`` (x and y) lie inside any of the solids an :func:`outline` runs round: how often it turns round each. That is
    how often it passes to their left, downward less upward, and the angles to the ends of the shells that do not close, added in: a
    hairline gap hardly changes the turns. They are rounded, so every machine builds the same walls."""
    points = np.asarray(points, dtype=float).reshape(-1, 2)
    a, b = border[:, 0], border[:, 1]
    nodes, at = np.unique(np.round(np.concatenate([a, b]), 5), axis=0, return_inverse=True)
    left_over = np.bincount(at.reshape(-1), weights=np.repeat([-1.0, 1.0], len(border)), minlength=len(nodes)) if len(border) else np.zeros(0)
    loose, share = nodes[left_over != 0.0], left_over[left_over != 0.0]
    level = a[:, 1] == b[:, 1]
    slope = (b[:, 0] - a[:, 0]) / np.where(level, 1.0, b[:, 1] - a[:, 1])
    way = np.where(b[:, 1] > a[:, 1], -1.0, 1.0)
    out = np.zeros(len(points), dtype=bool)
    for start in range(0, len(points), chunk):
        mine = points[start:start + chunk]
        k, e = np.nonzero((a[None, :, 1] >= mine[:, 1, None]) != (b[None, :, 1] >= mine[:, 1, None]))
        passed = a[e, 0] + slope[e] * (mine[k, 1] - a[e, 1]) < mine[k, 0]
        turns = np.bincount(k[passed], weights=way[e[passed]], minlength=len(mine))
        if len(loose):
            to = loose[None] - mine[:, None]
            turns = turns + (np.arctan2(to[..., 1], to[..., 0]) * share).sum(axis=1) / (2.0 * np.pi)
        out[start:start + chunk] = np.round(np.abs(turns), 6) >= 0.5
    return out


def solid_of(tris: np.ndarray) -> Callable[[np.ndarray], np.ndarray]:
    """Which points of one plane across z lie inside the closed shells ``tris`` (points ``(n, 3)`` -> a flag each), and still do
    ``SOLID_CLEAR_M`` ahead of the plane and behind it: a wall in one plane with a shell's end face would flicker with it."""
    borders: dict[float, tuple[np.ndarray, np.ndarray]] = {}

    def inside(points: np.ndarray) -> np.ndarray:
        z = round(float(points[0, 2]), 6)
        if z not in borders:
            borders[z] = (outline(tris, z - SOLID_CLEAR_M), outline(tris, z + SOLID_CLEAR_M))
        ahead, behind = borders[z]
        return within(ahead, points[:, :2]) & within(behind, points[:, :2])

    return inside


def _held_inside(solid: Callable[[np.ndarray], np.ndarray], pa: np.ndarray, pb: np.ndarray, da: np.ndarray, db: np.ndarray, depth: float) -> np.ndarray:
    """How deep the walls hung from the border edges ``pa``-``pb`` along ``da`` and ``db`` may reach at each end ``(n, 2)`` and still
    stand wholly inside ``solid``; zeros where no wall fits."""
    steps = np.array([0.0, *(s for s in SKIRT_SOLID_M if s <= depth)])
    ends = np.zeros((len(pa), 2))
    for k, s in enumerate((0.02, 0.98)):  # just in from the edge's ends, which its neighbours share
        at, way = (1.0 - s) * pa + s * pb, (1.0 - s) * da + s * db
        clear = solid((at[:, None] + steps[None, 1:, None] * way[:, None]).reshape(-1, 3)).reshape(len(pa), -1)
        ends[:, k] = steps[np.cumprod(clear, axis=1).sum(axis=1)]
    s = np.linspace(0.02, 0.98, 25)[None, :, None, None]
    t = np.array([0.05, 0.15, 0.3, 0.45, 0.6, 0.75, 0.9, 0.98])[None, None, :, None]
    left = np.flatnonzero(ends.max(axis=1) > 0.0)
    for _ in range(12):
        if not len(left):
            break
        a, b = (p[left][:, None, None] for p in (pa, pb))
        qa, qb = (c + ends[left, k][:, None, None, None] * d[left][:, None, None] for k, (c, d) in enumerate(((a, da), (b, db))))
        # The two triangles the wall is drawn as.
        tried = np.concatenate([(1.0 - t) * ((1.0 - s) * a + s * b) + t * qb, (1.0 - t) * a + t * ((1.0 - s) * qa + s * qb)], axis=1)
        left = left[~solid(tried.reshape(-1, 3)).reshape(len(left), -1).all(axis=1)]
        ends[left] *= 0.7
    ends[left] = 0.0
    ends[ends.max(axis=1) < SKIRT_SOLID_M[0]] = 0.0
    return ends


def skirts(corners: SectionCorners, planes: Sequence[tuple[float, float]], depth: float = SKIRT_M,
           open_volume: Callable[[np.ndarray], np.ndarray] | None = None, solid: Callable[[np.ndarray], np.ndarray] | None = None) -> SectionCorners:
    """Walls in each cut plane hanging ``depth`` into the hull from the section's border edges there (edges of one triangle each,
    on a surface crossing the plane), each corner with its border vertex's normal and UV. ``planes`` are (z, side): a wall faces
    out of its section (side +1 at the section's aft cut, -1 at its fore cut), so across a crack one of the two neighbours' walls
    faces the eye. ``open_volume`` (points -> inside) is open space inside the hull, a bay's hall: no wall reaches into it, where
    it would stand across the hall in plain view (M10-T68: a striped frame across the Omega's bay at its bow cut). ``solid``
    (:func:`solid_of`) holds each wall inside the hull: a bar or web thinner than ``depth`` would else leave it standing in the open
    beside it, in one plane with every other bar's, where they flash."""
    out_p, out_n, out_u = [], [], []
    for c, side in planes:
        hung = []
        on = np.abs(corners.positions[:, :, 2] - c) < 1e-4
        if corners.uvs.shape[2] > 2:  # a fine line lies on the hull, which hides any crack; its own wall would come out behind it
            on &= corners.uvs[:, :, -1] > 0.5
        for f in np.flatnonzero(on.sum(axis=1) == 2):
            i, j = [k for k in range(3) if on[f, k]]
            pa, pb = corners.positions[f, i], corners.positions[f, j]
            na, nb = corners.normals[f, i], corners.normals[f, j]
            ua, ub = corners.uvs[f, i], corners.uvs[f, j]
            da, db = -np.array([na[0], na[1], 0.0]), -np.array([nb[0], nb[1], 0.0])
            if np.linalg.norm(da) < 0.3 or np.linalg.norm(db) < 0.3 or np.linalg.norm(pb - pa) < 1e-6:
                continue  # a face lying in the plane, or a border running into it: no wall to hang
            hung.append((pa, pb, na, nb, ua, ub, da, db))
        inset = np.array([0.0, 0.0, -side * SKIRT_INSET_M])
        reach = np.full((len(hung), 2), depth)
        if solid is not None and hung:
            pa, pb, da, db = (np.array([h[k] for h in hung]) for k in (0, 1, 6, 7))
            da, db = (d / np.linalg.norm(d, axis=1, keepdims=True) for d in (da, db))
            reach = _held_inside(solid, pa + inset, pb + inset, da, db, depth)
        for (pa, pb, na, nb, ua, ub, da, db), (deep_a, deep_b) in zip(hung, reach, strict=True):
            if deep_a == deep_b == 0.0:
                continue
            qa, qb = pa + deep_a * da / np.linalg.norm(da), pb + deep_b * db / np.linalg.norm(db)
            if open_volume is not None and _reaches_into(open_volume, pa, pb, qa, qb):
                continue  # the border is a hall's wall: the hall's own faces join across the cut, so there is no crack to hide
            # A hull face lying in the cut plane (the cargo bay's front) would z-fight a wall standing in it, the border's UVs
            # smeared down the wall (M8-T11): the wall stands just inside its section instead.
            pa, pb, qa, qb = (q + inset for q in (pa, pb, qa, qb))
            wall = (((pa, pb, qb), (na, nb, nb), (ua, ub, ub)), ((pa, qb, qa), (na, nb, na), (ua, ub, ua)))
            for tri, nrm, uv in wall[int(deep_b == 0.0):1 + int(deep_a > 0.0)]:
                facing = np.cross(tri[1] - tri[0], tri[2] - tri[0])[2] * side
                order = (0, 1, 2) if facing > 0.0 else (0, 2, 1)
                out_p.append([tri[k] for k in order])
                out_n.append([nrm[k] for k in order])
                out_u.append([uv[k] for k in order])
    if not out_p:
        return SectionCorners(np.zeros((0, 3, 3)), np.zeros((0, 3, 3)), np.zeros((0, 3, corners.uvs.shape[2])), np.zeros(0, dtype=bool))
    return SectionCorners(np.array(out_p), np.array(out_n), np.array(out_u), np.zeros(len(out_p), dtype=bool))


def _reaches_into(open_volume: Callable[[np.ndarray], np.ndarray], pa: np.ndarray, pb: np.ndarray, qa: np.ndarray,
                  qb: np.ndarray) -> bool:
    """Whether a wall from border edge ``pa``-``pb`` down to ``qa``-``qb`` passes through the open volume anywhere."""
    s, t = np.meshgrid(np.linspace(0.0, 1.0, 5), np.linspace(0.0, 1.0, 9), indexing="ij")
    s, t = s.reshape(-1, 1), t.reshape(-1, 1)
    points = (1.0 - s) * ((1.0 - t) * pa + t * qa) + s * ((1.0 - t) * pb + t * qb)
    return bool(np.asarray(open_volume(points), dtype=bool).any())


def _joined(a: SectionCorners, b: SectionCorners) -> SectionCorners:
    return SectionCorners(np.concatenate([a.positions, b.positions]), np.concatenate([a.normals, b.normals]),
                          np.concatenate([a.uvs, b.uvs]), np.concatenate([a.glass, b.glass]))


def _primitive(corners: SectionCorners, kind: int, origin: np.ndarray, name: str, base: tuple[float, float, float, float]) -> GlbPrimitive:
    """The faces of one kind (``OPAQUE``, ``GLASS``, ``INTERIOR``, ``DRIVE`` or ``DOOR``) as a primitive."""
    glass = kind == GLASS
    faces = np.flatnonzero(corners.glass == kind)
    if len(faces) == 0:
        return GlbPrimitive(np.zeros((0, 3)), np.zeros((0, 3)), np.zeros((0, 2)), [], name, base, glass)
    p = corners.positions[faces].reshape(-1, 3)
    n = corners.normals[faces].reshape(-1, 3)
    u = np.round(corners.uvs[faces].reshape(-1, corners.uvs.shape[2]).astype(np.float32), 7).astype(np.float64)
    keys = np.concatenate([np.round(p, 5), np.round(n, 5), u], axis=1)
    unique, first, inverse = np.unique(keys, axis=0, return_index=True, return_inverse=True)
    return GlbPrimitive(p[first] - origin, n[first], u[first, :2], inverse.reshape(-1), name, base, glass,
                        colors=u[first, 2:] if u.shape[1] > 2 else None)


def write_section(out_dir: Path, asset_id: str, cut: SectionCut, corners: SectionCorners, names: tuple[str, str],
                  bases: tuple[tuple[float, ...], tuple[float, ...]],
                  open_volume: Callable[[np.ndarray], np.ndarray] | None = None,
                  uncut: SectionCorners | None = None, skirts_apart: bool = False, drive: DriveFaces | None = None,
                  solid: Callable[[np.ndarray], np.ndarray] | None = None, door: str = "") -> tuple[list[Path], dict[str, Any]]:
    """Write one section from its triangles and return its files and its manifest entry (``write_sections`` says what is in it).
    ``uncut`` are more of its triangles, of parts no plane cuts: they may reach past the section's planes and hang no skirt.
    ``skirts_apart``: where the walls of shells lying within a skirt's depth of each other overlap in the cut plane, the hidden
    part of one goes (``hidden_faces``), so they cannot flicker through a crack."""
    skirt = skirts(corners, [(z, side) for z, side in ((cut.z0, -1.0), (cut.z1, 1.0)) if np.isfinite(z)], open_volume=open_volume, solid=solid)
    if skirts_apart and len(skirt.glass):
        source, weights, _ = hidden_faces.trim(skirt.positions)
        skirt = SectionCorners(*(hidden_faces.apply(weights, a[source]) for a in (skirt.positions, skirt.normals, skirt.uvs)),
                               skirt.glass[source])
    if uncut is not None:
        corners = _joined(corners, uncut)
    pts = corners.positions.reshape(-1, 3)
    lo, hi = pts.min(axis=0), pts.max(axis=0)
    origin = np.array([0.0, 0.0, round(0.5 * float(lo[2] + hi[2]), 3)])
    drawn = _joined(corners, skirt)
    prims = [_primitive(drawn, k, origin, names[k], bases[k]) for k in (OPAQUE, GLASS)]
    file = section_mesh_name(asset_id, cut.name)
    lit = drive is not None and bool((corners.glass == DRIVE).any())
    if lit:
        prims.append(_primitive(drawn, DRIVE, origin, drive.surface, bases[OPAQUE]))
    files = [write_glb(out_dir / file, prims, f"{asset_id}_sec_{cut.name}")]
    if lit:
        files.append(out_dir / f"{file}.import")
        files[-1].write_text(drive.sidecar, encoding="utf-8", newline="\n")
    inside = int(np.isin(corners.glass, (INTERIOR, DOOR)).sum())
    inside_entry: dict[str, Any] = {}
    if inside > 0:
        inside_file = section_mesh_name(asset_id, cut.name + INTERIOR_SUFFIX)
        inner = [_primitive(drawn, INTERIOR, origin, names[OPAQUE], bases[OPAQUE])]
        if (corners.glass == DOOR).any():
            inner.append(_primitive(drawn, DOOR, origin, door, bases[OPAQUE]))
        files.append(write_glb(out_dir / inside_file, inner, f"{asset_id}_sec_{cut.name}{INTERIOR_SUFFIX}"))
        inside_entry = {"interior_file": inside_file, "interior_triangles": inside}
    return files, {
        "name": cut.name,
        "file": file,
        "origin": [float(c) for c in origin],
        "z0": float(cut.z0) if np.isfinite(cut.z0) else None,
        "z1": float(cut.z1) if np.isfinite(cut.z1) else None,
        "aabb_min": [round(float(c), 5) for c in lo - origin],
        "aabb_max": [round(float(c), 5) for c in hi - origin],
        "triangles": int(len(corners.glass)),
        "skirt_triangles": int(len(skirt.glass)),
        **inside_entry,
    }


def write_sections(out_dir: Path, asset_id: str, positions: np.ndarray, normals: np.ndarray, uvs: np.ndarray, glass: np.ndarray,
                   cuts: Sequence[SectionCut], names: tuple[str, str], bases: tuple[tuple[float, ...], tuple[float, ...]],
                   interior: np.ndarray | None = None,
                   open_volume: Callable[[np.ndarray], np.ndarray] | None = None,
                   drive: DriveFaces | None = None,
                   solid: Callable[[np.ndarray], np.ndarray] | None = None,
                   door: tuple[str, np.ndarray] | None = None) -> tuple[list[Path], list[dict[str, Any]]]:
    """Write each section's glb (its opaque and glass primitives, named as the whole piece's ``names``, so it draws with the
    piece's materials) and return the files and the manifest's ``sections`` entries: ``name``, ``file``, ``origin`` (in the piece's
    frame: on the axis, half way along the section's triangles), ``z0`` and ``z1`` (its slab, ``null`` at an open end),
    ``aabb_min`` and ``aabb_max`` (about its origin), ``triangles`` (the hull's) and ``skirt_triangles``. A section with no
    triangles is left out. The faces flagged in ``interior`` (inside a hall or a bay, where the sun cannot reach) go to a glb of
    their own, ``interior_file`` (``interior_triangles`` of the section's ``triangles``), in the same frame and on the same
    material, so the game can draw them out of the sun's light. ``open_volume`` keeps the skirts out of the halls and ``solid``
    inside the hull (``skirts``). The faces of ``drive`` go on a surface of their own in their section's glb.
    So do a shut door's (``door``: its surface and which faces) among the ``interior`` ones, for the game to leave out while it is open."""
    files: list[Path] = []
    entries: list[dict[str, Any]] = []
    kind = np.where(np.asarray(glass, dtype=bool), GLASS, OPAQUE).astype(np.int8)
    if drive is not None:
        kind[np.asarray(drive.faces, dtype=bool) & (kind == OPAQUE)] = DRIVE
    if interior is not None:
        kind[np.asarray(interior, dtype=bool) & (kind == OPAQUE)] = INTERIOR
    if door is not None:
        kind[np.asarray(door[1], dtype=bool) & (kind == INTERIOR)] = DOOR
    for cut, corners in zip(cuts, cut_corners(positions, normals, uvs, kind, cuts), strict=True):
        if len(corners.glass) == 0:
            continue
        written, entry = write_section(out_dir, asset_id, cut, corners, names, bases, open_volume, drive=drive, solid=solid, door=door[0] if door is not None else "")
        files += written
        entries.append(entry)
    return files, entries


__all__ = ["INTERIOR_SUFFIX", "SKIRT_M", "DriveFaces", "SectionCut", "SectionCorners", "cut_corners", "cuts_from_planes", "outline",
           "section_mesh_name", "skirts", "solid_of", "within", "write_section", "write_sections"]
