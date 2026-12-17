"""Cleaning a downloaded print model (an STL's triangle soup) for use as a game mesh (M10-T148).

A print model is made for a slicer, not a renderer: it is many solids laid into each other, some of them open, with faces
repeated or lying back to back where two parts were joined. :func:`inspect` counts what is wrong; :func:`cleaned` drops what a
renderer must not draw (faces without area, a face given twice, two faces back to back on the same corners); :func:`thinned`
brings a model down to a triangle budget one connected shell at a time, so no shell is merged into its neighbour and the small
parts keep their few faces.

Triangles are ``(n, 3, 3)`` arrays throughout; corners closer than ``WELD_M`` count as one.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from .decimate import decimate

WELD_M = 1e-4  # corners closer than this are one vertex
MIN_AREA_M2 = 1e-9  # a face with less area than this has none
KEEP_UNDER = 200  # a shell with no more faces than this is never thinned: a box or a plate, its faces are its shape


@dataclass(frozen=True)
class Report:
    """What a triangle soup holds: its faces, its connected shells (how many are closed), and the edges that are not shared by
    exactly two faces (``open_edges`` have one face, ``crowded_edges`` three or more), the faces without area and the faces
    given more than once."""

    triangles: int
    shells: int
    closed_shells: int
    open_edges: int
    crowded_edges: int
    flat_faces: int
    repeated_faces: int


def welded(tris: np.ndarray, weld_m: float = WELD_M) -> tuple[np.ndarray, np.ndarray]:
    """The triangles as ``(vertices, faces)``, corners within ``weld_m`` of each other made one vertex."""
    corners = np.asarray(tris, dtype=float).reshape(-1, 3)
    keys = np.round(corners / weld_m).astype(np.int64)
    _, first, inverse = np.unique(keys, axis=0, return_index=True, return_inverse=True)
    return corners[first], inverse.reshape(-1, 3)


def _edge_uses(faces: np.ndarray) -> np.ndarray:
    edges = np.sort(np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]]), axis=1)
    _, uses = np.unique(edges, axis=0, return_counts=True)
    return uses


def shell_labels(faces: np.ndarray, vertex_count: int) -> np.ndarray:
    """A label per face: faces that share a vertex, directly or through others, have the same one."""
    parent = np.arange(vertex_count)
    a = np.concatenate([faces[:, 0], faces[:, 1]])
    b = np.concatenate([faces[:, 1], faces[:, 2]])
    while True:
        pa, pb = parent[a], parent[b]
        differ = pa != pb
        if not differ.any():
            break
        np.minimum.at(parent, np.maximum(pa, pb)[differ], np.minimum(pa, pb)[differ])
        while True:
            jumped = parent[parent]
            if np.array_equal(jumped, parent):
                break
            parent = jumped
    return parent[faces[:, 0]]


def _areas(tris: np.ndarray) -> np.ndarray:
    return 0.5 * np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1)


def inspect(tris: np.ndarray, weld_m: float = WELD_M) -> Report:
    """Count what the soup holds and what is wrong with it."""
    tris = np.asarray(tris, dtype=float).reshape(-1, 3, 3)
    vertices, faces = welded(tris, weld_m)
    labels = shell_labels(faces, len(vertices))
    closed = sum(bool(np.all(_edge_uses(faces[labels == k]) == 2)) for k in np.unique(labels))
    uses = _edge_uses(faces)
    _, repeats = np.unique(np.sort(faces, axis=1), axis=0, return_counts=True)
    return Report(len(faces), len(np.unique(labels)), closed, int((uses == 1).sum()), int((uses > 2).sum()), int((_areas(tris) <= MIN_AREA_M2).sum()),
                  int((repeats - 1).sum()))


def cleaned(tris: np.ndarray, weld_m: float = WELD_M) -> np.ndarray:
    """The soup without the faces a renderer must not draw: faces without area, every copy but one of a face given more than once
    with the same winding, and both faces of a pair that lie back to back on the same corners (a wall inside two joined parts)."""
    tris = np.asarray(tris, dtype=float).reshape(-1, 3, 3)
    tris = tris[_areas(tris) > MIN_AREA_M2]
    if len(tris) == 0:
        return tris
    _, faces = welded(tris, weld_m)
    # The same corners in the same turning order are the same face; the other order is its back.
    low = np.argmin(faces, axis=1)
    turned = np.stack([faces[np.arange(len(faces)), (low + k) % 3] for k in range(3)], axis=1)
    _, first = np.unique(turned, axis=0, return_index=True)
    keep = np.zeros(len(faces), dtype=bool)
    keep[first] = True
    backs = turned[:, [0, 2, 1]]
    front_keys = {tuple(f) for f in turned[keep]}
    has_back = np.array([tuple(b) in front_keys for b in backs]) & keep
    return tris[keep & ~has_back]


def thinned(tris: np.ndarray, triangles: int, keep_under: int = KEEP_UNDER, weld_m: float = WELD_M) -> np.ndarray:
    """The soup brought down to about ``triangles`` faces: the dense shells (a pipe, a tank, a bell) are thinned on their own,
    each by the same share, and the shells of ``keep_under`` faces or fewer are left whole. Returned as triangles, every shell's
    faces together."""
    tris = np.asarray(tris, dtype=float).reshape(-1, 3, 3)
    if len(tris) <= triangles:
        return tris
    vertices, faces = welded(tris, weld_m)
    labels = shell_labels(faces, len(vertices))
    shells = [np.flatnonzero(labels == k) for k in np.unique(labels)]
    fixed = sum(len(s) for s in shells if len(s) <= keep_under)
    share = max(0.0, (triangles - fixed) / max(1, len(tris) - fixed))
    out = []
    for members in shells:
        if len(members) <= keep_under or share >= 1.0:
            out.append(tris[members])
            continue
        used, local = np.unique(faces[members], return_inverse=True)
        v, f = decimate(vertices[used], local.reshape(-1, 3), max(keep_under // 2, round(share * len(members))))
        out.append(v[f])
    return np.concatenate(out)


__all__ = ["KEEP_UNDER", "MIN_AREA_M2", "WELD_M", "Report", "cleaned", "inspect", "shell_labels", "thinned", "welded"]
