"""Parts of the Earth Alliance Panama-class transport, 121.6 m long and 20 m tall (M10-T51, rebuilt in T97; docs/design-references.md,
"EA Panama-class transport"; docs/assets-civilian.md, "Panama: the rebuild").

Every part is a shell measured off the reference's own (``tools/refview/ea_panama_measure.py`` writes ``ea_panama_data.json``): the
hold, a hollow sleeve with a wall set into each end; the fore body running forward out of it with the starboard tube's nose; the bow
spine on the port side with its rods, beams and nose fins; the box on the fore body's roof; the lower port tube; the port band,
panels and plate; the slabs and hatches on the roof and the keel aft; the core, the two engines with their rails, the domes, the
drums and the disc tank at the stern; the aerials. The hull is lopsided: a wedge in section, tall to port with a tube along its
upper and its lower edge, thinning to a rounded edge to starboard. Nothing is mirrored.

Each shell is a stack of slabs (``parts/slabs.py``), as the crew shuttle's are; the mesh is built from the thinned table (T94,
``slabs.lean``), while the burial volumes, the hit volumes and the masses keep the whole of it. The hold and the long shells by it
are cut where the hold's two chunks meet.

Frame (metres, the built size): x to starboard, y up, z aft from the bow spine's tip (z = 0), x and y centred on the reference
model's box.
"""

from __future__ import annotations

import json
from collections.abc import Sequence
from functools import cache
from pathlib import Path

import numpy as np

from ..core.civilian import LONE, Piece
from ..core.geometry import Mesh
from ..core.open_skin import in_sight
from ..styles import Style
from . import Anchor, Collision, flat_fill, panama_bridge, slabs
from .ea_shuttle import CHART_LONG_M, CHART_SIDE_M2, CHART_THIN_M, HIDDEN, box_of, drawn, fitting_boxes, piece, recess, reach, soup
from .panama_bridge import EYE
from .solids import Solid, union

LENGTH_M = 121.6
DATA = Path(__file__).with_name("ea_panama_data.json")
HULL_MASS_KG = 828_400.8  # T71's mass at 121.6 m, shared out by each shell's measured skin
LEAN_TOL_M = 0.01  # the thinned mesh strays this far from the table at most: the recipe's centimetre
BURIED_M = 0.02
HIDDEN_PUSH_M = 0.04  # a face this far out along its normal still inside another shell lies on it, turned into it
UNSEEN_TEXELS = 0.1  # how much of its true size a face shut inside the hull takes in the atlas
HOLD_CUT_Z = 66.2  # where the hold breaks into its fore and aft chunks
BOW_END_Z = 37.5  # fittings forward of this ride with the bow
STERN_Z = 104.5  # the stern's fittings stand aft of this (the hold's end is at 104.1)
SPINE_X = -6.5  # the bow's fittings to port of this ride with the spine
EDGE_X = 11.7  # the hold's rounded starboard edge lies to starboard of this: the accent band
TUBE_X = -9.4  # the edge tubes along the port side lie to port of this
TUBE_Y = 4.6  # and this far above or below the thrust line
ROOF_UP = 0.45  # a face looking up (down) at least this much is the roof (the keel)

# Hit volumes: the runs along the hull (z) and the strips across it (x) the hold and the fore body are boxed in.
HOLD_RUNS_Z = {"hold_fore": (29.2, 47.7, HOLD_CUT_Z), "hold_aft": (HOLD_CUT_Z, 85.0, 104.2)}
HOLD_STRIPS_X = (-14.0, -11.6, -9.3, -4.5, 0.5, 5.5, 10.0, 13.1)
FORE_STRIPS_X = (-13.5, -8.0, -2.5, 2.7, 8.0)
SPINE_RUNS_Z = (0.0, 5.4, 16.0, 28.7)
NO_BOX = ("strip", "front_wall", "stern_wall")  # shut inside the sleeve, or a thin wall across it: the hold's boxes cover them
NOSE_SOCKET_Z, NOSE_SEAT_M = 14.32, 0.2  # the fore body's front, where the tube's nose enters its socket; how much it grows there
POST_M = 0.25  # a shell this thin both ways across it is a lamp post (T51's aerials): no hit volume, a red lamp at its tip


# --- the measured shells ---------------------------------------------------------------------------------------------------------
@cache
def measured() -> dict:
    """The measured shells (``tools/refview/ea_panama_measure.py``)."""
    return json.loads(DATA.read_text(encoding="utf-8"))


@cache
def shells() -> tuple[tuple[dict, slabs.Shell], ...]:
    """Every measured shell with its table entry (side ``a``: each built where it sits)."""
    return tuple((entry, slabs.Shell.of(entry)) for entry in map(_seated, measured()["shells"]))


def _seated(entry: dict) -> dict:
    """The tube's nose seated in its socket: the reference leaves a 0.17 m gap round it inside the fore body, a loose part in the
    game. Its part inside the socket is grown to the socket's wall; the part standing out ahead keeps its measured shape."""
    if entry["name"] != "tube_nose":
        return entry
    *rest, (t0, t1, outlines) = entry["slabs"]
    grown = []
    for outline in outlines:
        ring = np.asarray(outline, dtype=float)
        centre = ring[:, :2].mean(axis=0)
        way = ring[:, :2] - centre
        way /= np.linalg.norm(way, axis=1, keepdims=True)
        grown.append(np.concatenate([ring[:, :2] + NOSE_SEAT_M * way] * 2, axis=1).tolist())
    return {**entry, "slabs": [*rest, [t0, NOSE_SOCKET_Z, outlines], [NOSE_SOCKET_Z, t1, grown]]}


def entry_named(name: str) -> tuple[dict, slabs.Shell]:
    return next((entry, shell) for entry, shell in shells() if entry["name"] == name)


def _box(entry: dict) -> tuple[np.ndarray, np.ndarray]:
    return np.array(entry["box"][:3]), np.array(entry["box"][3:])


def _centre(entry: dict) -> np.ndarray:
    lo, hi = _box(entry)
    return 0.5 * (lo + hi)


SPLIT = ("hold", "port_band", "strip")  # shells cut where the hold's chunks meet
BY_NAME = {
    "spine": "bow_spine", "fore_body": "fore_body", "tube_nose": "fore_body", "tube_collar": "fore_body", "fore_box": "fore_box",
    "lower_tube": "lower_tube", "front_wall": "hold_fore", "stern_wall": "hold_aft", "port_plate": "port_plate",
    "roof_slab": "deck_aft", "keel_slab": "deck_aft", "roof_hatch": "deck_aft", "keel_hatch": "deck_aft", "core": "core",
    "tank_up": "dome_up", "tank_down": "dome_down", "disc_tank": "disc_tank", "disc_arm": "disc_tank", "drum_up": "drums",
    "drum_down": "drums", "drum_post": "drums",
}  # fmt: skip
CHUNK = {"bow_spine": "bow", "fore_body": "bow", "fore_box": "bow", "lower_tube": "hold_fore", "hold_fore": "hold_fore", "kit_fore": "hold_fore",
         "hold_aft": "hold_aft", "kit_aft": "hold_aft", "port_plate": "hold_aft", "deck_aft": "hold_aft", "core": "stern", "engine_l": "stern",
         "engine_r": "stern", "dome_up": "stern", "dome_down": "stern", "disc_tank": "stern", "drums": "stern", "aerials_fore": "hold_fore",
         "aerials_aft": "hold_aft"}  # fmt: skip


def placing(entry: dict) -> str:
    """The piece a whole shell goes to (a shell cut at the hold's chunks goes to both, ``cut_pieces``)."""
    name, c = entry["name"], _centre(entry)
    if name in BY_NAME:
        return BY_NAME[name]
    if tuple(entry["box"]) in _post_boxes():
        return "aerials_fore" if c[2] < HOLD_CUT_Z else "aerials_aft"
    if name.startswith("tank_strut"):
        return "dome_up" if c[1] > 0.0 else "dome_down"
    if name in ("rail", "rail_end"):
        return "engine_l" if c[0] < 0.0 else "engine_r"
    if name.startswith("engine_"):
        return name
    if c[2] < BOW_END_Z:
        if c[1] > 4.0 and c[0] < -8.0:
            return "fore_box"  # the box's lamp and the crossed vanes beside it
        return "bow_spine" if c[0] < SPINE_X else "fore_body"
    if c[2] > STERN_Z:
        return "core"
    return "kit_fore" if c[2] < HOLD_CUT_Z else "kit_aft"


# --- the axes the hardpoints hang on -------------------------------------------------------------------------------------------
def engine_axis(name: str) -> tuple[float, float]:
    """An engine's axis (x, y): the middle of its bell's box."""
    c = _centre(entry_named(name)[0])
    return float(c[0]), float(c[1])


AXIS_Y = engine_axis("engine_l")[1]  # the thrust line
ENGINE_X = (engine_axis("engine_l")[0], engine_axis("engine_r")[0])


def nozzle(name: str = "engine_l") -> tuple[np.ndarray, np.ndarray]:
    """An engine bell's hollow (its box): where the exhaust leaves."""
    found = recess(entry_named(name)[1])
    assert found is not None, "the bell is hollow"
    return found


def throat_r() -> float:
    """The bell's floor radius: the plume's."""
    shell = entry_named("engine_l")[1]
    floor = next(s for s in shell.slabs if len(s.outlines) > 1)
    inner = min(floor.outlines, key=lambda o: float(np.ptp(o[:, 0])))
    return 0.5 * float(np.ptp(inner[:, 0]))


ENGINE_EXIT_R = throat_r()
THROAT_Z = float(nozzle()[0][2])
HOLD_Z = (float(_box(entry_named("hold")[0])[0][2]), float(_box(entry_named("hold")[0])[1][2]))
FRONT_WALL_Z = float(_box(entry_named("front_wall")[0])[1][2])
STERN_WALL_Z = float(_box(entry_named("stern_wall")[0])[0][2])
PORT_X = float(_box(entry_named("hold")[0])[0][0])  # the hold's port face
STARBOARD_X = float(_box(entry_named("hold")[0])[1][0])  # its rounded starboard edge
TUBE_TOP = (-11.76, float(_box(entry_named("hold")[0])[1][1]))  # the upper edge tube's crown (x, y)


# --- meshes --------------------------------------------------------------------------------------------------------------------
def skin(entry: dict, shell: slabs.Shell, full: bool = False) -> np.ndarray:
    """A shell's triangles: thinned (T94) unless ``full``."""
    if full:
        return slabs.triangles(shell)
    tris = slabs.flat_sides(slabs.triangles(slabs.lean(shell, LEAN_TOL_M)))
    tris = flat_fill.redraw(tris, slabs.facet_charts(tris)[0])
    return _parted(tris) if entry["name"] == "hold" else tris


def _parted(tris: np.ndarray) -> np.ndarray:
    """The hold's skin with the sleeve's inner walls cut at its two end walls: inboard of them they are shut in and left out,
    outboard they are the inside of the sleeve's open ends, which the eye looks into."""
    mid = tris.mean(axis=1)
    inner = slabs.contains(_sleeve(), mid, 0.05) & (np.abs(_normals(tris)[:, 2]) < 0.5)
    parts = [slabs.cut(tris[inner], 2, lo, hi) for lo, hi in ((-np.inf, FRONT_WALL_Z), (FRONT_WALL_Z, STERN_WALL_Z), (STERN_WALL_Z, np.inf))]
    return np.concatenate([tris[~inner]] + [part[~new] for part, new in parts])


@cache
def _sleeve() -> slabs.Shell:
    """The hold's sleeve filled: each slab's largest outline only."""
    return slabs.Shell(2, tuple(slabs.Slab(s.t0, s.t1, (max(s.outlines, key=_ring_area),)) for s in entry_named("hold")[1].slabs))


def cut_pieces(tris: np.ndarray) -> dict[str, tuple[np.ndarray, np.ndarray]]:
    """A long shell cut where the hold's chunks meet: each side's triangles and which are the new faces across the cut."""
    return {"fore": slabs.cut(tris, 2, -np.inf, HOLD_CUT_Z), "aft": slabs.cut(tris, 2, HOLD_CUT_Z, np.inf)}


def _normals(tris: np.ndarray) -> np.ndarray:
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    return n / np.maximum(np.linalg.norm(n, axis=1), 1e-12)[:, None]


def _boxed(tris: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Charts for a curved shell's small faces: one per direction they face, each seen square on from that direction."""
    n = _normals(tris)
    axis = np.argmax(np.abs(n), axis=1)
    group = 2 * axis + (n[np.arange(len(n)), axis] > 0.0)
    plane = np.array([[2, 1], [0, 2], [0, 1]])[axis]
    uv = np.take_along_axis(tris, np.broadcast_to(plane[:, None, :], (len(tris), 3, 2)), axis=2)
    return np.unique(group, return_inverse=True)[1].reshape(-1), uv


def charted(tris: np.ndarray, unseen: np.ndarray | None = None) -> tuple[np.ndarray, np.ndarray]:
    """Atlas charts for one shell: a chart per large flat side, the small faces of a curved skin by the way they face; faces shut
    inside the hull a sliver of the atlas."""
    if unseen is not None and unseen.any():
        chart, uv = charted(tris[~unseen]) if (~unseen).any() else (np.zeros(0, dtype=int), np.zeros((0, 3, 2)))
        inner, inner_uv = slabs.facet_charts(tris[unseen], pack=True)
        charts, uvs = np.zeros(len(tris), dtype=int), np.zeros((len(tris), 3, 2))
        charts[~unseen], uvs[~unseen] = chart, uv
        charts[unseen], uvs[unseen] = inner + (chart.max() + 1 if len(chart) else 0), UNSEEN_TEXELS * inner_uv
        return charts, uvs
    size = np.ptp(tris.reshape(-1, 3), axis=0)
    if float(size.max()) < CHART_LONG_M or float(size.min()) < CHART_THIN_M:
        return slabs.flat_chart(tris)
    chart, uv = slabs.facet_charts(tris, pack=True)
    area = 0.5 * np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1)
    small = np.bincount(chart, weights=area)[chart] < CHART_SIDE_M2
    if small.any():
        boxed, uv[small] = _boxed(tris[small])
        chart[small] = chart.max() + 1 + boxed
    return np.unique(chart, return_inverse=True)[1].reshape(-1), uv


def hull_roles(tris: np.ndarray) -> list[str]:
    """The hold's and the fore body's faces: the pale roof, the darker keel and sides, the dark edge tubes along the port side,
    the starboard tube of the fore body dark too, the inside of the sleeve's open ends."""
    n, mid = _normals(tris), tris.mean(axis=1)
    out = []
    for (nx, ny, nz), (x, y, z) in zip(n, mid, strict=True):
        if x < TUBE_X and abs(y - AXIS_Y) > TUBE_Y:
            out.append("hull_dark")  # an edge tube
        elif x > 2.6 and z < HOLD_Z[0]:
            out.append("hull_dark")  # the fore body's starboard tube
        elif ny > ROOF_UP:
            out.append("hull")
        else:
            out.append("hull_panel")
    return out


def roles(entry: dict, shell: slabs.Shell, tris: np.ndarray) -> list[str]:
    """Each triangle's surface role (Q130): the pale roof over a darker grey-brown keel and sides, dark charcoal edge tubes, tanks
    and machinery, orange-tan domes, the engines' dark bells with their glowing floors, the plates' lighter patches."""
    name = entry["name"]
    if name in ("hold", "fore_body"):
        return hull_roles(tris)
    if name.startswith("engine_"):
        lo, hi = nozzle(name)
        lo, hi = lo - 0.03, hi + 0.03
        mid = tris.mean(axis=1)
        inside = np.all((mid >= lo) & (mid <= hi), axis=1)
        floor = (np.abs(_normals(tris)[:, 2]) > 0.9) & (np.abs(mid[:, 2] - THROAT_Z) < 0.05)
        return ["nozzle_throat" if f else "nozzle" if i else "hull_dark" for i, f in zip(inside, floor, strict=True)]
    if name in ("tank_up", "tank_down"):
        return ["hazard"] * len(tris)
    if name in ("port_panel", "port_plate", "roof_hatch", "keel_hatch"):
        return ["hull_patch"] * len(tris)
    if name in ("roof_slab", "keel_slab"):
        return ["band_light"] * len(tris)
    if name in ("spine", "fore_box", "core"):
        return ["hull_panel"] * len(tris)
    return ["hull_dark"] * len(tris)


# --- what buries what ----------------------------------------------------------------------------------------------------------
def solid_of(entry: dict, shell: slabs.Shell) -> Solid:
    """A shell's burial volume, from its whole table. The hold's is its sleeve filled between its two walls: what stands in there
    is shut in."""
    lo, hi = shell.bounds()
    if entry["name"] != "hold":
        return Solid(lambda p, margin: slabs.contains(shell, p, margin), (lo, hi))
    outer = slabs.Shell(shell.axis, tuple(slabs.Slab(s.t0, s.t1, (max(s.outlines, key=_ring_area),)) for s in shell.slabs), shell.frame)

    def inside(p: np.ndarray, margin: float) -> np.ndarray:
        p = np.asarray(p, dtype=float).reshape(-1, 3)
        sealed = (p[:, 2] > FRONT_WALL_Z) & (p[:, 2] < STERN_WALL_Z)
        return slabs.contains(shell, p, margin) | (sealed & slabs.contains(outer, p, margin))

    return Solid(inside, (lo, hi))


def _ring_area(o: np.ndarray) -> float:
    p = o[:, :2]
    return abs(float((p[:, 0] * np.roll(p[:, 1], -1) - p[:, 1] * np.roll(p[:, 0], -1)).sum()))


def buries(entry: dict) -> bool:
    """Whether a shell is big enough to hide what stands in it."""
    size = _box(entry)[1] - _box(entry)[0]
    return float(size.max()) >= 3.0 and float(np.sort(size)[1]) >= 1.0


@cache
def _hiding() -> tuple[tuple[dict, Solid], ...]:
    return tuple((entry, solid_of(entry, shell)) for entry, shell in shells() if buries(entry))


def shut_in(entry: dict, tris: np.ndarray, margin: float = BURIED_M, push: float = 0.0) -> np.ndarray:
    """Which of a shell's triangles lie wholly inside another shell, ``margin`` deep: never seen. With ``push``, whether they would,
    moved that far out along their own normal: a face lying on another shell."""
    if not len(tris):
        return np.zeros(0, dtype=bool)
    points = np.concatenate([tris, tris.mean(axis=1, keepdims=True), 0.5 * (tris + np.roll(tris, -1, axis=1))], axis=1)
    if push:
        points = points + push * _normals(tris)[:, None, :]
    flat = points.reshape(-1, 3)
    inside = np.zeros(len(flat), dtype=bool)
    for other, solid in _hiding():
        if other is not entry:
            inside |= solid.contains(flat, margin)
    return inside.reshape(len(tris), -1).all(axis=1)


def hidden(entry: dict, tris: np.ndarray) -> np.ndarray:
    """Faces the drawn mesh leaves out (Q125): buried deeper in another shell than the thinning may move its skin, or lying on
    another shell turned into it; the hold's own inner walls between its two end walls, shut in the sleeve."""
    gone = shut_in(entry, tris, LEAN_TOL_M) | shut_in(entry, tris, 0.0, HIDDEN_PUSH_M)
    if entry["name"] == "hold":
        mid = tris.mean(axis=1)
        sealed = (mid[:, 2] > FRONT_WALL_Z + 0.05) & (mid[:, 2] < STERN_WALL_Z - 0.05)
        gone |= sealed & slabs.contains(_sleeve(), mid, 0.05)
    return gone


@cache
def whole() -> np.ndarray:
    """Every shell's whole table as triangles: what the hardpoints are placed against."""
    return np.concatenate([skin(entry, shell, full=True) for entry, shell in shells()])


def on_skin(at: Sequence[float], way: Sequence[float]) -> np.ndarray:
    """The point on the skin farthest from ``at`` along ``way``: where a port or a lamp sits."""
    d = np.asarray(way, dtype=float)
    return np.asarray(at, dtype=float) + reach(whole(), at, d) * d


def _thickness(entry: dict, tris: np.ndarray) -> float:
    """A shell's second-smallest extent in its own frame: under ``POST_M`` for a rod."""
    frame = np.array(entry.get("frame", np.eye(3)))
    return float(np.sort(np.ptp(tris.reshape(-1, 3) @ frame.T, axis=0))[1])


@cache
def _post_boxes() -> frozenset[tuple[float, ...]]:
    """The lamp posts' boxes, as the table has them."""
    return frozenset(tuple(e["box"]) for e, s in shells() if _thickness(e, skin(e, s, full=True)) < POST_M)


@cache
def post_tips() -> tuple[tuple[np.ndarray, np.ndarray], ...]:
    """The lamp posts at the hold's corners (the show's red corner lamps, Q130): each tip and the way it points, out from the thrust
    line, fore end first."""
    out = []
    for entry, shell in shells():
        tris = skin(entry, shell, full=True)
        if _thickness(entry, tris) >= POST_M:
            continue
        points = tris.reshape(-1, 3)
        reach_out = np.linalg.norm(points[:, :2] - np.array([0.0, AXIS_Y]), axis=1)
        tip = points[reach_out > reach_out.max() - 0.2].mean(axis=0)
        root = points[reach_out < reach_out.min() + 0.2].mean(axis=0)
        out.append((tip, (tip - root) / np.linalg.norm(tip - root)))
    return tuple(sorted(out, key=lambda t: (round(float(t[0][2]), 1), float(t[0][0]), float(t[0][1]))))


# --- hit volumes -----------------------------------------------------------------------------------------------------------------
def strip_boxes(tris: np.ndarray, runs: Sequence[float], strips: Sequence[float], name: str) -> list[Collision]:
    """A long shell boxed in runs along it and strips across it, each box round that part of the skin: a wedge section is stepped
    down to starboard without a box standing far proud of the sloping roof."""
    out = []
    for k, (z0, z1) in enumerate(zip(runs[:-1], runs[1:], strict=True)):
        run = slabs.cut(tris, 2, z0, z1)[0]
        for j, (x0, x1) in enumerate(zip(strips[:-1], strips[1:], strict=True)):
            part = slabs.cut(run, 0, x0, x1)[0] if len(run) else run
            if len(part):
                out.append(box_of(part.reshape(-1, 3), f"{name}{k}{j}"))
    return out


def piece_boxes(name: str, members: Sequence[tuple[dict, slabs.Shell, np.ndarray]]) -> list[Collision]:
    """A piece's hit volumes from its shells' whole tables: the hold and the fore body in runs and strips, the spine in runs, an
    engine a capsule round its bell and a box round its mouth, the lamp posts none, every other shell a box round it (neighbours
    merged)."""
    out: list[Collision] = []
    rest = []
    if name.startswith("aerials"):
        return out  # thin enough to leave out: the hull still fits Babylon 5's bay level (Q122)
    for entry, shell, tris in members:
        kind = entry["name"]
        if kind == "hold":
            out += strip_boxes(tris, HOLD_RUNS_Z[name], HOLD_STRIPS_X, "hold")
        elif kind == "fore_body":
            out += strip_boxes(tris, (14.3, HOLD_Z[0]), FORE_STRIPS_X, "fore")
        elif kind == "spine":
            out += strip_boxes(tris, SPINE_RUNS_Z, (-13.0, -7.0), "spine")
        elif kind.startswith("engine_"):
            lo, hi = _box(entry)
            centre, radius = 0.5 * (lo + hi), float(0.5 * max(hi[0] - lo[0], hi[1] - lo[1]))
            out.append(Collision("capsule", tuple(centre), radius=radius, height=float(hi[2] - lo[2]), name="bell"))
            mouth = tris.reshape(-1, 3)
            mouth = mouth[mouth[:, 2] > hi[2] - radius]
            cap = mouth.copy()
            cap[:, 2] = hi[2] - radius
            out.append(box_of(np.concatenate([mouth, cap]), "rim"))  # the capsule's round end falls short of the bell's wide mouth
        elif kind == "port_band":
            out.append(box_of(tris.reshape(-1, 3), "band"))
        elif kind not in NO_BOX:
            rest.append((entry, shell))
    return out + fitting_boxes(rest, False)


# --- the pieces ----------------------------------------------------------------------------------------------------------------
def _area(tris: np.ndarray) -> float:
    return float(0.5 * np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1).sum())


@cache
def members() -> dict[str, list[tuple[dict, slabs.Shell, np.ndarray, np.ndarray]]]:
    """Each piece's shells: entry, shell, its whole table's triangles there and which of them are faces across a cut."""
    out: dict[str, list] = {}
    for entry, shell in shells():
        tris = skin(entry, shell, full=True)
        if entry["name"] in SPLIT:
            for side, (part, new) in cut_pieces(tris).items():
                if len(part):
                    target = f"hold_{side}" if entry["name"] == "hold" else f"kit_{side}"
                    out.setdefault(target, []).append((entry, shell, part, new))
            continue
        out.setdefault(placing(entry), []).append((entry, shell, tris, np.zeros(len(tris), dtype=bool)))
    return out


@cache
def masses() -> dict[str, float]:
    """Each piece's mass (kg), shared out by measured skin."""
    area = {name: sum(_area(tris[~new]) for _, _, tris, new in group) for name, group in members().items()}
    total = sum(area.values())
    return {name: round(HULL_MASS_KG * a / total, 1) for name, a in area.items()}


def anchors_of(name: str) -> dict[str, Anchor]:
    """The hardpoints a piece carries."""
    if name == "bow_spine":
        return {"eye": Anchor(EYE, (0.0, 0.0, -1.0))}
    if name in ("engine_l", "engine_r"):
        x = ENGINE_X[0] if name == "engine_l" else ENGINE_X[1]
        return {"main": Anchor((x, AXIS_Y, THROAT_Z), (0.0, 0.0, 1.0)), "centre": Anchor((x, AXIS_Y, THROAT_Z - 8.0))}
    return {}


def _thinned(name: str, entry: dict, shell: slabs.Shell, full: bool) -> tuple[np.ndarray, np.ndarray]:
    """What the piece ``name`` draws of a shell, all of it or one side of a cut one, and which are faces across the cut."""
    tris = skin(entry, shell, full)
    if entry["name"] in SPLIT:
        return cut_pieces(tris)["fore" if name.endswith("_fore") else "aft"]
    return tris, np.zeros(len(tris), dtype=bool)


@cache
def _built() -> dict[tuple[str, int], tuple[np.ndarray, np.ndarray]]:
    """What each piece draws of each of its shells (``_thinned``)."""
    return {(name, id(entry)): _thinned(name, entry, shell, False) for name, group in members().items() for entry, shell, _, _ in group}


@cache
def _left_out() -> dict[tuple[str, int], np.ndarray]:
    """For each piece's each shell, the faces the drawn mesh leaves out: those ``hidden`` names that no eye outside sees. A face
    ``hidden`` takes for buried by its corners and middles can still show between them, or at the hull's open ends."""
    of = {id(entry): entry for entry, _ in shells()}
    skins, cuts = zip(*_built().values(), strict=True)
    hides = [hidden(of[key], tris) if len(tris) else new for (_, key), (tris, new) in _built().items()]
    new = np.concatenate(cuts)
    gone = np.concatenate(hides)
    gone[~new] &= ~in_sight(np.concatenate(skins)[~new], gone[~new])
    return dict(zip(_built(), np.split(gone, np.cumsum([len(t) for t in skins])[:-1]), strict=True))


def assemble(style: Style, full: bool = False) -> list[Piece]:
    """Every piece of the Panama; ``full``: built from the whole table, the skin the thinned build is checked against."""
    out = []
    left_out = {} if full else _left_out()
    for name, group in members().items():
        batches = []
        for entry, shell, _, _ in group:
            tris, new = _thinned(name, entry, shell, True) if full else _built()[name, id(entry)]
            if not len(tris):
                continue
            kinds = roles(entry, shell, tris)
            gone = new.copy() if full else new | left_out[name, id(entry)]
            kinds = [HIDDEN + kind if g else kind for kind, g in zip(kinds, gone, strict=True)]
            unseen = gone | shut_in(entry, tris)
            batches.append((tris, kinds, unseen))
        hiding = [solid_of(entry, shell) for entry, shell, _, _ in group if buries(entry) and entry["name"] not in SPLIT]
        if any(entry["name"] == "hold" for entry, *_ in group):
            hiding.append(solid_of(*entry_named("hold")))
        solid = None if not hiding else hiding[0] if len(hiding) == 1 else union(*hiding)
        boxes = piece_boxes(name, [(entry, shell, tris) for entry, shell, tris, _ in group])
        mesh = soup(style, batches, charted)
        mesh = panama_bridge.named(mesh) if name == "bow_spine" else mesh
        out.append(piece(name, CHUNK[name], mesh, masses()[name], LONE, solid=solid, collision=boxes,
                         anchors=anchors_of(name), fine=1.0))  # fmt: skip
    return out


def as_drawn(mesh: Mesh) -> Mesh:
    """A piece's mesh as the game draws it: without its hidden faces."""
    return drawn(mesh)


__all__ = ["AXIS_Y", "ENGINE_EXIT_R", "ENGINE_X", "EYE", "FRONT_WALL_Z", "HOLD_CUT_Z", "HOLD_Z", "LENGTH_M", "PORT_X", "STARBOARD_X",
           "STERN_WALL_Z", "THROAT_Z", "TUBE_TOP", "assemble", "drawn", "measured", "on_skin", "post_tips", "shells"]
