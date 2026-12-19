"""Finds faces of different parts that lie in one plane, face the same way and overlap: the renderer cannot tell which is in
front, so they flicker (z-fighting; M10-T67, the Nova's bay mouth). Used by the tests to keep a region of a hull free of them."""

from __future__ import annotations

import dataclasses
from collections import defaultdict
from collections.abc import Collection, Iterable, Sequence

import numpy as np

from .geometry import Mesh

PLANE_TOL_M = 0.01  # faces closer than this to one plane count as sharing it
NORMAL_DECIMALS = 3


def _clip(poly: list[np.ndarray], a: np.ndarray, b: np.ndarray) -> list[np.ndarray]:
    """``poly`` cut to the left of the line through ``a`` and ``b``."""
    def side(p: np.ndarray) -> float:
        return float((b[0] - a[0]) * (p[1] - a[1]) - (b[1] - a[1]) * (p[0] - a[0]))
    out: list[np.ndarray] = []
    for i, p in enumerate(poly):
        q = poly[(i + 1) % len(poly)]
        sp, sq = side(p), side(q)
        if sp >= 0.0:
            out.append(p)
        if (sp >= 0.0) != (sq >= 0.0):
            out.append(p + sp / (sp - sq) * (q - p))
    return out


def _area(poly: list[np.ndarray]) -> float:
    if len(poly) < 3:
        return 0.0
    p = np.asarray(poly)
    return 0.5 * abs(float(np.sum(p[:, 0] * np.roll(p[:, 1], -1) - p[:, 1] * np.roll(p[:, 0], -1))))


def _ccw(t: list[np.ndarray]) -> list[np.ndarray]:
    turn = (t[1] - t[0])[0] * (t[2] - t[0])[1] - (t[1] - t[0])[1] * (t[2] - t[0])[0]
    return t if turn > 0.0 else t[::-1]


SET_BACK_M = 0.1  # how far a part sitting flush on another's face is set back from it: clear of the depth buffer's reach


def _shared(parts: list[tuple[str, Mesh]], lo: np.ndarray, hi: np.ndarray, min_area_m2: float, among: Collection[str] | None = None):  # noqa: ANN202
    """Each overlap of two parts' same-facing faces in one plane: (the pair, the plane's normal and offset, each part's face
    area in that plane, the area they overlap by), among the faces whose bounds reach into the box ``lo`` to ``hi`` (and in
    planes one of ``among`` has a face in, if given)."""
    tris: list[tuple[str, np.ndarray]] = []
    for name, mesh in parts:
        v = mesh.vertices[mesh.faces]
        inside = np.all((v.max(axis=1) >= lo) & (v.min(axis=1) <= hi), axis=1)
        tris += [(name, t) for t in v[inside]]
    groups: dict[tuple, list[int]] = defaultdict(list)
    for i, (_, t) in enumerate(tris):
        n = np.cross(t[1] - t[0], t[2] - t[0])
        length = float(np.linalg.norm(n))
        if length < 1e-9:
            continue
        n /= length
        groups[(*np.round(n, NORMAL_DECIMALS), round(float(n @ t[0]) / PLANE_TOL_M))].append(i)
    for key, members in groups.items():
        names = {tris[i][0] for i in members}
        if len(names) < 2 or (among is not None and not names & set(among)):
            continue
        n = np.asarray(key[:3], dtype=float)
        u = np.cross(n, (0.0, 0.0, 1.0) if abs(n[2]) < 0.9 else (1.0, 0.0, 0.0))
        u /= np.linalg.norm(u)
        w = np.cross(n, u)
        flat = {i: _ccw([np.array([p @ u, p @ w]) for p in tris[i][1]]) for i in members}
        areas: dict[str, float] = defaultdict(float)
        for i in members:
            areas[tris[i][0]] += _area(flat[i])
        found: dict[tuple[str, str], float] = defaultdict(float)
        for k, i in enumerate(members):
            for j in members[k + 1:]:
                if tris[i][0] == tris[j][0]:
                    continue
                poly = list(flat[i])
                for e in range(3):
                    poly = _clip(poly, flat[j][e], flat[j][(e + 1) % 3])
                    if not poly:
                        break
                found[tuple(sorted((tris[i][0], tris[j][0])))] += _area(poly)  # type: ignore[index]
        for pair, area in found.items():
            if area > min_area_m2:
                yield pair, n, key[3] * PLANE_TOL_M, areas, area


def coplanar_overlaps(parts: Iterable[tuple[str, Mesh]], lo: Sequence[float], hi: Sequence[float], min_area_m2: float = 0.05) -> dict[tuple[str, str], float]:
    """The pairs of parts with same-facing faces sharing a plane and overlapping by more than ``min_area_m2`` (the area they
    overlap by), among the faces whose bounds reach into the box ``lo`` to ``hi``."""
    out: dict[tuple[str, str], float] = defaultdict(float)
    for pair, _, _, _, area in _shared(list(parts), np.asarray(lo, dtype=float), np.asarray(hi, dtype=float), min_area_m2):
        out[pair] += area
    return dict(out)


def flush_planes(parts: Iterable[tuple[str, Mesh]], min_area_m2: float = 0.05, among: Collection[str] | None = None) -> dict[str, list[tuple[np.ndarray, float]]]:
    """For each part that sits flush on another's face, the planes (normal, offset) it should be set back from: of each
    overlapping pair, the part with less face in that plane (the fitting on the plate), so the bigger face stays where it was.
    ``among`` limits the search to the planes those parts have faces in."""
    out: dict[str, list[tuple[np.ndarray, float]]] = defaultdict(list)
    big = np.full(3, 1e9)
    for (a, b), n, d, areas, _ in _shared(list(parts), -big, big, min_area_m2, among):
        name = a if (areas[a], a) < (areas[b], b) else b
        if not any(np.allclose(n, m) and abs(d - e) < PLANE_TOL_M for m, e in out[name]):
            out[name].append((n, d))
    return dict(out)


def set_back(mesh: Mesh, planes: Sequence[tuple[np.ndarray, float]], depth_m: float = SET_BACK_M) -> Mesh:
    """``mesh`` with its vertices on each of ``planes`` moved ``depth_m`` in behind it, so its faces there no longer share
    the plane. A part too thin to lose that much keeps the plane."""
    v = mesh.vertices.copy()
    for n, d in planes:
        along = mesh.vertices @ n
        if float(along.max() - along.min()) < 4.0 * depth_m:
            continue
        on = np.abs(along - d) < PLANE_TOL_M
        v[on] -= depth_m * n
    return dataclasses.replace(mesh, vertices=v)


FLICKER_GAP_M = 0.02  # faces this close and parallel fight in the depth buffer at a capital's viewing distances


@dataclasses.dataclass(frozen=True)
class FlickerHit:
    """Two parts whose same-facing faces lie within the gap of each other and overlap: by ``area`` m2, about ``at``."""

    first: str
    second: str
    area: float
    at: tuple[float, float, float]
    normal: tuple[float, float, float]


def face_gap(tri: np.ndarray, i: np.ndarray, j: np.ndarray) -> np.ndarray:
    """How far apart each pair of nearly parallel triangles ``i``, ``j`` lies: the smaller one's middle off the larger one's plane.
    Measured where they are, not as the difference of their planes' offsets from the origin, which two normals a hair apart turn
    into centimeters a few kilometers out."""
    n = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
    size = np.einsum("ij,ij->i", n, n)
    big = np.where(size[i] >= size[j], i, j)
    small = np.where(size[i] >= size[j], j, i)
    nb = n[big] / np.sqrt(np.maximum(size[big], 1e-30))[:, None]
    return np.abs(np.einsum("ij,ij->i", nb, tri[small].mean(axis=1) - tri[big][:, 0]))


def _fights(tri: np.ndarray, owner: np.ndarray, gap_m: float, measured: bool = False):  # noqa: ANN202
    """Each overlap of two owners' same-facing, parallel triangles nearer than ``gap_m``: (triangle i, triangle j, owner i, owner
    j, the plane's normal, the shared area, the shared patch's centre). ``measured``: the gap is taken where the faces are
    (:func:`face_gap`), not as the difference of their planes' offsets from the origin."""
    n = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
    length = np.linalg.norm(n, axis=1)
    ok = length > 1e-9
    n[ok] /= length[ok, None]
    d = np.einsum("ij,ij->i", n, tri[:, 0])
    middle = tri.mean(axis=1)
    groups: dict[tuple, list[int]] = defaultdict(list)
    for i in np.flatnonzero(ok):
        groups[(*np.round(n[i], NORMAL_DECIMALS), int(np.floor(d[i] / gap_m)))].append(int(i))
    for key, members in groups.items():
        near = np.array(members + groups.get((*key[:3], key[3] + 1), []), dtype=np.int64)  # a plane just over the bin's edge
        if len(np.unique(owner[near])) < 2:
            continue
        axis = np.asarray(key[:3], dtype=float)
        u = np.cross(axis, (0.0, 0.0, 1.0) if abs(axis[2]) < 0.9 else (1.0, 0.0, 0.0))
        u /= np.linalg.norm(u)
        w = np.cross(axis, u)
        flat = np.stack([tri[near] @ u, tri[near] @ w], axis=2)
        lo, hi = flat.min(axis=1), flat.max(axis=1)
        m = len(members)
        order = np.argsort(lo[:m, 0], kind="stable")
        first, second = [], []
        for start in range(0, m, 256):  # a block of members against the near faces beside it, all at once
            rows = order[start:start + 256]
            cols = np.flatnonzero((hi[:, 0] > lo[rows, 0].min()) & (lo[:, 0] < hi[rows, 0].max()))
            i, j = near[rows][:, None], near[cols][None]
            keep = ((owner[i] != owner[j]) & ~((j <= i) & (cols[None] < m))
                    & np.all(hi[rows][:, None] > lo[cols][None], axis=2) & np.all(hi[cols][None] > lo[rows][:, None], axis=2))
            a, b = np.nonzero(keep)
            if not len(a):
                continue
            ia, jb = near[rows[a]], near[cols[b]]
            if measured:
                big = np.where(length[ia] >= length[jb], ia, jb)
                small = np.where(length[ia] >= length[jb], jb, ia)
                v = middle[small] - tri[big, 0]
                gap = np.abs(n[big, 0] * v[:, 0] + n[big, 1] * v[:, 1] + n[big, 2] * v[:, 2])
            else:
                gap = np.abs(d[ia] - d[jb])
            close = gap < gap_m
            first.append(rows[a][close])
            second.append(cols[b][close])
        if not first:
            continue
        pi, pj = np.concatenate(first), np.concatenate(second)
        for x in np.lexsort((pj, pi)):  # member by member, as the faces were filed
            i, j = int(near[pi[x]]), int(near[pj[x]])
            poly = _ccw(list(flat[pi[x]]))
            other = _ccw(list(flat[pj[x]]))
            for e in range(3):
                poly = _clip(poly, other[e], other[(e + 1) % 3])
                if not poly:
                    break
            shared = _area(poly)
            if shared > 1e-6:
                mid = np.mean(poly, axis=0)
                yield i, j, owner[i], owner[j], axis, shared, mid[0] * u + mid[1] * w + 0.5 * (d[i] + d[j]) * axis


def flicker_hits(parts: Iterable[tuple[str, Mesh]], gap_m: float = FLICKER_GAP_M, min_area_m2: float = 0.05, pieces: bool = False) -> list[FlickerHit]:
    """Every pair of parts with faces that could z-fight (M10-T68): facing the same way, parallel, nearer each other than
    ``gap_m`` and overlapping by more than ``min_area_m2`` in all, worst first. Unlike :func:`coplanar_overlaps` it catches two
    planes a little apart, not only one shared plane, and says where. With ``pieces`` each part is split into its connected
    pieces (``<part>#<k>``), so fittings merged into one part are checked against each other too."""
    from .floating import parts as connected  # noqa: PLC0415

    names: list[str] = []
    corners: list[np.ndarray] = []
    for name, mesh in parts:
        v = mesh.vertices[mesh.faces]
        if pieces and len(v):
            names += [f"{name}#{k}" for k in connected(v)]
        else:
            names += [name] * len(v)
        corners.append(v)
    if not corners:
        return []
    area: dict[tuple[str, str], float] = defaultdict(float)
    centre: dict[tuple[str, str], np.ndarray] = defaultdict(lambda: np.zeros(3))
    normal: dict[tuple[str, str], np.ndarray] = {}
    for _, _, a, b, axis, shared, mid in _fights(np.concatenate(corners), np.asarray(names), gap_m, measured=True):
        pair = tuple(sorted((str(a), str(b))))
        area[pair] += shared
        centre[pair] += shared * mid
        normal[pair] = axis
    hits = [FlickerHit(a, b, round(s, 3), tuple(round(float(c), 2) for c in centre[(a, b)] / s), tuple(float(c) for c in normal[(a, b)]))
            for (a, b), s in area.items() if s > min_area_m2]
    return sorted(hits, key=lambda h: -h.area)


FLICKER_STEP_M = 0.03  # how far a fighting face is moved off: back into a thick piece, proud of a thin one; clear of the 2 cm gap


def separate_pieces(pieces: Sequence[np.ndarray], gap_m: float = FLICKER_GAP_M, min_area_m2: float = 0.05, rounds: int = 10) -> list[np.ndarray]:
    """``pieces`` (triangles ``(k, 3, 3)`` each) with no two left to z-fight (M10-T68): of each pair whose faces
    :func:`flicker_hits` would list, the smaller piece's fighting faces are set ``FLICKER_STEP_M`` back, or, when the piece is
    too thin to lose that much, as far proud. A face's corners move wherever the piece has a corner there, so it stays closed.
    Repeated while any pair still fights (a row of overlapping blocks gives way one by one)."""
    out = [np.asarray(p, dtype=float).copy() for p in pieces]
    if len(out) < 2:
        return out
    sizes = [float(np.linalg.norm(np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]), axis=1).sum()) for p in out]
    for _ in range(rounds):
        tri = np.concatenate(out)
        owner = np.concatenate([np.full(len(p), k) for k, p in enumerate(out)])
        found: dict[tuple[int, int, tuple], list] = {}
        for i, j, a, b, axis, shared, _ in _fights(tri, owner, gap_m):
            entry = found.setdefault((int(a), int(b), tuple(np.round(axis, NORMAL_DECIMALS))), [0.0, axis, set(), set()])
            entry[0] += shared
            entry[2].add(int(i))
            entry[3].add(int(j))
        total: dict[tuple[int, int], float] = defaultdict(float)  # a pair's overlap over all its planes, as flicker_hits counts it
        for (a, b, _), entry in found.items():
            total[(a, b)] += entry[0]
        moves: dict[int, list[tuple[np.ndarray, np.ndarray]]] = defaultdict(list)
        for (a, b, _), (_, axis, faces_a, faces_b) in found.items():
            if total[(a, b)] <= min_area_m2:
                continue
            small, faces = (a, faces_a) if (sizes[a], a) < (sizes[b], b) else (b, faces_b)
            along = out[small].reshape(-1, 3) @ axis
            step = -FLICKER_STEP_M if float(along.max() - along.min()) >= 4.0 * FLICKER_STEP_M else FLICKER_STEP_M
            moves[small].append((step * axis, tri[sorted(faces)].reshape(-1, 3)))
        if not moves:
            break
        for k, shifts in moves.items():
            v = out[k].reshape(-1, 3)
            keys = np.round(v, 4)
            delta = np.zeros_like(v)
            for shift, corners in shifts:
                at = {tuple(c) for c in np.round(corners, 4)}
                hit = np.array([tuple(c) in at for c in keys])
                delta[hit & ~np.any(delta != 0.0, axis=1)] = shift  # a corner moves once a round
            out[k] = (v + delta).reshape(-1, 3, 3)
    return out


def separate_meshes(meshes: Sequence[Mesh], gap_m: float = FLICKER_GAP_M, min_area_m2: float = 0.05) -> list[Mesh]:
    """``meshes`` with their connected pieces kept from z-fighting each other and across meshes (:func:`separate_pieces`)."""
    from .floating import parts as connected  # noqa: PLC0415

    tris = [m.vertices[m.faces] for m in meshes]
    labels = [connected(t) if len(t) else np.zeros(0, dtype=int) for t in tris]
    pieces, where = [], []
    for k, (t, lab) in enumerate(zip(tris, labels, strict=True)):
        for p in range(int(lab.max()) + 1 if len(lab) else 0):
            pieces.append(t[lab == p])
            where.append((k, p))
    moved = separate_pieces(pieces, gap_m, min_area_m2)
    out = list(meshes)
    changed: dict[int, np.ndarray] = {}
    for (k, p), piece, before in zip(where, moved, pieces, strict=True):
        if np.array_equal(piece, before):
            continue
        v = changed.setdefault(k, meshes[k].vertices.copy())
        v[meshes[k].faces[labels[k] == p]] = piece
    for k, v in changed.items():
        out[k] = dataclasses.replace(meshes[k], vertices=v)
    return out


__all__ = ["FLICKER_GAP_M", "FLICKER_STEP_M", "SET_BACK_M", "FlickerHit", "face_gap", "coplanar_overlaps", "flicker_hits", "flush_planes", "separate_meshes", "separate_pieces", "set_back"]
