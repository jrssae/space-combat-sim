"""Flat sides redrawn in as few triangles as their rims ask for (M10-T97, Q125: the crew shuttle's triangle count).

A slab-built skin (``parts/slabs.py``) cuts every flat side into strips, one per slab and one per corner height, which the
picture does not need. Each flat side here becomes its rim: the edges no other triangle of the side covers, split where another
corner of the side lies on them, joined into loops. A corner that lies on a straight run of every side that uses it, or inside a
side, is dropped from them all, so no side keeps a corner its neighbour gave up (no new cracks). Each side is then filled again
by ear clipping, holes joined to the rim round them first. A side that does not come out the same area is left as it was.
"""

from __future__ import annotations

from collections import Counter

import numpy as np

KEY_M = 1e-5  # corners closer than this are one
ON_EDGE_M = 2e-5  # a corner this near an edge, between its ends, splits it
STRAIGHT = 1e-7  # a turn (the cross product of two unit edges) under this is no turn


def redraw(tris: np.ndarray, chart: np.ndarray) -> np.ndarray:
    """``tris`` (n, 3, 3), outward, each in flat side ``chart``: the same skin, each side filled in the fewest triangles."""
    if not len(tris):
        return tris
    keys = np.round(tris.reshape(-1, 3) / KEY_M).astype(np.int64)
    _, first, vid = np.unique(keys, axis=0, return_index=True, return_inverse=True)
    vid = vid.reshape(-1, 3)
    pos = tris.reshape(-1, 3)[first]
    sides = []
    for c in np.unique(chart):
        faces = np.flatnonzero(chart == c)
        sides.append((faces, _side(tris[faces], vid[faces], pos)))
    # A corner goes only where every side that uses it lets it go.
    keep_for: dict[int, bool] = {}
    for faces, side in sides:
        free = side[2] if side is not None else set()
        for v in np.unique(vid[faces]).tolist():
            keep_for[v] = keep_for.get(v, False) or v not in free
    out = []
    for faces, side in sides:
        filled = None if side is None else _fill(side, keep_for, pos, tris[faces])
        out.append(tris[faces] if filled is None else filled)
    return np.concatenate(out)


def _frame(tris: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]).sum(axis=0)
    n /= max(float(np.linalg.norm(n)), 1e-12)
    e1 = np.cross(n, np.eye(3)[int(np.argmin(np.abs(n)))])
    e1 /= np.linalg.norm(e1)
    return n, e1, np.cross(n, e1)


def _side(tris: np.ndarray, vid: np.ndarray, pos: np.ndarray) -> tuple[list[list[int]], dict[int, np.ndarray], set[int], np.ndarray] | None:
    """A flat side's rim loops (corner ids, the side on their left), its corners laid flat, the corners it could drop (inside it
    or on a straight run of its rim) and its normal; None when the rim does not close into simple loops."""
    n, e1, e2 = _frame(tris)
    ids = np.unique(vid)
    flat = {int(v): np.array([pos[v] @ e1, pos[v] @ e2]) for v in ids}
    pts = np.array([flat[int(v)] for v in ids])
    edges: Counter = Counter()
    for a, b, c in vid.tolist():
        pa, pb, pc = flat[a], flat[b], flat[c]
        if _cross(pb - pa, pc - pa) < 0.0:
            b, c = c, b
        for p, q in ((a, b), (b, c), (c, a)):
            for s, t in _split(p, q, flat, ids, pts):
                edges[(s, t)] += 1
    rim: dict[int, int] = {}
    for (p, q), count in edges.items():
        left = count - edges.get((q, p), 0)
        if left <= 0:
            continue
        if left > 1 or p in rim:
            return None  # a corner the rim passes twice: left as it is
        rim[p] = q
    loops, seen = [], set()
    for start in rim:
        if start in seen:
            continue
        loop, v = [], start
        while v not in seen:
            seen.add(v)
            loop.append(v)
            if v not in rim:
                return None
            v = rim[v]
        if v != start or len(loop) < 3:
            return None
        loops.append(loop)
    free = {int(v) for v in ids} - seen
    for loop in loops:
        for i, v in enumerate(loop):
            a, b = flat[v] - flat[loop[i - 1]], flat[loop[(i + 1) % len(loop)]] - flat[v]
            la, lb = float(np.linalg.norm(a)), float(np.linalg.norm(b))
            if la > 0.0 and lb > 0.0 and abs(_cross(a / la, b / lb)) < STRAIGHT and float(a @ b) > 0.0:
                free.add(v)
    return loops, flat, free, n


def _split(p: int, q: int, flat: dict[int, np.ndarray], ids: np.ndarray, pts: np.ndarray) -> list[tuple[int, int]]:
    """Edge p to q as its pieces between the side's corners that lie on it."""
    a, d = flat[p], flat[q] - flat[p]
    length2 = float(d @ d)
    if length2 <= 0.0:
        return []
    s = (pts - a) @ d / length2
    off = np.abs((pts[:, 0] - a[0]) * d[1] - (pts[:, 1] - a[1]) * d[0]) / np.sqrt(length2)
    on = np.flatnonzero((s > 1e-9) & (s < 1.0 - 1e-9) & (off < ON_EDGE_M))
    chain = [p, *[int(ids[i]) for i in on[np.argsort(s[on])]], q]
    return list(zip(chain[:-1], chain[1:], strict=True))


def _cross(a: np.ndarray, b: np.ndarray) -> float:
    return float(a[0] * b[1] - a[1] * b[0])


def _area(ring: list[int], flat: dict[int, np.ndarray]) -> float:
    p = np.array([flat[v] for v in ring])
    return 0.5 * float((p[:, 0] * np.roll(p[:, 1], -1) - p[:, 1] * np.roll(p[:, 0], -1)).sum())


def _fill(side: tuple, keep_for: dict[int, bool], pos: np.ndarray, before: np.ndarray) -> np.ndarray | None:
    """The side filled again from its rim, its dropped corners left out; None when that fails or changes its area."""
    loops, flat, _, n = side
    rings = [[v for v in loop if keep_for.get(v, True)] for loop in loops]
    if any(len(r) < 3 for r in rings):
        return None
    outers = [r for r in rings if _area(r, flat) > 0.0]
    holes = [r for r in rings if _area(r, flat) < 0.0]
    if len(outers) + len(holes) != len(rings):
        return None
    tris: list[tuple[int, int, int]] = []
    owned: dict[int, list[list[int]]] = {k: [] for k in range(len(outers))}
    for hole in holes:
        home = [k for k, outer in enumerate(outers) if _inside(flat[hole[0]], outer, flat)]
        if not home:
            return None
        owned[min(home, key=lambda k: _area(outers[k], flat))].append(hole)
    for k, outer in enumerate(outers):
        ring = list(outer)
        for hole in sorted(owned[k], key=lambda h: -max(flat[v][0] for v in h)):
            ring = _bridge(ring, hole, flat)
            if ring is None:
                return None
        clipped = _ears(ring, flat)
        if clipped is None:
            return None
        tris += clipped
    if not tris:
        return None
    out = np.array([[pos[a], pos[b], pos[c]] for a, b, c in tris])
    turned = np.cross(out[:, 1] - out[:, 0], out[:, 2] - out[:, 0]) @ n < 0.0
    out[turned] = out[turned][:, ::-1]
    area = lambda t: float(0.5 * np.linalg.norm(np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0]), axis=1).sum())  # noqa: E731
    if len(out) >= len(before) or abs(area(out) - area(before)) > 1e-3 * area(before) + 1e-5:
        return None
    return out


def _inside(p: np.ndarray, ring: list[int], flat: dict[int, np.ndarray]) -> bool:
    q = np.array([flat[v] for v in ring])
    a, b = q, np.roll(q, -1, axis=0)
    span = (a[:, 1] > p[1]) != (b[:, 1] > p[1])
    x = a[:, 0] + (p[1] - a[:, 1]) / np.where(span, b[:, 1] - a[:, 1], 1.0) * (b[:, 0] - a[:, 0])
    return bool(np.count_nonzero(span & (x > p[0])) % 2)


def _crosses(p: np.ndarray, q: np.ndarray, a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """Whether segment p-q properly crosses each segment a[i]-b[i]."""
    d1 = (b[:, 0] - a[:, 0]) * (p[1] - a[:, 1]) - (b[:, 1] - a[:, 1]) * (p[0] - a[:, 0])
    d2 = (b[:, 0] - a[:, 0]) * (q[1] - a[:, 1]) - (b[:, 1] - a[:, 1]) * (q[0] - a[:, 0])
    d3 = (q[0] - p[0]) * (a[:, 1] - p[1]) - (q[1] - p[1]) * (a[:, 0] - p[0])
    d4 = (q[0] - p[0]) * (b[:, 1] - p[1]) - (q[1] - p[1]) * (b[:, 0] - p[0])
    return (d1 * d2 < -1e-18) & (d3 * d4 < -1e-18)


def _bridge(ring: list[int], hole: list[int], flat: dict[int, np.ndarray]) -> list[int] | None:
    """The rim with a hole joined to it by a cut from the hole's rightmost corner to the nearest rim corner it can see."""
    h = max(range(len(hole)), key=lambda i: flat[hole[i]][0])
    hp = flat[hole[h]]
    every = np.array([flat[v] for v in ring + hole])
    a = np.concatenate([np.array([flat[v] for v in ring]), np.array([flat[v] for v in hole])])
    b = np.concatenate([np.roll(np.array([flat[v] for v in ring]), -1, axis=0), np.roll(np.array([flat[v] for v in hole]), -1, axis=0)])
    order = np.argsort(np.linalg.norm(every[: len(ring)] - hp, axis=1))
    for i in order.tolist():
        if _crosses(hp, flat[ring[i]], a, b).any():
            continue
        turned = hole[h:] + hole[:h]
        return ring[: i + 1] + turned + [hole[h], ring[i]] + ring[i + 1 :]
    return None


def _ears(ring: list[int], flat: dict[int, np.ndarray]) -> list[tuple[int, int, int]] | None:
    """A simple ring (the side on its left) clipped into triangles, one ear at a time."""
    ring = list(ring)
    out = []
    while len(ring) > 3:
        p = np.array([flat[v] for v in ring])
        found = False
        for i in range(len(ring)):
            j, k = (i + 1) % len(ring), (i + 2) % len(ring)
            a, b, c = p[i], p[j], p[k]
            if _cross(b - a, c - b) <= 1e-12:
                continue
            others = np.array([m for m in range(len(ring)) if m not in (i, j, k) and ring[m] not in (ring[i], ring[j], ring[k])], dtype=int)
            if len(others):
                q = p[others]
                w1 = (b[0] - a[0]) * (q[:, 1] - a[1]) - (b[1] - a[1]) * (q[:, 0] - a[0])
                w2 = (c[0] - b[0]) * (q[:, 1] - b[1]) - (c[1] - b[1]) * (q[:, 0] - b[0])
                w3 = (a[0] - c[0]) * (q[:, 1] - c[1]) - (a[1] - c[1]) * (q[:, 0] - c[0])
                if ((w1 >= -1e-12) & (w2 >= -1e-12) & (w3 >= -1e-12)).any():
                    continue
            out.append((ring[i], ring[j], ring[k]))
            ring.pop(j)
            found = True
            break
        if not found:
            return None
    if _cross(flat[ring[1]] - flat[ring[0]], flat[ring[2]] - flat[ring[1]]) > 1e-12:
        out.append((ring[0], ring[1], ring[2]))
    return out


__all__ = ["redraw"]
