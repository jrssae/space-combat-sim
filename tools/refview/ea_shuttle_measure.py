"""Measure the EA crew shuttle's parts off its reference STL into the generator's table (``parts/ea_shuttle_data.json``; M10-T97).

The reference (``references/EA Shuttle.stl``, gitignored, on the maintainer's machine) is built of 298 separate shells, nearly all
of them flat-sided: the octagonal hull, a cheek pod each side of the nose, the cockpit hood, the roof's rails and tubes, the keel's
tubes, six framed panels and their clamps along each flank, the stern's spine, hatch plate, four engine pods, flaps and vanes. A
flat-sided shell changes shape only at the planes through its corners, so each is re-measured as a stack of slabs across the axis
that needs the fewest: for each slab the corners of its section where it starts and where it ends, in the same order. Nothing of
the mesh is copied, only the measured sections (as the Sky Serpent's and the Flyer's tables, Q104).

A shell with a mirror twin to port is measured once, on the starboard side; the bow's fittings, which have none, where they sit;
a shell astride the centre plane on its starboard half only, so the build's two halves are each other's mirror image. Many
shells are left open where they stand against another: a shell's gaps are filled before it is measured. A shell lying askew to
the ship (a cheek pod on the nose's tapered flank) is measured in its own frame, kept with it. Each stack is checked against its
shell by sections (``LIKENESS``); a shell no axis reads well is split at its non-manifold edges or, last, measured as the prism
round it. The script prints what it leaves out (shells under 0.3 m).

    .venv/bin/python3 -I tools/refview/ea_shuttle_measure.py
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1].parent
sys.path.insert(0, str(ROOT))

from tools.procgen.parts import slabs as slab_parts  # noqa: E402
from tools.refview import refview  # noqa: E402
from tools.refview.sections import SectionPlane, section_score  # noqa: E402

STL = ROOT / "references" / "EA Shuttle.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "ea_shuttle_data.json"
# The table keeps the reference's licence, not the code's (Q118; docs/third-party.md, "Reference-derived data").
LICENCE = (
    "CC BY-NC-SA 4.0 (https://creativecommons.org/licenses/by-nc-sa/4.0/): "
    "measured from a third-party reference model, not GPL; attribution in docs/third-party.md, 'Reference-derived data'"
)
MAPPING = ("-x", "+z", "+y")
LENGTH_M = 38.0
MIN_PIECE_M = 0.3  # the smallest shell measured (the checklist's bar for a small craft)
MIN_THICK_M = 5e-3
KNOT_M = 2e-3  # corners this near along the axis share a plane
WELD_M = 1e-4
STRAIGHT_M = 1e-3  # a section corner this near the line through its neighbours is no corner
TWIN_M = 0.12  # a port shell's box mirrors its starboard twin's this closely (the reference is not mirrored to the centimetre)
CENTRE_M = 0.06
MIRROR = np.array([-1.0, 1.0, 1.0])
LIKENESS = 0.95  # a shell's slabs must give its own sections back this well
PRISM_BELOW = 0.6  # under this the shell is measured as a plain prism
CHECK_SHARES = (0.13, 0.37, 0.5, 0.71, 0.93)
FRAME_SAME = 0.9998  # faces within about a degree look one way
FRAME_SQUARE = 0.02
FRAME_TRIES = 12
FRAME_GAIN = 0.6  # a shell's own frame must cut its planes to this share of the ship frame's
MAX_RIM = 60  # a gap with a longer rim is left open
PROBES, PROBE_IN_M = 7, 1e-4  # how many of an outline's edges are asked whether it lies inside another, and how far in from them
HELD = 0.6  # the share of them inside that makes it so: a pod crossing its body stays under half, a rim shared with one over two thirds
# (u, v) of a section across each axis, as ``tools/refview/sections.py`` sees it
PLANE_AXES = {0: (2, 1), 1: (0, 2), 2: (0, 1)}
# The shells the generator asks for by name (the hull, what carries a hardpoint, what is painted apart): box centre (x, y, z).
NAMED = {
    "hull": (0.0, -0.63, 19.56),
    "cheek": (6.27, -0.52, 6.19),
    "hood": (0.0, 2.55, 8.16),
    "spine": (0.0, 0.15, 29.49),
    "hatch_plate": (-0.01, -0.53, 36.71),
    "hatch_ring_low": (0.0, -1.72, 36.85),
    "hatch_ring_high": (0.0, 0.45, 36.85),
    "arch": (3.25, 1.62, 35.84),
    "wing_plate": (4.82, -0.63, 36.18),
}
NAMED_TOL_M = 0.15


def knots_of(values: np.ndarray) -> np.ndarray:
    """The planes a shell's corners lie on along one axis: their coordinates, the ones closer than ``KNOT_M`` as one."""
    v = np.unique(np.round(values.ravel(), 5))
    groups = np.split(v, np.flatnonzero(np.diff(v) > KNOT_M) + 1)
    return np.array([float(g.mean()) for g in groups])


def best_axis(tris: np.ndarray) -> int:
    """The axis a shell is stacked along: the one with the fewest corner planes (a prism's own axis), the longest on a tie."""
    size = np.ptp(tris.reshape(-1, 3), axis=0)
    counts = [len(knots_of(tris[:, :, a])) for a in range(3)]
    return min(range(3), key=lambda a: (counts[a], -size[a]))


def _chains(links: list[tuple[int, int]], at: np.ndarray) -> list[tuple[list[int], bool]]:
    """Section segments (each joining two of the mesh's edges, the solid on its left) strung into outlines: each a list of
    edge ids in order and whether it closes. ``at`` is where each edge meets the section, in (u, v) turning left to right as
    the section is seen; where two solids touch along an edge, an outline keeps to its own by taking the sharpest turn inward."""
    after: dict[int, list[int]] = {}
    before: dict[int, list[int]] = {}
    for k, (a, b) in enumerate(links):
        after.setdefault(a, []).append(k)
        before.setdefault(b, []).append(k)
    used = np.zeros(len(links), dtype=bool)
    out = []
    # An open outline starts where no segment arrives; whatever is left after those are closed rings.
    starts = [k for k, (a, _) in enumerate(links) if len(before.get(a, [])) < len(after[a])]
    for first in [*starts, *range(len(links))]:
        if used[first]:
            continue
        chain, k = [links[first][0]], first
        while k is not None and not used[k]:
            used[k] = True
            chain.append(links[k][1])
            a, b = links[k]
            onward = [j for j in after.get(b, []) if not used[j]]
            if len(onward) > 1:
                d = at[b] - at[a]
                turn = [np.arctan2(d[0] * (at[links[j][1]] - at[b])[1] - d[1] * (at[links[j][1]] - at[b])[0], d @ (at[links[j][1]] - at[b])) for j in onward]
                onward = [onward[int(np.argmax(turn))]]
            k = onward[0] if onward else None
        closed = chain[0] == chain[-1]
        out.append((chain[:-1] if closed else chain, closed))
    return out


def _corners(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """Which points of an outline are corners at the slab's start or its end: not on the line through their kept neighbours."""
    n = len(a)
    if n <= 3:
        return np.ones(n, dtype=bool)

    def off_line(p: np.ndarray, i: int, j: int, k: int) -> float:
        d = p[k] - p[i]
        length = float(np.hypot(*d))
        if length < 1e-9:
            return float(np.hypot(*(p[j] - p[i])))
        t = float(np.clip((p[j] - p[i]) @ d / length**2, 0.0, 1.0))  # a point past its neighbours folds back: a corner
        return float(np.hypot(*(p[j] - p[i] - t * d)))

    keep = np.ones(n, dtype=bool)
    changed = True
    while changed and keep.sum() > 3:
        changed = False
        idx = np.flatnonzero(keep)
        for m, j in enumerate(idx):
            i, k = idx[m - 1], idx[(m + 1) % len(idx)]
            # Half way through the slab too: a corner can sit on both end lines and still stand off the wall between them.
            if max(off_line(a, i, j, k), off_line(b, i, j, k), off_line(0.5 * (a + b), i, j, k)) < STRAIGHT_M:
                keep[j] = False
                changed = True
                break
    return keep


def _weld(tris: np.ndarray) -> np.ndarray:
    """Each corner's id, corners at one place sharing it: (n, 3)."""
    _, ids = np.unique(np.round(tris.reshape(-1, 3) / WELD_M).astype(np.int64), axis=0, return_inverse=True)
    return ids.reshape(-1, 3)


def open_rims(tris: np.ndarray) -> list[list[tuple[np.ndarray, np.ndarray]]]:
    """The rims of a shell's gaps: each a ring of (corner, the normal of the face that ends there), running so that a face
    filling the gap turns the same way as the shell's own."""
    ids = _weld(tris)
    normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    normal /= np.maximum(np.linalg.norm(normal, axis=1), 1e-12)[:, None]
    count: dict[tuple[int, int], int] = {}
    for f in ids:
        for i, j in ((0, 1), (1, 2), (2, 0)):
            key = (min(f[i], f[j]), max(f[i], f[j]))
            count[key] = count.get(key, 0) + 1
    place = {}
    after: dict[int, list[tuple[int, int]]] = {}  # from a corner: the corner the rim goes on to, and the face it borders
    for n, f in enumerate(ids):
        for i, j in ((0, 1), (1, 2), (2, 0)):
            if count[(min(f[i], f[j]), max(f[i], f[j]))] == 1:
                after.setdefault(int(f[j]), []).append((int(f[i]), n))  # against the face's own turn
                place[int(f[i])], place[int(f[j])] = tris[n, i], tris[n, j]
    rims = []
    while after:
        start = next(iter(after))
        ring, at = [], start
        while at in after:
            nxt, face = after[at].pop()
            if not after[at]:
                del after[at]
            ring.append((place[at], normal[face]))
            at = nxt
            if at == start:
                break
        if at == start and len(ring) >= 3:
            rims.append(ring)
    return rims


def fill_rim(ring: list[tuple[np.ndarray, np.ndarray]]) -> np.ndarray:
    """The faces that close one gap, (n, 3, 3): of all the ways to cut its rim into triangles, the one that folds least against
    the faces round it and against itself, then the smallest (Liepa's hole filling)."""
    n = len(ring)
    p = np.array([c for c, _ in ring])
    rim_normal = [m for _, m in ring]  # of the shell's face along the rim from corner i to i + 1

    def unit(i: int, k: int, j: int) -> tuple[np.ndarray, float]:
        c = np.cross(p[k] - p[i], p[j] - p[i])
        length = float(np.linalg.norm(c))
        return (c / length if length > 1e-12 else np.zeros(3)), 0.5 * length

    best: dict[tuple[int, int], tuple[float, float]] = {}
    apex: dict[tuple[int, int], int] = {}

    def across(i: int, j: int) -> np.ndarray:
        """The normal of what lies on the other side of the edge from corner i to j (j after i)."""
        return rim_normal[i] if j == i + 1 else unit(i, apex[(i, j)], j)[0]

    for span in range(1, n):
        for i in range(n - span):
            j = i + span
            if span == 1:
                best[(i, j)] = (0.0, 0.0)
                continue
            for k in range(i + 1, j):
                m, area = unit(i, k, j)
                fold = max(float(np.arccos(np.clip(m @ across(i, k), -1.0, 1.0))), float(np.arccos(np.clip(m @ across(k, j), -1.0, 1.0))))
                if (i, j) == (0, n - 1):
                    fold = max(fold, float(np.arccos(np.clip(m @ rim_normal[n - 1], -1.0, 1.0))))
                cost = (round(max(fold, best[(i, k)][0], best[(k, j)][0]), 3), area + best[(i, k)][1] + best[(k, j)][1])
                if (i, j) not in best or cost < best[(i, j)]:
                    best[(i, j)], apex[(i, j)] = cost, k

    out = []

    def walk(i: int, j: int) -> None:
        if j - i < 2:
            return
        k = apex[(i, j)]
        out.append([p[i], p[k], p[j]])
        walk(i, k)
        walk(k, j)

    walk(0, n - 1)
    return np.array(out)


def closed(tris: np.ndarray) -> np.ndarray:
    """A shell with its gaps filled: the reference leaves a fitting open where it stands against the hull or against another."""
    fills = [fill_rim(ring) for ring in open_rims(tris) if len(ring) <= MAX_RIM]
    return outward(np.concatenate([tris, *fills]) if fills else tris)


def outward(tris: np.ndarray) -> np.ndarray:
    """A shell drawn inside out would cancel the shell it overlaps: turned so its faces look outward."""
    centre = tris.reshape(-1, 3).mean(axis=0)
    volume = float(np.einsum("ij,ij->i", tris[:, 0] - centre, np.cross(tris[:, 1] - centre, tris[:, 2] - centre)).sum()) / 6.0
    return tris[:, ::-1] if volume < 0.0 else tris


def _area(ring: np.ndarray) -> float:
    nxt = np.roll(ring, -1, axis=0)
    return 0.5 * float((ring[:, 0] * nxt[:, 1] - ring[:, 1] * nxt[:, 0]).sum())


def _inside(ring: np.ndarray, p: np.ndarray) -> bool:
    a, b = ring, np.roll(ring, -1, axis=0)
    cross = ((a[:, 1] > p[1]) != (b[:, 1] > p[1])) & (p[0] < a[:, 0] + (p[1] - a[:, 1]) / np.where(b[:, 1] == a[:, 1], 1.0, b[:, 1] - a[:, 1]) * (b[:, 0] - a[:, 0]))
    return bool(cross.sum() % 2)


def _depth(ring: np.ndarray, others: list[np.ndarray]) -> int:
    """How many of the other outlines a ring lies in: the larger ones that hold the ring just inside most of its longer edges.
    Two outlines often share a stretch of rim, and a pod's may cross its body's without lying in it."""
    way = np.roll(ring, -1, axis=0) - ring
    length = np.maximum(np.linalg.norm(way, axis=1), 1e-12)
    inward = np.column_stack([-way[:, 1], way[:, 0]]) / length[:, None] * np.sign(_area(ring))
    probes = ring + 0.5 * way + PROBE_IN_M * inward
    probes = [probes[k] for k in np.argsort(-length)[:PROBES] if _inside(ring, probes[k])]
    larger = [other for other in others if abs(_area(other)) > abs(_area(ring))]
    return sum(sum(_inside(other, p) for p in probes) >= HELD * len(probes) for other in larger) if probes else 0


def _turned_out(outlines: list, axis: int) -> list:
    """A slab's outlines each running with the solid on its left whatever way the reference's faces look: an outline inside
    none or two others bounds solid, one inside one other a hole."""
    hand = 1.0 if axis == 2 else -1.0  # the (u, v) frames across x and y turn the other way
    mids = [0.5 * (np.asarray(o)[:, :2] + np.asarray(o)[:, 2:]) for o in outlines]
    out = []
    for n, (o, mid) in enumerate(zip(outlines, mids, strict=True)):
        area = _area(mid) * hand
        if abs(area) < 1e-9:
            out.append(o)
            continue
        depth = _depth(mid, [other for k, other in enumerate(mids) if k != n])
        out.append(o if (area > 0.0) == (depth % 2 == 0) else o[::-1])
    return out


def measure_shell(tris: np.ndarray, axis: int) -> list:
    """A shell's slabs across ``axis``: [start, end, outlines], each outline its corners [u, v at the start, u, v at the end]."""
    u, v = PLANE_AXES[axis]
    ids = _weld(tris)
    normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    e = np.zeros(3)
    e[axis] = 1.0
    tangent = np.cross(e, normal)  # the outline's direction with the solid to its left, seen from +axis
    w = tris[:, :, axis]
    knots = knots_of(w)
    slabs = []
    for t0, t1 in zip(knots[:-1], knots[1:], strict=True):
        mid = 0.5 * (t0 + t1)
        through = np.flatnonzero((w.min(axis=1) < mid) & (w.max(axis=1) > mid))
        links, points = [], {}
        for f in through:
            ends = []
            for i, j in ((0, 1), (1, 2), (2, 0)):
                wi, wj = w[f, i], w[f, j]
                if (wi - mid) * (wj - mid) >= 0.0:
                    continue
                key = (min(ids[f, i], ids[f, j]), max(ids[f, i], ids[f, j]))
                p, q = tris[f, i], tris[f, j]
                at = [p + (t - wi) / (wj - wi) * (q - p) for t in (t0, t1)]  # the edge runs through the whole slab
                points[key] = np.array([at[0][u], at[0][v], at[1][u], at[1][v]])
                ends.append((key, 0.5 * (at[0] + at[1])))
            if len(ends) != 2:
                continue
            (ka, pa), (kb, pb) = ends
            links.append((ka, kb) if (pb - pa) @ tangent[f] >= 0.0 else (kb, ka))
        keys = {k: n for n, k in enumerate(points)}
        table = np.array(list(points.values())) if points else np.zeros((0, 4))
        outlines = []
        # Half way through the slab, in a frame that turns the way the section is seen from the axis' far end.
        seen = 0.5 * (table[:, :2] + table[:, 2:]) * (np.array([-1.0, 1.0]) if axis != 2 else 1.0) if len(table) else table[:, :2]
        for chain, _closed in _chains([(keys[a], keys[b]) for a, b in links], seen):
            ring = table[chain]
            ring = ring[_corners(ring[:, :2], ring[:, 2:])]
            if len(ring) >= 3:
                outlines.append([[round(float(x), 4) for x in p] for p in ring])
        if outlines:
            slabs.append([round(float(t0), 4), round(float(t1), 4), _turned_out(outlines, axis)])
    return slabs


def likeness(tris: np.ndarray, axis: int, slabs: list, halved: bool = False) -> float:
    """How well a shell's slabs give its own solid back: the worst overlap of their sections, cut across every axis.
    ``halved``: the slabs are the starboard half's, and stand for both."""
    lo, hi = tris.reshape(-1, 3).min(axis=0), tris.reshape(-1, 3).max(axis=0)
    if not slabs:
        return 0.0
    built = slab_parts.triangles(slab_parts.Shell.of({"axis": axis, "slabs": slabs}))
    if halved:
        built = np.concatenate([built, (built * MIRROR)[:, ::-1]])
    worst = 1.0
    for a in range(3):
        u, v = PLANE_AXES[a]
        window = (lo[u] - 0.05, hi[u] + 0.05, lo[v] - 0.05, hi[v] + 0.05)
        pixel = max(min(window[1] - window[0], window[3] - window[2]) / 60.0, 0.003)
        for share in CHECK_SHARES:
            plane = SectionPlane("check", a, float(lo[a] + share * (hi[a] - lo[a])), window)
            worst = min(worst, section_score(tris, built, plane, pixel).iou)
    return worst


def prism(tris: np.ndarray) -> tuple[int, list]:
    """A shell as one slab along its longest side, its outline the hull of its corners seen along that side: the last resort
    for a sheet too open to read a solid from."""
    points = tris.reshape(-1, 3)
    lo, hi = points.min(axis=0), points.max(axis=0)
    axis = int(np.argmax(hi - lo))
    u, v = PLANE_AXES[axis]
    flat = np.unique(np.round(points[:, [u, v]], 4), axis=0)
    turn = lambda o, a, b: (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])  # noqa: E731
    lower: list[np.ndarray] = []
    upper: list[np.ndarray] = []
    for q in flat:  # sorted by u, then v: Andrew's chain
        while len(lower) >= 2 and turn(lower[-2], lower[-1], q) <= 1e-9:
            lower.pop()
        lower.append(q)
    for q in flat[::-1]:
        while len(upper) >= 2 and turn(upper[-2], upper[-1], q) <= 1e-9:
            upper.pop()
        upper.append(q)
    ring = [[round(float(a), 4) for a in (*c, *c)] for c in (*lower[:-1], *upper[:-1])]
    return axis, [[round(float(lo[axis]), 4), round(float(hi[axis]), 4), _turned_out([ring], axis)]]


def manifold_parts(tris: np.ndarray) -> list[np.ndarray]:
    """A shell cut apart along the edges more than two faces share: a rail and the teeth welded onto it, each its own solid."""
    ids = _weld(tris)
    faces_at: dict[tuple[int, int], list[int]] = {}
    for n, f in enumerate(ids):
        for i, j in ((0, 1), (1, 2), (2, 0)):
            faces_at.setdefault((min(f[i], f[j]), max(f[i], f[j])), []).append(n)
    group = list(range(len(tris)))

    def root(a: int) -> int:
        while group[a] != a:
            group[a] = group[group[a]]
            a = group[a]
        return a

    for faces in faces_at.values():
        if len(faces) == 2:
            group[root(faces[0])] = root(faces[1])
    roots = np.array([root(a) for a in range(len(tris))])
    return [tris[roots == r] for r in np.unique(roots)]


def own_frame(tris: np.ndarray) -> np.ndarray:
    """The frame a shell is measured in, its three axes as rows: the ship's, or the shell's own (along two of its largest
    faces, square to each other) where that takes far fewer planes; a fitting laid along the nose's slanted flank."""
    normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    area = np.linalg.norm(normal, axis=1)
    normal = normal[area > 1e-9] / area[area > 1e-9][:, None]
    area = area[area > 1e-9]
    ways: list[list] = []  # a direction and the area of the faces square to it, either way up
    for n, a in sorted(zip(normal, area, strict=True), key=lambda na: -na[1]):
        for way in ways:
            if abs(float(way[0] @ n)) > FRAME_SAME:
                way[1] += a
                break
        else:
            ways.append([n, a])
    ways.sort(key=lambda w: -w[1])

    def planes(frame: np.ndarray) -> int:
        local = tris @ frame.T
        return min(len(knots_of(local[:, :, a])) for a in range(3))

    best, fewest = np.eye(3), planes(np.eye(3))
    world = fewest
    for first, _ in ways[:FRAME_TRIES]:
        for second in (*(w for w, _ in ways[:FRAME_TRIES]), *np.eye(3)):  # or square to it along one of the ship's axes
            if abs(float(first @ second)) > FRAME_SQUARE:
                continue
            frame = np.array([first, second, np.cross(first, second)])
            count = planes(frame)
            if count < fewest:
                best, fewest = frame, count
    return best if fewest <= FRAME_GAIN * world else np.eye(3)


def starboard(tris: np.ndarray) -> np.ndarray:
    """The part of a shell on the starboard side of the centre plane, left open there."""
    out = []
    for tri in tris:
        side = tri[:, 0] >= -1e-9
        if side.all():
            out.append(tri)
            continue
        if not side.any():
            continue
        ring = []  # the triangle's outline clipped at x = 0, in order
        for i in range(3):
            a, b = tri[i], tri[(i + 1) % 3]
            if side[i]:
                ring.append(a)
            if side[i] != side[(i + 1) % 3]:
                cut = a + a[0] / (a[0] - b[0]) * (b - a)
                cut[0] = 0.0
                ring.append(cut)
        out += [np.array([ring[0], ring[k], ring[k + 1]]) for k in range(1, len(ring) - 1)]
    return np.array(out).reshape(-1, 3, 3)


def measured(tris: np.ndarray, halved: bool = False) -> tuple[int, list, float]:
    """A shell's stacking axis, its slabs and how well they give it back: the axis with the fewest planes if that reads true,
    else the best of the three, else a plain prism. ``halved``: a shell astride the centre plane, measured on its starboard
    half only, so the build's two halves mirror each other exactly."""
    best: tuple[int, list, float] | None = None
    # With its gaps filled first; if that reads false (a rim that is no real gap), as it stands.
    filled = closed(tris)
    for solid in (filled, filled[: len(tris)]):
        half = starboard(solid) if halved else solid
        for axis in sorted(range(3), key=lambda a: a != best_axis(half)):
            slabs = measure_shell(half, axis)
            score = likeness(solid, axis, slabs, halved)
            if best is None or score > best[2]:
                best = (axis, slabs, score)
            if score >= LIKENESS:
                return best
    assert best is not None
    return (*prism(starboard(tris) if halved else tris), -1.0) if best[2] < PRISM_BELOW else best


def main() -> int:
    raw, _ = refview.read_stl(STL)
    ref, _ = refview.to_ship_frame(raw, refview.file_rotation(*MAPPING), LENGTH_M)
    labels = refview.shells(ref)
    boxes = {int(i): (ref[labels == i].reshape(-1, 3).min(0), ref[labels == i].reshape(-1, 3).max(0)) for i in np.unique(labels)}

    def twin_of(i: int) -> int | None:
        lo, hi = boxes[i]
        for j, (lo2, hi2) in boxes.items():
            if j != i and abs(lo[0] + hi2[0]) < TWIN_M and abs(hi[0] + lo2[0]) < TWIN_M and np.all(np.abs(lo[1:] - lo2[1:]) < TWIN_M) \
                    and np.all(np.abs(hi[1:] - hi2[1:]) < TWIN_M):  # fmt: skip
                return j
        return None

    shells, skipped = [], 0
    for i, (lo, hi) in sorted(boxes.items(), key=lambda kv: (round(float(kv[1][0][2]), 2), round(float(kv[1][0][1]), 2), float(kv[1][0][0]))):
        if float((hi - lo).max()) < MIN_PIECE_M:
            skipped += 1
            continue
        centre = 0.5 * (lo + hi)
        if abs(centre[0]) < CENTRE_M:
            side = "c"
        elif twin_of(i) is None:
            side = "a"  # off the centre line with no twin: built where it sits
        elif centre[0] > 0.0:
            side = "r"
        else:
            continue  # the starboard twin stands in for it
        name = next((n for n, c in NAMED.items() if np.all(np.abs(centre - np.asarray(c)) < NAMED_TOL_M)), "")
        halved = side == "c"
        frame = np.eye(3) if halved else own_frame(ref[labels == i])
        whole = ref[labels == i] @ frame.T
        first = measured(whole, halved)
        # Cut apart only where the whole reads false: a rail with teeth welded on along shared edges.
        parts = [(whole, first)] if first[2] >= LIKENESS or halved else [(part, None) for part in manifold_parts(whole)]
        for part, reading in parts:
            plo, phi = part.reshape(-1, 3).min(axis=0), part.reshape(-1, 3).max(axis=0)
            if float((phi - plo).max()) < MIN_PIECE_M or float((phi - plo).min()) < MIN_THICK_M:
                continue  # a chip, or a loose flat face with no solid behind it
            axis, slabs, score = reading or measured(part)
            if score < LIKENESS:
                size = phi - plo
                print(f"  {'as a prism' if score < 0.0 else f'likeness {score:.2f}'}: shell at ({centre[0]:+.2f}, {centre[1]:+.2f}, {centre[2]:.2f}), "
                      f"{size[0]:.2f} x {size[1]:.2f} x {size[2]:.2f} m")
            world = (part @ frame).reshape(-1, 3)
            entry = {"name": name, "side": side, "axis": axis, "box": [round(float(a), 3) for a in (*world.min(axis=0), *world.max(axis=0))]}
            if not np.allclose(frame, np.eye(3)):
                entry["frame"] = [[round(float(a), 7) for a in row] for row in frame]
            shells.append({**entry, "slabs": slabs})
    missing = set(NAMED) - {s["name"] for s in shells}
    if missing:
        raise SystemExit(f"no shell found for {sorted(missing)}")
    OUT.write_text(json.dumps({"_licence": LICENCE, "source": STL.name, "mapping": MAPPING, "length_m": LENGTH_M, "min_piece_m": MIN_PIECE_M,
                               "shells": shells}, separators=(",", ":")) + "\n", encoding="utf-8")  # fmt: skip
    slabs = sum(len(s["slabs"]) for s in shells)
    corners = sum(len(o) for s in shells for _, _, outlines in s["slabs"] for o in outlines)
    print(f"{len(shells)} shells ({slabs} slabs, {corners} corners), {skipped} under {MIN_PIECE_M} m left out -> {OUT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
