"""The Warlock's fittings from the neck aft, and under the hull: the neck's coolant pods, open lattice, tanks and lines, the turrets' drums, the engine
block's ports and shoulders, the engines' bells and their struts, the aft house's louvers.

Frame: the hull's (x to starboard, y up, z aft from the boom's tip; meters).
"""

from __future__ import annotations

from typing import NamedTuple

import numpy as np

from .ea_warlock_kit import Kit, beam, lathe, pipe, place, slab

UP, DOWN, AHEAD, AFT, RIGHT = (0.0, 1.0, 0.0), (0.0, -1.0, 0.0), (0.0, 0.0, -1.0), (0.0, 0.0, 1.0), (1.0, 0.0, 0.0)
# The neck's flanks: six pairs of coolant pods, the Omega's own, where the model has its round lids, and aft of them an open lattice.
POD_R, POD_PITCH, POD_COUNT, POD_Y = 4.7, 15.4, 6, (12.4, -2.4)
LATTICE_Y, LATTICE_Z, LATTICE_BAYS = (-9.8, 19.8), (1552.0, 1596.0), 3
BLOCK_Z = 1617.4


class Bell(NamedTuple):
    """An engine's bell: its axis, where the hull's own casing was cut, its mouth, its lip's radius outside and inside and its throat's depth."""

    axis: tuple[float, float]
    root_z: float
    mouth_z: float
    outer_m: float
    inner_m: float
    deep_m: float


BIG, SMALL = (1862.0, 1892.2, 26.4, 24.6, 26.0), (1921.0, 1946.4, 22.6, 20.8, 22.0)
BELLS = {"engine_top": Bell((0.0, 85.82), *BIG), "engine_low": Bell((0.0, -75.49), *BIG), "engine_top_r": Bell((54.82, 47.03), *SMALL), "engine_top_l": Bell((-54.82, 47.03), *SMALL),
         "engine_low_r": Bell((54.82, -36.69), *SMALL), "engine_low_l": Bell((-54.82, -36.69), *SMALL)}  # fmt: skip


def bell(kit: Kit, b: Bell) -> None:
    """A bell with a thin lip, a red band and a collar of blue petals round it, rings in its throat and an injector plate at the bottom."""
    axis = place((*b.axis, b.root_z), AFT, UP)
    long, r, q = b.mouth_z - b.root_z, b.outer_m, b.inner_m
    for profile, role in (([(-0.5, r - 3.0), (0.0, r - 1.0), (0.05 * long, r - 1.0)], "bell"), ([(0.05 * long, r - 1.0), (0.3 * long, r - 1.2), (0.32 * long, r - 0.4), (0.38 * long, r - 0.4), (0.4 * long, r - 1.1)], "trim_red"),
                          ([(0.4 * long, r - 1.1), (0.72 * long, r - 0.9), (long, r), (long, q)], "bell")):  # fmt: skip
        kit.add(lathe(axis, profile, 32, role), section="engines", solid=True)
    floor = long - b.deep_m
    steps = [(long, q)]
    for k in range(4):  # the throat narrows in rings
        h = long - b.deep_m * (0.22 + 0.2 * k)
        steps += [(h, q - 0.5 * k - 0.1), (h - 0.1, q - 0.5 * k - 1.0)]
    kit.add(lathe(axis, [*steps, (floor, q - 3.0), (floor, 0.0)], 32, "nozzle_throat"), section="engines", solid=True)
    plate = axis.moved(0.0, floor)
    kit.add(lathe(plate, [(0.0, 0.42 * q), (1.0, 0.42 * q), (0.5, 0.0)], 16, "nozzle"), section="engines")
    for k in range(9):
        t = 2.0 * np.pi * k / 9
        kit.add(lathe(plate.moved(0.62 * q * np.cos(t), 0.0, 0.62 * q * np.sin(t)), [(0.0, 1.9), (2.0, 1.4), (1.2, 0.0)], 6, "nozzle"), section="engines")
    petals = 12
    for k in range(petals):
        t = 2.0 * np.pi * (k + 0.5) / petals
        out = np.array([np.cos(t), np.sin(t), 0.0])
        at = np.array([*b.axis, b.mouth_z]) + (r - 0.35) * out
        kit.add(slab(place(at - np.array([0.0, 0.0, 0.14 * long]), out, AFT), 0.3 * long, 2.0 * np.pi * r / petals - 2.6, 0.55, "collar_blue", bevel=0.2), slab(place(at - np.array([0.0, 0.0, 0.5 * long]), out, AFT), 0.44 * long, 1.2, 0.8, "steel"),
                section="engines")
        kit.add(beam(at - np.array([0.0, 0.0, 0.66 * long]) + 0.2 * out, at - np.array([0.0, 0.0, 0.27 * long]) + 1.3 * out, 0.7, 0.7, "fitting", out), section="engines")


def engines(kit: Kit) -> None:
    """The six bells, the gimbal struts and fuel lines along them, and the pumps between."""
    for b in BELLS.values():
        bell(kit, b)

    def side(half: Kit) -> None:
        for y, way in ((71.6, 1.0), (-61.3, -1.0)):  # along the outside of the four small engines, where the print had square lugs
            up = (0.0, way, 0.0)
            for dx in (-2.6, 2.6):
                half.line([(54.8 + dx, y + way * 1.0, 1826.0), (54.8 + dx, y + way * 1.0, 1912.0)], 1.0, "steel", up, 14.0)
                half.add(lathe(place((54.8 + dx, y + way * 1.0, 1850.0), AFT, UP), [(-9.0, 0.9), (-9.0, 1.9), (13.0, 1.9), (13.0, 0.9)], 10, "fitting"))
            half.add(slab(place((54.8, y - way * 0.8, 1912.5), up, AFT), 5.0, 9.0, 3.2, "fitting", bevel=0.5), slab(place((54.8, y - way * 0.8, 1836.0), up, AFT), 6.0, 10.0, 3.4, "fitting", bevel=0.5))
        for y, way in ((15.8, 1.0), (-5.4, -1.0)):  # the pumps on the middle block
            up = (0.0, way, 0.0)
            half.add(slab(place((8.9, y, 1863.0), up, AFT), 26.0, 11.0, 1.6, "hull_panel", bevel=0.4))
            half.tank(place((6.2, y + way * 1.6, 1860.0), up, AFT), 20.0, 2.4)
            half.tank(place((11.8, y + way * 1.6, 1860.0), up, AFT), 20.0, 2.4)
            half.line([(6.2, y + way * 4.6, 1852.0), (6.2, y + way * 9.0, 1846.0), (6.2, y + way * 14.0, 1842.0)], 0.9)
            half.line([(11.8, y + way * 4.6, 1852.0), (11.8, y + way * 9.0, 1846.0), (11.8, y + way * 14.0, 1842.0)], 0.9)

    kit.mirrored(side)


def neck(kit: Kit) -> None:
    """The neck: feed lines along the grooves above and below, and along the middle of each flank two rows of red coolant pods
    with an open lattice aft of them, between tanks and valve boxes."""
    for y, up, z0, seed in ((52.6, UP, 1443.0, 41), (-42.2, DOWN, 1270.0, 42)):
        mid, long, way = 0.5 * (z0 + BLOCK_Z), BLOCK_Z - z0, up[1]
        bed = place((0.0, y, mid), up, AFT)
        kit.add(slab(bed, long - 0.2, 38.45, 0.7, "hull_panel"), section="neck", solid=True)
        for x, r in ((-13.6, 1.1), (-10.4, 0.8), (-7.9, 0.5), (13.6, 1.1), (10.3, 0.6)):
            kit.line([(x, y + way * (0.9 + r), z0 + 1.0), (x, y + way * (0.9 + r), BLOCK_Z)], r, "steel", up, 29.0)
        kit.line([(4.6, y + way * 2.6, z0 + 4.0), (4.6, y + way * 2.6, mid - 18.0), (-2.4, y + way * 2.6, mid - 8.0), (-2.4, y + way * 2.6, BLOCK_Z)], 1.4, "steel", up, 21.0)
        keep = [(-0.5 * long, -5.0, *sorted((-way * 3.0, -way * 6.4))), (-20.0, 0.5 * long, *sorted((way * 0.8, way * 4.0)))]  # the big line's own way
        for k in range(int(long // 58.0)):  # a tank and a hatch in turn, on the side the big line leaves free
            for z, tank in ((z0 + 30.0 + 58.0 * k, True), (z0 + 56.0 + 58.0 * k, False)):
                x = 4.2 if z > mid - 5.0 else -2.6
                if tank:
                    kit.tank(place((x, y + way * 0.6, z), up, AFT), 17.0, 2.6)
                else:
                    kit.box_hatch(place((x, y + way * 0.7, z), up, AFT), 9.0, 7.0)
                keep.append((z - mid - 9.5, z - mid + 9.5, -way * x - 4.2, -way * x + 4.2))
        kit.plating(place((0.0, y + way * 0.7, mid), up, AFT), long - 6.0, 12.0, seed, cover=0.16, keep=keep, size=(3.0, 8.0), parts=0.6)

    # Behind the lattice: the passage's floor, roof and ends, and the lines that cross it.
    (y0, y1), (z0, z1) = LATTICE_Y, LATTICE_Z
    mid = 0.5 * (z0 + z1)
    for at, out in (((0.0, y0 - 1.0, mid), UP), ((0.0, y1 + 1.0, mid), DOWN)):
        kit.add(slab(place(at, out, AFT), z1 - z0 + 2.0, 83.2, 1.0, "hull_dark", sink=0.0), section="neck")
    for at, out in (((0.0, 0.5 * (y0 + y1), z0 - 1.0), AFT), ((0.0, 0.5 * (y0 + y1), z1 + 1.0), AHEAD)):
        kit.add(slab(place(at, out, RIGHT), 83.2, y1 - y0, 1.0, "hull_dark", sink=0.0), section="neck")
    for px, py, r in ((-14.0, y0 + 2.2, 1.6), (12.0, y0 + 1.8, 1.2), (0.0, 0.5 * (y0 + y1), 0.9), (6.0, y1 - 1.6, 1.0), (-20.0, y1 - 1.2, 0.7)):
        kit.add(pipe([(px, py, z0 - 0.5), (px, py, z1 + 0.5)], r, "steel", 8), section="neck")

    def side(half: Kit) -> None:
        z0, z1, x = 1452.6, 1599.3, 41.6
        face = x + 1.8
        for low, high in ((-36.05, LATTICE_Y[0]), (LATTICE_Y[1], 45.95)):
            half.add(slab(place((x, 0.5 * (low + high), 0.5 * (z0 + z1)), RIGHT, AFT), z1 - z0 + 0.1, high - low, 1.8, "hull_panel", sink=0.0), solid=True)
        for low, high in ((1432.6, z0 + 0.4), (z1 - 0.4, BLOCK_Z + 0.2)):  # the walls behind the gaps at the panel's two ends
            half.add(slab(place((x - 0.7, 4.9, 0.5 * (low + high)), RIGHT, AFT), high - low, 83.0, 0.4, "hull_dark"))
        for low, high in ((z0 - 0.05, LATTICE_Z[0]), (LATTICE_Z[1], z1 + 0.05)):
            half.add(slab(place((x, 0.5 * sum(LATTICE_Y), 0.5 * (low + high)), RIGHT, AFT), high - low, LATTICE_Y[1] - LATTICE_Y[0], 1.8, "hull_panel", sink=0.0), solid=True)
        for k in range(POD_COUNT):
            z = LATTICE_Z[0] - 9.0 - POD_PITCH * k
            for y in POD_Y:
                at = place((face, y, z), RIGHT, AFT)
                half.add(slab(at, 14.0, 13.6, 0.8, "fitting"), slab(at.moved(0.0, 0.8), 11.6, 11.8, 0.9, "hull_dark"))
                half.add(lathe(at.moved(0.0, 1.7), [(0.0, POD_R + 0.7), (1.0, POD_R + 0.7), (1.0, POD_R + 0.4)], 12, "steel"),
                         lathe(at.moved(0.0, 1.7), [(1.0, POD_R + 0.45), (2.4, POD_R + 0.45), (5.2, POD_R - 1.2), (5.7, POD_R - 2.0), (5.7, 0.0)], 12, "pod_red"))
                half.add(slab(at.moved(0.0, 7.3), 1.2, 4.6, 0.5, "steel"))
        half.add(slab(place((face, 0.5 * sum(LATTICE_Y), LATTICE_Z[0] - 19.0 - POD_PITCH * (POD_COUNT - 1)), RIGHT, UP), 24.0, 1.6, 0.5, "trim_yellow"))  # a caution stripe ahead of the pods
        # The lattice: two rows of openings that show the sky through the neck.
        y, step = 0.5 * sum(LATTICE_Y), (LATTICE_Z[1] - LATTICE_Z[0]) / LATTICE_BAYS
        half.add(beam((x + 0.3, y, LATTICE_Z[0] - 0.5), (x + 0.3, y, LATTICE_Z[1] + 0.5), 1.9, 2.6, "steel", RIGHT))
        for k in range(LATTICE_BAYS + 1):
            z = LATTICE_Z[0] + step * k
            if 0 < k < LATTICE_BAYS:
                half.add(beam((x + 0.2, LATTICE_Y[0] - 0.3, z), (x + 0.2, LATTICE_Y[1] + 0.3, z), 1.5, 2.2, "steel", RIGHT))
            if k < LATTICE_BAYS:
                for low, high in ((LATTICE_Y[0], y), (y, LATTICE_Y[1])):
                    p, q = (low, high) if k % 2 else (high, low)
                    half.add(pipe([(x - 0.6, p, z), (x - 0.6, q, z + step)], 0.4, "steel", 5))
        for y in (22.4, 30.6, 45.0, -12.4, -20.6, -35.0):  # rails between the rows
            half.add(slab(place((face, y, 0.5 * (z0 + z1)), RIGHT, AFT), z1 - z0 - 0.4, 1.4, 3.4, "steel", bevel=0.3))
        for y, way, seed in ((37.6, 1.0, 43), (-28.0, -1.0, 44)):
            row = place((face, y, 0.5 * (z0 + z1)), RIGHT, AFT)
            half.tank(row.moved(-48.0), 34.0, 4.2, straps=3)
            half.tank(row.moved(-8.0), 34.0, 4.2, straps=3)
            half.louver(row.moved(22.0), 15.0, 11.0)
            half.louver(row.moved(40.0), 15.0, 11.0)
            half.hatch(row.moved(59.0), 5.2)
            half.line([(face + 1.6, y + way * 5.9, z0 + 2.0), (face + 1.6, y + way * 5.9, z1 - 2.0)], 0.7, "steel", RIGHT, 24.0)
            half.line([(face + 1.4, y - way * 5.6, z0 + 2.0), (face + 1.4, y - way * 5.6, z1 - 2.0)], 0.5, "steel", RIGHT, 36.0)
        for y in (26.4, -16.6):
            half.line([(face + 1.6, y + 1.2, z0 + 1.0), (face + 1.6, y + 1.2, z1 - 1.0)], 0.9, "steel", RIGHT, 24.0)
            half.line([(face + 1.2, y - 1.7, z0 + 1.0), (face + 1.2, y - 1.7, z1 - 1.0)], 0.55, "steel", RIGHT, 24.0)

    kit.mirrored(side)


def barbettes(kit: Kit) -> None:
    """The drums under the lower block that two big turrets hang from: rings, ribs, a ladder and a flat foot; and rings round the other seats below."""

    def side(half: Kit) -> None:
        foot = place((64.7, -149.0, 914.35), DOWN, AFT)
        half.add(lathe(foot, [(-1.6, 19.3), (-1.6, 20.1), (0.25, 20.1), (0.7, 19.6), (0.7, 0.0)], 32, "steel"), lathe(foot, [(-16.0, 19.2), (-16.0, 19.9), (-14.6, 19.9), (-14.6, 19.2)], 32, "steel"))
        for k in range(16):
            t = 2.0 * np.pi * (k + 0.5) / 16
            out = np.array([np.cos(t), 0.0, np.sin(t)])
            half.add(slab(place(np.array([64.7, -141.9, 914.35]) + 19.2 * out, out, DOWN), 12.0, 1.1, 0.6, "fitting"))
        for k in range(12):
            t = 2.0 * np.pi * k / 12
            half.add(slab(foot.moved(16.6 * np.cos(t), 0.7, 16.6 * np.sin(t)), 1.6, 1.6, 0.5, "fitting"))

    kit.mirrored(side)


def block(kit: Kit) -> None:
    """The engine block: the reactor's purge ports in their frames, and on the shoulders sensor heads where the print had lumps."""

    def side(half: Kit) -> None:
        # The face the ports lie in leans outboard going aft.
        out, along = np.array([0.75, 0.0, -0.66]), np.array([0.66, 0.0, 0.75])
        for a in (-9.6, 9.6):
            for y in (15.4, -5.2):
                at = place(np.array([95.6, y, 1702.9]) + a * along + 0.35 * out / np.sqrt(out @ out), out, along)
                half.add(lathe(at, [(-1.0, 9.9), (2.6, 9.9), (3.2, 9.3), (3.2, 8.3), (1.8, 8.0)], 20, "steel"), lathe(at, [(1.4, 8.05), (1.4, 0.0)], 20, "bore_lip"))
                for k in range(5):
                    b = -5.6 + 2.8 * k
                    half.add(slab(at.moved(b, 1.0), 0.8, 2.0 * float(np.sqrt(64.0 - b * b)) - 0.4, 1.6, "steel"))
                half.add(slab(at.moved(0.0, 2.2), 15.6, 1.3, 1.3, "fitting"), slab(at.moved(-10.6), 3.4, 3.0, 4.4, "fitting", bevel=0.5))
        for y, way in ((88.45, 1.0), (-78.2, -1.0)):
            foot = place((58.5, y, 1643.0), (0.0, way, 0.0), AHEAD)
            half.add(lathe(foot, [(-0.8, 8.2), (0.9, 8.2), (1.2, 0.0)], 16, "fitting"), lathe(foot, [(1.1, 5.4), (3.6, 5.4), (5.2, 4.9), (7.6, 3.2), (8.6, 1.4), (8.8, 0.0)], 16, "steel"))
            half.mast(foot.moved(-6.4, 1.0, 4.4), 21.0, 0.4)
            half.mast(foot.moved(-6.4, 1.0, -4.4), 13.0, 0.35)

    kit.mirrored(side)


def house(kit: Kit) -> None:
    """The aft house: cooling fins between the slabs under its roof."""
    for y in (98.1, 106.6, 115.0, 123.3):
        for x in np.arange(-10.0, 10.1, 2.5):
            kit.add(slab(place((float(x), y, 1421.9), AFT, UP), 3.9, 0.4, 2.6, "steel"))


def solids() -> list[tuple[str, np.ndarray]]:
    """The corners of the collision hulls round the bells and round the neck's flanks, each with its section."""
    out, sides = [], 18
    for b in BELLS.values():  # three staves to a bell, so its throat stays open
        for first in range(0, sides, sides // 3):
            turn = 2.0 * np.pi * np.arange(first, first + sides // 3 + 1) / sides
            rings = [(b.outer_m / np.cos(np.pi / sides), t) for t in turn] + [(b.inner_m - 3.5, t) for t in turn]
            out.append(("engines", np.array([(b.axis[0] + r * np.cos(t), b.axis[1] + r * np.sin(t), z) for r, t in rings for z in (b.root_z - 0.5, b.mouth_z)])))
    out += [("neck", np.array([(s * x, y, z) for x in (36.0, 45.0) for y in (-36.0, 45.9) for z in (1452.6, 1599.3)])) for s in (1.0, -1.0)]
    out += [("neck", np.array([(x, y, z) for x in (-19.1, 19.1) for y in ys for z in (z0, BLOCK_Z)])) for ys, z0 in (((48.0, 53.3), 1443.5), ((-42.9, -37.6), 1270.2))]  # the grooves' beds
    return out


# Where the print's lids, plugs and lump guns stood on the neck's flanks, its
# sprues in the grooves above and below, its engines' mouths and the lugs beside them.
HOLLOWS = (*((min(s * 41.7, s * 90.0), -35.9, 1452.7, max(s * 41.7, s * 90.0), 45.8, 1599.2) for s in (1.0, -1.0)),
           *((b.axis[0] - b.outer_m - 2.0, b.axis[1] - b.outer_m - 2.0, b.root_z + 4.0, b.axis[0] + b.outer_m + 2.0, b.axis[1] + b.outer_m + 2.0, b.mouth_z + 16.0) for b in BELLS.values()),
           *((min(s * 46.5, s * 63.0), y0, 1838.0, max(s * 46.5, s * 63.0), y1, 1950.0) for s in (1.0, -1.0) for y0, y1 in ((72.6, 99.0), (-89.0, -61.5))),
           (-19.1, 52.8, 1443.5, 19.1, 70.0, 1617.3), (-19.1, -60.0, 1270.2, 19.1, -42.4, 1617.3),
           *((min(s * 0.3, s * 17.6), y0, 1841.3, max(s * 0.3, s * 17.6), y1, 1887.0) for s in (1.0, -1.0) for y0, y1 in ((15.2, 36.4), (-26.0, -5.0))))


def fittings(kit: Kit) -> None:
    for build in (neck, barbettes, block, house, engines):
        build(kit)


__all__ = ["BELLS", "Bell", "HOLLOWS", "fittings", "solids"]
