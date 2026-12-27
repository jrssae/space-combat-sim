"""The Centauri blockade platform's body, drawn from four stills of the show (docs/assets-capital/ships/centauri_blockade_platform.md): a flat
mauve cap with a stern block, a dark eight-sided body under it with violet slits and a framed port ahead, an aerial, and long spikes below.
The guns on the turning ring round the cap are a model of their own (``centauri_platform_guns.py``).

The frame is ``centauri_platform_solids``' own: ring radii, ``x`` ahead, ``y`` to port, ``z`` up.
"""

from __future__ import annotations

import functools
from collections.abc import Callable, Sequence

import numpy as np

from ..styles import Style
from . import capital as cp
from .centauri_platform_solids import RING_M, Solids, turn
from .narn_station_solids import UNSEEN, shut_in

SEED = 8
ANTENNA_TOP = (-0.02, 0.0, 1.56)
BALL = (-1.25, 0.93, -0.55)  # the antenna ball on its boom, to port astern
SPIKES = (  # foot, tip and foot radius of the long spikes under the body
    ((0.91, 0.46, -1.24), (1.12, 0.36, -1.76), 0.040), ((0.95, -0.30, -1.24), (1.18, -0.34, -1.70), 0.036), ((0.49, 0.88, -1.18), (0.60, 1.08, -1.72), 0.036),
    ((-0.14, 0.90, -1.20), (-0.27, 1.32, -1.66), 0.036), ((-0.66, 0.72, -1.22), (-0.92, 0.97, -1.57), 0.036), ((0.45, -0.88, -1.18), (0.55, -1.10, -1.68), 0.036),
    ((-0.20, -0.90, -1.20), (-0.32, -1.28, -1.62), 0.036), ((-0.70, -0.60, -1.22), (-0.98, -0.85, -1.56), 0.036), ((-0.75, 0.0, -1.24), (-1.12, 0.0, -1.62), 0.036),
)  # fmt: skip
STERN_SPIKES = ((0.31, 0.36), (0.18, 0.42), (-0.30, 0.34), (-0.15, 0.38), (0.03, 0.30))  # y and length: they leave the block's lower edge and point down, under the guns' path
SKIRT = ((0.80, -0.47), (0.93, -0.33), (1.0, -0.27), (1.0, -0.14), (0.90, -0.07), (0.80, -0.05))  # the cap's skirt: share of its plan, height
SKIRT_ROLES = ("under", "under", "mauve", "mauve", "mauve")  # what each band between those is painted
OCTAGON = np.array([(1.02, 0.42), (0.86, 1.0), (-0.50, 1.06), (-1.10, 0.55), (-1.10, -0.55), (-0.50, -1.06), (0.86, -1.0), (1.02, -0.42)])
BODY = ((-1.29, 0.94, 0.93), (-1.24, 1.0, 0.98), (-0.86, 1.0, 1.02), (-0.60, 0.90, 0.66), (-0.42, 0.84, 0.56))  # height, and the octagon's length and width there
WAIST = 3  # which of those is the waist
BODY_CUT = -0.20  # x where the body's stern third begins, for its damage section
PORT_TOP, PORT_LOW = np.array([1.13, 0.0, -1.08]), np.array([1.31, 0.0, -1.36])


def skirt_reach(bearing: np.ndarray | float) -> np.ndarray:
    """The cap's plan: how far its skirt reaches at a bearing (radians, 0 ahead), a little longer ahead and cut flat astern."""
    c = np.cos(bearing)
    out = 1.20 + 0.17 * np.clip(c, 0.0, 1.0) ** 2
    back = 1.27 / np.maximum(-c, 0.05)
    return np.where(c < -0.55, np.minimum(back, 1.36), out)


def _plan(share: float, z: float, sides: int = 72) -> np.ndarray:
    a = 2.0 * np.pi * np.arange(sides) / sides
    r = share * skirt_reach(a)
    return np.stack([r * np.cos(a), r * np.sin(a), np.full(sides, z)], axis=1)


def _on_skirt(degrees: float, z: float, out: float = 0.0) -> np.ndarray:
    a = np.radians(degrees)
    r = float(skirt_reach(a)) + out
    return np.array([r * np.cos(a), r * np.sin(a), z])


def _body_loop(z: float, long: float, wide: float) -> np.ndarray:
    return np.stack([OCTAGON[:, 0] * long + 0.34 * (-z - 0.88), OCTAGON[:, 1] * wide, np.full(8, z)], axis=1)


def _flank(x: float, z: float, side: float) -> np.ndarray:
    """A place on the body's long side."""
    heights, longs, wides = np.array(BODY).T
    long, wide = float(np.interp(z, heights, longs)), float(np.interp(z, heights, wides))
    along = (x - 0.34 * (-z - 0.88)) / long
    return np.array([x, side * wide * float(np.interp(along, OCTAGON[3::-1, 0], OCTAGON[3::-1, 1])), z])


def cap() -> Solids:
    """The flat cap: its skirt and the dome."""
    s = Solids()
    s.loft([_plan(k, z) for k, z in SKIRT], "mauve", 30.0, solid=True)
    heights = np.array([z for _, z in SKIRT])
    middle = s.soup[-1][..., :3].mean(axis=1)[:, 1] / RING_M
    band = np.clip(np.searchsorted(heights, middle) - 1, 0, len(SKIRT_ROLES) - 1)
    s.roles[-1] = np.array(SKIRT_ROLES, dtype=object)[band]
    s.lathe([(0.93, -0.05), (0.93, 0.040), (0.88, 0.055), (0.74, 0.10), (0.60, 0.17), (0.52, 0.235), (0.34, 0.30), (0.16, 0.33), (0.02, 0.335)], "mauve", 64, solid=True)
    return s


def seat() -> Solids:
    """What the turning ring stands on: a pale rim and a dark groove."""
    s = Solids()
    s.lathe([(0.80, -0.16), (1.03, -0.13), (1.045, -0.105), (1.03, -0.085), (0.90, -0.080)], "rim", 72)
    s.lathe([(0.975, -0.115), (0.970, -0.05), (0.970, 0.0)], "groove", 72)
    return s


def bridge() -> Solids:
    """What stands on the dome: the lit panel and lamps ahead, the mast with its aerial, and the short spike."""
    s = Solids()
    tilt = turn("y", 27.0)
    s.box((0.655, 0.0, 0.150), (0.115, 0.27, 0.018), "brown", tilt)
    for k in range(10):
        s.box((0.66, -0.225 + 0.05 * k, 0.166), (0.092, 0.011, 0.008), "slit", tilt)
    for k in range(4):
        s.box((0.44, -0.17 + 0.105 * k, 0.268), (0.045, 0.038, 0.03), "lamp_warm", turn("y", 20.0))
    s.loft([[(x, y, z) for x, z in ((0.30, 0.27), (0.05, 0.65), (-0.05, 0.65), (-0.17, 0.27))] for y in (0.125, -0.125)], "mast", solid=True)
    s.lathe([(0.075, 0.60), (0.085, 0.65), (0.085, 0.73), (0.05, 0.78), (0.03, 0.79)], "arm", 14, (-0.02, 0.0, 0.0))
    s.rod((-0.02, 0.0, 0.77), ANTENNA_TOP, 0.020, "spike", 8, 0.007)
    s.rod((-0.11, 0.40, 0.20), (-0.23, 0.84, 0.60), 0.040, "spike", 8, 0.003)
    s.box((-0.11, 0.40, 0.21), (0.07, 0.06, 0.03), "brown")
    return s


def _ridge(wide: float, top: float) -> list[tuple[float, float]]:
    """The ridge's cut across: port to starboard, and height."""
    return [(wide, -0.10), (0.86 * wide, top - 0.08), (0.45 * wide, top), (-0.45 * wide, top), (-0.86 * wide, top - 0.08), (-wide, -0.10)]


def fairing() -> Solids:
    """The ridge from the dome to the stern."""
    s = Solids()
    loops = []
    for x, wide, top in ((-0.02, 0.20, 0.36), (-0.35, 0.36, 0.33), (-0.70, 0.44, 0.22), (-1.00, 0.47, 0.08), (-1.22, 0.38, 0.0)):
        loops.append([(x, y, z) for y, z in _ridge(wide, top)])
    s.loft(loops, "mauve", 35.0, solid=True)
    for side in (1.0, -1.0):  # a brown plate on each shoulder
        s.loft([[(x, side * y, z) for x, y, z in ((-0.28, 0.285, 0.245), (-0.28, 0.345, 0.05), (-0.76, 0.455, 0.0), (-0.76, 0.385, 0.120))],
                [(x, side * y, z) for x, y, z in ((-0.30, 0.310, 0.245), (-0.30, 0.362, 0.06), (-0.74, 0.468, 0.015), (-0.74, 0.405, 0.115))]], "brown")  # fmt: skip
    return s


def stern_block() -> Solids:
    """The dark block at the stern with its spikes, and the pale band across the ridge."""
    s = Solids()
    s.loft([[(x, 1.02 * y, z + 0.010) for y, z in _ridge(wide, top)] for x, wide, top in ((-0.795, 0.4495, 0.1757), (-0.885, 0.4585, 0.1337))], "pale")  # the band across it
    ends = ((-1.14, 0.56, 0.42, -0.05, -0.52), (-1.285, 0.44, 0.33, -0.16, -0.505), (-1.345, 0.20, 0.17, -0.18, -0.49))  # rounded off, clear of the guns' path
    s.loft([[(x, wide, top), (x, -wide, top), (x, -low_wide, low), (x, low_wide, low)] for x, wide, low_wide, top, low in ends], "under", solid=True)
    for y in (-0.12, 0.0, 0.12):
        s.box((-1.345, y, -0.26), (0.010, 0.05, 0.035), "steel")
    for y, long in STERN_SPIKES:
        s.rod((-1.24, y, -0.478), (-1.32 - long, 1.25 * y, -0.49 - 0.35 * long), 0.011, "spike", 5, 0.004)
    return s


def skirt_marks() -> Solids:
    """What the skirt carries: the window band ahead, pale and brown plates, and round holes along its sides."""
    s = Solids()
    for k in range(9):
        a = -26.0 + 6.5 * k
        s.box(_on_skirt(a, -0.205, -0.004), (0.012, 0.044, 0.045), "window" if k % 2 else "violet", turn("z", a))
    s.box(_on_skirt(-31.5, -0.205), (0.012, 0.035, 0.05), "pale", turn("z", -31.5))
    s.box(_on_skirt(33.0, -0.205), (0.012, 0.05, 0.05), "pale", turn("z", 33.0))
    for side in (1, -1):
        for a in (45, 52, 64, 71, 109, 116, 128, 135):
            q = np.radians(a * side)
            way, at = np.array([np.cos(q), np.sin(q), 0.0]), _on_skirt(a * side, -0.205, -0.012)
            s.lathe([(0.040, 0.0), (0.040, 0.022), (0.030, 0.026)], "steel", 12, at, way)
            s.lathe([(0.026, 0.006), (0.024, 0.029)], "bore", 10, at, way)
        for a, wide in ((81, 0.13), (95, 0.07), (145, 0.09)):
            s.box(_on_skirt(a * side, -0.205, -0.004), (0.014, wide, 0.055), "pale", turn("z", a * side))
        for a in (35, 58, 102, 150):
            s.box(_on_skirt(a * side, -0.205, -0.004), (0.010, 0.022, 0.062), "brown", turn("z", a * side))
    return s


def _body_part(ahead: bool) -> list[np.ndarray]:
    """The body's loops ahead or astern of the cut between its two damage sections."""
    out = []
    for z, long, wide in BODY:
        loop = _body_loop(z, long, wide)
        cut = BODY_CUT
        half = float(np.interp(cut, (loop[2, 0], loop[1, 0]), (loop[2, 1], loop[1, 1])))
        if ahead:
            out.append(np.array([loop[0], loop[1], (cut, half, z), (cut, -half, z), loop[6], loop[7]]))
        else:
            out.append(np.array([(cut, half, z), loop[2], loop[3], loop[4], loop[5], (cut, -half, z)]))
    return out


def _joined(s: Solids) -> Solids:
    """The faces where the body's two parts meet are not drawn."""
    at_cut = np.abs(s.soup[0][..., 2] + BODY_CUT * RING_M).max(axis=1) < 1e-6
    s.roles[0][at_cut] = UNSEEN
    return s


def body() -> Solids:
    """The dark body's fore part, which reaches up into the cap."""
    s = Solids()
    s.loft(_body_part(True), "body", solid=True)
    s.lathe([(0.62, -0.60), (0.62, -0.30)], "under", 24)  # the neck
    return _joined(s)


def body_marks() -> Solids:
    """What stands on the body's fore part: violet slits, round lamps, and small blocks."""
    s = Solids()
    rng = np.random.default_rng(SEED)
    for side in (1.0, -1.0):
        for k in range(6):
            s.box(_flank(0.30 + 0.095 * k, -1.07, side), (0.021, 0.018, 0.095), "violet", turn("y", 20.0))
            s.box(_flank(0.22 + 0.085 * k, -0.70, side), (0.016, 0.10, 0.012), "violet_dim", turn("x", -37.0 * side) @ turn("y", 12.0))
        for x in (0.80, 0.66, 0.27, 0.07):
            _knob(s, _flank(x, -0.89, side), (0.0, side, 0.0))
        for k in range(12):  # plates and blocks, each in a place of its own along the side
            z = (-1.16, -0.96, -1.01)[k % 3]
            s.box(_flank(-0.10 + 0.074 * k, z + rng.uniform(-0.01, 0.01), side), (rng.uniform(0.018, 0.033), 0.012, rng.uniform(0.012, 0.022)), "under", turn("y", 18.0))
        for k in range(8):
            s.box(_flank(-0.10 + 0.105 * k, rng.uniform(-0.655, -0.62), side), (rng.uniform(0.02, 0.045), 0.05, 0.030), "under")
    return s


def _knob(s: Solids, at: Sequence[float], way: Sequence[float]) -> None:
    """A small pale lamp housing whose foot is sunk in the hull."""
    w = np.asarray(way, dtype=float) / np.linalg.norm(way)
    s.lathe([(0.036, -0.02), (0.034, 0.012), (0.016, 0.018)], "lamp", 10, np.asarray(at), w)


def back() -> Solids:
    """The body's stern third."""
    s = Solids()
    s.loft(_body_part(False), "body", solid=True)
    return _joined(s)


def back_marks() -> Solids:
    """What stands on the body's stern third: lamps, the violet row in its pale frame, and the ball on its boom."""
    s = Solids()
    for side in (1.0, -1.0):
        _knob(s, _flank(-0.28, -0.89, side), (0.0, side, 0.0))
        for t in (0.25, 0.75):
            _knob(s, (-0.50 - 0.60 * t, side * (1.08 - 0.51 * t), -0.89), (-0.65, side * 0.76, 0.0))
    for y in (-0.28, 0.28):
        _knob(s, (-1.10, y, -0.89), (-1.0, 0.0, -0.3))
    s.box((-1.02, 0.0, -1.06), (0.030, 0.30, 0.10), "frame", turn("y", 18.0))
    for k in range(5):
        s.box((-1.040, -0.20 + 0.10 * k, -1.066), (0.020, 0.03, 0.075), "violet", turn("y", 18.0))
    s.rod((-0.72, 0.50, -0.55), BALL, 0.018, "arm", 6)
    s.ball(BALL, 0.065, "arm", 14)
    return s


def nose() -> Solids:
    """The two mauve blocks on the body's front."""
    s = Solids()
    s.loft([[(0.90, 0.42, -0.52), (0.94, 0.02, -0.50), (0.94, 0.02, -0.92), (0.90, 0.42, -0.92)], [(1.10, 0.40, -0.56), (1.22, 0.10, -0.56), (1.32, 0.08, -0.86), (1.18, 0.42, -0.88)]], "mauve", solid=True)
    s.loft([[(0.90, -0.42, -0.52), (0.94, -0.06, -0.50), (0.94, -0.06, -0.92), (0.90, -0.42, -0.92)], [(1.10, -0.40, -0.56), (1.20, -0.12, -0.56), (1.28, -0.10, -0.82), (1.14, -0.42, -0.84)]], "mauve", solid=True)
    return s


def port() -> Solids:
    """Small plates under the front blocks, and the port in its pale frame with two warm bars."""
    s = Solids()
    lean = turn("y", -15.0)
    s.box((1.08, 0.46, -1.02), (0.09, 0.09, 0.06), "pale", lean)
    s.box((1.10, 0.24, -0.98), (0.10, 0.06, 0.05), "mauve", lean)
    s.box((1.09, -0.40, -0.98), (0.10, 0.07, 0.05), "pale", lean)
    across = np.array([0.0, 1.0, 0.0])
    corners = np.array([PORT_TOP - 0.34 * across, PORT_TOP + 0.34 * across, PORT_LOW + 0.22 * across, PORT_LOW - 0.22 * across])
    s.loft([corners, corners + (-0.34, 0.0, 0.10)], "under", solid=True)
    out = np.cross(PORT_LOW - PORT_TOP, across)
    out *= np.sign(out[0]) / np.linalg.norm(out)
    for k in range(4):
        a, b = corners[k], corners[(k + 1) % 4]
        s.beam(a + 0.006 * out, b + 0.006 * out, 0.055, 0.045 + 0.004 * (k % 2), out, "frame")
    middle, run = 0.5 * (PORT_TOP + PORT_LOW), PORT_TOP - PORT_LOW
    for y in (-0.075, 0.075):
        s.beam(middle + y * across + 0.24 * run, middle + y * across - 0.24 * run, 0.05, 0.04, out, "port_warm")
    return s


def spikes() -> Solids:
    """The long spikes and sounding rods under the body."""
    s = Solids()
    for foot, tip, radius in SPIKES:
        way = (np.array(tip) - foot) / np.linalg.norm(np.array(tip) - foot)
        s.rod(np.array(foot) - 0.06 * way, tip, radius, "spike", 8, 0.004)
    s.rod((0.38, 0.70, -1.20), (0.50, 0.93, -1.72), 0.017, "arm")
    s.rod((0.10, 0.60, -1.22), (0.16, 0.70, -1.66), 0.020, "arm")
    s.box((0.11, 0.62, -1.36), (0.055, 0.05, 0.13), "arm", turn("y", -8.0))
    return s


# Each module: how it is drawn, its damage section, and whether it is skin or a fitting.
MODULES: dict[str, tuple[Callable[[], Solids], str, str]] = {
    "cap": (cap, "cap", cp.SKIN_HULL), "seat": (seat, "cap", cp.SKIN_FITTING), "bridge": (bridge, "cap", cp.SKIN_FITTING), "skirt_marks": (skirt_marks, "cap", cp.SKIN_FITTING), "fairing": (fairing, "stern", cp.SKIN_HULL),
    "stern_block": (stern_block, "stern", cp.SKIN_HULL), "back": (back, "stern", cp.SKIN_HULL), "back_marks": (back_marks, "stern", cp.SKIN_FITTING),
    "body": (body, "body", cp.SKIN_HULL), "body_marks": (body_marks, "body", cp.SKIN_FITTING), "nose": (nose, "body", cp.SKIN_HULL), "port": (port, "body", cp.SKIN_HULL), "spikes": (spikes, "body", cp.SKIN_FITTING),
}  # fmt: skip
MAUVE = ("cap", "fairing", "nose")  # the modules with mauve paint, which wears brown


@functools.lru_cache(maxsize=1)
def drawn() -> dict[str, Solids]:
    return {name: draw() for name, (draw, _, _) in MODULES.items()}


def shells() -> np.ndarray:
    """Every closed solid of the body, the faces shut inside others too."""
    return np.concatenate([s.shells() for s in drawn().values()])


def _convex() -> list[np.ndarray]:
    """The body in pieces without a hollow: it has a waist where its slope meets the neck, so each part is taken below and above it."""
    s = Solids()
    for ahead in (True, False):
        loops = _body_part(ahead)
        s.loft(loops[: WAIST + 1], "body", solid=True)
        s.loft(loops[WAIST:], "body", solid=True)
    return s.solids


def modules(style: Style, points: Callable[[str], Sequence[cp.Hardpoint]]) -> list[cp.Module]:
    """Every module in its section; ``points`` gives the hardpoints a module carries."""
    convex = _convex()
    out = []
    for name, (_, section, skin) in MODULES.items():
        heap = drawn()[name]
        out.append(heap.module(name, section, style, points(name), skin, shut_in(heap.shells(), convex)))
    return out


__all__ = ["ANTENNA_TOP", "BALL", "MAUVE", "MODULES", "SPIKES", "drawn", "modules", "shells", "skirt_reach"]
