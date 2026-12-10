"""Shells: the measured outline tables, their sections and their collision groups (the Omega measuring tool)."""

from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np

from tools.refview.hull_measure import crossings_h, crossings_r, slice_segments

EPS = 0.03  # how far inside a station's z the section is cut
COLLISION_REACH = 3.5  # a collision hull may stand this far off the skin (the check allows 2.5 m past samples 4 m apart)


@dataclass
class Shell:
    """One measured shell: the spec piece it is cut from, the region file it lands in, how its outline is tabled."""

    name: str
    region: str
    piece: int
    kind: str = "hb"  # "hb" (half-breadth) or "polar"
    centre: tuple[float, float] = (0.0, 0.0)
    half: bool = False  # hb only: table only x >= 0 and close the outline at the first wall (the arms' two halves)
    sym: bool = False  # the outline is mirrored in x (hb) or in x and y about the centre (polar)
    z: tuple[float, float] | None = None  # cut to this z range
    tol: float = 0.5
    mirror: list[str] = field(default_factory=list)  # copies the generator makes: "x", "y", "xy"
    hole: bool = True
    covered: bool = True
    axis: str = "z"  # the loft's axis: "y" for a plate standing across the ship (the shields)
    frame: tuple[float, float, float] = (0.0, 0.0, 0.0)  # the outline's origin and turn (deg) in the cut's plane
    reach: float = 0.0  # this shell's collision reach (0: COLLISION_REACH), tighter where its recesses are deep (the housing)
    corner_gap: float = 0.8  # how far skin may stand outside a hull cut to its 32 corners (round shells want less)
    open_root: bool = False  # hb only: the outline is open on one side (a fin's root inside the housing): close it at its extent
    slabs: tuple[float, float] = ()  # (x beyond, |y| under): flat slabs beside the shell, each tabled as a box fitting
    split_x: bool = False  # cut in two at the frame's x = 0 and table each half on its own (a frame of two rails)
    at: tuple[float, ...] = ()  # cut only at these z (each section taken a metre inside its run): a long plain shell's few stations
    angles: tuple[float, ...] = ()  # polar only: table at exactly these angles (a lathe's even grid), none thinned away
    cuts: tuple[int, tuple[float, ...]] = (1, ())  # "hulls" only: the shell's corners split into convex panels at these values


# --- sections ----------------------------------------------------------------------------------------------------------------
def hb_line(xs: np.ndarray, half: bool, sym: bool, hole: bool) -> tuple[float, float, float, float]:
    """One height's outer left and right x and its hole's (nan when none) from the line's crossings."""
    nan = float("nan")
    if half:
        neg = int((xs < 0).sum())
        xs = xs[xs >= 0]
        if not len(xs):
            return nan, nan, nan, nan
        inside0 = neg % 2 == 1
        lo = 0.0 if inside0 else float(xs[0])
        rest = xs if inside0 else xs[1:]
        hi = float(xs[-1])
        if hole and len(rest) >= 3:
            return lo, hi, float(rest[0]), float(rest[1])
        return lo, hi, nan, nan
    if not len(xs):
        return nan, nan, nan, nan
    lo, hi = float(xs[0]), float(xs[-1])
    if sym:
        w = max(-lo, hi)
        lo, hi = -w, w
    if hole:  # the hole straddles the outline's middle (the bay hall, a plate's recessed panel)
        mid = 0.5 * (xs[0] + xs[-1])
        left = xs[xs < mid]
        right = xs[xs > mid]
        if len(left) and len(right) and len(left) % 2 == 0 and len(left) >= 2:
            return lo, hi, float(left[-1]), float(right[0])
    return lo, hi, nan, nan


def _fill(v: np.ndarray) -> np.ndarray:
    """Heights the outline misses take their nearest measured height's value (the outline pinches to an edge there)."""
    idx = np.flatnonzero(np.isfinite(v))
    if not len(idx):
        return np.zeros_like(v)
    return np.interp(np.arange(len(v)), idx, v[idx])


def _station(sh: Shell, segs: np.ndarray, grid: np.ndarray) -> tuple[np.ndarray, np.ndarray | None]:
    """One cut's outer table and hole table (None when the cut has no hole)."""
    if sh.kind == "hb":
        lines = crossings_h(segs, grid)
        if len(segs) and sh.open_root:  # an open outline (a fin whose root face the housing stands in) crosses a line once: close it at its extent
            x0, x1 = float(segs[:, :, 0].min()), float(segs[:, :, 0].max())
            lines = [np.array([x0, x1]) if len(xs) % 2 == 1 and len(xs) < 3 else xs for xs in lines]
        rows = np.array([hb_line(xs, sh.half, sh.sym, sh.hole) for xs in lines])
        # Each table ends with the outline's lowest and highest y: heights past them pinch onto that edge.
        span = [float(segs[:, :, 1].min()), float(segs[:, :, 1].max())] if len(segs) else [0.0, 0.0]
        outer = np.concatenate([_fill(rows[:, 0]), _fill(rows[:, 1]), span])
        has = np.isfinite(rows[:, 2])
        inner = None
        if has.sum() >= 2 and (not sh.half or np.ptp(grid[has]) >= 2.0):  # in an arm, a hole under 2 m tall is a groove (the camera's tolerance)
            inner = np.concatenate([_fill(rows[:, 2]), _fill(rows[:, 3]), [grid[has].min(), grid[has].max()]])
        return outer, inner
    cr = crossings_r(segs, sh.centre, np.radians(grid))
    outer = np.array([x[-1] if len(x) else np.nan for x in cr])
    hole = np.array([x[0] if (sh.hole and len(x) >= 2 and len(x) % 2 == 0) else np.nan for x in cr])
    inner = _fill(hole) if np.isfinite(hole).sum() >= 0.8 * len(hole) else None
    return _fill(outer), inner


def _candidates(sh: Shell, tris: np.ndarray) -> np.ndarray:
    """Every height (hb) or angle (polar) a corner of the shell stands at: the grid the tables are cut on, before thinning."""
    v = np.unique(tris.reshape(-1, 3).round(2), axis=0)
    if sh.kind == "hb":
        y = np.unique(np.round(v[:, 1] / 0.1) * 0.1)
        inner = y[1:-1]
        return np.sort(np.concatenate([inner - 0.05, inner + 0.05, [y[0] + 1e-3, y[-1] - 1e-3]]))
    a = np.degrees(np.arctan2(v[:, 1] - sh.centre[1], v[:, 0] - sh.centre[0]))
    if sh.sym:
        a = np.abs(a)
        a = np.concatenate([np.where(a > 90.0, 180.0 - a, a), [0.0, 90.0]])
    return np.unique(np.round(a / 0.25) * 0.25 % 360.0)


def _expand(sh: Shell, q: np.ndarray) -> np.ndarray:
    if sh.kind == "polar" and sh.sym:
        return np.unique(np.round(np.concatenate([q, 180.0 - q, 180.0 + q, 360.0 - q]), 4) % 360.0)
    return q


def _thin(sh: Shell, grid: np.ndarray, rows: list[np.ndarray]) -> np.ndarray:
    """Drop the grid lines a straight line between their neighbours stands in for within the shell's tolerance."""
    m = np.array(rows)  # (cuts, values over the grid, both sides and the hole stacked as rows)
    if sh.kind == "polar":
        a = np.radians(grid)
        px, py = m * np.cos(a), m * np.sin(a)
    keep = list(range(len(grid)))
    cyclic = sh.kind == "polar" and not sh.sym

    def cost(k: int) -> float:
        n = len(keep)
        if not cyclic and k in (0, n - 1):
            return np.inf
        a_, b_, c_ = keep[(k - 1) % n], keep[k], keep[(k + 1) % n]
        if sh.kind == "hb":
            f = (grid[b_] - grid[a_]) / (grid[c_] - grid[a_])
            return float(np.nanmax(np.abs(m[:, a_] + (m[:, c_] - m[:, a_]) * f - m[:, b_])))
        d = np.array([np.cos(np.radians(grid[b_])), np.sin(np.radians(grid[b_]))])
        ax, ay, ex, ey = px[:, a_], py[:, a_], px[:, c_] - px[:, a_], py[:, c_] - py[:, a_]
        den = d[0] * ey - d[1] * ex
        with np.errstate(divide="ignore", invalid="ignore"):
            t = (ax * ey - ay * ex) / den
        t = np.where(np.abs(den) > 1e-9, t, np.inf)
        return float(np.nanmax(np.abs(t - m[:, b_])))

    costs = [cost(k) for k in range(len(keep))]
    while len(keep) > (3 if sh.kind == "polar" else 2):
        k = int(np.argmin(costs))
        if costs[k] > sh.tol:
            break
        keep.pop(k)
        costs.pop(k)
        for j in (k - 1, k):
            if 0 <= j % max(len(keep), 1) < len(keep):
                costs[j % len(keep)] = cost(j % len(keep))
    return np.array(keep)


def measure_hulls(sh: Shell, tris: np.ndarray) -> dict:
    """A shell of flat panels (the shields) as each panel's corners: the corners between two cuts, a metre over each, and only
    those between the panel's two big faces (the thin lip round its edge stands under the camera's tolerance)."""
    from tools.procgen.core.collision import convex_points  # noqa: PLC0415

    axis, cuts = sh.cuts
    edges = [-np.inf, *cuts, np.inf]
    centre = tris.mean(1)[:, axis]
    hulls = []
    for a, b in zip(edges[:-1], edges[1:], strict=True):
        part = tris[(centre >= a - 1.0) & (centre <= b + 1.0)]
        n = np.cross(part[:, 1] - part[:, 0], part[:, 2] - part[:, 0])
        area = np.linalg.norm(n, axis=1)
        order = np.argsort(-area)
        normal = n[order[0]] / area[order[0]]
        t0 = float(part[order[0], 0] @ normal)
        # The other big face: the largest triangle parallel to the first and more than half a metre from its plane.
        other = next(k for k in order[1:] if abs(abs(n[k] @ normal) / area[k] - 1.0) < 1e-3 and abs(float(part[k, 0] @ normal) - t0) > 0.5)
        faces = sorted((t0, float(part[other, 0] @ normal)))
        v = np.unique(part.reshape(-1, 3).round(3), axis=0)
        t = v @ normal
        core = v[(t >= faces[0] - 0.2) & (t <= faces[1] + 0.2)]
        core = core[(core[:, axis] >= a - 1.0) & (core[:, axis] <= b + 1.0)]
        corners, _ = convex_points(core, 24)
        hulls.append([_r(c) for c in corners])
    return {"name": sh.name, "kind": "hulls", "mirror": sh.mirror, "covered": sh.covered, "hulls": hulls}


def measure_panels(sh: Shell, tris: np.ndarray) -> list[dict]:
    """A shell of flat panels (the shields), each panel lofted along its own normal: its recessed face and raised rim become
    stations and a hole, as any shell's."""
    axis, cuts = sh.cuts
    edges = [-np.inf, *cuts, np.inf]
    c = tris.mean(1)[:, axis]
    out = []
    for k, (a, b) in enumerate(zip(edges[:-1], edges[1:], strict=True)):
        part = tris[(c >= a) & (c <= b)]
        v = np.unique(part.reshape(-1, 3), axis=0)
        origin = v.mean(0)
        _, _, vt = np.linalg.svd(v - origin, full_matrices=False)
        u, n = vt[0], vt[2]
        if n[0] < 0:
            n = -n
        w = np.cross(n, u)
        basis = np.array([u, w, n])
        sub = Shell(f"{sh.name}_{k + 1}", sh.region, sh.piece, "hb", tol=sh.tol, mirror=sh.mirror, covered=sh.covered)
        table = measure_shell(sub, part, {"basis": basis.tolist(), "origin": origin.tolist()})
        out.append(table)
    return out


def measure_shell(sh: Shell, tris: np.ndarray, frame: dict | None = None) -> dict:
    """The shell's station table (and the cuts' z) measured from its triangles."""
    if sh.kind == "hulls":
        return measure_hulls(sh, tris)
    from tools.procgen.parts import ea_omega_loft as loft  # noqa: PLC0415

    frame = frame or {"axis": sh.axis, "frame": list(sh.frame)}
    tris = loft.to_local(frame, tris)
    if sh.z is not None:
        z = tris[:, :, 2]
        tris = tris[(z.max(1) > sh.z[0] + 1e-3) & (z.min(1) < sh.z[1] - 1e-3)]
    cand = np.asarray(sh.angles, dtype=float) if sh.angles else _candidates(sh, tris)
    if sh.angles:
        grid_q = grid = cand
    elif sh.kind == "polar" and sh.sym:
        grid_q = cand[cand <= 90.0 + 1e-6]
        grid = _expand(sh, grid_q)
    else:
        grid_q, grid = cand, cand
    zs = np.unique(np.round(tris[:, :, 2].ravel(), 2))
    if sh.z is not None:
        zs = np.unique(np.concatenate([zs[(zs > sh.z[0]) & (zs < sh.z[1])], sh.z]))
    inset = EPS
    if sh.at:
        zs, inset = np.asarray(sh.at), 1.0
    segs = []
    for z0, z1 in zip(zs[:-1], zs[1:], strict=True):
        if z1 - z0 < 2 * EPS:
            continue
        e = min(inset, 0.25 * (z1 - z0))
        a = _station(sh, slice_segments(tris, z0 + e), grid)
        b = _station(sh, slice_segments(tris, z1 - e), grid)
        if not len(slice_segments(tris, 0.5 * (z0 + z1))):
            continue
        segs.append([z0, a, z1, b])
    # Thin the grid on every cut's values (both sides of an hb table, and the holes).
    rows = []
    for _, a, _, b in segs:
        for o, i in (a, b):
            if sh.kind == "hb":
                n = len(grid)
                rows += [o[:n], o[n:2 * n]] + ([i[:n], i[n:2 * n]] if i is not None else [])
            else:
                rows += [o] + ([i] if i is not None else [])
    if sh.angles:
        keep = np.arange(len(grid))
    elif sh.kind == "polar" and sh.sym:
        q_idx = np.searchsorted(grid, grid_q)
        kq = _thin(sh, grid_q, [r[q_idx] for r in rows])
        keep = np.searchsorted(grid, _expand(sh, grid_q[kq]))
    else:
        keep = _thin(sh, grid, rows)
    pick = (lambda v: np.concatenate([v[: len(grid)][keep], v[len(grid):2 * len(grid)][keep], v[-2:]])) if sh.kind == "hb" else (lambda v: v[keep])
    stations = _merge([[z0, pick(a[0]), None if a[1] is None else pick(a[1]), z1, pick(b[0]), None if b[1] is None else pick(b[1])]
                       for z0, a, z1, b in segs], sh.tol)
    stations = _snap_steps(stations)
    if sh.kind == "hb":
        stations = _floors_inside(stations)
    out = {"name": sh.name, "kind": sh.kind, **{k: [[round(x, 6) for x in r] if isinstance(r, list) else r for r in v] if k == "basis" else
                                                 ([round(x, 3) for x in v] if isinstance(v, list) else v) for k, v in frame.items()},
           "mirror": sh.mirror, "covered": sh.covered,
           "stations": [[round(float(z), 2), _r(o), None if i is None else _r(i)] for z, o, i in stations]}
    if sh.kind == "polar":
        out["centre"] = [round(c, 3) for c in sh.centre]
        out["angles"] = [round(float(a), 3) for a in grid[keep]]
    else:
        out["levels"] = [round(float(y), 3) for y in grid[keep]]
    return out


STEP_SNAP_M = 0.15  # two stations closer than this are one step (a sliver between them only troubles the collision)


def _snap_steps(stations: list) -> list:
    """Stations a sliver apart become a step at one z."""
    out = list(stations)
    for k in range(1, len(out)):
        if 0.0 < out[k][0] - out[k - 1][0] < STEP_SNAP_M:
            out[k] = (out[k - 1][0], out[k][1], out[k][2])
    return out


def _floors_inside(stations: list) -> list:
    """A hole that opens at a step from a solid run keeps inside that run's face (its floor is the face), so the floor lies on
    the solid run's end and its collision covers it."""
    out = list(stations)
    for k in range(len(out) - 1):
        (za, oa, ia), (zb, ob, ib) = out[k], out[k + 1]
        if abs(za - zb) > 1e-6 or (ia is None) == (ib is None):
            continue
        solid, holed = (k, k + 1) if ia is None else (k + 1, k)
        o, i = out[solid][1], out[holed][2]
        n = (len(o) - 2) // 2
        i = i.copy()
        i[:n] = np.maximum(i[:n], o[:n])
        i[n:2 * n] = np.minimum(i[n:2 * n], o[n:2 * n])
        i[-2], i[-1] = max(i[-2], o[-2]), min(i[-1], o[-1])
        out[holed] = (out[holed][0], out[holed][1], i)
    return out


def _r(v: np.ndarray) -> list[float]:
    return [round(float(x), 2) for x in v]


def _same(a: np.ndarray | None, b: np.ndarray | None, tol: float) -> bool:
    if (a is None) != (b is None):
        return False
    return a is None or float(np.abs(a - b).max()) < tol


def _merge(segs: list, tol: float) -> list:
    """Join cut pairs into stations: a run of segments a straight loft stands in for becomes one, and a step stays a step."""
    runs: list = []
    for z0, o0, i0, z1, o1, i1 in segs:
        if runs:
            p = runs[-1]
            if abs(p[3] - z0) < 1e-6 and _same(p[4], o0, tol) and _same(p[5], i0, tol) and (p[2] is None) == (i1 is None):
                f = (p[3] - p[0]) / (z1 - p[0])
                mid_o = p[1] + (o1 - p[1]) * f
                mid_i = None if i1 is None else p[2] + (i1 - p[2]) * f
                if _same(mid_o, p[4], tol) and _same(mid_i, p[5], tol):
                    runs[-1] = [p[0], p[1], p[2], z1, o1, i1]
                    continue
        runs.append([z0, o0, i0, z1, o1, i1])
    stations: list = []
    for z0, o0, i0, z1, o1, i1 in runs:
        if not (stations and abs(stations[-1][0] - z0) < 1e-6 and _same(stations[-1][1], o0, tol) and _same(stations[-1][2], i0, tol)):
            stations.append((z0, o0, i0))
        stations.append((z1, o1, i1))
    return stations


# --- collision groups --------------------------------------------------------------------------------------------------------
def _chunks(table: dict, col_points: int = 32) -> list[list]:
    """The shell cut into convex chunks: each z run between two stations, across it each band between two heights (each wall
    beside a hole a chunk of its own), or the whole ring of a polar table (a holed polar ring in eight sectors)."""
    st = table["stations"]
    out = []
    for k in range(len(st) - 1):
        if abs(st[k][0] - st[k + 1][0]) < 1e-6:
            continue
        holed = st[k][2] is not None and st[k + 1][2] is not None
        if table["kind"] == "polar":
            n = len(table["angles"])
            if not holed and n <= col_points // 2:  # a ring small enough for one hull: whole
                out.append([k, k + 1, list(range(n))])
            elif not holed:  # sectors from the centre, each small enough for one hull's corners and without a deep notch
                step = int(np.ceil(n / np.ceil(n / 14)))
                for a in range(0, n, step):
                    idx = [(a + j) % n for j in range(min(step, n - a) + 1)]
                    out += [[k, k + 1, part + [-1]] for part in _notch_free(table, (k, k + 1), idx)]
            else:
                step = max(1, n // 8)  # an annular sector's hull spans its inner arc's chord: kept short
                for a in range(0, n, step):
                    idx = [(a + j) % n for j in range(step + 1)]
                    out.append([k, k + 1, idx + [n + i for i in idx]])
            continue
        n = len(table["levels"])
        y = np.asarray(table["levels"])
        span = (max(st[k][2][-2], st[k + 1][2][-2]), min(st[k][2][-1], st[k + 1][2][-1])) if holed else (np.inf, -np.inf)
        for b in range(n - 1):
            right, left = [b, b + 1], [2 * n - 1 - b, 2 * n - 2 - b]
            if holed and y[b + 1] > span[0] + 1e-6 and y[b] < span[1] - 1e-6:  # a band beside the hole: its two walls apart
                out.append([k, k + 1, right + [2 * n + i for i in right]])
                out.append([k, k + 1, left + [2 * n + i for i in left]])
            else:
                out.append([k, k + 1, right + left])
    return out


def _hull_2d(p: np.ndarray) -> np.ndarray:
    """The 2D convex hull's corners, counter-clockwise (monotone chain)."""
    p = np.unique(p.round(6), axis=0)
    if len(p) < 3:
        return p

    def half(q):
        h: list = []
        for x in q:
            while len(h) >= 2 and (h[-1][0] - h[-2][0]) * (x[1] - h[-2][1]) - (h[-1][1] - h[-2][1]) * (x[0] - h[-2][0]) <= 0:
                h.pop()
            h.append(x)
        return h

    lower, upper = half(p), half(p[::-1])
    return np.array(lower[:-1] + upper[:-1])


def _notch_free(table: dict, stations: tuple[int, int], idx: list[int]) -> list[list[int]]:
    """A polar sector (outline points ``idx``) split in halves until no station's outline dips more than the reach under the
    sector's convex hull (one hull over a deep notch would stand far off the skin)."""
    if len(idx) <= 2:
        return [idx]
    a = np.radians(np.asarray(table["angles"])[idx])
    worst = 0.0
    for k in stations:
        r = np.asarray(table["stations"][k][1])[idx]
        pts = np.stack([r * np.cos(a), r * np.sin(a)], 1)
        hull = _hull_2d(np.vstack([pts, [[0.0, 0.0]]]))
        nxt = np.roll(hull, -1, axis=0)
        outer = (np.linalg.norm(hull, axis=1) > 1e-6) & (np.linalg.norm(nxt, axis=1) > 1e-6)  # the arc's side, not the radii
        edges = (nxt - hull)[outer]
        normals = np.stack([edges[:, 1], -edges[:, 0]], 1) / (np.linalg.norm(edges, axis=1, keepdims=True) + 1e-12)
        depth = ((hull[outer][None] - pts[:, None]) * normals[None]).sum(-1).min(axis=1)  # each point's depth under the arc's hull
        worst = max(worst, float(depth.max()))
    if worst <= COLLISION_REACH:
        return [idx]
    mid = len(idx) // 2
    return _notch_free(table, stations, idx[:mid + 1]) + _notch_free(table, stations, idx[mid:])


def groups(table: dict, reach: float = 0.0, corner_gap: float = 0.8) -> list[list]:
    """Merge neighbouring chunks while one convex hull of them stays within reach of the chunks it stands for (so the hull adds
    at most that much round the skin; the faces where it meets its neighbours are inside the collision): first each band along
    the loft, then the bands of a run across the outline."""
    from tools.procgen.core import collision as col  # noqa: PLC0415
    from tools.procgen.parts import ea_omega_loft as loft  # noqa: PLC0415

    def corners(g: list) -> tuple[np.ndarray, float] | None:
        p = np.unique(loft.hull_groups({**table, "groups": [g[:3]]})[0].round(3), axis=0)
        if len(p) < 4:
            return None
        try:
            return col.convex_points(p, col.MAX_HULL_POINTS)
        except ValueError:
            return None

    chunks = _chunks(table)
    hulls = []
    for c in chunks:
        got = corners(c)
        try:
            hulls.append(col.hull("c", got[0]) if got else None)
        except ValueError:
            hulls.append(None)
    skin = loft.shell_triangles(table)
    area = 0.5 * np.linalg.norm(np.cross(skin[:, 1] - skin[:, 0], skin[:, 2] - skin[:, 0]), axis=1)
    count = np.minimum(np.maximum(1, np.ceil(area / 1.0)), 6000).astype(int)
    i = np.repeat(np.arange(len(skin)), count)
    rng = np.random.default_rng(0)
    r1, r2 = np.sqrt(rng.random(len(i))), rng.random(len(i))
    t = skin[i]
    pts = np.vstack([(1 - r1)[:, None] * t[:, 0] + (r1 * (1 - r2))[:, None] * t[:, 1] + (r1 * r2)[:, None] * t[:, 2], skin.reshape(-1, 3)])

    def fits(g: list) -> bool:
        """The merged hull's surface, where no chunk outside the group holds it, stays within reach of the skin."""
        got = corners(g)
        if got is None or got[1] > corner_gap:
            return False
        try:
            shape = col.hull("g", got[0])
        except ValueError:
            return False
        own = shape.surface_points(2.0)
        lo, hi = shape.bounds()
        members = set(g[3])
        for k, h in enumerate(hulls):
            if h is None or k in members or not len(own):
                continue
            hlo, hhi = h.bounds()
            if np.all(hlo <= hi + 0.01) and np.all(hhi >= lo - 0.01):  # held: inside that chunk's hull (its planes only, no distance)
                own = own[(own @ h.faces.normals.T - h.faces.offsets).max(axis=1) > 1e-3]
        if not len(own):
            return True
        limit = reach or COLLISION_REACH
        near = pts[np.all((pts >= lo - limit - 1.0) & (pts <= hi + limit + 1.0), axis=1)]
        if not len(near):
            return False
        return float(col.nearest_distance(own, near, 3.0).max()) <= limit

    # Greedy: join any two neighbouring groups (their station runs meet or overlap and they share outline points) whose one
    # hull fits, smallest groups first, until none joins.
    zs = [st[0] for st in table["stations"]]
    out = [[*c, [k]] for k, c in enumerate(chunks)]
    tried: set = set()
    joined = True
    while joined:  # one pass tries every neighbouring pair once; a pass that joins any runs again
        joined = False
        out.sort(key=lambda g: (len(g[3]), g[0], min(g[2])))
        a = 0
        while a < len(out):
            b = 0
            while b < len(out):
                ga, gb = out[a], out[b]
                if a == b or zs[ga[1]] < zs[gb[0]] or zs[gb[1]] < zs[ga[0]] or not set(ga[2]) & set(gb[2]):  # runs meet across a step too
                    b += 1
                    continue
                key = (tuple(sorted(ga[3])), tuple(sorted(gb[3])))
                if key in tried:
                    b += 1
                    continue
                tried.add(key)
                u = [min(ga[0], gb[0]), max(ga[1], gb[1]), sorted(set(ga[2]) | set(gb[2])), ga[3] + gb[3]]
                if fits(u):
                    out[a] = u
                    out.pop(b)
                    joined = True
                    if b < a:
                        a -= 1
                    continue
                b += 1
            a += 1
    return [g[:3] for g in out]
