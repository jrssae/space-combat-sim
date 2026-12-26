"""The raider's cockpit interior, seen only from the pilot's eye: a heavy canopy of arched windows between thick struts, blackened and worn, a
dark crowded dash with round scopes in cyan and blue, and a dome of light standing over the target panel.

The windows stand where the hull has the ridge and the windscreen, which the game leaves out of the cockpit view. The rest is the shared
kit's (``ea_cockpit_kit.py``), drawn round the eye in cabin meters and shrunk by ``SCALE`` to fit inside the ridge; the screens and the lamp
row have the uniform places of every cockpit.
"""

from __future__ import annotations

import math
from collections.abc import Sequence

import numpy as np

from ..core.geometry import Mesh, unit
from . import ea_cockpit_kit as kit
from .cockpit import CockpitSpec, _Shell
from .ea_cockpit_kit import around, beam, bolts, face, keys, paint, rect, rings, wall
from .narn_frazi_cockpit import _inset, _Panel

SCALE = 0.5  # the hull's meters in a cabin meter
SPEC = CockpitSpec(floor_y=-1.15)
WALL_M, MULLION_DEG = 1.16, 36.0  # the windows' walls stand this far from the eye; the front one reaches this far to either side
CORNER = 1.0 / math.cos(math.radians(MULLION_DEG))  # how much farther a wall's corner is than its middle
HALF_M = WALL_M * math.tan(math.radians(MULLION_DEG))
WALL_TOP_Y, CEILING_Y, CEILING_IN_M = 0.80, 0.98, 0.62  # the walls' top edge; the ceiling, and how far from the eye it starts
BACK_Z = 0.70  # the bulkhead behind the pilot
CONSOLE_IN_M, CONSOLE_Y = 0.86, -0.86  # the side consoles' inner edge: its distance and height
FRONT_FOOT_Y, SIDE_FOOT_Y = -0.36, -0.66  # the walls' lower edges: the front one's hides behind the dash
FINE_M = 0.13  # the longest edge a face keeps, for the baked light
FRAME_M = 0.105  # a window's frame, from its opening out
# The arched windows on their walls: half width, lower edge, where the arch springs from, its crown.
FRONT_ARCH, SIDE_ARCH, ROOF_ARCH = (0.70, -0.215, 0.12, 0.68), (0.68, -0.50, 0.12, 0.66), (0.27, -0.42, -0.10, 0.16)
ARCH_STEPS = 7  # corners along half an arch
SCOPE_SIDES = 20
# The dome of light over the target panel: its middle, its half width and its height on the picture, 1080p pixels; how far behind the panel.
DOME_X, DOME_PX, DOME_BACK_M = 468.6, (118.0, 100.0), 0.17
LEDGE_Y = -188.0  # the dash's upper edge there
SHAPE_AT, SHAPE_RADIUS = 0.51, 0.50  # the target's shape in the dome: its middle's height and its reach, shares of the dome's height
LAMPS = (((0.0, 0.50, 0.30), (0.64, 0.68, 0.74), 0.80), ((0.0, 0.25, -1.1), (0.34, 0.42, 0.52), 1.1), ((1.1, 0.25, -0.25), (0.22, 0.26, 0.32), 0.8),
         ((-1.1, 0.25, -0.25), (0.22, 0.26, 0.32), 0.8), ((0.5, -0.22, -0.72), (0.02, 0.22, 0.30), 0.35), ((0.0, -0.62, -0.45), (0.02, 0.10, 0.18), 0.6))  # fmt: skip


def _arch(shape: tuple[float, float, float, float]) -> list[tuple[float, float]]:
    """An arched opening's corners, from the middle of its lower edge round by starboard."""
    half, foot, spring, crown = shape
    turns = [math.radians(90.0 * k / ARCH_STEPS) for k in range(1, ARCH_STEPS)]
    right = [(half, foot), (half, spring), *((half * math.cos(t), spring + (crown - spring) * math.sin(t)) for t in turns)]
    return [(0.0, foot), *right, (0.0, crown), *((-x, y) for x, y in reversed(right))]


def _window(panel: _Panel, shape: tuple[float, float, float, float], half: float, foot: float, top: float) -> None:
    """A wall with an arched window in it: the wall round the hole, and a deep frame in two steps, worn metal at its inner edge."""
    slate, charcoal, metal, dark = (paint(c) for c in ("slate", "charcoal", "metal", "dark"))
    outline = panel.outline(_arch(shape))
    hole = _inset(outline, panel.normal, -FRAME_M)
    count, middle = len(hole), len(hole) // 2
    for sign in (1, -1):
        low, high = panel.at(sign * half, foot), panel.at(sign * half, top)
        side = [hole[(sign * k) % count] for k in range(middle + 1)]  # from the lower edge's middle round to the crown
        panel.put([panel.at(0.0, foot), side[0], side[1], low], slate)
        panel.put([low, side[1], high], slate)
        for a, b in zip(side[1:], side[2:], strict=False):
            panel.put([a, b, high], slate)
        panel.put([side[-1], panel.at(0.0, top), high], slate)
    rings(panel, outline, ((FRAME_M + 0.002, 0.0, charcoal), (FRAME_M - 0.012, 0.046, charcoal), (0.058, 0.052, dark), (0.052, 0.038, dark), (0.046, 0.038, charcoal),
                           (0.040, 0.066, charcoal), (0.010, 0.060, metal), (0.0, -0.02, metal)))  # fmt: skip


def _strut(panel: _Panel, foot: tuple[float, float], head: tuple[float, float], width: float) -> None:
    """A thick strut across a window: a deep beam, a raised spine along it with a line of light, bolted at its ends."""
    charcoal, metal, dark = paint("charcoal"), paint("metal"), paint("dark")
    beam(panel, foot, head, width, 0.060, charcoal, dark, 0.018, -0.02)
    top = kit.lifted(panel, 0.060)
    a, b = np.array(foot), np.array(head)
    beam(top, tuple(a + 0.10 * (b - a)), tuple(a + 0.90 * (b - a)), 0.40 * width, 0.016, metal, dark, 0.006)
    beam(kit.lifted(top, 0.016), tuple(a + 0.16 * (b - a)), tuple(a + 0.62 * (b - a)), 0.07 * width, 0.003, paint("cyan"), dark, 0.001)
    bolts(top, [tuple(a + t * (b - a)) for t in (0.05, 0.95)], 0.012, 0.004, metal)


def _windows(s: _Shell) -> None:
    """The three walls with their windows, the struts across them, a round post down each corner, and the ceiling with its window."""
    slate, charcoal, metal, dark = (paint(c) for c in ("slate", "charcoal", "metal", "dark"))
    up = (0.0, 1.0, 0.0)
    front = wall(s, (0.0, 0.0, -WALL_M), (1.0, 0.0, 0.0), up, False)
    side = wall(s, around(2.0 * MULLION_DEG, WALL_M), around(2.0 * MULLION_DEG + 90.0, 1.0), up)
    _window(front, FRONT_ARCH, HALF_M, FRONT_FOOT_Y, WALL_TOP_Y)
    _window(side, SIDE_ARCH, HALF_M, SIDE_FOOT_Y, WALL_TOP_Y)
    for sign in (1.0, -1.0):
        _strut(front, (sign * 0.405, FRONT_ARCH[1] - 0.03), (sign * 0.325, 0.66), 0.088)
    _strut(side, (0.05, SIDE_ARCH[1] - 0.03), (-0.02, 0.68), 0.10)
    turns = np.radians(np.linspace(-90.0, 90.0, 9))
    for foot, yaw in ((FRONT_FOOT_Y - 0.3, MULLION_DEG), (SIDE_FOOT_Y, 3.0 * MULLION_DEG)):  # the posts between the windows, banded
        out, along = around(yaw, 1.0), around(yaw + 90.0, 1.0)
        middle = out * (WALL_M * CORNER - 0.010)
        for y0, y1, radius, material in ((foot, WALL_TOP_Y, 0.052, charcoal), (-0.16, -0.13, 0.060, metal), (0.16, 0.19, 0.060, metal), (0.48, 0.51, 0.060, metal)):
            line = [middle + radius * (math.sin(t) * along - math.cos(t) * out) for t in turns]
            for a, b in zip(line, line[1:], strict=False):
                s.both([a + [0.0, y0, 0.0], b + [0.0, y0, 0.0], b + [0.0, y1, 0.0], a + [0.0, y1, 0.0]], material)
            for y in (y0, y1):
                s.both([p + [0.0, y, 0.0] for p in line], material)
    # The cove from the walls' tops in to the ceiling, a thick rib up it from each post.
    ends = [(around(yaw, WALL_M * CORNER, WALL_TOP_Y), around(yaw, CEILING_IN_M * CORNER, CEILING_Y)) for yaw in (-MULLION_DEG, MULLION_DEG, 3.0 * MULLION_DEG)]
    ends.append((np.array([ends[2][0][0], WALL_TOP_Y, BACK_Z]), np.array([ends[2][1][0], CEILING_Y, BACK_Z])))
    for k, ((a, a_in), (b, b_in)) in enumerate(zip(ends, ends[1:], strict=False)):
        (s.poly if k == 0 else s.both)([a, b, b_in, a_in], slate)
    roof = wall(s, (0.0, CEILING_Y, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0), False)
    for (low, high), outward in ((ends[1], MULLION_DEG), (ends[2], 3.0 * MULLION_DEG)):
        across = 0.045 * around(outward + 90.0, 1.0)
        down = np.array([0.0, -0.05, 0.0]) - 0.02 * around(outward, 1.0)
        hub = np.array([0.66 * high[0], CEILING_Y, 0.66 * high[2]])
        for p, q in ((low, high), (high, hub)):
            s.both([p - across + down, p + across + down, q + across + down, q - across + down], charcoal)
            for edge in (across, -across):
                s.both([p + edge, p + edge + down, q + edge + down, q + edge], dark)
    corners = [(p[0], p[2]) for _, p in ends[1:]]
    outline = roof.outline([(x, -y) for x, y in _arch(tuple(ROOF_ARCH[k] if k == 0 else -ROOF_ARCH[k] for k in range(4)))])
    hole = [(p[0], p[2]) for p in _inset(outline, roof.normal, -FRAME_M)]
    half = len(hole) // 2
    for sign in (1.0, -1.0):  # the ceiling round its window
        ring = [hole[int(sign) * k % len(hole)] for k in range(half + 1)]
        (ahead, beside, behind) = ((sign * x, z) for x, z in corners)
        spokes = [(0.0, -CEILING_IN_M), ahead, *[beside] * (half - 2), behind]
        for k in range(half):
            corner_a, corner_b = spokes[k], spokes[k + 1]
            places = [ring[k], ring[k + 1], corner_b, corner_a] if corner_a != corner_b else [ring[k], ring[k + 1], corner_a]
            roof.put([roof.at(*p) for p in places], slate)
        roof.put([roof.at(*p) for p in (ring[half], (0.0, BACK_Z), behind)], slate)
    rings(roof, outline, ((FRAME_M + 0.002, 0.0, charcoal), (FRAME_M - 0.012, 0.040, charcoal), (0.035, 0.044, metal), (0.0, -0.02, metal)))


# --- the dash ----------------------------------------------------------------------------------------------------------------------
def _ring(panel: _Panel, x: float, y: float, rx: float, ry: float, count: int = SCOPE_SIDES) -> list[tuple[float, float]]:
    return [(x + rx * math.cos(2.0 * math.pi * k / count), y + ry * math.sin(2.0 * math.pi * k / count)) for k in range(count)]


def scope(panel: _Panel, x: float, y: float, r: float, kind: int, unit_m: float = 1.0) -> None:
    """A round scope: a thick metal collar with bolts round a dark face, on it range rings, a cross and a trace in cyan and blue. Places are
    the panel's; ``unit_m``: a place's length in meters, where the panel's places are pixels."""
    dark, metal, cyan, blue = (paint(c) for c in ("dark", "metal", "cyan", "blue"))
    rim = r * unit_m
    outline = panel.outline(_ring(panel, x, y, r, r))
    rings(panel, outline, ((0.30 * rim, 0.0, paint("charcoal")), (0.24 * rim, 0.22 * rim, metal), (0.07 * rim, 0.22 * rim, dark), (0.0, 0.05 * rim, dark)))
    for a in np.radians((45.0, 135.0, 225.0, 315.0)):
        u, v = x + 1.155 * r * math.cos(a), y + 1.155 * r * math.sin(a)
        panel.box(u - 0.05 * r, v - 0.05 * r, u + 0.05 * r, v + 0.05 * r, dark, dark, 0.20 * rim, 0.27 * rim, 0.02 * rim)
    base = 0.05 * rim
    panel.put(outline + base * panel.normal, dark)

    def circle(share: float, thick: float, material) -> None:  # noqa: ANN001
        lines = [panel.outline(_ring(panel, x, y, share * r + d * r, share * r + d * r)) + (base + 0.0015) * panel.normal for d in (-thick, thick)]
        for i in range(SCOPE_SIDES):
            j = (i + 1) % SCOPE_SIDES
            panel.put([lines[0][i], lines[0][j], lines[1][j], lines[1][i]], material)

    def flat(x0: float, y0: float, x1: float, y1: float, material, lift: float = 0.0025) -> None:  # noqa: ANN001
        face(panel, rect(x + x0 * r, y + y0 * r, x + x1 * r, y + y1 * r), material, base + lift)

    circle(0.90, 0.025, cyan)
    if kind == 0:  # a radar: rings, a cross, a sweep and blips
        circle(0.58, 0.015, blue)
        circle(0.28, 0.015, blue)
        flat(-0.86, -0.010, 0.86, 0.010, blue, 0.002)
        flat(-0.010, -0.86, 0.010, 0.86, blue, 0.002)
        face(panel, [(x, y), (x + 0.80 * r, y + 0.22 * r), (x + 0.66 * r, y + 0.50 * r)], cyan, base + 0.003)
        for u, v in ((-0.42, 0.36), (-0.20, -0.55), (0.34, -0.30)):
            flat(u - 0.05, v - 0.05, u + 0.05, v + 0.05, paint("white"))
    elif kind == 1:  # a gauge: ticks round it and a needle
        for k in range(9):
            a = math.radians(-30.0 + 30.0 * k)
            way, off = np.array([math.cos(a), math.sin(a)]), 0.03 * np.array([-math.sin(a), math.cos(a)])
            places = [np.array([x, y]) + r * p for p in (0.62 * way - off, 0.80 * way - off, 0.80 * way + off, 0.62 * way + off)]
            face(panel, [tuple(p) for p in places], paint("amber") if k < 2 else cyan, base + 0.0025)
        face(panel, [(x - 0.05 * r, y - 0.05 * r), (x + 0.05 * r, y - 0.05 * r), (x + 0.36 * r, y + 0.50 * r)], paint("white"), base + 0.003)
        flat(-0.30, -0.52, 0.30, -0.34, blue)
    else:  # an artificial horizon
        circle(0.52, 0.015, cyan)
        face(panel, [(x + 0.82 * r * math.cos(t), y + 0.82 * r * math.sin(t)) for t in np.radians(np.linspace(190.0, 350.0, 12))], blue, base + 0.001)
        flat(-0.80, -0.03, 0.80, 0.03, paint("white"))
        flat(-0.03, 0.10, 0.03, 0.46, cyan)


def _dome_place() -> tuple[np.ndarray, float, float]:
    """The dome's foot on the dash's top, clear of the target panel, its half width and its height, in cabin meters."""
    edge = kit.dash_panel(_Shell(), SPEC).at(DOME_X, LEDGE_Y)
    away = (DOME_BACK_M - edge[2]) / -edge[2]
    foot = edge * np.array([away, 1.0, away]) + np.array([0.0, 0.016, 0.0])
    px = float(-foot[2]) / SPEC.focal_px
    return foot, DOME_PX[0] * px, DOME_PX[1] * px


def _dome(s: _Shell) -> None:
    """The dome of light over the target panel: hoops and spokes of cyan thread over a projector's dark dish. The game holds the target's
    shape in it (:func:`target_dome`)."""
    cyan, blue = paint("cyan"), paint("blue")
    foot, wide, high = _dome_place()

    def at(turn: float, rise: float, grow: float = 1.0) -> np.ndarray:
        """A point of the dome: ``turn`` round it, ``rise`` from its foot (0) to its crown (90 degrees)."""
        out = grow * wide * math.cos(rise)
        return foot + np.array([out * math.cos(turn), grow * high * math.sin(rise), 0.55 * out * math.sin(turn)])

    def thread(points: Sequence[np.ndarray], thick: float, material) -> None:  # noqa: ANN001
        for a, b in zip(points, points[1:], strict=False):
            across = 0.5 * thick * unit(np.cross(b - a, a + b))
            s.poly([a - across, b - across, b + across, a + across], material)

    for k in range(6):
        turn = math.radians(30.0 * k + 15.0)
        thread([at(turn + (math.pi if r > 90.0 else 0.0), math.radians(180.0 - r if r > 90.0 else r)) for r in np.linspace(0.0, 180.0, 21)], 0.0026, cyan)
    for rise, thick, material in ((0.0, 0.007, cyan), (24.0, 0.0024, blue), (48.0, 0.0024, blue), (70.0, 0.0024, blue)):
        thread([at(math.radians(t), math.radians(rise)) for t in np.linspace(0.0, 360.0, 37)], thick, material)
    dish = [(1.16, -0.010, "charcoal"), (1.10, 0.016, "metal"), (1.03, 0.016, "dark"), (0.90, 0.002, "dark")]
    ovals = [[foot + np.array([g * wide * math.cos(t), y, 0.55 * g * wide * math.sin(t)]) for t in np.linspace(0.0, 2.0 * math.pi, 29)[:-1]] for g, y, _ in dish]
    for (low, top), (_, _, name) in zip(zip(ovals, ovals[1:], strict=False), dish, strict=False):
        for i in range(28):
            j = (i + 1) % 28
            s.poly([low[i], low[j], top[j], top[i]], paint(name))
    s.poly(ovals[-1], paint("dark"))


def _dash(s: _Shell) -> None:
    """The dash: a dark face crowded with scopes, gauges, keys and piping round the screens, and the housings the screens stand in."""
    charcoal, dark, metal, slate = (paint(c) for c in ("charcoal", "dark", "metal", "slate"))
    panel = kit.dash_panel(s, SPEC)
    px = float(-panel.at(465.0, -345.0)[2]) / SPEC.focal_px

    def foot(p: np.ndarray) -> np.ndarray:
        return np.array([p[0], SPEC.floor_y, p[2]])

    top = [panel.at(x, y) for x, y in ((150.0, -176.0), (690.0, -196.0), (740.0, -232.0), (1010.0, -300.0))]
    s.both([top[0], top[1], top[2], top[3], foot(top[3]), foot(top[0])], charcoal)
    s.poly([panel.at(-150.0, -176.0), panel.at(150.0, -176.0), foot(top[0]), foot(top[0] * [-1.0, 1.0, 1.0])], dark)  # behind the radar
    ledge = [p + np.array([0.0, 0.004, -0.34]) for p in top]  # the dash's top running ahead to the windows
    for k in range(3):
        s.both([top[k], top[k + 1], ledge[k + 1], ledge[k]], dark)
    beam(panel, (742.0, -240.0), (1000.0, -304.0), 0.016 / px, 0.014, metal, dark, 0.005)
    # Beyond each side screen a large scope and three smaller, and keys.
    scope(panel, 788.0, -338.0, 58.0, 0, px)
    scope(panel, 754.0, -478.0, 27.0, 2, px)
    scope(panel, 830.0, -474.0, 36.0, 1, px)
    scope(panel, 912.0, -372.0, 34.0, 1, px)
    keys(panel, 882.0, -522.0, 952.0, -432.0, 3, ("cb-", "-cc", "ab-", "c-b"), 0.006, 0.010)
    # Under the side screens a strip of keys between two seams of piping.
    keys(panel, 330.0, -562.0, 620.0, -536.0, 12, ("cc-bbw-ccba-",), 0.005, 0.009)
    for y in (-574.0, -583.0):
        beam(panel, (300.0, y), (640.0, y), 0.007 / px, 0.010, slate, dark, 0.003)
    kit.console(s, SPEC, False, "charcoal", "cyan")
    kit.radar_block(s, SPEC, False, metal, 0.014, 0.03)


# --- the sides and behind ----------------------------------------------------------------------------------------------------------
def _sides(s: _Shell) -> None:
    """The side consoles under the windows, each with a big scope, gauges, keys and a rest for the arm, and the walls behind them."""
    charcoal, dark, slate, metal = (paint(c) for c in ("charcoal", "dark", "slate", "metal"))
    out = [around(yaw, WALL_M * CORNER, SIDE_FOOT_Y) for yaw in (MULLION_DEG, 3.0 * MULLION_DEG)]
    inn = [around(yaw, CONSOLE_IN_M * CORNER, CONSOLE_Y) for yaw in (MULLION_DEG, 3.0 * MULLION_DEG)]
    out.append(np.array([out[1][0], SIDE_FOOT_Y, BACK_Z]))
    inn.append(np.array([inn[1][0], CONSOLE_Y, BACK_Z]))
    panels = []
    for k in range(2):
        a, b = inn[k], inn[k + 1]
        s.both([a, b, out[k + 1], out[k]], charcoal)
        s.both([a, b, np.array([b[0], SPEC.floor_y, b[2]]), np.array([a[0], SPEC.floor_y, a[2]])], dark)
        along = unit(b - a)
        up = unit((out[k] - a) - along * float((out[k] - a) @ along))
        panel = wall(s, a, along, up)
        panels.append((panel, float(np.linalg.norm(b - a)), float((out[k] - a) @ up)))
        panel.box(0.0, 0.0, panels[-1][1], 0.026, metal, dark, 0.0, 0.014, 0.006)  # a worn lip along the inner edge
    (ahead, long, deep), (beside, far, wide) = panels
    middle = 0.52 * deep
    scope(ahead, 0.40 * long, middle, 0.088, 0)
    scope(ahead, 0.60 * long, middle + 0.02, 0.050, 1)
    keys(ahead, 0.70 * long, 0.06, 0.96 * long, 0.80 * deep, 5, ("cb-cc", "-ccb-", "aw-cb", "cc-b-"))
    for y in (0.055, 0.075):
        beam(ahead, (0.10 * long, y), (0.67 * long, y), 0.010, 0.012, slate, dark, 0.003)
    scope(beside, 0.17, 0.5 * wide, 0.085, 2)
    beside.box(0.33, 0.06, far - 0.03, 0.86 * wide, paint("rustdark"), dark, 0.0, 0.042, 0.030)  # the rest
    corner = around(3.0 * MULLION_DEG, WALL_M * CORNER)
    aft = wall(s, (corner[0], 0.0, corner[2]), (0.0, 0.0, 1.0), (0.0, 1.0, 0.0))
    run = BACK_Z - corner[2]
    aft.put(aft.outline([(0.0, SIDE_FOOT_Y), (run, SIDE_FOOT_Y), (run, WALL_TOP_Y), (0.0, WALL_TOP_Y)]), slate)
    kit.vent(aft, 0.07, 0.18, run - 0.06, 0.62, 7, charcoal)
    keys(aft, 0.07, -0.16, run - 0.06, 0.08, 4, ("cb-c", "-cwb"))
    for y in (-0.30, -0.40, -0.52):
        beam(aft, (0.0, y), (run, y), 0.030, 0.026, metal, dark, 0.010)
    reach = 1.05 * WALL_M * CORNER
    s.poly([np.array([x, SPEC.floor_y, z]) for x, z in ((-reach, -1.3), (reach, -1.3), (reach, BACK_Z + 0.05), (-reach, BACK_Z + 0.05))], dark)


def _aft(s: _Shell) -> None:
    """Behind the pilot: the bulkhead with its ribs, a cabinet of lamps either side, piping, and the seat."""
    charcoal, dark, slate, metal = (paint(c) for c in ("charcoal", "dark", "slate", "metal"))
    edge = float(around(3.0 * MULLION_DEG, WALL_M * CORNER)[0])
    ceiling = float(around(3.0 * MULLION_DEG, CEILING_IN_M * CORNER)[0])
    back = wall(s, (0.0, 0.0, BACK_Z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), False)
    back.put(back.outline([(-edge, SPEC.floor_y), (edge, SPEC.floor_y), (edge, WALL_TOP_Y), (ceiling, CEILING_Y), (-ceiling, CEILING_Y), (-edge, WALL_TOP_Y)]), slate)
    half = wall(s, (0.0, 0.0, BACK_Z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0))
    for x in (0.36, 1.00):
        half.box(x - 0.03, SPEC.floor_y, x + 0.03, 0.78, charcoal, dark, 0.0, 0.05, 0.016)
    keys(half, 0.44, 0.16, 0.92, 0.50, 7, ("cb-c-cb", "-ccb-w-", "bb-cc-a", "c-cb-cc"))
    kit.vent(half, 0.44, -0.40, 0.92, 0.04, 6, charcoal)
    for y in (0.60, 0.67):
        beam(half, (0.0, y), (0.96, y), 0.034, 0.05, metal, dark, 0.012)
    kit.seat(s, (0.0, 0.0, BACK_Z - 0.16), 0.52)


def interior() -> Mesh:
    """The interior round the eye, in cabin meters."""
    s = _Shell()
    _windows(s)
    _dash(s)
    _dome(s)
    _sides(s)
    _aft(s)
    return s.mesh()


def lit(eye: Sequence[float] | np.ndarray) -> tuple[Mesh, np.ndarray]:
    """The interior where it stands in the hull, with its baked light."""
    return kit.lit(interior(), eye, SCALE, LAMPS, edge_m=FINE_M)


def screens(eye: Sequence[float] | np.ndarray) -> dict[str, dict]:
    """The dash's screens for the hardpoints."""
    return kit.screens(SPEC, eye, SCALE, False)


def target_dome(eye: Sequence[float] | np.ndarray) -> dict[str, object]:
    """The ball inside the dome that the target's shape fits in, for the hardpoints."""
    foot, _, high = _dome_place()
    center = foot + np.array([0.0, SHAPE_AT * high, 0.0])
    return {"center": np.asarray(eye, dtype=float) + SCALE * center, "radius_m": SCALE * SHAPE_RADIUS * high}


__all__ = ["SCALE", "SPEC", "interior", "lit", "screens", "target_dome"]
