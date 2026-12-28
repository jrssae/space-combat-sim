"""The Narn defense platform's gun house: two heavy lasers side by side and ten rockets round their roots at one end, sixteen missiles at the
other, and over them the crescent, a sensor that goes slowly round on a post of its own. All of it turns on the platform's post as one.

It is a model of its own (``capital_gun_rigs.py``). The drawing's frame has its origin on the pin the house tilts about: ``x`` ahead along the
barrels, ``y`` to port, ``z`` up, in the platform's unit. A round is drawn once and shown where each one lies (``ROUNDS``).
"""

from __future__ import annotations

import functools
from typing import Any

import numpy as np

from ..core import collision as col
from ..styles import Style
from . import capital as cp
from . import capital_gun_rigs as rigs
from . import grid_turret_kit as kit
from .centauri_primus_hull import mesh_of
from .narn_platform_hull import MOUNT, POST_TOP, UNIT_M, PlatformSolids, place
from .narn_station_solids import signed_volume

LASER, MISSILE, ROCKET = "narn_heavy_laser", "narn_tactical_missile", "narn_rocket"
HOUSE, RIG_ID, RIG_VERSION = "guns", "narn_defense_platform_guns", 1
AXIS_UP = 0.40  # the pin over the deck
PIN = tuple(float(v) for v in place((0.0, 0.0, AXIS_UP)))
TILT_DEG = (-8.0, 8.0)  # before the housings meet the deck; the body leans for the rest
TURN_DPS, LIFT_DPS = 15.0, 8.0
HALF_WIDE, HALF_HIGH = 0.36, 0.165  # the housings
FORE, AFT = (0.19, 0.74), (-0.19, -0.90)  # where the fore and the aft housing begin and end
BARREL_OUT, BARRELS = 0.192, ((1.0, 2.00), (-1.0, 2.67))  # the barrels' distance from the middle; each one's side and how far its muzzle lies ahead
RACK_X, HOLE_X = AFT[1] - 0.05, FORE[1] + 0.012  # the missiles' rack and the rockets' face
MISSILE_LONG, ROCKET_LONG = 0.80, 0.105
CREST_AT = (0.12, -0.20, 0.27)  # the crescent's axis and the height of its lower edge
CREST_HALF, CREST_HIGH = 2.38, 0.25
CREST_DEG_S = 3.0
PROUD, VEIN_HALF, RIM_LOW, RIM_HIGH = 0.004, 0.012, 0.020, 0.028  # the crescent's panes: how proud they stand, and the pale lines round them
# The pale lines across each half of the crescent, as shares of its length at the lower edge, the middle and the upper edge.
VEINS = ((0.050, 0.050, 0.050), (0.13, 0.10, 0.12), (0.185, 0.165, 0.21), (0.25, 0.215, 0.23), (0.315, 0.345, 0.29), (0.42, 0.37, 0.41), (0.505, 0.47, 0.45), (0.585, 0.575, 0.54), (0.66, 0.64, 0.625),
         (0.735, 0.76, 0.70), (0.80, 0.845, 0.80), (0.90, 0.905, 0.90), (0.965, 0.965, 0.965))  # fmt: skip


def _bar(s: PlatformSolids, x0: float, x1: float, wide: float, high: float, cut: float, role: str, shrink: float = 1.0) -> None:
    """A box along the barrels with its long edges cut off."""
    cross = [(-wide + cut, high), (wide - cut, high), (wide, high - 0.8 * cut), (wide, -high + cut), (wide - 1.3 * cut, -high), (-wide + 1.3 * cut, -high), (-wide, -high + cut), (-wide, high - 0.8 * cut)]
    s.loft([[(x0, y, z) for y, z in cross], [(x1, shrink * y, shrink * z) for y, z in cross]], role)


def _writing(s: PlatformSolids, middle: float, high: float, seed: int) -> None:
    """Two lines of red Narn letters on a housing's roof: each a few straight strokes."""
    rng = np.random.default_rng(seed)
    for row in (0.0, 0.075):
        for k in range(6):
            x = middle + 0.062 * (k - 2.5)
            y = 0.10 + row
            strokes = [((0.0, 0.0), (0.004, 0.024)), ((0.018, 0.012), (0.016, 0.004)), ((0.018, -0.014), (0.016, 0.004)), ((0.034, 0.0), (0.004, 0.024))]
            kept = rng.permutation(4)[: 2 + int(rng.integers(0, 2))]
            for order, j in enumerate(sorted(int(v) for v in kept)):
                (dx, dy), (hx, hy) = strokes[j]
                s.box((x + dx, y + dy, high + 0.0006 * order), (hx, hy, 0.003), "script")


@functools.lru_cache(maxsize=1)
def house() -> PlatformSolids:
    """What turns and tilts, but for the crescent and the rounds."""
    s = PlatformSolids()
    _bar(s, 0.19, -0.19, 0.25, 0.13, 0.05, "steel")
    for x in (0.09, -0.09):
        s.box((x, 0.0, 0.128), (0.050, 0.17, 0.022), "red")
    for side in (1.0, -1.0):
        s.box((0.0, 0.246 * side, -0.02), (0.13, 0.030, 0.07), "red")
    for x0, x1, seed in ((*FORE, 3), (*AFT, 4)):
        _bar(s, x0, x1, HALF_WIDE, HALF_HIGH, 0.075, "red")
        s.paint_last(lambda p: np.where(p[:, 2] > HALF_HIGH - 0.055, "stone", np.where(np.isclose(p[:, 2], -HALF_HIGH, atol=1e-3), "red_dark", "red")))
        out = 1.0 if x1 > x0 else -1.0
        _bar(s, x1 - 0.004 * out, x1 + 0.05 * out, 0.98 * HALF_WIDE, 0.97 * HALF_HIGH, 0.075, "steel", 0.95)
        middle = 0.5 * (x0 + x1)
        for side in (1.0, -1.0):  # plates along the flanks
            for k in range(2):
                a, b = np.linspace(x0 + 0.03 * out, x1 - 0.03 * out, 3)[k : k + 2]
                s.box((0.5 * (a + b), side * HALF_WIDE, 0.008), (0.5 * abs(b - a) - 0.008, 0.007, 0.060), "red_dark" if (k + (side > 0)) % 2 else "red")
        for k in range(3):  # roof plates, away from the writing
            s.box((middle + 0.17 * (k - 1), -0.10, HALF_HIGH), (0.075, 0.15, 0.005), "stone")
        _writing(s, middle, HALF_HIGH + 0.002, seed)
    _bar(s, FORE[1] + 0.049, HOLE_X + 0.040, 0.84 * HALF_WIDE, 0.82 * HALF_HIGH, 0.062, "bore")
    _bar(s, RACK_X + 0.001, RACK_X - 0.004, 0.86 * HALF_WIDE, 0.84 * HALF_HIGH, 0.062, "bore")
    for side, muzzle in BARRELS:
        _barrel(s, side * BARREL_OUT, muzzle)
    for i in range(3):  # three red clamps over both barrels
        s.box((1.42 + 0.105 * i, 0.0, 0.0), (0.012, BARREL_OUT + 0.118, 0.110), "script")
    s.box((1.10, 0.0, 0.0), (0.10, 0.13, 0.05), "script")
    s.lathe([(0.10, 0.10), (0.10, 0.20), (0.080, 0.215), (0.080, CREST_AT[2] - 0.045)], "post", 16, (CREST_AT[0], CREST_AT[1], 0.0))
    return s


def _barrel(s: PlatformSolids, y: float, muzzle: float) -> None:
    """One laser: a stepped tube with a thick ribbed muzzle part, a dark bore, and a red strip along its top."""
    r, x0 = 0.088, FORE[1]
    long = muzzle - x0
    at = (x0, y, 0.0)
    s.lathe([(1.12 * r, 0.0), (1.12 * r, 0.16), (0.92 * r, 0.20), (0.92 * r, 0.42 * long), (1.05 * r, 0.44 * long), (1.05 * r, 0.62 * long), (1.32 * r, 0.66 * long), (1.42 * r, 0.74 * long),
             (1.30 * r, 0.88 * long), (0.98 * r, 0.985 * long), (0.80 * r, long)], "barrel", 24, at, (1.0, 0.0, 0.0))  # fmt: skip
    s.lathe([(0.50 * r, long - 0.02), (0.50 * r, long + 0.003)], "bore", 16, at, (1.0, 0.0, 0.0))
    for i in range(10):
        q = 2.0 * np.pi * (i + 0.5) / 10
        out = np.array([0.0, np.cos(q), np.sin(q)])
        s.beam(np.array([x0 + 0.68 * long, y, 0.0]) + 1.38 * r * out, np.array([x0 + 0.93 * long, y, 0.0]) + 1.17 * r * out, 0.020, 0.035, out, "rib")
    for k in (0.10, 0.50, 0.58):
        s.lathe([(1.20 * r, -0.010), (1.20 * r, 0.010)], "rib", 24, (x0 + k * long, y, 0.0), (1.0, 0.0, 0.0))
    s.box((x0 + 0.27 * long, y, 0.080), (0.115 * long, 0.028, 0.022), "script")


# --- the crescent -------------------------------------------------------------------------------------------------------------------
def _fullness(x: np.ndarray | float) -> np.ndarray:
    return np.clip(1.0 - (np.asarray(x, dtype=float) / CREST_HALF) ** 2, 0.0, 1.0) ** 0.85


def _crest_at(x: float, t: float, side: float, out: float = 0.0) -> np.ndarray:
    """A place on the crescent's face to one ``side``: ``x`` along it, ``t`` from its lower edge (0) over its middle to its upper (1), and
    ``out`` proud of it. Its own frame: the axis it goes round, z from the pin."""
    full = float(_fullness(x))
    low = CREST_AT[2] + 0.05 * (1.0 - full)
    high = low + 0.05 + CREST_HIGH * full
    thick = (0.045 + 0.045 * full) * float(np.interp(t, (0.0, 0.5, 1.0), (0.6, 1.0, 0.7)))
    return np.array([x, side * (thick + out), low + (high - low) * t])


def _pane(s: PlatformSolids, near: np.ndarray, far: np.ndarray, side: float, role: str) -> None:
    """One field of the crescent between two bent lines, ``(x, t)`` from its lower to its upper edge, as a thin closed pane on its face."""
    rows = [np.array([[_crest_at(x, t, side, out) for x, t in line] for line in (near, far)]) for out in (-0.012, PROUD)]
    tris: list[np.ndarray] = []

    def quad(a: np.ndarray, b: np.ndarray, c: np.ndarray, d: np.ndarray) -> None:
        tris.extend([np.stack([a, b, c]), np.stack([a, c, d])])

    n = len(near)
    for k in range(n - 1):
        for deep, turned in ((1, False), (0, True)):
            p = rows[deep]
            corners = [p[0][k], p[1][k], p[1][k + 1], p[0][k + 1]]
            quad(*(corners[::-1] if turned else corners))
        for line, turned in ((0, True), (1, False)):
            corners = [rows[0][line][k], rows[0][line][k + 1], rows[1][line][k + 1], rows[1][line][k]]
            quad(*(corners[::-1] if turned else corners))
    for k, turned in ((0, False), (n - 1, True)):
        corners = [rows[0][0][k], rows[0][1][k], rows[1][1][k], rows[1][0][k]]
        quad(*(corners[::-1] if turned else corners))
    out = np.array(tris)
    s.closed(out if signed_volume(place(out)) > 0.0 else out[:, ::-1], role)  # one drawing for both faces and both halves


@functools.lru_cache(maxsize=1)
def crest() -> PlatformSolids:
    """The crescent about its own axis: a pale blade with red and black panes between bent pale lines, its gray rim, the foot it stands on,
    and the lamp to either side."""
    s = PlatformSolids()
    xs = np.linspace(-CREST_HALF, CREST_HALF, 41)
    s.loft([[_crest_at(x, t, side) for side, t in ((-1.0, 0.0), (1.0, 0.0), (1.0, 0.5), (1.0, 1.0), (-1.0, 1.0), (-1.0, 0.5))] for x in xs], "vein", 40.0)
    rim = []
    for x in xs * 0.997:  # its ends within the blade's
        upper, wide = _crest_at(x, 1.0, 1.0), 0.95 * (0.045 + 0.045 * float(_fullness(x)))
        rim.append([(x, -wide, upper[2] - 0.012), (x, wide, upper[2] - 0.012), (x, wide, upper[2] + 0.022), (x, -wide, upper[2] + 0.022)])
    s.loft(rim, "rim", 40.0)
    for half in (1.0, -1.0):
        for side in (1.0, -1.0):
            for k, (a, b) in enumerate(zip(VEINS, VEINS[1:], strict=False)):
                lines = []
                for line, way in ((a, 1.0), (b, -1.0)):
                    bend = 0.016 * np.sin(40.0 * line[0]) if half < 0.0 and 0.06 < line[0] < 0.95 else 0.0  # the two halves are not twins
                    points = []
                    for share, t in zip(line, (0.0, 0.5, 1.0), strict=True):
                        x = half * ((share + bend) * CREST_HALF + way * VEIN_HALF)
                        full = float(_fullness(x))
                        high = 0.05 + CREST_HIGH * full
                        points.append((x, float(np.clip(t, RIM_LOW / high, 1.0 - RIM_HIGH / high))))
                    lines.append(np.array(points))
                _pane(s, lines[0], lines[1], side, "red" if k % 2 == 0 else "black")
    foot = [(1.0, -0.045), (1.0, 0.19), (0.80, 0.355)]
    s.loft([[(0.115 * k * x, 0.125 * y, CREST_AT[2] + z) for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))] for k, z in foot], "rim")
    for side in (1.0, -1.0):
        s.lathe([(0.080, 0.0), (0.080, 0.018), (0.062, 0.030)], "rim", 16, (0.0, 0.118 * side, CREST_AT[2] + 0.12), (0.0, side, 0.0))
        s.lathe([(0.060, 0.010), (0.056, 0.038), (0.030, 0.052)], "lamp", 16, (0.0, 0.118 * side, CREST_AT[2] + 0.12), (0.0, side, 0.0))
    return s


# --- the rounds ---------------------------------------------------------------------------------------------------------------------
def missile_places() -> list[tuple[float, float, float]]:
    """Where the sixteen missiles' tails lie in the rack, in the order they are fired: the outer ones first, side about side."""
    cells = [(i, j) for i in range(4) for j in range(4)]
    cells.sort(key=lambda c: (-(abs(c[0] - 1.5) + abs(c[1] - 1.5)), (c[0] + c[1]) % 2, c))
    return [(RACK_X + 0.12 - 0.035 * ((3 * i + 2 * j) % 4), 0.135 * (i - 1.5), 0.080 * (j - 1.5)) for i, j in cells]


def rocket_places() -> list[tuple[float, float, float]]:
    """Where the ten rockets' tails lie: six between the barrels, and two outside each, side about side."""
    outer = [(side * 0.300, z) for z in (0.045, -0.045) for side in (1.0, -1.0)]
    inner = [(side * 0.040, z) for z in (0.090, 0.0, -0.090) for side in (1.0, -1.0)]
    return [(HOLE_X + 0.030, y, z) for y, z in outer + inner]


@functools.lru_cache(maxsize=1)
def missile() -> PlatformSolids:
    """One missile, its tail at the origin, pointing astern."""
    s = PlatformSolids()
    long, r = MISSILE_LONG, 0.027
    bands = ((0.62, 0.67, "black"), (0.69, 0.75, "band"), (0.80, 0.84, "band"), (0.87, 0.90, "band"))
    marks = sorted({0.0, 1.0, *(v for a, b, _ in bands for v in (a, b))})
    profile = [(r if m < 0.9 else float(np.interp(m, (0.9, 0.95, 1.0), (r, 0.62 * r, 0.004))), m * long) for m in sorted({*marks, 0.95})]
    s.lathe(profile, "missile", 10, (0.0, 0.0, 0.0), (-1.0, 0.0, 0.0))

    def coat(p: np.ndarray) -> np.ndarray:
        out = np.full(len(p), "missile", dtype=object)
        for a, b, role in bands:
            out[(-p[:, 0] > a * long) & (-p[:, 0] < b * long)] = role
        return out

    s.paint_last(coat)
    return s


@functools.lru_cache(maxsize=1)
def rocket() -> PlatformSolids:
    """One rocket's round red end, its tail at the origin, pointing ahead."""
    s = PlatformSolids()
    s.lathe([(0.037, 0.0), (0.037, 0.05), (0.024, 0.09), (0.004, ROCKET_LONG)], "missile", 12, (0.0, 0.0, 0.0), (1.0, 0.0, 0.0))
    return s


def _meters(at: list[tuple[float, float, float]]) -> list[list[float]]:
    return [[round(float(v), 3) for v in place(p)] for p in at]


def rounds() -> list[dict[str, Any]]:
    """The rounds the model shows, by weapon: the node that draws one, the way it leaves, and where each lies in the tilting frame."""
    return [{"weapon": MISSILE, "node": "missile", "way": [0.0, 0.0, 1.0], "places": _meters(missile_places())},
            {"weapon": ROCKET, "node": "rocket", "way": [0.0, 0.0, -1.0], "places": _meters(rocket_places())}]  # fmt: skip


# --- the model ----------------------------------------------------------------------------------------------------------------------
def muzzles() -> tuple[tuple[float, float, float], ...]:
    """The two lasers' muzzles in the tilting frame, meters."""
    return tuple(tuple(float(v) for v in place((ahead, side * BARREL_OUT, 0.0))) for side, ahead in BARRELS)  # type: ignore[misc]


def neck() -> PlatformSolids:
    """What only turns: the bearing in the top of the post."""
    s = PlatformSolids()
    s.lathe([(0.205, POST_TOP - 0.03), (0.205, POST_TOP + 0.02), (0.18, AXIS_UP - 0.05)], "steel", 28)
    return s


def rig(style: Style) -> kit.Rig:
    """The gun house's model."""

    def mesh(s: PlatformSolids, at: tuple[float, ...] = (0.0, 0.0, 0.0)):  # noqa: ANN202
        return mesh_of(np.concatenate(s.soup), np.concatenate(s.roles), style).transformed(np.eye(3), at)

    crest_pin = tuple(float(a + b) for a, b in zip(PIN, place((CREST_AT[0], CREST_AT[1], 0.0)), strict=True))
    nodes = (
        kit.Node(kit.YAW, (("neck", mesh(neck())),)),
        kit.Node(kit.PITCH, (("house", mesh(house(), PIN)),), kit.YAW, PIN),
        kit.Node("crest", (("crest", mesh(crest(), crest_pin)),), kit.PITCH, crest_pin, {"kind": "spin", "deg_s": CREST_DEG_S}),
        kit.Node("missile", (("missile", mesh(missile(), PIN)),), kit.PITCH, PIN, {"kind": "rounds"}),
        kit.Node("rocket", (("rocket", mesh(rocket(), PIN)),), kit.PITCH, PIN, {"kind": "rounds"}),
    )
    return kit.Rig(RIG_ID, RIG_VERSION, nodes, PIN, muzzles(), volley=1, deploy_s=0.0, traverse_deg=180.0, arc_deg=360.0, muzzle_radius_m=0.044 * UNIT_M, atlas_px=2048, panel_m=4.0,
                   extra={"min_elevation_deg": TILT_DEG[0], "max_elevation_deg": TILT_DEG[1], "rounds": rounds()})  # fmt: skip


def shapes() -> dict[str, tuple[col.Shape, ...]]:
    """The gun house's collision by piece: the housings, the barrels and the missiles with what tilts, and the crescent about its own axis."""

    def bar(name: str, x0: float, x1: float, wide: float, high: float, y: float = 0.0, cut: float = 0.0) -> col.Shape:
        cross = [(-wide + cut, high), (wide - cut, high), (wide, high - cut), (wide, -high + cut), (wide - cut, -high), (-wide + cut, -high), (-wide, -high + cut), (-wide, high - cut)]
        return col.hull(name, np.unique(np.round(place([(x, y + a, b) for x in (x0, x1) for a, b in cross]), 4), axis=0))

    tilting = [bar("joint", 0.19, -0.19, 0.27, 0.14, cut=0.05), bar("fore", FORE[0], FORE[1] + 0.05, HALF_WIDE, HALF_HIGH, cut=0.07), bar("aft", AFT[0], RACK_X, HALF_WIDE, HALF_HIGH, cut=0.07),
               bar("missiles", RACK_X, RACK_X - 0.66, 0.235, 0.15), bar("clamps", 1.40, 1.65, BARREL_OUT + 0.118, 0.110)]  # fmt: skip
    for side, muzzle in BARRELS:
        name = "port" if side > 0 else "starboard"
        thick = FORE[1] + 0.64 * (muzzle - FORE[1])
        tilting += [bar(f"barrel_{name}", FORE[1], thick, 0.095, 0.095, side * BARREL_OUT, 0.035), bar(f"muzzle_{name}", thick, muzzle - 0.05, 0.128, 0.128, side * BARREL_OUT, 0.045)]
    blade = []
    cuts = np.linspace(-CREST_HALF, CREST_HALF, 9)
    for k, (a, b) in enumerate(zip(cuts, cuts[1:], strict=False)):
        points = [_crest_at(x, t, side) for x in np.linspace(a, b, 4) for side in (1.0, -1.0) for t in (0.0, 0.5, 1.0)]
        blade.append(col.hull(f"blade_{k}", np.unique(np.round(place(points), 4), axis=0), strict=False))
    foot = [(x, y, CREST_AT[2] + z) for x in (-0.115, 0.115) for y in (-0.15, 0.15) for z in (-0.045, 0.355)]
    blade.append(col.hull("foot", place(foot)))
    return {rigs.TILTING: tuple(tilting), rigs.SPINNING: tuple(blade)}


def points() -> list[cp.Hardpoint]:
    """The gun house's seat on the post, and the weapons that ride on it: their places are the model's."""
    seat, ahead, astern, up = (*MOUNT, 0.0), (0.0, 0.0, -1.0), (0.0, 0.0, 1.0), (0.0, 1.0, 0.0)
    at = place(seat)
    arc = {"side": "round", "from_deg": -180.0, "to_deg": 180.0, "rest_deg": 0.0, "tilt_deg": list(TILT_DEG)}
    out = [cp.Hardpoint(HOUSE, cp.GUN_HOUSE, at, ahead, up, {"rig": RIG_ID, "rig_up": list(up), "arc": arc, "turn_dps": TURN_DPS, "lift_dps": LIFT_DPS})]
    for k, name in enumerate(("laser_port", "laser_starboard")):
        out.append(cp.Hardpoint(name, cp.BEAM, at + PIN + np.array(muzzles()[k]), ahead, up, {"weapon": LASER, "arc_deg": 180.0, "rides": HOUSE}))
    for name, weapon, way, cells in (("missiles", MISSILE, astern, missile_places()), ("rockets", ROCKET, ahead, rocket_places())):
        out.append(cp.Hardpoint(name, cp.MISSILE, at + PIN + place(cells[0]), way, up, {"weapon": weapon, "arc_deg": 180.0, "rides": HOUSE}))
    return out


__all__ = ["CREST_AT", "HOUSE", "LASER", "MISSILE", "PIN", "RIG_ID", "ROCKET", "TILT_DEG", "crest", "house", "missile", "missile_places", "muzzles", "neck", "points", "rig", "rocket", "rocket_places", "rounds", "shapes"]
