"""The Warlock's two turrets, drawn at a ship's size: an armored house on a turning ring, its roof and face slotted for the barrels, which tilt on
a trunnion between its cheeks. The house has the source model's outline; the barrels are as thick as the Omega's.

* **big**: twin barrels 5 m thick with a cooling sleeve, a recoil cylinder over each, a rangefinder across the roof, hatches, louvers;
* **small**: one barrel 1.6 m thick beside a sight, which turns with the house and never fires.

A turret's own frame: x to its right, y out of the hull, z aft along its barrels, its origin where its turning axis meets its underside.
"""

from __future__ import annotations

from collections.abc import Sequence
from typing import NamedTuple

import numpy as np

from .ea_warlock_kit import Kit, _outward, _polygons, lathe, place, slab

BIG, SMALL = "big", "small"
UP, AHEAD, AFT, RIGHT = (0.0, 1.0, 0.0), (0.0, 0.0, -1.0), (0.0, 0.0, 1.0), (1.0, 0.0, 0.0)


class Gun(NamedTuple):
    """One kind: its barrels' axes (x), the pin they tilt on (y, z), their radius and bore, their muzzles' z, and the house's half width."""

    axes: tuple[float, ...]
    pin_y: float
    pin_z: float
    radius: float
    bore: float
    muzzle_z: float
    half_w: float


GUNS = {BIG: Gun((8.72, -8.72), 12.0, 2.2, 2.5, 1.3, -63.45, 21.5), SMALL: Gun((3.47,), 6.0, 0.6, 0.8, 0.4, -17.75, 9.8)}


def _block(kit: Kit, x: tuple[float, float], side: Sequence[tuple[float, float]], role: str, lean: tuple[float, float] = (0.0, 0.0), over_y: float = 0.0) -> None:
    """A block from an outline seen from the side (z, y): ``lean`` draws its two ends in by that share of the height above ``over_y``."""
    ends = [np.array([(x[k] + lean[k] * max(y - over_y, 0.0), y, z) for z, y in side]) for k in (0, 1)]
    n = len(side)
    faces = [[ends[0][i], ends[0][(i + 1) % n], ends[1][(i + 1) % n], ends[1][i]] for i in range(n)]
    kit.add(_outward(_polygons([*faces, list(ends[0]), list(ends[1])], role), 0.5 * (ends[0].mean(axis=0) + ends[1].mean(axis=0))))


def _big_house(kit: Kit) -> None:
    base = place((0.0, 0.0, 0.0), UP, AFT)
    kit.add(lathe(base, [(0.0, 0.0), (0.0, 18.6), (1.0, 18.6), (1.0, 17.6), (2.2, 17.6), (2.2, 0.0)], 32, "steel"))
    # The cheeks, the spine between the barrels, the back block and the slots' floor.
    cheek = [(-22.0, 2.0), (-22.6, 6.0), (-10.5, 20.0), (8.0, 20.0), (8.0, 2.0)]
    for sx in (1.0, -1.0):
        low, high = sorted((sx * 13.4, sx * 21.2))
        _block(kit, (low, high), cheek, "gun", (0.0, -0.22) if sx > 0.0 else (0.22, 0.0), 6.0)
    _block(kit, (-4.4, 4.4), [(-20.0, 2.0), (-20.5, 5.0), (-8.5, 19.0), (8.0, 19.0), (8.0, 2.0)], "gun")
    _block(kit, (-21.5, 21.5), [(7.6, 2.0), (7.6, 21.6), (17.0, 21.6), (24.6, 14.0), (24.6, 2.0)], "gun", (0.22, -0.22), 6.0)
    _block(kit, (-15.0, 15.0), [(-19.0, 1.8), (-19.6, 3.4), (8.0, 3.4), (8.0, 1.8)], "hull_dark")
    for x in GUNS[BIG].axes:  # the slot's back wall, dark
        kit.add(slab(place((x, 12.0, 7.6), AHEAD, UP), 17.0, 8.9, 0.15, "hull_dark"))
    # What the house carries: applied armor on its slopes, the roof's rangefinder, hatches, a ladder, louvers, vents and lamps.
    slope = np.array([0.0, 11.9, -14.0])
    slope = slope / np.sqrt((slope * slope).sum())
    for sx in (1.0, -1.0):
        kit.add(slab(place((sx * 16.0, 13.0, -16.55), slope, (0.0, 14.0, 12.1)), 13.0, 4.0, 0.5, "fitting", bevel=0.2))
        side = place((sx * 19.66, 13.0, -1.0), (1.0 * sx, 0.22, 0.0), AFT)
        kit.add(slab(side, 13.0, 8.0, 0.45, "fitting", bevel=0.2), slab(side.moved(1.0, 0.45), 5.0, 4.0, 0.35, "gun"))
        kit.hatch(place((sx * 14.6, 21.6, 12.6), UP, AFT), 1.5, sides=10)
        kit.louver(place((sx * 13.0, 9.0, 24.6), AFT, RIGHT), 8.0, 5.0, pitch=1.3, deep=0.6)
        kit.add(slab(place((sx * 21.5, 4.0, 14.0), (sx, 0.0, 0.0), AFT), 12.0, 2.0, 0.6, "fitting"))
        kit.line([(sx * 6.6, 21.9, 16.0), (sx * 6.6, 21.9, 9.5), (sx * 4.0, 19.4, 7.0), (sx * 3.2, 19.4, -4.0)], 0.35, "steel", sides=5, ends=True)
        kit.add(slab(place((sx * 17.2, 20.0, -2.0), UP, AFT), 8.0, 3.0, 0.5, "fitting", bevel=0.15, foot=True))
    kit.add(slab(place((0.0, 21.6, 12.4), UP, RIGHT), 9.0, 6.0, 1.9, "gun", bevel=0.8))  # the rangefinder's hood and its arms
    kit.add(slab(place((0.0, 22.2, 12.4), UP, RIGHT), 20.6, 1.7, 1.5, "steel", bevel=0.4, sink=0.0))
    for sx in (1.0, -1.0):
        kit.add(slab(place((sx * 10.2, 21.8, 12.4), UP, RIGHT), 2.6, 3.2, 2.4, "gun", bevel=0.4), slab(place((sx * 10.2, 23.2, 10.9), AHEAD, RIGHT), 1.5, 1.0, 0.08, "bore"))
    kit.add(slab(place((0.0, 19.0, -2.4), UP, AFT), 8.0, 5.0, 0.6, "fitting", bevel=0.2), slab(place((0.0, 19.6, -2.4), UP, AFT), 2.2, 2.2, 0.7, "steel", bevel=0.3))
    kit.mast(place((7.0, 21.6, 14.6), UP, AFT), 17.0, 0.4)  # its aerials
    kit.mast(place((-9.5, 21.6, 15.2), UP, AFT), 11.0, 0.3)
    for k in range(5):  # rungs up the back
        kit.add(slab(place((0.0, 5.0 + 1.9 * k, 24.6), AFT, RIGHT), 1.6, 0.25, 0.45, "steel"))
    kit.add(slab(place((0.0, 18.0, 20.6), (0.0, 1.0, 1.0), RIGHT), 14.0, 5.0, 0.4, "fitting", bevel=0.15))


def _big_barrel(kit: Kit, x: float) -> None:
    """One barrel about the pin: its trunnion, breech, sleeve, collars and recoil cylinders."""
    axis = place((x, 0.0, 0.0), AHEAD, UP)
    kit.add(lathe(place((x - 4.3, 0.0, 0.0), RIGHT, UP), [(0.0, 0.0), (0.0, 4.6), (8.6, 4.6), (8.6, 0.0)], 16, "steel"))
    tube = [(3.0, 0.0), (3.0, 4.0), (17.0, 4.0), (18.0, 3.4), (34.0, 3.3), (34.6, 3.9), (37.0, 3.9), (37.6, 2.7), (60.0, 2.5), (60.5, 3.0), (65.0, 3.0), (65.65, 2.6), (65.65, 1.3)]
    kit.add(lathe(axis, tube, 18, "barrel"), lathe(axis, [(65.65, 1.3), (59.0, 1.3), (59.0, 0.0)], 14, "bore"))
    for k in range(4):
        h = 20.0 + 3.0 * k
        kit.add(lathe(axis, [(h, 3.3), (h, 4.0), (h + 0.8, 4.0), (h + 0.8, 3.3)], 18, "steel"))
    for sx in (1.0, -1.0):
        kit.add(lathe(place((x + sx * 1.7, 3.9, 0.0), AHEAD, UP), [(3.0, 0.0), (3.0, 0.75), (24.0, 0.75), (24.0, 0.4), (36.0, 0.4), (36.0, 0.0)], 8, "steel"))


def _small_house(kit: Kit) -> None:
    base = place((0.0, 0.0, 0.0), UP, AFT)
    kit.add(lathe(base, [(0.0, 0.0), (0.0, 8.8), (0.6, 8.8), (0.6, 8.2), (1.2, 8.2), (1.2, 0.0)], 24, "steel"))
    cheek = [(-11.4, 1.0), (-11.8, 3.0), (-5.6, 9.2), (4.0, 9.2), (4.0, 1.0)]
    _block(kit, (5.5, 9.65), cheek, "gun", (0.0, -0.24), 3.0)
    _block(kit, (-9.65, 1.45), cheek, "gun", (0.24, 0.0), 3.0)
    _block(kit, (-9.8, 9.8), [(3.8, 1.0), (3.8, 10.2), (7.6, 10.2), (11.0, 6.6), (11.0, 1.0)], "gun", (0.24, -0.24), 3.0)
    _block(kit, (1.0, 6.0), [(-10.4, 0.9), (-10.8, 1.9), (4.0, 1.9), (4.0, 0.9)], "hull_dark")
    kit.add(slab(place((3.47, 6.0, 3.8), AHEAD, UP), 7.6, 4.0, 0.1, "hull_dark"))
    for sx, x in ((1.0, 8.8), (-1.0, -8.8)):
        kit.add(slab(place((x, 6.2, -1.5), (sx, 0.24, 0.0), AFT), 7.0, 3.6, 0.3, "fitting", bevel=0.12))
    # The sight: a tube with a dark lens in a housing on the port cheek, and a small dish of an antenna behind it.
    kit.add(slab(place((-4.2, 9.2, -2.0), UP, AFT), 5.6, 2.6, 1.7, "gun", bevel=0.4), lathe(place((-4.2, 10.0, -4.8), AHEAD, UP), [(-0.4, 0.62), (4.6, 0.62), (4.6, 0.42)], 10, "steel"),
            lathe(place((-4.2, 10.0, -4.8), AHEAD, UP), [(4.6, 0.42), (4.1, 0.0)], 10, "bore"))
    kit.hatch(place((-4.4, 10.2, 5.8), UP, AFT), 1.0, sides=8)
    kit.louver(place((-4.0, 4.4, 11.0), AFT, RIGHT), 5.0, 3.0, pitch=1.0, deep=0.4)
    kit.add(slab(place((4.4, 4.0, 11.0), AFT, RIGHT), 4.6, 3.0, 0.4, "fitting", bevel=0.15), slab(place((4.0, 10.2, 5.8), UP, RIGHT), 5.0, 2.0, 0.5, "fitting", bevel=0.15))
    kit.line([(-1.0, 9.5, -4.5), (-1.0, 9.5, 3.4), (-1.0, 10.5, 4.6), (1.5, 10.5, 4.6)], 0.2, "steel", sides=5, ends=True)
    kit.mast(place((-7.4, 9.9, 5.6), UP, AFT), 9.0, 0.24)
    for k in range(4):
        kit.add(slab(place((0.4, 2.4 + 1.0 * k, 11.0), AFT, RIGHT), 1.3, 0.2, 0.35, "steel"))


def _small_barrel(kit: Kit, x: float) -> None:
    axis = place((x, 0.0, 0.0), AHEAD, UP)
    kit.add(lathe(place((x - 1.95, 0.0, 0.0), RIGHT, UP), [(0.0, 0.0), (0.0, 2.2), (3.9, 2.2), (3.9, 0.0)], 12, "steel"))
    kit.add(lathe(axis, [(1.4, 0.0), (1.4, 1.7), (7.0, 1.7), (7.5, 1.15), (12.0, 1.1), (12.2, 0.8), (16.4, 0.8), (16.6, 1.1), (18.0, 1.1), (18.35, 0.9), (18.35, 0.4)], 12, "barrel"),
            lathe(axis, [(18.35, 0.4), (15.5, 0.4), (15.5, 0.0)], 10, "bore"))
    for k in range(3):
        h = 8.2 + 1.2 * k
        kit.add(lathe(axis, [(h, 1.1), (h, 1.45), (h + 0.45, 1.45), (h + 0.45, 1.1)], 12, "steel"))
    kit.add(lathe(place((x, 1.75, 0.0), AHEAD, UP), [(1.4, 0.0), (1.4, 0.4), (9.0, 0.4), (9.0, 0.2), (12.0, 0.2), (12.0, 0.0)], 6, "steel"))


def _handed(kit: Kit, hand: int) -> Kit:
    """A kit as it is, or its mirror image."""
    if hand > 0:
        return kit
    both, out = Kit(), Kit()
    both.mirrored(lambda side: side.add(*[shape for shape, _ in kit.shapes]))
    out.shapes = both.shapes[1::2]
    return out


def house(kind: str, hand: int = 1) -> Kit:
    """What turns and does not tilt."""
    kit = Kit()
    (_big_house if kind == BIG else _small_house)(kit)
    return _handed(kit, hand)


def barrels(kind: str, hand: int = 1) -> Kit:
    """What tilts, about the pin."""
    kit = Kit()
    for x in GUNS[kind].axes:
        (_big_barrel if kind == BIG else _small_barrel)(kit, x)
    return _handed(kit, hand)


__all__ = ["BIG", "GUNS", "SMALL", "Gun", "barrels", "house"]
