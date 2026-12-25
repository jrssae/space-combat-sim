"""The light baked on a cockpit interior: one share of light per corner, which the game's ``cockpit_shade`` shader lays over the paint and
the glow, so plates, bezels and keys read as solid under the cabin's dim light. ``fine`` cuts big faces small enough to carry it,
``open_share`` tells how much of its sky a point sees past what stands near it."""

from __future__ import annotations

import math

import numpy as np

from ..core.geometry import Mesh

REACH_M = 0.09  # what stands nearer than this shades a face
_RAYS = 32
_CELL_M = 0.12


def fine(mesh: Mesh, edge_m: float) -> Mesh:
    """The mesh with every edge cut to at most ``edge_m``: an edge is halved by its own length alone, so faces that share it stay joined."""
    tris, material = mesh.vertices[mesh.faces], mesh.face_material
    while True:
        cut = np.linalg.norm(np.roll(tris, -1, axis=1) - tris, axis=2) > edge_m
        count = cut.sum(axis=1)
        if not count.any():
            break
        out, kinds = [tris[count == 0]], [material[count == 0]]
        for k in range(3):  # each case turned so that its cut (or uncut) edge comes first
            t, m = (np.roll(tris, -k, axis=1), 0.5 * (np.roll(tris, -k, axis=1) + np.roll(tris, -k - 1, axis=1)))
            one = (count == 1) & cut[:, k]
            two = (count == 2) & ~cut[:, k]
            for chosen, faces in ((one, ((t[:, 0], m[:, 0], t[:, 2]), (m[:, 0], t[:, 1], t[:, 2]))),
                                  (two, ((t[:, 0], t[:, 1], m[:, 1]), (t[:, 0], m[:, 1], m[:, 2]), (m[:, 2], m[:, 1], t[:, 2])))):
                for face in faces:
                    out.append(np.stack(face, axis=1)[chosen])
                    kinds.append(material[chosen])
        t, m, every = tris, 0.5 * (tris + np.roll(tris, -1, axis=1)), count == 3
        for face in ((t[:, 0], m[:, 0], m[:, 2]), (m[:, 0], t[:, 1], m[:, 1]), (m[:, 2], m[:, 1], t[:, 2]), (m[:, 0], m[:, 1], m[:, 2])):
            out.append(np.stack(face, axis=1)[every])
            kinds.append(material[every])
        tris, material = np.concatenate(out), np.concatenate(kinds)
    return Mesh(tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), material, mesh.materials)


def corners(mesh: Mesh) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """The distinct places of a hard-edged mesh, each with the way its face looks, and every vertex's index among them."""
    tris = mesh.vertices[mesh.faces]
    facet = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    normals = np.zeros_like(mesh.vertices)
    for k in range(3):
        np.add.at(normals, mesh.faces[:, k], facet)
    normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-12)
    _, first, back = np.unique(np.round(np.hstack([mesh.vertices * 4e3, normals * 50.0])), axis=0, return_index=True, return_inverse=True)
    return mesh.vertices[first], normals[first], back.reshape(-1)


def _cross(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """``np.cross`` for rows of three, without its overhead on short arrays."""
    return a[:, [1, 2, 0]] * b[:, [2, 0, 1]] - a[:, [2, 0, 1]] * b[:, [1, 2, 0]]


def open_share(points: np.ndarray, normals: np.ndarray, tris: np.ndarray) -> np.ndarray:
    """How open each point is, 0 to 1: the share of its cosine-weighted sky that no triangle within ``REACH_M`` covers, what is near
    covering more than what is far."""
    k = np.arange(_RAYS) + 0.5
    up, turn = np.sqrt(1.0 - k / _RAYS), k * math.pi * (3.0 - math.sqrt(5.0))
    sky = np.stack([np.sqrt(k / _RAYS) * np.cos(turn), np.sqrt(k / _RAYS) * np.sin(turn), up], axis=1)
    e1, e2, middle = tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0], tris.mean(axis=1)
    size = np.linalg.norm(tris - middle[:, None], axis=2).max(axis=1)
    plane = np.cross(e1, e2)
    plane /= np.maximum(np.linalg.norm(plane, axis=1, keepdims=True), 1e-12)
    level = np.einsum("ij,ij->i", plane, middle)
    side = np.cross(normals, np.where(np.abs(normals[:, 1:2]) < 0.9, [0.0, 1.0, 0.0], [1.0, 0.0, 0.0]))
    side /= np.maximum(np.linalg.norm(side, axis=1, keepdims=True), 1e-12)
    frames = np.stack([side, np.cross(normals, side), normals], axis=1)
    out = np.empty(len(points))
    cell, last, close = np.floor(points / _CELL_M), None, np.arange(0)
    for i in np.lexsort(cell.T):
        p, n = points[i], normals[i]
        if last is None or (cell[i] != last).any():  # the triangles about this cell, looked up once for all its points
            last = cell[i]
            close = np.flatnonzero(np.linalg.norm(middle - (last + 0.5) * _CELL_M, axis=1) < size + REACH_M + _CELL_M)
        near = close[(np.abs(plane[close] @ p - level[close]) < REACH_M + 1e-3) & (np.linalg.norm(middle[close] - p, axis=1) < size[close] + REACH_M)]
        near = near[((tris[near] - p) @ n).max(axis=1) > 5e-4]  # nothing behind the face shades it
        if not len(near):
            out[i] = 1.0
            continue
        rays = sky @ frames[i]
        a, b, start = e1[near], e2[near], p + n * 5e-4 - tris[near, 0]
        q = _cross(start, a)
        det = rays @ _cross(b, a).T
        with np.errstate(divide="ignore", invalid="ignore"):
            u, v = (rays @ _cross(b, start).T) / det, (rays @ q.T) / det
            t = np.einsum("tk,tk->t", b, q)[None] / det
            hit = (np.abs(det) > 1e-12) & (u >= 0.0) & (v >= 0.0) & (u + v <= 1.0) & (t > 0.0) & (t < REACH_M)
        out[i] = (np.where(hit, t, REACH_M).min(axis=1, initial=REACH_M) / REACH_M).mean()
    return out


__all__ = ["REACH_M", "corners", "fine", "open_share"]
