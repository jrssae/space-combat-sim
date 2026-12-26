"""Where a break-up chunk is open (docs/architecture/capital-ships/framework-hulls-damage.md, "A chunk's inside"): its skin as sheets of
faces that share corners, the rings of edges round their openings, and which of those edges an eye outside sees the back of.

A hull has thousands of openings nobody sees: the bottom of each fitting sunk into the skin, and where a part's hidden faces were left
out. ``seen`` tells them from the ones that show, edge by edge, so ``chunk_walls`` closes only those.

Only + - * / and sqrt on arrays: the same bits on every machine.
"""

from __future__ import annotations

from collections.abc import Sequence
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass

import numpy as np

from .open_skin import EDGE_ON, _along, _nearest, _seen_along, lattice

WELD_M = 1e-3  # corners this near are one place
ON_EDGE_M = 2e-3  # a corner this near an edge lies on it: the faces along it meet, though they do not share its ends
SPLITS_MAX = 64
SIGHT_PIXELS, SIGHT_PX_M = 500, 0.2  # how finely an eye looks at a chunk: its longest side in so many pixels, none under this size
SIGHT_GAP_M = 0.3  # a back counts only when it stands this far ahead of the next face turned to the eye
SIGHT_LEAST, SIGHT_LEAST_M2 = 3, 0.3  # and is this many pixels large, and this many m2: 15 pixels at 100 m and 1080 lines
BESIDE_M, BEHIND_M = 0.3, 0.1  # an open edge is judged by the spot this far in from it and this far behind the skin
SPOTS = (0.15, 0.5, 0.85)  # the spots' shares of the way along the edge
LEVEL = 0.75  # an opening is level when a flat lid over it is hardly folded: this much of the lid's area lies in one plane
LIDDED = 0.3  # how much the skin beside an opening must run toward it or face its way (0 to 2) for a lid to close it
STEEP = 0.1  # an eye that sees the skin flatter than this does not count
THREADS = 4


def dot(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    return a[..., 0] * b[..., 0] + a[..., 1] * b[..., 1] + a[..., 2] * b[..., 2]


def unit(v: np.ndarray) -> np.ndarray:
    return v / np.maximum(np.sqrt(dot(v, v)), 1e-12)[..., None]


def normals_of(tris: np.ndarray) -> np.ndarray:
    return unit(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]))


def groups(count: int, a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """A label per item of ``count``, the same for items linked by a pair of ``a`` and ``b``: the least index of its group."""
    label = np.arange(count)
    while True:
        low = np.minimum(label[a], label[b])
        new = label.copy()
        np.minimum.at(new, label[a], low)
        np.minimum.at(new, label[b], low)
        new = new[new]
        while not np.array_equal(new, new[new]):
            new = new[new]
        if np.array_equal(new, label):
            return label
        label = new


class _Edges:
    """The directed edges of triangles (corner indices): each one's undirected edge, and the count each way."""

    def __init__(self, faces: np.ndarray) -> None:
        self.start, self.end = faces.reshape(-1), np.roll(faces, -1, axis=1).reshape(-1)
        self.face = np.repeat(np.arange(len(faces)), 3)
        up = self.start < self.end
        most = int(faces.max()) + 1 if len(faces) else 1
        keys, edge = np.unique(np.minimum(self.start, self.end) * most + np.maximum(self.start, self.end), return_inverse=True)
        self.pairs = np.stack([keys // most, keys % most], axis=1)
        self.edge = edge.reshape(-1)
        self.up = np.bincount(self.edge, weights=up, minlength=len(keys)).astype(np.int64)
        self.down = np.bincount(self.edge, weights=~up, minlength=len(keys)).astype(np.int64)

    def open(self) -> np.ndarray:
        """Per undirected edge: more faces run along it one way than the other."""
        return self.up != self.down

    def partners(self, places: np.ndarray, faces: np.ndarray, normal: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        """Each directed edge with the one its face meets there, the other way: where more than two faces share an edge, the face
        next to it round the edge on its inner side. An edge left over is at an opening."""
        order = np.argsort(self.edge, kind="stable")
        starts = np.concatenate([[0], np.cumsum(self.up + self.down)])
        plain = np.flatnonzero((self.up == 1) & (self.down == 1))
        one, two = [order[starts[plain]]], [order[starts[plain] + 1]]
        for k in np.flatnonzero((self.up + self.down > 2) & (self.up > 0) & (self.down > 0)):
            mine = order[starts[k]:starts[k + 1]]
            low, high = self.pairs[k]
            along = unit(places[high] - places[low])
            third = faces[self.face[mine], (mine % 3 + 2) % 3]
            arm = places[third] - places[low]
            arm = unit(arm - dot(arm, along[None])[:, None] * along)
            forward = self.start[mine] == low
            free = list(np.flatnonzero(~forward))
            for f in np.flatnonzero(forward):
                if not free:
                    break
                inward = -normal[self.face[mine[f]]]
                x, y = dot(arm[free], arm[f][None]), dot(arm[free], inward[None])
                turn = np.where(y >= -1e-9, 1.0 - x, 3.0 + x)  # grows with the angle from the face, the way its inside lies
                best = free.pop(int(np.argmin(np.round(turn, 9))))
                one.append(mine[f:f + 1])
                two.append(mine[best:best + 1])
        return np.concatenate(one), np.concatenate(two)


def _split(face: list[int], on: dict[tuple[int, int], list[int]], left: int = SPLITS_MAX) -> list[list[int]]:
    """A triangle cut at the corners of other faces that lie on its edges."""
    for k in range(3 if left else 0):
        a, b, c = face[k], face[(k + 1) % 3], face[(k + 2) % 3]
        inside = on.get((min(a, b), max(a, b)))
        if inside:
            m = inside[len(inside) // 2]
            if m == c:
                continue
            return _split([a, m, c], on, left - 1) + _split([m, b, c], on, left - 1)
    return [face]


class _Corners:
    """Places sorted along x, to find the ones on an edge fast."""

    def __init__(self, places: np.ndarray, corners: np.ndarray) -> None:
        self.places = places
        self.sorted = corners[np.argsort(places[corners, 0], kind="stable")]
        self.at = places[self.sorted]
        self.x = self.at[:, 0]

    def between(self, a: int, b: int) -> list[int]:
        """The corners that lie on the edge from ``a`` to ``b``, in order from ``a``."""
        start = self.places[a]
        run = self.places[b] - start
        length = float(np.sqrt(dot(run, run)))
        if length <= 2.0 * ON_EDGE_M:
            return []
        low, high = min(start[0], start[0] + run[0]) - ON_EDGE_M, max(start[0], start[0] + run[0]) + ON_EDGE_M
        span = slice(int(np.searchsorted(self.x, low)), int(np.searchsorted(self.x, high, side="right")))
        off = self.at[span] - start
        along = dot(off, run[None]) / length
        away = off - (along / length)[:, None] * run
        hit = (dot(away, away) < ON_EDGE_M**2) & (along > ON_EDGE_M) & (along < length - ON_EDGE_M)
        return [int(c) for c in self.sorted[span][hit][np.argsort(along[hit], kind="stable")]] if hit.any() else []


def matched(places: np.ndarray, faces: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """``faces`` cut so that faces which meet along an edge share its corners, and each one's face of origin. An edge left open
    after this is a true opening."""
    origin = np.arange(len(faces))
    for _ in range(4):
        edges = _Edges(faces)
        loose = np.flatnonzero(edges.open())
        corners = _Corners(places, np.unique(edges.pairs[loose]))
        on: dict[tuple[int, int], list[int]] = {}
        cut_here = np.zeros(len(edges.pairs), dtype=bool)
        for k, (a, b) in zip(loose.tolist(), edges.pairs[loose].tolist(), strict=True):
            inside = corners.between(a, b)
            if not inside:
                continue
            chain, cut_here[k] = [a, *inside, b], True
            for i in range(len(chain)):  # every run of them too, so a cut goes on until none is left
                for j in range(i + 2, len(chain)):
                    on[(min(chain[i], chain[j]), max(chain[i], chain[j]))] = chain[i + 1:j]
        if not on:
            break
        touched = cut_here[edges.edge].reshape(-1, 3).any(axis=1)
        cut, source = [], []
        for f in np.flatnonzero(touched).tolist():
            pieces = _split(faces[f].tolist(), on)
            cut += pieces
            source += [origin[f]] * len(pieces)
        faces = np.concatenate([faces[~touched], np.array(cut, dtype=np.int64).reshape(-1, 3)])
        origin = np.concatenate([origin[~touched], np.array(source, dtype=np.int64)])
    return faces, origin


def weld(corners: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Triangle corners (n, 3, 3) as places and faces of indices, and which of the triangles those are: one that is empty, or thinner
    than a corner's reach, is left out. A place is its first corner's, exactly."""
    flat = np.asarray(corners, dtype=float).reshape(-1, 3)
    _, first, inverse = np.unique(np.round(flat / WELD_M).astype(np.int64), axis=0, return_index=True, return_inverse=True)
    faces, places = inverse.reshape(-1, 3), flat[first]
    tris = places[faces]
    side = np.stack([tris[:, k] - tris[:, k - 1] for k in range(3)], axis=1)
    longest = np.sqrt(dot(side, side).max(axis=1)) if len(tris) else np.zeros(0)
    n = np.cross(side[:, 1], side[:, 2])
    full = np.sqrt(dot(n, n)) > ON_EDGE_M * longest
    return places, faces[full], full


def open_edges(corners: np.ndarray) -> np.ndarray:
    """The true openings of a set of triangles (n, 3, 3): both ends of every edge left with a face on one side only."""
    places, faces, _ = weld(corners)
    edges = _Edges(matched(places, faces)[0])
    return places[edges.pairs[edges.open()]]


@dataclass
class Ring:
    """The edge of one opening of a sheet: its corners (``Skin.at``) in the order the faces beside them run, the faces, and their
    normals."""

    corners: np.ndarray
    faces: np.ndarray
    sheet: int
    points: np.ndarray
    normal: np.ndarray

    def __post_init__(self) -> None:
        run = np.roll(self.points, -1, axis=0) - self.points
        self.steps = np.sqrt(dot(run, run))
        self.away = unit(np.cross(run, self.normal))  # per edge, the way the skin would go on over it
        self.length = max(float(self.steps.sum()), 1e-12)
        self.middle = (self.points * (self.steps + np.roll(self.steps, 1))[:, None]).sum(axis=0) / (2.0 * self.length)
        each = 0.5 * np.cross(run + self.points - self.middle, self.points - self.middle)
        area = each.sum(axis=0)
        size = float(np.sqrt(dot(area, area)))
        self.out = unit(area)  # the way a lid over it faces
        self.width = 4.0 * size / self.length  # a round opening's is its diameter, a slit's twice its width
        level = size / max(float(np.sqrt(dot(each, each)).sum()), 1e-12)  # 1: it lies in one plane
        along, up = (float((dot(v, self.out[None]) * self.steps).sum()) / self.length for v in (self.away, self.normal))
        # A lid closes the end of a body or a hole in its skin. Over the end of a lining (a hall's, a pipe's) it would shut the way in.
        self.lidded = level >= LEVEL and along + up > LIDDED
        self.hole = self.lidded and up > along

    def lid(self) -> np.ndarray:
        """Triangles over the opening, turned out of it."""
        return np.stack([np.roll(self.points, -1, axis=0), self.points, np.broadcast_to(self.middle, self.points.shape)], axis=1)


class Skin:
    """A chunk's faces as sheets: ``faces`` index the corners ``at``, which faces share when they meet along an edge there (solids
    that only touch have corners of their own). ``whole``: the faces as they came, and ``origin`` which of those each is a part of."""

    def __init__(self, corners: np.ndarray) -> None:
        places, whole, _ = weld(corners)
        self.whole = places[whole]
        cut, self.origin = matched(places, whole)
        self.tris = places[cut]
        self.normal = normals_of(self.tris)
        edges = _Edges(cut)
        one, two = edges.partners(places, cut, self.normal)
        self.sheet = groups(len(cut), edges.face[one], edges.face[two])
        after = 3 * (np.arange(cut.size) // 3) + (np.arange(cut.size) + 1) % 3  # the directed edge e runs from corner e to this one
        corner, faces = np.unique(groups(cut.size, np.concatenate([one, after[one]]), np.concatenate([after[two], two])), return_inverse=True)
        self.faces, self.at = faces.reshape(-1, 3), places[cut.reshape(-1)[corner]]
        alone = np.ones(cut.size, dtype=bool)
        alone[one] = alone[two] = False
        self.rings = self._rings(np.flatnonzero(alone), faces.reshape(-1), after)

    def _rings(self, edge: np.ndarray, corner: np.ndarray, after: np.ndarray) -> list[Ring]:
        """A corner on an edge has one open edge in and one out, so the open edges make simple rings."""
        following = dict(zip(corner[edge].tolist(), zip(corner[after[edge]].tolist(), (edge // 3).tolist(), strict=True), strict=True))
        out = []
        while following:
            at = start = next(iter(following))
            corners, faces = [], []
            while at in following:
                corners.append(at)
                at, face = following.pop(at)
                faces.append(face)
            assert at == start, "an open edge that leads nowhere"
            out.append(Ring(np.array(corners), np.array(faces), int(self.sheet[faces[0]]), self.at[corners], self.normal[faces]))
        return out


def _clear(front: np.ndarray, size: tuple[int, int]) -> np.ndarray:
    """At every pixel the nearest of its depth and its eight neighbors'."""
    wide = np.pad(front.reshape(size), 1, constant_values=np.inf)
    for axis in (0, 1):
        ahead, behind = (wide[1:], wide[:-1]) if axis == 0 else (wide[:, 1:], wide[:, :-1])
        near = wide.copy()
        near[tuple(slice(1, None) if a == axis else slice(None) for a in (0, 1))] = np.minimum(ahead, behind)
        first = tuple(slice(None, -1) if a == axis else slice(None) for a in (0, 1))
        near[first] = np.minimum(near[first], ahead)
        wide = near
    return wide[1:-1, 1:-1].reshape(-1)


def seen(skin: Skin, lids: Sequence[Ring] = (), threads: int = THREADS) -> tuple[list[np.ndarray], np.ndarray]:
    """What an eye outside sees of the backs of a chunk's skin when the openings ``lids`` are shut: per ring, which of its edges it sees
    looking in over them (the back beside the edge, or the hole beside it), and per face label (``Skin.sheet``) how much of that sheet's
    back shows, m2, from the direction that shows the most. An edge seen from inside the chunk is not one to close."""
    count = len(skin.tris)
    if not skin.rings:
        return [], np.zeros(count)
    normal = skin.normal
    start, run, beside, along, away = [], [], [], [], []
    for ring in skin.rings:
        start.append(ring.points)
        run.append(np.roll(ring.points, -1, axis=0) - ring.points)
        out = np.broadcast_to(ring.out, ring.points.shape)
        beside.append(ring.away * (BESIDE_M if ring.hole else -BESIDE_M) - BEHIND_M * (out if ring.hole else ring.normal))
        along.append(-out if ring.hole else ring.normal)  # the eye looks this way
        away.append(np.zeros(out.shape) if ring.hole else ring.away)  # and against this one
    spread = lambda v: np.repeat(np.concatenate(v), len(SPOTS), axis=0)  # noqa: E731
    spot = (np.concatenate(start)[:, None] + np.array(SPOTS)[None, :, None] * np.concatenate(run)[:, None]).reshape(-1, 3) + spread(beside)
    along, away = spread(along), spread(away)
    tris = np.concatenate([skin.tris, *(ring.lid() for ring in lids)])
    shut = np.arange(count, len(tris))
    px_m = _pixel(skin.tris)

    def look(way: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        flat, depth, size, (right, up, low) = _seen_along(tris, way, px_m)
        facing = _along(normal, way)
        front, _ = _nearest(flat, depth, np.concatenate([np.flatnonzero(facing < -EDGE_ON), shut]), size)
        back, who = _nearest(flat, depth, np.flatnonzero(facing > EDGE_ON), size)
        shown = np.bincount(skin.sheet[who[back < front - SIGHT_GAP_M]], minlength=count)
        behind = np.flatnonzero((_along(along, way) > STEEP) & (_along(away, way) <= 0.0))
        x, y = (np.floor((_along(spot[behind], axis) - low[k]) / px_m + 1.0).astype(np.int64) for k, axis in enumerate((right, up)))
        hidden = _clear(front, size)[np.clip(y, 0, size[0] - 1) * size[1] + np.clip(x, 0, size[1] - 1)]
        clear = np.zeros(len(spot), dtype=bool)
        clear[behind] = _along(spot[behind], way) < hidden
        return clear, shown

    with ThreadPoolExecutor(threads) as pool:
        views = list(pool.map(look, lattice(1)))
    clear, most = np.any([v[0] for v in views], axis=0).reshape(-1, len(SPOTS)).any(axis=1), np.max([v[1] for v in views], axis=0)
    return np.split(clear, np.cumsum([len(r.faces) for r in skin.rings])[:-1]), np.where(most >= SIGHT_LEAST, most * px_m**2, 0.0)


def _solid(some: np.ndarray, size: tuple[int, int]) -> np.ndarray:
    """Of the pixels ``some`` those with all four neighbors among them: a seam one pixel wide is the grid's."""
    wide = np.pad(some.reshape(size), 1)
    return (wide[1:-1, 1:-1] & wide[:-2, 1:-1] & wide[2:, 1:-1] & wide[1:-1, :-2] & wide[1:-1, 2:]).reshape(-1)


def in_sight(tris: np.ndarray, whole: np.ndarray, reach: np.ndarray, threads: int = THREADS) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """What an eye outside sees of a chunk closed with the faces ``tris``: which of those it sees, which of them mostly hide a face of the
    skin ``whole`` that stands within their ``reach`` behind them, and which faces of the skin it still sees from behind."""
    both = np.concatenate([tris, whole])
    normal, px_m, skin = normals_of(both), _pixel(whole), np.arange(len(tris) + len(whole)) >= len(tris)

    def look(way: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        flat, depth, size, _ = _seen_along(both, way, px_m)
        facing = _along(normal, way)
        front, who = _nearest(flat, depth, np.flatnonzero((facing < -EDGE_ON) & ~skin), size)
        outside, _ = _nearest(flat, depth, np.flatnonzero((facing < -EDGE_ON) & skin), size)
        back, behind = _nearest(flat, depth, np.flatnonzero((facing > EDGE_ON) & skin), size)
        # Gaps are measured square to the face: a flat look makes a narrow one long.
        next_m = np.minimum(front, outside)
        open_there = np.isfinite(back)
        open_there[open_there] = (next_m - np.where(open_there, back, 0.0))[open_there] * facing[behind[open_there]] > SIGHT_GAP_M
        open_there = _solid(open_there, size)
        shown = np.concatenate([who[front < outside], behind[open_there]])
        ahead = np.flatnonzero((front < outside) & np.isfinite(outside))
        hides = who[ahead[(front[ahead] - outside[ahead]) * facing[who[ahead]] < reach[who[ahead]]]]
        return np.bincount(shown, minlength=len(both)), np.bincount(hides, minlength=len(both))

    with ThreadPoolExecutor(threads) as pool:
        views = list(pool.map(look, lattice(1)))
    seen_at_all, bare = np.split(np.max([v[0] for v in views], axis=0) >= SIGHT_LEAST, [len(tris)])
    over = 2 * np.sum([v[1] for v in views], axis=0) > np.sum([v[0] for v in views], axis=0)
    return seen_at_all, over[: len(tris)], bare


def _pixel(tris: np.ndarray) -> float:
    """The width of a pixel in the views of ``tris``, meters."""
    return max(SIGHT_PX_M, float(np.ptp(tris.reshape(-1, 3), axis=0).max()) / SIGHT_PIXELS)


def shows(area_m2: np.ndarray) -> np.ndarray:
    return area_m2 >= SIGHT_LEAST_M2


__all__: Sequence[str] = ["LEVEL", "Ring", "Skin", "dot", "groups", "in_sight", "matched", "normals_of", "open_edges", "seen", "shows", "unit", "weld"]
