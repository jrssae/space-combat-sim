"""The Explorer's hull as capital modules: its source model's own faces (``parts/ea_explorer_source.py``) sorted into damage sections and
painted by part, with the middle the show gives it (``parts/ea_explorer_middle.py``) and the fittings of its two fighter bays. The paint's
patterns and the lights are ``parts/ea_explorer_marks.py``'s.

Authored frame: x to starboard, y up, z aft from the tip of the longest bow antenna; meters. The bow is not the same on both sides: the two
fighter bays hang to port, the two round tubes to starboard.
"""

from __future__ import annotations

import dataclasses
import functools
import itertools
from collections.abc import Callable, Sequence

import numpy as np

from ..core import collision as col
from ..core.geometry import Mesh
from ..core.portable_math import hypot
from ..core.uv_atlas import charts_of, uv_area
from ..styles import Style
from . import Part
from . import capital as cp
from . import ea_explorer_middle as middle
from . import ea_explorer_source as source
from .centauri_primus_hull import _flat, _hull, mesh_of, piece

LENGTH_M = source.LENGTH_M
AHEAD, ASTERN, UP = (0.0, 0.0, -1.0), (0.0, 0.0, 1.0), (0.0, 1.0, 0.0)

# The open hall under the dome: its mouth and back wall along the ship, and its cross section (an octagon), inside and out.
HALL_Z = (382.3, 840.3)
HALL_IN = ((266.0, -69.7), (266.0, 69.7), (200.3, 119.0), (-200.3, 119.0), (-266.0, 69.7), (-266.0, -69.7), (-200.3, -119.0), (200.3, -119.0))
HALL_OUT = ((274.7, -73.5), (274.7, 73.5), (203.6, 128.1), (-203.6, 128.1), (-274.7, 73.5), (-274.7, -73.5), (-203.6, -128.1), (203.6, -128.1))
# The two fighter bays, one over the other: the middle of each, their mouths' and back walls' z, and an octagon round the middle again.
BAYS = {"bay_top": (-111.4, -164.8), "bay_low": (-111.4, -253.8)}
BAY_Z = (330.4, 424.7)
BAY_IN = ((74.05, -18.5), (74.05, 18.5), (60.1, 31.15), (-60.1, 31.15), (-74.05, 18.5), (-74.05, -18.5), (-60.1, -31.15), (60.1, -31.15))
BAY_OUT = ((78.7, -20.6), (78.7, 20.6), (61.95, 35.85), (-61.95, 35.85), (-78.7, 20.6), (-78.7, -20.6), (-61.95, -35.85), (61.95, -35.85))
CRAFT, CRAFT_PER_BAY = "starfury_ally", 12
LANES, LANE_RUN_M = (-24.0, 0.0, 24.0), 58.0  # the launch lanes off a bay's middle, and how far in from the mouth a craft starts
STAND_X, STAND_Z = (46.0, 62.0), (352.0, 374.0, 396.0)  # the racks beside the lanes: from and to, off the middle, and along the bay
# The two round tubes: the middle of each, the lip, the floor of the bore, its radius and the tube's, and where the tube ends.
TUBES = ((31.2, -205.2), (144.8, -205.2))
TUBE_Z, TUBE_BORE_R, TUBE_R = (358.7, 402.6, 496.6, 893.5), 29.4, 53.3
TUBE_FIRE = (0.9, 30.0)  # how the fire fills a tube as the ship brakes: its floor against the mouth, and how deep it stands, m
# The engines: every nozzle's axis; for the six outer and the two main ones the throat's floor and mouth (z), its radius at both, the lip's
# radius and what lies ahead of the floor.
OUTER = {"engine_out": (314.8, 2.9), "engine_top": (123.4, 196.0), "engine_low": (123.4, -190.1)}
MAIN = {"engine_main": (118.0, 2.8)}
OUTER_THROAT, MAIN_THROAT = ((5941.7, 5977.5), (58.5, 63.3), 68.4, 5867.9), ((5989.1, 6053.6), (94.0, 101.0), 109.7, 5855.9)

PAINT = {
    "antenna": "mast", "antenna_foot": "hull_dark", "probe": "mast", "hull": "hull", "hall_rib": "hall_frame", "block": "block", "belly_tank": "tank_plain", "pipe": "steel", "tube": "tube",
    "tube_band": "hull_panel", "dome": "dome", "bay_tube": "hull_panel", "bay_rib": "bay_wall", "bay_band": "hull", "tank": "tank", "panel": "panel", "strut": "hull_panel", "brace": "truss",
    "longeron": "truss", "main_tube": "truss_tube", "node": "hull_dark", "post": "truss", "pod": "pod", "slat": "slat", "nozzle": "nozzle_skin", "fin": "fin", "stern": "stern", "spar": "hull_dark",
    "wheel": "wheel", "tooth": "tooth", "collar": "collar", "shoe": "hull_dark", "collar_beam": "truss", "vane": "vane", "saddle": "hull_panel",
}  # fmt: skip
# How wide a texel is wanted on each paint (m): the finest on what carries a pattern, the coarsest where nothing is painted. The packer keeps
# these in proportion and grows them all until the atlas holds them.
TEXEL_M = {
    "panel": 0.46, "panel_in": 1.3, "panel_edge": 1.0, "tank": 0.6, "tank_plain": 1.4, "dome": 0.75, "hall_wall": 1.1, "bay_wall": 0.6, "bay_frame": 0.9, "bay_door": 0.6, "bay_lamp": 0.9,
    "bay_window": 0.6, "tube": 1.3, "bore": 1.6, "mast": 1.6, "steel": 1.4, "slat": 1.6, "pod": 1.6, "nozzle_skin": 1.6, "nozzle_throat": 1.6, "truss": 2.6, "truss_tube": 2.4, "stern": 2.2,
    "fin": 2.0, "vane": 1.6, "wheel": 0.5, "tooth": 0.5,
}  # fmt: skip
OTHER_TEXEL_M = 1.7


# --- the paint by part -------------------------------------------------------------------------------------------------------------
def in_octagon(x: np.ndarray, y: np.ndarray, ring: Sequence[tuple[float, float]], grow: float = 0.0) -> np.ndarray:
    """Whether points lie in one of the octagons above, ``grow`` m wider."""
    (w, h), (cw, ch) = (max(a for a, _ in ring), max(b for _, b in ring)), (abs(ring[2][0]), abs(ring[1][1]))
    x, y = np.abs(x), np.abs(y)
    k = np.array([h - ch, w - cw])
    k /= np.sqrt(k @ k)
    return (x < w + grow) & (y < h + grow) & (k[0] * (x - cw) + k[1] * (y - h) < grow)


def in_hall(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Whether points lie on the inside of the open hall under the dome: its sides, floor, roof and back wall."""
    x, y, z = p[:, 0], p[:, 1], p[:, 2]
    return in_octagon(x, y, HALL_IN, 1.5) & (z > HALL_Z[0] + 0.5) & (z < HALL_Z[1] + 4.0) & ((x * n[:, 0] + y * n[:, 1] < 0.0) | (n[:, 2] < -0.5))


def in_bay(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Whether points lie on a fighter bay's inside."""
    out = np.zeros(len(p), dtype=bool)
    for x0, y0 in BAYS.values():
        x, y = p[:, 0] - x0, p[:, 1] - y0
        out |= in_octagon(x, y, BAY_IN, 1.0) & (p[:, 2] > BAY_Z[0] + 0.2) & (p[:, 2] < BAY_Z[1] + 1.0) & ((x * n[:, 0] + y * n[:, 1] < 0.0) | (n[:, 2] < -0.5))
    return out


def engine_of(x: float, y: float) -> str:
    """The name of the nozzle round an axis."""
    side = "_r" if x > 0.0 else "_l"
    return min((*OUTER.items(), *MAIN.items()), key=lambda it: (abs(x) - it[1][0]) ** 2 + (y - it[1][1]) ** 2)[0] + side


def throat_of(name: str) -> tuple[tuple[float, float], tuple[float, float], float, float]:
    return MAIN_THROAT if name.startswith("engine_main") else OUTER_THROAT


def axis_of(name: str) -> tuple[float, float]:
    x, y = {**OUTER, **MAIN}[name[:-2]]
    return (x if name.endswith("_r") else -x, y)


def roles_of(entry: dict, soup: np.ndarray) -> np.ndarray:
    """The paint role of each face of a shell: its part's, and the insides of the hall, the bays, the tubes and the nozzles apart."""
    name, n, c, box = entry["name"], _flat(soup), soup[..., :3].mean(axis=1), entry["box"]
    role = np.full(len(soup), PAINT[name], dtype=object)
    if name == "hull":
        role[in_hall(c, n)] = "hall_wall"
    elif name == "bay_tube":
        role[in_bay(c, n)] = "bay_wall"
    elif name == "tube":
        d = c[:, :2] - (0.5 * (box[0] + box[3]), 0.5 * (box[1] + box[4]))
        inward = (d * n[:, :2]).sum(axis=1) < 0.0
        role[(c[:, 2] < TUBE_Z[2] + 1.0) & (hypot(d[:, 0], d[:, 1]) < TUBE_BORE_R + 1.0) & (inward | (n[:, 2] < -0.9))] = "bore"
    elif name == "panel":
        flat = np.abs(n[:, 2]) < 0.3
        in_y = (c[:, 0] * n[:, 0] + c[:, 1] * n[:, 1]) < 0.0
        radius = soup[..., :2]
        thin = np.ptp(hypot(radius[..., 0], radius[..., 1]), axis=1) > 6.0  # the ends of the arc reach from its inner to its outer side
        role[flat & in_y] = "panel_in"
        role[~flat | (thin & (np.abs(c[:, 1]) > 250.0) & (np.abs(n[:, 1]) > 0.75))] = "panel_edge"
    elif name == "nozzle":
        x, y = 0.5 * (box[0] + box[3]), 0.5 * (box[1] + box[4])
        (floor, mouth), (_, mouth_r), _, ahead = throat_of(engine_of(x, y))
        d = c[:, :2] - (x, y)
        r = hypot(d[:, 0], d[:, 1])
        inward = (d * n[:, :2]).sum(axis=1) < 0.0
        role[(r < mouth_r + 0.5) & (c[:, 2] > ahead + 10.0) & (inward | (n[:, 2] > 0.3)) & (c[:, 2] < mouth - 0.2)] = "nozzle_throat"
    return role


# --- the bays' fittings ------------------------------------------------------------------------------------------------------------
@functools.lru_cache(maxsize=1)
def bay_fittings() -> list[tuple[str, np.ndarray]]:
    """What stands in the two bays, by paint role: the lift's doors and the control room's window in the back wall, lamps along the roof,
    and the racks the craft stand in beside the launch lanes."""
    out: list[tuple[str, np.ndarray]] = []
    box = lambda at, size: middle._soup(middle.box([a - 0.5 * s for a, s in zip(at, size, strict=True)], [a + 0.5 * s for a, s in zip(at, size, strict=True)]))  # noqa: E731, SLF001
    back = BAY_Z[1]
    for x0, y0 in BAYS.values():
        floor, roof = y0 - BAY_IN[3][1], y0 + BAY_IN[3][1]
        for x in LANES:
            out.append(("bay_door", box((x0 + x, floor + 9.5, back - 0.6), (20.0, 18.0, 1.0))))
            out += [("bay_frame", box((x0 + x, floor + h, back - 1.3), (19.0, 0.8, 0.8))) for h in (5.0, 9.5, 14.0)]
        out += [("bay_frame", box((x0 + x, floor + 10.5, back - 1.0), (2.0, 21.0, 2.0))) for x in (-36.0, -12.0, 12.0, 36.0)]
        out.append(("bay_frame", box((x0, floor + 21.5, back - 1.0), (73.0, 2.0, 2.2))))
        out += [("bay_window", box((x0 + x, floor + 27.0, back - 0.4), (16.0, 3.0, 0.6))) for x in (-27.0, -9.0, 9.0, 27.0)]
        for x in (-36.0, -12.0, 12.0, 36.0):
            out += [("bay_lamp", box((x0 + x, roof - 5.2, z), (1.6, 0.8, 9.0))) for z in np.arange(340.0, 420.0, 15.2)]
            out.append(("bay_frame", box((x0 + x, roof - 3.0, 0.5 * sum(BAY_Z)), (2.6, 3.6, back - BAY_Z[0] - 9.0))))
        for side in (-1.0, 1.0):
            for z in STAND_Z:
                x = side * 0.5 * sum(STAND_X)
                for tier in (1.2, 20.0, 38.0):
                    out += [("bay_frame", box((x0 + x, floor + tier, z + dz), (STAND_X[1] - STAND_X[0], 1.0, 1.4))) for dz in (-4.2, 4.2)]
                out += [("bay_frame", box((x0 + side * STAND_X[k], y0 - (3.0 if k else 0.0), z + dz), (1.2, 50.0 if k else 61.0, 1.2))) for k in (0, 1) for dz in (-4.2, 4.2)]
    return out


def bay_points(glow: Sequence[float]) -> list[cp.Hardpoint]:
    """Each bay's hardpoint and its light: three lanes side by side down the middle, over the deck, between the racks."""
    out = []
    w, h, deep = 2.0 * BAY_IN[0][0], 2.0 * BAY_IN[3][1], BAY_Z[1] - BAY_Z[0]
    for name, (x, y) in BAYS.items():
        params = {"exit": (x, y - h / 6.0, BAY_Z[0]), "mouth_m": [round(w, 3), round(h, 3)], "depth_m": round(deep, 3), "craft": CRAFT, "capacity": CRAFT_PER_BAY, "recovers": True,
                  "berths": len(LANES), "berth_craft": [CRAFT] * len(LANES), "berth_across_m": list(LANES), "berth_run_m": [LANE_RUN_M] * len(LANES), "berth_height_m": [-4.0] * len(LANES)}  # fmt: skip
        light = {"role": "bay", "colour": [round(float(c), 4) for c in glow], "range_m": round(2.0 * (w + h), 2)}
        at = 0.5 * sum(BAY_Z)
        out += [cp.Hardpoint(name, cp.BAY, (x, y - h / 6.0, at), AHEAD, UP, params), cp.Hardpoint(f"{name}_light", cp.LIGHT, (x, y, at), AHEAD, UP, light)]
    return out


# --- the unwrapping ----------------------------------------------------------------------------------------------------------------
CHART_TURNS = 16  # how many ways round a chart is tried in its box
RING_FACES, RING_FILL, RING_SECTORS = 24, 0.4, 8  # a chart of this many faces that fills less of its box is a ring: it is cut into sectors


def retro_points() -> list[cp.Hardpoint]:
    """The braking engines in the two round tubes, at their mouths: half of the ship's braking thrust each."""
    params = {"share": 0.5, "radius_m": TUBE_BORE_R, "throat": cp.throat(TUBE_BORE_R, TUBE_BORE_R, *TUBE_FIRE)}
    return [cp.Hardpoint(name, cp.RETRO, (x, y, TUBE_Z[0]), ASTERN, UP, dict(params)) for name, (x, y) in zip(("retro_in", "retro_out"), TUBES, strict=True)]


def _sectors(uv: np.ndarray) -> np.ndarray:
    """Which sector of its chart each face is in: all in one, unless the chart is a dome's ring, whose box is mostly its empty middle."""
    size = np.ptp(uv.reshape(-1, 2), axis=0)
    if len(uv) < RING_FACES or np.abs(uv_area(uv)).sum() > RING_FILL * size[0] * size[1]:
        return np.zeros(len(uv), dtype=np.int64)
    at = uv.mean(axis=1) - 0.5 * (uv.reshape(-1, 2).min(axis=0) + uv.reshape(-1, 2).max(axis=0))
    return np.floor((np.arctan2(at[:, 1], at[:, 0]) / (2.0 * np.pi) + 0.5) * RING_SECTORS).astype(np.int64) % RING_SECTORS


FINER = 1.18  # the packer starts from the hull's bare area, about 1.6 m a texel: with the table's sizes finer by this that start just fills the atlas
BUNDLE_HIGH, BUNDLE_GAP = 24.0, 0.6  # texels: charts lower than this are bundled, this far apart


def _bundled(face_uv: np.ndarray, face_chart: np.ndarray, paint: np.ndarray) -> np.ndarray:
    """The thin charts of one paint laid together as one, row on row (``face_uv`` is moved in place). The atlas keeps a wide gutter round
    every chart, which a beam 2 texels wide cannot pay for each of its sides; what bleeds here is the same paint."""
    low, high = np.full((face_chart.max() + 1, 2), np.inf), np.full((face_chart.max() + 1, 2), -np.inf)
    for k in range(3):
        np.minimum.at(low, face_chart, face_uv[:, k])
        np.maximum.at(high, face_chart, face_uv[:, k])
    size, role = high - low, np.zeros(len(low), dtype=np.int64)
    role[face_chart] = paint
    out, move = np.arange(len(low)), np.zeros_like(low)
    for g in np.unique(role):
        thin = np.nonzero((role == g) & (size[:, 1] < BUNDLE_HIGH))[0]
        if len(thin) < 2:
            continue
        wide = max(float(size[thin, 0].max()), float(np.sqrt(((size[thin] + BUNDLE_GAP).prod(axis=1)).sum())))
        x = y = row = 0.0
        for c in thin[np.lexsort((-size[thin, 0], -np.ceil(size[thin, 1])))]:
            if x > 0.0 and x + size[c, 0] > wide:
                x, y, row = 0.0, y + row + BUNDLE_GAP, 0.0
            move[c] = np.array([x, y]) - low[c]
            x, row, out[c] = x + size[c, 0] + BUNDLE_GAP, max(row, float(size[c, 1])), thin[0]
    face_uv += move[face_chart][:, None]
    return np.unique(out[face_chart], return_inverse=True)[1]


def _charted(mesh: Mesh, roles: np.ndarray) -> Mesh:
    """A mesh with charts of its own: the packer's, parted by paint, each as fine as its paint wants and turned to lie snug in its box."""
    _, paint = np.unique(roles, return_inverse=True)
    names = np.unique(roles)
    face_uv, face_chart, count = np.zeros((len(mesh.faces), 3, 2)), np.zeros(len(mesh.faces), dtype=np.int64), 0
    turn = 0.5 * np.pi * np.arange(CHART_TURNS) / CHART_TURNS
    for chart in charts_of(mesh):
        sector = _sectors(chart.uv_m)
        for g, k in sorted(set(zip(paint[chart.faces].tolist(), sector.tolist(), strict=True))):
            mine = (paint[chart.faces] == g) & (sector == k)
            uv = FINER * chart.uv_m[mine] / TEXEL_M.get(str(names[g]), OTHER_TEXEL_M)
            flat = uv.reshape(-1, 2)
            sizes = [np.ptp(np.column_stack([np.cos(a) * flat[:, 0] - np.sin(a) * flat[:, 1], np.sin(a) * flat[:, 0] + np.cos(a) * flat[:, 1]]), axis=0) for a in turn]
            best = int(np.argmin([w * h for w, h in sizes]))
            a = turn[best] + (0.5 * np.pi if sizes[best][1] > sizes[best][0] else 0.0)  # its long side across the atlas, as the packer's rows run
            face_uv[chart.faces[mine]] = np.stack([np.cos(a) * uv[..., 0] - np.sin(a) * uv[..., 1], np.sin(a) * uv[..., 0] + np.cos(a) * uv[..., 1]], axis=-1)
            face_chart[chart.faces[mine]] = count
            count += 1
    return dataclasses.replace(mesh, face_uv=face_uv, face_chart=_bundled(face_uv, face_chart, paint))


# --- collision ---------------------------------------------------------------------------------------------------------------------
FAR = 9999.0
# The hull's own shell behind the hall, in pieces a convex hull lies close to: x0, y0, z0, x1, y1, z1.
HULL_CELLS = ((-FAR, -128.2, 840.0, FAR, 128.2, 1389.1), (-FAR, -FAR, 889.0, FAR, -126.0, 1073.3), (-FAR, -FAR, 1073.1, FAR, -127.0, 1389.1), (-FAR, 127.9, 1380.0, FAR, FAR, 1480.0),
              (-FAR, -140.0, 1388.5, FAR, FAR, 1600.0), (-FAR, -FAR, 1388.5, FAR, -140.0, 1600.0))  # fmt: skip
Ring = Sequence[tuple[float, float]]


def _walls(at: tuple[float, float], inner: Ring, outer: Ring, z: tuple[float, float]) -> list[np.ndarray]:
    """The sides of an open hall, each a solid of its own, so the hall stays open."""
    out = []
    for k in range(len(inner)):
        j = (k + 1) % len(inner)
        out.append(np.array([(at[0] + x, at[1] + y, zz) for x, y in (inner[k], inner[j], outer[j], outer[k]) for zz in z]))
    return out


def _round_walls(at: tuple[float, float], inner: tuple[float, float], outer: tuple[float, float], z: tuple[float, float], sides: int) -> list[np.ndarray]:
    """The same for a round one, whose radii may differ from its mouth to its floor."""
    out = []
    for k in range(sides):
        turns = 2.0 * np.pi * (np.array([k, k + 0.5, k + 1.0])) / sides
        out.append(np.array([(at[0] + r * np.cos(t), at[1] + r * np.sin(t), zz) for t in turns for zz, r0, r1 in zip(z, inner, outer, strict=True) for r in (r0, r1)]))
    return out


def _disc(at: tuple[float, float], radii: tuple[float, float], z: tuple[float, float], sides: int = 16) -> np.ndarray:
    turns = 2.0 * np.pi * np.arange(sides) / sides
    return np.array([(at[0] + r * np.cos(t), at[1] + r * np.sin(t), zz) for t in turns for zz, r in zip(z, radii, strict=True)])


def _arc_pieces(tris: np.ndarray) -> list[np.ndarray]:
    """An arc panel by its flats, two to a piece but for the band in its middle."""
    cuts = (-FAR, -200.0, -24.5, 24.5, 200.0, FAR)
    from tools.refview.compare import clip_slab  # noqa: PLC0415

    return [q.reshape(-1, 3) for a, b in itertools.pairwise(cuts) if len(q := clip_slab(tris, 1, a, b))]


WHEEL_SECTORS = middle.TEETH
WAYS = 120  # the directions a round part's outermost corners are looked for along


def _outermost(points: np.ndarray) -> np.ndarray:
    """The corners of a dense shell that stand out furthest one way or another, evenly round: all a convex hull keeps of it."""
    if len(points) <= WAYS:
        return points
    k = np.arange(WAYS) + 0.5
    y, turn = 1.0 - 2.0 * k / WAYS, np.pi * (1.0 + 5.0**0.5) * k
    ways = np.stack([np.sqrt(1.0 - y * y) * np.cos(turn), y, np.sqrt(1.0 - y * y) * np.sin(turn)], axis=1) / np.ptp(points, axis=0)
    return points[np.unique((points @ ways.T).argmax(axis=0))]


def solids(key: str, parts: list[tuple[dict, np.ndarray]]) -> list[np.ndarray]:
    """The corners a module's collision hulls go round."""
    out: list[np.ndarray] = []
    for entry, soup in parts:
        name, tris, box = entry["name"], soup[..., :3], entry["box"]
        if name == "hull":
            out += _walls((0.0, 0.0), HALL_IN, HALL_OUT, (HALL_Z[0], HALL_Z[1] + 3.0))
            out += [p for cell in HULL_CELLS if len(p := piece(tris, cell))]
        elif name == "bay_tube":
            at = min(BAYS.values(), key=lambda c: abs(c[1] - 0.5 * (box[1] + box[4])))
            out += _walls(at, BAY_IN, BAY_OUT, BAY_Z)
            out.append(np.array([(at[0] + x, at[1] + y, z) for x, y in BAY_OUT for z in (BAY_Z[1], box[5])]))
        elif name == "tube":
            at = (0.5 * (box[0] + box[3]), 0.5 * (box[1] + box[4]))
            lip, full, floor, end = TUBE_Z
            out += _round_walls(at, (TUBE_BORE_R, TUBE_BORE_R), (36.7, TUBE_R), (lip, full), 8) + _round_walls(at, (TUBE_BORE_R, TUBE_BORE_R), (TUBE_R, TUBE_R), (full, floor), 8)
            out.append(_disc(at, (TUBE_R, TUBE_R), (floor, end)))
        elif name == "panel":
            out += _arc_pieces(tris)
        elif name == "nozzle":
            at = (0.5 * (box[0] + box[3]), 0.5 * (box[1] + box[4]))
            engine = engine_of(*at)
            (floor, mouth), radii, lip_r, _ = throat_of(engine)
            sides = 8 if engine.startswith("engine_main") else 6
            grow = 1.0 / np.cos(np.pi / (2 * sides))
            out += _round_walls(at, radii, (lip_r * grow * 0.93, lip_r * grow), (floor, mouth), sides)
            out.append(tris[tris[..., 2].max(axis=1) < floor + 0.5].reshape(-1, 3))
        elif name in ("wheel", "collar"):
            ring, count = ((middle.OUTLINE, WHEEL_SECTORS) if name == "wheel" else (((220.0, 100.0), (245.0, 100.0)), 12))
            r0, r1, half = min(r for r, _ in ring), max(r for r, _ in ring), max(z for _, z in ring)
            out += _round_walls(middle.WHEEL_AT[:2], (r0, r0), (r1, r1), (middle.WHEEL_AT[2] - half, middle.WHEEL_AT[2] + half), count)
        elif name == "bay_rib":  # a ring as wide as its bay: one hull round it would shut the bay, and the bay's walls hold it
            continue
        elif name in ("tooth", "vane", "saddle"):  # each a block of its own
            faces = {"tooth": len(tris) // (2 * middle.TEETH), "vane": len(tris) // 4, "saddle": 12}[name]
            out += [tris[k : k + faces].reshape(-1, 3) for k in range(0, len(tris), faces)]
        else:
            out.append(tris.reshape(-1, 3))
    return [_outermost(p) for p in out]


# --- the modules -------------------------------------------------------------------------------------------------------------------
SMALL = {"bow": ("antenna", "antenna_foot", "probe", "pipe", "hall_rib"), "hangar": ("bay_band",), "truss": ("brace", "node", "post"), "vanes": ("shoe", "collar_beam")}
FITTED = "fittings"


def section_of(entry: dict) -> str:
    """The damage section a shell belongs to: the two main nozzles go with the engines of their side."""
    if entry["name"] == "nozzle":
        return "engine_r" if entry["box"][0] + entry["box"][3] > 0.0 else "engine_l"
    return entry["section"]


def key_of(entry: dict) -> str:
    """The module a shell is drawn in."""
    name, section = entry["name"], section_of(entry)
    side = section[-2:] if section.endswith(("_r", "_l")) else ""
    if name in SMALL.get(section, ()):
        return f"{FITTED}_{section}"
    if name in ("strut", "slat"):
        return f"{FITTED}_{name}s{side}"
    if name == "bay_rib":
        return "bays"
    group = {"hull": "hull_bow", "block": "blocks", "belly_tank": "belly_tanks", "tube": "tubes", "tube_band": f"{FITTED}_tubes", "dome": "dome", "bay_tube": "bays", "tank": "tanks", "panel": "panels",
             "main_tube": "truss", "longeron": "truss", "pod": "pods", "nozzle": "nozzles", "fin": "stern", "stern": "stern", "spar": "stern", "collar": "collar", "vane": "vanes", "saddle": "vanes"}[name]  # fmt: skip
    return group + side


@functools.lru_cache(maxsize=1)
def regions() -> dict[str, tuple[str, list[tuple[dict, np.ndarray]]]]:
    """Every module's section and its shells."""
    out: dict[str, tuple[str, list[tuple[dict, np.ndarray]]]] = {}
    made = [({"id": f"middle_{name}", "name": name, "section": "vanes", "box": [*p[..., :3].min(axis=(0, 1)), *p[..., :3].max(axis=(0, 1))]}, p) for name, p in (*middle.collar(), *middle.vanes())]
    for entry, soup in [*source.drawn(), *made]:
        out.setdefault(key_of(entry), (section_of(entry), []))[1].append((entry, soup))
    for name, p in middle.wheel():
        out.setdefault("wheel", ("wheel", []))[1].append(({"id": f"middle_{name}", "name": name, "section": "wheel", "box": [0.0] * 6}, p))
    return out


def modules(s: Style, points: Callable[[str], Sequence[cp.Hardpoint]]) -> list[cp.Module]:
    """Every module of the ship in its place and section; ``points`` gives the hardpoints a module carries."""
    out = []
    fitted = {"id": "bay_fittings", "name": "bay_fitting", "section": "hangar", "box": [0.0] * 6}
    fittings = {f"{FITTED}_bays": ("hangar", [(fitted, np.concatenate([p for _, p in bay_fittings()]))])}
    for key, (section, parts) in (*regions().items(), *fittings.items()):
        soup = np.concatenate([p for _, p in parts])
        if key == f"{FITTED}_bays":
            role = np.concatenate([np.full(len(p), name, dtype=object) for name, p in bay_fittings()])
        else:
            role = np.concatenate([roles_of(e, p) for e, p in parts])
        mesh = mesh_of(soup, role, s)
        names = {m.name: r for r in set(role) for m in (s.material(r),)}
        mesh = _charted(mesh, np.array([names[mesh.materials[k].name] for k in mesh.face_material], dtype=object))
        covered = not key.startswith(FITTED)
        shapes = tuple(h for k, p in enumerate(solids(key, parts)) if (h := _hull(f"{key}_{k}", p)) is not None) if covered else ()
        out.append(cp.Module(Part(key, mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), ""), shapes, tuple(points(key)), None, cp.LONE, 1.0, section,
                             cp.SKIN_FITTING if not covered else cp.SKIN_HULL, covered))  # fmt: skip
    return out


__all__ = ["BAYS", "BAY_IN", "BAY_Z", "CRAFT", "CRAFT_PER_BAY", "HALL_IN", "HALL_Z", "LANES", "LANE_RUN_M", "LENGTH_M", "MAIN", "OUTER", "PAINT", "STAND_X", "TEXEL_M", "axis_of", "bay_fittings",
           "bay_points", "engine_of", "in_bay", "in_hall", "in_octagon", "key_of", "modules", "regions", "retro_points", "roles_of", "section_of", "solids", "throat_of"]
