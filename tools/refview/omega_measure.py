"""Measure the Omega's shells and fittings off the M10-T68 build spec into the generator's tables (``parts/ea_omega_data``).

Reads the spec (``references/screenshots/M10-T68 Omega review/spec``: the pieces list and the piece labels) and the Agamemnon
model in the ship's frame (gitignored, on the maintainer's machine). Writes, per region, the shells as station tables (the
outline at each station, see ``parts/ea_omega_loft.py``) with their collision groups, and the MODEL pieces' extents. Nothing
of the model's mesh is copied: each shell is re-measured as a loft through sections, each piece as its box. The mesh itself stays
gitignored, on the maintainer's machine, and is never committed; only the measured tables are (Q104; credited in
docs/third-party.md).

    python3 -m tools.refview.omega_measure [--only drum_arms,engines]
"""

from __future__ import annotations

import argparse
import dataclasses
import json
import sys
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
SPEC = ROOT / "references" / "screenshots" / "M10-T68 Omega review" / "spec"
MODEL = ROOT / "references" / "Agamemnon_B5_FBX" / "agamemnon_ship_frame.npy"
OUT = ROOT / "tools" / "procgen" / "parts" / "ea_omega_data"
# The tables keep the reference's licence, not the code's (Q118; docs/third-party.md, "Reference-derived data").
LICENCE = (
    "The reference's Creative Commons licence (variant TBD, maintainer to confirm): "
    "measured from a third-party reference model, not GPL; attribution in docs/third-party.md, 'Reference-derived data'"
)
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


# The shells, bow to stern (the spec's 73 big shells; the long thin ones on the drum and the spine are fittings).
SHELLS = [
    Shell("probe_bulb", "bow_face", 4063, "polar", (-29.0, -136.1), sym=True, hole=False, tol=1.0),
    Shell("bow_block", "bow_face", 1915, "hb", sym=True, tol=1.0, slabs=(38.0, 9.0), z=(177.62, 325.7), at=(177.62, 190.66, 325.7)),
    Shell("shield_r", "bow_face", 5945, "hulls", mirror=["x"], cuts=(1, (-55.0, 53.0))),
    Shell("command_block", "command_block", 1877, "polar", sym=True, hole=False, tol=1.0, z=(319.0, 372.0)),
    Shell("spine_fore_core", "spine_fore", 1877, "polar", sym=True, hole=False, tol=1.0, z=(372.0, 507.0)),
    Shell("collar_fore", "collars", 633, "polar", sym=True, z=(504.0, 546.0), hole=False, tol=1.0),
    Shell("hub", "drum_hub", 633, "polar", sym=True, z=(546.0, 872.0), hole=False),
    Shell("collar_aft", "collars", 633, "polar", sym=True, z=(872.0, 914.0), hole=False, tol=1.0),
    Shell("hub_core", "drum_hub", 2575, "polar", sym=True, hole=False),
    Shell("hub_bar_a", "drum_hub", 6685, "hb", mirror=["x", "y", "xy"], covered=False, frame=(47.8, 43.8, 45.0), split_x=True, at=(547.65, 552.0, 863.4, 868.53)),
    Shell("hub_bar_b", "drum_hub", 9451, "hb", mirror=["x", "y", "xy"], covered=False, frame=(80.6, 90.2, 45.0), at=(547.65, 552.24, 863.94, 868.53)),
    Shell("hub_bar_c", "drum_hub", 7905, "hb", mirror=["x", "y", "xy"], covered=False, frame=(72.9, 163.2, 45.0), at=(555.49, 561.39, 856.3, 862.2)),
    # The arms' end frames run a metre into the arm, so their recesses' floors (the end faces' panels, drawn with the frames'
    # own outlines, the slot open) lie 1.1 m off the model's at z 564.2 and 853.3; the arm's core ends there under them.
    Shell("arm_rim_fore_r", "drum_arms", 84, "hb", half=True, tol=1.0, mirror=["x", "y", "xy"], z=(546.2, 565.3), at=(546.2, 565.3),
          covered=False),
    Shell("arm_up_r", "drum_arms", 84, "hb", half=True, tol=1.0, mirror=["x", "y", "xy"], z=(565.3, 852.2), at=(565.3, 852.2)),
    Shell("arm_rim_aft_r", "drum_arms", 84, "hb", half=True, tol=1.0, mirror=["x", "y", "xy"], z=(852.2, 871.35), at=(852.2, 871.35),
          covered=False),
    Shell("spine_mid_core", "spine_aft", 1918, "polar", sym=True, hole=False, tol=1.0, z=(911.0, 1085.0)),
    Shell("spine_aft_core", "spine_aft", 1918, "polar", sym=True, hole=False, tol=1.0, z=(1085.0, 1247.0)),
    Shell("housing", "reactor_housing", 2, "polar", sym=True, hole=False, tol=1.2, reach=2.5, corner_gap=0.1),
    Shell("housing_fin_r", "reactor_housing", 8916, "hb", mirror=["x"], hole=False, open_root=True, at=(1193.08, 1237.6, 1288.5, 1362.8, 1393.38)),
    # Each nacelle's body a lathe (review 11): the casing, the can and its aft ring, the neck, the bell, the bore and the lip, on a
    # 15 degree grid (the teeth at 30 + 60k and the petal slots between fall on it), cut at the profile's breaks; the C-ring arcs,
    # the teeth and the mouth's other parts are shaped pieces of their own.
    Shell("engine_up_r", "engines", 5906, "polar", (49.3, 45.2), tol=0.3, corner_gap=0.9, mirror=["x", "y", "xy"], z=(1417.0, 1676.0),
          angles=tuple(float(a) for a in range(0, 360, 15)),
          at=(1417.6, 1423.0, 1440.0, 1458.0, 1463.0, 1468.0, 1475.0, 1482.0, 1500.0, 1514.0, 1536.0, 1549.0, 1553.0, 1560.0, 1568.0,
              1573.4, 1577.6, 1584.0, 1588.6, 1596.0, 1600.0, 1608.0, 1620.0, 1635.3, 1638.7, 1642.0, 1646.3, 1651.0, 1656.4, 1662.5,
              1672.2, 1673.2)),
    Shell("cowl_up", "engines", 3995, "hb", sym=True, mirror=["y"], hole=False),
]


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
SHAPED_TRI_BUDGET = 10500  # triangles the shaped fittings may add over their boxes (the 90 k drawn budget, Q105)
# Unnamed shaped pieces the harness's fill check found reading untrue in place (their neighbours' boxes, the shells round them):
# left as boxes. Written by hand from a score run (``omega_score --out``'s fill rows); the named cases are never left out.
MISREAD = Path(__file__).with_name("omega_misread.json")
WEAPON_PIECES = (1332, 1333, 9255, 9256)
KEPT_PIECES = (1235, 1236, 1237, 1238, 9231, 9232, 9233, 9234)  # the rings round the stern barrels' ends: they carry their collision  # the stern barrels: the stern guns' own meshes draw them (assets/ea_omega.stern_guns)
COVERED_PIECES = {4287: "fuel", 5532: "fuel"}  # shaped pieces with collision of their own (the pill tanks: the fuel section's)


PLATE_M = 0.04  # how thick an open piece's single-sided panels are built (seen edge-on they cover next to nothing, as the model's)
ROUND_TOL = 0.02  # a round piece's outline kept to this share of its width (it reads round, not as an octagon)
TANK_REACH_M = 4.5  # a ring tank's collision one hull over its mouth (its rounder outline would take a dozen)
TANK_ROUND_TOL = 0.01  # the bow's ring tanks (the forward thrusters) rounder still: their ends read round from the front (review 14)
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


def _components(tris: np.ndarray) -> list[np.ndarray]:
    """A piece's connected parts (triangles sharing corners), largest first."""
    keys = np.unique(tris.reshape(-1, 3).round(3), axis=0, return_inverse=True)[1].reshape(-1, 3)
    parent = np.arange(keys.max() + 1)

    def find(i: int) -> int:
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    for a, b, c in keys:
        ra, rb, rc = find(a), find(b), find(c)
        parent[rb] = ra
        parent[find(rc)] = ra
    root = np.array([find(k[0]) for k in keys])
    parts = [tris[root == r] for r in np.unique(root)]
    return sorted(parts, key=lambda t: -float(np.ptp(t.reshape(-1, 3), axis=0).prod() + np.ptp(t.reshape(-1, 3), axis=0).sum()))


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
    from tools.refview.omega_score import _clip  # noqa: PLC0415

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


def _round_piece(pid: int, tris: np.ndarray, region: str, share: float = 0.0) -> dict:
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
    sh = Shell(f"piece_{pid}", region, pid, "polar", (0.0, 0.0), tol=max(0.03, (share or ROUND_TOL) * cross), covered=False)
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
    makers = [lambda: _round_piece(pid, tris, region, TANK_ROUND_TOL if pid in COVERED_PIECES else 0.0), lambda: _tube(pid, tris), lambda: _plain_loft(pid, tris, region, None, tol, cap),
              lambda: _plain_loft(pid, tris, region, thin, tol, cap), lambda: _plain_loft(pid, tris, region, None, tol, cap, hole=False),
              lambda: measure_plates(pid, tris, region),
              *(lambda k=k: _open_loft(pid, tris, region, k, tol) for k in range(3)), lambda: _part_hulls(pid, tris),
              lambda: _fitted_lattice(pid, tris, thin), lambda: _lattice(pid, tris, thin)]
    if round_:  # a round piece keeps round: a lathe, a tube, a loft or its hull, never blocks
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


# --- sections ----------------------------------------------------------------------------------------------------------------
def slice_segments(tris: np.ndarray, z0: float) -> np.ndarray:
    """The section of a triangle soup at z0 as 2D segments (n, 2, 2)."""
    z = tris[:, :, 2] - z0
    tris = tris[(z.min(1) < 0) & (z.max(1) > 0)]
    z = tris[:, :, 2] - z0
    out = []
    for i, j in ((0, 1), (1, 2), (2, 0)):
        a, b, za, zb = tris[:, i], tris[:, j], z[:, i], z[:, j]
        cut = za * zb < 0
        u = np.where(cut, za / np.where(cut, za - zb, 1.0), 0.0)
        out.append((a[:, :2] + u[:, None] * (b[:, :2] - a[:, :2]), cut))
    pts = np.stack([p for p, _ in out], 1)
    cut = np.stack([c for _, c in out], 1)
    segs = [pts[k][cut[k]] for k in range(len(tris)) if cut[k].sum() == 2]
    return np.asarray(segs).reshape(-1, 2, 2)


def crossings_h(segs: np.ndarray, ys: np.ndarray) -> list[np.ndarray]:
    """The sorted x where each horizontal line y crosses the outline."""
    if not len(segs):
        return [np.zeros(0) for _ in ys]
    a, b = segs[:, 0], segs[:, 1]
    dy = b[:, 1] - a[:, 1]
    with np.errstate(divide="ignore", invalid="ignore"):
        u = (ys[:, None] - a[None, :, 1]) / dy[None]
    ok = (u >= 0) & (u < 1) & (np.abs(dy) > 1e-9)[None]
    x = a[None, :, 0] + u * (b[:, 0] - a[:, 0])[None]
    return [np.sort(x[k][ok[k]]) for k in range(len(ys))]


def crossings_r(segs: np.ndarray, c: tuple[float, float], ang: np.ndarray) -> list[np.ndarray]:
    """The sorted distances where each ray from c crosses the outline."""
    if not len(segs):
        return [np.zeros(0) for _ in ang]
    d = np.stack([np.cos(ang), np.sin(ang)], 1)
    a = segs[:, 0] - np.asarray(c)
    e = segs[:, 1] - segs[:, 0]
    den = d[:, None, 0] * e[None, :, 1] - d[:, None, 1] * e[None, :, 0]
    with np.errstate(divide="ignore", invalid="ignore"):
        t = (a[None, :, 0] * e[None, :, 1] - a[None, :, 1] * e[None, :, 0]) / den
        u = (a[None, :, 0] * d[:, None, 1] - a[None, :, 1] * d[:, None, 0]) / den
    ok = (np.abs(den) > 1e-12) & (u >= 0) & (u < 1) & (t > 0)
    return [np.sort(t[k][ok[k]]) for k in range(len(ang))]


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


# --- pieces ------------------------------------------------------------------------------------------------------------------
REGION_FILES = {"probe": "bow_face", "bow_face": "bow_face", "beam_pods": "beam_pods", "command_block": "command_block",
                "spine_fore": "spine_fore", "gun_houses": "gun_houses", "collar_fore": "collars", "collar_aft": "collars",
                "drum_hub": "drum_hub", "drum_arm_faces": "drum_arms", "drum_arm_sides": "drum_arms", "spine_aft": "spine_aft",
                "reactor_housing": "reactor_housing", "engines": "engines", "tail": "engines"}


PAINT_BRACE_REGIONS = ("drum_arm_sides", "drum_arm_faces", "spine_fore", "spine_aft", "engines")


TRIM_GAIN, TRIM_TRI_BUDGET = 0.1, 2200  # a box-like piece trimmed when its panels or outline score this much over its box


RELIEF_CAP_SCALE = 0.3  # the hub flank's relief pieces: a third of the usual cap
XCELL_NODE = 0.25  # a truss cell's node this share of its size round
ROD_CORNERS = 6  # a truss band's diagonal as a bar of this many corners


def is_truss_cell(p: dict) -> bool:
    """One cell of the hub's truss bands along its chamfers (an X brace with a node, 16 x 16 x 17 m): review 13."""
    return p["region"] == "drum_hub" and p["build"] == "PAINT" and [round(x) for x in sorted(p["size"])] == [16, 16, 17]


def _xcell(pid: int, tris: np.ndarray) -> dict | None:
    """A truss band's ring fitting as its node: a square turned to a diamond in the cell's own plane, as thick as the cell stands
    off it (the band's diagonals, pieces of their own, run between the nodes)."""
    v = np.unique(tris.reshape(-1, 3).round(3), axis=0)
    c = v.mean(0)
    _, _, vt = np.linalg.svd(v - c, full_matrices=False)
    u, w, n = vt[0], vt[1], vt[2]
    pu, pw, pn = (v - c) @ u, (v - c) @ w, (v - c) @ n
    mu, mw = 0.5 * (pu.min() + pu.max()), 0.5 * (pw.min() + pw.max())
    r = XCELL_NODE * float(min(np.ptp(pu), np.ptp(pw)))
    node = [(mu - r, mw), (mu, mw - r), (mu + r, mw), (mu, mw + r)]
    return {"name": f"piece_{pid}", "kind": "hulls", "mirror": [], "covered": False, "groups": [],
            "hulls": [[_r(c + q[0] * u + q[1] * w + h * n) for q in node for h in (pn.min(), pn.max())]]}


def is_band_rod(p: dict, tris: np.ndarray) -> bool:
    """One of the hub's truss diagonals (along its chamfers and on its flanks): a long thin rod the spec leaves to paint."""
    centre = 0.5 * (np.asarray(p["lo"], float) + np.asarray(p["hi"], float))
    if p["region"] != "drum_hub" or p["build"] != "PAINT" or not (35.0 < abs(centre[0]) < 75.0 and abs(centre[1]) < 62.0):
        return False
    v = tris.reshape(-1, 3)
    sv = np.linalg.svd(v - v.mean(0), compute_uv=False)
    return len(sv) == 3 and sv[0] > 4.0 * sv[1]


def relief(spec: dict, model: np.ndarray, comp: np.ndarray, region_of: dict, shell_ids: set) -> list:
    """The hub flanks' relief the spec leaves to paint, built in its shape (review 13): its truss bands' nodes and diagonals, its
    valve pods and tanks round (``trim_<id>``: the fill check scores only the spec's MODEL pieces)."""
    from tools.procgen.parts import ea_omega_loft as loft  # noqa: PLC0415

    out = []
    for p in spec["pieces"]:
        if p["region"] != "drum_hub" or p["build"] != "PAINT" or p["id"] in shell_ids:
            continue
        tris = model[comp == p["id"]]
        cell, rod = is_truss_cell(p), is_band_rod(p, tris)
        if not (cell or rod or built_paint(p)):
            continue
        if cell:
            table = _xcell(p["id"], tris)
        elif rod:
            table = _part_hulls(p["id"], tris, ROD_CORNERS)
        else:
            table = measure_piece(p["id"], tris, region_of[p["id"]], cap_scale=RELIEF_CAP_SCALE, round_=p.get("shape") == "round")
        if table is None or not len(loft.shell_triangles(table)):
            continue  # a box, as the pieces list draws it
        table["name"], table["groups"] = f"trim_{p['id']}", []
        shell_ids.add(p["id"])
        out.append((region_of[p["id"]], table))
    return out


def trimmed(spec: dict, model: np.ndarray, comp: np.ndarray, by_id: dict, region_of: dict, shell_ids: set, index, kcomp, only: set) -> tuple[list, int]:
    """Box-like pieces (their box passes the control, so they are not shaped pieces and the fill check leaves them to the eye)
    cut to their real panels or outline where that reads clearly truer (``trim_<id>``): an open box built as its faces, a fin with
    its slope. The named ones first, the rest by gain per triangle within ``TRIM_TRI_BUDGET``."""
    from tools.procgen.parts import ea_omega_loft as loft  # noqa: PLC0415
    from tools.refview import omega_score  # noqa: PLC0415

    offers = []
    for pid, c in CONTROL.items():
        p = by_id[pid]
        if c < omega_score.SHELL_IOU or pid in shell_ids or painted(p) or (only and region_of[pid] not in only) or pid not in SHAPED_PIECES:
            continue  # only the named boxy cases are trimmed now: the budget went to the hub flank's relief (review 13)
        tris = model[comp == pid]
        lo, hi = np.asarray(p["lo"], float), np.asarray(p["hi"], float)
        ids = index.near_ids(lo, hi)
        PLACE.update(lo=lo, hi=hi, others=index.tris[ids][kcomp[ids] != pid])
        v = np.unique(tris.reshape(-1, 3).round(4), axis=0)
        thin = int(np.argmin(np.ptp(v, axis=0)))
        tol = max(0.05, PIECE_TOL * float(np.median(np.ptp(v, axis=0))))
        found = []
        for make in (lambda: measure_plates(pid, tris, region_of[pid]), lambda: _plain_loft(pid, tris, region_of[pid], thin, tol, 96)):
            try:
                table = make()
                tt = loft.shell_triangles(table) if table else None
            except (ValueError, IndexError, ZeroDivisionError):
                continue
            if tt is not None and len(tt) and len(tt) <= 96:
                found.append((_shape_score(tris, tt), len(tt), table))
        box = _box_score(tris)
        PLACE.clear()
        if not found:
            continue
        best = max(f[0] for f in found)
        score, n, table = found[0] if found[0][0] >= best - 0.05 and found[0][2]["kind"] == "hulls" else max(found, key=lambda f: f[0])  # an open piece as its panels
        if score - box < (0.0 if pid in SHAPED_PIECES else TRIM_GAIN):
            continue
        table["name"], table["groups"] = f"trim_{pid}", []
        offers.append((np.inf if pid in SHAPED_PIECES else (score - box) / max(n - 12, 1), pid, table, n - 12))
    offers.sort(key=lambda o: -o[0])
    out, spent = [], 0
    for _, pid, table, extra in offers:
        if pid not in SHAPED_PIECES and spent + extra > TRIM_TRI_BUDGET:
            continue
        spent += extra
        shell_ids.add(pid)
        out.append((region_of[pid], table))
    return out, spent


MIRROR_TWINS = {1981: 8313, 2084: 8921, 2085: 8922, 2086: 8923, 2124: 8918, 2125: 8919}  # the hub's port centre frame and its X-truss
TURNED_REGIONS = ("beam_pods",)  # the port beam pod is the starboard one turned half round the spine (the Agamemnon's)


def _pid(name: str) -> int | None:
    tail = name.rsplit("_", 1)[-1]
    return int(tail) if tail.isdigit() else None


def twins(regions: dict[str, dict]) -> int:
    """Pieces built as their twins' copies so the two sides match (review 14): the hub's port centre frame and its X-truss as the
    starboard ones mirrored, the port beam pod as the starboard one turned (``copy`` in a table; a box turned with it). Returns
    how many were copied."""
    import copy  # noqa: PLC0415

    from tools.procgen.parts import ea_omega_loft as loft  # noqa: PLC0415

    done = 0
    for name, data in regions.items():
        shells = {_pid(t["name"]): t for t in data["shells"] if t["name"].startswith(("piece_", "trim_"))}
        for target, source in MIRROR_TWINS.items():
            if source in shells:
                data["shells"] = [t for t in data["shells"] if _pid(t["name"]) != target or not t["name"].startswith(("piece_", "trim_"))]
                twin = copy.deepcopy(shells[source])
                twin.update(name=f"trim_copy_{target}", copy="x")
                data["shells"].append(twin)
                done += 1
        if name not in TURNED_REGIONS:
            continue
        port = [t for t in data["shells"] if t["name"].startswith(("piece_", "trim_")) and float(loft.shell_triangles(t)[:, :, 0].mean()) < 0.0]
        data["shells"] = [t for t in data["shells"] if not any(t is q for q in port)]
        for t in [t for t in data["shells"] if t["name"].startswith(("piece_", "trim_")) and not t.get("copy")]:
            twin = copy.deepcopy(t)
            twin.update(name=f"trim_copy_{_pid(t['name'])}", copy="turn")
            data["shells"].append(twin)
            done += 1
        boxes = [p for p in data["pieces"] if p[0] + p[3] > 0.0]
        data["pieces"] = boxes + [[*_r(np.array([-p[3], -p[4], p[2]])), *_r(np.array([-p[0], -p[1], p[5]])), p[6]] for p in boxes]
        done += len(boxes)
    return done


SEAT_REACH_M, SEAT_INTO_M = 3.0, 0.02  # a loose group moved onto the hull within this, sunk this far into it; one farther off
# stood on something the build does not have, and is left out


def _shift(table: dict, d: np.ndarray, hull: int | None = None) -> None:
    """Move a shaped piece's table (or one hull of it) by ``d`` (a twin's copy moves its source's numbers the mirrored way)."""
    d = np.asarray(d, dtype=float) * {"x": np.array([-1.0, 1.0, 1.0]), "turn": np.array([-1.0, -1.0, 1.0])}.get(table.get("copy", ""), 1.0)
    if table["kind"] == "hulls":
        for k in ([hull] if hull is not None else range(len(table["hulls"]))):
            table["hulls"][k] = [_r(np.asarray(q, dtype=float) + d) for q in table["hulls"][k]]
    elif table["kind"] == "tube":
        table["path"] = [_r(np.asarray(q, dtype=float) + d) for q in table["path"]]
    else:
        table["origin"] = [round(float(x), 3) for x in np.asarray(table["origin"], dtype=float) + d]


def seat(regions: dict[str, dict]) -> tuple[int, list]:
    """Nothing floats (reviews 11 and 12): the drawn hull is one piece. Every group of the tables' fittings that touch each other
    but not the hull (as the drawn triangles have it: a round bar's flats, not its box) is moved as one onto the hull's nearest
    point within reach, sunk ``SEAT_INTO_M`` in; a group farther off stood on something the build does not have, and is left out.
    Returns how many groups were moved and the ones still loose."""
    from tools.procgen.core import floating  # noqa: PLC0415
    from tools.procgen.parts import ea_omega_loft as loft  # noqa: PLC0415
    from tools.procgen.parts.ea_omega import mirrored  # noqa: PLC0415

    copies = {sh.name: [""] + sh.mirror for sh in SHELLS}
    moved, left, dropped = 0, [], 0
    for _ in range(8):
        tris, items = [], []  # items: None for a shell (never moved), else (kind, ref, index)
        for data in regions.values():
            for t in data["shells"]:
                if t["name"].startswith(("piece_", "trim_")):
                    if t["kind"] == "hulls":
                        for k, h in enumerate(t["hulls"]):
                            tt = loft.hull_triangles(np.asarray(h, dtype=float))
                            tris.append(tt)
                            items += [("hull", t, k)] * len(tt)
                    else:
                        tt = loft.shell_triangles(t)
                        tris.append(tt)
                        items += [("table", t, None)] * len(tt)
                    continue
                tri, tags = loft.shell_parts(t)
                tri = tri[~np.isin(tags, [getattr(loft, k) for k in HIDDEN_TAGS.get(t["name"], ())])]
                base = t["name"].rsplit("_", 1)[0] if t["name"] not in copies else t["name"]
                for m in copies.get(base, [""]):
                    tt = mirrored(tri, m)
                    tris.append(tt)
                    items += [None] * len(tt)
            for p in data["pieces"]:
                tt = loft.piece_triangles(np.asarray(p[0:3]), np.asarray(p[3:6]), int(p[6]))
                tris.append(tt)
                items += [("piece", p, None)] * len(tt)
        soup = np.concatenate(tris)
        group = floating.groups(soup, TOUCH_M)[floating.parts(soup)]
        left = [g for g in range(1, int(group.max()) + 1)]
        if not left:
            break
        hull = group == 0
        gone = []
        for g in left:
            mine = group == g
            members = {(id(items[i][1]), items[i][2]): items[i] for i in np.flatnonzero(mine) if items[i] is not None}
            if any(items[i] is None for i in np.flatnonzero(mine)):
                continue  # a loose shell: never moved
            lo, hi = soup[mine].reshape(-1, 3).min(0) - SEAT_REACH_M, soup[mine].reshape(-1, 3).max(0) + SEAT_REACH_M
            near = hull & np.all(soup.max(1) >= lo, axis=1) & np.all(soup.min(1) <= hi, axis=1)
            d, a, b = floating.nearest_pair(soup[mine], soup[near]) if near.any() else (np.inf, None, None)
            if d > SEAT_REACH_M:
                gone += list(members.values())
                continue
            step = (b - a) * (1.0 + SEAT_INTO_M / max(d, 1e-6))
            for kind, ref, k in members.values():
                if kind == "piece":
                    ref[0:3] = _r(np.asarray(ref[0:3]) + step)
                    ref[3:6] = _r(np.asarray(ref[3:6]) + step)
                else:
                    _shift(ref, step, k)
            moved += 1
        for kind, ref, k in gone:  # left out: a box, one hull of a shaped piece, or a whole shaped piece
            for data in regions.values():
                if kind == "piece" and any(p is ref for p in data["pieces"]):
                    data["pieces"] = [p for p in data["pieces"] if p is not ref]
                elif kind == "hull" and any(t is ref for t in data["shells"]):
                    ref["hulls"][k] = None
                elif kind == "table" and any(t is ref for t in data["shells"]):
                    data["shells"] = [t for t in data["shells"] if t is not ref]
        for data in regions.values():
            for t in data["shells"]:
                if t["kind"] == "hulls" and any(h is None for h in t["hulls"]):
                    t["hulls"] = [h for h in t["hulls"] if h is not None]
            data["shells"] = [t for t in data["shells"] if t["kind"] != "hulls" or t["hulls"]]
        dropped += len(gone)
    print(f"  {dropped} fittings left out (standing on nothing the build has)")
    return moved, left


SMALL_PAINT_M, SMALL_PAINT_REGIONS = 10.0, ("bow_face", "command_block", "reactor_housing", "engines")  # painted for budget (review 13)
SPINE_STRUT_M = 23.0  # the fore spine's struts this long (a bay's length) are built, not painted


def painted(p: dict) -> bool:
    """A MODEL piece moved to paint for the triangle budget (Q105): the arms' cross-braced bays, the arms', spines' and engines'
    bracing (struts, and bars 2 m or thinner) and their pieces under 10 m; never a named case."""
    if p["region"] == "structure" or named_case(p) or p["id"] in KEPT_PIECES:
        return False
    if p["region"] == "drum_arm_sides" and _in_bay(p):
        return True
    if p["region"] == "spine_fore" and max(p["size"]) >= SPINE_STRUT_M:
        return False  # the fore spine's bay-long struts are built: its strict share needs them
    if p["region"] in SMALL_PAINT_REGIONS and max(p["size"]) < SMALL_PAINT_M:
        return True  # the finest fittings where the strict share has room, painted for the hub flank's relief (review 13)
    thin = p["category"] == "rod_or_strut" or sorted(p["size"])[1] <= 2.0
    return p["region"] in PAINT_BRACE_REGIONS and (thin or max(p["size"]) < 10.0)


# The arms' cross-braced bays (the drum's cross-bracing, painted first): 31 m cells along the arms' lower lobes, |x| 60-92,
# |y| 147-182, the whole length of the drum; every fitting inside one, its frame and rings, goes to paint.
BAY_X, BAY_Y, BAY_Z = (60.0, 92.0), (146.5, 182.0), (546.0, 872.0)


def _in_bay(p: dict) -> bool:
    lo, hi = np.abs(np.asarray(p["lo"])), np.abs(np.asarray(p["hi"]))
    x0, x1 = sorted((lo[0], hi[0])) if np.sign(p["lo"][0]) == np.sign(p["hi"][0]) else (0.0, max(lo[0], hi[0]))
    y0, y1 = sorted((lo[1], hi[1])) if np.sign(p["lo"][1]) == np.sign(p["hi"][1]) else (0.0, max(lo[1], hi[1]))
    return (x0 >= BAY_X[0] - 4.0 and x1 <= BAY_X[1] + 1.0 and y0 >= BAY_Y[0] - 1.0 and y1 <= BAY_Y[1] + 1.0
            and p["lo"][2] >= BAY_Z[0] and p["hi"][2] <= BAY_Z[1])


PAINTED: dict[str, list[int]] = {}  # the MODEL pieces moved to paint, by region file (the harness's fill check leaves them out)


BALL_SPAN = 0.8  # a round piece whose sides are all within this share of each other is a ball, not a bar


def _drawn_as(p: dict) -> int:
    """How a box piece is drawn (``ea_omega_loft.BOX``, ``BAR``, ``BALL``, ``DISC``): a round one as a bar, as a ball when its
    sides match; the spines' valves as six-sided discs (review 13's budget)."""
    if p.get("shape") != "round":
        return 0
    if p["build"] == "PAINT" and p["region"] in ("spine_fore", "spine_aft"):
        return 3
    return 2 if min(p["size"]) >= BALL_SPAN * max(p["size"]) else 1


def built_paint(p: dict) -> bool:
    """A piece the spec leaves to paint that is built all the same (review 12): the round valves on the spines' flank grids (8 m
    or more), and the hub flanks' relief, its truss bands, valve pods and tanks (8 m or more, shaped: :func:`relief`)."""
    if p["build"] != "PAINT":
        return False
    if p["region"] in ("spine_fore", "spine_aft"):
        return p.get("shape") == "round" and max(p["size"]) >= 8.0
    centre_x = 0.5 * abs(p["lo"][0] + p["hi"][0])
    return p["region"] == "drum_hub" and centre_x > 50.0 and max(p["size"]) >= 8.0


def pieces(spec: dict, shell_ids: set[int]) -> dict[str, list]:
    """Every MODEL piece outside the shells, by region file: its extent and whether it is round."""
    out: dict[str, list] = {}
    for p in spec["pieces"]:
        if p["build"] == "MODEL" and p["id"] not in shell_ids and painted(p):
            PAINTED.setdefault(REGION_FILES.get(p["region"]) or _structure_region(p), []).append(p["id"])
        if p["id"] in shell_ids or (not built_paint(p) and (p["build"] != "MODEL" or painted(p) or p["id"] in WEAPON_PIECES)):
            continue
        region = REGION_FILES.get(p["region"])
        if region is None:  # a big shell the measured shells leave to the fittings (the drum's rails, the spine's strips)
            region = _structure_region(p)
        out.setdefault(region, []).append([*_r(np.array(p["lo"])), *_r(np.array(p["hi"])), _drawn_as(p)])
    return out


TOUCH_M, REACH_TO_TOUCH_M = 0.05, 3.5  # a fitting this far off everything is stretched to meet the nearest within reach


HIDDEN_TAGS = {"arm_rim_fore_r": ("CAP_AFT",), "arm_rim_aft_r": ("CAP",), "arm_up_r": ("CAP", "CAP_AFT"), "bow_block": ("HOLE", "HOLE_END")}  # faces the generator leaves out


def touch(regions: dict[str, dict]) -> int:
    """Stretch fittings so nothing floats: every group of fittings that touch each other but no shell has its member nearest the
    hull (a shell, or a fitting that does reach one) stretched to meet it, within reach. Returns how many were stretched."""
    from tools.procgen.parts import ea_omega_loft as loft  # noqa: PLC0415
    from tools.procgen.parts.ea_omega import mirrored  # noqa: PLC0415

    copies = {sh.name: [""] + sh.mirror for sh in SHELLS}
    pts = []
    for data in regions.values():
        for t in data["shells"]:
            tri, tags = loft.shell_parts(t)
            drop = [getattr(loft, k) for k in HIDDEN_TAGS.get(t["name"], ())]
            tri = tri[~np.isin(tags, drop)]
            base = t["name"].rsplit("_", 1)[0] if t["name"] not in copies else t["name"]
            for m in copies.get(base, [""]):
                tt = mirrored(tri, m)
                area = 0.5 * np.linalg.norm(np.cross(tt[:, 1] - tt[:, 0], tt[:, 2] - tt[:, 0]), axis=1)
                count = np.minimum(np.maximum(1, np.ceil(area / 0.25)), 20000).astype(int)
                i = np.repeat(np.arange(len(tt)), count)
                rng = np.random.default_rng(0)
                r1, r2 = np.sqrt(rng.random(len(i))), rng.random(len(i))
                q = tt[i]
                pts.append((1 - r1)[:, None] * q[:, 0] + (r1 * (1 - r2))[:, None] * q[:, 1] + (r1 * r2)[:, None] * q[:, 2])
                pts.append(tt.reshape(-1, 3))
    pts = np.concatenate(pts)
    pieces = [p for data in regions.values() for p in data["pieces"]]
    n = len(pieces)

    def boxes() -> tuple[np.ndarray, np.ndarray]:
        """Each fitting's extent (a round one's flats lie on its box's faces)."""
        return np.array([p[0:3] for p in pieces], dtype=float), np.array([p[3:6] for p in pieces], dtype=float)

    cell = 8.0
    keys = np.floor(pts / cell).astype(np.int64)
    order = np.lexsort(keys.T[::-1])
    keys, pts = keys[order], pts[order]
    uniq, start = np.unique(keys, axis=0, return_index=True)
    stop = np.append(start[1:], len(keys))
    where = {tuple(k): (a, b) for k, a, b in zip(uniq.tolist(), start.tolist(), stop.tolist(), strict=True)}

    def on_shell(lo: np.ndarray, hi: np.ndarray, pad: float) -> np.ndarray:
        """The shells' sample points within ``pad`` of a box (by the points' 8 m cells)."""
        a, b = np.floor((lo - pad) / cell).astype(int), np.floor((hi + pad) / cell).astype(int)
        got = [pts[where[(x, y, z)][0]:where[(x, y, z)][1]] for x in range(a[0], b[0] + 1) for y in range(a[1], b[1] + 1)
               for z in range(a[2], b[2] + 1) if (x, y, z) in where]
        if not got:
            return np.zeros((0, 3))
        q = np.concatenate(got)
        return q[np.all((q >= lo - pad) & (q <= hi + pad), axis=1)]

    stretched = 0
    for _ in range(20):
        lo, hi = boxes()
        parent = list(range(n))

        def root(i: int) -> int:
            while parent[i] != i:
                parent[i] = parent[parent[i]]
                i = parent[i]
            return i

        anchored = np.array([len(on_shell(lo[k], hi[k], TOUCH_M)) > 0 for k in range(n)])
        for k in range(n):
            for j in np.flatnonzero(np.all((lo <= hi[k] + TOUCH_M) & (hi >= lo[k] - TOUCH_M), axis=1)):
                if j > k:
                    parent[root(int(j))] = root(k)
        roots = np.array([root(k) for k in range(n)])
        held = {int(r) for r in roots[anchored]}
        loose = [k for k in range(n) if int(roots[k]) not in held]
        if not loose:
            break
        fixed = set()
        for k in loose:
            if int(roots[k]) in fixed:
                continue
            cand = [on_shell(lo[k], hi[k], REACH_TO_TOUCH_M)]
            for j in np.flatnonzero(np.all((lo <= hi[k] + REACH_TO_TOUCH_M) & (hi >= lo[k] - REACH_TO_TOUCH_M), axis=1)):
                if int(roots[j]) in held:  # the held box's point nearest this one
                    cand.append(np.clip(0.5 * (lo[k] + hi[k]), lo[j], hi[j])[None])
            c = np.concatenate(cand)
            if not len(c):
                continue
            gap = np.linalg.norm(np.maximum(0.0, np.maximum(lo[k] - c, c - hi[k])), axis=1)
            q = c[int(np.argmin(gap))]
            pieces[k][0:3] = _r(np.minimum(np.asarray(pieces[k][0:3]), q))
            pieces[k][3:6] = _r(np.maximum(np.asarray(pieces[k][3:6]), q))
            fixed.add(int(roots[k]))
            stretched += 1
        if not fixed:
            break
    print(f"  groups of fittings still loose: {len({int(roots[k]) for k in loose}) if loose else 0}")
    for k in loose[:12]:
        print("   loose:", pieces[k])
    return stretched


def component_boxes(tris: np.ndarray) -> list[list]:
    """Each connected part of a triangle soup as a box fitting (its extent)."""
    v, inv = np.unique(tris.reshape(-1, 3).round(3), axis=0, return_inverse=True)
    inv = inv.reshape(-1, 3)
    parent = np.arange(len(v))

    def root(i: int) -> int:
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    for a, b, c in inv:
        for x, y in ((a, b), (b, c)):
            ra, rb = root(x), root(y)
            if ra != rb:
                parent[ra] = rb
    roots = np.array([root(i) for i in range(len(v))])
    return [[*_r(v[roots == r].min(0)), *_r(v[roots == r].max(0)), 0] for r in np.unique(roots)]


def _structure_region(p: dict) -> str:
    z = 0.5 * (p["lo"][2] + p["hi"][2])
    for name, (z0, z1) in (("bow_face", (0, 260)), ("drum_hub", (540, 900)), ("spine_aft", (896, 1240)), ("reactor_housing", (1240, 1425))):
        if z0 <= z < z1:
            return name
    return "engines"


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--only", default="", help="comma list of region files to rewrite")
    ap.add_argument("--tol", default="", help="JSON map of shell name to tolerance, to try coarser tables")
    ap.add_argument("--no-groups", action="store_true", help="skip the collision groups (fast look at the shapes)")
    args = ap.parse_args(argv)
    spec = json.loads((SPEC / "omega_spec.json").read_text())
    model = np.load(MODEL)
    comp = np.load(SPEC / "agamemnon_pieces.npz")["comp"]
    shell_ids = {sh.piece for sh in SHELLS}
    mirrored = {"bow_face": [1820], "drum_arms": [83], "engines": [869, 870, 5905], "drum_hub": [6684, 2686, 2687, 305, 306, 9450, 7904, 85, 86],
                "reactor_housing": [1], "engines_cowl": [3994]}
    shell_ids |= {i for v in mirrored.values() for i in v}
    only = {r for r in args.only.split(",") if r}
    regions: dict[str, dict] = {}
    tols = json.loads(args.tol) if args.tol else {}
    extra_boxes: dict[str, list] = {}
    for sh in SHELLS:
        if only and sh.region not in only:
            continue
        sh.tol = tols.get(sh.name, sh.tol)
        tris = model[comp == sh.piece]
        if sh.slabs:
            c = tris.mean(1)
            beside = (np.abs(c[:, 0]) > sh.slabs[0]) & (np.abs(c[:, 1]) < sh.slabs[1])
            if sh.z is not None:  # only the slabs beside the part of the shell kept
                beside &= (c[:, 2] > sh.z[0]) & (c[:, 2] < sh.z[1])
            extra_boxes.setdefault(sh.region, []).extend(component_boxes(tris[beside]))
            tris = tris[~beside]
        if sh.split_x:
            from tools.procgen.parts import ea_omega_loft as loft  # noqa: PLC0415

            lx = loft.to_local({"axis": sh.axis, "frame": list(sh.frame)}, tris).mean(1)[:, 0]
            tables = [measure_shell(dataclasses.replace(sh, name=f"{sh.name}_{k + 1}"), tris[m]) for k, m in enumerate((lx < 0, lx >= 0))]
        else:
            tables = measure_panels(sh, tris) if sh.cuts[1] and sh.kind == "hb" else [measure_shell(sh, tris)]
        for table in tables:
            if not args.no_groups and sh.covered and sh.kind != "hulls":
                table["groups"] = groups(table, sh.reach, sh.corner_gap)
            else:
                table["groups"] = []
            regions.setdefault(sh.region, {"shells": [], "pieces": []})["shells"].append(table)
            print(f"{table['name']}: {len(table.get('stations', []))} stations, {len(table.get('angles', table.get('levels', [])))} lines, "
                  f"{len(table['groups'])} hulls")
    region_of = {p["id"]: REGION_FILES.get(p["region"]) or _structure_region(p) for p in spec["pieces"]}
    from tools.procgen.parts import ea_omega_loft as loft  # noqa: PLC0415

    shaped = shaped_pieces(spec, model, comp)
    by_id = {p["id"]: p for p in spec["pieces"]}
    offers = []  # (gain per extra triangle, id, table, extra triangles)
    missed = []
    from tools.refview import omega_score  # noqa: PLC0415

    paint_ids = [p["id"] for p in spec["pieces"] if p["build"] == "PAINT"]
    kept = ~np.isin(comp, paint_ids)
    index, kcomp = omega_score.TriIndex(model[kept]), comp[kept]
    for pid in shaped:
        must = named_case(by_id[pid])
        if (only and region_of[pid] not in only) or (painted(by_id[pid]) and not must):
            continue
        tris = model[comp == pid]
        lo, hi = np.asarray(by_id[pid]["lo"], float), np.asarray(by_id[pid]["hi"], float)
        ids = index.near_ids(lo, hi)
        PLACE.update(lo=lo, hi=hi, others=index.tris[ids][kcomp[ids] != pid])
        small = pid in POD_PIECES or (in_mouth(by_id[pid]) and pid not in SHAPED_PIECES)  # the pods' and the mouths' many parts
        hub = on_hub_flank(by_id[pid]) and pid not in SHAPED_PIECES
        scale = POD_CAP_SCALE if small else HUB_CAP_SCALE if hub else NAMED_CAP_SCALE if must else 1.0
        table = measure_piece(pid, tris, region_of[pid], cap_scale=scale, round_=by_id[pid].get("shape") == "round", tol=HUB_TOL_M if hub else 0.0)
        if table is None:
            if must:
                missed.append(pid)
            continue  # no shape within its triangle cap: the box stays
        score = _shape_score(tris, loft.shell_triangles(table))
        if (not must or hub) and (score < SHAPE_KEEP or score - _box_score(tris) <= 0.05):
            continue  # no shape true enough to pass where it stands: the box stays (judged by eye)
        gain = score - _box_score(tris)
        PLACE.clear()
        extra = len(loft.shell_triangles(table)) - (32 if by_id[pid].get("shape") == "round" else 12)
        offers.append((np.inf if must else gain / max(extra, 1), pid, table, extra))
    PLACE.clear()
    if missed:
        print(f"  named cases with no shape: {missed}")
    misread = set(json.loads(MISREAD.read_text())) if MISREAD.is_file() else set()
    offers = [o for o in offers if o[1] not in misread]  # shapes that read untrue where they stand (the last score): boxes again
    offers.sort(key=lambda o: -o[0])
    spent, kept = 0, 0
    for _, pid, table, extra in offers:
        if not named_case(by_id[pid]) and spent + extra > SHAPED_TRI_BUDGET:
            continue
        spent += extra
        if pid in COVERED_PIECES:
            table["covered"] = True
            table["groups"] = [] if table["kind"] in ("hulls", "tube") else groups(table, TANK_REACH_M, 0.95)  # panels and tubes make their own
        shell_ids.add(pid)
        kept += 1
        regions.setdefault(region_of[pid], {"shells": [], "pieces": []})["shells"].append(table)
    print(f"shaped fittings: {kept} of {len(shaped)} candidates, {spent} triangles over their boxes")
    trims, trim_spent = trimmed(spec, model, comp, by_id, region_of, shell_ids, index, kcomp, only)
    for region, table in trims:
        regions.setdefault(region, {"shells": [], "pieces": []})["shells"].append(table)
    print(f"trimmed boxes: {len(trims)}, {trim_spent} triangles over their boxes")
    for region, table in relief(spec, model, comp, region_of, shell_ids):
        regions.setdefault(region, {"shells": [], "pieces": []})["shells"].append(table)
    for region, ps in pieces(spec, shell_ids).items():
        if only and region not in only:
            continue
        regions.setdefault(region, {"shells": [], "pieces": []})["pieces"] = extra_boxes.get(region, []) + ps
    for region, ids in PAINTED.items():
        if not only or region in only:
            regions.setdefault(region, {"shells": [], "pieces": []})["painted"] = ids
    print(f"{twins(regions)} pieces built as their twins' copies")
    if not only:
        print(f"{touch(regions)} fittings stretched to touch the hull")
        moved, left = seat(regions)
        print(f"{moved} loose groups seated on the hull; groups still loose: {len(left)}")
    OUT.mkdir(parents=True, exist_ok=True)
    for region, data in regions.items():
        text = json.dumps({"_licence": LICENCE, **data}, separators=(",", ":"))
        (OUT / f"{region}.json").write_text(text.replace("],[", "],\n[") + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
