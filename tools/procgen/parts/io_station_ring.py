"""The turning ring of the transfer station at Io, 400 m across, with its spokes, their collar, and the six thrusters that keep it turning.

Its section, the spokes' and the thrusters' places are measured from the source model (``io_transfer_station_data/outline.json``). The model's ring is not
the same in front and at the back; this one mirrors its front, as decided for the game. Where the show's picture differs it is followed: thin round
spokes with small knobs instead of broad blades and cones, and forty openings along the inner edge.

The ring is drawn in four quarters, each with its spoke; they are cut where no thruster stands. All of it turns about the z axis, so nothing of the middle
may reach into it (``io_station_hub.py``).

A place on the outer face is given by ``s``, meters along the section from the front edge over the rim to the back edge, and an angle.
"""

from __future__ import annotations

import functools
import json
from pathlib import Path

import numpy as np

from ..core.seams import _keyed_hash
from ..styles import Style
from . import capital as cp
from . import capital_fittings as fittings
from .io_station_solids import AXIS, Heap, frame, on, out, unit

MODEL = json.loads((Path(__file__).parent / "io_transfer_station_data" / "outline.json").read_text(encoding="utf-8"))

# --- the section -------------------------------------------------------------------------------------------------------------------------
RIM_R = 200.0
EDGE_R, EDGE_Z = MODEL["ring"]["front_r"], -MODEL["ring"]["front_z"]  # the sharp edge between the face and the inner side
CREST_R, CREST_Z = MODEL["ring"]["crest"][0], -MODEL["ring"]["crest"][1]  # where the inner side is narrowest
FACE_ROWS = 8  # rows of faces from the edge to the rim
TURN = 3.0  # degrees: where the first quarter begins, clear of every thruster
QUARTERS = 4
CELLS = 40  # openings round the inner edge, front and back alike
CELL = 360.0 / CELLS
SPOKES_DEG = tuple(45.0 + 90.0 * k for k in range(QUARTERS))
OPEN_LONG, OPEN_FLAT, OPEN_HIGH, OPEN_DEEP = 8.4, 5.7, 4.3, 3.0  # an opening: half its length, half its straight edges, half its height, and its depth, m
LIP_M, FACE_M = 3.2, 15.5  # along the section: the bright edge ends, and the smooth band does

# --- the towers ---------------------------------------------------------------------------------------------------------------------------
TOWERS = 20
TOWER_DEG = 360.0 / TOWERS
# Each stands like an I across the face: a foot, a stem and a head, as (from s, to s, half length along the ring, height over the face), m.
FOOT, STEM, HEAD = (15.5, 21.0, 14.5, 1.6), (21.0, 31.0, 6.5, 2.8), (31.0, 38.5, 15.5, 4.6)
SMALL = 9  # blocks between two towers on each side
SEED = 298

# --- the thrusters, the spokes ------------------------------------------------------------------------------------------------------------
THRUSTERS_DEG = tuple(MODEL["fittings"]["deg"])
THRUSTER_Z = (MODEL["fittings"]["z"][0], MODEL["fittings"]["z"][1])
THRUSTER_R = (MODEL["fittings"]["out"][0] + 2.0, MODEL["fittings"]["out"][1])
NOZZLES_Z = (-17.0, -5.0)
NOZZLE_R = 2.6
SPOKE_R, KNOB_R = 1.6, 4.4
COLLAR = (40.5, 46.5, 2.5)  # inner and outer radius, and half its length: it runs in the gap of the middle's inner hoops
WORK_LIGHT = (0.86, 0.92, 1.0)


@functools.lru_cache(maxsize=1)
def _along() -> tuple[np.ndarray, np.ndarray]:
    """The section's half ellipse: how far along it lies each turn of its center, from the front edge (-90) to the back (90)."""
    t = np.radians(np.linspace(-90.0, 90.0, 721))
    r, z = EDGE_R + (RIM_R - EDGE_R) * np.cos(t), EDGE_Z * np.sin(t)
    step = np.sqrt(np.diff(r) ** 2 + np.diff(z) ** 2)
    return np.concatenate([[0.0], np.cumsum(step)]), t


WHOLE_M = float(_along()[0][-1])  # from the front edge over the rim to the back edge


def face(s: np.ndarray | float, degrees: np.ndarray | float, over_m: np.ndarray | float = 0.0) -> tuple[np.ndarray, np.ndarray]:
    """A place on the outer face, ``over_m`` above it, and the way out of the face there."""
    s, degrees, over_m = np.broadcast_arrays(np.asarray(s, dtype=float), np.asarray(degrees, dtype=float), np.asarray(over_m, dtype=float))
    along, turns = _along()
    t = np.interp(s, along, turns)
    a, b = RIM_R - EDGE_R, EDGE_Z
    n = unit(np.stack([np.cos(t) / a, np.sin(t) / b], axis=-1))
    r, z = EDGE_R + a * np.cos(t) + over_m * n[..., 0], b * np.sin(t) + over_m * n[..., 1]
    return on(r, degrees, z), out(degrees) * n[..., :1] + AXIS * n[..., 1:]


def chance(key: int, salt: int) -> float:
    """A share from 0 to 1 that is the same in every build."""
    return float(_keyed_hash(np.array([key * 7919 + 13], dtype=np.int64), SEED + salt)[0])


def _columns(cell: int) -> np.ndarray:
    """The angles a cell of the ring's grid is cut at, so that the openings' corners lie on it."""
    middle = TURN + (cell + 0.5) * CELL
    r = 0.5 * (EDGE_R + CREST_R)
    long, flat = np.degrees(OPEN_LONG / r), np.degrees(OPEN_FLAT / r)
    return middle + np.array([-0.5 * CELL, -long, -flat, 0.0, flat, long, 0.5 * CELL])


def _openings(heap: Heap, cell: int) -> None:
    """One cell of the inner side: an opening near the front edge and one near the back, with the wall round each and the dark room behind."""
    cols = _columns(cell)
    slant = np.sqrt((EDGE_R - CREST_R) ** 2 + (EDGE_Z - CREST_Z) ** 2)
    for side in (-1.0, 1.0):
        n2 = unit(np.array([-(EDGE_Z - CREST_Z), side * (EDGE_R - CREST_R)]))  # the way out of the slanting side: toward the axis and its own end

        def at(v: float, degrees: float, under: float = 0.0, side: float = side, n2: np.ndarray = n2) -> np.ndarray:
            share = v / slant
            r = CREST_R + share * (EDGE_R - CREST_R) - under * n2[0]
            return on(r, degrees, side * (CREST_Z + share * (EDGE_Z - CREST_Z)) - under * n2[1])

        def looks(degrees: float, n2: np.ndarray = n2) -> np.ndarray:
            return n2[0] * out(degrees) + n2[1] * AXIS

        mid = 0.5 * slant
        low, high = [mid, mid, mid - OPEN_HIGH, mid - OPEN_HIGH, mid - OPEN_HIGH, mid, mid], [mid, mid, mid + OPEN_HIGH, mid + OPEN_HIGH, mid + OPEN_HIGH, mid, mid]
        for k in range(6):
            a, b = cols[k], cols[k + 1]
            normals = np.array([looks(a), looks(b), looks(b), looks(a)])
            for quad in ((at(0.0, a), at(0.0, b), at(low[k + 1], b), at(low[k], a)), (at(high[k], a), at(high[k + 1], b), at(slant, b), at(slant, a))):
                q = np.array(quad)
                heap.add(np.array([q[[0, 1, 2]], q[[0, 2, 3]]]), np.array([normals[[0, 1, 2]], normals[[0, 2, 3]]]), "ring")
        ring = [(mid, cols[1]), (low[2], cols[2]), (low[3], cols[3]), (low[4], cols[4]), (mid, cols[5]), (high[4], cols[4]), (high[3], cols[3]), (high[2], cols[2])]
        middle = at(mid, cols[3])
        for (v0, a0), (v1, a1) in zip(ring, ring[1:] + ring[:1], strict=True):
            quad = np.array([at(v0, a0), at(v1, a1), at(v1, a1, OPEN_DEEP), at(v0, a0, OPEN_DEEP)])
            heap.flat(quad, "recess", middle - quad.mean(axis=0))
        heap.flat([at(v, a, OPEN_DEEP) for v, a in ring], "recess", looks(cols[3]))
        # A few windows burn at the back of the room.
        for k in range(3):
            if chance(cell * 16 + k + (8 if side > 0.0 else 0), 5) < 0.45:
                a = cols[3] + np.degrees((k - 1) * 3.4 / CREST_R)
                w = np.degrees(0.9 / CREST_R)
                heap.flat([at(mid + dv, a + da, OPEN_DEEP - 0.12) for dv, da in ((-0.7, -w), (-0.7, w), (0.7, w), (0.7, -w))], "window", looks(a))


def _blocked(degrees: float, half_deg: float) -> bool:
    """Whether a thruster stands over this stretch of the rim."""
    wide = np.degrees(0.5 * MODEL["fittings"]["wide"] / RIM_R)
    return any(abs((degrees - t + 180.0) % 360.0 - 180.0) < half_deg + wide for t in THRUSTERS_DEG)


def _slab(heap: Heap, degrees: float, span: tuple[float, float], half_m: float, over_m: float, role: str, side: float) -> None:
    """A low block on the outer face with sloping sides, over ``span`` along the section; ``side`` 1 lays it on the back half."""
    s0, s1 = span if side < 0.0 else (WHOLE_M - span[1], WHOLE_M - span[0])
    r = float(np.sqrt((face(0.5 * (s0 + s1), 0.0)[0][:2] ** 2).sum()))
    cols = [degrees + np.degrees(x / r) for x in (-half_m, 0.0, half_m)]
    slope = min(0.45 * over_m, 0.3 * half_m, 0.3 * (s1 - s0))
    inner = [degrees + np.degrees(x / r) for x in (-half_m + slope, 0.0, half_m - slope)]
    foot = [[face(s, a, -0.9)[0] for a in cols] for s in (s0, s1)]
    top = [[face(s, a, over_m)[0] for a in inner] for s in (s0 + slope, s1 - slope)]
    n = [[face(s, a)[1] for a in inner] for s in (s0 + slope, s1 - slope)]
    for k in range(2):
        q, w = np.array([top[0][k], top[0][k + 1], top[1][k + 1], top[1][k]]), np.array([n[0][k], n[0][k + 1], n[1][k + 1], n[1][k]])
        heap.add(np.array([q[[0, 1, 2]], q[[0, 2, 3]]]), np.array([w[[0, 1, 2]], w[[0, 2, 3]]]), role)
    middle = 0.25 * (foot[0][1] + foot[1][1] + top[0][1] + top[1][1])
    rim = [(0, 0), (0, 1), (0, 2), (1, 2), (1, 1), (1, 0)]
    for (i, j), (p, q) in zip(rim, rim[1:] + rim[:1], strict=True):
        quad = np.array([foot[i][j], foot[p][q], top[p][q], top[i][j]])
        heap.flat(quad, role, quad.mean(axis=0) - middle)


def _pane(heap: Heap, s: float, degrees: float, x_m: float, over_m: float, half: tuple[float, float], lit: bool) -> None:
    """A window ``x_m`` along the ring from an angle, ``over_m`` above the face."""
    p, n = face(s, degrees, over_m)
    r = float(np.sqrt((p[:2] ** 2).sum()))
    a = np.degrees(np.array([x_m - half[0], x_m + half[0]]) / r)
    quad = [face(s + ds, degrees + a[k], over_m)[0] for ds, k in ((-half[1], 0), (-half[1], 1), (half[1], 1), (half[1], 0))]
    heap.flat(quad, "window" if lit else "window_dark", n)


def _tower(heap: Heap, index: int, degrees: float, side: float) -> None:
    """One tower with the model's checkered windows on its foot, its stem and its head."""
    whole = lambda s: s if side < 0.0 else WHOLE_M - s  # noqa: E731
    key = 2 * index + (1 if side > 0.0 else 0)
    for part, (s0, s1, half_m, over) in enumerate((FOOT, STEM, HEAD)):
        if part == 2 and _blocked(degrees, np.degrees(half_m / RIM_R)):
            continue
        over = over * (0.85 + 0.3 * chance(key * 8 + part, 3))
        _slab(heap, degrees, (s0, s1), half_m, over, "tower", side)
        rows, columns = ((3, 3) if part == 1 else (2, 8))
        for row in range(rows):
            for column in range(columns):
                if (row + column) % 2:
                    continue
                s = s0 + (s1 - s0) * (row + 1.0) / (rows + 1.0)
                x = (column - 0.5 * (columns - 1)) * (3.1 if part != 1 else 3.4)
                group = chance(key * 8 + part, 11) < 0.35  # the lit windows stand in loose groups
                _pane(heap, whole(s), degrees, x, over + 0.14, (0.95, 0.6), group and chance(key * 512 + part * 64 + row * 8 + column, 7) < 0.65)


def _between(heap: Heap, index: int, degrees: float, side: float) -> None:
    """Small blocks of uneven height between two towers, and a row of windows at the towers' feet."""
    key = 2 * index + (1 if side > 0.0 else 0)
    for k in range(SMALL):
        a = degrees + TOWER_DEG * (0.5 + 0.045 * (k - 0.5 * (SMALL - 1)) + 0.02 * (chance(key * 16 + k, 21) - 0.5))
        s0 = 17.0 + 17.0 * chance(key * 16 + k, 23)
        over = 0.7 + 2.0 * chance(key * 16 + k, 29)
        if not _blocked(a, 1.5):
            _slab(heap, a, (s0, min(s0 + 3.0 + 5.0 * chance(key * 16 + k, 31), 38.5)), 1.4 + 2.0 * chance(key * 16 + k, 37), over, "tower" if k % 2 else "ring_dark", side)
    for row, s in enumerate((7.4, 11.6)):
        for k in range(12):
            if chance(key * 64 + row * 16 + k // 4, 41) < 0.25 and chance(key * 64 + row * 16 + k, 43) < 0.65:
                _pane(heap, s if side < 0.0 else WHOLE_M - s, degrees + TOWER_DEG * (k + 0.5) / 12.0, 0.0, 0.12, (0.9, 0.45), True)


def quarter(index: int) -> Heap:
    """A quarter of the ring itself."""
    heap = Heap()
    start = TURN + 90.0 * index
    cells = range(index * CELLS // QUARTERS, (index + 1) * CELLS // QUARTERS)
    angles = np.unique(np.round(np.concatenate([_columns(c) for c in cells]), 9))
    # The outer face, from the front edge over the rim to the back: a bright edge, a smooth band, the towers' darker floor, a trench on the rim.
    cuts = [0.0, LIP_M, 9.3, FACE_M, 22.0, 28.5, 35.0, 39.5]
    along = np.array([*cuts, *(WHOLE_M - c for c in cuts[::-1])])
    bands = ["ring_edge", "ring", "ring", "ring_dark", "ring_dark", "ring_dark", "ring_dark"]
    rows = [face(s, angles) for s in along]
    heap._sheet(np.stack([p for p, _ in rows]), np.stack([n for _, n in rows]), np.array([[b] for b in [*bands, "trench", *bands[::-1]]], dtype=object).repeat(len(angles) - 1, axis=1))
    # The inner side: a plain band between the rows of openings, with a low rail along each edge.
    rail = [(CREST_R, 0.0), (CREST_R - 0.5, 0.0), (CREST_R - 0.5, 1.0), (CREST_R, 1.0)]
    side = [(CREST_R, -CREST_Z), *((r, z - 6.6) for r, z in rail), *((r, z + 5.6) for r, z in rail), (CREST_R, CREST_Z)]
    heap.turned(side, ["ring", *["ring_edge"] * 3, "ring_inside", *["ring_edge"] * 3, "ring"], angles)
    for c in cells:
        _openings(heap, c)
    for t in range(index * TOWERS // QUARTERS, (index + 1) * TOWERS // QUARTERS):
        for side in (-1.0, 1.0):
            _tower(heap, t, TURN + t * TOWER_DEG + 5.0, side)
            _between(heap, t, TURN + t * TOWER_DEG + 5.0, side)
    half = [(0.0, 0.0), (9.0, 0.2), (20.0, 1.4), (33.0, 2.4)]  # along the section, and how far over the face: half as high as the towers
    outer = [face(s, 0.0, over)[0] for s, over in (*half, (0.5 * WHOLE_M, 0.6), *((WHOLE_M - s, over) for s, over in half[::-1]))]
    heap.solid_sectors([(CREST_R, CREST_Z), (CREST_R, -CREST_Z), *((p[0], p[2]) for p in outer)], start, start + 90.0, 9)
    return heap


def spoke(index: int) -> Heap:
    """A spoke from the collar to the ring, its knob there, and the collar's quarter it stands on."""
    heap = Heap()
    a = SPOKES_DEG[index]
    axes = frame(a)
    foot, tip = on(COLLAR[1] - 0.8, a, 0.0), on(CREST_R + 0.4, a, 0.0)
    heap.bar(foot, tip, SPOKE_R, "spoke", 10, caps=False)
    heap.lathe(tip - 12.0 * axes[0], axes[0], [(0.0, SPOKE_R, "spoke"), (4.0, 2.4, "knob"), (6.4, KNOB_R, "knob"), (12.0, KNOB_R + 0.9, "knob")], 12, smooth=True)
    for r in (72.0, 104.0, 134.0):  # sleeves where the lift's stages meet
        heap.lathe(on(r - 1.4, a, 0.0), axes[0], [(0.0, SPOKE_R, "knob"), (0.0, SPOKE_R + 0.6, "knob"), (2.8, SPOKE_R + 0.6, "knob"), (2.8, SPOKE_R, "knob")], 10)
    inner, outer, half = COLLAR
    angles = np.linspace(TURN + 90.0 * index, TURN + 90.0 * (index + 1), 17)
    heap.turned([(outer, half), (outer, -half), (inner, -half), (inner, half), (outer, half)], ["spoke", "machine", "machine", "machine"], angles)
    heap.block(on(outer + 0.6, a, 0.0), np.array([axes[1], axes[2], axes[0]]), (4.2, half - 0.3, 1.6), "spoke", 0.8)
    heap.solid_bar(on(COLLAR[1], a, 0.0), on(CREST_R - 6.0, a, 0.0), SPOKE_R)
    heap.solid_bar(on(CREST_R - 5.0, a, 0.0), on(CREST_R + 2.0, a, 0.0), KNOB_R)
    heap.solid_sectors([(inner, -half), (outer, -half), (outer, half), (inner, half)], angles[0], angles[-1], 3)
    return heap


def thruster(index: int) -> Heap:
    """One of the six thrusters outside the rim: a white head with its work light in front, a dark body with nozzles to both sides, a long pale cowl."""
    heap = Heap()
    a = THRUSTERS_DEG[index]
    axes = frame(a)
    up = np.array([axes[1], axes[2], axes[0]])  # along the ring, aft, and out as its up
    z0, z1 = THRUSTER_Z
    r0, r1 = THRUSTER_R
    place = lambda x, r, z: axes[1] * x + axes[0] * r + AXIS * z  # noqa: E731
    # The foot on the rim, with a strut to the face before and behind it.
    heap.block(place(0.0, 197.0, 0.0), up, (5.2, 10.5, 6.0), "machine", 0.8, bottom=False)
    for side in (-1.0, 1.0):
        for x in (-3.4, 3.4):
            heap.bar(place(x, 186.5, side * 15.0), place(x, r0 + 3.0, side * 20.0), 0.7, "spoke", 6)
    # The body, and the boxes with the nozzles beside it.
    heap.block(place(0.0, r0 + 5.0, 0.5 * (z0 + z1) - 1.0), up, (5.0, 39.0, 5.0), "machine", 1.0)
    for side in (-1.0, 1.0):
        heap.block(place(side * 7.6, r0 + 4.4, -11.0), up, (3.6, 17.0, 3.4), "tower", 0.9)
        heap.block(place(side * 6.0, r0 + 4.0, 17.0), up, (2.6, 9.0, 2.6), "ring_dark", 0.6)
        for z in NOZZLES_Z:
            at = place(side * 10.6, r0 + 4.4, z - 4.0)
            heap.lathe(at, side * axes[1], [(0.0, 1.5, "nozzle"), (2.6, NOZZLE_R, "nozzle"), (2.6, NOZZLE_R - 0.4, "nozzle"), (0.5, 0.9, "nozzle_throat"), (0.5, 0.0, "nozzle_throat")], 12)
        heap.bar(place(side * 4.0, r0 + 9.6, -24.0), place(side * 4.0, r0 + 9.6, 34.0), 0.5, "spoke", 6)
    # The head: white, beveled, with a lamp in its face.
    head = [np.array([place(x, r, z) for x, r in ring]) for z, ring in (
        (z0, ((-5.6, r0 + 3.0), (5.6, r0 + 3.0), (5.6, r0 + 12.4), (-5.6, r0 + 12.4))),
        (z0 + 3.0, ((-7.4, r0 + 1.6), (7.4, r0 + 1.6), (7.4, r0 + 14.0), (-7.4, r0 + 14.0))),
        (z0 + 15.0, ((-7.4, r0 + 1.6), (7.4, r0 + 1.6), (7.4, r0 + 14.0), (-7.4, r0 + 14.0))),
        (z0 + 18.0, ((-6.0, r0 + 2.6), (6.0, r0 + 2.6), (6.0, r0 + 13.0), (-6.0, r0 + 13.0))))]  # fmt: skip
    heap.body(head, "thruster")
    heap.block(place(0.0, r0 + 7.6, z0 - 0.3), np.array([axes[1], axes[0], -AXIS]), (2.6, 1.7, 0.9), "machine", 0.3)
    heap.block(place(0.0, r0 + 7.6, z0 - 1.25), np.array([axes[1], axes[0], -AXIS]), (1.9, 1.1, 0.2), "work_lamp", 0.1)
    # The cowl: a blade that runs back over the body and thins to its end.
    blade = [np.array([place(-w, low, z), place(w, low, z), place(w, high, z), place(-w, high, z)]) for z, w, low, high in (
        (z0 + 16.0, 3.4, r0 + 8.6, r1), (z0 + 60.0, 3.0, r0 + 8.6, r1 - 1.2), (z1, 1.2, r0 + 8.8, r0 + 11.0))]  # fmt: skip
    heap.body(blade, "thruster_blade")
    heap.solid(np.concatenate(blade))
    heap.solid_box(place(0.0, 197.0, 0.0), up, (5.2, 10.5, 6.0))
    heap.solid_box(place(0.0, r0 + 5.8, 0.5 * (z0 + 18.0 + z1) - 2.0), up, (7.0, 0.5 * (z1 - z0 - 18.0) - 2.0, 6.0))
    heap.solid_box(place(0.0, r0 + 4.4, -11.0), up, (12.0, 17.0, 3.4))
    heap.solid(np.concatenate(head))
    word = f"thruster_{index + 1}"
    heap.points.append(fittings.tip_light(f"{word}_light", place(0.0, r0 + 7.6, z0 - 1.5), -AXIS, WORK_LIGHT, 3.4, 1.4))
    return heap


def quarter_of(degrees: float) -> int:
    """The quarter of the ring an angle lies in."""
    return int(((degrees - TURN) % 360.0) // 90.0)


def section_name(index: int) -> str:
    return f"ring_{index + 1}"


def modules(style: Style) -> list[cp.Module]:
    """The turning part, in the damage sections ``ring_1`` to ``ring_4``."""
    out_: list[cp.Module] = []
    for k in range(QUARTERS):
        out_.append(quarter(k).module(f"quarter_{k + 1}", section_name(k), style))
        out_.append(spoke(k).module(f"spoke_{k + 1}", section_name(k), style, cp.SKIN_FITTING))
    for k, a in enumerate(THRUSTERS_DEG):
        out_.append(thruster(k).module(f"thruster_{k + 1}", section_name(quarter_of(a)), style, cp.SKIN_FITTING))
    return out_


def swept(points: np.ndarray, room_m: float = 0.0) -> np.ndarray:
    """Which places the turning part passes through, ``room_m`` round it: the collar, the spokes' disk and the ring itself."""
    r, z = np.sqrt(points[:, 0] ** 2 + points[:, 1] ** 2), np.abs(points[:, 2])
    return ((r > COLLAR[0] - room_m) & (r < CREST_R + 1.0) & (z < COLLAR[2] + room_m)) | (r > CREST_R - 13.0 - room_m)


__all__ = ["CELLS", "COLLAR", "CREST_R", "MODEL", "QUARTERS", "RIM_R", "SPOKES_DEG", "SPOKE_R", "THRUSTERS_DEG", "TOWERS", "TURN", "chance", "face", "modules", "quarter", "quarter_of", "section_name", "spoke",
           "swept", "thruster"]  # fmt: skip
