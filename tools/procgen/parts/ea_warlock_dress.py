"""Plating for the Warlock's blank walls: every big plate that wears no diamonds is laid out in bays, a rib between them, and holds
access panels, ribs, louvers, cabins, hatches and lines of the Omega's sizes; and each gap between two armor plates is clamped.

A wall is read off the hull's own faces: a plate's outline is drawn on a grid in its plane, and a fitting goes only where all of its foot
lies on the plate, clear of what is there already.
"""

from __future__ import annotations

import numpy as np

from .ea_warlock_kit import Kit, Place, place, slab

CELL_M = 1.0
EDGE_M = 2.0  # a fitting stays this far off its plate's edge, clear of the dark rim drawn there
MIN_M2 = 600.0
BAY_M, JOINT_AT = 28.96, 650.4  # a bay along the ship: a quarter of the armor plates' pitch, and one of their joints
ROW_M = 19.0  # and across
SHARE = 0.68  # of the bays hold something


class Wall:
    """One plate as a grid of cells in its plane, true where a fitting may stand."""

    def __init__(self, tris: np.ndarray, normal: np.ndarray, taken: np.ndarray) -> None:
        along = np.array([0.0, 0.0, 1.0]) if abs(normal[2]) < 0.8 else np.array([1.0, 0.0, 0.0])
        frame = place(tris.reshape(-1, 3).mean(axis=0), normal, along)
        flat = np.stack([(tris - frame.at) @ frame.along, (tris - frame.at) @ frame.across], axis=-1)
        self.low = flat.reshape(-1, 2).min(axis=0)
        size = np.maximum(np.ceil((flat.reshape(-1, 2).max(axis=0) - self.low) / CELL_M).astype(int), 1)
        self.frame, self.size = frame, size
        self.free = np.zeros(tuple(size), dtype=bool)
        for t in flat:
            self._draw(t, True)
        for _ in range(int(EDGE_M / CELL_M)):
            f = np.pad(self.free, 1)
            self.free = f[1:-1, 1:-1] & f[2:, 1:-1] & f[:-2, 1:-1] & f[1:-1, 2:] & f[1:-1, :-2]
        near = np.abs((taken - frame.at) @ frame.out)  # (n, corners): what other fittings stand here
        for box in taken[(near.min(axis=1) < 1.0)]:
            q = np.stack([(box - frame.at) @ frame.along, (box - frame.at) @ frame.across], axis=-1)
            a, b = np.floor((q.min(axis=0) - 1.0 - self.low) / CELL_M).astype(int), np.ceil((q.max(axis=0) + 1.0 - self.low) / CELL_M).astype(int)
            a, b = np.maximum(a, 0), np.maximum(b, 0)
            self.free[a[0]:b[0], a[1]:b[1]] = False

    def _draw(self, t: np.ndarray, value: bool) -> None:
        lo = np.maximum(np.floor((t.min(axis=0) - self.low) / CELL_M).astype(int), 0)
        hi = np.minimum(np.ceil((t.max(axis=0) - self.low) / CELL_M).astype(int) + 1, self.size)
        if (hi <= lo).any():
            return
        x, y = np.meshgrid(self.low[0] + (np.arange(lo[0], hi[0]) + 0.5) * CELL_M, self.low[1] + (np.arange(lo[1], hi[1]) + 0.5) * CELL_M, indexing="ij")
        a, b, c = t
        side = lambda p, q: (q[0] - p[0]) * (y - p[1]) - (q[1] - p[1]) * (x - p[0])  # noqa: E731
        s = np.stack([side(a, b), side(b, c), side(c, a)])
        self.free[lo[0]:hi[0], lo[1]:hi[1]][(s >= -1e-6).all(axis=0) | (s <= 1e-6).all(axis=0)] = value

    def take(self, i: int, j: int, a: int, b: int) -> bool:
        """Claims cells ``a`` by ``b`` from ``(i, j)``, with a cell to spare round them, if all are free."""
        if i < 0 or j < 0 or i + a > self.size[0] or j + b > self.size[1] or not self.free[i:i + a, j:j + b].all():
            return False
        self.free[max(i - 1, 0):i + a + 1, max(j - 1, 0):j + b + 1] = False
        return True

    def at(self, i: int, j: int, a: int, b: int) -> Place:
        return self.frame.moved(float(self.low[0] + (i + 0.5 * a) * CELL_M), 0.0, float(self.low[1] + (j + 0.5 * b) * CELL_M))


def _hash(*key: int) -> np.random.Generator:
    return np.random.Generator(np.random.PCG64(np.random.SeedSequence([abs(int(k)) for k in key])))


def _motif(kit: Kit, p: Place, a: int, b: int, rng: np.random.Generator) -> None:
    """What one bay of a wall holds, in its clear ``a`` by ``b`` meters."""
    kind = float(rng.random())
    tone = "hull_panel" if rng.random() < 0.6 else "fitting"
    if kind < 0.26:  # an access panel with a smaller one on it
        kit.add(slab(p, a, b, 0.6, tone, bevel=0.25))
        if min(a, b) > 5:
            off = 0.18 * a * (1.0 if rng.random() < 0.5 else -1.0)
            kit.add(slab(p.moved(off, 0.6), 0.42 * a, 0.5 * b, 0.5, "fitting"))
    elif kind < 0.40:  # a stack of long ribs
        n = min(5, max(2, int(b // 2.6)))
        kit.add(*[slab(p.moved(0.0, 0.0, (k - 0.5 * (n - 1)) * b / n), a, 1.0, 0.8, "fitting") for k in range(n)])
    elif kind < 0.50 and a >= 10 and b >= 6:
        kit.louver(p, min(a, 14.0), min(b, 9.0), pitch=2.2)
    elif kind < 0.60:  # a row or two of cabins
        kit.add(slab(p, a, min(b, 5.6), 0.35, "hull_panel"))
        kit.windows(p.moved(0.0, 0.35), a - 2.0, int(rng.integers(1 << 30)), pitch=3.1, rows=2 if b >= 5 else 1, lit=0.62)
    elif kind < 0.68 and min(a, b) >= 9:
        kit.hatch(p, 3.6)
        for k in (-1.0, 1.0):
            kit.add(slab(p.moved(k * 0.36 * a), 0.18 * a, 0.55 * b, 0.7, tone))
    elif kind < 0.84:  # two boxes and the line between them
        c = float(rng.uniform(-0.2, 0.2)) * b
        kit.add(slab(p.moved(-0.34 * a, 0.0, c), 0.28 * a, 0.5 * b, 1.3, "fitting", bevel=0.3), slab(p.moved(0.36 * a, 0.0, c), 0.2 * a, 0.36 * b, 0.9, "steel"))
        kit.line([p.point(-0.2 * a, 0.7, c), p.point(0.27 * a, 0.7, c)], 0.45, "steel", None, 0.0, 5)
    else:  # three plates of a size
        for k in (-1.0, 0.0, 1.0):
            kit.add(slab(p.moved(k * 0.34 * a), 0.3 * a, b, 0.5, tone))


def _dressed(kit: Kit, wall: Wall) -> None:
    """Lays a wall out in bays: a rib at every other of the armor's joints, and between them one motif to a bay or none."""
    along, low, size, frame = wall.frame.along, wall.low, wall.size, wall.frame
    first = float(frame.at @ along) + low[0]  # the station of the grid's first column
    across = np.abs(frame.across)
    rows = max(1, int(round(size[1] * CELL_M / ROW_M)))
    high = size[1] * CELL_M / rows
    start = int(np.floor((first - JOINT_AT) / BAY_M))
    for column in range(start, start + int(size[0] * CELL_M / BAY_M) + 2):
        i0 = JOINT_AT + column * BAY_M - first
        if column % 2 == 0:  # the rib, wherever the wall is clear along the joint
            i = int(round(i0 / CELL_M)) - 1
            if 0 <= i and i + 2 <= size[0]:
                clear = np.concatenate([[False], wall.free[i:i + 2].all(axis=0), [False]])
                edge = np.flatnonzero(clear[1:] != clear[:-1])
                for j0, j1 in zip(edge[::2], edge[1::2], strict=True):
                    if j1 - j0 >= 8 and wall.take(i, int(j0), 2, int(j1 - j0)):
                        kit.add(slab(wall.at(i, int(j0), 2, int(j1 - j0)), 1.3, float(j1 - j0), 0.75, "hull_panel"))
        for row in range(rows):
            middle = frame.point(float(low[0] + i0 + 0.5 * BAY_M), 0.0, float(low[1] + (row + 0.5) * high))
            rng = _hash(round(abs(middle[0]) / 2.0), round((middle[1] + 500.0) / 2.0), column + 8, round(float(across @ (1.0, 2.0, 3.0))))
            if rng.random() > SHARE:
                continue
            i, a = int(np.ceil(i0 / CELL_M)) + 2, int(BAY_M / CELL_M) - 5
            j, b = int(np.ceil(row * high / CELL_M)) + 1, int(high / CELL_M) - 3
            a, b = (a, b) if rng.random() < 0.5 else (int(a * 0.72), max(3, int(b * 0.8)))
            for di, dj, aa, bb in ((0, 0, a, b), (0, 0, a // 2, b), (a // 2, 0, a // 2, b), (0, 0, a // 2, b // 2), (a // 2, b // 2, a // 2, b // 2)):
                if aa >= 5 and bb >= 3 and wall.take(i + di, j + dj, aa, bb):
                    _motif(kit, wall.at(i + di, j + dj, aa, bb), aa, bb, rng)
                    break


def walls(kit: Kit, soup: np.ndarray, plate: np.ndarray, area: np.ndarray, normal: np.ndarray, wear: np.ndarray, skip: np.ndarray) -> None:
    """Dresses the plates ``wear`` picks; ``skip`` are the corners of boxes that stay clear."""
    taken = [skip]
    if kit.shapes:
        lo, hi = np.array([s.tris.reshape(-1, 3).min(axis=0) for s, _ in kit.shapes]), np.array([s.tris.reshape(-1, 3).max(axis=0) for s, _ in kit.shapes])
        taken.append(boxes(lo, hi))
    clear = np.concatenate(taken)
    for k in np.flatnonzero(wear & (area >= MIN_M2)):
        before = len(kit.shapes)
        _dressed(kit, Wall(soup[plate == k][:, :, :3], normal[k], clear))
        new = [s.tris.reshape(-1, 3) for s, _ in kit.shapes[before:]]
        if new:  # two plates that lean only a little apart share a wall: the second keeps off what the first holds
            clear = np.concatenate([clear, boxes(np.array([t.min(axis=0) for t in new]), np.array([t.max(axis=0) for t in new]))])


def boxes(lo: np.ndarray, hi: np.ndarray) -> np.ndarray:
    """The eight corners of each box."""
    pick = np.array([[(k >> a) & 1 for a in range(3)] for k in range(8)], dtype=bool)
    return np.where(pick[None], hi[:, None], lo[:, None])


def gaps(kit: Kit, lo: np.ndarray, hi: np.ndarray, normal: np.ndarray, middle: np.ndarray) -> int:
    """Clamps across the gaps between armor plates that follow one another along the ship, and a thin pale seam beside each; returns how many
    clamps."""
    count = 0
    way = np.round(normal, 1)
    for key in np.unique(way, axis=0):
        row = np.flatnonzero((way == key).all(axis=1))
        row = row[np.argsort(lo[row, 2], kind="stable")]
        for a, b in zip(row, row[1:], strict=False):
            gap = float(lo[b, 2] - hi[a, 2])
            offset = float((middle[b] - middle[a]) @ normal[a])
            if not 1.5 < gap < 12.0 or abs(offset) > 2.5:
                continue
            across = np.cross(normal[a], (0.0, 0.0, 1.0))
            long = np.sqrt(across @ across)
            if long < 0.5:
                continue
            across = across / long
            ends = [np.array([lo[a] @ np.abs(across), hi[a] @ np.abs(across)])]
            wide = float(ends[0][1] - ends[0][0])
            at = middle[a].copy()
            at[2] = 0.5 * (hi[a, 2] + lo[b, 2])
            p = place(at + normal[a] * (0.5 * offset), normal[a], (0.0, 0.0, 1.0))
            fore_edge = place(middle[b] + (0.0, 0.0, lo[b, 2] - middle[b][2] + 0.9), normal[b], across)
            kit.add(slab(fore_edge, 0.9 * wide, 0.55, 0.14, "lip"))  # the pale line along the next plate's edge
            n = max(2, int(wide // 14.0))
            for k in range(n):
                kit.add(slab(p.moved(0.0, 0.0, (k - 0.5 * (n - 1)) * wide / n), gap + 2.6, 2.4, 0.45, "fitting", bevel=0.2, sink=0.9))
                count += 1
    return count


__all__ = ["boxes", "gaps", "walls"]
