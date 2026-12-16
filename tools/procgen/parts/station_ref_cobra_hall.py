"""The reference Babylon 5's Cobra launch bay under each arm's row of doors (M10-T140), rebuilt after the maintainer's review
(2026-12-15) to the show's stills (``references/cobra bay interior references``): a cramped bay with a low ceiling, the structure a
few metres from each Starfury.

The doors are in the floor (the spin's down is out from the axis). Two I-beam rails run down the arm under the ceiling's beams:
the track. From it hang the launch carriages, as the 8 km station's bay holds its fighters from above: trolleys on the rails, a
bridge between them and a heavy truss tower down from each to a bearing beside the fighter, a carriage a track slot; the deck stays
clear. Each holds its Starfury over its door in its launch arm, a clamp over the fighter's back (a lattice bar across over the
upper pods, pads on the pods) on side arms turning in the towers' bearings, which turns the fighter nose down through the open
door and lets it go down the rail. The slots are half the doors' pitch apart: the first wave hangs over the
doors, the second waits on the same track between them, aft of its door, and once the first wave has gone and its arms are back up the
whole track moves forward a slot, as a conveyor, bringing the second wave over the doors. Grey metal everywhere, lit red with some
violet-white while the doors are shut and red while they are open; hazard stripes, orange canisters and blue and green panel lights
as the stills' small details.

Frames: the bay's (``hall``, ``lamps``) is the arm's with its origin on the doors' plane at the row's middle; a carriage's and its
arm's has its origin on the turn's axis (the hang point) at its slot, y out toward the deck.
"""

from __future__ import annotations

import math
from collections.abc import Sequence

import numpy as np

from ..core.geometry import Mesh
from . import station_ref_cobra as cobra
from .station_ref_cobra import BLACK, BLUE, DECK, GREEN, HAZARD, MACHINERY, MARKER, ORANGE, RED, STEEL, WHITE, _Builder

CARRIAGE_KIND, ARM_KIND = "launch_carriage", "launch_arm"
SLOTS = 2 * (cobra.HATCHES - cobra.FIRST_HATCH)  # two fighters a door: the first wave over it, the second aft of it

# About the hang point (y out, toward the deck): the ceiling's beams, the track's rails under them, the carriage's trolleys, bridge
# and towers, and the arm's bearings, side arms and clamp. The towers hang 4.2 m beside a Starfury's wings.
FLOOR_Y = cobra.DECK_R - cobra.HANG_R
CEILING_Y = cobra.CEILING_R - cobra.HANG_R
CEILING_BEAM_M = 0.8
TRACK_X, TRACK_W = 12.7, 1.0  # each rail's middle across the arm and its flanges' width
TRACK_Y = (CEILING_Y + CEILING_BEAM_M, CEILING_Y + CEILING_BEAM_M + 0.8)  # a rail's top (on the beams) and underside
FLANGE_Y = TRACK_Y[1] - 0.2  # the top of its lower flange, where the trolleys' wheels run
TOWER_X = (11.9, 13.5)
LEG_Z = 2.2
BRIDGE_Y = (-8.7, -7.9)  # the bridge's top and underside, toward the axis
TOWER_FOOT_Y = 1.6  # the towers end a little past the bearings, far off the deck
HUB_X = (9.6, 11.9)
SIDE_X = (10.1, 11.1)
# The Starfury's upper pods in its own frame (+y its top: ``cobra_bay.FURY_POD``): |x|, top, z. The clamp's pads sit on their tops.
FURY_POD = (5.53, 3.21, 0.77)
CLAMP_Y = (-(FURY_POD[1] + 1.4), -(FURY_POD[1] + 0.8))  # the clamp's bar across over the pods, toward the axis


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


def carriage() -> Mesh:
    """One launch carriage at rest, hung from the track: a trolley on each rail, the bridge between them clear over the fighter's
    turn, and a truss tower down from each trolley to the bearing for the arm at the hang point."""
    b = _Builder()
    top, under = BRIDGE_Y
    x0, x1 = TOWER_X
    plate_top = TRACK_Y[0] + 0.2
    for s in (-1.0, 1.0):
        lo_x, hi_x = sorted((s * x0, s * x1))
        # The trolley: side plates either side of the rail's lower flange, a saddle under it, wheels on it.
        for xp in (TRACK_X - 0.5 * TRACK_W - 0.35, TRACK_X + 0.5 * TRACK_W):
            lo, hi = sorted((s * xp, s * (xp + 0.35)))
            b.box((lo, plate_top, -3.0), (hi, under, 3.0), STEEL)
        lo, hi = sorted((s * (TRACK_X - 0.5 * TRACK_W - 0.35), s * (TRACK_X + 0.5 * TRACK_W + 0.35)))
        b.box((lo, TRACK_Y[1] + 0.05, -3.0), (hi, under, 3.0), MACHINERY)
        _stripes(b, (lo - 0.02, TRACK_Y[1] + 0.25, -3.0), (hi + 0.02, TRACK_Y[1] + 0.55, 3.0), 2)
        for xw in (TRACK_X - 0.45, TRACK_X + 0.2):
            for zw in (-LEG_Z, LEG_Z):
                lo, hi = sorted((s * xw, s * (xw + 0.25)))
                b.box((lo, plate_top + 0.05, zw - 0.45), (hi, FLANGE_Y, zw + 0.45), MACHINERY)  # a wheel on the flange
        # The tower: four legs from the trolley down past the bearing, braced on every face, and the cross-head round the bearing.
        for xl in (x0, x1):
            for zl in (-LEG_Z, LEG_Z):
                b.box((s * xl - 0.3, under, zl - 0.3), (s * xl + 0.3, TOWER_FOOT_Y, zl + 0.3), MACHINERY)
            _web(b, (s * xl, TOWER_FOOT_Y - 0.3, -LEG_Z), (s * xl, under + 0.3, -LEG_Z), (0.0, 0.0, 2.0 * LEG_Z), 5)
        for zl in (-LEG_Z, LEG_Z):
            _web(b, (lo_x, TOWER_FOOT_Y - 0.3, zl), (lo_x, under + 0.3, zl), (hi_x - lo_x, 0.0, 0.0), 6, 0.18)
        b.box((lo_x - 0.05, -1.3, -LEG_Z - 0.35), (hi_x + 0.05, 1.3, LEG_Z + 0.35), MACHINERY)  # the cross-head round the bearing
        _stripes(b, (lo_x - 0.1, TOWER_FOOT_Y, -LEG_Z - 0.4), (hi_x + 0.1, TOWER_FOOT_Y + 0.4, LEG_Z + 0.4), 2)  # its foot
        b.box((min(s * x1, s * (x1 + 0.15)), -4.3, -0.3), (max(s * x1, s * (x1 + 0.15)), -3.9, 0.3), MARKER)
    inner = TRACK_X - 0.5 * TRACK_W - 0.35
    for zl in (-LEG_Z, LEG_Z):  # the bridge: two chords across between the trolleys, braced
        b.box((-inner, top, zl - 0.3), (inner, top + 0.35, zl + 0.3), MACHINERY)
        b.box((-inner, under - 0.35, zl - 0.3), (inner, under, zl + 0.3), MACHINERY)
        _web(b, (-inner + 0.3, top + 0.2, zl), (inner - 0.3, top + 0.2, zl), (0.0, under - top - 0.4, 0.0), 12, 0.18)
        b.box((-0.3, under, zl - 0.3), (0.3, under + 0.15, zl + 0.3), MARKER)
    for xt in (-inner + 0.3, -4.0, 4.0, inner - 0.3):
        b.box((xt - 0.25, top, -LEG_Z), (xt + 0.25, top + 0.3, LEG_Z), MACHINERY)
    return b.mesh()


def launch_arm() -> Mesh:
    """One carriage's launch arm holding its fighter stored: a bearing in each tower, a lattice side arm up from each to the clamp, a
    lattice bar across over the fighter's upper pods with links and pads down onto their tops. Over the fighter's span it stays above
    the pods, so once turned it lies fore of them and the fighter drops clear. It turns about +x through the bearings."""
    b = _Builder()
    y0, y1 = CLAMP_Y
    px, pod_top, pz = FURY_POD
    for s in (-1.0, 1.0):
        lo, hi = sorted((s * HUB_X[0], s * HUB_X[1]))
        b.box((lo, -1.0, -1.0), (hi, 1.0, 1.0), MACHINERY)  # the bearing
        lo, hi = sorted((s * SIDE_X[0], s * SIDE_X[1]))
        for zc in (pz - 0.9, pz + 0.9):
            b.box((lo, y0, zc - 0.25), (hi, 0.8, zc + 0.25), MACHINERY)  # the side arm's chords
        _web(b, (s * 0.5 * (SIDE_X[0] + SIDE_X[1]), 0.6, pz - 0.9), (s * 0.5 * (SIDE_X[0] + SIDE_X[1]), y0 + 0.3, pz - 0.9),
             (0.0, 0.0, 1.8), 5, 0.2)
        face = sorted((s * SIDE_X[1], s * (SIDE_X[1] + 0.05)))
        _stripes(b, (face[0], y0 + 0.6, pz - 1.15), (face[1], -1.2, pz + 1.15), 1, 0.7)  # striped on its outer face
        b.bar((s * SIDE_X[0], y0 + 1.6, pz), (s * (SIDE_X[0] - 1.8), y1, pz), 0.4, MACHINERY)  # its gusset into the bar
        lo, hi = sorted((s * (px - 0.35), s * (px + 0.35)))
        b.box((lo, y1, pz - 0.35), (hi, -(pod_top + 0.06), pz + 0.35), STEEL)  # the link down to the pod
        b.box((lo, -(pod_top + 0.06), pz - 0.3), (hi, -(pod_top + 0.01), pz + 0.3), BLACK)  # its pad on the pod's top
        lo, hi = sorted((s * (px + 0.35), s * (px + 0.65)))
        b.box((lo, y0 + 0.1, pz - 0.25), (hi, y0 + 0.5, pz + 0.25), MARKER)
    for zc in (pz - 0.5, pz + 0.5):  # the bar across: two chords, braced
        b.box((-SIDE_X[1], y0, zc - 0.2), (SIDE_X[1], y0 + 0.25, zc + 0.2), MACHINERY)
        b.box((-SIDE_X[1], y1 - 0.25, zc - 0.2), (SIDE_X[1], y1, zc + 0.2), MACHINERY)
        _web(b, (-SIDE_X[0], y0 + 0.12, zc), (SIDE_X[0], y0 + 0.12, zc), (0.0, y1 - y0 - 0.24, 0.0), 14, 0.16)
    _stripes(b, (-SIDE_X[0], y0 - 0.05, pz - 0.7), (SIDE_X[0], y0, pz + 0.7), 0, 0.9)  # the bar's back
    b.box((-1.4, y0 - 0.8, pz - 1.2), (1.4, y0, pz + 1.2), MACHINERY)  # the clamp's head, where its rams sit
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
            b.quad([[s * wx, deck, d - hz], [s * x, deck, d - hz], [s * x, deck, d + hz], [s * wx, deck, d + hz]], (0.0, -1.0, 0.0), DECK)
            # The slot the leaves slide into: its floor (the deck's top), its roof (the plate's underside), its far wall.
            b.quad([[s * wx, deck + 0.01, d - hz], [s * xs, deck + 0.01, d - hz], [s * xs, deck + 0.01, d + hz],
                    [s * wx, deck + 0.01, d + hz]], (0.0, 1.0, 0.0), STEEL)
            b.quad([[s * hx, plate, d - hz], [s * xs, plate, d - hz], [s * xs, plate, d + hz], [s * hx, plate, d + hz]], (0.0, -1.0, 0.0), STEEL)
            b.quad([[s * xs, deck, d - hz], [s * xs, plate, d - hz], [s * xs, plate, d + hz], [s * xs, deck, d + hz]], (-s, 0.0, 0.0), STEEL)
            # The well's rim striped, in the bay and on the slot's floor.
            _stripes(b, (min(s * wx, s * (wx + 0.8)), deck - 0.06, d - hz), (max(s * wx, s * (wx + 0.8)), deck, d + hz), 2)
            _stripes(b, (min(s * wx, s * (wx + 0.8)), deck + 0.01, d - hz), (max(s * wx, s * (wx + 0.8)), deck + 0.05, d + hz), 2)
        for z, s in ((d - hz, 1.0), (d + hz, -1.0)):
            b.quad([[-xs, deck, z], [xs, deck, z], [xs, plate + 0.05, z], [-xs, plate + 0.05, z]], (0.0, 0.0, s), MACHINERY)
            _stripes(b, (-wx - 0.8, deck - 0.06, min(z, z + s * 0.8)), (wx + 0.8, deck, max(z, z + s * 0.8)), 0)
    hang = cobra.HANG_R - cobra.DOOR_R
    t0, t1 = hang + TRACK_Y[0], hang + TRACK_Y[1]
    for s in (-1.0, 1.0):
        # The track's rail under the ceiling's beams: an I-beam, its lower flange striped on its underside.
        lo, hi = sorted((s * (TRACK_X - 0.5 * TRACK_W), s * (TRACK_X + 0.5 * TRACK_W)))
        b.box((lo, t0, za), (hi, t0 + 0.2, zb), MACHINERY)
        b.box((s * TRACK_X - 0.15, t0 + 0.2, za), (s * TRACK_X + 0.15, t1 - 0.2, zb), MACHINERY)
        b.box((lo, t1 - 0.2, za), (hi, t1, zb), STEEL)
        _stripes(b, (lo, t1, za), (hi, t1 + 0.04, zb), 2, 1.2)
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
    """One bay's point lamps, in ``hall``'s frame: under the ceiling's girders over the track and on the wall posts. With the doors
    shut red with every other ceiling lamp violet-white, as the stills; with them open all red."""
    z0, z1 = cobra.hall_z()
    mid, _, slots = _frame()
    x = cobra.HALL_HALF_X
    ceiling = cobra.CEILING_R - cobra.DOOR_R
    b = _Builder()
    for k, p in enumerate(_posts(slots, z0 - mid, z1 - mid)):
        for xl in (-6.0, 6.0):
            paint = RED if open_doors or (k + (xl > 0)) % 2 == 0 else WHITE
            b.box((xl - 0.3, ceiling + 0.6, p - 0.3), (xl + 0.3, ceiling + 1.0, p + 0.3), paint)
        for s in (-1.0, 1.0):
            lo, hi = sorted((s * (x - 1.0), s * (x - 1.4)))
            b.box((lo, -14.4, p - 0.35), (hi, -13.7, p + 0.35), RED)
    return b.mesh()


__all__ = ["ARM_KIND", "BRIDGE_Y", "CARRIAGE_KIND", "CEILING_BEAM_M", "CEILING_Y", "CLAMP_Y", "FLANGE_Y", "FLOOR_Y", "FURY_POD", "HUB_X",
           "SIDE_X", "SLOTS", "TOWER_FOOT_Y", "TOWER_X", "TRACK_W", "TRACK_X", "TRACK_Y", "carriage", "hall", "lamps", "launch_arm",
           "slot_z"]
