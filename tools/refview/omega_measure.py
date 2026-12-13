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
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.refview.hull_measure import component_boxes, crossings_h, crossings_r, slice_segments  # noqa: E402,F401 - generic since M10-T99
from tools.refview.hull_measure import connected_parts as _components  # noqa: E402,F401
from tools.refview.omega_fittings import (  # noqa: E402,F401 - the moved names stay importable from here
    CONTROL,
    COVERED_PIECES,
    HUB_CAP_SCALE,
    HUB_TOL_M,
    KEPT_PIECES,
    LATTICE_CELLS,
    LATTICE_CELL_M,
    LOW_FILL_M,
    MOUTH_R,
    MOUTH_XY,
    MOUTH_Z,
    NAMED_CAP_SCALE,
    PANEL_MIN,
    PART_CORNERS,
    PART_MAX,
    PIECE_TOL,
    PIECE_TRI_MIN,
    PIECE_TRI_SHARE,
    PLACE,
    PLATES_KEEP,
    PLATE_M,
    POD_CAP_SCALE,
    POD_PIECES,
    ROUND_CORNERS,
    ROUND_TOL,
    SHAPED_ALL_REGIONS,
    SHAPED_PIECES,
    SHAPED_ROUND_REGIONS,
    SHAPED_TRI_BUDGET,
    SHAPE_GOOD,
    SHAPE_KEEP,
    SHAPE_SLACK,
    TANK_REACH_M,
    TANK_ROUND_TOL,
    TUBE_PATH,
    WEAPON_PIECES,
    box_control,
    in_mouth,
    measure_piece,
    measure_plates,
    named_case,
    on_hub_flank,
    shaped_pieces,
    _box_score,
    _part_hulls,
    _plain_loft,
    _shape_score,
)
from tools.refview.omega_shells import (  # noqa: E402,F401
    COLLISION_REACH,
    EPS,
    STEP_SNAP_M,
    Shell,
    _r,
    groups,
    hb_line,
    measure_hulls,
    measure_panels,
    measure_shell,
)
SPEC = ROOT / "references" / "screenshots" / "M10-T68 Omega review" / "spec"
MODEL = ROOT / "references" / "Agamemnon_B5_FBX" / "agamemnon_ship_frame.npy"
OUT = ROOT / "tools" / "procgen" / "parts" / "ea_omega_data"
# The tables name the reference's licence: the Agamemnon FBX is CC0, so they are GPL-3.0 like the code (Q118; docs/third-party.md,
# "Reference-derived data").
LICENCE = (
    "CC0 1.0 (Chris Kuhn's Agamemnon FBX, Q118): measured from a public-domain reference model, so these tables are GPL-3.0 "
    "like the code; source and credit in docs/third-party.md, 'Reference-derived data'"
)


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



# Unnamed shaped pieces the harness's fill check found reading untrue in place (their neighbours' boxes, the shells round them):
# left as boxes. Written by hand from a score run (``omega_score --out``'s fill rows); the named cases are never left out.
MISREAD = Path(__file__).with_name("omega_misread.json")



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
