"""The Omega's measured shells and fittings as meshes (M10-T68, the spec-first rebuild).

Every big shell of the Omega is a loft along z through stations: at each station an outline, either a half-breadth table
(``hb``: the outline's left and right x on a fixed set of heights) or a polar table (``polar``: the radius at a fixed set of
angles round a centre). A station may carry a hole (the launch bay's hall, a nozzle's bore, the arms' recessed end faces):
its outline then has an inner twin, and the loft has an inner wall. Two stations at the same z make a step. The tables are
numbers measured off the build spec's sections (``tools/refview/omega_measure.py``), kept in ``ea_omega_data/<region>.json``.

The fittings are the spec's pieces: each a box over its measured extent, or an eight-sided bar along its long axis for a round
piece. Everything here is plain numpy; ``parts/ea_omega.py`` wraps the meshes as modules.
"""

from __future__ import annotations

import json
from functools import cache
from pathlib import Path

import numpy as np

DATA = Path(__file__).with_name("ea_omega_data")
BAR_SIDES = 8
MIN_AREA = 1e-6


@cache
def region(name: str) -> dict:
    """One region's measured shells and pieces."""
    return json.loads((DATA / f"{name}.json").read_text(encoding="utf-8"))


def _ring(shell: dict, values: list[float], z: float) -> np.ndarray:
    """One outline as a counter-clockwise ring (seen from aft) at height z."""
    v = np.asarray(values, dtype=float)
    if shell["kind"] == "polar":
        a = np.radians(shell["angles"])
        cx, cy = shell["centre"]
        return np.stack([cx + v * np.cos(a), cy + v * np.sin(a), np.full(len(a), z)], 1)
    n = len(shell["levels"])
    y = np.clip(np.asarray(shell["levels"], dtype=float), v[2 * n], v[2 * n + 1])  # heights past the outline pinch onto its edge
    lo, hi = v[:n], v[n:2 * n]
    x = np.concatenate([hi, lo[::-1]])
    return np.stack([x, np.concatenate([y, y[::-1]]), np.full(2 * n, z)], 1)


def _band(a: np.ndarray, b: np.ndarray, out: list) -> None:
    """The strip from ring a to ring b, facing out of a ring loop that runs aft from a to b. A twisted quad folds outward (its
    convex diagonal), so the skin is the collision hull's face, never a dent under it."""
    n = len(a)
    for i in range(n):
        j = (i + 1) % n
        first = (a[i], a[j], b[j])
        normal = np.cross(first[1] - first[0], first[2] - first[0])
        if float(np.dot(b[i] - a[i], normal)) <= 1e-9:
            out.append((a[i], b[j], b[i]))
            out.append(first)
        else:
            out.append((a[i], a[j], b[i]))
            out.append((a[j], b[j], b[i]))


def _fan(r: np.ndarray, facing_aft: bool, out: list, centre: np.ndarray | None = None) -> None:
    """A star-shaped outline's face, fanned from its centre."""
    c = r.mean(0) if centre is None else centre
    for i in range(len(r)):
        j = (i + 1) % len(r)
        out.append((c, r[i], r[j]) if facing_aft else (c, r[j], r[i]))


def _strips(r: np.ndarray, facing_aft: bool, out: list) -> None:
    """A half-breadth outline's face, one strip between each two heights (its right side runs up, its left side down)."""
    n = len(r) // 2
    for k in range(n - 1):
        a, b, c, d = r[k], r[k + 1], r[2 * n - 2 - k], r[2 * n - 1 - k]
        for tri in ((a, b, c), (a, c, d)):
            out.append(tri if facing_aft else tri[::-1])


# A shell lofted along x or y is built along z and turned: the axes go round in cycle, so the faces keep their turn.
AXES = {"z": (0, 1, 2), "x": (1, 2, 0), "y": (2, 0, 1)}


def to_world(shell: dict, local: np.ndarray) -> np.ndarray:
    """Points in the shell's own frame (its loft along z, its outline turned and moved, ``frame``) into the ship's frame."""
    p = np.asarray(local, dtype=float).copy()
    if "basis" in shell:  # a panel lofted along its own normal
        return p @ np.asarray(shell["basis"], dtype=float) + np.asarray(shell["origin"], dtype=float)
    cx, cy, deg = shell.get("frame", (0.0, 0.0, 0.0))
    if deg:
        a = np.radians(deg)
        x, y = p[..., 0].copy(), p[..., 1].copy()
        p[..., 0], p[..., 1] = np.cos(a) * x + np.sin(a) * y, -np.sin(a) * x + np.cos(a) * y
    p[..., 0] += cx
    p[..., 1] += cy
    out = np.empty_like(p)
    for world, local_axis in zip(AXES[shell.get("axis", "z")], range(3), strict=True):
        out[..., world] = p[..., local_axis]
    return out


def to_local(shell: dict, world: np.ndarray) -> np.ndarray:
    """The inverse of :func:`to_world` (the measuring tool cuts the shell in its own frame)."""
    w = np.asarray(world, dtype=float)
    if "basis" in shell:
        return (w - np.asarray(shell["origin"], dtype=float)) @ np.asarray(shell["basis"], dtype=float).T
    p = np.stack([w[..., k] for k in AXES[shell.get("axis", "z")]], -1)
    cx, cy, deg = shell.get("frame", (0.0, 0.0, 0.0))
    p[..., 0] -= cx
    p[..., 1] -= cy
    if deg:
        a = np.radians(deg)
        x, y = p[..., 0].copy(), p[..., 1].copy()
        p[..., 0], p[..., 1] = np.cos(a) * x - np.sin(a) * y, np.sin(a) * x + np.cos(a) * y
    return p


def shell_triangles(shell: dict) -> np.ndarray:
    """The shell's closed skin as triangles (n, 3, 3) in the ship's frame, every face turned outward."""
    return shell_parts(shell)[0]


OUTER, HOLE, HOLE_END, CAP, CAP_AFT = 0, 1, 2, 3, 4  # what each face of a shell is: its outer wall, its hole's wall and floor, its ends


def shell_parts(shell: dict) -> tuple[np.ndarray, np.ndarray]:
    """The shell's triangles and what each is (:data:`OUTER`, :data:`HOLE`, :data:`HOLE_END`, :data:`CAP` fore, :data:`CAP_AFT`):
    a nozzle's bore glows, the rest wears the hull's paint. A table with ``copy`` is another piece's, mirrored or turned."""
    if shell["kind"] == "hulls":
        tris = np.concatenate([hull_triangles(np.asarray(h, dtype=float)) for h in shell["hulls"]])
        tags = np.full(len(tris), OUTER)
    elif shell["kind"] == "tube":
        tris = tube_triangles(shell)
        tags = np.full(len(tris), OUTER)
    else:
        local, tags = _local_triangles(shell)
        tris = to_world(shell, local)
    return copied(tris, shell.get("copy", "")), tags


def copied(tris: np.ndarray, how: str) -> np.ndarray:
    """A piece's triangles as its twin's: mirrored across x = 0 (``"x"``) or turned half round the spine (``"turn"``: the Agamemnon's
    port beam pod is its starboard one turned)."""
    if how == "x":
        t = tris.copy()
        t[:, :, 0] *= -1.0
        return t[:, ::-1]  # a mirror turns the faces inside out: wound back
    if how == "turn":
        t = tris.copy()
        t[:, :, :2] *= -1.0
        return t
    return tris


TUBE_SIDES, TUBE_GROUPS = 10, 8  # a tube's round section, in flats; the hulls its collision takes


def tube_triangles(shell: dict) -> np.ndarray:
    """A closed ring of round section (a ring tank, a hoop): an ellipse swept round a loop of points, its half widths in the
    loop's plane (``a``) and across it (``b``) measured at each point."""
    path = np.asarray(shell["path"], dtype=float)
    a, b, n = np.asarray(shell["a"], dtype=float), np.asarray(shell["b"], dtype=float), np.asarray(shell["normal"], dtype=float)
    m = len(path)
    rings = []
    for k in range(m):
        tangent = path[(k + 1) % m] - path[k - 1]
        side = np.cross(tangent, n)
        side /= np.linalg.norm(side)
        t = np.linspace(0.0, 2.0 * np.pi, TUBE_SIDES, endpoint=False)
        rings.append(path[k] + a[k] * np.cos(t)[:, None] * side + b[k] * np.sin(t)[:, None] * n)
    out = []
    for k in range(m):
        r0, r1 = rings[k], rings[(k + 1) % m]
        for i in range(TUBE_SIDES):
            j = (i + 1) % TUBE_SIDES
            out += [(r0[i], r1[i], r1[j]), (r0[i], r1[j], r0[j])]
    tris = np.array(out)
    mid = tris.mean(1)  # every face turned away from the tube's own axis
    axis_pt = np.array([path[np.argmin(np.linalg.norm(path - q, axis=1))] for q in mid])
    normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    flip = np.einsum("ij,ij->i", normal, mid - axis_pt) < 0.0
    tris[flip] = tris[flip][:, ::-1]
    return tris


def hull_triangles(points: np.ndarray) -> np.ndarray:
    """A convex slab given by its corners (a plate leaning two ways, as the shields' panels) as outward triangles."""
    from ..core.collision import hull_faces  # noqa: PLC0415

    faces = hull_faces(points)
    return np.array([(points[ring[0]], points[ring[i]], points[ring[i + 1]]) for ring in faces.polygons for i in range(1, len(ring) - 1)])


def _local_triangles(shell: dict) -> tuple[np.ndarray, np.ndarray]:
    st = [(float(z), _ring(shell, o, z), None if i is None else _ring(shell, i, z)) for z, o, i in shell["stations"]]
    tris: list = []
    tags: list = []

    def add(kind: int, fn, *args) -> None:
        n = len(tris)
        fn(*args, tris)
        tags.extend([kind] * (len(tris) - n))

    def cap(r: np.ndarray, facing_aft: bool, out: list) -> None:
        if shell["kind"] == "hb":
            _strips(r, facing_aft, out)
        else:
            _fan(r, facing_aft, out, np.array([*shell["centre"], r[0, 2]]))

    z0, o0, i0 = st[0]
    if i0 is None:
        add(CAP, cap, o0, False)
    else:
        add(CAP, _band, i0, o0)  # the fore face round the hole
    for (za, oa, ia), (zb, ob, ib) in zip(st[:-1], st[1:], strict=True):
        add(OUTER, _band, oa, ob)
        if ia is not None and ib is not None:
            add(HOLE, _band, ib, ia)  # the hole's wall faces inward
        elif ia is not None:  # the hole ends at b: its wall runs on to b, its floor there faces forward, out of the hole
            ia_b = ia.copy()
            ia_b[:, 2] = zb
            if zb > za:
                add(HOLE, _band, ia_b, ia)
            add(HOLE_END, cap, ia_b, False)
        elif ib is not None:  # a hole opens at a: its wall runs back to a, its fore wall there faces aft
            ib_a = ib.copy()
            ib_a[:, 2] = za
            if zb > za:
                add(HOLE, _band, ib, ib_a)
            add(HOLE_END, cap, ib_a, True)
    zn, on, i_n = st[-1]
    if i_n is None:
        add(CAP_AFT, cap, on, True)
    else:
        add(CAP_AFT, _band, on, i_n)
    t = np.asarray(tris, dtype=float)
    k = np.asarray(tags)
    area = np.linalg.norm(np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0]), axis=1)
    return t[area > MIN_AREA], k[area > MIN_AREA]


def hull_groups(shell: dict) -> list[np.ndarray]:
    """The point sets whose convex hulls stand for the shell in the collision (measured groups: stations from, to, and the
    outline points taken, the outer ring's first, its hole's after them and -1 for a polar ring's centre; each a convex chunk of the skin)."""
    if shell["kind"] == "hulls":
        return [np.asarray(h, dtype=float) for h in shell["hulls"]]
    if shell["kind"] == "tube":  # a run of the loop's points a hull, each overlapping the next by one point
        t = tube_triangles(shell).reshape(-1, TUBE_SIDES * 2, 3, 3)
        k = len(t) // TUBE_GROUPS
        return [np.concatenate([t[(i * k + j) % len(t)].reshape(-1, 3) for j in range(k + 1)]) for i in range(TUBE_GROUPS)]
    st = shell["stations"]
    out = []
    for s0, s1, idx in shell["groups"]:
        pts = []
        for k in range(s0, s1 + 1):
            z, outer, inner = st[k]
            ring = _ring(shell, outer, z)
            if inner is not None:
                ring = np.concatenate([ring, _ring(shell, inner, z)])
            centre = np.array([[*shell.get("centre", (0.0, 0.0)), z]])  # index -1: a polar ring's centre (a sector's apex)
            pts.append(np.concatenate([ring, centre])[[i for i in idx if i < len(ring)]])
        out.append(to_world(shell, np.concatenate(pts)))
    return out


def _outline(points: np.ndarray) -> np.ndarray:
    """The convex outline round points (x, y), counter-clockwise seen from aft."""
    pts = sorted({(round(float(x), 4), round(float(y), 4)) for x, y in points[:, :2]})

    def half(seq: list) -> list:
        out: list = []
        for p in seq:
            while len(out) > 1 and (out[-1][0] - out[-2][0]) * (p[1] - out[-2][1]) - (out[-1][1] - out[-2][1]) * (p[0] - out[-2][0]) <= 0.0:
                out.pop()
            out.append(p)
        return out[:-1]

    return np.array(half(pts) + half(pts[::-1]))


def _reach(outline: np.ndarray, centre: np.ndarray, angle: float) -> np.ndarray:
    """Where a ray from the centre at the angle leaves a convex outline."""
    d = np.array([np.cos(angle), np.sin(angle)])
    best = np.inf
    for a, b in zip(outline, np.roll(outline, -1, 0), strict=True):
        e = b - a
        den = d[0] * e[1] - d[1] * e[0]
        if abs(den) < 1e-12:
            continue
        w = a - centre
        t, u = (w[0] * e[1] - w[1] * e[0]) / den, (w[0] * d[1] - w[1] * d[0]) / den
        if t > 0.0 and -1e-9 <= u <= 1.0 + 1e-9:
            best = min(best, t)
    return centre + best * d


def ring_face(outer: np.ndarray, inner: np.ndarray, z: float, facing_aft: bool) -> np.ndarray:
    """The face between two convex outlines at height z, the inner inside the outer: an end face round another part's end
    (the command block's front round the bow block's back). Outlines are any points (x, y, ...); their convex hulls are used."""
    a, b = _outline(np.asarray(outer, dtype=float)), _outline(np.asarray(inner, dtype=float))
    c = b.mean(0)
    angles = sorted({float(np.arctan2(*(p - c)[::-1])) % (2.0 * np.pi) for p in np.concatenate([a, b])})
    o = [_reach(a, c, t) for t in angles]
    i = [_reach(b, c, t) for t in angles]
    out = []
    for k in range(len(angles)):
        m = (k + 1) % len(angles)
        quad = [(*i[k], z), (*o[k], z), (*o[m], z), (*i[m], z)]
        for tri in ((quad[0], quad[1], quad[2]), (quad[0], quad[2], quad[3])):
            out.append(tri if facing_aft else tri[::-1])
    return np.array(out, dtype=float)


BOX, BAR, BALL, DISC = 0, 1, 2, 3  # how a spec piece is drawn: a box, an eight-sided bar, a ball, a six-sided bar
BALL_RINGS = 4  # a ball's bands from pole to pole (each ring eight-sided)


def _ball(lo: np.ndarray, hi: np.ndarray) -> np.ndarray:
    """A ball filling a box (an ellipsoid when its sides differ): eight sides round, ``BALL_RINGS`` bands pole to pole."""
    centre, half = 0.5 * (lo + hi), 0.5 * (hi - lo)
    out = []
    lat = np.linspace(-0.5 * np.pi, 0.5 * np.pi, BALL_RINGS + 1)
    lon = np.radians(22.5 + 45.0 * np.arange(BAR_SIDES))

    def at(i: int, j: int) -> np.ndarray:
        return centre + half * np.array([np.cos(lat[i]) * np.cos(lon[j % BAR_SIDES]), np.sin(lat[i]), np.cos(lat[i]) * np.sin(lon[j % BAR_SIDES])])

    for i in range(BALL_RINGS):
        for j in range(BAR_SIDES):
            a, b, c, d = at(i, j), at(i, j + 1), at(i + 1, j + 1), at(i + 1, j)
            for tri in ((a, c, b), (a, d, c)):
                if np.linalg.norm(np.cross(tri[1] - tri[0], tri[2] - tri[0])) > 1e-9:  # the poles' slivers left out
                    out.append(tri)
    t = np.array(out)
    flip = np.einsum("ij,ij->i", np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0]), t.mean(1) - centre) < 0.0
    t[flip] = t[flip][:, ::-1]
    return t


def piece_triangles(lo: np.ndarray, hi: np.ndarray, round_: int) -> np.ndarray:
    """One spec piece: a box over its extent (:data:`BOX`), an eight-sided bar (:data:`BAR`; six-sided, :data:`DISC`) along the
    axis it is round about (the one whose two other sides match best: a rod's length, a disc's thickness), or a ball (:data:`BALL`)."""
    lo, hi = np.asarray(lo, dtype=float), np.asarray(hi, dtype=float)
    if int(round_) == BALL:
        return _ball(lo, hi)
    if not round_:
        v = np.array([[x, y, z] for z in (lo[2], hi[2]) for y in (lo[1], hi[1]) for x in (lo[0], hi[0])])
        quads = ((0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5))
        return np.array([t for a, b, c, d in quads for t in ((v[a], v[b], v[c]), (v[a], v[c], v[d]))])
    size = hi - lo
    match = [abs(size[(i + 1) % 3] - size[(i + 2) % 3]) / max(size[(i + 1) % 3], size[(i + 2) % 3], 1e-9) for i in range(3)]
    k = int(min(range(3), key=lambda i: (round(match[i], 2), -size[i])))  # roundest across, the longest of equals
    u, w = [i for i in range(3) if i != k]
    centre = 0.5 * (lo + hi)
    sides = 6 if int(round_) == DISC else BAR_SIDES
    half = 180.0 / sides
    a = np.radians(half + 2.0 * half * np.arange(sides))
    ring = np.zeros((sides, 3))
    ring[:, u] = centre[u] + 0.5 * size[u] / np.cos(np.radians(half)) * np.cos(a)
    ring[:, w] = centre[w] + 0.5 * size[w] / np.cos(np.radians(half)) * np.sin(a)
    r0, r1 = ring.copy(), ring.copy()
    r0[:, k], r1[:, k] = lo[k], hi[k]
    tris: list = []
    _fan(r0, False, tris)
    _band(r0, r1, tris)
    _fan(r1, True, tris)
    t = np.asarray(tris)
    if (k + 1) % 3 != u:  # an odd turn of the axes flips the faces
        t = t[:, ::-1]
    return t


def pieces_triangles(pieces: list) -> np.ndarray:
    """A region's fittings (``[x0, y0, z0, x1, y1, z1, round]`` each) as one triangle soup."""
    if not pieces:
        return np.zeros((0, 3, 3))
    return np.concatenate([piece_triangles(p[0:3], p[3:6], int(p[6])) for p in pieces])


__all__ = ["CAP", "CAP_AFT", "DATA", "HOLE", "HOLE_END", "OUTER", "hull_groups", "hull_triangles", "shell_parts", "piece_triangles", "pieces_triangles", "copied", "region", "ring_face", "shell_triangles", "tube_triangles"]
