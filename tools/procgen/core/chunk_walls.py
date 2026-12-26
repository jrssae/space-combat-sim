"""Gives a break-up chunk an inside (docs/architecture/capital-ships/framework-hulls-damage.md, "Chunks"). A chunk is cut out of
its hull's outer skin, so where a neighbor was it is open, and through the opening its far side is seen from behind: not drawn.

``closing`` takes the chunk's faces and returns the faces that close it, as one surface of torn metal. Only an opening somebody can
see gets any (``chunk_openings.seen``):

* a wide one, a real break, gets a rim, and its sheet of skin an inner wall set in from it, far coarser than the skin. The rim has a
  jagged lip on the ends and holes and on the longest of the other edges;
* a narrow one gets a plate across it, a little sunk, and so does one that only shows as a hole right through;
* a small sheet, or one of a few faces, gets a back.

A new face nobody sees is dropped, and what still shows of the skin's back gets one.

Skin, wall, rim, and plates meet corner to corner, so nothing shows between them. A face that would lie in another's plane is moved
off it. Only + - * / and sqrt on arrays, and an integer hash of the corners' places: the same bits on every machine.
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass, field

import numpy as np

from .chunk_openings import SIGHT_GAP_M, Ring, Skin, dot, in_sight, normals_of, open_edges, seen, shows, unit, weld
from .coplanar import FLICKER_GAP_M, NORMAL_DECIMALS, _fights
from .decimate import decimate
from .glb import GlbPrimitive

TORN_SURFACE = "torn"
WALL_M = ((500.0, 1.0), (1000.0, 2.0))  # a capital's wall depth by its length: this at the least, that from there up, even in between
WALL_SHARE, WALL_SHARE_FEW = 0.25, 200  # the wall keeps this share of its skin's faces, but a wall this small keeps them all
THIN_ROUNDS = 40
SMOOTH_COS = 0.7  # wall faces that meet at less than about 45 degrees are shaded as one
WIDE_DEPTHS = 3.0  # an opening narrower than this many wall depths gets a plate, a wider one a rim
SUNK_SHARE = 0.15  # a plate's middle stands this share of its width in, a wall depth at the most
PANEL_DEPTHS = 6.0  # a sheet no longer than this many wall depths is a small part: it gets plates or a back, no wall
PANEL_FACES = 60  # and so is one of so few faces that is no body with an end or a hole, such as a strip of plating
CRUMB_M = 1.0  # a shorter stretch of an edge in sight is left as it is
THIN_SHARE = 0.4  # a wall takes at most this share of the room behind the skin, so walls of opposite sides never meet
ROOM_CELL_M = 15.0
MITRE = 2.0  # a corner of the wall stands at most this many depths from the skin's
CLEAR_STEPS = (0.05, 0.07, 0.1, 0.15, 0.2, 0.3, 0.5, 1.0)  # a face that falls in another's plane gives way by these shares of what is left
TUCK_DEPTHS = 0.3  # a lip that gives way ends this far inside the cut
TOOTH_DEPTHS = 2.4  # the length of rim one tooth of the lip takes, in wall depths
TEETH_MAX = 400  # a chunk's teeth, about: the ends and holes get them first, then the longest edges, and the others get none
PLAIN_DEPTHS = 12.0  # a shorter run along the edge of a lining or a bent plate has no teeth
LIP_DEPTHS = 0.9  # how far the longest tooth stands out of the cut
TURN_COS = 0.2  # leaving out a corner of the wall's edge may turn no face of the wall by more than about 80 degrees
CORNER_COS = 0.87  # a rim turns a corner where its edge bends by more than about 30 degrees
STRAIGHT_DEPTHS = 0.25  # the wall's edge leaves out the corners of the skin's that lie this near a straight line
HIDES_DEPTHS = 1.0  # a wall or a plate that mostly hides skin this near behind it is in its way
HIDDEN_STEPS = 6.0  # where nobody sees it, the wall's edge has its corners so many teeth apart
EDGE_LIP, EDGE_SKIN, EDGE_WALL = 1.0, 0.7, 0.35  # UV's u: how near the torn lip a corner of the rim is; 0 on the wall

UNFIT_M2 = 0.01  # two faces that share less than this in one plane do not matter

Run = tuple[int, int, float]  # a stretch of a ring: its first edge, how many edges, and the length of its lip's teeth, 0 for none


def wall_depth(length_m: float) -> float:
    """How far in a capital's chunk walls stand, by the hull's length."""
    (short, least), (long, most) = WALL_M
    return round(float(least + (most - least) * min(max((length_m - short) / (long - short), 0.0), 1.0)), 3)


def _chance(at: np.ndarray, salt: int) -> np.ndarray:
    """A number from 0 to 1 per place, from its millimeters."""
    q = np.round(at * 1000.0).astype(np.int64)
    h = (q[..., 0] * 73856093) ^ (q[..., 1] * 19349663) ^ (q[..., 2] * 83492791) ^ (salt * 2654435761)
    h = h & 0xFFFFFFFF
    for _ in range(2):
        h = ((h ^ (h >> 15)) * 0x2C1B3C6D) & 0xFFFFFFFF
        h = h ^ (h >> 13)
    return (h & 0xFFFFFF).astype(float) / float(0x1000000)


def _room(at: np.ndarray, way: np.ndarray, reach: np.ndarray, tris: np.ndarray) -> np.ndarray:
    """How far each point ``at`` of the skin can go in along ``way`` (unit), at most ``reach``, before it comes out of one of ``tris``."""
    out = reach.copy()
    lo, hi, normal = tris.min(axis=1), tris.max(axis=1), normals_of(tris)
    cell = np.floor(at / ROOM_CELL_M).astype(np.int64)
    order = np.lexsort((cell[:, 2], cell[:, 1], cell[:, 0]))  # neighbors together, so each batch looks at few faces
    for start in range(0, len(order), 64):
        some = order[start:start + 64]
        far = at[some] + way[some] * reach[some][:, None]
        box_lo, box_hi = np.minimum(at[some], far).min(axis=0), np.maximum(at[some], far).max(axis=0)
        mine = np.all((lo <= box_hi) & (hi >= box_lo), axis=1)
        near = tris[mine]
        if not len(near):
            continue
        e1, e2 = near[:, 1] - near[:, 0], near[:, 2] - near[:, 0]
        d = way[some][:, None, :]
        p = np.cross(d, e2[None])
        det = dot(p, e1[None])
        ok = (np.abs(det) > 1e-9) & (dot(d, normal[mine][None]) > 0.05)  # a face it leaves by; the skin it starts on is no wall
        inv = 1.0 / np.where(ok, det, 1.0)
        s = at[some][:, None, :] - near[None, :, 0]
        u = dot(s, p) * inv
        q = np.cross(s, e1[None])
        v = dot(d, q) * inv
        t = dot(q, e2[None]) * inv
        hit = ok & (u >= -1e-6) & (v >= -1e-6) & (u + v <= 1.0 + 1e-6) & (t > 1e-3)
        out[some] = np.minimum(out[some], np.where(hit, t, np.inf).min(axis=1))
    return out


def _inset(places: np.ndarray, faces: np.ndarray, depth: float) -> np.ndarray:
    """Per corner of a sheet the move that takes each of its faces' planes ``depth`` in: the least-squares answer, held to ``MITRE``
    depths at a sharp corner."""
    count, group = len(places), faces.reshape(-1)
    normals = np.repeat(normals_of(places[faces]), 3, axis=0)
    m = [[np.bincount(group, weights=normals[:, i] * normals[:, j], minlength=count) for j in range(3)] for i in range(3)]
    b = [-depth * np.bincount(group, weights=normals[:, i], minlength=count) for i in range(3)]
    weight = np.maximum(np.bincount(group, minlength=count), 1)
    for i in range(3):
        m[i][i] = m[i][i] + 1e-2 * weight  # a flat place has one normal only: no move along the plane

    def det(c0: list, c1: list, c2: list) -> np.ndarray:
        return (c0[0] * (c1[1] * c2[2] - c1[2] * c2[1]) - c1[0] * (c0[1] * c2[2] - c0[2] * c2[1])
                + c2[0] * (c0[1] * c1[2] - c0[2] * c1[1]))

    whole = det(m[0], m[1], m[2])  # symmetric: its rows are its columns
    move = np.stack([det(b, m[1], m[2]) / whole, det(m[0], b, m[2]) / whole, det(m[0], m[1], b) / whole], axis=1)
    size = np.sqrt(dot(move, move))
    return move * np.minimum(1.0, MITRE * depth / np.maximum(size, 1e-9))[:, None]


@dataclass
class _Torn:
    """The faces made so far, in parts: their corners, where each corner goes by and by while a face of its own lies in another's plane
    (nowhere on the skin's edge), and per face its corners, their nearness to the lip, and whether it is shaded smoothly."""

    count: int = 0
    at_parts: list[np.ndarray] = field(default_factory=lambda: [np.zeros((0, 3))])
    rest_parts: list[np.ndarray] = field(default_factory=lambda: [np.zeros((0, 3))])
    face_parts: list[np.ndarray] = field(default_factory=lambda: [np.zeros((0, 3), dtype=np.int64)])
    edge_parts: list[np.ndarray] = field(default_factory=lambda: [np.zeros((0, 3))])
    smooth_parts: list[np.ndarray] = field(default_factory=lambda: [np.zeros(0, dtype=bool)])
    back_parts: list[np.ndarray] = field(default_factory=lambda: [np.zeros(0, dtype=bool)])

    def add(self, at: np.ndarray, rest: np.ndarray) -> int:
        """New corners; the first one's index."""
        first = self.count
        self.count += len(at)
        self.at_parts.append(at)
        self.rest_parts.append(rest)
        return first

    def fill(self, faces: np.ndarray, edge: np.ndarray, smooth: bool = False, back: bool = False) -> None:
        self.face_parts.append(faces)
        self.edge_parts.append(np.broadcast_to(edge, faces.shape))
        self.smooth_parts.append(np.full(len(faces), smooth))
        self.back_parts.append(np.full(len(faces), back))

    def join(self) -> None:
        """Makes one array of each: ``at``, ``rest``, ``faces``, ``edge``, ``smooth``, and ``back`` (the back of a face of the skin)."""
        self.at, self.rest, self.faces, self.edge, self.smooth, self.back = (
            np.concatenate(p) for p in (self.at_parts, self.rest_parts, self.face_parts, self.edge_parts, self.smooth_parts, self.back_parts))
        self.at_parts, self.rest_parts = [self.at], [self.rest]
        self.keep(np.ones(len(self.faces), dtype=bool))

    def keep(self, some: np.ndarray) -> None:
        self.faces, self.edge, self.smooth, self.back = self.faces[some], self.edge[some], self.smooth[some], self.back[some]
        self.face_parts, self.edge_parts, self.smooth_parts, self.back_parts = [self.faces], [self.edge], [self.smooth], [self.back]

    def normals(self) -> np.ndarray:
        """Per face corner: the face's own normal, or on a smooth face its neighbors' round the corner too."""
        flat = normals_of(self.at[self.faces])
        out = np.repeat(flat[:, None], 3, axis=1)
        some = np.flatnonzero(self.smooth)
        if not len(some):
            return out
        corner, face = self.faces[some].reshape(-1), np.repeat(some, 3)
        order = np.argsort(corner, kind="stable")
        count = np.bincount(corner, minlength=len(self.at))
        first = np.cumsum(count) - count
        many = count[corner]
        mine = np.repeat(np.arange(len(corner)), many)
        other = order[np.repeat(first[corner], many) + np.arange(len(mine)) - np.repeat(np.cumsum(many) - many, many)]
        along = dot(flat[face[mine]], flat[face[other]]) > SMOOTH_COS
        total = np.stack([np.bincount(mine[along], weights=flat[face[other[along]], k], minlength=len(corner)) for k in range(3)], axis=1)
        out[some] = unit(total).reshape(-1, 3, 3)
        return out


def _runs(ring: Ring, shown: np.ndarray, bridge_m: float) -> list[tuple[int, int]]:
    """The stretches of a ring to rim: the edges that show, with the short stretches between two of them, and no crumbs."""
    count = len(shown)
    if not shown.any():
        return []
    if shown.all():
        return [(0, count)]
    first = int(np.flatnonzero(shown & ~np.roll(shown, 1))[0])  # start where a stretch does
    turned, steps = np.roll(shown, -first), np.roll(ring.steps, -first)
    starts = np.flatnonzero(np.diff(np.concatenate([[False], turned, [False]]).astype(np.int8)))
    runs = [[int(a), int(b)] for a, b in starts.reshape(-1, 2)]
    out = [runs[0]]
    for run in runs[1:]:
        if float(steps[out[-1][1]:run[0]].sum()) < bridge_m:
            out[-1][1] = run[1]
        else:
            out.append(run)
    if float(steps[out[-1][1]:].sum()) + float(steps[:out[0][0]].sum()) < bridge_m and (len(out) == 1):
        return [(0, count)]
    return [((a + first) % count, b - a) for a, b in out if float(steps[a:b].sum()) >= CRUMB_M]


def _teeth(rings: Sequence[Ring], runs: dict[int, list[tuple[int, int]]], depth: float) -> dict[int, list[Run]]:
    """The runs with the length of the teeth on each."""
    row = [(float(np.roll(rings[k].steps, -a)[:n].sum()), k, a, n) for k, some in runs.items() for a, n in some]
    out: dict[int, list[Run]] = {k: [] for k in runs}
    teeth = 0
    for length, k, a, n in sorted(row, key=lambda r: (not rings[r[1]].lidded, -round(r[0], 3), r[1], r[2])):
        tooth_m = max(TOOTH_DEPTHS * depth, length / TEETH_MAX)
        plain = teeth >= TEETH_MAX or not (rings[k].lidded or length >= PLAIN_DEPTHS * depth)
        teeth += 0 if plain else int(length / tooth_m)
        out[k].append((a, n, 0.0 if plain else tooth_m))
    return out


def _kept(ring: Ring, runs: list[Run], depth: float) -> np.ndarray:
    """The corners of a ring that the wall's edge has too: close together behind a torn lip, few elsewhere."""
    points, count = ring.points, len(ring.points)
    shown, held = np.zeros(count, dtype=bool), np.zeros(count, dtype=bool)
    step_m = TOOTH_DEPTHS * depth
    for a, n, tooth_m in runs:
        shown[(a + np.arange(n)) % count] = tooth_m > 0.0
        if n < count:
            held[[a, (a + n) % count]] = True
    keep, last, run = [0], 0, 0.0
    for k in range(1, count):
        run += float(ring.steps[k - 1])
        most, slack = (step_m, STRAIGHT_DEPTHS * depth) if shown[k - 1] else (HIDDEN_STEPS * step_m, depth)
        ahead, passed = points[(k + 1) % count] - points[last], points[last + 1:k + 1] - points[last]
        part = np.clip(dot(passed, ahead[None]) / max(float(dot(ahead, ahead)), 1e-12), 0.0, 1.0)
        away = passed - part[:, None] * ahead  # off the stretch itself: a slit's edge comes back the way it went
        if held[k] or run + float(ring.steps[k]) > most or float(dot(away, away).max()) > slack**2:
            keep.append(k)
            last, run = k, 0.0
    while len(keep) < min(3, count):
        keep = sorted({*keep, *(k * count // 3 for k in range(3))})
    return np.array(keep)


def _between(one: np.ndarray, two: np.ndarray, at: np.ndarray, first: np.ndarray, second: np.ndarray, closed: bool) -> np.ndarray:
    """The band of triangles between two lines side by side, whose corners stand at the shares ``one`` and ``two`` of the way along (or
    round) and are the places ``first`` and ``second`` of ``at``. It runs against the first line's way and along the second's."""
    n, m = len(one) - (not closed), len(two) - (not closed)
    ends_one, ends_two = np.append(one[1:], [1.0] * closed).tolist(), np.append(two[1:], [1.0] * closed).tolist()
    i = j = 0
    out = []
    while i < n or j < m:
        a, b = first[i % len(first)], second[j % len(second)]
        go = j >= m or (i < n and ends_one[i] <= ends_two[j])
        if i < n and j < m and max(ends_one[i], ends_two[j]) < min(ends_one[i + 1] if i + 1 < n else 1.0, ends_two[j + 1] if j + 1 < m else 1.0):
            p, q = at[first[(i + 1) % len(first)]] - at[b], at[second[(j + 1) % len(second)]] - at[a]  # split the quad the short way
            go = float(dot(p, p)) <= float(dot(q, q))
        if go:
            i += 1
            out.append((first[i % len(first)], a, b))
        else:
            j += 1
            out.append((a, b, second[j % len(second)]))
    return np.array(out, dtype=np.int64).reshape(-1, 3)


def _along_line(share: np.ndarray, value: np.ndarray, at: np.ndarray, closed: bool) -> np.ndarray:
    """``value`` (a row per corner standing at ``share`` of the way) at the shares ``at``."""
    if closed:
        share, value = np.append(share, 1.0), np.concatenate([value, value[:1]])
    k = np.clip(np.searchsorted(share, at, side="right") - 1, 0, len(share) - 2)
    part = (at - share[k]) / np.maximum(share[k + 1] - share[k], 1e-12)
    return value[k] + part[:, None] * (value[k + 1] - value[k])


def _rim(torn: _Torn, ring: Ring, run: Run, keep: np.ndarray, wall: np.ndarray, wall_at: np.ndarray, depth: float) -> None:
    """The rim along a run of a ring's edges, from the skin's edge over a jagged lip to the wall's: the corners ``wall`` of ``torn`` at
    ``wall_at``, which stand behind the corners ``keep`` of the ring."""
    count, (start, edges, tooth_m) = len(ring.corners), run
    closed = edges == count
    mine = (start + np.arange(edges + (not closed))) % count
    points, steps = ring.points[mine], ring.steps[mine[:edges]]
    length = float(steps.sum())
    share = np.concatenate([[0.0], np.cumsum(steps)])[: len(mine)] / length
    if not closed:
        share[-1] = 1.0
    along = (keep - start) % count
    if not closed and along[keep == mine[-1]].size:
        along[keep == mine[-1]] = edges
    some = np.flatnonzero(along <= edges)
    some = some[np.argsort(along[some], kind="stable")]
    wall_share, wall, wall_at = share[along[some]], wall[some], wall_at[some]
    if tooth_m <= 0.0:
        first = torn.add(points, points)
        own, behind = np.arange(len(points)), len(points) + np.arange(len(wall))
        band = _between(share, wall_share, np.concatenate([points, wall_at]), own, behind, closed)
        torn.fill(np.where(band >= len(points), wall[np.maximum(band - len(points), 0)], first + band), np.where(band >= len(points), EDGE_WALL, EDGE_SKIN))
        return
    side = ring.away * ring.steps[:, None]
    way_at, ways = unit(side + np.roll(side, 1, axis=0))[mine], unit(np.roll(ring.points, -1, axis=0) - ring.points)
    bends = along[some][dot(ways[keep[some]], ways[keep[some] - 1]) < CORNER_COS]
    bends = _apart(bends[(bends > 0) & (bends < edges)] if not closed else bends, share, 0.4 * tooth_m / length)
    teeth = max(1 + closed, int(np.ceil(length / tooth_m)))
    at = np.arange(2 * teeth + (not closed)) / (2.0 * teeth)
    spot = _along_line(share, points, at, closed)
    inside = (at > 0.0) & (at < 1.0)
    at = at + np.where(inside, _chance(spot, 1) - 0.5, 0.0) * (0.35 / teeth)
    chance = _chance(spot, 2)
    # Out by turns: the tip of a tooth, the notch after it. A bend of the edge takes the place of the points beside it.
    stands = np.where(np.arange(len(at)) % 2 == 1, 0.25 + 0.75 * chance * chance, 0.12 * chance) * LIP_DEPTHS
    clear = np.ones(len(at), dtype=bool)
    if len(bends):
        gap = np.abs(at[:, None] - share[bends][None])
        clear = (np.minimum(gap, 1.0 - gap) if closed else gap).min(axis=1) > 0.15 / teeth
        clear |= ~inside & (not closed)
    at = np.concatenate([at[clear], share[bends]])
    stands = np.concatenate([stands[clear], 0.3 * LIP_DEPTHS * _chance(points[bends], 2)])
    order = np.argsort(at, kind="stable")
    at, stands = at[order], stands[order]
    edge, inner, way = _along_line(share, points, at, closed), _along_line(wall_share, wall_at, at, closed), unit(_along_line(share, way_at, at, closed))
    lean = 0.2 + 0.55 * _chance(edge, 3)
    middle = edge + lean[:, None] * (inner - edge)
    lip = middle + (stands * depth)[:, None] * way
    first = torn.add(np.concatenate([points, lip]), np.concatenate([points, middle - TUCK_DEPTHS * depth * way]))
    here, n, m = np.concatenate([points, lip, wall_at]), len(points), len(points) + len(lip)
    skin_line, lip_line, wall_line = np.arange(n), np.arange(n, m), np.arange(m, len(here))
    band = np.concatenate([_between(share, at, here, skin_line, lip_line, closed), _between(at, wall_share, here, lip_line, wall_line, closed)])
    near = np.where(band < n, EDGE_SKIN, np.where(band < m, EDGE_LIP, EDGE_WALL))
    torn.fill(np.where(band < m, first + band, wall[np.maximum(band - m, 0)]), near)


def _apart(corners: np.ndarray, share: np.ndarray, least: float) -> np.ndarray:
    """``corners`` without those that follow another by less than ``least`` of the way."""
    out: list[int] = []
    for k in corners.tolist():
        if not out or share[k] - share[out[-1]] >= least:
            out.append(k)
    return np.array(out, dtype=np.int64)


def _plate(torn: _Torn, ring: Ring, depth: float) -> None:
    """A plate across a level opening."""
    count = len(ring.corners)
    first = torn.add(ring.points, ring.points)
    if count == 3:
        torn.fill(np.array([[first + 1, first, first + 2]]), np.array([EDGE_WALL]))
        return
    sunk = min(SUNK_SHARE * ring.width, depth) * ring.out
    middle = torn.add((ring.middle - sunk)[None], (ring.middle - 3.0 * sunk)[None])
    k = np.arange(count)
    torn.fill(np.stack([first + (k + 1) % count, first + k, np.full(count, middle)], axis=1), np.array([EDGE_SKIN, EDGE_SKIN, EDGE_WALL]))


def _backs(torn: _Torn, faces: np.ndarray, depth: float) -> None:
    """The backs ``faces`` of parts of the skin. One in the plane of another sheet that faces its way gives way to behind that."""
    first = torn.add(faces.reshape(-1, 3), (faces - depth * normals_of(faces)[:, None]).reshape(-1, 3))
    torn.fill(first + np.arange(3 * len(faces)).reshape(-1, 3), np.zeros(3), back=True)


def _collapsed(at: np.ndarray, faces: np.ndarray, rings: list[tuple[np.ndarray, np.ndarray]]) -> tuple[np.ndarray, list[np.ndarray]]:
    """``faces`` without the corners of ``rings`` (a ring's corners, and the numbers of those it keeps) that are not kept: each goes to
    the one before it. One whose faces that would turn over stays. The faces, and what each ring kept."""
    spots, now = at.tolist(), faces.tolist()
    round_corner: dict[int, list[int]] = {}
    wanted = np.zeros(len(at), dtype=bool)
    for corners, _ in rings:
        wanted[corners] = True
    for f in np.flatnonzero(wanted[faces].any(axis=1)).tolist():
        for c in now[f]:
            round_corner.setdefault(c, []).append(f)

    def normal(face: list[int]) -> tuple[float, float, float]:
        (ax, ay, az), (bx, by, bz), (cx, cy, cz) = (spots[c] for c in face)
        ux, uy, uz, vx, vy, vz = bx - ax, by - ay, bz - az, cx - ax, cy - ay, cz - az
        return uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx

    first = {f: normal(now[f]) for some in round_corner.values() for f in some}
    kept = []
    for corners, keep in rings:
        stays, mine, last = set(keep.tolist()), [], -1
        for k, c in enumerate(corners.tolist()):
            if k not in stays:
                moved = {f: [last if v == c else v for v in now[f]] for f in round_corner.get(c, []) if now[f]}
                left = {f: face for f, face in moved.items() if len(set(face)) == 3}
                if all(_turns_little(first[f], normal(face)) for f, face in left.items()):
                    for f in moved:
                        now[f] = left.get(f, [])
                    round_corner.setdefault(last, []).extend(left)
                    continue
            mine.append(k)
            last = c
        kept.append(np.array(mine))
    return np.array([f for f in now if f], dtype=np.int64).reshape(-1, 3), kept


def _turns_little(one: tuple[float, float, float], two: tuple[float, float, float]) -> bool:
    along, size_one, size_two = (sum(a * b for a, b in zip(u, v, strict=True)) for u, v in ((one, two), (one, one), (two, two)))
    return size_two < 1e-6 or (along > 0.0 and along * along > TURN_COS**2 * size_one * size_two)


def _walls(torn: _Torn, skin: Skin, sheets: list[int], runs: dict[int, list[Run]], depth: float) -> None:
    """The wall behind every one of ``sheets``, and the rims along the ``runs`` of its rings (by the ring's number)."""
    walled = np.zeros(len(skin.tris), dtype=bool)
    walled[sheets] = True
    mine = [k for k, ring in enumerate(skin.rings) if walled[ring.sheet]]
    # The wall's edge is coarser than the skin's.
    joined, kept = _collapsed(skin.at, skin.faces[walled[skin.sheet]], [(skin.rings[k].corners, _kept(skin.rings[k], runs.get(k, []), depth)) for k in mine])
    keeps = dict(zip(mine, kept, strict=True))
    faces, places, count = [joined], [skin.at], len(skin.at)
    for k in mine:
        if k not in runs and skin.rings[k].lidded:  # nobody sees into it: the wall runs on behind
            some = skin.rings[k].corners[keeps[k]]
            faces.append(np.stack([np.roll(some, -1), some, np.full(len(some), count)], axis=1))
            places.append(skin.rings[k].middle[None])
            count += 1
    every, joined = np.concatenate(places), np.concatenate(faces)
    edge = np.unique(np.concatenate([skin.rings[k].corners[keep] for k, keep in keeps.items() if k in runs] or [np.zeros(0, dtype=np.int64)]))
    used = np.unique(np.concatenate([edge, joined.reshape(-1)]))
    at, index = every[used], np.searchsorted(used, joined)
    at, index = _thinned(at, index, max(int(WALL_SHARE * len(index)), min(WALL_SHARE_FEW, len(index))), np.searchsorted(used, edge))
    move = _inset(at, index, depth)
    size = np.sqrt(dot(move, move))
    way = unit(move)
    room = _room(at, way, size / THIN_SHARE, skin.whole)
    move = way * np.minimum(size, THIN_SHARE * room)[:, None]
    first = torn.add(at + move, at)
    torn.fill(first + index[:, ::-1], np.zeros(3), smooth=True)
    for k in sorted(runs):
        if k in keeps:
            wall = first + np.searchsorted(edge, skin.rings[k].corners[keeps[k]])
            for run in runs[k]:
                _rim(torn, skin.rings[k], run, keeps[k], wall, (at + move)[wall - first], depth)


def _thinned(at: np.ndarray, faces: np.ndarray, target: int, edge: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The sheets ``faces`` thinned to about ``target`` faces, the corners ``edge`` first in the new list and where they were."""
    alone = np.setdiff1d(edge, faces)  # its faces were slivers: no wall there, but the rim still ends on it
    held = np.setdiff1d(edge, alone)
    rest = np.setdiff1d(faces, held)
    place = np.empty(len(at), dtype=np.int64)
    place[np.concatenate([held, rest])] = np.arange(len(held) + len(rest))
    v, f = decimate(np.concatenate([at[held], at[rest]]), place[faces], target, rounds=THIN_ROUNDS)  # an open edge's corners stay where they are
    v[len(held):] = np.round(v[len(held):], 4)
    spot = np.empty(len(edge), dtype=np.int64)
    spot[np.isin(edge, held)] = np.arange(len(held))
    spot[np.isin(edge, alone)] = np.arange(len(v), len(v) + len(alone))
    v = np.concatenate([v, at[alone]])
    order = np.concatenate([spot, np.setdiff1d(np.arange(len(v)), spot)])
    back = np.empty(len(v), dtype=np.int64)
    back[order] = np.arange(len(v))
    return v[order], back[f]


def _sheet_faces(skin: Skin) -> tuple[dict[int, float], dict[int, np.ndarray]]:
    """Of every sheet with an opening, how large it is (its box's diagonal) and its faces in ``skin.whole``."""
    order = np.argsort(skin.sheet, kind="stable")
    sheets = sorted({r.sheet for r in skin.rings})
    first, last = (np.searchsorted(skin.sheet[order], sheets, side=s).tolist() for s in ("left", "right"))
    sizes, whole = {}, {}
    for sheet, a, b in zip(sheets, first, last, strict=True):
        at = skin.tris[order[a:b]].reshape(-1, 3)
        box = at.max(axis=0) - at.min(axis=0)
        sizes[sheet], whole[sheet] = float(np.sqrt(dot(box, box))), np.unique(skin.origin[order[a:b]])
    return sizes, whole


def unfit(tris: np.ndarray, whole: np.ndarray) -> np.ndarray:
    """Which of the new faces ``tris`` lie in the plane of a face of the skin (``whole``) that faces the same way and overlaps it, where
    the two would flicker."""
    gap = FLICKER_GAP_M + 0.005
    both, new = np.concatenate([tris, whole]), np.arange(len(tris) + len(whole)) < len(tris)
    normal = normals_of(both)
    _, way = np.unique(np.round(normal, NORMAL_DECIMALS) + 0.0, axis=0, return_inverse=True)
    level = np.floor(dot(normal, both[:, 0]) / gap).astype(np.int64)
    key = way.reshape(-1) * (int(np.ptp(level)) + 4 if len(level) else 1) + level - (int(level.min()) if len(level) else 0) + 1
    near = lambda some, others: np.isin(some, np.concatenate([others - 1, others, others + 1]))  # noqa: E731
    rows = np.flatnonzero(np.where(new, near(key, key[~new]), near(key, key[new])))  # most faces share their plane with none of the others
    area = np.zeros(len(both))
    for i, j, _, _, _, shared, _ in _fights(both[rows], new[rows].astype(np.int64), gap, measured=True):
        area[rows[i] if new[rows[i]] else rows[j]] += shared
    return np.flatnonzero(area > UNFIT_M2)


def _pruned(torn: _Torn, whole: np.ndarray, depth: float) -> None:
    """Leaves out the new faces nobody sees behind the skin ``whole``, and those that only hide it, such as the wall of a lining close
    under a hull's skin where it comes out through that. What then shows of the skin's back gets a back."""
    reach = lambda: np.where((torn.edge.max(axis=1) > EDGE_WALL) | torn.back, SIGHT_GAP_M, HIDES_DEPTHS * depth)  # noqa: E731
    shown, over, bare = in_sight(torn.at[torn.faces], whole, reach())
    near = np.zeros(len(torn.at), dtype=bool)
    near[torn.faces[shown]] = True
    torn.keep((near[torn.faces].sum(axis=1) >= 2) & ~over)
    if over.any():
        bare = in_sight(torn.at[torn.faces], whole, reach())[2]
    if bare.any():  # beside a run too short for a rim, say
        _backs(torn, whole[bare][:, ::-1], depth)
        torn.join()


def closing_faces(corners: np.ndarray, depth: float) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """What closes the triangles ``corners`` (n, 3, 3): the new faces, their corners' normals and their nearness to the torn lip."""
    skin = Skin(corners)
    torn, backs, walled = _Torn(), [], []
    sizes, whole = _sheet_faces(skin)
    small = {sheet: size <= PANEL_DEPTHS * depth for sheet, size in sizes.items()}
    bridge_m = TOOTH_DEPTHS * depth
    first_look, _ = seen(skin)
    # A narrow opening gets a plate, and one nobody looks into a wall that runs on behind it. What still shows with those shut needs more.
    plates = {k for k, r in enumerate(skin.rings) if r.lidded and (small[r.sheet] or r.width < WIDE_DEPTHS * depth) and _runs(r, first_look[k], bridge_m)}
    # Where one nobody looks into is seen from outside as a hole right through the chunk, it needs a plate too.
    plates |= {k for k, r in enumerate(skin.rings) if r.lidded and not first_look[k].any()}
    look, back_m2 = seen(skin, [skin.rings[k] for k in sorted(plates)])
    runs = {k: some for k, r in enumerate(skin.rings) if k not in plates and (some := _runs(r, look[k], bridge_m))}
    broken = {skin.rings[k].sheet for k in runs}
    body = dict.fromkeys(sizes, False) | {r.sheet: True for r in skin.rings if r.lidded and r.width >= WIDE_DEPTHS * depth}
    thin: set[int] = set()
    for sheet in sorted(sizes):
        if sheet not in broken and not shows(back_m2[sheet]):
            continue
        if small[sheet] or (len(whole[sheet]) <= PANEL_FACES and not body[sheet]):
            thin.add(sheet)
            backs.append(skin.whole[whole[sheet]][:, ::-1])
        else:
            walled.append(sheet)
    runs = {k: some for k, some in runs.items() if skin.rings[k].sheet not in thin}
    for k in sorted(plates):
        _plate(torn, skin.rings[k], depth)
    if walled:
        _walls(torn, skin, walled, _teeth(skin.rings, runs, depth), depth)
    if backs:
        _backs(torn, np.concatenate(backs), depth)
    torn.join()
    if skin.rings:
        _pruned(torn, skin.whole, depth)
    look_at = np.arange(len(torn.faces))
    for step in CLEAR_STEPS:
        look_at = look_at[unfit(torn.at[torn.faces[look_at]], skin.whole)]
        if not len(look_at):
            break
        moved = np.zeros(len(torn.at), dtype=bool)
        moved[torn.faces[look_at]] = True
        torn.at[moved] += step * (torn.rest[moved] - torn.at[moved])
        look_at = np.flatnonzero(moved[torn.faces].any(axis=1))  # only these can lie anywhere new
    # What still lies in the skin's plane has the skin there already.
    fit = np.ones(len(torn.faces), dtype=bool)
    fit[look_at[unfit(torn.at[torn.faces[look_at]], skin.whole)]] = False
    return torn.at[torn.faces][fit], torn.normals()[fit], torn.edge[fit]


def closing(primitives: Sequence[GlbPrimitive], depth: float) -> GlbPrimitive | None:
    """The torn-metal surface that closes a chunk drawn as ``primitives``; None for a chunk with no opening in sight."""
    corners = np.concatenate([p.positions[p.indices].reshape(-1, 3, 3) for p in primitives if len(p.indices)]).astype(float)
    tris, shade, edge = closing_faces(corners, depth)
    if not len(tris):
        return None
    rows = np.concatenate([tris.reshape(-1, 3), np.round(shade.reshape(-1, 3), 4), edge.reshape(-1, 1)], axis=1).astype(np.float32)
    unique, inverse = np.unique(rows + np.float32(0.0), axis=0, return_inverse=True)
    uv = np.concatenate([unique[:, 6:], np.zeros((len(unique), 1), dtype=np.float32)], axis=1)
    return GlbPrimitive(unique[:, :3], unique[:, 3:6], uv, inverse.reshape(-1), TORN_SURFACE)


__all__ = ["TORN_SURFACE", "closing", "closing_faces", "open_edges", "unfit", "wall_depth", "weld"]
