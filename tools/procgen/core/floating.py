"""Parts of a drawn hull that float (M10-T68, reviews 11 and 12): the drawn hull must be one piece, every part joined to the
rest through parts that touch (:func:`groups`); :func:`floating` finds the parts that touch nothing at all.

A part is a set of triangles joined by shared corners. It floats when it cuts into no other part (no edge of either passes
through a face of the other) and no point of it comes within ``gap`` metres of any other part's surface, measured both ways
(its corners to the others' faces, the others' corners to its faces), so a box resting on the middle of a big plate touches.
"""

from __future__ import annotations

import numpy as np

CELL_M = 16.0  # the hash grid the triangles are found by
LOOK_M = 5.0  # how far round a part its neighbours are looked for (a floating part's distance is told up to this)


def _point_triangle(p: np.ndarray, t: np.ndarray) -> np.ndarray:
    """Distances from points (n, 3) to triangles (m, 3, 3): the (n, m) matrix."""
    return np.linalg.norm(p[:, None] - _closest_points(p, t), axis=-1)


def _closest_points(p: np.ndarray, t: np.ndarray) -> np.ndarray:
    """The point of each triangle (m, 3, 3) nearest each point (n, 3): (n, m, 3)."""
    a, b, c = t[:, 0][None], t[:, 1][None], t[:, 2][None]
    p = p[:, None]
    ab, ac, ap = b - a, c - a, p - a
    d1, d2 = (ab * ap).sum(-1), (ac * ap).sum(-1)
    bp, cp = p - b, p - c
    d3, d4 = (ab * bp).sum(-1), (ac * bp).sum(-1)
    d5, d6 = (ab * cp).sum(-1), (ac * cp).sum(-1)
    va, vb, vc = d3 * d6 - d5 * d4, d5 * d2 - d1 * d6, d1 * d4 - d3 * d2
    with np.errstate(divide="ignore", invalid="ignore"):
        denom = va + vb + vc
        v, w = np.where(denom != 0, vb / denom, 0.0), np.where(denom != 0, vc / denom, 0.0)
        q = a + v[..., None] * ab + w[..., None] * ac  # inside the face
        t_ab = np.clip(np.where(d1 - d3 != 0, d1 / (d1 - d3), 0.0), 0, 1)
        t_ac = np.clip(np.where(d2 - d6 != 0, d2 / (d2 - d6), 0.0), 0, 1)
        bc = c - b
        t_bc = np.clip(np.where(((d4 - d3) + (d5 - d6)) != 0, (d4 - d3) / ((d4 - d3) + (d5 - d6)), 0.0), 0, 1)
    inside = (va >= 0) & (vb >= 0) & (vc >= 0)
    best = np.where(inside, np.linalg.norm(p - q, axis=-1), np.inf)
    point = np.where(inside[..., None], q, 0.0)
    for e0, e, s in ((a, ab, t_ab), (a, ac, t_ac), (b, bc, t_bc)):  # outside it: the nearest of its edges
        on = e0 + s[..., None] * e
        d = np.linalg.norm(p - on, axis=-1)
        closer = d < best
        best = np.where(closer, d, best)
        point = np.where(closer[..., None], on, point)
    return point


def nearest_pair(a: np.ndarray, b: np.ndarray) -> tuple[float, np.ndarray, np.ndarray]:
    """The closest two points of two triangle sets (corners of one to faces of the other, both ways): distance, on a, on b."""
    best = (np.inf, None, None)
    for src, dst, flip in ((a, b, False), (b, a, True)):
        pts = np.unique(src.reshape(-1, 3), axis=0)
        for s in range(0, len(pts), 256):
            for u in range(0, len(dst), 2048):
                q = _closest_points(pts[s:s + 256], dst[u:u + 2048])
                d = np.linalg.norm(pts[s:s + 256][:, None] - q, axis=-1)
                i, j = np.unravel_index(int(np.argmin(d)), d.shape)
                if d[i, j] < best[0]:
                    p0, p1 = pts[s + i], q[i, j]
                    best = (float(d[i, j]), p1, p0) if flip else (float(d[i, j]), p0, p1)
    return best


def _within(points: np.ndarray, tris: np.ndarray, gap: float, chunk: int = 256) -> float | None:
    """How near a point comes to some triangle, if one comes within ``gap``; each chunk of points looks only at the triangles near it."""
    if not len(points) or not len(tris):
        return None
    lo_t, hi_t = tris.min(1), tris.max(1)
    for s in range(0, len(points), chunk):
        p = points[s:s + chunk]
        lo, hi = p.min(0) - gap, p.max(0) + gap
        t = tris[np.all(hi_t >= lo, axis=1) & np.all(lo_t <= hi, axis=1)]
        for u in range(0, len(t), 2048):
            d = float(_point_triangle(p, t[u:u + 2048]).min())
            if d <= gap:
                return d
    return None


def _nearest(points: np.ndarray, tris: np.ndarray, gap: float, chunk: int = 256) -> float:
    """The nearest any point comes to any triangle: quick when one comes within ``gap``, exact otherwise."""
    if not len(points) or not len(tris):
        return np.inf
    if (near := _within(points, tris, gap, chunk)) is not None:
        return near
    return min(float(_point_triangle(points[s:s + chunk], tris[u:u + 2048]).min())
               for s in range(0, len(points), chunk) for u in range(0, len(tris), 2048))


def _crosses(tris_a: np.ndarray, tris_b: np.ndarray, chunk: int = 2048) -> bool:
    """Whether any edge of ``tris_a`` passes through a face of ``tris_b`` (two surfaces cutting into each other touch even when
    no corner of either lies near the other)."""
    if not len(tris_a) or not len(tris_b):
        return False
    e0 = np.concatenate([tris_a[:, 0], tris_a[:, 1], tris_a[:, 2]])
    e1 = np.concatenate([tris_a[:, 1], tris_a[:, 2], tris_a[:, 0]])
    lo_e, hi_e = np.minimum(e0, e1), np.maximum(e0, e1)
    lo_t, hi_t = tris_b.min(1), tris_b.max(1)
    for s in range(0, len(tris_b), chunk):
        t = tris_b[s:s + chunk]
        near = np.all(hi_e[:, None] >= lo_t[None, s:s + chunk], axis=2) & np.all(lo_e[:, None] <= hi_t[None, s:s + chunk], axis=2)
        i, j = np.nonzero(near)
        if not len(i):
            continue
        o, d = e0[i], e1[i] - e0[i]
        a, b, c = t[j, 0], t[j, 1], t[j, 2]
        ab, ac = b - a, c - a
        h = np.cross(d, ac)
        det = (ab * h).sum(1)
        ok = np.abs(det) > 1e-12
        f = np.where(ok, 1.0 / np.where(ok, det, 1.0), 0.0)
        sv = o - a
        u = f * (sv * h).sum(1)
        q = np.cross(sv, ab)
        v = f * (d * q).sum(1)
        w = f * (ac * q).sum(1)
        if np.any(ok & (u >= 0) & (v >= 0) & (u + v <= 1) & (w >= 0) & (w <= 1)):
            return True
    return False


def parts(tris: np.ndarray) -> np.ndarray:
    """Which connected part each triangle belongs to (triangles sharing a corner, to the millimetre)."""
    keys = np.unique(tris.reshape(-1, 3).round(3), axis=0, return_inverse=True)[1].reshape(-1, 3)
    parent = np.arange(int(keys.max()) + 1)

    def find(i: int) -> int:
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    for a, b, c in keys:
        ra = find(int(a))
        parent[find(int(b))] = ra
        parent[find(int(c))] = ra
    root = np.array([find(int(k[0])) for k in keys])
    return np.unique(root, return_inverse=True)[1]


def floating(tris: np.ndarray, gap: float = 0.05) -> list[tuple[int, float, np.ndarray, np.ndarray]]:
    """The parts no closer than ``gap`` to the rest of the mesh: (part, its distance to the rest, its box's low and high corners),
    farthest first."""
    label = parts(tris)
    lo_t, hi_t = tris.min(1), tris.max(1)
    cell = {}
    for i, k in enumerate(map(tuple, np.floor(0.5 * (lo_t + hi_t) / CELL_M).astype(int).tolist())):
        cell.setdefault(k, []).append(i)
    big = np.flatnonzero((hi_t - lo_t).max(1) > CELL_M)
    out = []
    for part in range(int(label.max()) + 1):
        mine = np.flatnonzero(label == part)
        lo, hi = lo_t[mine].min(0) - LOOK_M, hi_t[mine].max(0) + LOOK_M
        a, b = np.floor((lo - CELL_M) / CELL_M).astype(int), np.floor((hi + CELL_M) / CELL_M).astype(int)
        cand = [big] + [np.asarray(cell[(x, y, z)]) for x in range(a[0], b[0] + 1) for y in range(a[1], b[1] + 1)
                        for z in range(a[2], b[2] + 1) if (x, y, z) in cell]
        near = np.unique(np.concatenate(cand))
        near = near[(label[near] != part) & np.all(hi_t[near] >= lo, axis=1) & np.all(lo_t[near] <= hi, axis=1)]
        if not len(near):
            out.append((part, np.inf, lo + LOOK_M, hi - LOOK_M))
            continue
        own = np.unique(tris[mine].reshape(-1, 3), axis=0)
        others = np.unique(tris[near].reshape(-1, 3), axis=0)
        others = others[np.all((others >= lo) & (others <= hi), axis=1)]
        if _crosses(tris[mine], tris[near]) or _crosses(tris[near], tris[mine]):
            continue
        d = min(_nearest(own, tris[near], gap), _nearest(others, tris[mine], gap))
        if d > gap:
            out.append((part, d, lo + LOOK_M, hi - LOOK_M))
    return sorted(out, key=lambda r: -r[1])


def _touch(a: np.ndarray, b: np.ndarray, gap: float) -> bool:
    """Whether two triangle sets touch: one cuts into the other, or comes within ``gap`` of it."""
    if _crosses(a, b) or _crosses(b, a):
        return True
    pa, pb = np.unique(a.reshape(-1, 3), axis=0), np.unique(b.reshape(-1, 3), axis=0)
    return _within(pa, b, gap) is not None or _within(pb, a, gap) is not None


def groups(tris: np.ndarray, gap: float = 0.05) -> np.ndarray:
    """Which group each part belongs to (review 12): parts that touch, and the parts those touch, are one group, so a hull
    is whole only when every part ends up in one. Returns the group of each part, the largest group 0."""
    label = parts(tris)
    n = int(label.max()) + 1
    lo_p = np.array([tris[label == k].reshape(-1, 3).min(0) for k in range(n)]) - gap
    hi_p = np.array([tris[label == k].reshape(-1, 3).max(0) for k in range(n)]) + gap
    own = [np.flatnonzero(label == k) for k in range(n)]
    parent = np.arange(n)

    def find(i: int) -> int:
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    order = np.argsort([len(o) for o in own])  # small parts first: the big shells join everything early
    for k in order:
        near = np.flatnonzero(np.all(hi_p >= lo_p[k], axis=1) & np.all(lo_p <= hi_p[k], axis=1))
        for j in near:
            if j == k or find(int(j)) == find(int(k)):
                continue
            box_lo, box_hi = np.maximum(lo_p[k], lo_p[j]), np.minimum(hi_p[k], hi_p[j])  # only where the two boxes meet
            a, b = tris[own[k]], tris[own[j]]
            a = a[np.all(a.max(1) >= box_lo, axis=1) & np.all(a.min(1) <= box_hi, axis=1)]
            b = b[np.all(b.max(1) >= box_lo, axis=1) & np.all(b.min(1) <= box_hi, axis=1)]
            if len(a) and len(b) and _touch(a, b, gap):
                parent[find(int(j))] = find(int(k))
    root = np.array([find(k) for k in range(n)])
    roots, inverse = np.unique(root, return_inverse=True)
    size = np.bincount(inverse, weights=[len(o) for o in own])  # a group's triangles
    rank = np.argsort(-size, kind="stable")  # the largest group first
    return np.argsort(rank)[inverse]


def point_distance(point: np.ndarray, tris: np.ndarray) -> float:
    """How far a point stands from the nearest of some triangles."""
    p = np.asarray(point, dtype=float)
    return min(float(np.linalg.norm(_closest_points(p[None], tris[k:k + 65536]) - p, axis=-1).min()) for k in range(0, len(tris), 65536))


def touching(tris_a: np.ndarray, tris_b: np.ndarray, gap: float = 0.05) -> bool:
    """Whether two triangle sets touch as :func:`groups` joins parts: a corner within ``gap`` of the other's faces, or the two
    surfaces cutting into each other, looked for only where their boxes meet."""
    lo = np.maximum(tris_a.reshape(-1, 3).min(0), tris_b.reshape(-1, 3).min(0)) - gap
    hi = np.minimum(tris_a.reshape(-1, 3).max(0), tris_b.reshape(-1, 3).max(0)) + gap
    if np.any(lo > hi):
        return False
    a = tris_a[np.all(tris_a.max(1) >= lo, axis=1) & np.all(tris_a.min(1) <= hi, axis=1)]
    b = tris_b[np.all(tris_b.max(1) >= lo, axis=1) & np.all(tris_b.min(1) <= hi, axis=1)]
    return bool(len(a) and len(b) and _touch(a, b, gap))


def loose_groups(tris: np.ndarray, gap: float = 0.05) -> list[tuple[float, np.ndarray, np.ndarray, int]]:
    """Every group but the largest (the hull): (its distance to the hull, its box's corners, its triangle count)."""
    label = parts(tris)
    group = groups(tris, gap)[label]
    hull = tris[group == 0]
    out = []
    for g in range(1, int(group.max()) + 1):
        mine = tris[group == g]
        lo, hi = mine.reshape(-1, 3).min(0), mine.reshape(-1, 3).max(0)
        near = hull[np.all(hull.max(1) >= lo - LOOK_M, axis=1) & np.all(hull.min(1) <= hi + LOOK_M, axis=1)]
        d = nearest_pair(mine, near)[0] if len(near) else np.inf
        out.append((d, lo, hi, len(mine)))
    return sorted(out, key=lambda r: -r[0])


__all__ = ["floating", "groups", "loose_groups", "nearest_pair", "parts", "point_distance", "touching"]
