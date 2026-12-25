"""The smooth look of a far level that is still large on screen when it takes over (``FarCare.smooth``, Babylon 5's).

A capital's far mesh comes in at about a hundred pixels, where a faceted skin and a blocky bake do not show. A station's comes in at
several hundred. There the skin's terraces catch the light as streaks and the bake's buckets as noise, so all are drawn from the hull:

* **Shape.** The thinned skin's points are moved onto the hull (:func:`fitted`).
* **Shading.** Each corner takes the mean facing of the hull's own surface round it, not the skin's (:func:`corner_normals`).
* **Paint.** Each texel is a weighted mean of the hull's paint round it (:func:`bake`).

What is near and faces alike counts most, what faces the other way (the back of a plate) not at all.

All read one table: the hull's visible samples gathered by place and facing (:class:`Table`).
"""

from __future__ import annotations

import math
from collections.abc import Mapping
from dataclasses import dataclass

import numpy as np

REACH = np.array([[a, b, c] for a in range(-1, 2) for b in range(-1, 2) for c in range(-1, 2)])
SIDEWAYS = 0.35  # a surface at right angles still counts a little: a step's riser in the skin has no hull of its own to look like
CREASE_DEG = 45.0  # corners of the skin sharper than this stay sharp
FIT_PASSES = 3
CHUNK = 400_000  # points looked up at a time, to bound the memory


@dataclass(frozen=True)
class Table:
    """The samples' sums by bucket and by which of six ways they face: each entry's weight, mean place, mean facing and mean values."""

    lo: np.ndarray
    bucket_m: float
    span: np.ndarray
    keys: np.ndarray
    count: np.ndarray
    position: np.ndarray
    normal: np.ndarray
    values: np.ndarray


def _facing(normal: np.ndarray) -> np.ndarray:
    axis = np.argmax(np.abs(normal), axis=1)
    return 2 * axis + (normal[np.arange(len(normal)), axis] < 0.0)


def table_of(position: np.ndarray, normal: np.ndarray, values: np.ndarray, bucket_m: float, area: np.ndarray | None = None) -> Table:
    """The table of the samples, each counting by its ``area`` when that is known, else alike."""
    lo = position.min(axis=0) - 2.0 * bucket_m
    cell = np.floor((position - lo) / bucket_m).astype(np.int64)
    span = cell.max(axis=0) + 3
    keys, inverse = np.unique(_key(cell, span) * 6 + _facing(normal), return_inverse=True)
    share = np.ones(len(position)) if area is None else area
    count = np.maximum(np.bincount(inverse, weights=share, minlength=len(keys)), 1e-30)

    def mean(of: np.ndarray) -> np.ndarray:
        return np.stack([np.bincount(inverse, weights=of[:, k] * share, minlength=len(keys)) for k in range(of.shape[1])], axis=1) / count[:, None]

    facing = mean(normal)
    facing /= np.maximum(np.linalg.norm(facing, axis=1, keepdims=True), 1e-30)
    return Table(lo, bucket_m, span, keys, count, mean(position), facing, mean(values))


def _key(cell: np.ndarray, span: np.ndarray) -> np.ndarray:
    return (cell[:, 0] * span[1] + cell[:, 1]) * span[2] + cell[:, 2]


def blended(table: Table, points: np.ndarray, normals: np.ndarray, of: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """``of`` (a row per table entry) round each of ``points``, weighted by nearness, likeness of facing and samples; and the summed
    weights, 0 where the hull has nothing near that faces that way."""
    out, weights = np.zeros((len(points), of.shape[1])), np.zeros(len(points))
    for start in range(0, len(points), CHUNK):
        part = slice(start, start + CHUNK)
        at, way = points[part], normals[part]
        cell = np.floor((at - table.lo) / table.bucket_m).astype(np.int64)
        total, weight = np.zeros((len(at), of.shape[1])), np.zeros(len(at))
        for offset in REACH:
            near = cell + offset
            inside = ((near >= 0) & (near < table.span)).all(axis=1)
            base = np.where(inside, _key(near, table.span) * 6, -6)
            for facing in range(6):
                slot = np.minimum(np.searchsorted(table.keys, base + facing), len(table.keys) - 1)
                hit = np.flatnonzero(table.keys[slot] == base + facing)
                entry = slot[hit]
                alike = np.maximum(np.einsum("ij,ij->i", table.normal[entry], way[hit]) + SIDEWAYS, 0.0) ** 2
                apart = ((table.position[entry] - at[hit]) ** 2).sum(axis=1) / table.bucket_m**2
                w = alike * np.exp(-2.0 * apart) * table.count[entry]
                weight[hit] += w
                total[hit] += w[:, None] * of[entry]
        out[part] = total / np.maximum(weight, 1e-30)[:, None]
        weights[part] = weight
    return out, weights


def crease_normals(corner_pos: np.ndarray, faces: np.ndarray, crease_deg: float = CREASE_DEG) -> np.ndarray:
    """Each corner's normal ``(F, 3, 3)``: the area-weighted mean of the faces round its vertex, where that leans less than
    ``crease_deg`` from the corner's own face, else the face's (a crease stays sharp)."""
    face = np.cross(corner_pos[:, 1] - corner_pos[:, 0], corner_pos[:, 2] - corner_pos[:, 0])
    unit = face / np.maximum(np.linalg.norm(face, axis=1, keepdims=True), 1e-30)
    count = int(faces.max()) + 1
    summed = np.stack([np.bincount(faces.reshape(-1), weights=np.repeat(face[:, k], 3), minlength=count) for k in range(3)], axis=1)
    corners = (summed / np.maximum(np.linalg.norm(summed, axis=1, keepdims=True), 1e-30))[faces]
    keep = np.einsum("fcx,fx->fc", corners, unit) >= math.cos(math.radians(crease_deg))
    return np.where(keep[..., None], corners, unit[:, None, :])


def corner_normals(vertices: np.ndarray, faces: np.ndarray, position: np.ndarray, normal: np.ndarray, reach_m: float,
                   area: np.ndarray | None = None) -> np.ndarray:
    """Each corner's normal ``(F, 3, 3)``: the mean facing of the hull's samples within about ``reach_m`` that face as the skin does
    there; the skin's own where the hull has none."""
    skin = crease_normals(vertices[faces], faces).reshape(-1, 3)
    table = table_of(position, normal, normal, reach_m, area)
    hull, weight = blended(table, vertices[faces].reshape(-1, 3), skin, table.values)
    size = np.linalg.norm(hull, axis=1)
    good = (weight > 1e-9) & (size > 1e-6)
    out = np.where(good[:, None], hull / np.maximum(size, 1e-30)[:, None], skin)
    return out.reshape(-1, 3, 3)


def fitted(vertices: np.ndarray, faces: np.ndarray, position: np.ndarray, normal: np.ndarray, reach_m: float,
           area: np.ndarray | None = None) -> np.ndarray:
    """``vertices`` moved onto the hull: each along the hull's mean facing there, by its mean height over the planes of the samples
    round it, at most ``reach_m`` a pass. The skin's terraces, which cast shadows on each other, go; its triangles stay."""
    table = table_of(position, normal, normal, reach_m, area)
    planes = np.concatenate([table.normal, np.einsum("ij,ij->i", table.position, table.normal)[:, None]], axis=1)
    for _ in range(FIT_PASSES):
        corners = vertices[faces]
        face = np.cross(corners[:, 1] - corners[:, 0], corners[:, 2] - corners[:, 0])
        way = np.stack([np.bincount(faces.reshape(-1), weights=np.repeat(face[:, k], 3), minlength=len(vertices)) for k in range(3)], axis=1)
        way /= np.maximum(np.linalg.norm(way, axis=1, keepdims=True), 1e-30)
        mean, weight = blended(table, vertices, way, planes)
        size = np.linalg.norm(mean[:, :3], axis=1)
        good = (weight > 1e-9) & (size > 0.5)  # where the samples face all ways there is no plane to lie on
        off = (np.einsum("ij,ij->i", vertices, mean[:, :3]) - mean[:, 3]) / np.maximum(size, 1e-30) ** 2
        vertices = vertices - np.where(good, np.clip(off * size, -reach_m, reach_m) / np.maximum(size, 1e-30), 0.0)[:, None] * mean[:, :3]
    return vertices


def bake(points: np.ndarray, normals: np.ndarray, position: np.ndarray, normal: np.ndarray, values: Mapping[str, np.ndarray],
         bucket_m: float, plain: Mapping[str, np.ndarray], area: np.ndarray | None = None) -> dict[str, np.ndarray]:
    """Each map at ``points`` (facing ``normals``): the blend of the samples' ``values`` round them, and ``plain`` (the standard
    bake) where the hull has nothing near facing that way."""
    keys = list(values)
    table = table_of(position, normal, np.concatenate([values[k] for k in keys], axis=1), bucket_m, area)
    mixed, weight = blended(table, points, normals, table.values)
    good = (weight > 1e-6)[:, None]
    return {k: np.where(good, mixed[:, 3 * n:3 * n + 3], plain[k]) for n, k in enumerate(keys)}


__all__ = ["bake", "blended", "corner_normals", "crease_normals", "fitted", "table_of"]
