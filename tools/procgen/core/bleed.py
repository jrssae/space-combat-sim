"""Finds the shapes that read as flaws up close (M10-T68's bleed-through pass, the maintainer 2026-11-29): a piece mostly buried
in another part with bits poking out through its faces, low-poly blocks shaded smooth across their hard corners so they read as
balloons, and faces close enough to another part's to shimmer (:mod:`core.coplanar`'s z-fighting check). Each finding names the
piece and where it is, so a generator can fix it and a test can keep it fixed.
"""

from __future__ import annotations

from collections.abc import Iterable, Sequence

import dataclasses

import numpy as np

from .geometry import Mesh

BURIED_SHARE = (0.6, 0.995)  # a piece this far inside another part, but not wholly, pokes through its faces
BURIED_DEPTH_M = 0.1  # a point counts as inside a solid when this deep, past the 2 cm a fitting is seated in its plate
POKE_MIN_M2 = 0.5  # what pokes out must cover at least this much to be seen
HARD_CORNER_DEG = 30.0  # faces meeting at more than this are a corner, not a curve, and must not share a vertex normal


@dataclasses.dataclass(frozen=True)
class Finding:
    """One flaw: what kind (``buried``, ``bulbous``), the piece, how much (buried share, or smoothed corners), and where."""

    kind: str
    piece: str
    amount: float
    at: tuple[float, float, float]


RAY = np.array([0.5773, 0.5774, 0.5775])  # a direction no measured edge or face lies along


def closed(tris: np.ndarray) -> bool:
    """Whether a triangle soup encloses a volume: every edge (by corner, to the millimetre) is shared by exactly two faces."""
    keys = np.unique(np.round(tris.reshape(-1, 3), 3), axis=0, return_inverse=True)[1].reshape(-1, 3)
    edges = np.sort(np.stack([keys[:, [0, 1]], keys[:, [1, 2]], keys[:, [2, 0]]], axis=1).reshape(-1, 2), axis=1)
    _, counts = np.unique(edges, axis=0, return_counts=True)
    return bool(len(counts)) and bool(np.all(counts == 2))


def inside(points: np.ndarray, tris: np.ndarray) -> np.ndarray:
    """Which points lie inside a closed triangle soup: a ray from each crosses its surface an odd number of times."""
    p = np.asarray(points, dtype=float)
    a, e1, e2 = tris[:, 0], tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    h = np.cross(RAY, e2)
    det = np.einsum("ij,ij->i", e1, h)
    ok = np.abs(det) > 1e-12
    a, e1, e2, h, det = a[ok], e1[ok], e2[ok], h[ok], det[ok]
    inv = 1.0 / det
    crossings = np.zeros(len(p), dtype=np.int64)
    for s in range(0, len(p), 256):
        q = p[s:s + 256, None, :] - a[None, :, :]
        u = np.einsum("nmk,mk->nm", q, h) * inv
        qx = np.cross(q, e1[None, :, :])
        v = (qx @ RAY) * inv
        t = np.einsum("nmk,mk->nm", qx, e2) * inv
        crossings[s:s + 256] = np.count_nonzero((u >= 0.0) & (v >= 0.0) & (u + v <= 1.0) & (t > 0.0), axis=1)
    return crossings % 2 == 1


def buried_pieces(pieces: Iterable[tuple[str, str, np.ndarray]], solids: Iterable[tuple[str, np.ndarray]],
                  share: tuple[float, float] = BURIED_SHARE, depth_m: float = BURIED_DEPTH_M, poke_m2: float = POKE_MIN_M2,
                  samples: int = 64) -> list[Finding]:
    """The pieces (name, owning part, triangles) whose drawn surface lies mostly, but not wholly, inside another part's closed
    surface (owning part, triangles; open ones are passed over): the bits outside poke through that part's faces. A face counts
    as inside when a point ``depth_m`` out along its own normal still is, so a fitting seated a few centimetres in its plate is
    not; a piece buried whole is hidden and not listed either. Up to ``samples`` faces a piece are tested, by area."""
    solid = [(owner, np.asarray(t, dtype=float)) for owner, t in solids if closed(np.asarray(t, dtype=float))]
    solid = [(owner, t, t.reshape(-1, 3).min(0), t.reshape(-1, 3).max(0)) for owner, t in solid]
    out: list[Finding] = []
    for name, owner, tris in pieces:
        tris = np.asarray(tris, dtype=float)
        if not len(tris):
            continue
        n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
        areas = 0.5 * np.linalg.norm(n, axis=1)
        keep = np.argsort(-areas)[:samples]
        unit = n[keep] / np.maximum(2.0 * areas[keep, None], 1e-12)
        probes = tris[keep].mean(axis=1) + depth_m * unit
        buried = np.zeros(len(keep), dtype=bool)
        lo, hi = probes.min(0), probes.max(0)
        for solid_owner, t, slo, shi in solid:
            if solid_owner == owner or np.any(shi < lo) or np.any(slo > hi):
                continue
            buried |= inside(probes, t)
        total = float(areas[keep].sum())
        share_in = float(areas[keep][buried].sum()) / max(total, 1e-12)
        if share[0] <= share_in < share[1] and float(areas[keep][~buried].sum()) >= poke_m2:
            at = probes[~buried].mean(axis=0)
            out.append(Finding("buried", name, round(share_in, 3), tuple(round(float(c), 1) for c in at)))
    return sorted(out, key=lambda f: -f.amount)


def smoothed_corners(mesh: Mesh, angle_deg: float = HARD_CORNER_DEG) -> np.ndarray:
    """Which vertices are shaded smooth across a hard corner: one of their faces turns more than half of ``angle_deg`` from the
    vertex's normal, so the faces meeting there differ by more than ``angle_deg`` yet share one normal (a box that reads as a
    balloon)."""
    if mesh.vertex_normal is not None or mesh.face_count == 0:
        return np.zeros(len(mesh.vertices), dtype=bool)
    normals = mesh.vertex_normals()
    faces = mesh.faces.reshape(-1)
    dots = np.einsum("ij,ij->i", np.repeat(mesh.face_normals(), 3, axis=0), normals[faces])
    out = np.zeros(len(mesh.vertices), dtype=bool)
    np.logical_or.at(out, faces, dots < np.cos(np.radians(0.5 * angle_deg)))
    return out


def bulbous_parts(parts: Iterable[tuple[str, Mesh]], angle_deg: float = HARD_CORNER_DEG, min_vertices: int = 1) -> list[Finding]:
    """Each part with vertices shaded smooth across hard corners (:func:`smoothed_corners`): how many, and about where."""
    out = []
    for name, mesh in parts:
        bad = smoothed_corners(mesh, angle_deg)
        if int(bad.sum()) >= min_vertices:
            at = mesh.vertices[bad].mean(axis=0)
            out.append(Finding("bulbous", name, float(bad.sum()), tuple(round(float(c), 1) for c in at)))
    return sorted(out, key=lambda f: -f.amount)


def split_hard_corners(mesh: Mesh, angle_deg: float = HARD_CORNER_DEG) -> Mesh:
    """``mesh`` with a vertex of its own for each run of faces around a corner that meet within ``angle_deg``: flat across hard
    corners, still smooth across a curve's shallow facets. Faces, UVs and charts are kept; only vertices are added."""
    if mesh.vertex_normal is not None or mesh.face_count == 0 or not smoothed_corners(mesh, angle_deg).any():
        return mesh
    normals = mesh.face_normals()
    cos = np.cos(np.radians(angle_deg))
    faces = mesh.faces.copy()
    vertices = list(mesh.vertices)
    by_vertex: dict[int, list[tuple[int, int]]] = {}
    for f, row in enumerate(mesh.faces):
        for k, v in enumerate(row):
            by_vertex.setdefault(int(v), []).append((f, k))
    for v, corners in by_vertex.items():
        groups: list[list[tuple[int, int]]] = []
        for f, k in corners:
            for group in groups:
                if any(float(normals[f] @ normals[g]) >= cos for g, _ in group):
                    group.append((f, k))
                    break
            else:
                groups.append([(f, k)])
        for group in groups[1:]:
            vertices.append(mesh.vertices[v])
            for f, k in group:
                faces[f, k] = len(vertices) - 1
    return dataclasses.replace(mesh, vertices=np.asarray(vertices), faces=faces)


def report(findings: Sequence[Finding]) -> str:
    """The findings as lines: kind, piece, amount, where."""
    return "\n".join(f"{f.kind:8s} {f.piece:36s} {f.amount:10.3f}  at {f.at}" for f in findings)


__all__ = ["BURIED_DEPTH_M", "BURIED_SHARE", "HARD_CORNER_DEG", "POKE_MIN_M2", "Finding", "buried_pieces", "bulbous_parts", "closed", "inside", "report",
           "smoothed_corners", "split_hard_corners"]
