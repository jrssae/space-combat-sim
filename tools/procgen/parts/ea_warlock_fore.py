"""The Warlock's fittings from the boom to the flanks: the two bow cannons, the boom, the dishes and tanks, the braces, the lamps round
the recovery bays and the torpedo tubes, each at the size it has on a ship (reports: the Omega is the measure).

Frame: the hull's (x to starboard, y up, z aft from the boom's tip; meters).
"""

from __future__ import annotations

import numpy as np

from .ea_warlock_bays import RECESS_X, SIDE_AT, SIDE_M
from .ea_warlock_kit import SINK_M, Kit, Place, beam, lathe, pipe, place, slab

UP, DOWN, AHEAD, AFT, RIGHT = (0.0, 1.0, 0.0), (0.0, -1.0, 0.0), (0.0, 0.0, -1.0), (0.0, 0.0, 1.0), (1.0, 0.0, 0.0)
# The upper cannon: its axis, the gun shield it stands in and its muzzle. Radii by the distance from the shield.
CANNON_XY, SHIELD_Z, MUZZLE_Z, CANNON_BORE_M = (23.2, 35.0), 381.0, 39.0, 2.1
CANNON = ((-1.0, 9.6), (6.0, 9.6), (7.0, 8.6), (52.0, 8.6), (54.0, 9.2), (60.0, 9.2), (62.0, 7.4), (118.0, 7.0), (119.0, 7.9), (124.0, 7.9), (125.0, 6.1), (196.0, 5.6), (197.0, 6.5),
          (201.0, 6.5), (202.0, 4.7), (322.0, 4.0), (323.0, 5.0), (340.6, 5.0), (342.0, 4.4), (342.0, CANNON_BORE_M))  # fmt: skip
HOOD_LAMP, HOOD_BAR_X = (0.0, 52.0, 285.2), 33.0  # the red lamp on the front of the hood over the launch bay, and the red bars beside it
LENS_AT, LENS_M = (0.0, -61.0, 28.5), 7.4  # the boom cannon's lens, deep in the boom's mouth
# An accumulator drum's steps (height, radius), where the three over the shield stand, and the two bigger ones below by so much longer and wider.
DRUM = ((-1.0, 5.6), (4.0, 5.6), (5.0, 5.0), (30.0, 5.0), (30.6, 5.5), (33.0, 5.5), (33.6, 5.0), (58.0, 5.0), (58.6, 5.5), (61.0, 5.5), (64.5, 3.6), (64.5, 1.6), (67.5, 1.6), (67.5, 0.0))
DRUMS_AT, BIG_DRUM_XY, BIG_DRUM = ((-26.0, 38.2), (-12.4, 38.2), (1.2, 38.2)), (34.3, 17.2), (1.02, 1.36)
POD_WALL_Z, TUBE_X, TUBE_Y, TUBE_M, LID_Z = 1028.6, (163.0, 187.1, 210.9), (-48.9, -77.4), 7.5, 992.2
TUBE_MOUTH_Z = 991.1
CELL_X, CELL_Y = (150.7, 222.75), ((-60.15, -36.6), (-93.95, -66.45))  # the two rows of cells
RACK_X, RACK_Z, POD_SKIN_Y = (150.5, 222.9), (985.0, 1028.7), (-94.11, -36.49)  # where the pods' own skin is cut round them, and its underside and top


def cannon(kit: Kit) -> None:
    """The upper cannon in its gun shield, with its cooling sleeve, its recoil cylinders and the accumulators beside it."""
    x, y = CANNON_XY
    root = place((x, y, SHIELD_Z), AHEAD, UP)
    kit.add(slab(place((0.0, 26.5, SHIELD_Z + 2.4), AHEAD, RIGHT), 103.0, 45.4, 2.4, "hull_panel"), section="bridge")
    kit.add(lathe(root, CANNON, 24, "barrel"), section="cannons", solid=True)
    kit.add(lathe(root, [(342.0, CANNON_BORE_M), (322.0, CANNON_BORE_M), (322.0, 0.0)], 16, "bore"), section="cannons")
    for k in range(8):  # the cooling sleeve's fins
        h = 66.0 + 6.2 * k
        kit.add(lathe(root, [(h, 7.0), (h, 8.3), (h + 0.9, 8.3), (h + 0.9, 7.0)], 24, "gun_steel"), section="cannons")
    for k in range(6):  # the muzzle brake's slots
        t = 2.0 * np.pi * k / 6
        out = np.array([np.cos(t), np.sin(t), 0.0])
        kit.add(slab(place((*(np.array([x, y]) + 4.93 * out[:2]), SHIELD_Z - 331.5), out, AHEAD), 11.0, 1.3, 0.1, "bore_lip", sink=0.1), section="cannons")
    for a in (-1.0, 1.0):  # the recoil cylinders over it, and the cradle's yokes that hold all of it to the roof
        cx = x + a * 9.4
        kit.add(lathe(place((cx, y + 7.2, SHIELD_Z), AHEAD, UP), [(-1.0, 2.0), (44.0, 2.0), (44.0, 2.5), (47.0, 2.5), (47.0, 1.1), (112.0, 1.1), (112.0, 0.0)], 10, "steel"), section="cannons")
    for z in (296.0, 326.0, 356.0):
        kit.add(beam((x - 9.4, y + 6.8, z), (x - 9.4, 49.2, z), 3.0, 1.6, "fitting", AHEAD), beam((x + 9.4, y + 6.8, z), (x + 9.4, 49.2, z), 3.0, 1.6, "fitting", AHEAD),
                beam((x - 11.0, y + 8.8, z), (x + 11.0, y + 8.8, z), 3.4, 1.8, "fitting"), section="bridge")
    kit.line([(x - 11.8, y + 3.0, SHIELD_Z), (x - 11.8, y + 3.0, 310.0), (x - 8.6, y + 1.0, 302.0)], 0.6, "steel")
    # The accumulators: three on the port side of the cannon, one under it, one each side below.
    for ax, ay in DRUMS_AT:
        kit.add(lathe(place((ax, ay, SHIELD_Z), AHEAD, UP), DRUM, 18, "gun"), section="bridge", solid=True)
        for sx in (-1.0, 1.0):
            kit.line([(ax + sx * 3.2, ay - 5.4, SHIELD_Z), (ax + sx * 3.2, ay - 5.4, 326.0)], 0.45, "steel")
        kit.add(beam((ax, ay + 4.6, 350.0), (ax, 49.2, 350.0), 5.0, 2.0, "fitting", AHEAD), beam((ax, ay + 4.6, 324.0), (ax, 49.2, 324.0), 5.0, 2.0, "fitting", AHEAD), section="bridge")
    for sx in (-1.0, 1.0):
        kit.add(lathe(place((sx * BIG_DRUM_XY[0], BIG_DRUM_XY[1], SHIELD_Z), AHEAD, UP), [(h * BIG_DRUM[0], r * BIG_DRUM[1]) for h, r in DRUM], 20, "gun"), section="bridge", solid=True)
        for k in range(4):
            t = 2.0 * np.pi * (k + 0.5) / 4
            q = (sx * 34.3 + 7.5 * np.cos(t), 17.2 + 7.5 * np.sin(t))
            kit.line([(*q, SHIELD_Z), (*q, 322.0)], 0.55, "steel")
        kit.line([(sx * 26.0, 24.0, SHIELD_Z), (sx * 26.0, 24.0, 352.0), (sx * 12.0, 30.0, 346.0), (sx * 12.0, 33.4, 346.0)], 0.9, "steel")
    kit.tank(place((-6.0, 14.0, 350.0), DOWN, AHEAD), 40.0, 3.4)
    kit.tank(place((7.0, 14.0, 350.0), DOWN, AHEAD), 40.0, 3.4)
    kit.add(slab(place((0.5, 16.4, 352.0), DOWN, AHEAD), 60.0, 22.0, 2.4, "fitting", foot=True), section="bridge")
    kit.plating(place((0.0, 26.5, SHIELD_Z), AHEAD, RIGHT), 98.0, 40.0, 11, cover=0.22, size=(4.0, 12.0), parts=0.55)
    kit.windows(place((0.0, 45.4, SHIELD_Z), AHEAD, RIGHT), 60.0, 12, lit=0.7)
    # The hood's front: its red lamp in a hooded housing, and a red bar toward each corner.
    lamp = place(HOOD_LAMP, AHEAD, RIGHT)
    kit.add(slab(lamp, 6.4, 5.4, 1.2, "lip", bevel=0.6), lathe(lamp, [(1.0, 2.0), (1.9, 2.0), (1.9, 1.7), (1.5, 1.6)], 16, "steel"), lathe(lamp, [(1.5, 1.65), (1.8, 0.0)], 16, "red_lamp"), section="bridge")
    for sx in (-1.0, 1.0):
        kit.add(slab(lamp.moved(sx * HOOD_BAR_X), 14.0, 1.6, 0.4, "steel", bevel=0.2), slab(lamp.moved(sx * HOOD_BAR_X, 0.4), 13.0, 0.7, 0.2, "red_lamp", sink=0.05), section="bridge")


def boom(kit: Kit) -> None:
    """The boom: the second cannon's lens in its mouth, bolted collars at its joints, louvers in its side slots, lids on its roof blocks,
    and the two arms under it as sensor booms."""
    x, y, z = LENS_AT
    face = place((x, y, z + 3.0), AHEAD, UP)
    kit.add(lathe(face, [(0.0, LENS_M + 1.4), (2.6, LENS_M + 1.4), (3.0, LENS_M + 0.9), (3.0, LENS_M - 0.4), (1.6, LENS_M - 0.8), (1.6, LENS_M - 1.6), (0.8, LENS_M - 2.0), (0.8, LENS_M - 3.2)], 20, "steel"),
            lathe(face, [(0.8, LENS_M - 3.1), (0.2, 0.0)], 20, "bore"), section="cannons")
    for k in range(8):
        t = 2.0 * np.pi * (k + 0.5) / 8
        kit.add(beam((x + 4.0 * np.cos(t), y + 4.0 * np.sin(t), z + 1.6), (x + 7.4 * np.cos(t), y + 7.4 * np.sin(t), z + 0.4), 0.5, 0.8, "fitting", AHEAD), section="cannons")
    # The collars, each a ring of the boom's own outline with bolts.
    for cz, wide in ((49.0, 2.4), (101.0, 2.0), (149.0, 2.2), (166.5, 2.2), (189.0, 2.4)):
        axis = place((0.1, -60.7, cz), AFT, UP)
        kit.add(lathe(axis, [(-0.5 * wide, 13.2), (-0.5 * wide, 14.5), (0.5 * wide, 14.5), (0.5 * wide, 13.2)], 28, "steel"), section="cannons")
        for k in range(14):
            t = 2.0 * np.pi * (k + 0.5) / 14
            out = np.array([np.sin(t), np.cos(t), 0.0])
            kit.add(slab(Place(np.array([0.1, -60.7, cz]) + 14.45 * out, np.array(AFT), out, np.cross(AFT, out)), 0.9, 1.3, 0.5, "fitting"), section="cannons")
    for t in (0.35, 0.9, 2.24, 2.8, 3.8, 5.6):  # conduits along the barrel
        out = np.array([np.sin(t), np.cos(t), 0.0])
        p, q = np.array([0.1, -60.7, 53.0]) + 14.3 * out, np.array([0.1, -60.7, 187.0]) + 14.3 * out
        kit.line([p, q], 0.55, "steel", out, 22.0)

    def side(half: Kit) -> None:
        for k in range(13):  # the slots along the breech, each with its louver
            half.louver(place((22.2, -58.2, 270.6 + 13.05 * k), RIGHT, UP), 11.0, 5.2, pitch=1.4, deep=0.8)
        half.line([(23.3, -69.5, 254.0), (23.3, -69.5, 436.0)], 0.9, "steel", RIGHT, 13.05)
        half.line([(23.3, -72.4, 254.0), (23.3, -72.4, 436.0)], 0.6, "steel", RIGHT, 26.1)
        half.plating(place((23.3, -80.0, 345.0), RIGHT, AFT), 176.0, 12.0, 21, cover=0.4, size=(4.0, 14.0))
        half.plating(place((21.2, -63.0, 228.0), RIGHT, AFT), 44.0, 20.0, 22, cover=0.35, size=(4.0, 12.0))
        # The arms under the boom: ribs along each, a sensor head on its end and whips ahead of it.
        a, b = np.array([7.85, -110.0, 229.5]), np.array([7.85, -100.0, 262.0])
        way = (b - a) / np.sqrt(((b - a) ** 2).sum())
        out = np.cross(way, RIGHT)
        out = out if out[1] < 0.0 else -out
        for k in range(8):
            c = a + way * (-24.0 + 9.0 * k)
            half.add(slab(place(c - out * -5.6, out, RIGHT), 11.6, 1.2, 0.7, "steel"), slab(place(c + np.array([5.2, 0.0, 0.0]), RIGHT, way), 1.2, 10.0, 0.7, "steel"))
        nose = a - way * 27.5
        half.add(lathe(place(nose, -way, UP), [(-2.0, 0.0), (-2.0, 3.9), (2.5, 3.9), (3.5, 3.2), (3.5, 2.5), (2.4, 2.4), (2.4, 0.0)], 14, "steel"))
        for dy in (-1.0, 1.0):
            half.mast(place(nose + np.array([0.0, 3.4 * dy, 0.0]), -way, UP), 22.0, 0.35)

    kit.mirrored(side)
    for k in range(14):  # the lids on the roof's blocks
        z0 = 268.6 + 12.45 * k
        if z0 < 436.0:
            kit.box_hatch(place((0.0, -33.9, z0), UP, RIGHT), 11.0, 7.0)


def dishes(kit: Kit) -> None:
    """Forward on each flank: the long-range dish on its lattice foot, the coolant tanks, the gantry and its hoist."""

    def side(half: Kit) -> None:
        half.add(slab(place((43.7, -19.0, 565.0), RIGHT, AFT), 26.0, 30.0, 0.8, "hull_panel", bevel=0.3))
        half.dish(place((44.4, -19.0, 566.0), RIGHT, AFT), (0.42, 0.06, -0.9), 12.5, 19.0)
        half.tank(place((67.0, -9.4, 590.1), AHEAD, RIGHT), 27.0, 4.4)
        half.tank(place((67.0, -20.4, 590.1), AHEAD, RIGHT), 27.0, 4.4)
        half.line([(52.0, -9.4, 585.0), (48.4, -9.4, 585.0), (48.4, -31.0, 585.0), (43.4, -31.0, 585.0)], 0.8)
        half.line([(52.0, -20.4, 585.0), (46.2, -20.4, 585.0), (46.2, -33.6, 588.0), (80.0, -33.6, 588.0)], 0.6)
        half.box_hatch(place((72.0, -31.4, 590.1), AHEAD, RIGHT), 12.0, 7.0)
        # On the wall behind: two upright tanks, the gantry over them and its hoist.
        wall = 678.4
        for tx in (54.5, 66.0):
            half.tank(place((tx, -88.0, wall), AHEAD, UP), 34.0, 4.6, straps=3)
        half.line([(54.5, -70.6, 674.0), (54.5, -64.0, 674.0), (66.0, -64.0, 674.0), (66.0, -70.6, 674.0)], 0.7)
        half.line([(60.2, -64.0, 674.0), (60.2, -41.0, 674.0), (60.2, -41.0, 660.0), (60.2, -36.6, 660.0)], 0.55)
        half.girder((49.0, -47.0, 679.4), (49.0, -47.0, 643.0), UP, 4.2, 4.6, 5.2, 0.65)
        half.girder((49.0, -44.45, 661.3), (49.0, -36.4, 661.3), AHEAD, 2.9, 3.6, 4.2, 0.55)
        half.add(slab(place((49.0, -49.6, 652.0), DOWN, AHEAD), 5.0, 4.6, 2.6, "trim_yellow", bevel=0.4), pipe([(49.0, -52.0, 652.0), (49.0, -66.0, 652.0)], 0.2, "steel", 4),
                 lathe(place((49.0, -66.0, 652.0), DOWN, AHEAD), [(-0.6, 0.0), (-0.6, 1.2), (1.4, 1.2), (2.4, 0.4), (2.4, 0.0)], 8, "trim_yellow"))
        half.box_hatch(place((76.0, -58.0, wall), AHEAD, RIGHT), 9.0, 14.0)
        half.louver(place((76.0, -84.0, wall), AHEAD, UP), 18.0, 9.0)
        # The sensor domes under the flank's forward edge, on ringed feet.
        n = np.array([0.7513, -0.66, 0.0])
        for z in (683.0, 716.0, 727.5):
            half.add(lathe(place(np.array([81.4, -109.1, z]) + 0.0 * n, n, AFT), [(-0.6, 3.6), (0.7, 3.6), (0.9, 3.2), (0.9, 2.6), (1.9, 2.5), (2.8, 1.9), (3.4, 1.0), (3.6, 0.0)], 14, "steel"))

    kit.mirrored(side)


def braces(kit: Kit) -> None:
    """The truss over each flank's long slot: two chords, posts and diagonals of pipe, with gussets where they meet."""

    def side(half: Kit) -> None:
        x, y0, y1, z0, z1, bays = 83.0, -26.2, -11.6, 617.0, 882.5, 9
        step = (z1 - z0) / bays
        half.add(beam((x, y0, z0 - 1.0), (x, y0, z1 + 1.0), 2.4, 2.4, "hull_panel"), beam((x, y1, z0 - 1.0), (x, y1, z1 + 1.0), 2.4, 2.4, "hull_panel"))
        for k in range(bays + 1):
            z = z0 + step * k
            half.add(pipe([(x, y0, z), (x, y1, z)], 1.0, "steel", 8), slab(place((x, y0 + 1.4, z), UP, AFT), 4.2, 0.7, 2.0, "fitting"), slab(place((x, y1 - 1.4, z), DOWN, AFT), 4.2, 0.7, 2.0, "fitting"))
            if k < bays:
                a, b = (y0, y1) if k % 2 else (y1, y0)
                half.add(pipe([(x, a, z), (x, b, z + step)], 0.75 - 0.08 * (k % 2), "steel", 6), pipe([(x - 3.4, a, z), (x - 3.4, b, z + step)], 0.5, "steel", 5))
        half.line([(80.4, -25.4, z0), (80.4, -25.4, z1)], 0.6)
        half.line([(80.4, -12.2, z0), (80.4, -12.2, z1)], 0.6)

    kit.mirrored(side)


def approach(kit: Kit) -> None:
    """Round each recovery bay: lamp posts under the deck and on the ledge, red beacon masts, lit guide bars, hatches and conduits."""

    def side(half: Kit) -> None:
        back, sy, sz = RECESS_X[0], SIDE_AT[1], SIDE_AT[2]
        w, h = 0.5 * SIDE_M[0], 0.5 * SIDE_M[1]
        for z in (757.0, 862.0):
            half.add(slab(place((70.0, -37.2, z), DOWN, AFT), 5.0, 3.0, 1.0, "fitting"), pipe([(70.0, -37.8, z), (70.0, -42.0, z)], 0.7, "steel", 6),
                     slab(place((70.0, -42.0, z), DOWN, AFT), 7.0, 2.2, 1.2, "fitting", bevel=0.3), slab(place((70.0, -43.2, z), DOWN, AFT), 6.0, 1.4, 0.15, "window", sink=0.05))
        for z in (742.0, 876.0):
            half.add(slab(place((85.6, -96.6, z), UP, AFT), 3.0, 3.0, 0.8, "fitting"), pipe([(85.6, -96.4, z), (85.6, -84.6, z)], 0.55, "steel", 6))
        for k in range(9):  # lit bars and yellow ones in turn along the ledge, which lead a craft in
            half.add(slab(place((76.0, -96.55, sz - 24.0 + 6.0 * k), UP, RIGHT), 8.0, 0.8, 0.15, "window" if k % 2 == 0 else "trim_yellow", sink=0.0))
        half.add(slab(place((88.3, -98.4, sz), RIGHT, AFT), 152.0, 4.2, 0.7, "hull", bevel=0.3))
        half.add(slab(place((back, sy + h + 7.6, sz), RIGHT, AFT), 2.0 * w + 9.0, 1.6, 2.2, "hull", bevel=0.4))
        for z0, z1, seed in ((734.0, sz - w - 5.0, 31), (sz + w + 5.0, 885.0, 32)):
            mid, long = 0.5 * (z0 + z1), z1 - z0
            half.plating(place((back, -74.4, mid), RIGHT, AFT), long - 2.0, 32.0, seed, cover=0.34, size=(5.0, 13.0), parts=0.3, keep=((-5.0, 5.0, 0.0, 16.0),))
            half.box_hatch(place((back, -66.0, mid), RIGHT, UP), 13.0, 8.0)
        half.windows(place((back, sy + h + 13.4, sz), RIGHT, AFT), 146.0, 33, rows=3, row_m=2.4, lit=0.62, pitch=3.0)
        half.louver(place((back, sy + h + 4.6, sz - 46.0), RIGHT, AFT), 14.0, 4.6)
        half.louver(place((back, sy + h + 4.6, sz + 46.0), RIGHT, AFT), 14.0, 4.6)
        half.line([(back + 1.4, -92.5, 735.0), (back + 1.4, -92.5, sz - w - 6.0)], 0.9, "steel", RIGHT, 9.0)
        half.line([(back + 1.4, -92.5, sz + w + 6.0), (back + 1.4, -92.5, 884.0)], 0.9, "steel", RIGHT, 9.0)

    kit.mirrored(side)


def pods(kit: Kit) -> None:
    """The torpedo pods: six tubes a side in lined cells, each with a thin lip, clamps and its feed, open to its floor: the torpedo in it is
    a model of its own (:func:`torpedo_head`)."""
    x0, x1 = CELL_X

    def side(half: Kit) -> None:
        for y0, y1 in CELL_Y:
            my, mx, mz = 0.5 * (y0 + y1), 0.5 * (x0 + x1), 0.5 * (985.0 + POD_WALL_Z)
            half.add(slab(place((mx, my, POD_WALL_Z), AHEAD, RIGHT), x1 - x0 + 0.1, y1 - y0 + 0.1, 0.6, "hull_panel"))
            for ox, way in ((x0, 1.0), (x1, -1.0)):
                half.add(slab(place((ox, my, mz), (way, 0.0, 0.0), AFT), 43.5, y1 - y0 - 0.02, 0.35, "hull_panel"))
            for oy, way in ((y0, 1.0), (y1, -1.0)):
                half.add(slab(place((mx, oy, mz), (0.0, way, 0.0), AFT), 43.4, x1 - x0 - 0.9, 0.3, "hull_panel", sink=0.1))
        for y, way in ((POD_SKIN_Y[1], 1.0), (POD_SKIN_Y[0], -1.0)):  # the roof and the floor of the racks from outside, flush with the pod's skin
            half.add(slab(place((0.5 * sum(RACK_X), y, 0.5 * sum(RACK_Z)), (0.0, way, 0.0), AFT), RACK_Z[1] - RACK_Z[0], RACK_X[1] - RACK_X[0], 0.0, "hull_panel", sink=0.12))
        for y in TUBE_Y:
            for k, x in enumerate(TUBE_X):
                tube = place((x, y, POD_WALL_Z), AHEAD, UP)
                r = TUBE_M
                half.add(lathe(tube, [(0.2, r + 0.9), (2.0, r + 0.9), (2.2, r + 0.2), (33.0, r + 0.2), (33.4, r + 0.9), (POD_WALL_Z - TUBE_MOUTH_Z, r + 0.8), (POD_WALL_Z - TUBE_MOUTH_Z, r - 0.3),
                                      (POD_WALL_Z - LID_Z, r - 0.3)], 20, "steel"),  # fmt: skip
                         lathe(tube, [(POD_WALL_Z - LID_Z, r - 0.3), (TUBE_FLOOR_M, r - 0.3), (TUBE_FLOOR_M, 0.0)], 20, "bore"), solid=True)
                for a in (-1.0, 1.0):
                    half.add(slab(place((x + a * 3.0, y + r + 0.7, 994.0), UP, AFT), 4.0, 1.4, 1.2, "fitting"))
                for z in (1010.0,):
                    half.add(lathe(tube, [(POD_WALL_Z - z - 0.6, r + 0.1), (POD_WALL_Z - z - 0.6, r + 0.7), (POD_WALL_Z - z + 0.6, r + 0.7), (POD_WALL_Z - z + 0.6, r + 0.1)], 20, "fitting"))
                half.line([(x + 5.0, y - r - 1.6, POD_WALL_Z), (x + 5.0, y - r - 1.6, 1000.0), (x + 4.0, y - r + 0.8, 998.0)], 0.5)
                half.line([(x - 5.0, y + r + 1.6, POD_WALL_Z), (x - 5.0, y + r + 1.6, 1006.0), (x - 4.0, y + r - 0.8, 1004.0)], 0.4)
        # The pylon's inboard face, where the print had a jar and two lids: a loading hatch, its crane and a tank.
        n = np.array([0.717, 0.697, 0.0])
        deck = place(np.array([96.0, -31.3, 1039.0]), n, AFT)
        half.add(slab(deck, 43.0, 43.0, 1.6, "hull_panel", bevel=0.4, sink=1.4))
        half.add(slab(place((83.0, -14.6, 1029.0), n, AFT), 48.0, 7.0, 3.4, "hull", bevel=0.6, sink=3.0))
        top = deck.moved(0.0, 1.6)
        half.hatch(top.moved(-9.0, 0.0, 5.0), 5.4)
        half.hatch(top.moved(-9.0, 0.0, -6.6), 4.4)
        half.tank(top.moved(9.0, 0.0, 6.0), 15.0, 2.8)
        half.louver(top.moved(9.0, 0.0, -6.0), 12.0, 8.0)

    kit.mirrored(side)


TUBE_FLOOR_M = 4.0  # an empty tube's floor over the pod's back wall


def torpedo_head() -> list:
    """What shows of a torpedo in its tube (:func:`pods`), about the tube's mouth: the round head with the cross of its clamps and their hub."""
    r, back = TUBE_M, LID_Z - TUBE_MOUTH_Z
    at = place((0.0, 0.0, back), AHEAD, UP)
    return [lathe(at, [(0.0, 0.0), (0.0, r - 0.35), (0.35, 0.0)], 20, "bore_lip"), slab(at, 13.0, 0.9, 0.7, "fitting", foot=True), slab(at, 0.9, 13.0, 0.5, "fitting", foot=True), lathe(at, [(0.3, 1.6), (0.95, 1.6), (0.95, 0.0)], 10, "steel")]


def masts(kit: Kit) -> list[tuple[float, float, float]]:
    """The antennas over the hull; returns the tips that carry a red beacon."""
    tips = []
    for x, y, z, high in ((9.0, 125.4, 668.0, 34.0), (-9.0, 125.4, 668.0, 26.0), (14.0, 125.4, 1116.0, 30.0), (-14.0, 125.4, 1116.0, 42.0), (0.0, 125.4, 828.0, 18.0)):
        tip = kit.mast(place((x, y, z), UP, RIGHT), high)
        if high > 28.0:
            tips.append(tuple(float(c) for c in tip))
    for sx in (-1.0, 1.0):  # off the crossbar's ends and the bow block's keel
        for y in (8.0, 19.0):
            tip = kit.mast(place((sx * 128.0, y, 383.6), AHEAD, UP), 36.0 if y < 10.0 else 24.0)
            if y < 10.0:
                tips.append(tuple(float(c) for c in tip))
        kit.mast(place((sx * 34.0, -104.5, 470.0), DOWN, AFT), 26.0)
        kit.mast(place((sx * 28.0, -104.5, 478.0), DOWN, AFT), 17.0)
    return tips


# Where the print's thick barrel was, its drums and its torpedo tubes.
HOLLOWS = ((5.0, 15.0, 30.0, 45.0, 50.0, 285.0), (-50.0, 4.7, 250.0, 50.0, 48.5, 380.5),
           *((min(s * 150.75, s * 222.7), y0, 985.0, max(s * 150.75, s * 222.7), y1, 1028.45) for s in (1.0, -1.0) for y0, y1 in ((-60.1, -36.65), (-94.0, -66.5))))


def solids() -> list[tuple[str, np.ndarray]]:
    """The corners of the collision hulls of the bow cannon, the drums and the torpedo tubes with their section."""
    out = []
    rounds = [("cannons", CANNON_XY, line) for line in (((-1.0, 9.8), (60.0, 9.6)), ((60.0, 9.2), (201.0, 6.6)), ((201.0, 5.0), (342.0, 4.8)))]
    drum = ((-1.0, 5.7), (61.0, 5.7), (67.5, 1.6))
    rounds += [("bridge", at, drum) for at in DRUMS_AT]
    rounds += [("bridge", (sx * BIG_DRUM_XY[0], BIG_DRUM_XY[1]), tuple((h * BIG_DRUM[0], r * BIG_DRUM[1]) for h, r in drum)) for sx in (-1.0, 1.0)]
    turn, wide = 2.0 * np.pi * np.arange(12) / 12, 1.0 / np.cos(np.pi / 12)  # twelve flat sides round the circle, not within it
    for section, (x, y), line in rounds:
        out.append((section, np.array([(x + r * wide * np.cos(t), y + r * wide * np.sin(t), SHIELD_Z - h) for t in turn for h, r in line])))
    for side, s in (("r", 1.0), ("l", -1.0)):  # each row of torpedo tubes with its lids
        out += [(f"magazine_{side}", np.array([(s * x, y, z) for x in CELL_X for y in row for z in (TUBE_MOUTH_Z, POD_WALL_Z)])) for row in CELL_Y]
    return out


def fittings(kit: Kit) -> list[tuple[float, float, float]]:
    """All of it; returns the beacons' places."""
    for build in (cannon, boom, dishes, braces, approach, pods):
        build(kit)
    return masts(kit)


__all__ = ["CANNON_BORE_M", "CANNON_XY", "HOLLOWS", "HOOD_LAMP", "LENS_AT", "LENS_M", "MUZZLE_Z", "SHIELD_Z", "SINK_M", "fittings", "solids"]
