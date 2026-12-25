"""The crew shuttle's cockpit interior, seen only from the pilot's eye, after the show's: a low, dark charcoal cabin with two seats side by side,
pale square grips on pedestals, red slanted strips on one wall, gray-blue screens on the other and two small red lights high on the bulkhead.

The pilot has the port seat, behind the port half of the hood's window; the starboard half stands open beside the second seat. Over the
half-high bulkhead lies the passenger hold with the five slots of each upper chine, open to the sky. Drawn round the eye in cabin meters and
shrunk by ``SCALE``; what the two seats share is drawn round the ship's middle, ``MIDDLE_X`` to starboard of the eye.
"""

from __future__ import annotations

from collections.abc import Sequence

import numpy as np

from ..core.geometry import Mesh, unit
from . import ea_cockpit_kit as kit
from ..core.portable_math import hypot
from .cockpit import CockpitSpec, _Shell
from .ea_cockpit_kit import face, paint, rect, wall
from .ea_shuttle_cabin import EYE, HOOD_MOUTH_Z, HOOD_PANE, SLOT_FLOOR, SLOT_Z
from .narn_frazi_cockpit import _inset, _Panel

SCALE = 0.75  # the hull's meters in a cabin meter
SPEC = CockpitSpec(floor_y=-1.0)
PANE_IN_M = 0.012  # a frame reaches this far over its pane's edge
MIDDLE_X = -EYE[0] / SCALE
FRONT_Z = (HOOD_MOUTH_Z - EYE[2]) / SCALE
FOOT_Y, HEAD_Y = -0.62, 0.66  # the front wall's lower edge, hidden by the dash, and the ceiling
SILL = (2.84, -0.36)  # a side wall leans in from here (from the ship's middle, height) to ``CROWN``
CROWN = (2.46, HEAD_Y)
BACK_Z = 1.15  # the bulkhead behind the seats: a console up to ``LEDGE_Y``, open to ``LINTEL_Y``
LEDGE_Y, LINTEL_Y = -0.25, 0.36
HOLD_Z, HOLD_FLOOR_Y = 25.0, -1.75
CABIN_EDGE_M, HOLD_EDGE_M = 0.16, 1.0  # how fine the baked light is: a wide cabin, and the hold far off
CABIN_LAMP = (0.52, 0.53, 0.60)  # the game's lamp over the pilot
LAMPS = (((0.4, 0.55, 0.15), (0.80, 0.84, 1.0), 0.75), ((0.0, 0.1, -1.0), (0.32, 0.36, 0.48), 1.1), ((MIDDLE_X, 0.50, 0.95), (0.62, 0.045, 0.03), 0.8),
         ((MIDDLE_X + 2.2, 0.15, -0.1), (0.75, 0.05, 0.03), 0.8), ((-1.1, 0.05, -0.1), (0.30, 0.36, 0.55), 0.5), ((MIDDLE_X, -0.1, 0.8), (0.05, 0.30, 0.10), 0.5))
HOLD_LAMPS = tuple(((side * 5.2, 0.2, z), (0.30, 0.35, 0.48), 2.4) for side in (-1.0, 1.0) for z in (10.6, 13.1, 15.7, 18.2, 20.7)) + (
    ((0.0, 0.5, 4.0), (0.14, 0.14, 0.18), 3.0), ((0.0, 0.5, 14.0), (0.13, 0.13, 0.16), 6.0))  # fmt: skip


def panes() -> tuple[np.ndarray, np.ndarray]:
    """The two openings of the hood's window round the eye, in the plane of its mouth. The glass is sunk behind the mouth, so of the
    starboard half only what both leave open counts."""
    (x0, x1), (y0, y1), glass_z = HOOD_PANE
    ex, ey, ez = EYE
    past = (ez - HOOD_MOUTH_Z) / (ez - glass_z)  # a point of the glass seen on the mouth's plane
    spans = ((-x1 - ex, -x0 - ex), ((x0 - ex) * past, x1 - ex))
    grow = PANE_IN_M
    rows = [np.array([(a + grow, y0 - ey + grow), (b - grow, y0 - ey + grow), (b - grow, y1 - ey - grow), (a + grow, y1 - ey - grow)]) / SCALE for a, b in spans]
    return tuple(np.column_stack([r, np.full(4, FRONT_Z)]) for r in rows)


def slots() -> list[np.ndarray]:
    """The starboard slots' openings round the ship's middle at eye height, cabin meters, each from its lower forward corner aft and up."""
    (xl, yl), (xh, yh) = SLOT_FLOOR
    out = []
    for z0, z1 in SLOT_Z:
        corners = np.array([(xl, yl, z0), (xl, yl, z1), (xh, yh, z1), (xh, yh, z0)])
        out.append((corners - [0.0, EYE[1], EYE[2]]) / SCALE)
    return out


# --- before the pilot --------------------------------------------------------------------------------------------------------------
def _front(s: _Shell) -> None:
    """The front wall round its two openings, deep stepped frames, a ribbed post between them and the boards over them."""
    slate, charcoal, grey, dark, metal = (paint(c) for c in ("slate", "charcoal", "grey", "dark", "metal"))
    port, starboard = panes()
    split = 0.5 * float(port[1][0] + starboard[0][0])
    front = wall(s, (0.0, 0.0, FRONT_Z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), False)
    front.normal = np.array([0.0, 0.0, 1.0])
    steps = ((0.075, 0.0, charcoal), (0.068, 0.035, slate), (0.030, 0.035, grey), (0.022, 0.018, dark), (0.008, 0.008, dark), (0.0, -0.012, dark))
    for hole, x0, x1 in ((port, MIDDLE_X - SILL[0], split), (starboard, split, MIDDLE_X + SILL[0])):
        kit.wall_round(front, front.outline(rect(x0, FOOT_Y, x1, HEAD_Y)), _inset(hole, front.normal, -0.075), charcoal)
        kit.rings(front, hole, steps)
    x0, x1 = float(port[1][0]) + 0.16, float(starboard[0][0]) - 0.16
    front.box(x0, -0.30, x1, 0.40, slate, dark, 0.0, 0.050, 0.020)
    post = kit.lifted(front, 0.050)
    kit.readout(post, x0 + 0.10, 0.02, x0 + 0.62, 0.32, 2)
    kit.keys(post, x0 + 0.72, 0.02, x1 - 0.10, 0.32, 5, ("g-gga", "-ggr-", "gg-gb"))
    kit.vent(post, x0 + 0.10, -0.24, x1 - 0.10, -0.06, 4, metal)
    # Over the pilot's opening: a dark plot either side of a bank of keys, and a red lamp at each end.
    top = float(port[2][1])
    front.box(-1.02, top + 0.115, 1.02, HEAD_Y - 0.03, slate, dark, 0.0, 0.030, 0.012)
    head, low, high = kit.lifted(front, 0.030), top + 0.145, HEAD_Y - 0.06
    kit.keys(head, -0.26, low, 0.26, high, 8, ("g-gg-agg", "-gg-r-g-"))
    for side in (-1.0, 1.0):
        a, b = sorted((side * 0.34, side * 0.72))
        kit.readout(head, a, low, b, high, 2)
        a, b = sorted((side * 0.80, side * 0.94))
        kit.lamp(head, a, low + 0.055, b, high - 0.055, "red")


def _desk(s: _Shell, live: bool) -> None:
    """One seat's dash: charcoal behind the screens, a gray hood round the radar, gray blocks with slanted stripes outboard."""
    slate, charcoal, grey, dark, trim = (paint(c) for c in ("slate", "charcoal", "grey", "dark", "trim"))
    board = kit.dash_panel(s, SPEC)
    places = ((150.0, -176.0), (700.0, -190.0), (1000.0, -196.0), (1000.0, -640.0), (150.0, -640.0))
    face(board, places, charcoal)
    edge = [board.at(x, y) for x, y in places[:3]]
    for a, b in zip(edge, edge[1:], strict=False):
        s.both([a, b, b + [0.0, 0.015, -0.25], a + [0.0, 0.015, -0.25]], dark)
    middle = _Panel(s, [board.at(x, y) for x, y in ((-150.0, -640.0), (150.0, -640.0), (150.0, -176.0), (-150.0, -176.0))], False)
    face(middle, rect(0.0, 0.0, 1.0, 1.0), slate)
    if live:
        kit.console(s, SPEC, True, "slate")
        kit.radar_block(s, SPEC, True, grey, 0.026, 0.10)
    else:
        kit.readout(board, 262.0, -490.0, 640.0, -214.0, 0)
        kit.readout(middle, 0.14, 0.34, 0.86, 0.92, 2)
    kit.beam(board, (238.0, -181.0), (1000.0, -192.0), 9.0, 0.014, grey, dark, 0.004)
    kit.beam(board, (228.0, -508.0), (1000.0, -508.0), 9.0, 0.014, grey, dark, 0.004)
    kit.keys(board, 224.0, -480.0, 245.0, -212.0, 1, ("g", "-", "g", "a", "-", "g", "g", "r"), 0.004, 0.008)
    # The gray block outboard, its corner cut, with the yellow, red and yellow lines slanting over it.
    block = ((726.0, -494.0), (985.0, -494.0), (985.0, -262.0), (900.0, -208.0), (726.0, -208.0))
    board.plate(block, grey, slate, 0.0, 0.034, 0.012)
    for k, name in enumerate(("hazard", "band", "hazard")):
        x = 742.0 + 17.0 * k
        board.plate(((x, -484.0), (x + 12.0, -484.0), (x + 92.0, -218.0), (x + 80.0, -218.0)), paint(name), dark, 0.034, 0.037, 0.001)
    on = kit.lifted(board, 0.034)
    kit.keys(on, 880.0, -476.0, 972.0, -384.0, 3, ("ggb", "-gg", "a-g"), 0.004, 0.008)
    kit.bolts(board, ((740.0, -222.0), (972.0, -272.0), (740.0, -480.0)), 0.006, 0.034, trim)
    foot = [board.at(x, -640.0) for x in (0.0, 1000.0)]
    s.both([foot[0], foot[1], foot[1] + [0.0, -0.5, -0.1], foot[0] + [0.0, -0.5, -0.1]], dark)


def _dash_ends(s: _Shell) -> None:
    """The dash between the seats and out to the side walls."""
    charcoal, dark, grey = paint("charcoal"), paint("dark"), paint("grey")
    board = kit.dash_panel(_Shell(), SPEC)
    high, low = board.at(1000.0, -196.0), board.at(1000.0, -640.0)
    foot = low + [0.0, -0.5, -0.1]
    for shift, x1 in ((-MIDDLE_X, 0.0), (MIDDLE_X, SILL[0] + 0.05)):  # round the ship's middle: inboard, outboard
        ends = [np.array([[x, p[1], p[2]] for x in (p[0] + shift, x1)]) for p in (high + [0.0, 0.015, -0.25], high, low, foot)]
        for a, b, name in zip(ends, ends[1:], (dark, charcoal, dark), strict=False):
            s.both([a[0], a[1], b[1], b[0]], name)
        middle = _Panel(s, (ends[2][0], ends[2][1], ends[1][1], ends[1][0]))
        middle.normal = unit(np.array([0.0, 0.3, 1.0]))
        kit.beam(middle, (0.0, 0.97), (1.0, 0.97), 0.03, 0.014, grey, dark, 0.004)
    kit.readout(middle, 0.18, 0.35, 0.80, 0.90, 1)


# --- beside and behind ---------------------------------------------------------------------------------------------------------------
def _slope(s: _Shell, side: float) -> _Panel:
    """A side wall as a panel in meters: along it aft, and up its lean from the sill."""
    lean = unit(np.array([CROWN[0] - SILL[0], CROWN[1] - SILL[1], 0.0]) * [side, 1.0, 1.0])
    panel = wall(s, (side * SILL[0], SILL[1], 0.0), (0.0, 0.0, 1.0), lean, False)
    panel.normal = unit(np.cross([0.0, 0.0, 1.0], lean) * side)
    return panel


def _walls(s: _Shell) -> None:
    """The leaning side walls: gray-blue screens and levers beside the pilot, red slanted strips on black across the cabin."""
    slate, charcoal, grey, dark, metal, red = (paint(c) for c in ("slate", "charcoal", "grey", "dark", "metal", "red"))
    long = float(hypot(CROWN[0] - SILL[0], CROWN[1] - SILL[1]))
    for side in (-1.0, 1.0):
        panel = _slope(s, side)
        face(panel, rect(FRONT_Z, 0.0, BACK_Z, long), charcoal)
        kit.beam(panel, (FRONT_Z, long - 0.05), (BACK_Z, long - 0.05), 0.07, 0.03, slate, dark)
        for z in (-0.70, 0.98):  # the ribs
            kit.beam(panel, (z, 0.0), (z, long - 0.09), 0.10, 0.045, slate, dark, 0.012)
            kit.bolts(panel, [(z, y) for y in (0.08, 0.36, 0.64, 0.92)], 0.012, 0.045, grey)
    port = _slope(s, -1.0)
    port.box(-0.60, 0.10, 0.36, 0.98, slate, dark, 0.0, 0.030, 0.014)
    on = kit.lifted(port, 0.030)
    kit.lamp(on, -0.50, 0.42, 0.02, 0.62, "haze")
    kit.lamp(on, -0.50, 0.17, 0.02, 0.36, "haze")
    kit.readout(on, -0.50, 0.69, 0.02, 0.92, 2)
    kit.keys(on, 0.11, 0.17, 0.28, 0.92, 2, ("g-", "gg", "-a", "g-", "bg", "-g", "gr", "g-"))
    kit.vent(port, 0.46, 0.16, 0.86, 0.60, 7, metal)
    kit.lamp(port, 0.50, 0.72, 0.82, 0.84, "red")
    starboard = _slope(s, 1.0)
    starboard.box(-0.60, 0.06, 0.88, 1.00, slate, dark, 0.0, 0.030, 0.014)
    on = kit.lifted(starboard, 0.030)
    face(on, rect(-0.56, 0.10, 0.84, 0.96), dark, 0.001)
    for x0, x1, y0, y1 in ((-0.52, -0.38, 0.14, 0.62), (-0.30, -0.12, 0.30, 0.92), (-0.02, 0.10, 0.14, 0.92), (0.34, 0.52, 0.14, 0.92), (0.60, 0.72, 0.14, 0.66)):
        lean = 0.35 * (y1 - y0)
        on.plate(((x0, y0), (x1, y0), (x1 + lean, y1), (x0 + lean, y1)), red, dark, 0.001, 0.012, 0.004)
    for y in (0.30, 0.52, 0.74):  # the bolted bar between the strips
        on.dome(0.24 + 0.42 * (y - 0.14), y, 0.035, 0.05, 0.001, 0.02, metal, dark)


def _consoles(s: _Shell) -> None:
    """Under the side walls: a sill with levers, its front down to the deck, and the deck."""
    slate, charcoal, dark, grey, trim = (paint(c) for c in ("slate", "charcoal", "dark", "grey", "trim"))
    inn = SILL[0] - 0.42
    top = wall(s, (inn, SILL[1] - 0.10, 0.0), (0.0, 0.0, 1.0), (0.42, 0.10, 0.0))
    face(top, rect(FRONT_Z, 0.0, BACK_Z, 1.0), slate)
    top.box(FRONT_Z, 0.0, BACK_Z, 0.07, grey, dark, 0.0, 0.016, 0.006)
    kit.keys(top, -0.52, 0.26, -0.20, 0.80, 6, ("g-gg-a", "-gg-rg", "gg--gg"))
    for z in (-0.06, 0.06, 0.18):
        top.box(z - 0.035, 0.24, z + 0.035, 0.84, dark, dark, 0.0, 0.006, 0.002)
        top.box(z - 0.018, 0.42, z + 0.018, 0.54, trim, grey, 0.006, 0.085, 0.006)
    top.box(0.34, 0.18, 0.92, 0.86, charcoal, dark, 0.0, 0.040, 0.020)
    down = wall(s, (inn, SILL[1] - 0.10, 0.0), (0.0, 0.0, 1.0), (0.0, -1.0, 0.0))
    face(down, rect(FRONT_Z, 0.0, BACK_Z, 0.60), charcoal)
    for z in (-0.60, -0.05, 0.50):
        down.box(z, 0.10, z + 0.46, 0.42, slate, dark, 0.0, 0.014, 0.008)
    deck = wall(s, (0.0, SPEC.floor_y, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0))
    face(deck, rect(0.0, -1.2, SILL[0], BACK_Z), dark)
    for x0, x1 in ((0.30, 0.98), (1.04, 1.76), (1.82, 2.36)):
        for z in (-0.72, -0.24, 0.24, 0.72):
            deck.box(x0, z, x1, z + 0.42, charcoal, dark, 0.0, 0.012, 0.006)


def _grip(s: _Shell, x: float, z: float) -> None:
    """A pale square grip with worn round edges on a thin dark pedestal."""
    deck = wall(s, (x, SPEC.floor_y, z), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0))
    deck.normal = np.array([0.0, 1.0, 0.0])
    dark, trim, grey = paint("dark"), paint("trim"), paint("grey")
    deck.box(-0.10, -0.12, 0.10, 0.12, paint("charcoal"), dark, 0.0, 0.05, 0.020)
    deck.box(-0.030, -0.040, 0.030, 0.040, paint("metal"), dark, 0.05, 0.40, 0.004)
    deck.box(-0.085, -0.095, 0.085, 0.095, grey, dark, 0.38, 0.43, 0.012)
    deck.box(-0.078, -0.088, 0.078, 0.088, trim, trim, 0.43, 0.55, 0.004)
    deck.box(-0.074, -0.084, 0.074, 0.084, trim, trim, 0.55, 0.575, 0.024)


def _between(s: _Shell) -> None:
    """Between the seats: a low console with a green screen and keys, and a pale grip before either side of it."""
    slate, charcoal, dark, grey = (paint(c) for c in ("slate", "charcoal", "dark", "grey"))
    deck = wall(s, (0.0, SPEC.floor_y, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0), False)
    deck.box(-0.44, -0.62, 0.44, 0.40, slate, charcoal, 0.0, 0.42, 0.030)
    top = kit.lifted(deck, 0.42)
    kit.keys(top, -0.34, -0.06, -0.04, 0.28, 5, ("gg-gg", "ggggg", "-gggg", "ggg-g"))
    kit.lamp(top, 0.06, 0.06, 0.20, 0.28, "blue")
    kit.readout(top, 0.06, -0.50, 0.34, -0.08, 1)
    kit.keys(top, -0.34, -0.50, -0.04, -0.18, 4, ("a-gg", "gg-b", "-rgg"))
    top.box(0.24, 0.02, 0.36, 0.30, grey, dark, 0.0, 0.020, 0.008)
    _grip(s, 0.76, -0.34)


def _over_and_aft(s: _Shell) -> None:
    """The ceiling, the seats, and the bulkhead: a console to the ledge, posts, and a lintel with the two red lights."""
    slate, charcoal, dark, grey, metal = (paint(c) for c in ("slate", "charcoal", "dark", "grey", "metal"))
    over = wall(s, (0.0, HEAD_Y, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0))
    face(over, rect(0.0, FRONT_Z, CROWN[0] + 0.02, BACK_Z), charcoal)
    for z in (-0.45, 0.10, 0.65):
        over.box(0.0, z, 2.40, z + 0.10, slate, dark, 0.0, 0.045, 0.015)
    for x in (0.52, 0.66, 2.10):
        kit.beam(over, (x, FRONT_Z), (x, BACK_Z), 0.05, 0.075, metal, dark, 0.014, 0.045)
    panel = kit.lifted(over, 0.004)
    kit.lamp(panel, 1.02, -0.28, 1.78, -0.02)
    kit.keys(panel, 1.02, 0.26, 1.50, 0.56, 8, ("g-gg-agg", "-gg-r-g-", "gg-bgg-a"))
    kit.vent(panel, 1.02, 0.80, 1.78, 1.06, 5, metal)
    for x in (1.4,):
        kit.seat(s, (x, 0.0, 0.44), 0.54, True, -0.13)
    back = wall(s, (0.0, 0.0, BACK_Z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0))
    back.normal = np.array([0.0, 0.0, -1.0])
    wide = SILL[0] + 0.02
    face(back, rect(0.0, SPEC.floor_y, wide, LEDGE_Y), charcoal)
    face(back, rect(0.0, LINTEL_Y, wide, HEAD_Y), charcoal)
    back.box(2.36, LEDGE_Y, wide, LINTEL_Y, charcoal, dark, 0.0, 0.004, 0.0)
    kit.beam(back, (0.0, LEDGE_Y), (wide, LEDGE_Y), 0.05, 0.05, grey, dark, 0.012, -0.05)
    kit.beam(back, (0.0, LINTEL_Y), (wide, LINTEL_Y), 0.05, 0.05, slate, dark, 0.012, -0.05)
    for x in (0.10, 1.28):  # the posts, between the lines to the slots
        kit.beam(back, (x, LEDGE_Y), (x, LINTEL_Y), 0.08, 0.04, slate, dark, 0.012, -0.05)
    lintel = kit.lifted(back, 0.0)
    kit.lamp(lintel, 0.22, 0.47, 0.50, 0.60, "red")
    kit.readout(lintel, 0.82, 0.45, 1.16, 0.64, 2)
    kit.keys(lintel, 1.36, 0.47, 1.90, 0.62, 9, ("g-gg-agg-", "-gg-r-g-g"))
    # The console under the ledge: a slanted desk with a green and a blue screen and rows of drawers under it.
    desk = wall(s, (0.0, -0.58, BACK_Z - 0.22), (1.0, 0.0, 0.0), (0.0, 0.24, 0.20))
    desk.normal = unit(np.array([0.0, 0.20, -0.24]))
    face(desk, rect(0.0, 0.0, 2.40, 1.0), slate)
    kit.keys(desk, 0.12, 0.24, 0.48, 0.80, 7, ("ggggggg", "gg-gggg", "ggggg-g"))
    kit.lamp(desk, 0.58, 0.26, 0.74, 0.80, "blue")
    kit.keys(desk, 0.86, 0.24, 1.40, 0.80, 10, ("-g-ga-g-g-", "g-g--gb-gg", "--gg-g-rg-"))
    kit.readout(desk, 1.56, 0.22, 2.00, 0.82, 0)
    front = wall(s, (0.0, -0.58, BACK_Z - 0.22), (1.0, 0.0, 0.0), (0.0, -1.0, 0.0))
    front.normal = np.array([0.0, 0.0, -1.0])
    face(front, rect(0.0, 0.0, 2.44, 0.42), charcoal)
    for x in (0.10, 0.90, 1.70):
        for y in (0.05, 0.22):
            front.box(x, y, x + 0.70, y + 0.13, slate, dark, 0.0, 0.012, 0.005)


# --- the hold --------------------------------------------------------------------------------------------------------------------------
def _hold(s: _Shell) -> None:
    """The passenger hold aft of the bulkhead, inside the hull's upper chines: a leaning wall each side with its five openings in deep pale
    frames, ribs between them, rows of seats, a dim line of lamps along the ceiling and the far door."""
    slate, charcoal, dark, grey, trim = (paint(c) for c in ("slate", "charcoal", "dark", "grey", "trim"))
    holes = slots()
    low, high = holes[0][0], holes[0][3]
    up = unit(high - low)
    start = low + [0.0, 0.0, -low[2]]
    panel = wall(s, start, (0.0, 0.0, 1.0), up)
    panel.normal = unit(np.cross([0.0, 0.0, 1.0], up))
    panel.normal = panel.normal if panel.normal[1] < 0.0 else -panel.normal
    foot = float((HOLD_FLOOR_Y - start[1]) / up[1])
    crown = float((HEAD_Y - start[1]) / up[1])
    edges = [BACK_Z, *(0.5 * float(a[1][2] + b[0][2]) for a, b in zip(holes, holes[1:], strict=False)), HOLD_Z]
    deep = float(np.linalg.norm(high - low))
    for hole, z0, z1 in zip(holes, edges, edges[1:], strict=False):
        a, b = float(hole[0][2]), float(hole[1][2])
        opening = panel.outline(rect(a + 0.03, 0.03, b - 0.03, deep - 0.03))
        kit.wall_round(panel, panel.outline(rect(z0, foot, z1, crown)), _inset(opening, panel.normal, -0.14), charcoal)
        kit.rings(panel, opening, ((0.14, 0.0, charcoal), (0.12, 0.03, grey), (0.05, 0.03, trim), (0.0, 0.0, trim)))
    for z in (3.0, 5.5, 8.0, *(float(z) for z in edges[1:-1]), 24.0):
        kit.beam(panel, (z, foot), (z, crown), 0.24, 0.04, slate, dark, 0.02)
    over = wall(s, (0.0, HEAD_Y, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0))
    top_x = float(start[0] + crown * up[0])
    face(over, rect(0.0, BACK_Z, top_x, HOLD_Z), charcoal)
    for z in np.arange(3.0, HOLD_Z - 1.0, 2.55):
        over.box(0.5, float(z), 0.8, float(z) + 0.7, paint("lamp"), dark, 0.0, 0.03, 0.01)
    floor = wall(s, (0.0, HOLD_FLOOR_Y, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0))
    floor.normal = np.array([0.0, 1.0, 0.0])
    foot_x = float(start[0] + foot * up[0])
    face(floor, rect(0.0, BACK_Z, foot_x, HOLD_Z), dark)
    for z in np.arange(3.2, HOLD_Z - 1.6, 1.28):
        for x in (1.0, 1.9, 2.8, 4.4, 5.3):
            floor.box(x, float(z), x + 0.74, float(z) + 0.30, paint("seat"), dark, 0.0, 1.05, 0.04)
    end = wall(s, (0.0, 0.0, HOLD_Z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0))
    end.normal = np.array([0.0, 0.0, -1.0])
    face(end, ((0.0, HOLD_FLOOR_Y), (foot_x, HOLD_FLOOR_Y), (top_x, HEAD_Y), (0.0, HEAD_Y)), slate)
    end.box(0.0, HOLD_FLOOR_Y, 0.9, 0.30, grey, dark, 0.0, 0.05, 0.02)


# --- the whole ---------------------------------------------------------------------------------------------------------------------------
def _placed(mesh: Mesh, x: float) -> Mesh:
    return mesh.translated(np.array([x, 0.0, 0.0]))


def _cabin() -> Mesh:
    mine, second, shared = _Shell(), _Shell(), _Shell()
    _front(mine)
    _desk(mine, True)
    _desk(second, False)
    for part in (_dash_ends, _walls, _consoles, _between, _over_and_aft):
        part(shared)
    return kit.joined((mine.mesh(), _placed(second.mesh(), 2.0 * MIDDLE_X), _placed(shared.mesh(), MIDDLE_X)))


def _hold_mesh() -> Mesh:
    s = _Shell()
    _hold(s)
    return _placed(s.mesh(), MIDDLE_X)


def interior() -> Mesh:
    """The interior round the eye, in cabin meters."""
    return kit.joined((_cabin(), _hold_mesh()))


def lit(eye: Sequence[float] | np.ndarray) -> tuple[Mesh, np.ndarray]:
    """The interior where it stands in the hull, with its baked light."""
    near, near_light = kit.lit(_cabin(), eye, SCALE, LAMPS, 0.03, False, CABIN_EDGE_M)
    lamps = [(np.array(at) + [MIDDLE_X, 0.0, 0.0], color, reach) for at, color, reach in HOLD_LAMPS]
    far, far_light = kit.lit(_hold_mesh(), eye, SCALE, lamps, 0.03, False, HOLD_EDGE_M)
    return kit.joined((near, far)), np.concatenate([near_light, far_light])


def screens(eye: Sequence[float] | np.ndarray) -> dict[str, dict]:
    """The dash's screens for the hardpoints."""
    return kit.screens(SPEC, eye, SCALE, True)


def cabin(eye: np.ndarray) -> tuple[Mesh, np.ndarray, dict[str, dict]]:
    """The cabin for the asset's builder: its mesh, its light and its screens."""
    return *lit(eye), screens(eye)


__all__ = ["CABIN_LAMP", "EYE", "SCALE", "SPEC", "cabin", "interior", "lit", "panes", "screens", "slots"]
