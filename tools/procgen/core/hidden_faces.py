"""Takes out the faces a source model draws twice in one plane: where faces of two pieces face the same way, lie within the flicker
gap of each other and overlap (``coplanar.flicker_hits``), the face behind loses the part the other covers; a face wholly covered
goes. Two faces in the very same plane: the larger piece's face loses, so a panel laid flush on a plate stays and the plate under
it is cut away. Triangles a piece repeats corner for corner, in the same winding, go too, and where one piece draws a surface
twice in one plane, triangulated two ways (a hatch panel the source holds twice), the copy that comes later gives way. Every new
corner is a weighted sum of its triangle's corners, so the caller carries normals and UVs over with the same weights.

Plain arithmetic only (no libm calls), so a build gives the same bits on every machine."""

from __future__ import annotations

import dataclasses
import itertools
from collections import defaultdict

import numpy as np

from .coplanar import FLICKER_GAP_M, face_gap
from .floating import parts as connected
from .geometry import Mesh

TIE_M = 1e-3  # faces nearer each other than this along their normal lie in one plane
GAP_M = FLICKER_GAP_M + 0.005  # the scan's gap and a margin: the files hold single precision, which moves a face a fraction of a mm
SLIVER_M2 = 1e-6  # a trimmed piece this small is dropped
EDGE_EPS = 1e-9  # how near a clipping line, in metres, a corner counts as on it
PASSES = 4  # how many times the scan runs over what is left
BIN_M = 0.05  # the planes' grid along the normal for finding near faces: wider than the scan's two bins of its gap
PARALLEL = 0.0011  # how far two faces' unit normals may differ, per component, and count as parallel: the scan rounds them to 0.001
NORMAL_BIN = 0.01  # the normals' grid for finding parallel faces; a normal this near a cell's edge is filed in both cells


def _side(a: np.ndarray, b: np.ndarray, p: np.ndarray) -> float:
    """How far ``p`` lies to the left of the line from ``a`` to ``b``, in metres."""
    d = b - a
    return float((d[0] * (p[1] - a[1]) - d[1] * (p[0] - a[0])) / np.sqrt(d[0] * d[0] + d[1] * d[1]))


def _split(poly: list[tuple[np.ndarray, np.ndarray]], a: np.ndarray, b: np.ndarray):  # noqa: ANN202
    """``poly`` (corners as (2D point, weights)) cut by the line through ``a`` and ``b``: its part on the left, its part on the right."""
    left: list = []
    right: list = []
    sides = [_side(a, b, p) for p, _ in poly]
    for i, (p, w) in enumerate(poly):
        q, v = poly[(i + 1) % len(poly)]
        sp, sq = sides[i], sides[(i + 1) % len(poly)]
        if sp >= -EDGE_EPS:
            left.append((p, w))
        if sp <= EDGE_EPS:
            right.append((p, w))
        if (sp > EDGE_EPS and sq < -EDGE_EPS) or (sp < -EDGE_EPS and sq > EDGE_EPS):
            t = sp / (sp - sq)
            cut = (p + t * (q - p), w + t * (v - w))
            left.append(cut)
            right.append(cut)
    return left, right


def _area(poly: list) -> float:
    if len(poly) < 3:
        return 0.0
    p = np.array([c[0] for c in poly])
    return 0.5 * float(np.sum(p[:, 0] * np.roll(p[:, 1], -1) - p[:, 1] * np.roll(p[:, 0], -1)))


def _minus(polys: list[list], cover: np.ndarray) -> list[list]:
    """``polys`` less the convex, counter-clockwise ``cover`` (2D corners): what lies outside each of its edges is kept."""
    out = []
    for poly in polys:
        rest = poly
        for e in range(len(cover)):
            rest, outside = _split(rest, cover[e], cover[(e + 1) % len(cover)])
            if _area(outside) > SLIVER_M2:
                out.append(outside)
            if _area(rest) <= SLIVER_M2:
                break
    return out


def _ccw(flat: np.ndarray) -> np.ndarray:
    turn = (flat[1, 0] - flat[0, 0]) * (flat[2, 1] - flat[0, 1]) - (flat[1, 1] - flat[0, 1]) * (flat[2, 0] - flat[0, 0])
    return flat if turn > 0.0 else flat[::-1]


def _cells(n: np.ndarray) -> list[tuple[int, int, int]]:
    """The cells of the normals' grid a unit normal is filed in: its own, and the next one over in each component it lies near."""
    options = []
    for c in n:
        q = c / NORMAL_BIN
        k = int(np.floor(q))
        near = [k]
        if q - k < PARALLEL / NORMAL_BIN:
            near.append(k - 1)
        elif k + 1 - q < PARALLEL / NORMAL_BIN:
            near.append(k + 1)
        options.append(near)
    return list(itertools.product(*options))


def overlaps(tris: np.ndarray, owner: np.ndarray, gap_m: float = GAP_M) -> list[tuple[int, int]]:
    """Each pair (i, j), i < j, of different owners' triangles that face the same way, lie parallel (``PARALLEL``), nearer each
    other than ``gap_m`` (``coplanar.face_gap``) and overlap: a superset of the pairs the flicker scan pairs
    (``coplanar.flicker_hits``), however its rounding of the normals falls."""
    return _pairs(tris, owner, gap_m, same=False)


def self_overlaps(tris: np.ndarray, owner: np.ndarray, gap_m: float = TIE_M) -> list[tuple[int, int]]:
    """Each pair (i, j), i < j, of one owner's triangles that face the same way in one plane (nearer each other than ``gap_m``) and
    overlap: a surface the source draws twice, triangulated two ways, which the renderer cannot order. Triangles that only share
    an edge do not overlap."""
    return _pairs(tris, owner, gap_m, same=True)


def _pairs(tris: np.ndarray, owner: np.ndarray, gap_m: float, same: bool) -> list[tuple[int, int]]:
    """``overlaps`` (``same`` false: pairs of different owners) or ``self_overlaps`` (``same``: pairs within one owner)."""
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    length = np.sqrt(np.einsum("ij,ij->i", n, n))
    ok = length > 1e-9
    n[ok] /= length[ok, None]
    d = np.einsum("ij,ij->i", n, tris[:, 0])
    groups: dict[tuple, list[int]] = defaultdict(list)
    for i in np.flatnonzero(ok):
        for cell in _cells(n[i]):
            groups[(*cell, int(np.floor(d[i] / BIN_M)))].append(int(i))
    lo, hi = tris.min(axis=1), tris.max(axis=1)
    first, second = [], []
    for key, members in groups.items():
        near = np.array(members + groups.get((*key[:3], key[3] + 1), []), dtype=np.int64)
        # Nothing to pair: no owner twice (``same``), or only one owner.
        if len(near) < 2 or len(np.unique(owner[near])) == (len(near) if same else 1):
            continue
        rows = np.array(members, dtype=np.int64)
        axis = int(np.argmax(hi[near].max(axis=0) - lo[near].min(axis=0)))
        rows = rows[np.argsort(lo[rows, axis], kind="stable")]
        for start in range(0, len(rows), 256):  # a block of members, along the group's widest axis, against the near faces beside it
            i = rows[start:start + 256, None]
            span = (hi[near, axis] > lo[i, axis].min() - gap_m) & (lo[near, axis] < hi[i, axis].max() + gap_m)
            beside = near[span]
            pair = (owner[beside][None] == owner[i]) & (beside[None] != i) if same else owner[beside][None] != owner[i]
            keep = (pair & (np.abs(d[beside][None] - d[i]) < BIN_M)
                    & np.all(np.abs(n[beside][None] - n[i]) < PARALLEL, axis=2)
                    & np.all(hi[beside][None] > lo[i] - gap_m, axis=2)
                    & np.all(lo[beside][None] < hi[i] + gap_m, axis=2))
            a, b = np.nonzero(keep)
            if len(a):
                first.append(i[a, 0])
                second.append(beside[b])
    if not first:
        return []
    pairs = np.unique(np.sort(np.stack([np.concatenate(first), np.concatenate(second)], axis=1), axis=1), axis=0)
    if same:
        pairs = pairs[~_hinged(tris, n, pairs)]
    pairs = pairs[(face_gap(tris, pairs[:, 0], pairs[:, 1]) < gap_m) & _apart_2d(tris, n, pairs)]
    found = []
    for i, j in pairs:
        _, u, w = _plane(tris[i])
        a = _ccw(np.stack([tris[i] @ u, tris[i] @ w], axis=1))
        b = _ccw(np.stack([tris[j] @ u, tris[j] @ w], axis=1))
        poly = [(p, np.zeros(3)) for p in a]
        for e in range(3):
            poly, _ = _split(poly, b[e], b[(e + 1) % 3])
            if len(poly) < 3:
                break
        if _area(poly) > SLIVER_M2:
            found.append((int(i), int(j)))
    return found


def _hinged(tris: np.ndarray, n: np.ndarray, pairs: np.ndarray) -> np.ndarray:
    """Which pairs share an edge, corner for corner, with their third corners on its two sides: neighbors in one surface, which
    cannot overlap (most of a piece's coplanar pairs, left out before the slower clipping)."""
    a, b = tris[pairs[:, 0]], tris[pairs[:, 1]]
    same = np.all(a[:, :, None, :] == b[:, None, :, :], axis=3)  # corner k of a is corner m of b
    edge = same.sum(axis=(1, 2)) == 2
    lone_a, lone_b = np.argmin(same.any(axis=2), axis=1), np.argmin(same.any(axis=1), axis=1)  # the corner each does not share
    rows = np.arange(len(pairs))
    e0, e1 = a[rows, (lone_a + 1) % 3], a[rows, (lone_a + 2) % 3]
    normal = n[pairs[:, 0]]
    side_a = np.einsum("ij,ij->i", np.cross(e1 - e0, a[rows, lone_a] - e0), normal)
    side_b = np.einsum("ij,ij->i", np.cross(e1 - e0, b[rows, lone_b] - e0), normal)
    return edge & (side_a * side_b < 0.0)


def _apart_2d(tris: np.ndarray, n: np.ndarray, pairs: np.ndarray) -> np.ndarray:
    """Which pairs' triangles, seen along the first one's normal, overlap by more than a hair: no edge of either parts them."""
    a, b, axis = tris[pairs[:, 0]], tris[pairs[:, 1]], n[pairs[:, 0]]
    other = np.where(np.abs(axis[:, 2:3]) < 0.9, [[0.0, 0.0, 1.0]], [[1.0, 0.0, 0.0]])
    u = np.cross(axis, other)
    u /= np.sqrt(np.einsum("ij,ij->i", u, u))[:, None]
    w = np.cross(axis, u)
    pa = np.stack([np.einsum("kcj,kj->kc", a, u), np.einsum("kcj,kj->kc", a, w)], axis=2)
    pb = np.stack([np.einsum("kcj,kj->kc", b, u), np.einsum("kcj,kj->kc", b, w)], axis=2)
    overlap = np.ones(len(pairs), dtype=bool)
    for poly in (pa, pb):
        for e in range(3):
            edge = poly[:, (e + 1) % 3] - poly[:, e]
            normal = np.stack([-edge[:, 1], edge[:, 0]], axis=1)
            normal /= np.maximum(np.sqrt(np.einsum("ij,ij->i", normal, normal)), 1e-12)[:, None]
            sa, sb = np.einsum("kcj,kj->kc", pa, normal), np.einsum("kcj,kj->kc", pb, normal)
            overlap &= (sa.max(axis=1) > sb.min(axis=1) + 1e-4) & (sb.max(axis=1) > sa.min(axis=1) + 1e-4)
    return overlap


def _plane(tri: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """A triangle's unit normal and two unit axes across its plane."""
    n = np.cross(tri[1] - tri[0], tri[2] - tri[0])
    n = n / np.sqrt(float(n @ n))
    u = np.cross(n, (0.0, 0.0, 1.0) if abs(n[2]) < 0.9 else (1.0, 0.0, 0.0))
    u = u / np.sqrt(float(u @ u))
    return n, u, np.cross(n, u)


def _repeats(tris: np.ndarray, owner: np.ndarray) -> np.ndarray:
    """Which triangles repeat an earlier one of the same piece corner for corner (to the millimetre), in the same winding."""
    keys = np.round(tris, 3)
    seen: set = set()
    out = np.zeros(len(tris), dtype=bool)
    for i, tri in enumerate(keys):
        corners = [tuple(c) for c in tri]
        r = min(range(3), key=lambda j: corners[j])
        key = (int(owner[i]), *corners[r:], *corners[:r])
        out[i] = key in seen
        seen.add(key)
    return out


def trim(tris: np.ndarray, gap_m: float = GAP_M, passes: int = PASSES) -> tuple[np.ndarray, np.ndarray, dict[str, float]]:
    """The triangles ``tris`` (n x 3 x 3) left once hidden faces are taken out: for each output triangle, its source triangle and its
    corners' weights over the source's corners (k x 3 x 3; a kept triangle's are the identity), and what was done (``repeats``,
    ``trimmed``, ``removed`` triangles, ``area_m2`` taken out). A cut can part a piece in two, whose halves may overlap: the scan runs
    again on what is left until nothing more goes."""
    tris = np.asarray(tris, dtype=float)
    source, weights, stats = _trim_once(tris, gap_m)
    changed = ~np.all(weights == np.eye(3), axis=(1, 2))
    for _ in range(passes - 1):
        if not changed.any():
            break
        now = apply(weights, tris[source])
        piece = connected(now)
        redo = np.isin(piece, piece[changed])  # only pieces a cut touched can have come apart
        again, more, step = _trim_once(now[redo], gap_m)
        if not (step["trimmed"] or step["removed"] or step["repeats"]):
            break
        rows = np.flatnonzero(redo)[again]
        keep = np.flatnonzero(~redo)
        order = np.argsort(np.concatenate([source[keep], source[rows]]), kind="stable")
        weights = np.concatenate([weights[keep], np.einsum("kij,kjm->kim", more, weights[rows])])[order]
        source = np.concatenate([source[keep], source[rows]])[order]
        changed = np.concatenate([np.zeros(len(keep), dtype=bool), ~np.all(more == np.eye(3), axis=(1, 2))])[order]
        stats = {key: stats[key] + step[key] for key in stats}
    return source, weights, stats


def _trim_once(tris: np.ndarray, gap_m: float) -> tuple[np.ndarray, np.ndarray, dict[str, float]]:
    """One pass of ``trim``."""
    owner = connected(tris) if len(tris) else np.zeros(0, dtype=int)
    repeat = _repeats(tris, owner)
    size = np.zeros(int(owner.max()) + 1 if len(owner) else 0)
    np.add.at(size, owner, 0.5 * np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1))
    covers: dict[int, list[int]] = defaultdict(list)
    for i, j in overlaps(tris, owner, gap_m):
        if repeat[i] or repeat[j]:
            continue
        axis = _plane(tris[i])[0]
        di, dj = float(tris[i, 0] @ axis), float(tris[j, 0] @ axis)
        if abs(di - dj) > TIE_M:
            loser = i if di < dj else j  # the face behind
        else:  # one plane: the larger piece gives way, the lower-numbered on a tie
            loser = i if (size[owner[i]], owner[i]) > (size[owner[j]], owner[j]) else j
        covers[loser].append(j if loser == i else i)
    for i, j in self_overlaps(tris, owner):  # a surface drawn twice in one piece: the copy that comes later gives way
        if not (repeat[i] or repeat[j]):
            covers[max(i, j)].append(min(i, j))
    source = [k for k in range(len(tris)) if not repeat[k] and k not in covers]
    weights = [np.eye(3)] * len(source)
    stats = {"repeats": float(repeat.sum()), "trimmed": 0.0, "removed": 0.0, "area_m2": 0.0}
    for k in sorted(covers):
        n, u, w = _plane(tris[k])
        flat = np.stack([tris[k] @ u, tris[k] @ w], axis=1)
        pieces = [[(flat[c], np.eye(3)[c]) for c in range(3)]]
        if _area(pieces[0]) < 0.0:
            pieces = [pieces[0][::-1]]
        before = _area(pieces[0])
        for j in sorted(set(covers[k])):
            cover = np.stack([tris[j] @ u, tris[j] @ w], axis=1)
            if (cover[1, 0] - cover[0, 0]) * (cover[2, 1] - cover[0, 1]) - (cover[1, 1] - cover[0, 1]) * (cover[2, 0] - cover[0, 0]) < 0.0:
                cover = cover[::-1]
            pieces = _minus(pieces, cover)
        after = sum(_area(p) for p in pieces)
        stats["area_m2"] += before - after
        stats["removed" if not pieces else "trimmed"] += 1.0
        for poly in pieces:
            for c in range(1, len(poly) - 1):
                corner = np.array([poly[0][1], poly[c][1], poly[c + 1][1]])
                triangle = [poly[0][0], poly[c][0], poly[c + 1][0]]
                if _area([(p, None) for p in triangle]) > SLIVER_M2:
                    source.append(k)
                    weights.append(corner)
    order = np.argsort(np.asarray(source), kind="stable")
    return np.asarray(source, dtype=np.int64)[order], np.asarray(weights).reshape(-1, 3, 3)[order], stats


def trim_mesh(mesh: Mesh, gap_m: float = GAP_M) -> Mesh:
    """``mesh`` with its hidden faces taken out (``trim``). Untouched triangles keep their shared corners, so smooth parts stay
    smooth; a trimmed triangle's pieces get corners of their own, with its material, chart and UVs."""
    tris = mesh.vertices[mesh.faces]
    source, weights, stats = trim(tris, gap_m)
    if not stats["trimmed"] and not stats["removed"] and not stats["repeats"]:
        return mesh
    kept = np.all(weights == np.eye(3), axis=(1, 2))
    new = ~kept
    corners = apply(weights[new], tris[source[new]]).reshape(-1, 3)
    base = len(mesh.vertices)
    faces = np.concatenate([mesh.faces[source[kept]], base + np.arange(len(corners)).reshape(-1, 3)])
    order = np.concatenate([source[kept], source[new]])
    normals = None
    if mesh.vertex_normal is not None:
        normals = np.concatenate([mesh.vertex_normal, apply(weights[new], mesh.vertex_normal[mesh.faces[source[new]]]).reshape(-1, 3)])
    return dataclasses.replace(
        mesh, vertices=np.concatenate([mesh.vertices, corners]), faces=faces, face_material=mesh.face_material[order],
        face_chart=mesh.face_chart[order],
        face_uv=np.concatenate([mesh.face_uv[source[kept]], apply(weights[new], mesh.face_uv[source[new]])]), vertex_normal=normals)


def apply(weights: np.ndarray, corners: np.ndarray) -> np.ndarray:
    """Per-corner values (k x 3 x m, the sources' rows) carried to the new corners: ``weights`` (k x 3 x 3) over each source's three."""
    return np.einsum("kij,kjm->kim", weights, corners)


__all__ = ["GAP_M", "PARALLEL", "SLIVER_M2", "TIE_M", "apply", "overlaps", "self_overlaps", "trim", "trim_mesh"]
