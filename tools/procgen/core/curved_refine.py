"""Rounds a coarse closed mesh: more faces where its surface curves, the new corners laid on the curve its smooth normals describe.

A light print model has the right corners but long flat facets between them, so its silhouettes show corners. :func:`refined` splits
the edges that stand off the curve (the edge's cubic from the two end normals, as a PN triangle's border) by more than ``off_m``, or
that turn by more than ``turn_deg``, and keeps every corner the model has. An edge shared by two faces is split once for both, so a
closed mesh stays closed. Edges sharper than ``crease_deg`` stay straight and shade hard.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass

import numpy as np

from .portable_math import hypot
from .stl_clean import welded

OVERSHOOT = 0.12  # a new corner stands at most this share of its edge's length off it
LEAST_EDGE_M = 2.0  # by default, an edge shorter than this is never split


@dataclass(frozen=True)
class Skin:
    """A mesh with a normal per corner point: ``faces`` index ``points`` and ``normals``; points on a crease are there once a side."""

    points: np.ndarray
    normals: np.ndarray
    faces: np.ndarray

    def corners(self) -> tuple[np.ndarray, np.ndarray]:
        """The triangle soup and its corners' normals."""
        return self.points[self.faces], self.normals[self.faces]


def _unit(v: np.ndarray) -> np.ndarray:
    return v / np.maximum(np.sqrt((v * v).sum(axis=-1, keepdims=True)), 1e-12)


def face_normals(tris: np.ndarray) -> np.ndarray:
    return _unit(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]))


def _edges(faces: np.ndarray) -> np.ndarray:
    """Every face's three edges as corner pairs, (faces, 3, 2): the edge ``k`` runs from corner ``k`` to the next."""
    return np.stack([faces, np.roll(faces, -1, axis=1)], axis=2)


def skinned(tris: np.ndarray, crease_deg: float, by_area: bool = False) -> Skin:
    """The soup welded, each point with the angle-weighted mean normal of the faces round it, split where they meet sharply. With
    ``by_area`` big faces count for more, so a turned barrel's long sides stay straight beside its narrow collars."""
    points, faces = welded(tris)
    soup = points[faces]
    flat = face_normals(soup)
    cos = np.cos(np.radians(crease_deg))
    pairs = np.sort(_edges(faces).reshape(-1, 2), axis=1)
    owner = np.repeat(np.arange(len(faces)), 3)
    order = np.lexsort((pairs[:, 1], pairs[:, 0]))
    same = np.flatnonzero(np.all(pairs[order][1:] == pairs[order][:-1], axis=1))
    a, b = owner[order[same]], owner[order[same + 1]]
    soft = (flat[a] * flat[b]).sum(axis=1) >= cos
    # Corners of one point hang together across the soft edges that leave it.
    corner = np.arange(3 * len(faces))
    of = {}
    for f, row in enumerate(faces.tolist()):
        for k, v in enumerate(row):
            of[(f, v)] = 3 * f + k

    def home(c: int) -> int:
        while corner[c] != c:
            corner[c] = corner[corner[c]]
            c = corner[c]
        return c

    for f, g, (p, q) in zip(a[soft].tolist(), b[soft].tolist(), pairs[order[same]][soft].tolist(), strict=True):
        for v in (p, q):
            x, y = home(of[(f, v)]), home(of[(g, v)])
            corner[max(x, y)] = min(x, y)
    roots = np.array([home(c) for c in range(len(corner))])
    _, index = np.unique(roots, return_inverse=True)
    index = index.reshape(-1, 3)
    cross = np.cross(soup[:, 1] - soup[:, 0], soup[:, 2] - soup[:, 0])
    share = np.sqrt((cross * cross).sum(axis=1)) if by_area else np.ones(len(soup))
    out = np.zeros((index.max() + 1, 3))
    where = np.zeros((index.max() + 1, 3))
    for k in range(3):
        one, two = _unit(soup[:, (k + 1) % 3] - soup[:, k]), _unit(soup[:, (k + 2) % 3] - soup[:, k])
        # The angle at the corner by its chord, the same bits on every machine.
        angle = np.sqrt(np.clip(2.0 - 2.0 * (one * two).sum(axis=1), 0.0, 4.0))
        np.add.at(out, index[:, k], flat * (angle * share)[:, None])
        where[index[:, k]] = soup[:, k]
    return Skin(where, _unit(out), index)


def _off(skin: Skin, a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """How far the curve between two points stands off the middle of their edge."""
    way = skin.points[b] - skin.points[a]
    wa = (way * skin.normals[a]).sum(axis=1)
    wb = -(way * skin.normals[b]).sum(axis=1)
    off = -(wa[:, None] * skin.normals[a] + wb[:, None] * skin.normals[b]) / 8.0
    size = np.sqrt((off * off).sum(axis=1))
    most = OVERSHOOT * np.sqrt((way * way).sum(axis=1))
    return off * np.minimum(1.0, most / np.maximum(size, 1e-9))[:, None]


def _halved(points: np.ndarray, faces: np.ndarray, mid: np.ndarray) -> np.ndarray:
    """The faces cut at their edges' new middle points (``mid``: a point per edge of each face, -1 for an edge left whole)."""
    out = []
    count = (mid >= 0).sum(axis=1)
    out.append(faces[count == 0])
    for k in range(3):  # turned so the pattern starts at corner 0
        f, m = np.roll(faces, -k, axis=1), np.roll(mid, -k, axis=1)
        one = (count == 1) & (m[:, 0] >= 0)
        out += [np.column_stack([f[one, 0], m[one, 0], f[one, 2]]), np.column_stack([m[one, 0], f[one, 1], f[one, 2]])]
        two = (count == 2) & (m[:, 0] >= 0) & (m[:, 1] >= 0)  # the corner 1 cut off, the rest a quad split along its shorter diagonal
        g, h = f[two], m[two]
        out.append(np.column_stack([h[:, 0], g[:, 1], h[:, 1]]))
        d1, d2 = points[g[:, 0]] - points[h[:, 1]], points[h[:, 0]] - points[g[:, 2]]
        first = hypot(hypot(d1[:, 0], d1[:, 1]), d1[:, 2]) <= hypot(hypot(d2[:, 0], d2[:, 1]), d2[:, 2])
        out += [np.column_stack([g[:, 0], h[:, 0], h[:, 1]])[first], np.column_stack([g[:, 0], h[:, 1], g[:, 2]])[first],
                np.column_stack([g[:, 0], h[:, 0], g[:, 2]])[~first], np.column_stack([h[:, 0], h[:, 1], g[:, 2]])[~first]]
    three = count == 3
    f, m = faces[three], mid[three]
    out += [np.column_stack([f[:, 0], m[:, 0], m[:, 2]]), np.column_stack([m[:, 0], f[:, 1], m[:, 1]]), np.column_stack([m[:, 2], m[:, 1], f[:, 2]]), m]
    return np.concatenate(out)


def _split(skin: Skin, off_m: float, turn_deg: float, least_m: float, where: Callable[[np.ndarray], np.ndarray] | None = None) -> Skin:
    """One round: every edge that needs it halved, or of those only the ones whose middle lies ``where``."""
    edges = _edges(skin.faces).reshape(-1, 2)
    low, high = edges.min(axis=1), edges.max(axis=1)
    keys, inverse = np.unique(np.column_stack([low, high]), axis=0, return_inverse=True)
    inverse = inverse.reshape(-1)
    a, b = keys[:, 0], keys[:, 1]
    off = _off(skin, a, b)
    uses = np.bincount(inverse, minlength=len(keys))
    off[uses < 2] = 0.0  # a crease: both sides keep the same straight edge
    far = np.sqrt((off * off).sum(axis=1))
    way = skin.points[b] - skin.points[a]
    length = np.sqrt((way * way).sum(axis=1))
    turn = (skin.normals[a] * skin.normals[b]).sum(axis=1) < np.cos(np.radians(turn_deg))
    wanted = ((far > off_m) | (turn & (uses >= 2))) & (length > least_m)
    if where is not None:
        wanted &= where(0.5 * (skin.points[a] + skin.points[b]))
    middle = np.full(len(keys), -1)
    middle[wanted] = len(skin.points) + np.arange(int(wanted.sum()))
    sa, sb = skin.normals[a[wanted]], skin.normals[b[wanted]]
    along = way[wanted]
    lean = 2.0 * (along * (sa + sb)).sum(axis=1) / np.maximum((along * along).sum(axis=1), 1e-12)
    normal = _unit(_unit(sa + sb - lean[:, None] * along) + 0.5 * _unit(sa + sb))
    points = np.concatenate([skin.points, 0.5 * (skin.points[a] + skin.points[b])[wanted] + off[wanted]])
    normals = np.concatenate([skin.normals, normal])
    mid = middle[inverse].reshape(-1, 3)
    return Skin(points, normals, _halved(points, skin.faces, mid))


def turned(tris: np.ndarray, axis: tuple[float, float], turn_deg: float, rounds: int = 2, most_deg: float = 50.0) -> np.ndarray:
    """A turned part (a barrel, a rod; its axis runs along z through ``axis``) with more sides: every edge round it wider than
    ``turn_deg`` is halved, the new corner at its ends' own distance from the axis. Sharp rims get rounder too, which
    :func:`refined` leaves straight. Edges wider than ``most_deg`` are the chords of a flat end and stay."""
    points, faces = welded(tris)
    for _ in range(rounds):
        edges = np.sort(_edges(faces).reshape(-1, 2), axis=1)
        keys, inverse = np.unique(edges, axis=0, return_inverse=True)
        out = points[:, :2] - np.asarray(axis, dtype=float)
        reach = hypot(out[:, 0], out[:, 1])
        ra, rb = reach[keys[:, 0]], reach[keys[:, 1]]
        way = out / np.maximum(reach, 1e-9)[:, None]
        cos = (way[keys[:, 0]] * way[keys[:, 1]]).sum(axis=1)
        wanted = (np.abs(ra - rb) < 0.02 * np.maximum(ra, rb)) & (cos < np.cos(np.radians(turn_deg))) & (cos > np.cos(np.radians(most_deg)))
        if not wanted.any():
            break
        middle = np.full(len(keys), -1)
        middle[wanted] = len(points) + np.arange(int(wanted.sum()))
        a, b = keys[wanted, 0], keys[wanted, 1]
        place = np.asarray(axis, dtype=float) + _unit(way[a] + way[b]) * (0.5 * (ra + rb)[wanted])[:, None]
        points = np.concatenate([points, np.column_stack([place, 0.5 * (points[a, 2] + points[b, 2])])])
        faces = _halved(points, faces, middle[inverse.reshape(-1)].reshape(-1, 3))
    return points[faces]


def refined(tris: np.ndarray, off_m: float, turn_deg: float, rounds: int = 2, crease_deg: float = 55.0, least_m: float = LEAST_EDGE_M,
            by_area: bool = False, finer: tuple[Callable[[np.ndarray], np.ndarray], float, float] | None = None) -> Skin:
    """The closed soup rounded: edges split, in ``rounds``, where the curve stands more than ``off_m`` off them or turns more than
    ``turn_deg``; none shorter than ``least_m``. ``finer`` (a place, its ``off_m`` and ``turn_deg``) gives one place one round more."""
    skin = skinned(tris, crease_deg, by_area)
    for _ in range(rounds):
        skin = _split(skin, off_m, turn_deg, least_m)
    if finer is not None:
        skin = _split(skin, finer[1], finer[2], least_m, finer[0])
    return skin


def denser(skin: Skin, where: Callable[[np.ndarray], np.ndarray], edge_m: float) -> Skin:
    """The skin with every edge inside ``where`` (its middle's place) halved until none is longer than ``edge_m``, the new corners on its
    curve: a patch the game bends needs corners to bend at."""
    for _ in range(12):
        finer = _split(skin, -1.0, 0.0, edge_m, where)
        if len(finer.faces) == len(skin.faces):
            break
        skin = finer
    return skin


__all__ = ["Skin", "denser", "face_normals", "refined", "skinned", "turned"]
