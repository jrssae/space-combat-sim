"""Closing the open shells of a downloaded print model: each hole is filled with flat triangles between the corners it already has.

A print model's plates and tubes are often left open where they end inside another part. A shell that is open has no inside, so a cut
through it cannot be walled (``PieceSpec.walls_inside``). :func:`closed` welds the shell, finds the rings of edges only one face uses, and
cuts ears off each ring until it is filled. No corner is added or moved further than the weld.
"""

from __future__ import annotations

import numpy as np

from . import stl_clean

WELD_M = 0.01


def rings(faces: np.ndarray) -> list[list[int]]:
    """The holes' rims as rings of corner numbers, in the order the filling faces run."""
    edges = np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]])
    count: dict[tuple[int, int], int] = {}
    for a, b in edges.tolist():
        count[a, b] = count.get((a, b), 0) + 1
    after: dict[int, list[int]] = {}
    for (a, b), n in sorted(count.items()):
        for _ in range(n - count.get((b, a), 0)):
            after.setdefault(b, []).append(a)  # against the face's own way round
    out = []
    while after:
        start = min(after)
        ring, at = [], start
        while at in after:
            ring.append(at)
            ways = after[at]
            following = ways.pop()
            if not ways:
                del after[at]
            at = following
            if at in ring:  # a ring closes here; what came before it goes on
                k = ring.index(at)
                out.append(ring[k:])
                for p, q in zip(ring[:k], ring[1 : k + 1], strict=True):
                    after.setdefault(p, []).append(q)
                break
    return [r for r in out if len(r) >= 3]


def filled(points: np.ndarray, ring: list[int]) -> list[tuple[int, int, int]]:
    """The triangles that close one ring (:func:`rings`), ear by ear."""
    p = points[ring]
    q = np.roll(p, -1, axis=0)
    normal = np.cross(p, q).sum(axis=0)
    size = float(np.sqrt((normal * normal).sum()))
    if size < 1e-12:
        return [(ring[0], ring[k], ring[k + 1]) for k in range(1, len(ring) - 1)]
    normal = normal / size
    left = list(range(len(ring)))
    out = []
    while len(left) > 3:
        best, best_shape = 0, -np.inf
        for k in range(len(left)):
            i, j, m = left[k - 1], left[k], left[(k + 1) % len(left)]
            a, b, c = p[i], p[j], p[m]
            area = float(np.cross(b - a, c - b) @ normal)
            longest = max(float(((x - y) ** 2).sum()) for x, y in ((a, b), (b, c), (c, a)))
            shape = area / max(longest, 1e-18)  # the ear nearest an even triangle
            if shape <= best_shape:
                continue
            others = p[[n for n in left if n not in (i, j, m)]]
            inside = np.ones(len(others), dtype=bool)
            for x, y in ((a, b), (b, c), (c, a)):
                inside &= np.cross(y - x, others - x) @ normal > 1e-9
            if not inside.any():
                best, best_shape = k, shape
        out.append((ring[left[best - 1]], ring[left[best]], ring[left[(best + 1) % len(left)]]))
        del left[best]
    return [*out, (ring[left[0]], ring[left[1]], ring[left[2]])]


def closed(tris: np.ndarray, weld_m: float = WELD_M) -> np.ndarray:
    """One shell, welded, cleaned and with every hole filled."""
    points, faces = stl_clean.welded(stl_clean.cleaned(tris), weld_m)
    faces = faces[(faces[:, 0] != faces[:, 1]) & (faces[:, 1] != faces[:, 2]) & (faces[:, 2] != faces[:, 0])]
    fill = [f for ring in rings(faces) for f in filled(points, ring)]
    return points[np.concatenate([faces, np.array(fill, dtype=faces.dtype).reshape(-1, 3)])]


def open_edges(tris: np.ndarray, weld_m: float = 1e-4) -> int:
    """How many more times an edge is run one way than the other: 0 for a shell with an inside everywhere."""
    _, faces = stl_clean.welded(tris, weld_m)
    faces = faces[(faces[:, 0] != faces[:, 1]) & (faces[:, 1] != faces[:, 2]) & (faces[:, 2] != faces[:, 0])]
    edges = np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]])
    way = np.where(edges[:, 0] < edges[:, 1], 1, -1)
    _, at = np.unique(np.sort(edges, axis=1), axis=0, return_inverse=True)
    return int(np.abs(np.bincount(at.reshape(-1), weights=way)).sum())


__all__ = ["WELD_M", "closed", "filled", "open_edges", "rings"]
