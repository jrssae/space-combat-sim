"""Fittings: shaped pieces (lofts, lattices, tubes, panel sets) measured off the model for the Omega tables."""

from __future__ import annotations

import numpy as np

from tools.refview.hull_measure import connected_parts as _components
from tools.refview.omega_shells import Shell, _r, measure_shell

# The cases the reviews named, shaped first when their box fails the control (:func:`shaped_pieces`) and trimmed to their panels
# or outline when it passes (:func:`trimmed`): the stern's three frames, the keel's cross-block, the pill tanks (rings), the bow's
# round tanks and upper band, the command block's box, the spines' deck plates, the two lattice plates beside the nacelles' cross
# bars, from review 11 the stern pods and the fins beside the nacelles, from review 12 the beam pods.
SHAPED_PIECES = (3784, 3785, 3786, 3643, 4287, 5532, 2537, 1844, 1917, 5024, 5025, 5026, 5027, 5028, 4262, 4263, 5898, 5899,
                 1008, 5952, 1595, 1596, 9193, 9194,  # review 11: the stern pods (rounded, ending near z 1655) and the fins beside the nacelles
                 21, 212, 213, 377, 1219, 1609, 9654, 9804, 9805, 10189, 9061, 9042)  # review 12: the beam pods' parts, sculpted
POD_PIECES, POD_CAP_SCALE = (21, 212, 213, 377, 1219, 1609, 9654, 9804, 9805, 10189, 9061, 9042), 0.3  # the beam pods' parts: a third of the cap
HUB_TOL_M = 0.3  # the hub flank's frames keep their recesses (the coarse default fills them)
HUB_CAP_SCALE = 0.8  # the hub flank's blocks and frames (its open centre frame fits within it)
SHAPED_ROUND_REGIONS = ("engines", "bow_face")  # their round pieces of 20 m or more too
SHAPED_ALL_REGIONS = ("drum_arm_faces",)  # all their pieces of 20 m or more
LOW_FILL_M = 20.0  # pieces this long or more are candidates to be shaped
SHAPED_TRI_BUDGET = 10500  # triangles the shaped fittings may add over their boxes (within the ship's 90 k drawn budget)
WEAPON_PIECES = (1332, 1333, 9255, 9256)
KEPT_PIECES = (1235, 1236, 1237, 1238, 9231, 9232, 9233, 9234)  # the rings round the stern barrels' ends: they carry their collision  # the stern barrels: the stern guns' own meshes draw them (assets/ea_omega.stern_guns)
COVERED_PIECES = {4287: "fuel", 5532: "fuel"}  # shaped pieces with collision of their own (the pill tanks: the fuel section's)


PLATE_M = 0.04  # how thick an open piece's single-sided panels are built (seen edge-on they cover next to nothing, as the model's)
ROUND_TOL = 0.02  # a round piece's outline kept to this share of its width (it reads round, not as an octagon)
TANK_REACH_M = 4.5  # a ring tank's collision one hull over its mouth (its rounder outline would take a dozen)
TANK_TOL_M = 0.5  # the bow's ring tanks (the forward thrusters) kept to this: their ends read round from the front
LATTICE_CELL_M, LATTICE_CELLS = 0.5, 48  # a lattice's grid: cells this size, at most this many each way
PIECE_TOL = 0.05  # a shaped fitting's outline kept to this share of its size
PIECE_TRI_MIN, PIECE_TRI_SHARE = 96, 2.0  # a shaped fitting's triangle cap: this many, or this share of the model piece's own
PANEL_MIN = 0.06  # an open piece's panels smaller than this share of its size each way are left out
PLATES_KEEP = 0.8  # a piece is a panel set only when the panels kept cover this share of its area



def _closed_share(tris: np.ndarray) -> float:
    """The share of a soup's edges two faces share (1 for a closed piece; an open box of single-sided panels far less)."""
    e = np.round(np.concatenate([tris[:, [0, 1]], tris[:, [1, 2]], tris[:, [2, 0]]]), 3)
    a, b = e[:, 0], e[:, 1]
    swap = (a - b) @ np.array([1e6, 1e3, 1.0]) > 0  # each edge written one way round
    key = np.where(swap[:, None], np.concatenate([b, a], 1), np.concatenate([a, b], 1))
    _, count = np.unique(key, axis=0, return_counts=True)
    return float((count == 2).mean())


def measure_plates(pid: int, tris: np.ndarray, region: str) -> dict:
    """An open piece (single-sided panels, as the keel's cross-block) as one thin slab per flat panel: the panel's corners either
    side of its plane."""
    from tools.procgen.core import collision as col  # noqa: PLC0415
    from tools.procgen.parts import ea_omega_loft as loft  # noqa: PLC0415

    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    area = np.linalg.norm(n, axis=1)
    keep = area > 1e-9
    tris, n = tris[keep], n[keep] / area[keep, None]
    n = np.where((n @ np.array([1e6, 1e3, 1.0]))[:, None] < 0, -n, n)  # a panel's two faces one plane
    key = np.round(np.column_stack([n, (tris[:, 0] * n).sum(1) / 0.2]), 2)
    hulls, kept_area = [], 0.0
    size = float(np.ptp(tris.reshape(-1, 3), axis=0).max())
    for k in np.unique(key, axis=0):
        normal = k[:3] / np.linalg.norm(k[:3])
        for group in _components(tris[np.all(key == k, axis=1)]):  # each separate panel in the plane its own slab
            v = np.unique(group.reshape(-1, 3).round(3), axis=0)
            extent = np.sort(np.ptp(v, axis=0))[1:]  # the panel's two in-plane spans
            if extent.min() < PANEL_MIN * size:
                continue
            pts = np.concatenate([v + 0.5 * PLATE_M * normal, v - 0.5 * PLATE_M * normal])
            if len(np.unique(pts.round(2), axis=0)) < 4:
                continue
            try:  # its outline kept to a few corners (a hull's faces are found by trying every three of them)
                corners = col.convex_points(pts, PART_CORNERS * 2)[0]
                hull = [_r(c) for c in corners]
                loft.hull_triangles(np.asarray(hull, dtype=float))
            except ValueError:
                continue
            hulls.append(hull)
            kept_area += float(np.linalg.norm(np.cross(group[:, 1] - group[:, 0], group[:, 2] - group[:, 0]), axis=1).sum())
    if kept_area < PLATES_KEEP * float(area.sum()):  # a curved piece (its facets too small to be panels): not a panel set
        return {"name": f"piece_{pid}", "kind": "hulls", "mirror": [], "covered": False, "hulls": [], "groups": []}
    return {"name": f"piece_{pid}", "kind": "hulls", "mirror": [], "covered": False, "hulls": hulls, "groups": []}


def _open_loft(pid: int, tris: np.ndarray, region: str, axis: int, tol: float) -> dict | None:
    """An open-ended piece (a tube or a box without its ends) lofted along ``axis`` with a wall of ``PLATE_M``: its outline, and
    the same outline set in by the wall as its hole."""
    basis = np.eye(3)[list({0: (1, 2, 0), 1: (2, 0, 1), 2: (0, 1, 2)}[axis])]
    origin = tris.reshape(-1, 3).mean(0)
    sh = Shell(f"piece_{pid}", region, pid, "hb", tol=tol, covered=False, hole=False)
    table = measure_shell(sh, tris, {"basis": basis.tolist(), "origin": origin.tolist()})
    stations = []
    for z, outer, _ in table["stations"]:
        o = np.asarray(outer, dtype=float)
        n = (len(o) - 2) // 2
        lo, hi, span = o[:n], o[n:2 * n], o[-2:]
        if np.min(hi - lo) < 3.0 * PLATE_M or span[1] - span[0] < 3.0 * PLATE_M:
            return None
        inner = np.concatenate([lo + PLATE_M, hi - PLATE_M, [span[0] + PLATE_M, span[1] - PLATE_M]])
        stations.append([z, outer, _r(inner)])
    table["stations"] = stations
    table["groups"] = []
    return table


def box_control(spec: dict, model: np.ndarray, comp: np.ndarray) -> dict[int, float]:
    """Each candidate piece's control score (review 11): the voxel-shell IoU its solid box gets against it where it stands, the
    rest of the model there left out (``omega_score.fill_check``'s rule). A piece whose box scores under the pass mark is worth
    shaping; one whose box passes is a box."""
    from tools.refview import omega_score  # noqa: PLC0415

    paint = [p["id"] for p in spec["pieces"] if p["build"] == "PAINT"]
    kept = ~np.isin(comp, paint)
    index, kcomp = omega_score.TriIndex(model[kept]), comp[kept]
    out = {}
    for p in spec["pieces"]:
        if p["build"] != "MODEL" or p["region"] == "structure" or max(p["size"]) < LOW_FILL_M or p["id"] in WEAPON_PIECES:
            continue
        lo, hi = np.asarray(p["lo"], float), np.asarray(p["hi"], float)
        ids = index.near_ids(lo, hi)
        mine = kcomp[ids] == p["id"]
        out[p["id"]] = omega_score.shell_iou(index.tris[ids][mine], omega_score.box_triangles(lo, hi), lo, hi, index.tris[ids][~mine])
    return out


CONTROL: dict[int, float] = {}  # each candidate's box control score (the last :func:`shaped_pieces`)


def shaped_pieces(spec: dict, model: np.ndarray, comp: np.ndarray) -> list[int]:
    """The pieces to build in their real shape (review 11): every MODEL piece of 20 m or more whose solid box fails the voxel-shell
    check, the named cases first. A named case whose box passes is a box, and says so."""
    from tools.refview import omega_score  # noqa: PLC0415

    control = box_control(spec, model, comp)
    CONTROL.clear()
    CONTROL.update(control)
    worth = {i for i, c in control.items() if c < omega_score.SHELL_IOU}
    boxy = sorted(i for i in SHAPED_PIECES if i not in worth)
    if boxy:
        print(f"  named cases whose box passes (built as boxes): {boxy}")
    return [i for i in SHAPED_PIECES if i in worth] + sorted(worth - set(SHAPED_PIECES))


MOUTH_Z, MOUTH_R, MOUTH_XY = 1590.0, 36.0, (49.3, 45.2)  # the nacelles' mouths: aft of this, within this of an axis (and mirrors)


def in_mouth(p: dict) -> bool:
    """A piece of a nacelle's mouth (its C-ring arcs, teeth and petals: review 11's item B), 20 m or more."""
    lo, hi = np.asarray(p["lo"], float), np.asarray(p["hi"], float)
    if p["region"] != "engines" or lo[2] < MOUTH_Z or max(p["size"]) < LOW_FILL_M:
        return False
    far = np.maximum(np.abs(np.abs(lo[:2]) - MOUTH_XY), np.abs(np.abs(hi[:2]) - MOUTH_XY))
    return float(np.hypot(*far)) < MOUTH_R


def on_hub_flank(p: dict) -> bool:
    """A piece of the drum hub's flank structure (its blocks and frames round the relief: review 13), 12 m or more."""
    centre = 0.5 * (np.asarray(p["lo"], float) + np.asarray(p["hi"], float))
    return p["region"] == "drum_hub" and p["build"] == "MODEL" and 55.0 < abs(centre[0]) < 75.0 and abs(centre[1]) < 55.0 and max(p["size"]) >= 12.0


def named_case(p: dict) -> bool:
    """A piece review 10 named, always built in its shape: the listed ones, the named regions' round pieces and all their pieces
    (of 20 m or more)."""
    if p["id"] in SHAPED_PIECES or in_mouth(p) or on_hub_flank(p):
        return True
    if p["id"] in WEAPON_PIECES:
        return False
    big = max(p["size"]) >= LOW_FILL_M
    return big and (p["region"] in SHAPED_ALL_REGIONS or (p["region"] in SHAPED_ROUND_REGIONS and p.get("shape") == "round"))


PLACE: dict = {}  # where the piece being measured stands: its spec box and the rest of the model there (the harness's view)


def _shape_score(tris: np.ndarray, shape: np.ndarray) -> float:
    """How truly a shape stands for a piece: the voxel-shell IoU of the two inside the piece's box, the rest of the model there
    left out (the harness's measure, :func:`tools.refview.omega_score.fill_check`)."""
    from tools.refview import omega_score  # noqa: PLC0415

    if PLACE:
        return omega_score.shell_iou(tris, shape, PLACE["lo"], PLACE["hi"], PLACE["others"])
    v = tris.reshape(-1, 3)
    return omega_score.shell_iou(tris, shape, v.min(0), v.max(0))


def _box_score(tris: np.ndarray) -> float:
    from tools.refview import omega_score  # noqa: PLC0415

    v = tris.reshape(-1, 3)
    lo, hi = (PLACE["lo"], PLACE["hi"]) if PLACE else (v.min(0), v.max(0))
    return _shape_score(tris, omega_score.box_triangles(lo, hi))


PART_CORNERS, PART_MAX = 16, 48  # a part's hull kept to this many corners; at most this many parts a piece
ROUND_CORNERS = 24  # a round piece's hull keeps more of its round


def _part_hulls(pid: int, tris: np.ndarray, corners: int = 0) -> dict | None:
    """A piece of several solid parts (a truss of bars, a frame, a bracket) as one convex hull a part, each kept to a few corners:
    a diagonal bar stays a diagonal bar. A flat part gets a plate's thickness."""
    from tools.procgen.core import collision as col  # noqa: PLC0415
    from tools.procgen.parts import ea_omega_loft as loft  # noqa: PLC0415

    hulls = []
    for part in _components(tris)[:PART_MAX]:
        v = np.unique(part.reshape(-1, 3).round(3), axis=0)
        if len(v) < 3:
            continue
        c = v.mean(0)
        _, sv, vt = np.linalg.svd(v - c, full_matrices=False)
        if len(sv) < 3 or sv[2] < 1e-3 * max(sv[0], 1e-9):  # flat: thickened across its plane
            v = np.concatenate([v + 0.5 * PLATE_M * vt[-1], v - 0.5 * PLATE_M * vt[-1]])
        try:
            hull = [_r(q) for q in col.convex_points(v, corners or PART_CORNERS)[0]]
            loft.hull_triangles(np.asarray(hull, dtype=float))  # still a volume once rounded
        except ValueError:
            continue
        hulls.append(hull)
    return {"name": f"piece_{pid}", "kind": "hulls", "mirror": [], "covered": False, "hulls": hulls, "groups": []} if hulls else None


def _fitted_lattice(pid: int, tris: np.ndarray, axis: int) -> dict | None:
    """A lattice whose bars keep the piece's own slants: each of :func:`_lattice`'s cells as the hull of the piece's surface inside
    it (8 corners), a box only where that fails (the spines' flank plates: ribs with slanted edges on a rail)."""
    from tools.procgen.core import collision as col  # noqa: PLC0415
    from tools.procgen.parts import ea_omega_loft as loft  # noqa: PLC0415
    from tools.refview.hull_score import _clip  # noqa: PLC0415

    grid = _lattice(pid, tris, axis)
    if grid is None:
        return None
    hulls = []
    for cell in grid["hulls"]:
        c = np.asarray(cell, dtype=float)
        lo, hi = c.min(0) - 1e-3, c.max(0) + 1e-3
        pts = [q for t in tris[np.all(tris.max(1) >= lo, axis=1) & np.all(tris.min(1) <= hi, axis=1)] for q in _clip(list(t), lo, hi)]
        try:
            hull = [_r(q) for q in col.convex_points(np.asarray(pts), 8)[0]] if len(pts) >= 4 else cell
            loft.hull_triangles(np.asarray(hull, dtype=float))
        except ValueError:
            hull = cell
        hulls.append(hull)
    grid["hulls"] = hulls
    return grid


TUBE_PATH = 32  # points round a tube's loop


def _tube(pid: int, tris: np.ndarray) -> dict | None:
    """A closed ring of round section (a ring tank, a hoop) as a swept ellipse: in its own plane, at each of ``TUBE_PATH`` angles
    round its middle, the loop's point halfway across the ring and the ring's half widths in and across the plane."""
    v = np.unique(tris.reshape(-1, 3).round(3), axis=0)
    c = v.mean(0)
    _, _, vt = np.linalg.svd(v - c, full_matrices=False)
    n = vt[2]
    u, w = vt[0], vt[1]
    pu, pw, pn = (v - c) @ u, (v - c) @ w, (v - c) @ n
    ang, rad = np.arctan2(pw, pu), np.hypot(pu, pw)
    edges = np.linspace(-np.pi, np.pi, TUBE_PATH + 1)
    path, a, b = [], [], []
    for k in range(TUBE_PATH):
        sel = (ang >= edges[k]) & (ang < edges[k + 1])
        if sel.sum() < 2:
            return None
        r0, r1 = rad[sel].min(), rad[sel].max()
        if r0 < 0.15 * r1:  # no hole through it: not a ring
            return None
        t = 0.5 * (edges[k] + edges[k + 1])
        mid = 0.5 * (r0 + r1)
        path.append(c + mid * (np.cos(t) * u + np.sin(t) * w) + 0.5 * (pn[sel].max() + pn[sel].min()) * n)
        a.append(0.5 * (r1 - r0))
        b.append(0.5 * float(np.ptp(pn[sel])))
    return {"name": f"piece_{pid}", "kind": "tube", "mirror": [], "covered": False, "path": [_r(q) for q in path],
            "a": [round(float(x), 3) for x in a], "b": [round(float(x), 3) for x in b], "normal": _r(n), "groups": []}


def _round_piece(pid: int, tris: np.ndarray, region: str) -> dict:
    """A round piece (a can, a ring, a tank, a rod) as a polar loft about its own axis (the one its two other spans match
    round), its rings and bores as the loft's steps and hole."""
    v = np.unique(tris.reshape(-1, 3).round(4), axis=0)
    _, _, vt = np.linalg.svd(v - v.mean(0), full_matrices=False)
    if np.all(np.abs(vt).max(axis=1) > 0.98):
        vt = np.eye(3)[np.abs(vt).argmax(axis=1)]
    local = v @ vt.T
    ext = np.ptp(local, axis=0)
    axis = int(np.argmax([abs(ext[k] - np.mean(np.delete(ext, k))) for k in range(3)]))
    u, w = vt[[k for k in range(3) if k != axis][0]], vt[axis]
    basis = np.array([u, np.cross(w, u), w])
    lc = v @ basis.T
    origin = basis.T @ (0.5 * (lc.min(0) + lc.max(0)))
    cross = float(np.mean(np.delete(ext, axis)))
    sh = Shell(f"piece_{pid}", region, pid, "polar", (0.0, 0.0), tol=max(0.03, ROUND_TOL * cross), covered=False)
    table = measure_shell(sh, tris, {"basis": basis.tolist(), "origin": origin.tolist()})
    table["groups"] = []
    return table


SHAPE_GOOD, SHAPE_SLACK = 0.7, 0.05  # a shape scoring this (the harness passes 0.6), or within the slack of the best, will do
NAMED_CAP_SCALE = 1.0  # a named case may take this much over the usual triangle cap
SHAPE_KEEP = 0.65  # a shape scoring under this alone is not kept (unless named): it would not pass where it stands


def measure_piece(pid: int, tris: np.ndarray, region: str, cap_scale: float = 1.0, round_: bool = False, tol: float = 0.0) -> dict | None:
    """One piece in its real shape: every way of tabling it that comes within its triangle cap (a polar loft about its own axis,
    a half-breadth loft, its flat panels, a thin-walled open loft, a round tube, its parts' hulls), scored by the harness's voxel
    shell against the model piece; the cheapest that scores well enough kept. None when none beats its box."""
    from tools.procgen.parts import ea_omega_loft as loft  # noqa: PLC0415

    cap = cap_scale * max(PIECE_TRI_MIN, PIECE_TRI_SHARE * len(tris))
    v = np.unique(tris.reshape(-1, 3).round(4), axis=0)
    tol = tol or max(0.05, PIECE_TOL * float(np.median(np.ptp(v, axis=0))))  # to its cross-section's size: a thin rod keeps its round
    thin = int(np.argmin(np.ptp(v, axis=0)))
    makers = [lambda: _round_piece(pid, tris, region), lambda: _tube(pid, tris), lambda: _plain_loft(pid, tris, region, None, tol, cap),
              lambda: _plain_loft(pid, tris, region, thin, tol, cap), lambda: _plain_loft(pid, tris, region, None, tol, cap, hole=False),
              lambda: measure_plates(pid, tris, region),
              *(lambda k=k: _open_loft(pid, tris, region, k, tol) for k in range(3)), lambda: _part_hulls(pid, tris),
              lambda: _fitted_lattice(pid, tris, thin), lambda: _lattice(pid, tris, thin)]
    if pid in COVERED_PIECES:  # a cup open to the bow: only a loft along the ship has an open mouth, and the score hardly sees a closed one
        makers = [lambda: _plain_loft(pid, tris, region, 2, TANK_TOL_M, cap)]
    elif round_:  # a round piece keeps round: a lathe, a tube, a loft or its hull, never blocks
        makers = [*makers[:5], lambda: _part_hulls(pid, tris, ROUND_CORNERS)]
    found = []  # (score, triangles, table)
    for make in makers:
        try:
            table = make()
        except (ValueError, IndexError, ZeroDivisionError):
            continue
        if table is None or (table["kind"] == "hulls" and not table["hulls"]):
            continue
        try:
            tt = loft.shell_triangles(table)
        except ValueError:
            continue
        if not len(tt) or len(tt) > cap:
            continue
        found.append((_shape_score(tris, tt), len(tt), table))
    if not found:
        return None
    best = max(f[0] for f in found)
    if best <= _box_score(tris):
        return None
    good = [f for f in found if f[0] >= min(SHAPE_GOOD, best - SHAPE_SLACK) and f[0] >= best - 2 * SHAPE_SLACK]
    pick = min(good, key=lambda f: f[1])[2]
    pick["groups"] = []
    return pick


def _lattice(pid: int, tris: np.ndarray, axis: int) -> dict | None:
    """A flat lattice (a grated plate, a truss panel) as bars: its silhouette along ``axis`` on a fine grid, the covered cells
    joined into rectangles, each a bar through the piece's thickness."""
    lo, hi = tris.reshape(-1, 3).min(0), tris.reshape(-1, 3).max(0)
    u, v = [k for k in range(3) if k != axis]
    nu = int(np.clip((hi[u] - lo[u]) / LATTICE_CELL_M, 8, LATTICE_CELLS))
    nv = int(np.clip((hi[v] - lo[v]) / LATTICE_CELL_M, 8, LATTICE_CELLS))
    gu = lo[u] + (np.arange(nu) + 0.5) / nu * (hi[u] - lo[u])
    gv = lo[v] + (np.arange(nv) + 0.5) / nv * (hi[v] - lo[v])
    pu, pv = np.meshgrid(gu, gv, indexing="ij")
    pu, pv = pu.ravel()[:, None], pv.ravel()[:, None]
    a, b, c = tris[:, 0], tris[:, 1], tris[:, 2]
    d = (b[:, v] - c[:, v]) * (a[:, u] - c[:, u]) + (c[:, u] - b[:, u]) * (a[:, v] - c[:, v])
    keep = np.abs(d) > 1e-12
    a, b, c, d = a[keep], b[keep], c[keep], d[keep]
    l1 = ((b[:, v] - c[:, v]) * (pu - c[:, u]) + (c[:, u] - b[:, u]) * (pv - c[:, v])) / d
    l2 = ((c[:, v] - a[:, v]) * (pu - c[:, u]) + (a[:, u] - c[:, u]) * (pv - c[:, v])) / d
    cover = ((l1 >= 0) & (l2 >= 0) & (1.0 - l1 - l2 >= 0)).any(axis=1).reshape(nu, nv)
    if not cover.any() or cover.all():
        return None
    du, dv = (hi[u] - lo[u]) / nu, (hi[v] - lo[v]) / nv
    hulls, left = [], cover.copy()
    for i in range(nu):  # greedy rectangles: a run along v, grown along u while the next row holds the same run
        j = 0
        while j < nv:
            if not left[i, j]:
                j += 1
                continue
            j1 = j
            while j1 + 1 < nv and left[i, j1 + 1]:
                j1 += 1
            i1 = i
            while i1 + 1 < nu and left[i1 + 1, j:j1 + 1].all():
                i1 += 1
            left[i:i1 + 1, j:j1 + 1] = False
            box_lo, box_hi = lo.copy(), hi.copy()
            box_lo[u], box_hi[u] = lo[u] + i * du, lo[u] + (i1 + 1) * du
            box_lo[v], box_hi[v] = lo[v] + j * dv, lo[v] + (j1 + 1) * dv
            hulls.append([_r(np.array([x, y, z])) for x in (box_lo[0], box_hi[0]) for y in (box_lo[1], box_hi[1]) for z in (box_lo[2], box_hi[2])])
            j = j1 + 1
    return {"name": f"piece_{pid}", "kind": "hulls", "mirror": [], "covered": False, "hulls": hulls, "groups": []}


def _plain_loft(pid: int, tris: np.ndarray, region: str, seen: int | None, tol: float, cap: float, hole: bool = True) -> dict | None:
    """A half-breadth loft: along a ship's axis it is seen through (``seen``), else along its thinnest axis when it is a plate or
    its longest, in its own frame (on the ship's axes when it lies along them)."""
    from tools.procgen.parts import ea_omega_loft as loft  # noqa: PLC0415

    v = np.unique(tris.reshape(-1, 3).round(4), axis=0)
    origin = v.mean(0)
    if seen is not None:
        basis = np.eye(3)[list({0: (1, 2, 0), 1: (2, 0, 1), 2: (0, 1, 2)}[seen])]
    else:
        _, _, vt = np.linalg.svd(v - origin, full_matrices=False)
        if np.all(np.abs(vt).max(axis=1) > 0.98):
            vt = np.eye(3)[np.abs(vt).argmax(axis=1)]
        ext = np.ptp((v - origin) @ vt.T, axis=0)
        by = np.argsort(ext)
        axis = by[0] if ext[by[0]] < 0.35 * ext[by[1]] else by[2]
        u, w = vt[[k for k in range(3) if k != axis][0]], vt[axis]
        basis = np.array([u, np.cross(w, u), w])
    for _ in range(3):
        table = measure_shell(Shell(f"piece_{pid}", region, pid, "hb", tol=tol, covered=False, hole=hole), tris,
                              {"basis": basis.tolist(), "origin": origin.tolist()})
        if len(loft.shell_triangles(table)) <= cap:
            return table
        tol *= 2.0
    return None
