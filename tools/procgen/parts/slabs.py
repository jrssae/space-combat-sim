"""Flat-sided shells built from measured slabs (M10-T97; the EA crew shuttle, ``parts/ea_shuttle.py``).

A flat-sided shell changes shape only at the planes through its corners. Its table is a stack of slabs across one axis; each slab
holds its section's outlines as corners, where the slab starts and where it ends, in the same order (written by
``tools/refview/ea_shuttle_measure.py``). The skin is the walls between the two sections of every slab, and at each plane the part
of one slab's section the next does not cover: an end face, or a step.

``lean`` thins a table (T94): corners and planes the rest stands in for within a tolerance are left out of the mesh, while the
burial volumes, the hit boxes and the masses keep the whole table.
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass, field

import numpy as np

from ..core.portable_math import hypot

# (u, v) of a section across each axis, as the measure script and ``tools/refview/sections.py`` see it
PLANE_AXES = {0: (2, 1), 1: (0, 2), 2: (0, 1)}
EPS = 1e-6
FACET_TURN = 0.02  # faces whose normals differ by less lie in one side
FACET_STEP_M = 0.01
MIN_AREA_M2 = 1e-8
WELD_M = 1e-5
# Thinning reads its shell's corners on this grid (metres, as decimals), and decides on distances rounded to the second: a last
# bit that differs between machines, or between two mirrored corners, then neither keeps another corner nor turns a ring, and
# equal choices go to the first.
LEAN_GRID_DIGITS = 7
LEAN_DECIDE_DIGITS = 9
PACK_EDGES = 6  # how many of a patch's longest edges are tried as its box's side
PACK_FULL = 0.5  # a side filling less of its box than this is cut into its patches
PACK_TOUCH_M = 0.05


@dataclass(frozen=True)
class Slab:
    """One slab: from ``t0`` to ``t1`` along the shell's axis; each outline (n, 4): u, v at the start, u, v at the end, the
    solid on its left."""

    t0: float
    t1: float
    outlines: tuple[np.ndarray, ...]


@dataclass(frozen=True)
class Shell:
    """One measured shell: its stacking axis and slabs, in order, in its own frame (the ship's unless the shell lies askew)."""

    axis: int
    slabs: tuple[Slab, ...]
    frame: np.ndarray = field(default_factory=lambda: np.eye(3))  # the axes the slabs are measured along, as rows

    @staticmethod
    def of(entry: dict) -> Shell:
        slabs = tuple(Slab(float(t0), float(t1), tuple(np.asarray(o, dtype=float) for o in outlines)) for t0, t1, outlines in entry["slabs"])
        return Shell(int(entry["axis"]), slabs, np.asarray(entry.get("frame", np.eye(3)), dtype=float))

    def bounds(self) -> tuple[np.ndarray, np.ndarray]:
        u, v = PLANE_AXES[self.axis]
        corners = []
        for s in self.slabs:
            for o in s.outlines:
                corners += [_in_space(self.axis, o[:, :2], s.t0), _in_space(self.axis, o[:, 2:], s.t1)]
        flat = np.concatenate(corners) @ self.frame
        return flat.min(axis=0), flat.max(axis=0)


def _in_space(axis: int, uv: np.ndarray, t: float) -> np.ndarray:
    u, v = PLANE_AXES[axis]
    out = np.zeros((len(uv), 3))
    out[:, u], out[:, v], out[:, axis] = uv[:, 0], uv[:, 1], t
    return out


# --- walls ---------------------------------------------------------------------------------------------------------------------
def wall_triangles(shell: Shell) -> np.ndarray:
    """The walls of every slab, faces outward: (n, 3, 3)."""
    e = np.zeros(3)
    e[shell.axis] = 1.0
    out = []
    for slab in shell.slabs:
        for o in slab.outlines:
            a, b = _in_space(shell.axis, o[:, :2], slab.t0), _in_space(shell.axis, o[:, 2:], slab.t1)
            j = np.roll(np.arange(len(o)), -1)
            along = (a[j] - a) + (b[j] - b)  # both ends run the same way; one may be a point
            normal = np.cross(along, e)  # out of the solid, which lies to the outline's left
            for tri in (np.stack([a, a[j], b[j]], axis=1), np.stack([a, b[j], b], axis=1)):
                n = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
                flip = (n * normal).sum(axis=1) < 0.0
                tri[flip] = tri[flip][:, ::-1]
                out.append(tri[np.linalg.norm(n, axis=1) > 2.0 * MIN_AREA_M2])
    return np.concatenate(out) @ shell.frame if out else np.zeros((0, 3, 3))


# --- end faces and steps -----------------------------------------------------------------------------------------------------
def _crossings(p: np.ndarray, q: np.ndarray) -> list[float]:
    """The v of every point where two of the segments p[i] to q[i] cross away from their ends."""
    out = []
    d = q - p
    for i in range(len(p)):
        r = p - p[i]
        den = d[i, 0] * d[:, 1] - d[i, 1] * d[:, 0]
        ok = np.abs(den) > 1e-12
        s = np.where(ok, (r[:, 0] * d[:, 1] - r[:, 1] * d[:, 0]) / np.where(ok, den, 1.0), -1.0)
        t = np.where(ok, (r[:, 0] * d[i, 1] - r[:, 1] * d[i, 0]) / np.where(ok, den, 1.0), -1.0)
        hit = ok & (s > 1e-6) & (s < 1.0 - 1e-6) & (t > 1e-6) & (t < 1.0 - 1e-6)
        out.extend((p[i, 1] + s[hit] * d[i, 1]).tolist())
    return out


def step_faces(before: Sequence[np.ndarray], after: Sequence[np.ndarray]) -> tuple[np.ndarray, np.ndarray]:
    """Where two sets of outlines in one plane differ: the faces only ``before`` covers and the faces only ``after`` covers, each
    as triangles in the plane, (n, 3, 2)."""
    rings = [(np.asarray(r, dtype=float), 0) for r in before] + [(np.asarray(r, dtype=float), 1) for r in after]
    if not rings:
        return np.zeros((0, 3, 2)), np.zeros((0, 3, 2))
    p = np.concatenate([r for r, _ in rings])
    q = np.concatenate([np.roll(r, -1, axis=0) for r, _ in rings])
    return _edge_faces(p, q, np.concatenate([np.full(len(r), w) for r, w in rings]))


def _edge_faces(p: np.ndarray, q: np.ndarray, which: np.ndarray, line: np.ndarray | None = None) -> tuple[np.ndarray, np.ndarray]:
    """The faces only the edges of set 0 enclose and those only set 1's enclose (edges from ``p`` to ``q``). Cut into strips
    between every corner's height; a strip's pieces are joined up the plane where they run between the same two edges
    (``line``: for each edge, the edge standing for its whole line, so a side cut into many edges still bounds one piece)."""
    line = np.arange(len(p)) if line is None else line
    rising = q[:, 1] > p[:, 1]
    lo, hi = np.where(rising[:, None], p, q), np.where(rising[:, None], q, p)
    sign = np.where(rising, 1, -1)
    slanted = hi[:, 1] - lo[:, 1] > EPS
    levels = np.unique(np.round(np.concatenate([p[:, 1], _crossings(p[slanted], q[slanted])]), 6))
    open_: dict[tuple[int, int, int], list[float]] = {}  # (left edge, right edge, side) -> the v it runs from and to so far
    done: list[tuple[int, np.ndarray]] = []

    def close(key: tuple[int, int, int], top: float) -> None:
        v0, _ = open_.pop(key)
        i, j, side = key
        at = lambda k, v: lo[k, 0] + (v - lo[k, 1]) / (hi[k, 1] - lo[k, 1]) * (hi[k, 0] - lo[k, 0])  # noqa: E731
        done.append((side, np.array([[at(i, v0), v0], [at(j, v0), v0], [at(j, top), top], [at(i, top), top]])))

    for v0, v1 in zip(levels[:-1], levels[1:], strict=True):
        live: set[tuple[int, int, int]] = set()
        if v1 - v0 > EPS:
            mid = 0.5 * (v0 + v1)
            on = np.flatnonzero(slanted & (lo[:, 1] <= mid) & (hi[:, 1] >= mid))
            at_mid = lo[on, 0] + (mid - lo[on, 1]) / (hi[on, 1] - lo[on, 1]) * (hi[on, 0] - lo[on, 0])
            order = np.argsort(at_mid, kind="stable")
            on, at_mid = on[order], at_mid[order]
            wind = [0, 0]
            run: list[int] | None = None  # the face being crossed: its left edge, its right edge so far, its side
            for n, k in enumerate(on[:-1]):
                wind[which[k]] += sign[k]
                if at_mid[n + 1] - at_mid[n] <= EPS:
                    continue  # two edges on one line: nothing between them
                side = -1 if (wind[0] != 0) == (wind[1] != 0) else (0 if wind[0] != 0 else 1)
                if run is not None and run[2] == side:
                    run[1] = int(line[on[n + 1]])
                    continue
                if run is not None:
                    live.add((run[0], run[1], run[2]))
                run = [int(line[k]), int(line[on[n + 1]]), side] if side >= 0 else None
            if run is not None:
                live.add((run[0], run[1], run[2]))
        for key in [k for k in open_ if k not in live or abs(open_[k][1] - v0) > EPS]:
            close(key, open_[key][1])
        for key in live:
            if key in open_:
                open_[key][1] = v1
            else:
                open_[key] = [v0, v1]
    for key in list(open_):
        close(key, open_[key][1])
    faces = ([], [])
    for side, quad in done:
        for tri in (quad[[0, 1, 2]], quad[[0, 2, 3]]):
            d1, d2 = tri[1] - tri[0], tri[2] - tri[0]
            if abs(d1[0] * d2[1] - d1[1] * d2[0]) > 2.0 * MIN_AREA_M2:
                faces[side].append(tri)
    return tuple(np.array(f).reshape(-1, 3, 2) for f in faces)  # type: ignore[return-value]


def face_triangles(shell: Shell) -> np.ndarray:
    """The shell's faces across its axis, outward: its two ends, and at each plane between the step from one slab to the next."""
    e = np.zeros(3)
    e[shell.axis] = 1.0
    out = []
    planes = [(None, shell.slabs[0])] + list(zip(shell.slabs[:-1], shell.slabs[1:], strict=True)) + [(shell.slabs[-1], None)]
    for a, b in planes:
        apart = a is not None and b is not None and b.t0 - a.t1 > EPS  # a gap in the stack: both sides are ends
        for first, second in (((a, None), (None, b)) if apart else ((a, b),)):
            t = first.t1 if first is not None else second.t0
            back, front = step_faces([o[:, 2:] for o in first.outlines] if first else [], [o[:, :2] for o in second.outlines] if second else [])
            for faces, way in ((back, 1.0), (front, -1.0)):
                if not len(faces):
                    continue
                tri = np.stack([_in_space(shell.axis, f, t) for f in faces])
                n = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
                flip = (n @ e) * way < 0.0
                tri[flip] = tri[flip][:, ::-1]
                out.append(tri)
    return np.concatenate(out) @ shell.frame if out else np.zeros((0, 3, 3))


def triangles(shell: Shell) -> np.ndarray:
    """The whole skin of a shell, faces outward: (n, 3, 3)."""
    return np.concatenate([wall_triangles(shell), face_triangles(shell)])


# --- inside test, area -------------------------------------------------------------------------------------------------------
def contains(shell: Shell, points: np.ndarray, margin: float = 0.0) -> np.ndarray:
    """Which points lie inside the shell, deeper than ``margin`` under its walls and its two ends."""
    world = np.asarray(points, dtype=float).reshape(-1, 3)
    p = world @ shell.frame.T
    u, v = PLANE_AXES[shell.axis]
    t = p[:, shell.axis]
    out = np.zeros(len(p), dtype=bool)
    for slab in shell.slabs:
        idx = np.flatnonzero((t >= slab.t0) & (t <= slab.t1) & (t >= shell.slabs[0].t0 + margin) & (t <= shell.slabs[-1].t1 - margin))
        if not len(idx):
            continue
        f = ((t[idx] - slab.t0) / max(slab.t1 - slab.t0, EPS))[:, None, None]
        q = p[idx][:, None, [u, v]]
        wind = np.zeros(len(idx), dtype=int)
        near = np.zeros(len(idx), dtype=bool)
        for o in slab.outlines:
            # Each point against the section at its own depth: the outline there, a blend of the slab's two.
            a = (1.0 - f) * o[None, :, :2] + f * o[None, :, 2:]
            b = np.roll(a, -1, axis=1)
            d = b - a
            rising = d[:, :, 1] > 0.0
            span = (q[:, :, 1] >= np.minimum(a[:, :, 1], b[:, :, 1])) & (q[:, :, 1] < np.maximum(a[:, :, 1], b[:, :, 1]))
            x = a[:, :, 0] + (q[:, :, 1] - a[:, :, 1]) / np.where(np.abs(d[:, :, 1]) < 1e-12, 1.0, d[:, :, 1]) * d[:, :, 0]
            wind += np.where(span & (x > q[:, :, 0]), np.where(rising, 1, -1), 0).sum(axis=1)
            if margin > 0.0:
                s = np.clip(((q - a) * d).sum(axis=2) / np.maximum((d * d).sum(axis=2), 1e-12), 0.0, 1.0)
                near |= (np.linalg.norm(a + s[:, :, None] * d - q, axis=2) < margin).any(axis=1)
        out[idx] = (wind != 0) & ~near
    return out


def skin_area(shell: Shell) -> float:
    """A shell's skin (m2), from its whole table: what its share of the mass goes by."""
    tris = triangles(shell)
    return float(0.5 * np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1).sum())


def cut(tris: np.ndarray, axis: int, lo: float, hi: float) -> tuple[np.ndarray, np.ndarray]:
    """The part of a closed skin between two planes across ``axis``, closed again at each plane it was cut at (a hull cut into
    its break-up chunks), and which of its triangles are those new faces."""
    new = np.zeros(len(tris), dtype=bool)
    for at, keep in ((lo, 1.0), (hi, -1.0)):
        if not np.isfinite(at):
            continue
        d = (tris[:, :, axis] - at) * keep
        d[np.abs(d) < EPS] = 0.0
        whole = (d >= 0.0).all(axis=1) & (d > 0.0).any(axis=1)
        kept, edges, new = [tris[whole]], [], new[whole]
        for tri, dist in zip(tris[(d > 0.0).any(axis=1) & (d < 0.0).any(axis=1)], d[(d > 0.0).any(axis=1) & (d < 0.0).any(axis=1)], strict=True):
            ring, on = [], []
            for i in range(3):
                j = (i + 1) % 3
                if dist[i] >= 0.0:
                    ring.append(tri[i])
                if dist[i] * dist[j] < 0.0:
                    ring.append(tri[i] + dist[i] / (dist[i] - dist[j]) * (tri[j] - tri[i]))
                    on.append(len(ring) - 1)
                elif dist[i] == 0.0:
                    on.append(len(ring) - 1)
            kept.append(np.array([[ring[0], ring[k], ring[k + 1]] for k in range(1, len(ring) - 1)]))
            # The cut's edge, the way the kept part's rim runs: every face then winds the section the same way round.
            a, b = on[0], on[-1]
            edges.append((ring[b], ring[a]) if (a + 1) % len(ring) == b else (ring[a], ring[b]))
        tris = np.concatenate(kept)
        new = np.concatenate([new, np.zeros(len(tris) - len(new), dtype=bool)])
        if edges:
            u, v = PLANE_AXES[axis]
            seg = np.array(edges)[:, :, [u, v]]
            _, flat = _edge_faces(seg[:, 0], seg[:, 1], np.ones(len(seg), dtype=int))
            cap = np.stack([_in_space(axis, f, at) for f in flat]) if len(flat) else np.zeros((0, 3, 3))
            n = np.cross(cap[:, 1] - cap[:, 0], cap[:, 2] - cap[:, 0])[:, axis]
            cap[n * keep > 0.0] = cap[n * keep > 0.0][:, ::-1]  # facing out of the kept part
            tris = np.concatenate([tris, cap])
        new = np.concatenate([new, np.ones(len(tris) - len(new), dtype=bool)])
    return tris, new


def flat_sides(tris: np.ndarray) -> np.ndarray:
    """The same skin with every flat side drawn in as few triangles as its rim asks for: slabs cut a long side into a strip per
    slab, which the picture does not need."""
    chart, uv = facet_charts(tris)
    out = []
    for c in np.unique(chart):
        faces = tris[chart == c]
        if len(faces) < 3:
            out.append(faces)
            continue
        n = np.cross(faces[:, 1] - faces[:, 0], faces[:, 2] - faces[:, 0]).sum(axis=0)
        n /= np.linalg.norm(n)
        e1 = np.cross(n, np.eye(3)[int(np.argmin(np.abs(n)))])
        e1 /= np.linalg.norm(e1)
        e2 = np.cross(n, e1)
        depth = float((faces.reshape(-1, 3) @ n).mean())
        best = faces
        for a, b in ((e1, e2), (e2, -e1)):
            flat = np.stack([faces @ a, faces @ b], axis=2)
            p, q = flat.reshape(-1, 2), np.roll(flat, -1, axis=1).reshape(-1, 2)
            # An edge two faces share runs both ways: it bounds nothing.
            key = np.round(np.concatenate([p, q], axis=1) / WELD_M).astype(np.int64)
            back = {tuple(k) for k in np.concatenate([key[:, 2:], key[:, :2]], axis=1).tolist()}
            rim = np.array([tuple(k) not in back for k in key.tolist()])
            p, q = p[rim], q[rim]
            if not len(p):
                continue
            d = q - p
            d /= np.maximum(np.linalg.norm(d, axis=1), 1e-12)[:, None]
            d[(d[:, 1] < 0.0) | ((d[:, 1] == 0.0) & (d[:, 0] < 0.0))] *= -1.0
            lines = np.round(np.column_stack([d / 1e-3, (p[:, 0] * d[:, 1] - p[:, 1] * d[:, 0]) / 1e-3])).astype(np.int64)
            _, line = np.unique(lines, axis=0, return_inverse=True)
            line = line.reshape(-1)
            # The steepest edge speaks for its line: the strips are read off it.
            steep = np.lexsort((np.abs(q[:, 1] - p[:, 1]), line))
            first = steep[np.r_[np.flatnonzero(np.diff(line[steep])), len(steep) - 1]]
            with np.errstate(all="ignore"):
                _, again = _edge_faces(p, q, np.ones(len(p), dtype=int), first[line])
            if not np.isfinite(again).all():
                continue
            if len(again) >= len(best):
                continue
            lifted = again[:, :, :1] * a + again[:, :, 1:] * b + depth * n
            turned = np.cross(lifted[:, 1] - lifted[:, 0], lifted[:, 2] - lifted[:, 0]) @ n < 0.0
            lifted[turned] = lifted[turned][:, ::-1]
            if abs(_area3(lifted) - _area3(faces)) <= 1e-3 * max(_area3(faces), 1e-6) + 1e-5:
                best = lifted
        out.append(best)
    return np.concatenate(out)


def _area3(tris: np.ndarray) -> float:
    return float(0.5 * np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1).sum())


# --- atlas charts ------------------------------------------------------------------------------------------------------------
def facet_charts(tris: np.ndarray, pack: bool = False) -> tuple[np.ndarray, np.ndarray]:
    """A chart per flat side of a skin: for each triangle its chart's number and its corners laid flat in that side's plane
    (metres), so the atlas packs a few whole sides, not thousands of single faces. ``pack``: laid out for the atlas, each side
    turned to its narrowest box and a side in far-apart patches given a chart per patch."""
    normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    normal /= np.maximum(np.linalg.norm(normal, axis=1), 1e-12)[:, None]
    offset = (normal * tris[:, 0]).sum(axis=1)
    key = np.round(np.concatenate([normal / FACET_TURN, offset[:, None] / FACET_STEP_M], axis=1)).astype(np.int64)
    _, chart = np.unique(key, axis=0, return_inverse=True)
    chart = chart.reshape(-1)
    uv = np.zeros((len(tris), 3, 2))
    out = chart.copy()
    for c in np.unique(chart):
        faces = np.flatnonzero(chart == c)
        n = normal[faces].mean(axis=0)
        lead = np.eye(3)[int(np.argmin(np.abs(n)))]
        e1 = np.cross(n, lead)
        e1 /= np.linalg.norm(e1)
        e2 = np.cross(n, e1)
        flat = np.stack([tris[faces] @ e1, tris[faces] @ e2], axis=-1)
        if not pack:
            uv[faces] = flat
            continue
        for patch in patches(flat):
            uv[faces[patch]] = narrowest(flat[patch])
            out[faces[patch]] = out.max() + 1
    return (np.unique(out, return_inverse=True)[1].reshape(-1) if pack else chart), uv


def _box_area(flat: np.ndarray) -> float:
    return float(np.prod(np.ptp(flat.reshape(-1, 2), axis=0)))


def narrowest(flat: np.ndarray) -> np.ndarray:
    """A flat patch turned so the box round it is smallest: square to one of its longer edges."""
    edges = (np.roll(flat, -1, axis=1) - flat).reshape(-1, 2)
    longest = edges[np.argsort((edges**2).sum(axis=1))[::-1][:PACK_EDGES]]
    best = flat
    for d in longest:
        length = float(np.linalg.norm(d))
        if length < EPS:
            continue
        c, s = d / length
        turned = flat @ np.array([[c, -s], [s, c]])
        if _box_area(turned) < _box_area(best) - 1e-9:
            best = turned
    return best


def patches(flat: np.ndarray) -> list[np.ndarray]:
    """A flat side's triangles by patch, where the side lies in patches that leave most of the box round it empty; else whole."""
    whole = [np.arange(len(flat))]
    area = 0.5 * np.abs(np.cross(np.pad(flat[:, 1] - flat[:, 0], ((0, 0), (0, 1))), np.pad(flat[:, 2] - flat[:, 0], ((0, 0), (0, 1))))[:, 2]).sum()
    if len(flat) < 2 or area > PACK_FULL * _box_area(narrowest(flat)):
        return whole
    # Patches by touch: triangles whose boxes, grown a little, overlap (the mesh shares no corners to follow).
    lo, hi = flat.min(axis=1) - PACK_TOUCH_M, flat.max(axis=1) + PACK_TOUCH_M
    group = np.arange(len(flat))
    changed = True
    while changed:
        changed = False
        for i in range(len(flat)):
            near = np.flatnonzero(np.all((lo <= hi[i]) & (hi >= lo[i]), axis=1))
            low = group[near].min()
            if (group[near] != low).any():
                group[np.isin(group, group[near])] = low
                changed = True
    return [np.flatnonzero(group == g) for g in np.unique(group)]


def flat_chart(tris: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """One chart for a small fitting: its corners seen along its shortest side (its faces may share texels)."""
    span = np.ptp(tris.reshape(-1, 3), axis=0)
    a, b = np.argsort(span)[::-1][:2]
    return np.zeros(len(tris), dtype=np.int64), tris[:, :, [a, b]]


# --- thinning (T94) ----------------------------------------------------------------------------------------------------------
def _off_line(p: np.ndarray, i: int, j: int, k: int) -> float:
    d = p[k] - p[i]
    length = float(hypot(*d))
    if length < 1e-9:
        return float(hypot(*(p[j] - p[i])))
    s = float(np.clip((p[j] - p[i]) @ d / length**2, 0.0, 1.0))
    return float(hypot(*(p[j] - p[i] - s * d)))


def _lean_outline(o: np.ndarray, tol: float) -> np.ndarray:
    """An outline without the corners that lie within ``tol`` of the line through their kept neighbours, at both ends of the slab."""
    keep = list(range(len(o)))
    changed = True
    while changed and len(keep) > 3:
        changed = False
        # Half way through the slab too: a corner can sit on both end lines and still stand off the wall between them.
        cost = [max(_off_line(part, keep[m - 1], keep[m], keep[(m + 1) % len(keep)]) for part in (o[:, :2], o[:, 2:], 0.5 * (o[:, :2] + o[:, 2:])))
                for m in range(len(keep))]  # fmt: skip
        cost = np.round(cost, LEAN_DECIDE_DIGITS)
        m = int(np.argmin(cost))
        if cost[m] < tol:
            keep.pop(m)
            changed = True
    return o[keep]


def _same(a: np.ndarray, b: np.ndarray, tol: float) -> np.ndarray | None:
    """``b`` turned to start at ``a``'s first corner, if the two rings are the same within ``tol``."""
    if len(a) != len(b):
        return None
    start = int(np.argmin(np.round(np.linalg.norm(b - a[0], axis=1), LEAN_DECIDE_DIGITS)))
    turned = np.roll(b, -start, axis=0)
    return turned if float(np.abs(turned - a).max()) < tol else None


def lean(shell: Shell, tol: float) -> Shell:
    """The shell thinned: corners within ``tol`` of their neighbours' line dropped, and two slabs made one where the second goes
    on from the first, corner for corner, in a straight line within ``tol``."""
    slabs = [Slab(s.t0, s.t1, tuple(r for r in (_lean_outline(np.round(o, LEAN_GRID_DIGITS) + 0.0, tol) for o in s.outlines) if len(r) >= 3))
             for s in shell.slabs]
    out: list[Slab] = []
    for s in slabs:
        if not s.outlines:
            continue
        if out and abs(out[-1].t1 - s.t0) < EPS and len(out[-1].outlines) == len(s.outlines):
            a = out[-1]
            share = (a.t1 - a.t0) / (s.t1 - a.t0)
            joined = []
            for oa, ob in zip(a.outlines, s.outlines, strict=True):
                turned = None if len(oa) != len(ob) else _same(oa[:, 2:], ob[:, :2], tol)
                if turned is None:
                    break
                ob = np.roll(ob, -int(np.argmin(np.round(np.linalg.norm(ob[:, :2] - oa[0, 2:], axis=1), LEAN_DECIDE_DIGITS))), axis=0)
                straight = (1.0 - share) * oa[:, :2] + share * ob[:, 2:]
                if float(np.abs(straight - oa[:, 2:]).max()) >= tol:
                    break
                joined.append(np.concatenate([oa[:, :2], ob[:, 2:]], axis=1))
            else:
                out[-1] = Slab(a.t0, s.t1, tuple(joined))
                continue
        out.append(s)
    return Shell(shell.axis, tuple(Slab(s.t0, s.t1, tuple(np.round(o, LEAN_GRID_DIGITS) + 0.0 for o in s.outlines)) for s in out),
                 shell.frame)


__all__ = ["PLANE_AXES", "Shell", "Slab", "contains", "face_triangles", "facet_charts", "flat_chart", "lean", "narrowest", "patches", "skin_area", "split", "step_faces",
           "triangles", "wall_triangles"]
