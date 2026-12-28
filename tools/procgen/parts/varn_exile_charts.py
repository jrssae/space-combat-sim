"""How the exile ship's shells are laid out on its texture atlas. Its hulls, tanks and struts are flat-sided boxes and prisms: a chart for
every side would leave most of the atlas to the gutters. So each shell is unfolded like a paper model: its sides are laid out flat, joined
along their longest shared edges, as long as none covers another and the net fills its box well.
"""

from __future__ import annotations

import heapq

import numpy as np

from ..core import stl_clean

FLAT_COS = 0.99995  # faces that meet flatter than this are one side
FILL = 0.55  # the least share of its box a net may fill, once it holds more than one side
ROUND_FACES, ROUND_M = 48, 56.0  # a shell of so many faces and no longer than this is round: a ball, a blister, a collar


def _cross(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    return np.stack([a[..., 1] * b[..., 2] - a[..., 2] * b[..., 1], a[..., 2] * b[..., 0] - a[..., 0] * b[..., 2], a[..., 0] * b[..., 1] - a[..., 1] * b[..., 0]], axis=-1)


def _unit(v: np.ndarray) -> np.ndarray:
    return v / np.maximum(np.sqrt((v * v).sum(axis=-1, keepdims=True)), 1e-12)


def _overlap(a: np.ndarray, b: np.ndarray, slack: float) -> bool:
    """Whether any flat triangle of ``a`` covers any of ``b`` by more than ``slack`` (both wound the same way): no edge of either parts them."""
    apart = np.zeros((len(a), len(b)), dtype=bool)
    for one, two, turn in ((a, b, False), (b, a, True)):
        for k in range(3):
            p, q = one[:, k], one[:, (k + 1) % 3]
            way = q - p
            size = np.maximum(np.sqrt((way * way).sum(axis=1)), 1e-12)
            normal = np.stack([-way[:, 1], way[:, 0]], axis=1) / size[:, None]  # to the inside of a triangle wound counterclockwise
            depth = normal[:, None, None, 0] * (two[None, ..., 0] - p[:, None, None, 0]) + normal[:, None, None, 1] * (two[None, ..., 1] - p[:, None, None, 1])
            clear = depth.max(axis=2) < slack
            apart |= clear.T if turn else clear
    return bool((~apart).any())


class _Net:
    """One shell being unfolded: its triangles, their sides, and the edges the sides share."""

    def __init__(self, tris: np.ndarray) -> None:
        self.tris = tris
        self.points, self.faces = stl_clean.welded(tris, 1e-3)
        cross = _cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
        self.normal, self.area = _unit(cross), 0.5 * np.sqrt((cross * cross).sum(axis=1))
        meets: dict[tuple[int, int], list[int]] = {}
        for f, (a, b, c) in enumerate(self.faces.tolist()):
            for p, q in ((a, b), (b, c), (c, a)):
                meets.setdefault((min(p, q), max(p, q)), []).append(f)
        self.edges = [(p, q, f[0], f[1]) for (p, q), f in sorted(meets.items()) if len(f) == 2 and p != q]
        side = list(range(len(tris)))

        def home(f: int) -> int:
            while side[f] != f:
                f = side[f]
            return f

        for _, _, f, g in self.edges:
            if float((self.normal[f] * self.normal[g]).sum()) > FLAT_COS:
                a, b = home(f), home(g)
                side[max(a, b)] = min(a, b)
        self.side = np.array([home(f) for f in range(len(tris))])
        self.beside: dict[int, list[tuple[float, int, int, int, int]]] = {}
        for p, q, f, g in self.edges:
            a, b = int(self.side[f]), int(self.side[g])
            if a != b:
                way = self.points[p] - self.points[q]
                size = float(np.sqrt((way * way).sum()))
                self.beside.setdefault(a, []).append((size, p, q, a, b))
                self.beside.setdefault(b, []).append((size, p, q, b, a))

    def flat(self, side: int, p: int, q: int, at_p: np.ndarray, at_q: np.ndarray) -> np.ndarray:
        """A side's triangles laid flat, its corners ``p`` and ``q`` at the places given."""
        own = np.flatnonzero(self.side == side)
        n = self.normal[own[np.argmax(self.area[own])]]
        along = _unit(self.points[q] - self.points[p])
        across = _cross(n, along)
        rel = self.tris[own] - self.points[p]
        u, v = (rel * along).sum(axis=2), (rel * across).sum(axis=2)
        way = _unit(at_q - at_p)
        return at_p + u[..., None] * way + v[..., None] * np.array([-way[1], way[0]])

    def longest(self, side: int) -> tuple[int, int, float]:
        own = self.faces[self.side == side]
        pairs = np.concatenate([own[:, [0, 1]], own[:, [1, 2]], own[:, [2, 0]]])
        way = self.points[pairs[:, 0]] - self.points[pairs[:, 1]]
        size = np.sqrt((way * way).sum(axis=1))
        k = int(np.argmax(size))
        return int(pairs[k, 0]), int(pairs[k, 1]), float(size[k])


def unfolded(tris: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """A shell's nets: each face's chart, and its corners on it (m)."""
    net = _Net(tris)
    sides = np.unique(net.side)
    size_of = {int(s): float(net.area[net.side == s].sum()) for s in sides}
    chart, uv = np.full(len(tris), -1), np.zeros((len(tris), 3, 2))
    count = 0
    for start in sorted(size_of, key=lambda s: (-size_of[s], s)):
        if chart[net.side == start][0] >= 0:
            continue
        p, q, size = net.longest(start)
        places = net.flat(start, p, q, np.zeros(2), np.array([size, 0.0]))
        own = np.flatnonzero(net.side == start)
        chart[own], uv[own] = count, places
        area = size_of[start]
        waiting = [(-s, p, q, a, b) for s, p, q, a, b in net.beside.get(start, ())]
        heapq.heapify(waiting)
        while waiting:
            _, p, q, a, b = heapq.heappop(waiting)
            new = np.flatnonzero(net.side == b)
            if chart[new[0]] >= 0:
                continue
            holds = np.flatnonzero((net.side == a) & (net.faces == p).any(axis=1) & (net.faces == q).any(axis=1))
            f = int(holds[0])
            at_p, at_q = uv[f, int(np.flatnonzero(net.faces[f] == p)[0])], uv[f, int(np.flatnonzero(net.faces[f] == q)[0])]
            places = net.flat(b, p, q, at_p, at_q)
            mine = chart == count
            both = np.concatenate([uv[mine].reshape(-1, 2), places.reshape(-1, 2)])
            box = both.max(axis=0) - both.min(axis=0)
            if area + size_of[b] < FILL * float(box[0] * box[1]) or _overlap(uv[mine], places, 1e-3 * float(box.max())):
                continue
            chart[new], uv[new] = count, places
            area += size_of[b]
            for s, p2, q2, a2, b2 in net.beside.get(b, ()):
                heapq.heappush(waiting, (-s, p2, q2, a2, b2))
        count += 1
    return chart, uv


def boxed(tris: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """A small round shell's charts: six pictures, one from each side of the box round it."""
    normal = _unit(_cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]))
    axis = np.argmax(np.abs(normal), axis=1)
    ahead = normal[np.arange(len(tris)), axis] > 0.0
    across, up = np.array([1, 2, 0])[axis], np.array([2, 0, 1])[axis]
    rows = np.arange(len(tris))
    uv = np.stack([np.where(ahead, 1.0, -1.0)[:, None] * tris[rows, :, across], tris[rows, :, up]], axis=2)
    return np.unique(2 * axis + ahead, return_inverse=True)[1].reshape(-1), uv


def charted(tris: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """A shell's charts: each face's, and its corners on it (m)."""
    round_ = len(tris) >= ROUND_FACES and float(np.ptp(tris.reshape(-1, 3), axis=0).max()) < ROUND_M
    return boxed(tris) if round_ else unfolded(tris)


__all__ = ["boxed", "charted", "unfolded"]
