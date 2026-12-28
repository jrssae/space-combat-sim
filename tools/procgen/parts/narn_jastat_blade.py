"""One blade of the Narn Jastat station, the one that points ahead; ``parts/narn_jastat_hull.py`` places it five times.

The slab with its rim, ridge and well is the source model's own (``parts/narn_jastat_source.py``). Drawn new are:

* the two tubes at the end, turned with hoops and a deep mouth, where the model has eight-sided ones;
* the machinery in the well over and under the blade, in the manner of the G'Quan's trenches: rails over bent pipes, tanks, teeth, vents;
* the crust of plates along the rim with its windows, the ridge's conduits, vents and plates on the bands;
* the struts to the hub's ring, the masts and the little domes the lamps stand on.

Frame: the station's. ``out`` in the names below is how far out from the hub a thing lies, so z is its negative.
"""

from __future__ import annotations

import functools
from collections.abc import Sequence

import numpy as np

from ..core.seams import _keyed_hash
from . import narn_jastat_source as source
from .centauri_primus_marks import _hit
from .ea_warlock_kit import Kit, Place, _outward, _polygons, beam, lathe, panes, pipe, place, slab, unit

S = source.SCALE
UP = np.array([0.0, 1.0, 0.0])
AWAY = np.array([0.0, 0.0, -1.0])  # out along the blade

# --- the model's measures -----------------------------------------------------------------------------------------------------------
# The blade's outline, starboard side: (how far off the middle, how far out). The rim's face stands upright along it.
EDGE = ((79.0, 167.0), (242.1, 792.0), (225.6, 880.5), (209.0, 885.0), (137.4, 988.0))
WELL = ((0.0, 578.5), (67.5, 578.5), (86.5, 611.0), (94.5, 697.0), (103.5, 724.0), (118.0, 746.0), (118.0, 1000.0), (0.0, 1000.0))  # the machinery's outline in plan
DECK_Y = 41.9  # the well's floor, over and under the middle plane
RIM_HALF_M = 6.2  # half the rim's face
TUBE_X = source.TUBE_X
# The tubes' outline: (how far out, radius). Hoops stand proud of a skin that narrows outward; the mouth is a dark cone.
TUBE = ((692.0, 30.0), (697.0, 43.0), (704.0, 47.5), (722.0, 55.0))
TUBE_WAIST = ((722.0, 55.0), (769.0, 55.0), (816.0, 43.0), (955.0, 34.6))
HOOPS = ((730.0, 9.0, 1.7), (763.0, 9.0, 1.7), (815.0, 10.0, 2.0), (908.0, 10.0, 2.0))  # middle, length, how proud
MOUTH = ((955.0, 34.6), (958.0, 34.6), (958.0, 29.5), (926.0, 26.0), (926.0, 21.0), (890.0, 13.0), (890.0, 0.0))
TUBE_SIDES = 20
GUN_OUT, GUN_FOOT_M, GUN_SEAT_M = 339.8 * S, 12.8, 2.0  # where the domed gun mounts stand (over and under), and the radius and height of the ring they stand on
STRUT_X, STRUT_R, STRUT_OUT = 36.8, 6.3, (150.0, 288.0)
STUDS = ((139.0, 377.0), (203.5, 637.0))  # the model's little domes on the rim (off the middle, out)
MASTS = ((34.4, 617.7), (34.4, 659.8))  # its thin masts in the upper well
MAST_FOOT_Y, MAST_TOP_Y = 53.4, 104.0
# The machinery's lamps over the blade, the same under it: (off the middle, height, out). ``parts/narn_jastat_light.py`` bakes their light.
LAMPS_AT = ((0.0, 63.0, 716.0), (46.0, 51.0, 648.0), (-46.0, 51.0, 648.0), (0.0, 41.0, 838.0))


def edge_x(out: np.ndarray | float) -> np.ndarray:
    """How far off the middle the blade's outline lies, at a place out along it."""
    x, o = np.array(EDGE).T
    return np.interp(out, o, x)


@functools.lru_cache(maxsize=4096)
def _ground(x: float, out: float, side: float) -> tuple[float, tuple[float, float, float]]:
    """The height of the model's skin over (side 1) or under (-1) a place of the plan, and its normal there."""
    tris = source.blade()
    x_, z_ = tris[..., 0], tris[..., 2]
    tris = tris[(x_.min(axis=1) <= x) & (x_.max(axis=1) >= x) & (z_.min(axis=1) <= -out) & (z_.max(axis=1) >= -out)]
    start, way = np.array([[x, side * 200.0, -out]]), np.array([[0.0, -side, 0.0]])
    far = np.array([_hit(t[None], start, way)[0] for t in tris])
    k = int(np.argmin(far))
    n = unit(np.cross(tris[k, 1] - tris[k, 0], tris[k, 2] - tris[k, 0]))
    n = n if n[1] * side > 0.0 else -n
    return side * (200.0 - float(far[k])), (float(n[0]), float(n[1]), float(n[2]))


def ground(x: float, out: float, side: float = 1.0) -> float:
    return _ground(round(float(x), 3), round(float(out), 3), side)[0]


def on_skin(x: float, out: float, side: float = 1.0, along: Sequence[float] = AWAY) -> Place:
    """A place on the model's skin, over or under the blade."""
    y, n = _ground(round(float(x), 3), round(float(out), 3), side)
    return place((x, y, -out), n, along)


def _deck(x: float, out: float, side: float, y: float = DECK_Y, along: Sequence[float] = AWAY) -> Place:
    return place((x, side * y, -out), (0.0, side, 0.0), along)


def _share(k: int, seed: int) -> float:
    """A number from 0 to 1 that belongs to a count."""
    return float(_keyed_hash(np.array([seed * 7919 + k], dtype=np.int64), seed)[0])


# --- the tubes ---------------------------------------------------------------------------------------------------------------------
def tube_outline() -> list[tuple[float, float]]:
    """A tube from its root to its lip, hoops and all: (out, radius)."""
    o, r = np.array(TUBE_WAIST).T
    line = list(TUBE[:-1]) + [TUBE_WAIST[0]]
    for at, long, proud in HOOPS:
        for d, h in ((-0.5 * long, 0.0), (-0.5 * long, proud), (0.5 * long, proud), (0.5 * long, 0.0)):
            line.append((at + d, float(np.interp(at + d, o, r)) + h))
    return [*line, TUBE_WAIST[-1]]


def tubes(kit: Kit) -> None:
    """The starboard tube with its mouth and the conduits along it."""
    axis = place((TUBE_X, 0.0, 0.0), AWAY, UP)
    kit.add(lathe(axis, tube_outline(), TUBE_SIDES, "tube"), solid=True)
    kit.add(lathe(axis, MOUTH[:3], TUBE_SIDES, "steel"), solid=True)
    kit.add(lathe(axis, MOUTH[2:], TUBE_SIDES, "nozzle"), solid=True)
    o, r = np.array(TUBE_WAIST).T
    for deg in (38.0, 142.0, 344.0):  # round from straight up toward the blade's edge
        a = np.radians(deg)
        way = np.array([np.sin(a), np.cos(a), 0.0])
        line = [np.array([TUBE_X, 0.0, -at]) + way * (float(np.interp(at, o, r)) + 2.6) for at in (728.0, 769.0, 816.0, 928.0)]
        kit.add(pipe([line[0] - 5.0 * way, *line, line[-1] - 5.0 * way], 1.5, "steel", 6))
        for at in (790.0, 885.0):
            foot = np.array([TUBE_X, 0.0, -at]) + way * float(np.interp(at, o, r))
            kit.add(slab(place(foot, way, AWAY), 5.0, 7.0, 4.6, "fitting"))


# --- the machinery -----------------------------------------------------------------------------------------------------------------
RAIL_X, RAIL_Y = (33.0, 37.6, 42.2), 65.5
RIB_OUT = {1.0: (591.0, 600.0, 633.0, 643.0, 676.0, 687.0), -1.0: (596.0, 633.0, 643.0, 682.0)}
TEETH_OUT = (609.0, 622.0, 657.0, 670.0)


def _tank(kit: Kit, p: Place, long: float, radius: float) -> None:
    """A pressure tank lying on its two straps along a wall."""
    half = 0.5 * long - 0.55 * radius
    axis = Place(p.point(0.0, radius + 0.4, 0.0), p.out, p.along, np.cross(p.out, p.along))
    dome = [(half + 0.55 * radius * s, radius * c) for s, c in ((0.0, 1.0), (0.7, 0.72), (1.0, 0.0))]
    kit.add(lathe(axis, [(-h, r) for h, r in dome[::-1]] + dome, 10, "tank"))
    for at in (-0.5 * half, 0.5 * half):
        kit.add(slab(p.moved(at), 2.4, 2.0 * radius + 1.6, 2.0 * radius + 1.2, "fitting"))


def works(kit: Kit, side: float) -> None:
    """The starboard half of the machinery over (side 1) or under (-1) the blade."""
    at = lambda x, y, out: np.array([x, side * y, -out])  # noqa: E731
    up = np.array([0.0, side, 0.0])
    for k, x in enumerate(RAIL_X):  # rails from the ridge's flank over the well and down onto the tube's shoulder
        kit.add(pipe([at(x, 52.0, 552.0 + 4.0 * k), at(x, RAIL_Y, 580.0 + 2.0 * k), at(x, RAIL_Y, 692.0 - 2.0 * k), at(x, 56.5, 707.0 - 2.0 * k), at(x, 56.5, 764.0), at(x, 44.0, 774.0)], 1.45, "steel_bright" if k == 1 else "steel", 5))
    for out in (586.0, 638.0, 689.0):  # their stands
        for x in (30.2, 45.0):
            kit.add(beam(at(x, DECK_Y - 1.0, out), at(x, RAIL_Y - 1.5, out), 2.2, 2.2, "fitting", AWAY))
        kit.add(slab(place(at(37.6, RAIL_Y - 2.0, out), up, AWAY), 3.4, 18.0, 1.0, "fitting", foot=True))
    kit.add(slab(place(at(38.2, 48.5, 736.0), up, AWAY), 5.0, 15.0, 6.2, "hull_panel"), slab(place(at(38.2, 48.5, 752.0), up, AWAY), 3.0, 15.0, 6.2, "fitting"))
    for k, out in enumerate(RIB_OUT[side]):  # bent pipes from the middle block out to the row of boxes
        kit.add(pipe([at(21.0, 40.0, out), at(21.0, 50.0, out), at(32.0, 60.0, out), at(51.0, 60.0, out), at(60.0, 52.0, out), at(61.0, 46.0, out)], 2.4 if k % 3 else 3.0, "steel_bright" if k % 3 == 1 else "steel", 6))
        kit.add(slab(place(at(61.0, 48.8, out), up, AWAY), 6.4, 8.0, 1.8, "fitting"))
    for k, out in enumerate(TEETH_OUT):
        kit.add(slab(place(at(64.0, 48.6, out), up, AWAY), 8.5, 13.0, 9.5 - 1.5 * (k % 2), "hull_panel" if k % 2 else "machine", bevel=1.4, sink=8.0))
    for k, out in enumerate((632.0, 670.0)):  # tanks in the trough along the well's side
        _tank(kit, place(at(80.0 + 2.6 * k, 34.0, out), up, AWAY), 32.0, 5.4)
    for x, out0, out1, y in ((52.5, 584.0, 700.0, 44.4), (74.0, 600.0, 706.0, 41.5)):  # conduits along the floor
        kit.add(pipe([at(x, y - 3.0, out0), at(x, y, out0 + 3.0), at(x, y, out1), at(x, y - 6.0, out1 + 6.0)], 1.2, "steel", 5))
    kit.louver(_deck(38.0, 660.0, side), 16.0, 20.0, 3.2, 1.6, "steel")
    kit.plating(_deck(38.0, 682.0, side), 20.0, 26.0, 31 + int(side), 0.35, high=(0.8, 2.2), size=(6.0, 11.0), roles=("machine", "fitting", "hull_panel"))
    # The deck between the tubes, round the gun.
    kit.add(pipe([at(21.5, DECK_Y - 2.0, 700.0), at(21.5, DECK_Y + 1.6, 706.0), at(21.5, DECK_Y + 1.6, 776.0), at(21.5, DECK_Y - 8.0, 784.0)], 1.5, "steel", 6))
    kit.plating(_deck(10.5, 773.0, side), 12.0, 14.0, 47 + int(side), 0.4, high=(0.6, 1.6), size=(5.0, 9.0), roles=("machine", "fitting", "hull_panel"))


def lamps(kit: Kit, side: float) -> None:
    """The machinery's red lamps on their posts, over or under the blade."""
    for x, y, out in LAMPS_AT:
        foot = place((x, side * abs(ground(x, out, side)), -out), (0.0, side, 0.0), AWAY)
        high = y - abs(ground(x, out, side))
        kit.add(lathe(foot, [(-1.0, 2.6), (1.2, 2.6), (1.2, 1.2), (high - 2.2, 1.2), (high - 2.2, 3.0), (high - 1.4, 3.0), (high - 1.4, 0.0)], 6, "fitting"),
                lathe(foot, [(high - 1.4, 2.1), (high + 1.4, 2.1)], 6, "lamp_red"),
                lathe(foot, [(high + 1.4, 0.0), (high + 1.4, 3.0), (high + 2.6, 2.0), (high + 2.6, 0.0)], 6, "fitting"))


def deck(kit: Kit, side: float) -> None:
    """What crosses the bare deck between the rails, round the gun: ducts, valve boxes and a grating."""
    at = lambda x, y, out: np.array([x, side * y, -out])  # noqa: E731
    up = np.array([0.0, side, 0.0])
    kit.add(lathe(place(at(0.0, DECK_Y, GUN_OUT), up, AWAY), [(-1.5, GUN_FOOT_M), (1.4, GUN_FOOT_M), (GUN_SEAT_M, GUN_FOOT_M - 0.7), (GUN_SEAT_M, 0.0)], 20, "fitting"))
    for out, reach, radius, role in ((700.5, 20.5, 1.7, "core_steel"), (704.6, 20.5, 1.1, "steel_bright"), (728.0, 20.5, 1.5, "core_steel"), (763.5, 20.5, 1.5, "core_steel")):
        kit.add(pipe([at(-reach, DECK_Y - 2.0, out), at(1.5 - reach, DECK_Y + 2.4, out), at(reach - 1.5, DECK_Y + 2.4, out), at(reach, DECK_Y - 2.0, out)], radius, role, 6))
    for k, (x, out, long, wide, high) in enumerate(((-13.0, 709.5, 6.0, 8.0, 4.4), (13.5, 721.5, 7.0, 7.0, 3.2), (-14.0, 734.0, 7.0, 6.0, 5.2), (15.0, 757.0, 8.0, 5.5, 4.0), (-15.0, 757.5, 5.0, 6.0, 2.8), (0.0, 768.0, 4.0, 15.0, 2.2))):
        kit.add(slab(place(at(x, DECK_Y, out), up, AWAY), long, wide, high, ("machine", "hull_panel", "fitting")[k % 3], bevel=0.7))


def box(kit: Kit, side: float) -> None:
    """Slats and conduits over or under the long box between the tubes, and a vent on its end."""
    top = lambda out: float(np.interp(out, (804.0, 964.0), (31.8, 25.0)))  # noqa: E731
    slope = unit((0.0, side * 160.0, -6.8))
    for k, out in enumerate(np.arange(814.0, 958.0, 18.0)):
        for x, wide, role in (((-6.8, 11.0, "hull_panel"), (6.8, 11.0, "hull_panel")) if k % 3 == 0 else ((0.0, 26.0, "fitting"),)):
            kit.add(slab(place((x, side * top(out), -out), slope, AWAY), 3.2, wide, 2.2, role))
    if side > 0.0:  # dark blocks behind the box's root and the tubes', where the model's tubes closed the hull, and a vent on its end
        for half_x, half_y, near, far in ((95.0, 32.0, 684.0, 696.5), (31.6, 40.8, 690.0, 768.0), (17.0, 31.0, 760.0, 846.0)):
            kit.add(slab(place((0.0, 0.0, -near), AWAY, UP), 2.0 * half_y, 2.0 * half_x, far - near, "trench", foot=True))
        near, far = ([np.array([x * a, y * b, -out]) for a, b in ((1.0, 1.0), (-1.0, 1.0), (-1.0, -1.0), (1.0, -1.0))] for x, y, out in ((31.6, 40.5, 766.0), (16.9, 31.2, 804.4)))
        kit.add(_outward(_polygons([near, far, *([near[i], near[(i + 1) % 4], far[(i + 1) % 4], far[i]] for i in range(4))], "trench"), 0.5 * (near[0] + far[2])))
        kit.louver(place((0.0, 0.0, -964.3), AWAY, UP), 34.0, 24.0, 5.0, 1.8, "machine")
    for x in (-15.4, -9.0, 9.0, 15.4):
        kit.add(pipe([(x, side * (top(o) + d), -o) for o, d in ((806.0, -2.0), (809.0, 3.2), (956.0, 3.2), (962.0, -2.0))], 1.1, "steel", 6))


# --- the slab's fittings -----------------------------------------------------------------------------------------------------------
def rim_runs() -> list[tuple[np.ndarray, np.ndarray, float]]:
    """The straight runs of the starboard rim that are long enough to furnish: start, way and length. Past the shoulder the edge is notched
    and stays bare."""
    points = [np.array([x, 0.0, -o]) for x, o in EDGE[:-1]]
    return [(a, unit(b - a), float(np.sqrt(((b - a) ** 2).sum()))) for a, b in zip(points, points[1:], strict=False) if ((b - a) ** 2).sum() > 40.0**2]


WINDOW_M, WINDOW_ROWS, WINDOW_PITCH_M = (2.6, 1.3), (-2.2, 1.9), 6.4


def rim(kit: Kit) -> None:
    """The crust of plates on the starboard rim's two edges, the boxes on its face, and the windows between them."""
    for run, (start, way, long) in enumerate(rim_runs()):
        out = unit(np.cross(way, UP))
        out = out if out[0] > 0.0 else -out
        at, k, windows = 10.0 if run else 22.0, 0, []
        while at < long - 8.0:
            size = 9.0 + 13.0 * _share(k, 11 + run)
            for side in (-1.0, 1.0):
                if _share(k, 23 + run + int(side)) < 0.75:
                    foot = start + way * (at + 0.5 * size) - out * 2.4 + UP * side * (RIM_HALF_M + 0.3)
                    kit.add(slab(place(foot, UP * side + 0.28 * out, way), size - 1.2 - 2.0 * _share(k, 31 + int(side)), 5.0 + 2.5 * _share(k, 37 + int(side)), 1.5 + 1.8 * _share(k, 41 + int(side)), "hull" if k % 4 else "hull_panel", sink=2.2))
            if k % 7 == 3:
                kit.add(slab(place(start + way * (at + 0.5 * size), out, way), size, 2.0 * RIM_HALF_M - 1.0, 2.4, "hull_dark"))
            elif _share(k // 4, 53 + run) < 0.8:  # groups of windows with dark gaps between them
                windows += [(at + d, y) for d in np.arange(0.5 * WINDOW_PITCH_M, size, WINDOW_PITCH_M) for r, y in enumerate(WINDOW_ROWS) if _share(int((at + d) * 10.0) + 5 * r, 61 + run) < 0.66]
            at += size
            k += 1
        if windows:
            kit.add(panes([place(start + way * d + UP * y, out, way) for d, y in windows], *WINDOW_M, "window", 0.2))


def slab_fittings(kit: Kit) -> None:
    """What stands on the starboard half of the slab, over and under it: the ridge's conduits, dashes, square vents, the ribbed bands."""
    for side in (1.0, -1.0):
        line = [on_skin(12.0, o, side) for o in (366.0, 420.0, 484.0)]
        kit.add(pipe([line[0].point(0.0, -3.0, 0.0), *(p.point(3.0 if k == 0 else 0.0, 1.8, 0.0) for k, p in enumerate(line)), line[-1].point(4.0, -3.0, 0.0)], 1.5, "steel", 6))
        for o in (386.0, 426.0, 466.0):
            kit.add(slab(on_skin(12.0, o, side), 3.0, 6.0, 4.0, "hull_dark"))
        for k in range(6):  # pale dashes beside the neck
            kit.add(slab(on_skin(48.0 + 3.4 * k, 312.0 + 13.0 * k, side), 7.5, 3.6, 0.9, "pale"))
        kit.louver(on_skin(0.5 * float(edge_x(466.0)) + 4.0, 466.0, side), 22.0, 20.0, 3.4, 1.8, "machine")
        kit.louver(on_skin(0.62 * float(edge_x(645.0)) + 26.0, 645.0, side), 24.0, 15.0, 3.6, 1.8, "machine")
        for o, wide, pitch in ((528.0, 34.0, 16.0),):  # the bands across the blade are ribbed
            for x in np.arange(22.0, float(edge_x(o)) - 12.0, pitch):
                kit.add(slab(on_skin(float(x), o, side), wide, 1.6, 0.9, "hull"))
        for k, (x, o, long, wide) in enumerate(((60.0, 442.0, 18.0, 12.0), (96.0, 492.0, 20.0, 11.0), (130.0, 566.0, 26.0, 16.0), (118.0, 612.0, 22.0, 14.0), (182.0, 690.0, 28.0, 17.0), (140.0, 720.0, 24.0, 15.0),
                                                 (205.0, 770.0, 26.0, 14.0), (150.0, 806.0, 30.0, 18.0), (190.0, 842.0, 22.0, 16.0), (132.0, 868.0, 24.0, 12.0))):  # fmt: skip
            kit.add(slab(on_skin(x, o, side), long, wide, 0.7 + 0.4 * (k % 3), "hull"))
            if k == 4:
                kit.box_hatch(on_skin(x - 0.75 * wide - 5.0, o, side), 7.0, 6.0, "hull_dark")
    for x, o in STUDS:
        foot = place((x - 1.2, 0.0, -o), (0.97, 0.0, 0.26), AWAY)
        kit.add(lathe(foot, [(-6.0, 5.4), (2.0, 5.4), (4.5, 3.0), (6.5, 1.0), (6.5, 0.0)], 12, "steel"))
    for x, o, way in ((242.1, 792.0, (1.0, 0.0, -0.1)), (209.0, 884.0, (0.75, 0.0, -0.66)), (137.4, 986.5, (0.0, 0.0, -1.0))):  # the corners' lamps
        foot = place(np.array([x, 0.0, -o]) - 1.5 * unit(way), way, UP)
        kit.add(lathe(foot, [(-1.0, 0.0), (-1.0, 4.6), (2.6, 4.6), (4.4, 2.6), (8.5, 1.1), (8.5, 0.0)], 8, "steel"))


def struts(kit: Kit) -> None:
    """The starboard strut between the hub's ring and the blade, and lamps round the neck's mouth."""
    axis = place((STRUT_X, 0.0, 0.0), AWAY, UP)
    a, b = STRUT_OUT
    line = [(a, STRUT_R)]
    for at in (186.0, 262.0):
        line += [(at - 3.0, STRUT_R), (at - 3.0, STRUT_R + 1.5), (at + 3.0, STRUT_R + 1.5), (at + 3.0, STRUT_R)]
    kit.add(lathe(axis, [*line, (b, STRUT_R)], 10, "steel"), solid=True)
    for y in (8.0, -8.0):
        kit.add(pipe([(28.5, y, -152.0), (28.5, y, -286.0)], 1.6, "steel", 5))


def masts(kit: Kit) -> None:
    """The model's thin masts in the upper well, thick enough to see; starboard."""
    for x, o in MASTS:
        p = place((x, MAST_FOOT_Y, -o), UP, AWAY)
        kit.add(lathe(p, [(-1.0, 2.6), (8.0, 1.7), (24.0, 1.4), (24.0, 2.2), (26.0, 2.2), (26.0, 1.2), (MAST_TOP_Y - MAST_FOOT_Y, 0.75), (MAST_TOP_Y - MAST_FOOT_Y, 0.0)], 6, "steel"))


# --- what the blade is drawn from --------------------------------------------------------------------------------------------------
def in_plan(x: np.ndarray, out: np.ndarray, outline: Sequence[tuple[float, float]]) -> np.ndarray:
    """Which places of the plan lie inside an outline of (off the middle, out)."""
    line, inside = np.array(outline), np.zeros(len(x), dtype=bool)
    for (x0, o0), (x1, o1) in zip(line, np.roll(line, -1, axis=0), strict=True):
        crosses = (o0 > out) != (o1 > out)
        inside ^= crosses & (x < x0 + (out - o0) * (x1 - x0) / (o1 - o0 if o1 != o0 else 1.0))
    return inside


def well_faces(tris: np.ndarray, normal: np.ndarray) -> np.ndarray:
    """Which of the model's faces belong to the machinery: the well's floor, walls and blocks, what lies between the wings and the box."""
    c = tris.mean(axis=1) + 0.4 * normal
    x, out = np.abs(c[:, 0]), -c[:, 2]
    ridge = (x < 9.0) & (c[:, 1] > 62.0)
    return in_plan(x, out, WELL) & ~ridge


def roles_of(tris: np.ndarray, normal: np.ndarray) -> np.ndarray:
    """The paint role of each of the model's faces."""
    c = tris.mean(axis=1)
    x, out = np.abs(c[:, 0]), -c[:, 2]
    role = np.full(len(tris), "hull", dtype=object)
    well = well_faces(tris, normal)
    role[well] = "machine"
    role[well & (np.abs(normal[:, 1]) < 0.4)] = "trench"
    role[well & (x > 110.0)] = "hull_dark"
    role[(x < 14.5) & (np.abs(c[:, 1]) < 33.5) & (out > 281.0) & (out < 420.0) & (c[:, 0] * normal[:, 0] + (c[:, 1] - 3.0) * normal[:, 1] <= 0.0)] = "interior"
    return role


@functools.lru_cache(maxsize=1)
def kits() -> dict[str, Kit]:
    """What is drawn new on the blade ahead, by module: what stands on the ``slab``, the ``tubes``, the ``works``, the ``struts`` and the ``lamps``."""
    out = {name: Kit() for name in ("slab", "tubes", "works", "struts", "lamps")}
    out["tubes"].mirrored(tubes)
    for side in (1.0, -1.0):
        out["works"].mirrored(lambda kit, side=side: works(kit, side))
        box(out["works"], side)
        deck(out["works"], side)
        lamps(out["lamps"], side)
    out["works"].mirrored(masts)
    out["slab"].mirrored(rim)
    out["slab"].mirrored(slab_fittings)
    out["struts"].mirrored(struts)
    return out


__all__ = ["DECK_Y", "EDGE", "GUN_FOOT_M", "GUN_OUT", "GUN_SEAT_M", "LAMPS_AT", "MASTS", "MAST_TOP_Y", "S", "STUDS", "TUBE_X", "WELL", "edge_x", "ground", "in_plan", "kits", "on_skin", "rim_runs", "roles_of", "tube_outline", "well_faces"]
