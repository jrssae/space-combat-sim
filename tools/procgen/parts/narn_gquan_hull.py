"""The Narn G'Quan's hull as capital modules: its source model's own faces (``parts/narn_gquan_source.py``) sorted into damage sections and
painted by part, with what the model lacks: the red caps on the bow's two tubes, and the fittings of the two fighter halls. The paint's
pattern and the lights are ``parts/narn_gquan_marks.py``'s, the guns ``parts/narn_gquan_guns.py``'s.

Authored frame: x to starboard, y up, z aft from the tips of the bow; meters. The ship is mirrored side to side.
"""

from __future__ import annotations

import dataclasses
import functools
import itertools
import json
from collections.abc import Callable, Sequence
from pathlib import Path

import numpy as np

from ..core import collision as col
from ..core import stl_clean
from ..core.geometry import Mesh
from ..core.uv_atlas import charts_of
from ..styles import Style
from . import Part
from . import capital as cp
from . import narn_gquan_source as source
from .centauri_primus_hull import _flat, _hull, mesh_of, piece

LENGTH_M = 1200.0
CELLS_FILE = Path(__file__).with_name("narn_gquan_data") / "collision.json"  # written by tools/refview/narn_gquan_collision.py
AHEAD, UP = (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)

# The two halls, one over the other: each hall's middle height, and for both the half width at that height and at the floor and the
# roof (the sides lean), half the height, and where the mouth and the back wall stand.
HALLS = {"low": -11.18, "top": 7.40}
HALL_HALF_W, HALL_FLOOR_HALF_W, HALL_HALF_H = 22.37, 19.07, 7.745
HALL_MOUTH_Z, HALL_WALL_Z = 168.8, 305.2
CRAFT, CRAFT_PER_HALL = "narn_frazi", 12
# Each engine's axis, and along it the throat's floor and the mouth, with the throat's radius at both.
ENGINES = source.ENGINES
THROAT_Z, THROAT_R = (1044.5, 1061.4), (17.0, 21.5)
# The bow tubes' caps: the tube's axis at its mouth, where the cap starts and how far it stands out ahead, and the lens in its nose.
CAP_AT, CAP_Z, CAP_OUT_M, LENS_R, LENS_DEEP_M = (52.6, -1.82), 123.9, 14.0, 3.4, 3.0

PAINT = {
    "hull": "hull", "panel": "hull", "pod": "pod", "lamp_slat": "lamp_white", "strut": "hull", "wing": "hull", "tail": "red_tail", "wing_pod": "red", "barrel": "steel_bright", "tube": "tube",
    "clamp": "steel", "hall": "machine", "block": "machine", "dome": "steel_bright", "deck": "machine", "house": "house", "engine": "steel", "fin": "machine", "band": "red_trim",
    "stern_pipe": "steel", "pipe": "steel", "box": "machine", "post": "steel_bright", "rack": "machine", "rack_frame": "steel", "cell": "cell", "sill": "machine",
}  # fmt: skip


# --- the paint by part -------------------------------------------------------------------------------------------------------------
def roles_of(entry: dict, soup: np.ndarray) -> np.ndarray:
    """The paint role of each face of a shell: its part's, and the trenches' walls, the insides of the halls, tubes and nozzles apart."""
    name, n, c = entry["name"], _flat(soup), soup[..., :3].mean(axis=1)
    role = np.full(len(soup), PAINT[name], dtype=object)
    x, z = np.abs(c[:, 0]), c[:, 2]
    if name == "hull":
        inward = c[:, 0] * n[:, 0] < 0.0
        role[(np.abs(n[:, 1]) < 0.35) & ((inward & (x < 98.5)) | (np.abs(n[:, 2]) > 0.65))] = "trench"
        role[(np.abs(n[:, 1]) < 0.35) & (n[:, 2] < -0.65) & (x > 78.0) & (x < 98.5) & (z > 819.0) & (z < 837.0)] = "step"  # the stern trench's step
    elif name == "hall":
        middle = min(HALLS.values(), key=lambda y: abs(y - 0.5 * (entry["box"][1] + entry["box"][4])))
        role[((c[:, 1] - middle) * n[:, 1] + c[:, 0] * n[:, 0] < 0.0) & (np.abs(n[:, 2]) < 0.5)] = "bay_wall"
        role[(n[:, 2] < -0.9) & (np.abs(z - HALL_WALL_Z) < 1.0)] = "bay_wall"
    elif name == "lamp_slat" and entry["box"][1] < 0.0:
        role[:] = "machine"  # the lower pod is dark but for its four lamps
    elif name == "pod":
        role[(np.abs(n[:, 1]) < 0.5) & (x < 30.0) & (c[:, 0] * n[:, 0] < 0.0)] = "machine"
    elif name == "tube":
        off = np.sign(c[:, 0]) * (c[:, 0] - np.sign(c[:, 0]) * CAP_AT[0])
        role[(off * n[:, 0] * np.sign(c[:, 0]) + 0.3 * (c[:, 1] - CAP_AT[1]) * n[:, 1] < 0.0) & (z < 153.0) & (np.abs(n[:, 2]) < 0.5)] = "bore"
    elif name == "engine":
        ax, ay = ENGINES[entry["section"]]
        d = np.stack([c[:, 0] - ax, c[:, 1] - ay], axis=1)
        inside = (z > THROAT_Z[0] - 1.0) & (((d * n[:, :2]).sum(axis=1) < 0.0) & (np.abs(n[:, 2]) < 0.9) | ((n[:, 2] > 0.7) & (np.abs(z - THROAT_Z[0]) < 1.0)))
        role[inside] = "nozzle_throat"
    return role


# --- what the model lacks ----------------------------------------------------------------------------------------------------------
def _faced(tris: np.ndarray, away_from: np.ndarray | None = None, along: Sequence[float] | None = None) -> np.ndarray:
    """Flat faces as a soup with normals, turned away from a point or to look along a direction."""
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    way = tris.mean(axis=1) - away_from if along is None else np.broadcast_to(np.asarray(along, dtype=float), n.shape)
    back = (n * way).sum(axis=1) < 0.0
    tris = np.where(back[:, None, None], tris[:, ::-1], tris)
    n = np.where(back[:, None], -n, n)
    n /= np.maximum(np.sqrt((n * n).sum(axis=1, keepdims=True)), 1e-12)
    return np.concatenate([tris, np.repeat(n[:, None], 3, axis=1)], axis=2)


def _box(middle: Sequence[float], size: Sequence[float]) -> np.ndarray:
    lo, hi = np.asarray(middle, dtype=float) - 0.5 * np.asarray(size, dtype=float), np.asarray(middle, dtype=float) + 0.5 * np.asarray(size, dtype=float)
    p = np.array(list(itertools.product(*zip(lo, hi, strict=True))))
    quads = ((0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3))
    tris = np.array([p[[a, b, c]] for q in quads for a, b, c in ((q[0], q[1], q[2]), (q[0], q[2], q[3]))])
    return _faced(tris, 0.5 * (lo + hi))


CAP_SIDES = 48


def _outline() -> tuple[np.ndarray, np.ndarray]:
    """The starboard tube's mouth round its axis, a half circle over and under two straight sides, (n, 2), its corners evenly far apart;
    and each corner's share of the way round."""
    tris = np.concatenate([p[..., :3] for e, p in source.drawn() if e["name"] == "tube" and e["box"][0] > 0.0]).reshape(-1, 3)
    p = tris[np.abs(tris[:, 2] - 123.4) < 0.2][:, :2] - np.array(CAP_AT)
    r, half = float(np.abs(p[:, 0]).max()), float(np.abs(p[:, 1]).max())
    flat, bow = 2.0 * (half - r), np.pi * r
    share = np.arange(CAP_SIDES) / CAP_SIDES
    at = share * 2.0 * (flat + bow)  # from the middle of the outboard side, up and round
    out = []
    for s in at:
        k, s = divmod(s + 0.5 * flat, flat + bow)
        turn = max(s - flat, 0.0) / r
        q = np.array([r * np.cos(turn), min(s, flat) - 0.5 * flat + r * np.sin(turn)])
        out.append(q if k % 2 == 0 else -q)
    return np.array(out), share


@functools.lru_cache(maxsize=1)
def cap() -> list[tuple[str, np.ndarray]]:
    """The starboard tube's round red cap with the laser's lens in its nose, by paint role."""
    rim, share = _outline()
    turn = 2.0 * np.pi * share
    lens = LENS_R * np.stack([np.cos(turn), np.sin(turn)], axis=1)
    rings = []
    for a in np.linspace(0.0, 0.5 * np.pi, 11):
        w = np.cos(a)
        rings.append(np.column_stack([lens + (rim - lens) * w + np.array(CAP_AT), np.full(CAP_SIDES, CAP_Z - CAP_OUT_M * np.sin(a))]))
    p = np.array(rings)

    def skin(q: np.ndarray, inward: bool = False) -> np.ndarray:
        """The faces between rings, shaded smooth."""
        along = np.roll(q, -1, axis=1) - np.roll(q, 1, axis=1)
        down = np.gradient(q, axis=0)
        n = np.cross(along, down)
        out = q - np.array([*CAP_AT, 0.0])
        out[..., 2] = 0.0
        n = np.where(((n * out).sum(axis=-1, keepdims=True) < 0.0) != inward, -n, n)
        n[-1] = (0.0, 0.0, -1.0) if not inward else n[-1]
        n /= np.maximum(np.sqrt((n * n).sum(axis=-1, keepdims=True)), 1e-12)
        v = np.concatenate([q, n], axis=2)
        a, b = v[:-1], v[1:]
        c, d = np.roll(b, -1, axis=1), np.roll(a, -1, axis=1)
        faces = np.concatenate([np.stack([a, b, c], axis=2).reshape(-1, 3, 6), np.stack([a, c, d], axis=2).reshape(-1, 3, 6)])
        flip = (_flat(faces) * faces[..., 3:].mean(axis=1)).sum(axis=1) < 0.0
        faces[flip] = faces[flip][:, ::-1]
        return faces

    z = CAP_Z - CAP_OUT_M
    ring = lambda r, at: np.column_stack([r * np.cos(turn) + CAP_AT[0], r * np.sin(turn) + CAP_AT[1], np.full(CAP_SIDES, at)])  # noqa: E731
    bore = skin(np.array([ring(LENS_R, z), ring(LENS_R - 0.5, z + LENS_DEEP_M)]), inward=True)
    end = ring(LENS_R - 0.5, z + LENS_DEEP_M)
    glass = _faced(np.array([[end[0], end[k], end[k + 1]] for k in range(1, CAP_SIDES - 1)]), along=AHEAD)
    back = _faced(np.array([[p[0][0], p[0][k], p[0][k + 1]] for k in range(1, CAP_SIDES - 1)]), along=(0.0, 0.0, 1.0))
    return [("cap", skin(p)), ("bore", bore), ("lens", glass), ("bore", back)]


# Where the craft stand in a hall: beside the wall on both sides, two high and three deep, so the middle stays clear from the back wall to
# the mouth. A place is as big as the Frazi will be once it is rebuilt.
BERTH_M = (11.0, 4.6, 22.0)
BERTH_X, BERTH_Y, BERTH_Z = 13.3, (3.25, 10.35), (291.5, 267.3, 243.1)  # off the middle, over the floor, along the hall
LANE_HALF_M = BERTH_X - 0.5 * BERTH_M[0]
# How far over the middle of its hall a craft leaves: the upper hall's higher and the lower one's deeper, for more room to the two beams
# between them. Outside, the upper lane breaks up and the lower one down, from the mouth on.
LANE_UP_M = {"low": -1.5, "top": 1.5}
BREAK_WAY = {"low": -1.0, "top": 1.0}
RIB_Z = tuple(float(z) for z in np.arange(176.0, 300.0, 17.0))


def berths() -> list[tuple[str, float, float, float]]:
    """Every craft's place in the two halls: the hall and the craft's middle; the foremost first, since it leaves first."""
    return [(hall, side * BERTH_X, y - HALL_HALF_H + up, z) for hall, y in HALLS.items() for z in reversed(BERTH_Z) for up in BERTH_Y for side in (-1.0, 1.0)]


def _rib(y: float, z: float, proud: float = 0.55, wide: float = 1.3) -> np.ndarray:
    """A frame round a hall's inside."""
    ring = np.array([(HALL_HALF_W, 0.0), (HALL_FLOOR_HALF_W, HALL_HALF_H), (-HALL_FLOOR_HALF_W, HALL_HALF_H), (-HALL_HALF_W, 0.0), (-HALL_FLOOR_HALF_W, -HALL_HALF_H), (HALL_FLOOR_HALF_W, -HALL_HALF_H)])
    inner = ring * np.array([1.0 - proud / HALL_FLOOR_HALF_W, 1.0 - proud / HALL_HALF_H])
    out = []
    for k in (0, 1, 2, 3, 5):  # none across the floor, where the craft roll
        a, b, c, d = ring[k], ring[(k + 1) % 6], inner[(k + 1) % 6], inner[k]
        at = lambda q, dz: (q[0], q[1] + y, z + dz)  # noqa: E731
        for dz, way in ((-0.5 * wide, AHEAD), (0.5 * wide, (0.0, 0.0, 1.0))):
            out.append(_faced(np.array([[at(a, dz), at(b, dz), at(c, dz)], [at(a, dz), at(c, dz), at(d, dz)]]), along=way))
        middle = -0.5 * (c + d)
        out.append(_faced(np.array([[at(d, -0.5 * wide), at(c, -0.5 * wide), at(c, 0.5 * wide)], [at(d, -0.5 * wide), at(c, 0.5 * wide), at(d, 0.5 * wide)]]), along=(*middle, 0.0)))
    return np.concatenate(out)


@functools.lru_cache(maxsize=1)
def hall_fittings() -> list[tuple[str, np.ndarray]]:
    """What stands in the halls, by paint role: frames, the lift doors and the control window in the back wall, lamps along the roof, and
    the cradles the craft stand and hang in."""
    out: list[tuple[str, np.ndarray]] = []
    for y in HALLS.values():
        floor, roof = y - HALL_HALF_H, y + HALL_HALF_H
        out += [("bay_frame", _rib(y, z)) for z in RIB_Z]
        for x in (-6.9, 6.9):  # the lift's two doors, a gap between them, under the control room's window
            out.append(("bay_door", _box((x, floor + 4.9, HALL_WALL_Z - 0.35), (13.2, 9.4, 0.5))))
            out += [("bay_frame", _box((x, floor + h, HALL_WALL_Z - 0.75), (12.6, 0.5, 0.4))) for h in (2.2, 4.9, 7.6)]
        out += [("bay_frame", _box((x, floor + 5.0, HALL_WALL_Z - 0.6), (0.9, 10.0, 1.1))) for x in (-14.2, 14.2)]
        out.append(("bay_frame", _box((0.0, floor + 10.0, HALL_WALL_Z - 0.6), (28.0, 0.8, 0.9))))
        out.append(("bay_window", _box((0.0, floor + 12.3, HALL_WALL_Z - 0.2), (18.0, 1.6, 0.3))))
        for x in (-6.0, 6.0):
            out += [("bay_lamp", _box((x, roof - 0.22, 0.5 * (a + b)), (0.7, 0.3, b - a - 5.0))) for a, b in itertools.pairwise((*RIB_Z, 301.0))]
        for side in (-1.0, 1.0):
            for z in BERTH_Z:
                for dz in (-6.0, 6.0):
                    out.append(("bay_frame", _box((side * BERTH_X, floor + 0.35, z + dz), (6.5, 0.6, 1.0))))
                    out.append(("bay_frame", _box((side * 15.6, floor + BERTH_Y[1] - 2.75, z + dz), (14.0, 0.6, 1.0))))
                out.append(("bay_frame", _box((side * 20.1, floor + BERTH_Y[1] - 2.75, z), (0.9, 0.9, 20.0))))
    return out


def bay_points(glow: Sequence[float]) -> list[cp.Hardpoint]:
    """Each hall's hardpoint and its light: a fighter leaves down the clear lane in the middle, from in front of the standing ones."""
    out = []
    deep, w, h = HALL_WALL_Z - HALL_MOUTH_Z, 2.0 * HALL_HALF_W, 2.0 * HALL_HALF_H
    for hall, y in HALLS.items():
        middle = 0.5 * (HALL_MOUTH_Z + HALL_WALL_Z)
        params = {"exit": (0.0, y - h / 6.0, HALL_MOUTH_Z), "mouth_m": [round(w, 3), round(h, 3)], "depth_m": round(deep, 3), "craft": CRAFT, "capacity": CRAFT_PER_HALL, "recovers": True,
                  "berths": 1, "berth_craft": [CRAFT], "berth_across_m": [0.0], "berth_run_m": [48.0], "berth_height_m": [LANE_UP_M[hall]], "break_up": BREAK_WAY[hall]}  # fmt: skip
        light = {"role": "bay", "colour": [round(float(c), 4) for c in glow], "range_m": round(2.0 * (w + h), 2)}
        out += [cp.Hardpoint(f"bay_{hall}", cp.BAY, (0.0, y - h / 6.0, middle), AHEAD, UP, params), cp.Hardpoint(f"bay_{hall}_light", cp.LIGHT, (0.0, y, middle), AHEAD, UP, light)]
    return out


# --- the unwrapping ----------------------------------------------------------------------------------------------------------------
# The big plates are long triangles, and a chart that shape leaves most of its box in the atlas empty. So they are cut into cells (across
# the ship, along it; m), and each cell is a chart of its own, turned to lie snug in its box: that halves the area of a texel.
CELL_M = {"hull": (105.0, 80.0), "wing": (60.0, 110.0), "strut": (75.0, 400.0), "pod": (400.0, 75.0), "wing_pod": (400.0, 85.0), "tail": (400.0, 95.0)}
WHOLE = (np.inf, np.inf)  # a part left in one piece
CHART_TURNS = 24  # how many ways round a chart is tried in its box


def celled(soup: np.ndarray, cells: tuple[float, float]) -> np.ndarray:
    """A big part's faces cut along the borders of its cells (across and along the ship, m)."""
    for axis, cell in zip((0, 2), cells, strict=True):
        if not np.isfinite(cell):
            continue
        lo, hi = soup[..., axis].min(), soup[..., axis].max()
        for at in cell * np.arange(np.ceil(lo / cell), np.floor(hi / cell) + 1.0):
            if lo + 1.0 < at < hi - 1.0:
                soup = np.concatenate([source.cut(soup, axis, at, False), source.cut(soup, axis, at, True)])
    return soup


def charted(mesh: Mesh, cells: tuple[float, float]) -> Mesh:
    """A mesh with charts of its own: the packer's, parted by the cells of the part, each turned to fill its box best."""
    cell = np.array(cells)
    middle = mesh.vertices[mesh.faces].mean(axis=1)[:, [0, 2]]
    own = np.where(np.isfinite(cell), np.floor(middle / np.where(np.isfinite(cell), cell, 1.0)), 0.0).astype(np.int64)
    face_uv, face_chart, count = np.zeros((len(mesh.faces), 3, 2)), np.zeros(len(mesh.faces), dtype=np.int64), 0
    turn = 0.5 * np.pi * np.arange(CHART_TURNS) / CHART_TURNS
    for chart in charts_of(mesh):
        _, group = np.unique(own[chart.faces], axis=0, return_inverse=True)
        for g in range(int(group.max()) + 1):
            mine = group.reshape(-1) == g
            uv = chart.uv_m[mine]
            flat = uv.reshape(-1, 2)
            sizes = [np.ptp(np.column_stack([np.cos(a) * flat[:, 0] - np.sin(a) * flat[:, 1], np.sin(a) * flat[:, 0] + np.cos(a) * flat[:, 1]]), axis=0) for a in turn]
            k = int(np.argmin([w * h for w, h in sizes]))
            a = turn[k] + (0.5 * np.pi if sizes[k][1] > sizes[k][0] else 0.0)  # its long side across the atlas, as the packer's rows run
            face_uv[chart.faces[mine]] = np.stack([np.cos(a) * uv[..., 0] - np.sin(a) * uv[..., 1], np.sin(a) * uv[..., 0] + np.cos(a) * uv[..., 1]], axis=-1)
            face_chart[chart.faces[mine]] = count
            count += 1
    return dataclasses.replace(mesh, face_uv=face_uv, face_chart=face_chart)


# --- the modules -------------------------------------------------------------------------------------------------------------------
# The parts drawn as modules of their own, on the hull's skin; the rest go with their section's other small parts.
ALONE = ("hull", "pod", "strut", "wing", "wing_pod", "tail", "tube", "engine")
SOLID = (*ALONE, "dome", "house", "deck", "block", "rack")  # what stops shots, with the halls' walls; they pass through all else
WALL_M = 1.05  # the halls' walls are this thick


def key_of(entry: dict) -> str:
    """The module a shell is drawn in."""
    name, section, box = entry["name"], entry["section"], entry["box"]
    if name in ALONE:
        up = "" if name not in ("pod", "strut") else "_top" if box[1] + box[4] > 0.0 else "_low"
        side = section[-2:] if section.endswith(("_r", "_l")) else ""
        return f"hull_{section}" if name == "hull" else section if name == "engine" else f"{name}{up}{side}"
    if name == "hall":
        return "halls"
    return f"{'solids' if name in SOLID else 'fittings'}_{section}"


@functools.lru_cache(maxsize=1)
def regions() -> dict[str, tuple[str, list[tuple[dict, np.ndarray]]]]:
    """Every module's section and its shells."""
    out: dict[str, tuple[str, list[tuple[dict, np.ndarray]]]] = {}
    for entry, soup in source.drawn():
        out.setdefault(key_of(entry), (entry["section"], []))[1].append((entry, celled(soup, CELL_M.get(entry["name"], WHOLE))))
    return out


@functools.lru_cache(maxsize=1)
def _cells() -> dict[str, list[list[float]]]:
    return json.loads(CELLS_FILE.read_text(encoding="utf-8")) if CELLS_FILE.is_file() else {}


def _corners(lo: Sequence[float], hi: Sequence[float]) -> np.ndarray:
    return np.array(list(itertools.product(*zip(lo, hi, strict=True))), dtype=float)


def _hall_walls() -> list[np.ndarray]:
    """The halls' floors, roofs, leaning sides and back, each a solid of its own, so the halls stay open."""
    out = []
    t, w, f, h = WALL_M, HALL_HALF_W, HALL_FLOOR_HALF_W, HALL_HALF_H
    low, top = HALLS["low"], HALLS["top"]
    for y0, y1 in ((low - h - t, low - h), (low + h, top - h), (top + h, top + h + t)):
        out.append(_corners((-f - 0.8, y0, HALL_MOUTH_Z), (f + 0.8, y1, HALL_WALL_Z)))
    for y in HALLS.values():
        for side, end in itertools.product((-1.0, 1.0), (-1.0, 1.0)):
            ring = [(w, 0.0), (f, end * h), (f + t, end * h), (w + t, 0.0)]
            out.append(np.array([(side * a, y + b, z) for a, b in ring for z in (HALL_MOUTH_Z, HALL_WALL_Z)]))
    out.append(_corners((-w - t, low - h - t, HALL_WALL_Z), (w + t, top + h + t, 318.0)))
    return out


@functools.lru_cache(maxsize=1)
def hull_shell() -> np.ndarray:
    """The hull's own shell uncut: closed, so what lies inside it can be told."""
    tris, labels = source.reference()
    return stl_clean.cleaned(tris[labels == next(e["id"] for e in source.entries() if e["name"] == "hull")])


def solids(key: str, parts: list[tuple[dict, np.ndarray]]) -> list[np.ndarray]:
    """The corners a module's collision hulls go round: a part's pieces by the table's cells, or the whole of it."""
    out = []
    for entry, soup in parts:
        name, tris = entry["name"], soup[..., :3]
        if name == "hall":
            continue
        if name not in SOLID:
            continue
        cells = _cells().get(key if name in ALONE else name)
        if not cells:
            out.append(tris)
            continue
        out += [p for box in cells if len(p := piece(hull_shell() if name == "hull" else tris, box))]
    return out + (_hall_walls() if key == "halls" else [])


FITTINGS = ("fittings", "solids", "halls", "tube", "engine")


def modules(s: Style, points: Callable[[str], Sequence[cp.Hardpoint]], panes: dict[str, np.ndarray] | None = None) -> list[cp.Module]:
    """Every module of the model in its place and section; ``points`` gives the hardpoints a module carries, ``panes`` the lit windows' faces
    over some of them."""
    flip = np.array([-1.0, 1.0, 1.0, -1.0, 1.0, 1.0])
    out = []
    fitted = {"id": "hall_fittings", "name": "hall_fitting", "section": "bow", "box": [0.0] * 6}
    fittings = [("fittings_halls", ("bow", [(fitted, np.concatenate([p for _, p in hall_fittings()]))]))]
    for key, (section, parts) in (*regions().items(), *fittings):
        if key == "fittings_halls":  # a module of its own: shots pass through what stands in the halls
            soups, roles = [parts[0][1]], [np.concatenate([np.full(len(p), role, dtype=object) for role, p in hall_fittings()])]
        else:
            soups, roles = [p for _, p in parts], [roles_of(e, p) for e, p in parts]
        more: list[tuple[str, np.ndarray]] = []
        if key.startswith("tube"):
            more = [(role, p if key.endswith("_r") else (p * flip)[:, ::-1]) for role, p in cap()]
        if panes and key in panes:
            more = [*more, ("window", panes[key])]
        soup = np.concatenate([*soups, *(p for _, p in more)])
        role = np.concatenate([*roles, *(np.full(len(p), r, dtype=object) for r, p in more)])
        solid = solids(key, parts)
        if key.startswith("tube"):
            solid.append(more[0][1][..., :3])
        mesh = charted(mesh_of(soup, role, s), CELL_M.get(parts[0][0]["name"], WHOLE))
        shapes = tuple(h for k, p in enumerate(solid) if (h := _hull(f"{key}_{k}", p)) is not None)
        skin = cp.SKIN_FITTING if key.startswith(FITTINGS) else cp.SKIN_HULL
        covered = not key.startswith("fittings")
        out.append(cp.Module(Part(key, mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), ""), shapes, tuple(points(key)), None, cp.LONE, 1.0, section, skin, covered))
    return out


__all__ = ["ALONE", "BERTH_M", "BERTH_Z", "CAP_AT", "CAP_OUT_M", "CAP_Z", "ENGINES", "HALLS", "HALL_HALF_H", "HALL_HALF_W", "HALL_MOUTH_Z", "HALL_WALL_Z", "LANE_HALF_M", "LANE_UP_M", "LENGTH_M",
           "PAINT", "THROAT_R", "THROAT_Z", "bay_points", "berths", "cap", "celled", "charted", "hall_fittings", "hull_shell", "key_of", "modules", "regions", "roles_of", "solids"]
