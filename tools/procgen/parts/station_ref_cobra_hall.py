"""The reference Babylon 5's Cobra launch bay under each arm's row of doors (M10-T140), rebuilt after the maintainer's review
(2026-12-15) to the show's stills (``references/cobra bay interior references``): a cramped bay with a low ceiling, the structure a
few metres from each Starfury.

The doors are in the floor (the spin's down is out from the axis). A track runs down the bay's middle on the ceiling's beams, and
from it hang the launch carriages, after the show: a trolley on the track and a tall truss tower under it, a carriage a track slot,
the tower behind its fighter; the deck stays clear. Three posts come straight down from each tower's foot behind the fighter's
body; the one joint is a bearing at their feet, where the arm's crossbar turns. The arm bends 90 degrees from it into two bars that
run fore between the upper and lower wings, and at each bar's end a jaw bends in and squeezes the cockpit's side; nothing crosses
its front or top. The fighter turns nose down with the arm about the bearing (``PIVOT``, the layout's ``turn_pivot_m``, which
``LaunchSequence`` turns it about), and once it hangs nose down over its open door the jaws drop open (toward the nose) and it
slides off the bars and falls through; they fold back to 90 degrees as the arm returns. The slots are half the doors' pitch apart:
the first wave hangs over the doors, the second waits on the same track between them, aft of its door, and once the first wave has
gone and its arms are back up the whole track moves forward a slot, as a conveyor, bringing the second wave over the doors. Grey
metal everywhere; red lamps with some white beside the track while the doors are shut, all red while they are open; a red lamp on
each tower; hazard stripes, orange canisters and blue and green panel lights as the stills' small details.

Frames: the bay's (``hall``, ``lamps``) is the arm's with its origin on the doors' plane at the row's middle; a carriage's and its
arm's have their origin at the hang point of its slot, y out toward the deck; a jaw's is its hinge's.
"""

from __future__ import annotations

import math
from collections.abc import Sequence

import numpy as np

from ..core.geometry import Mesh
from . import station_ref_cobra as cobra
from .station_ref_cobra import (BLACK, BLUE, BRIGHT, DECK, GREEN, HAZARD, LAUNCHER, LAUNCHER_STEEL, MACHINERY, MARKER, ORANGE, RED,
                                STEEL, WHITE, _Builder)

CARRIAGE_KIND, ARM_KIND = "launch_carriage", "launch_arm"
JAW_KINDS = {1.0: "launch_jaw_xpos", -1.0: "launch_jaw_xneg"}  # the grip's two jaws, by the side of the arm's x they close from
SLOTS = 2 * (cobra.HATCHES - cobra.FIRST_HATCH)  # two fighters a door: the first wave over it, the second aft of it

# About the hang point (y out, toward the deck; the fighter's top faces -y, its nose -z): the ceiling's beams, the track under
# them on the bay's middle, a carriage's trolley on the track and the truss tower hanging from it, and the arm on its posts' feet.
FLOOR_Y = cobra.DECK_R - cobra.HANG_R
CEILING_Y = cobra.CEILING_R - cobra.HANG_R
CEILING_BEAM_M = 0.8
TRACK_W = 1.6  # the track's flanges, across
TRACK_Y = (CEILING_Y + CEILING_BEAM_M, CEILING_Y + CEILING_BEAM_M + 1.0)  # its top (on the beams) and underside
FLANGE_Y = TRACK_Y[1] - 0.2  # the top of its lower flange, where the trolleys' wheels run
TROLLEY_HALF = (1.2, 1.8)  # a trolley's half width and half length
TOWER_TOP_Y = TRACK_Y[1] + 0.4  # the tower's top, on the trolley's saddle
TOWER_X = (1.0, 1.4)  # a tower leg's inner and outer faces, either side of the arm's beam
LEG_Z = 0.45  # each leg's two chords, fore and aft of the tower's middle
TOWER_FOOT_Y = -4.2  # the foot's underside, 2.6 m over the cabin's top
# The arm's one joint: a bearing at the feet of the tower's three posts behind the fighter, across (along x), at the bars' level.
# The fighter turns nose down about it with the arm (``turn_pivot_m``); the tower and its posts stay put.
PIVOT = (0.1, 1.8)  # y and z from the hang point: nothing of the Starfury inside |x| 2.3 m lies past z 1.31
# The grip: the arm comes down behind the fighter and bends 90 degrees into two bars fore between the
# upper and lower wings, in the slot either side of the body (``FURY_SLOT``: from |x|, the slot's y span in the arm's frame);
# at each bar's fore end a jaw bends in and squeezes the cockpit's side, just aft of the canopy. Nothing crosses its front or top.
FURY_SLOT = ((1.85, (-0.306, 0.636)), (2.2, (-0.617, 0.73)))
BAR_X = (1.9, 2.2)  # a bar's inner and outer faces
BAR_Y = (-0.15, 0.35)  # its top and underside
GRIP_Z = (-2.95, -2.65)  # the jaws' span along the cockpit's side
PAD_IN = ((1.33, -2.95, -2.8), (1.42, -2.8, -2.65))  # a pad's inner face, stepped to the cockpit's taper aft, and its z span
PAD_X = 1.6  # the pads' outer face, where the jaw's beam meets them
PAD_Y = (-0.45, 0.3)  # the pads up and down the cockpit's side
JAW_HINGE = (BAR_X[1], 0.5 * sum(BAR_Y), GRIP_Z[1])  # a jaw's hinge (for the +x jaw; mirrored): upright, at its bar's fore end
JAW_OPEN_DEG = 90.0  # the jaws drop open toward the nose (down, once it hangs nose down), into line outside their bars
POST_X = ((-0.25, 0.25), (1.45, 1.85))  # the middle post and a side one (mirrored), each over a bearing on the crossbar
FURY_POD = (5.53, 3.21, 0.77)  # the Starfury's upper pods (``starfury_aurora_spec.FURY_POD``): the tower stands inside them


def slot_z() -> list[float]:
    """The track's slots at rest (station z), fore to aft: slot 2k over door k + 1 holds its first-wave fighter, slot 2k + 1 aft of it
    the second wave's, which the track brings forward onto the door."""
    first = cobra.door_centres()[0]
    return [first + cobra.TRACK_SLOT_M * j for j in range(SLOTS)]


def _stripes(b: _Builder, lo: Sequence[float], hi: Sequence[float], axis: int, pitch: float = 0.6) -> None:
    """A box from ``lo`` to ``hi`` painted in yellow and black bands along ``axis``."""
    n = max(1, round((hi[axis] - lo[axis]) / pitch))
    edges = np.linspace(lo[axis], hi[axis], n + 1)
    for k, (a, c) in enumerate(zip(edges[:-1], edges[1:], strict=True)):
        p, q = list(lo), list(hi)
        p[axis], q[axis] = float(a), float(c)
        b.box(p, q, HAZARD if k % 2 == 0 else BLACK)


def _web(b: _Builder, a: Sequence[float], c: Sequence[float], across: Sequence[float], panels: int, w: float = 0.22) -> None:
    """Zigzag bracing between the chords ``a``-``c`` and the same moved by ``across``."""
    a, c, off = np.asarray(a, dtype=float), np.asarray(c, dtype=float), np.asarray(across, dtype=float)
    for k in range(panels):
        p, q = a + (c - a) * k / panels, a + (c - a) * (k + 1) / panels
        b.bar(p + (off if k % 2 else 0.0), q + (0.0 if k % 2 else off), w, MACHINERY)


def _prism(b: _Builder, x: float, z: float, radius: float, ys: tuple[float, float], column: int, sides: int = 8) -> None:
    """An upright canister: an n-sided prism about the line (x, z) from ``ys[0]`` to ``ys[1]``, capped."""
    ring = [(x + radius * math.cos(2.0 * math.pi * k / sides), z + radius * math.sin(2.0 * math.pi * k / sides)) for k in range(sides)]
    y0, y1 = ys
    for k in range(sides):
        (xa, za), (xc, zc) = ring[k], ring[(k + 1) % sides]
        b.quad([[xa, y0, za], [xc, y0, zc], [xc, y1, zc], [xa, y1, za]], (0.5 * (xa + xc) - x, 0.0, 0.5 * (za + zc) - z), column)
    for y, facing in ((y0, -1.0), (y1, 1.0)):
        for k in range(1, sides - 1):
            pts = [[ring[0][0], y, ring[0][1]], [ring[k][0], y, ring[k][1]], [ring[k + 1][0], y, ring[k + 1][1]],
                   [ring[k + 1][0], y, ring[k + 1][1]]]
            b.quad(pts, (0.0, facing * math.copysign(1.0, y1 - y0), 0.0), column)


def _sbox(b: _Builder, p: Sequence[float], q: Sequence[float], column: int) -> None:
    """A box between two corners in any order."""
    b.box(np.minimum(p, q), np.maximum(p, q), column)


def carriage() -> Mesh:
    """One launch carriage: a trolley on the ceiling's track and a truss tower hanging from it behind the fighter: two braced legs,
    an X between their tops, a crossbeam with a red lamp (the show's tower), a spine down the middle and hydraulic rods on the legs'
    feet; from the foot three posts straight down to the bearings the arm turns in. It runs along the track a slot with the
    conveyor and stands still while its arm turns the fighter (``StationLaunchHall``)."""
    b = _Builder()
    tw, tl = TROLLEY_HALF
    half = 0.5 * TRACK_W
    # The trolley: side plates outside the track's flanges, a saddle under it, wheels on its lower flange.
    for s in (-1.0, 1.0):
        _sbox(b, (s * (half + 0.05), TRACK_Y[0] + 0.15, -tl), (s * tw, TRACK_Y[1] + 0.4, tl), LAUNCHER_STEEL)
        for zw in (-tl + 0.5, tl - 0.5):
            _sbox(b, (s * 0.25, FLANGE_Y - 0.4, zw - 0.35), (s * 0.6, FLANGE_Y, zw + 0.35), LAUNCHER)  # a wheel on the flange
            _sbox(b, (s * 0.6, FLANGE_Y - 0.3, zw - 0.1), (s * (half + 0.05), FLANGE_Y - 0.1, zw + 0.1), BRIGHT)  # its axle
    _sbox(b, (-tw, TRACK_Y[1] + 0.05, -tl), (tw, TRACK_Y[1] + 0.4, tl), LAUNCHER)
    _stripes(b, (-tw - 0.02, TRACK_Y[1] + 0.12, -tl - 0.02), (tw + 0.02, TRACK_Y[1] + 0.33, tl + 0.02), 0, 0.6)
    # The legs from the saddle down: each two chords with a zigzag between them, fore to aft; a cap plate over them.
    x0, x1 = TOWER_X
    _sbox(b, (-x1 - 0.1, TOWER_TOP_Y - 0.05, -LEG_Z - 0.2), (x1 + 0.1, TOWER_TOP_Y + 0.2, LEG_Z + 0.2), LAUNCHER)
    for s in (-1.0, 1.0):
        for zc in (-LEG_Z, LEG_Z):
            _sbox(b, (s * x0, TOWER_TOP_Y + 0.2, zc - 0.13), (s * x1, TOWER_FOOT_Y, zc + 0.13), LAUNCHER)
        xm = s * 0.5 * (x0 + x1)
        _web(b, (xm, TOWER_TOP_Y + 0.3, -LEG_Z), (xm, TOWER_FOOT_Y - 0.5, -LEG_Z), (0.0, 0.0, 2.0 * LEG_Z), 7, 0.13)
        # Hydraulic rods on the foot's outer face.
        for zr in (-0.2, 0.2):
            _sbox(b, (s * x1, -5.6, zr - 0.06), (s * (x1 + 0.12), TOWER_FOOT_Y - 0.4, zr + 0.06), BRIGHT)
            _sbox(b, (s * x1, -5.75, zr - 0.1), (s * (x1 + 0.16), -5.55, zr + 0.1), LAUNCHER)
    cross = (-6.4, -6.1)
    for zc in (-LEG_Z, LEG_Z):  # the X between the legs' tops, on both faces, and the crossbeam under it
        b.bar((-x0, TOWER_TOP_Y + 0.25, zc), (x0, cross[0], zc), 0.18, LAUNCHER)
        b.bar((x0, TOWER_TOP_Y + 0.25, zc), (-x0, cross[0], zc), 0.18, LAUNCHER)
    _sbox(b, (-x1, cross[0], -LEG_Z - 0.15), (x1, cross[1], LEG_Z + 0.15), LAUNCHER)
    for zc in (-1.0, 1.0):  # the red lamp on the crossbeam, fore and aft
        _sbox(b, (-0.25, cross[0] + 0.03, zc * (LEG_Z + 0.15)), (0.25, cross[1] - 0.03, zc * (LEG_Z + 0.27)), RED)
    # The foot: a crosshead joining the legs, a spine up the middle to the crossbeam, a red marker on each leg.
    _sbox(b, (-x1 - 0.1, TOWER_FOOT_Y - 0.4, -LEG_Z - 0.2), (x1 + 0.1, TOWER_FOOT_Y, LEG_Z + 0.2), LAUNCHER)
    _stripes(b, (-x1 - 0.12, TOWER_FOOT_Y - 0.3, -LEG_Z - 0.22), (x1 + 0.12, TOWER_FOOT_Y - 0.1, LEG_Z + 0.22), 0, 0.5)
    _sbox(b, (-0.32, cross[1], -0.32), (0.32, TOWER_FOOT_Y - 0.4, 0.32), LAUNCHER_STEEL)
    _sbox(b, (-0.26, TOWER_TOP_Y + 0.2, -0.26), (0.26, cross[0], 0.26), LAUNCHER_STEEL)
    for s in (-1.0, 1.0):
        _sbox(b, (s * x1, -7.0, -0.15), (s * (x1 + 0.08), -6.7, 0.15), MARKER)
    # Three posts straight down from the foot behind the fighter, X braces between them, a bearing on the crossbar at each foot.
    py, y0 = PIVOT[0], BAR_Y[0]
    for s in (-1.0, 1.0):
        for (xa, xc) in POST_X:
            _sbox(b, (s * xa, TOWER_FOOT_Y - 0.4, -0.25), (s * xc, y0 - 0.25, 0.25), LAUNCHER)
            _sbox(b, (s * (xa - 0.05), y0 - 0.25, -0.35), (s * (xc + 0.05), BAR_Y[1] + 0.2, 0.35), BRIGHT)
        for zc in (-0.2, 0.2):
            b.bar((s * 0.25, TOWER_FOOT_Y - 0.1, zc), (s * POST_X[1][0], y0 - 0.4, zc), 0.14, LAUNCHER)
            b.bar((s * POST_X[1][0], TOWER_FOOT_Y - 0.1, zc), (s * 0.25, y0 - 0.4, zc), 0.14, LAUNCHER)
    _stripes(b, (-POST_X[1][1] - 0.02, TOWER_FOOT_Y - 0.3, -0.27), (POST_X[1][1] + 0.02, TOWER_FOOT_Y - 0.1, 0.27), 0, 0.5)
    _sbox(b, (-POST_X[1][1], TOWER_FOOT_Y - 0.4, -0.3), (POST_X[1][1], TOWER_FOOT_Y, 0.3), LAUNCHER)  # the foot's crosshead, wide
    b.verts = [np.asarray(v, dtype=float) + (0.0, 0.0, PIVOT[1]) for v in b.verts]  # the tower over the bearing, aft of the body
    return b.mesh()


def launch_arm() -> Mesh:
    """One carriage's arm holding its fighter stored, bent 90 degrees from the tower's posts: a crossbar turning in the bearings at
    the posts' feet behind the fighter, and from its ends a lattice bar fore along each side between the upper and lower wings to
    the cockpit, where its jaw (``jaw``) bends in onto the cockpit's side. Nothing crosses the cockpit's front or top. It turns
    the fighter nose down about the bearings (a quarter turn about +x through ``PIVOT``); the fighter slides out nose first along
    the bars once the jaws open."""
    b = _Builder()
    z = PIVOT[1]
    y0, y1 = BAR_Y
    _sbox(b, (-BAR_X[1], y0, z - 0.25), (BAR_X[1], y1, z + 0.25), LAUNCHER)  # the crossbar
    for s in (-1.0, 1.0):
        x0, x1 = s * BAR_X[0], s * BAR_X[1]
        xm = 0.5 * (x0 + x1)
        # The bar: two chords and a zigzag between them, from the crossbar fore to the jaw's knuckle.
        _sbox(b, (x0, y0, GRIP_Z[1]), (x1, y0 + 0.14, z), LAUNCHER)
        _sbox(b, (x0, y1 - 0.14, GRIP_Z[1]), (x1, y1, z), LAUNCHER)
        _web(b, (xm, y0 + 0.07, GRIP_Z[1] + 0.1), (xm, y0 + 0.07, z - 0.25), (0.0, y1 - y0 - 0.14, 0.0), 9, 0.1)
        # The knuckle round the jaw's hinge at the bar's fore end, and a marker on the bar.
        _sbox(b, (s * (BAR_X[1] - 0.12), y0 - 0.05, GRIP_Z[1] - 0.08), (s * (BAR_X[1] + 0.08), y1 + 0.05, GRIP_Z[1] + 0.14), BRIGHT)
        _sbox(b, (x1, y0 + 0.14, -1.2), (s * (BAR_X[1] + 0.04), y1 - 0.14, -0.9), MARKER)
    return b.mesh()


def jaw(side: float) -> Mesh:
    """One jaw of the grip, closed, in its hinge's frame (the hinge upright, along y, at the origin; ``JAW_HINGE`` in the arm's
    frame): a beam bent 90 degrees in from its bar's fore end, and a pad that squeezes the cockpit's side. ``side`` +1 grips from
    +x. It drops open toward the nose about the hinge, into line outside its bar, and folds back once the fighter is gone."""
    b = _Builder()
    hx, hy, hz = JAW_HINGE
    _sbox(b, (side * (PAD_X - hx), BAR_Y[0] - hy, GRIP_Z[0] - hz), (0.0, BAR_Y[1] - hy, 0.0), LAUNCHER_STEEL)
    for x_in, za, zb in PAD_IN:
        _sbox(b, (side * (x_in - hx), PAD_Y[0] - hy, za - hz), (side * (PAD_X - hx), PAD_Y[1] - hy, zb - hz), BLACK)
    return b.mesh()


def _frame() -> tuple[float, list[float], list[float]]:
    """The bay's middle along the arm, and the doors' and track slots' places about it."""
    z0, z1 = cobra.hall_z()
    mid = 0.5 * (z0 + z1)
    return mid, [z - mid for z in cobra.door_centres()], [z - mid for z in slot_z()]


def _posts(slots: Sequence[float], za: float, zb: float) -> list[float]:
    """The wall posts and ceiling beams: midway between the track's slots (the parking slot fore of the first included), and at the ends."""
    mids = [s - 0.5 * cobra.TRACK_SLOT_M for s in slots] + [slots[-1] + 0.5 * cobra.TRACK_SLOT_M]
    return [za + 0.6] + [p for p in mids if za + 1.5 < p < zb - 1.5] + [zb - 0.6]


def hall() -> Mesh:
    """One arm's bay in its frame (y out from the axis: the bay lies at -y): its box, the floor with a well under each door, the
    leaves' slot beside each door, the track's rails, the girders, catwalks and ceiling beams, and the details: hazard stripes, orange
    canisters, blue and green panel lights and the red markers that stay lit (the lamps are ``lamps``)."""
    z0, z1 = cobra.hall_z()
    mid, doors, slots = _frame()
    za, zb = z0 - mid, z1 - mid
    x, xs = cobra.HALL_HALF_X, cobra.SLOT_HALF_X
    deck, plate, ceiling = cobra.DECK_R - cobra.DOOR_R, cobra.PLATE_R - cobra.DOOR_R - 0.05, cobra.CEILING_R - cobra.DOOR_R
    hx, hz = cobra.OPEN_HALF
    wx = cobra.WELL_HALF[0]
    posts = _posts(slots, za, zb)
    b = _Builder()
    b.quad([[-x, ceiling, za], [x, ceiling, za], [x, ceiling, zb], [-x, ceiling, zb]], (0.0, 1.0, 0.0), STEEL)
    for s in (-1.0, 1.0):
        b.quad([[s * x, ceiling, za], [s * x, deck, za], [s * x, deck, zb], [s * x, ceiling, zb]], (-s, 0.0, 0.0), STEEL)
    for z, s in ((za, 1.0), (zb, -1.0)):
        b.quad([[-x, ceiling, z], [x, ceiling, z], [x, deck, z], [-x, deck, z]], (0.0, 0.0, s), STEEL)
    # The floor (the deck's underside) with the wells: strips between them along the arm, bands beside them.
    cuts = [za] + [v for d in doors for v in (d - hz, d + hz)] + [zb]
    for a, c in zip(cuts[0::2], cuts[1::2], strict=True):
        b.quad([[-x, deck, a], [x, deck, a], [x, deck, c], [-x, deck, c]], (0.0, -1.0, 0.0), DECK)
    for d in doors:
        for s in (-1.0, 1.0):
            # Past the rim's stripe, whose underside is the floor there.
            b.quad([[s * (wx + 0.8), deck, d - hz], [s * x, deck, d - hz], [s * x, deck, d + hz], [s * (wx + 0.8), deck, d + hz]],
                   (0.0, -1.0, 0.0), DECK)
            # The slot the leaves slide into: its floor (the deck's top, past the rim's stripe), its roof (the plate's underside), its
            # far wall.
            b.quad([[s * (wx + 0.8), deck + 0.01, d - hz], [s * xs, deck + 0.01, d - hz], [s * xs, deck + 0.01, d + hz],
                    [s * (wx + 0.8), deck + 0.01, d + hz]], (0.0, 1.0, 0.0), STEEL)
            b.quad([[s * hx, plate, d - hz], [s * xs, plate, d - hz], [s * xs, plate, d + hz], [s * hx, plate, d + hz]], (0.0, -1.0, 0.0), STEEL)
            b.quad([[s * xs, deck, d - hz], [s * xs, plate, d - hz], [s * xs, plate, d + hz], [s * xs, deck, d + hz]], (-s, 0.0, 0.0), STEEL)
            # The well's rim striped, in the bay up to the slot's floor and between the stripes fore and aft, and on that floor: no
            # two of the stripes' faces in one plane, nor one just under the floor.
            rim = (min(s * wx, s * (wx + 0.8)), max(s * wx, s * (wx + 0.8)))
            _stripes(b, (rim[0], deck - 0.06, d - hz + 0.8), (rim[1], deck + 0.01, d + hz - 0.8), 2)
            _stripes(b, (rim[0], deck + 0.01, d - hz), (rim[1], deck + 0.05, d + hz), 2)
        for z, s in ((d - hz, 1.0), (d + hz, -1.0)):
            b.quad([[-xs, deck, z], [xs, deck, z], [xs, plate + 0.05, z], [-xs, plate + 0.05, z]], (0.0, 0.0, s), MACHINERY)
            _stripes(b, (-wx - 0.8, deck - 0.06, min(z, z + s * 0.8)), (wx + 0.8, deck + 0.01, max(z, z + s * 0.8)), 0)
    hang = cobra.HANG_R - cobra.DOOR_R
    t0, t1 = hang + TRACK_Y[0], hang + TRACK_Y[1]
    # The track down the bay's middle, on the ceiling's beams: an I-beam whose lower flange carries the trolleys' wheels.
    half = 0.5 * TRACK_W
    b.box((-half, t0, za), (half, t0 + 0.2, zb), MACHINERY)
    b.box((-0.15, t0 + 0.2, za), (0.15, t1 - 0.2, zb), MACHINERY)
    b.box((-half, t1 - 0.2, za), (half, t1, zb), STEEL)
    for s in (-1.0, 1.0):
        lo, hi = sorted((s * 0.15, s * (half - 0.1)))
        for p in posts:  # stiffeners at each beam
            b.box((lo, t0 + 0.2, p - 0.12), (hi, t1 - 0.2, p + 0.12), MACHINERY)
        _walls(b, s, posts, za, zb, deck, ceiling)
    for p in posts:
        b.box((-x, ceiling, p - 0.45), (x, ceiling + CEILING_BEAM_M, p + 0.45), MACHINERY)
    for xg in (-14.0, -6.0, 6.0, 14.0):
        b.box((xg - 0.4, ceiling, za), (xg + 0.4, ceiling + 0.6, zb), MACHINERY)
    _details(b, doors, slots, deck)
    return b.mesh()


def _walls(b: _Builder, s: float, posts: Sequence[float], za: float, zb: float, deck: float, ceiling: float) -> None:
    """One side wall's girders: posts, bracing, a beam, a catwalk with its rail, pipes, and a red marker on each post."""
    x = cobra.HALL_HALF_X
    lo, hi = sorted((s * x, s * (x - 1.0)))
    for p in posts:
        b.box((lo, ceiling, p - 0.5), (hi, deck, p + 0.5), MACHINERY)
        b.box((min(s * (x - 1.0), s * (x - 1.06)), -12.4, p - 0.25), (max(s * (x - 1.0), s * (x - 1.06)), -12.0, p + 0.25), MARKER)
    for pa, pb in zip(posts[:-1], posts[1:], strict=True):
        for ya, yb in ((deck - 1.0, -9.0), (-9.0, ceiling + 1.0)):
            b.bar((s * (x - 0.5), ya, pa + 0.5), (s * (x - 0.5), yb, pb - 0.5), 0.3, MACHINERY)
            b.bar((s * (x - 0.5), ya, pb - 0.5), (s * (x - 0.5), yb, pa + 0.5), 0.3, MACHINERY)
    b.box((lo, -9.4, za), (hi, -8.6, zb), MACHINERY)
    walk = sorted((s * 14.0, s * (x - 1.0)))
    b.box((walk[0], -6.0, za), (walk[1], -5.8, zb), STEEL)  # the catwalk
    edge = sorted((s * 14.0, s * 14.1))
    b.box((edge[0], -6.05, za), (edge[1], -5.95, zb), HAZARD)
    b.box((edge[0], -7.15, za), (edge[1], -7.0, zb), MACHINERY)  # its rail
    for p in posts:
        b.box((edge[0], -7.0, p - 0.06), (edge[1], -6.0, p + 0.06), MACHINERY)
    for y in (-2.3, -2.9):
        b.box(sorted((s * (x - 0.75), s * (x - 1.05)))[:1] + [y - 0.15, za], sorted((s * (x - 0.75), s * (x - 1.05)))[1:] + [y + 0.15, zb],
              STEEL)  # pipes


def _details(b: _Builder, doors: Sequence[float], slots: Sequence[float], deck: float) -> None:
    """The stills' small things: orange canisters between the doors, a console with a blue panel by each door and a blue floor panel
    striped green and black beside the track."""
    x = cobra.HALL_HALF_X
    for s in (-1.0, 1.0):
        for z in slots[1::2]:
            for dz in (-1.0, 1.0):
                _prism(b, s * 14.9, z + dz, 0.6, (deck, deck - 2.4), ORANGE)
                _prism(b, s * 14.9, z + dz, 0.62, (deck - 1.5, deck - 1.8), BLACK)
        for d in doors:
            lo, hi = sorted((s * x, s * (x - 1.0)))
            b.box((lo, -3.2, d - 1.6), (hi, -1.0, d + 1.6), STEEL)  # the console
            face = sorted((s * (x - 1.0), s * (x - 1.05)))
            b.box((face[0], -2.8, d - 1.2), (face[1], -1.6, d + 1.2), BLUE)
            for k in range(3):
                b.box((face[0] - s * 0.03 if s < 0 else face[0], -3.1, d - 1.2 + 0.9 * k), (face[1] + 0.03, -2.9, d - 0.8 + 0.9 * k), GREEN)
            panel = sorted((s * 13.9, s * 14.9))
            b.box((panel[0], deck - 0.04, d - 3.0), (panel[1], deck, d + 3.0), BLUE)
            for k in range(6):
                b.box((panel[0], deck - 0.05, d + 3.0 + 0.4 * k), (panel[1], deck, d + 3.4 + 0.4 * k), GREEN if k % 2 == 0 else BLACK)


def lamps(open_doors: bool) -> Mesh:
    """One bay's point lamps, in ``hall``'s frame: beside the track under each ceiling beam, under the ceiling's girders and on the
    wall posts. With the doors shut red, every other track lamp white (the show's red bay with some white); with them open all red."""
    z0, z1 = cobra.hall_z()
    mid, _, slots = _frame()
    x = cobra.HALL_HALF_X
    ceiling = cobra.CEILING_R - cobra.DOOR_R
    t0 = cobra.HANG_R - cobra.DOOR_R + TRACK_Y[0]
    b = _Builder()
    for k, p in enumerate(_posts(slots, z0 - mid, z1 - mid)):
        for s in (-1.0, 1.0):
            paint = RED if open_doors or (k + (s > 0)) % 2 == 0 else WHITE
            lo, hi = sorted((s * 1.3, s * 1.9))
            b.box((lo, t0 + 0.05, p - 0.3), (hi, t0 + 0.4, p + 0.3), paint)
        for xl in (-6.0, 6.0):
            b.box((xl - 0.3, ceiling + 0.6, p - 0.3), (xl + 0.3, ceiling + 1.0, p + 0.3), RED)
        for s in (-1.0, 1.0):
            lo, hi = sorted((s * (x - 1.0), s * (x - 1.4)))
            b.box((lo, -14.4, p - 0.35), (hi, -13.7, p + 0.35), RED)
    return b.mesh()


__all__ = ["ARM_KIND", "BAR_X", "BAR_Y", "CARRIAGE_KIND", "CEILING_BEAM_M", "CEILING_Y", "FLANGE_Y", "FLOOR_Y", "FURY_POD", "FURY_SLOT",
           "GRIP_Z", "JAW_HINGE", "JAW_KINDS", "JAW_OPEN_DEG", "PAD_IN", "PAD_X", "PAD_Y", "PIVOT", "POST_X", "SLOTS", "TOWER_FOOT_Y",
           "TOWER_X", "TRACK_W", "TRACK_Y", "carriage", "hall", "jaw", "lamps", "launch_arm", "slot_z"]
