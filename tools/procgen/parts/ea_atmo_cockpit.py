"""The Kestrel's cockpit interior, seen only from the pilot's eye, after the show's: a wide windshield between thick gray posts that lean outward,
a gray dash with pale trim and a dark red band, square screens, and banks of green and amber keys.

The windows are the hull's own three panes: each opening here is a pane of the windshield seen from the eye, a finger's width smaller. The rest
is the shared kit's (``ea_cockpit_kit.py``), drawn round the eye in cabin meters and shrunk by ``SCALE`` to fit under the canopy.
"""

from __future__ import annotations

from collections.abc import Sequence

import numpy as np

from ..core.geometry import Mesh, unit
from . import ea_cockpit_kit as kit
from .cockpit import CockpitSpec, _Shell
from .ea_atmo_shuttle import EYE
from .ea_cockpit_kit import face, paint, rect, wall
from .narn_frazi_cockpit import _inset, _Panel

SCALE = 0.6  # the hull's meters in a cabin meter
SPEC = CockpitSpec(floor_y=-0.95)
# The windshield's panes in the craft's frame, corners from the inner lower one round by the outer: the middle pane, and the starboard one.
MIDDLE_PANE = ((-0.368, 0.553, 2.272), (0.368, 0.553, 2.272), (0.368, 0.878, 2.501), (-0.368, 0.878, 2.501))
SIDE_PANE = ((0.598, 0.553, 2.279), (1.119, 0.600, 2.367), (1.113, 0.816, 2.527), (0.598, 0.876, 2.509))
PANE_IN_M = 0.012  # the frame reaches this far over a pane's edge
FOOT_Y, HEAD_Y = -0.62, 0.56  # the front walls' lower edge, hidden by the dash, and the ceiling
SIDE_X, BACK_Z = 1.98, 0.95  # the side walls and the bulkhead behind the pilot
SILL_Y, SILL_IN_M = -0.36, 0.62  # the side consoles' height along the wall and their depth
CABIN_LAMP = (0.66, 0.65, 0.63)  # the game's lamp over the pilot
LAMPS = (((0.0, 0.42, 0.35), (0.95, 0.95, 0.92), 0.85), ((0.0, 0.25, -1.1), (0.42, 0.46, 0.55), 1.2), ((1.55, 0.30, -0.35), (0.30, 0.30, 0.32), 0.8),
         ((0.0, -0.75, 0.0), (0.16, 0.05, 0.04), 0.9))  # over the pilot, the sky ahead, the side windows, the band's red from below


def panes() -> tuple[np.ndarray, np.ndarray]:
    """The middle and the starboard opening round the eye, cabin meters."""
    out = []
    for pane in (MIDDLE_PANE, SIDE_PANE):
        points = (np.array(pane) - np.array(EYE)) / SCALE
        normal = _plane(points)[1]
        out.append(_inset(points, normal, PANE_IN_M / SCALE))
    return out[0], out[1]


def _plane(points: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The flat a pane lies in, facing the eye."""
    middle = points.mean(axis=0)
    normal = unit(np.cross(points[2] - points[0], points[3] - points[1]))
    return middle, normal if float(normal @ middle) < 0.0 else -normal


def _front(s: _Shell) -> None:
    """The windshield from inside: a wall round each pane, a stepped frame at its edge, and a thick post between them with a channel down it."""
    grey, slate, trim, dark = (paint(c) for c in ("grey", "slate", "trim", "dark"))
    middle, side = panes()
    ahead, beside = _plane(middle), _plane(side)
    outer = (np.array([SIDE_X, 0.0, 0.0]), np.array([-1.0, 0.0, 0.0]))
    fold = [kit.meet(ahead, beside, y) for y in (FOOT_Y, HEAD_Y)]
    corner = [kit.meet(beside, outer, y) for y in (FOOT_Y, HEAD_Y)]
    flip = np.array([-1.0, 1.0, 1.0])
    front = _Panel(s, middle, mirrored=False)
    flank = _Panel(s, side)
    front.normal, flank.normal = ahead[1], beside[1]
    steps = ((0.090, 0.0, slate), (0.084, 0.030, grey), (0.034, 0.030, trim), (0.026, 0.018, dark), (0.010, 0.010, dark), (0.0, -0.010, dark))
    for panel, hole, corners in ((front, middle, [fold[0] * flip, fold[0], fold[1], fold[1] * flip]), (flank, side, [fold[0], corner[0], corner[1], fold[1]])):
        kit.wall_round(panel, np.array(corners), _inset(hole, panel.normal, -0.090), slate)
        kit.rings(panel, hole, steps)
    # The post stands on the fold between the panes, broad at the top; a dark channel with a cable and clamps runs down it.
    lean = unit(fold[1] - fold[0])
    out = unit(ahead[1] + beside[1])
    across = unit(np.cross(lean, out))
    post = wall(s, fold[0], across, lean)
    post.normal = out
    long = float(np.linalg.norm(fold[1] - fold[0]))
    post.plate(((-0.085, 0.0), (0.085, 0.0), (0.105, long), (-0.105, long)), grey, slate, 0.0, 0.055, 0.020)
    post.box(-0.030, 0.03, 0.030, long - 0.04, dark, dark, 0.055, 0.0565, 0.0)
    kit.beam(post, (0.0, 0.03), (0.0, long - 0.04), 0.022, 0.066, paint("metal"), dark, 0.006, 0.056)
    for y in np.linspace(0.12, long - 0.12, 6):
        post.box(-0.042, y - 0.014, 0.042, y + 0.014, trim, slate, 0.055, 0.072, 0.005)
    # Over the middle pane: a brown-edged board of switches and lit plates, as the show has over its windshield.
    head = wall(s, (0.0, 0.0, 0.0), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), False)
    up = unit(middle[3] - middle[0])
    head.a, head.normal = 0.5 * (middle[2] + middle[3]), ahead[1]
    head.b, head.d, head.c = head.a + [1.0, 0.0, 0.0], head.a + up, head.a + up + [1.0, 0.0, 0.0]
    room = float((HEAD_Y - middle[2][1]) / up[1])
    low, high = 0.115, room - 0.03
    head.box(-0.60, low, 0.60, high, paint("brown"), dark, 0.0, 0.020, 0.008)
    head = kit.lifted(head, 0.020)
    kit.keys(head, -0.52, low + 0.035, -0.20, high - 0.03, 7, ("gg-aggb", "a-ggwga"))
    kit.keys(head, 0.20, low + 0.035, 0.52, high - 0.03, 7, ("gbg-aag", "ggwa-gg"))
    kit.lamp(head, -0.14, low + 0.05, 0.14, high - 0.045)


def _dash(s: _Shell) -> None:
    """The dash: dark faces behind the screens, a pale trim line falling to the radar's block, columns of keys between, the red band below."""
    grey, trim, dark, slate, band = (paint(c) for c in ("grey", "trim", "dark", "slate", "band"))
    kit.console(s, SPEC, True, "grey")
    kit.radar_block(s, SPEC, True, grey, 0.030, 0.10)
    board = kit.dash_panel(s, SPEC)
    top = ((150.0, -176.0), (700.0, -190.0), (1000.0, -196.0), (1000.0, -640.0), (150.0, -640.0))
    face(board, top, slate)
    # The dash's upper edge rolls away from the pilot to the windshield's foot.
    edge = [board.at(x, y) for x, y in top[:3]]
    for a, b in zip(edge, edge[1:], strict=False):
        s.both([a, b, b + [0.0, 0.015, -0.25], a + [0.0, 0.015, -0.25]], dark)
    lip = 0.018
    kit.beam(board, (238.0, -180.0), (1000.0, -190.0), 13.0, lip, trim, grey, 0.004)
    kit.beam(board, (700.0, -188.0), (700.0, -512.0), 13.0, lip, trim, grey, 0.004)
    kit.beam(board, (228.0, -506.0), (1000.0, -506.0), 11.0, lip, trim, grey, 0.004)
    # The key columns either side of the radar, and the screen and the keys outboard of the side screens.
    kit.keys(board, 222.0, -480.0, 246.0, -210.0, 1, ("g", "g", "a", "g", "b", "a", "g", "g", "a", "g"), 0.004, 0.008)
    kit.readout(board, 730.0, -480.0, 818.0, -216.0, 1)
    kit.readout(board, 846.0, -350.0, 975.0, -216.0, 0)
    kit.keys(board, 846.0, -480.0, 975.0, -376.0, 4, ("ggab", "a-gg", "wgga"))
    for y in (-530.0, -552.0, -574.0):  # the band's three ribs
        kit.beam(board, (228.0, y), (1000.0, y), 17.0, 0.016, band, dark, 0.004)


def _sides(s: _Shell) -> None:
    """The side walls and consoles: gray boards with vents, readouts and key banks, a slanted console with a stick beside the seat."""
    grey, slate, trim, dark, metal, band = (paint(c) for c in ("grey", "slate", "trim", "dark", "metal", "band"))
    beside = _plane(panes()[1])
    start = float(kit.meet(beside, (np.array([SIDE_X, 0.0, 0.0]), np.array([-1.0, 0.0, 0.0])), HEAD_Y)[2])
    foot = float(kit.meet(beside, (np.array([SIDE_X, 0.0, 0.0]), np.array([-1.0, 0.0, 0.0])), FOOT_Y)[2])
    side = wall(s, (SIDE_X, 0.0, 0.0), (0.0, 0.0, 1.0), (0.0, 1.0, 0.0))
    face(side, ((foot, FOOT_Y), (BACK_Z, FOOT_Y), (BACK_Z, HEAD_Y), (start, HEAD_Y)), slate)
    side.box(start + 0.10, -0.22, 0.30, 0.44, grey, slate, 0.0, 0.030, 0.012)
    side.box(0.38, -0.22, BACK_Z - 0.06, 0.44, grey, slate, 0.0, 0.030, 0.012)
    board, near = kit.lifted(side, 0.030), start + 0.17
    kit.readout(board, near, -0.13, 0.23, 0.14, 2)
    kit.keys(board, near, 0.20, 0.23, 0.35, 8, ("ggabg-gg", "-gwgagbg"))
    kit.lamp(board, 0.48, 0.22, 0.80, 0.34)
    kit.vent(board, 0.48, -0.12, 0.80, 0.10, 5, metal)
    kit.bolts(board, [(x, y) for x in (start + 0.14, 0.26, 0.42, 0.85) for y in (-0.18, 0.40)], 0.012, 0.0, trim)
    # The console: a slanted top from the wall in to a trimmed edge, its red-banded side down to the deck.
    inn = SIDE_X - SILL_IN_M
    top = wall(s, (inn, SILL_Y - 0.14, 0.0), (0.0, 0.0, 1.0), (SILL_IN_M, 0.14, 0.0))
    face(top, rect(-1.10, 0.0, BACK_Z, 1.0), slate)
    top.box(-1.10, 0.0, BACK_Z, 0.05, trim, grey, 0.0, 0.018, 0.006)
    kit.keys(top, -0.80, 0.22, -0.42, 0.78, 6, ("ggagbg", "a-ggwg", "gbg-ga"), 0.010, 0.016)
    kit.readout(top, -0.32, 0.22, 0.02, 0.80, 0)
    top.box(0.12, 0.14, 0.78, 0.82, paint("charcoal"), dark, 0.0, 0.045, 0.030)  # the arm rest
    down = wall(s, (inn, SILL_Y - 0.14, 0.0), (0.0, 0.0, 1.0), (0.0, -1.0, 0.0))
    face(down, rect(-1.10, 0.0, BACK_Z, 0.80), slate)
    for y in (0.06, 0.12, 0.18):
        kit.beam(down, (-1.10, y), (BACK_Z, y), 0.045, 0.014, band, dark, 0.004)
    for z in (-0.75, -0.30, 0.15, 0.60):
        down.box(z, 0.26, z + 0.36, 0.44, grey, slate, 0.0, 0.016, 0.008)


def _over_and_aft(s: _Shell) -> None:
    """The ceiling with its lamp and switch boards, the bulkhead with its door, the pilot's seat and the deck."""
    grey, slate, trim, dark, metal, brown = (paint(c) for c in ("grey", "slate", "trim", "dark", "metal", "brown"))
    ahead, beside = (_plane(p) for p in panes())
    side = (np.array([SIDE_X, 0.0, 0.0]), np.array([-1.0, 0.0, 0.0]))
    fold, corner = kit.meet(ahead, beside, HEAD_Y), kit.meet(beside, side, HEAD_Y)
    over = wall(s, (0.0, HEAD_Y, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0))
    face(over, ((0.0, fold[2]), (fold[0], fold[2]), (corner[0], corner[2]), (SIDE_X, BACK_Z), (0.0, BACK_Z)), slate)
    over.box(0.50, -0.16, 1.55, 0.72, grey, slate, 0.0, 0.026, 0.012)
    mid = wall(s, (0.0, HEAD_Y, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0), False)
    mid.box(-0.40, -0.22, 0.40, 0.80, brown, dark, 0.0, 0.040, 0.015)
    lower = kit.lifted(mid, 0.040)
    kit.keys(lower, -0.32, -0.14, 0.32, 0.04, 12, ("gg-aggbg-gwa", "a-ggwgagg-bg", "ggb-aagg-ggw"))
    kit.lamp(lower, -0.24, 0.14, 0.24, 0.30)
    kit.readout(lower, -0.32, 0.42, -0.04, 0.66, 1)
    kit.vent(lower, 0.04, 0.42, 0.32, 0.66, 5, metal)
    off = kit.lifted(over, 0.026)
    kit.vent(off, 0.62, 0.0, 1.00, 0.30, 6, metal)
    kit.keys(off, 1.10, 0.0, 1.45, 0.16, 6, ("gg-agg", "a-ggwg"))
    kit.bolts(off, [(x, z) for x in (0.56, 1.49) for z in (-0.10, 0.66)], 0.012, 0.0, trim)
    back = wall(s, (0.0, 0.0, BACK_Z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), False)
    face(back, rect(-SIDE_X, SPEC.floor_y, SIDE_X, HEAD_Y), slate)
    door = [(-0.40, SPEC.floor_y), (0.40, SPEC.floor_y), (0.40, 0.30), (0.28, 0.44), (-0.28, 0.44), (-0.40, 0.30)]
    kit.rings(back, back.outline(door), ((0.10, 0.0, grey), (0.09, 0.05, grey), (0.02, 0.05, trim), (0.0, 0.004, dark)))
    face(back, door, slate, 0.004)
    back.box(-0.012, SPEC.floor_y, 0.012, 0.44, dark, dark, 0.004, 0.006, 0.0)
    rear = wall(s, (0.0, 0.0, BACK_Z), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0))
    rear.box(0.62, -0.30, 1.60, 0.42, paint("metal"), dark, 0.0, 0.030, 0.012)
    plate = kit.lifted(rear, 0.030)
    kit.lamp(plate, 0.72, 0.24, 1.00, 0.33, "red")
    kit.readout(plate, 1.12, 0.02, 1.48, 0.32, 0)
    kit.vent(plate, 0.72, -0.22, 1.00, 0.12, 6, metal)
    kit.seat(s, (0.0, 0.0, 0.42), 0.52)
    deck = wall(s, (0.0, SPEC.floor_y, 0.0), (1.0, 0.0, 0.0), (0.0, 0.0, 1.0), False)
    face(deck, rect(-SIDE_X, -1.3, SIDE_X, BACK_Z), dark)
    for x0, x1 in ((-0.98, -0.42), (-0.36, 0.36), (0.42, 0.98)):
        for z in (-0.72, -0.20, 0.32):
            deck.box(x0, z, x1, z + 0.46, paint("charcoal"), dark, 0.0, 0.012, 0.006)
    kit.stick(s, 0.0, -0.36, SPEC.floor_y, 0.46)


def interior() -> Mesh:
    """The interior round the eye, in cabin meters."""
    s = _Shell()
    _front(s)
    _dash(s)
    _sides(s)
    _over_and_aft(s)
    return s.mesh()


def lit(eye: Sequence[float] | np.ndarray) -> tuple[Mesh, np.ndarray]:
    """The interior where it stands in the hull, with its baked light."""
    return kit.lit(interior(), eye, SCALE, LAMPS)


def screens(eye: Sequence[float] | np.ndarray) -> dict[str, dict]:
    """The dash's screens for the hardpoints."""
    return kit.screens(SPEC, eye, SCALE, True)


def cabin(eye: np.ndarray) -> tuple[Mesh, np.ndarray, dict[str, dict]]:
    """The cabin for the asset's builder: its mesh, its light and its screens."""
    return *lit(eye), screens(eye)


__all__ = ["CABIN_LAMP", "EYE", "MIDDLE_PANE", "SCALE", "SIDE_PANE", "SPEC", "cabin", "interior", "lit", "panes", "screens"]
