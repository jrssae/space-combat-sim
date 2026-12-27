"""The docking bay of the transfer station at Io: the tube with its cross-shaped mouth, the lock behind it with the frame of its sawtooth door
(the leaves are ``io_station_door.py``'s), the way in, and the hall where a crew shuttle and a survey shuttle load side by side.

The tube's cross and its length are the source model's, brought to the size of the show's mouth (``io_station_hub.cross``). The model's tube is an open
pipe through the whole middle; the lock, the hall and everything in it are drawn here, after Babylon 5's docking bay.

Everything docking needs is in the bay's hardpoint: the two platforms lie side by side, level and along the bay's axis, ``berth_across_m`` says how far
to starboard of the door's middle each craft rests, ``berth_run_m`` how far back from the door, and ``berth_height_m`` how far over the middle of the
mouth. The door is too narrow for both craft side by side, so a craft comes in along the middle, moves sideways over its platform and comes down.
Docking must fly that sideways move: a straight lane out of a berth would clip the door. The station's docking is switched off by its data, not here
(``carrier_launch`` in ``data/capitals/capitals.json``).

The faces inside the lock's door lie on the layer the sun does not light: the bay's own box holds the way in between the arms, :func:`indoors` the rest.
"""

from __future__ import annotations

import math

import numpy as np

from ..styles import Style
from . import capital as cp
from .io_station_hub import WALL_Z, cross, inset
from .io_station_ring import chance
from .io_station_solids import AXIS, Heap, outline_of

NAME = "bay_dock"
MOUTH_Z = -74.0  # the show's mouth stands this far ahead of the ring's plane
SKIN_M = 1.0  # the tube's walls
LOCK_Z = (-62.0, -54.0)  # the lock's front and back plate, with the door between them
DOOR_Z = -58.0
OPENING = (15.0, 11.5, 4.0)  # half the lock's opening, and how far its corners are cut
HOUSING = (17.4, 28.0)  # half the width, and the height, of the raised collar the leaves slide into
HALL_Z = (-WALL_Z + 0.4, 45.0)  # where the way in opens into the hall, and its back wall
HALL = (33.4, 21.2, 10.4)  # half the hall, and how far its corners are cut
DECK_Y = -9.4  # the berths' platforms, level with the floor of the mouth's arms
RIBS = ((-70.4, -69.0, 0.8), (-67.2, -66.2, 0.5), *((-49.2 + 3.1 * k, -48.0 + 3.1 * k, 0.8 if k % 3 == 0 else 0.45) for k in range(12)))  # round the tube: from z, to z, height
CRAFT = ("ea_shuttle", "ea_survey_shuttle")  # the crew shuttle to starboard, the survey shuttle to port
ACROSS_M = (20.0, -20.0)  # each berth's middle, to starboard of the bay's axis
RUN_M = (80.4, 70.8)  # how far back from the door each craft's middle rests
CARRY_M = 2.4  # a craft's underside stays this far over the platforms' level until it is over its own
CRAFT_M = ((18.8, 10.7, 38.0), (20.0, 18.3, 47.5))  # their width with the wings folded, height, and length
RED, WARM, COOL = (1.0, 0.10, 0.045), (1.0, 0.86, 0.66), (0.86, 0.92, 1.0)

INSIDE = inset(cross(), SKIN_M)
OPEN = outline_of([(OPENING[0], OPENING[1] - OPENING[2]), (OPENING[0] - OPENING[2], OPENING[1])])
ROOM = outline_of([(HALL[0], HALL[1] - HALL[2]), (HALL[0] - HALL[2], HALL[1]), (10.0, HALL[1])])  # the last lies on the roof's edge, so that no face cuts across the way in
ARM_X = float(np.sort(np.unique(np.round(INSIDE[INSIDE[:, 1] > -DECK_Y - 0.05][:, 0], 6)))[-1])  # how far out the arms are as high as the deck is low


def _within(points: np.ndarray, outline: np.ndarray, by: float = 0.05) -> np.ndarray:
    """Which places lie inside an outline seen along the axis, or on it."""
    grown = inset(outline, -by)
    x, y = points[:, 0], points[:, 1]
    inside = np.zeros(len(points), dtype=bool)
    for a, b in zip(grown, np.roll(grown, -1, axis=0), strict=True):
        over = (a[1] > y) != (b[1] > y)
        if over.any():
            inside[over] ^= x[over] < a[0] + (b[0] - a[0]) * (y[over] - a[1]) / (b[1] - a[1])
    return inside


def indoors(points: np.ndarray) -> np.ndarray:
    """Which places lie behind the lock's door, in the way in or the hall (authored frame)."""
    z = points[:, 2]
    way = (z > DOOR_Z + 0.01) & (z < HALL_Z[0] + 0.05)
    hall = (z >= HALL_Z[0] - 0.05) & (z < HALL_Z[1] + 0.05)
    return (way & _within(points, INSIDE)) | (hall & _within(points, ROOM))


BERTH_AXES = np.array([[1.0, 0.0, 0.0], [0.0, 0.0, 1.0], [0.0, 1.0, 0.0]])  # a berth's axes, as rows: to starboard, back along it, up


def berth(k: int, back_m: float, side_m: float = 0.0, y: float = DECK_Y) -> np.ndarray:
    """A place along a berth's platform: so far back from the door, and to the side of its middle."""
    return np.array([ACROSS_M[k] + side_m, y, DOOR_Z + back_m])


# --- the tube ----------------------------------------------------------------------------------------------------------------------------
def tube() -> Heap:
    """The tube outside, its pale mouth, and what of its inside the sun reaches ahead of the lock."""
    heap = Heap()
    skin, back = cross(), -WALL_Z + 0.6
    heap.walls(skin, MOUTH_Z + 2.2, back, "tube")
    lip = inset(skin, -1.1)
    heap.walls(lip, MOUTH_Z, MOUTH_Z + 2.2, "hoop")
    heap.between(skin, lip, MOUTH_Z + 2.2, "hoop", True)
    heap.between(INSIDE, lip, MOUTH_Z, "hoop", False)
    heap.walls(INSIDE, MOUTH_Z, MOUTH_Z + 1.8, "hoop", inside=True)
    heap.walls(INSIDE, MOUTH_Z + 1.8, LOCK_Z[0], "mouth", inside=True)
    frame = inset(INSIDE, 0.6)
    for z in (-68.6,):  # a frame inside the mouth
        heap.between(frame, INSIDE, z, "red", False)
        heap.walls(frame, z, z + 1.2, "red", inside=True)
        heap.between(frame, INSIDE, z + 1.2, "red", True)
    # Ribs round the outside, close together as the model has them.
    for z0, z1, high in RIBS:
        band = inset(skin, -high)
        heap.between(skin, band, z0, "tube_rib", False)
        heap.walls(band, z0, z1, "tube_rib")
        heap.between(skin, band, z1, "tube_rib", True)
    # Rails and boxes along the flats above, below and beside the arms.
    ex, ey = np.eye(3)[0], np.eye(3)[1]
    top, arm = float(skin[:, 1].max()), float(skin[np.abs(skin[:, 0] - ARM_X) < 3.0][:, 1].max())
    for up in (-1.0, 1.0):
        axes = np.array([ex, AXIS, up * ey])
        for x in (-11.0, 11.0):
            heap.block((x, up * (top + 0.3), -33.0), axes, (0.55, 18.0, 0.6), "steel", 0.15, bottom=False)
        heap.block((0.0, up * (top + 0.6), -40.5), axes, (3.4, 2.6, 0.9), "machine", 0.4, bottom=False)
        for x in (-22.0, 22.0):
            heap.block((x, up * (arm + 0.42), -38.0), axes, (0.5, 24.0, 0.5), "steel", 0.15, bottom=False)
            for k in range(3):
                deep = 1.6 + 1.6 * chance(int(k + 8 * (x > 0) + 16 * (up > 0)), 71)
                heap.block((x + 0.5, up * (arm + 0.7), -56.0 + 14.0 * k), axes, (1.9, deep, 1.0), "machine" if k % 2 else "tube_rib", 0.3, bottom=False)
        # The raised collar the door's leaves slide into, with a lamp over the mouth's edge.
        wide, high = HOUSING
        mid = 0.5 * (LOCK_Z[0] + LOCK_Z[1])
        heap.block((0.0, up * (0.5 * (top + high) - 1.4), mid), axes, (wide, 7.4, 0.5 * (high - top) + 1.4), "tube_rib", 1.4, "tube", bottom=False)
        heap.solid_box((0.0, up * 0.5 * (top + high), mid), axes, (wide, 7.4, 0.5 * (high - top)))
    # The walls stop shots and craft; the hole stays open.
    for k in range(len(skin)):
        a, b = skin[k], skin[(k + 1) % len(skin)]
        c, d = INSIDE[k], INSIDE[(k + 1) % len(skin)]
        heap.solid(np.array([(*p, z) for p in (a, b, c, d) for z in (MOUTH_Z, HALL_Z[0])]))
    return heap


# --- the lock ----------------------------------------------------------------------------------------------------------------------------
def lock() -> Heap:
    """The two plates across the tube with the opening the door shuts, its frame, and the lamps on it."""
    heap = Heap()
    front, back = LOCK_Z
    heap.between(OPEN, INSIDE, front, "lock", False)
    heap.between(OPEN, INSIDE, back, "bay_metal", True)
    heap.walls(OPEN, front, DOOR_Z - 1.2, "jamb", inside=True)
    heap.walls(OPEN, DOOR_Z - 1.2, DOOR_Z + 1.2, "machine", inside=True)
    heap.walls(OPEN, DOOR_Z + 1.2, back, "jamb", inside=True)
    wide = inset(OPEN, -1.3)
    heap.between(OPEN, wide, front - 0.5, "hoop", False)  # a pale frame round the opening
    heap.walls(wide, front - 0.5, front, "hoop")
    heap.walls(OPEN, front - 0.5, front, "hoop", inside=True)
    for x in (-13.0, 13.0):  # signal lamps beside the frame's upper corners
        for y in (-13.8, 13.8):
            heap.block((x, y, front - 0.5), np.array([(1.0, 0.0, 0.0), (0.0, 1.0, 0.0), -AXIS]), (1.0, 0.7, 0.5), "bay_lamp" if y > 0.0 else "window", 0.15, bottom=False)
    for a, b in zip(OPEN, np.roll(OPEN, -1, axis=0), strict=True):  # what stops a craft beside the opening
        way = 0.5 * (a + b)
        far = 0.3 if min(abs(way)) > 0.1 else 1.3  # the slanting corners stay within the tube
        reach = np.array([a, b, a + way * far, b + way * far])
        lim = np.stack([np.clip(reach[:, 0], -32.0, 32.0), np.clip(reach[:, 1], -21.0, 21.0)], axis=1)
        heap.solid(np.array([(*p, z) for p in lim for z in (front, back)]))
    return heap


# --- the way in ---------------------------------------------------------------------------------------------------------------------------
def way_in() -> Heap:
    """From the lock to the hall: gray metal in red light, with frames, lit strips and the lamps that mark the lanes."""
    heap = Heap()
    z0, z1 = LOCK_Z[1], HALL_Z[0]
    floors = ["bay_metal"] * len(INSIDE)
    for k in range(len(INSIDE)):
        a, b = INSIDE[k], INSIDE[(k + 1) % len(INSIDE)]
        if abs(a[1] - b[1]) < 1e-6 and a[1] < 0.0:
            floors[k] = "bay_deck"
    heap.walls(INSIDE, z0, z1, floors, inside=True)
    frame = inset(INSIDE, 0.55)
    for z in (-47.0, -39.0, -31.0, -23.0, -15.0):
        heap.between(frame, INSIDE, z, "bay_metal", False)
        heap.walls(frame, z, z + 1.3, "bay_metal", inside=True)
        heap.between(frame, INSIDE, z + 1.3, "bay_metal", True)
    arm = float(-DECK_Y)
    for z in (-43.0, -35.0, -27.0, -19.0):
        for sx in (-1.0, 1.0):
            for sy in (-1.0, 1.0):  # lamps in the corners of the arms, red above and pale below, where the lanes pass
                c = np.array([sx * (ARM_X - 1.6), sy * (arm - 0.08), z])
                half = (0.8, 1.6) if sy > 0.0 else (0.5, 0.5)
                heap.flat([c + (dx * half[0], 0.0, dz * half[1]) for dx, dz in ((-1, -1), (1, -1), (1, 1), (-1, 1))], "bay_lamp" if sy > 0.0 else "window", (0.0, -sy, 0.0))
    high = float(INSIDE[:, 1].max()) - 0.08
    for z in np.arange(-51.0, -13.0, 4.0):  # the approach line: a row of lamps down the middle of the roof and of the floor
        for sy in (-1.0, 1.0):
            heap.flat([(dx * 0.35, sy * high, float(z) + dz * 0.9) for dx, dz in ((-1, -1), (1, -1), (1, 1), (-1, 1))], "window_front", (0.0, -sy, 0.0))
    return heap


# --- the hall -----------------------------------------------------------------------------------------------------------------------------
def hall() -> Heap:
    """The hall: its walls, two berths with their platforms and loading arms, the quay between them, a crane, the control gallery and its lamps."""
    heap = Heap()
    z0, z1 = HALL_Z
    x_, y_, _z = np.eye(3)
    heap.between(INSIDE, ROOM, z0, "bay_metal", True)
    roles = ["bay_deck" if abs(a[1] - b[1]) < 1e-6 and a[1] < 0.0 else "bay_metal" for a, b in zip(ROOM, np.roll(ROOM, -1, axis=0), strict=True)]
    heap.walls(ROOM, z0, z1, roles, inside=True)
    heap.flat(np.column_stack([ROOM, np.full(len(ROOM), z1)]), "bay_metal", -AXIS)
    frame = inset(ROOM, 0.7)
    for z in (-3.0, 9.0, 21.0, 33.0):
        heap.between(frame, ROOM, z, "bay_metal", False)
        heap.walls(frame, z, z + 1.5, "bay_metal", inside=True)
        heap.between(frame, ROOM, z + 1.5, "bay_metal", True)
    for k in range(2):
        _berth(heap, k)
    # The quay between the berths, with what is loaded and unloaded there.
    heap.block((0.0, DECK_Y - 0.7, 31.0), np.array([x_, AXIS, y_]), (3.9, 13.9, 0.7), "bay_deck", 0.1)
    for z in (22.0, 38.0):
        heap.block((0.0, 0.5 * (DECK_Y - 1.4 - HALL[1]), z), np.array([x_, AXIS, y_]), (1.2, 1.2, 0.5 * (HALL[1] + DECK_Y - 1.4)), "bay_metal", bottom=False)
    for k in range(9):
        size = (0.9 + 0.35 * chance(k, 81), 1.0 + 0.5 * chance(k, 83), 0.6 + 0.3 * chance(k, 87))
        at = ((-2.2, 0.0, 2.2)[k % 3], DECK_Y + size[2] - 0.02, 20.5 + 4.6 * (k // 3) + 1.2 * chance(k, 89))
        heap.block(at, np.array([x_, AXIS, y_]), size, ("crate", "crate_red", "crate_gray")[int(3.0 * chance(k, 91))], 0.08, bottom=False)
    for sx in (-1.0, 1.0):  # stacks on the hall's floor, ahead of the berths
        for k in range(6):
            size = (1.9, 2.4, 1.5 + 0.4 * chance(k + 8 * (sx > 0), 93))
            at = (sx * (15.6 + 4.3 * (k % 2)), -HALL[1] + size[2] + (k // 4) * 2.85, -8.0 + 5.4 * (k // 2 % 2))
            heap.block(at, np.array([x_, AXIS, y_]), size, ("crate_gray", "crate", "crate_red")[int(3.0 * chance(k + 8 * (sx > 0), 97))], 0.1, bottom=False)
    # The crane: two rails under the roof, a bridge across them and its trolley.
    for x in (-15.0, 15.0):
        heap.block((x, HALL[1] - 1.5, 0.5 * (z0 + z1)), np.array([x_, AXIS, -y_]), (0.7, 0.5 * (z1 - z0) - 0.6, 0.6), "steel")
        for z in (-3.0, 9.0, 21.0, 33.0):
            heap.block((x, HALL[1] - 0.6, z + 0.75), np.array([x_, AXIS, -y_]), (0.45, 0.5, 0.6), "steel")
    heap.block((0.0, HALL[1] - 3.0, 15.0), np.array([x_, AXIS, y_]), (17.0, 1.1, 0.95), "hazard", 0.2)
    heap.block((5.0, HALL[1] - 4.5, 15.0), np.array([x_, AXIS, y_]), (1.8, 1.8, 0.9), "machine", 0.3)
    heap.bar((5.0, HALL[1] - 5.2, 15.0), (5.0, HALL[1] - 8.4, 15.0), 0.18, "steel", 5)
    # The control gallery over the quay in the back wall, and window rows along the slanting walls.
    heap.block((0.0, 13.0, z1 - 1.6), np.array([x_, y_, -AXIS]), (13.0, 2.9, 1.7), "bay_metal", 0.7)
    for k in range(9):
        x = -10.4 + 2.6 * k
        heap.flat([(x + dx, 13.1 + dy, z1 - 3.45) for dx, dy in ((-1.1, -1.0), (1.1, -1.0), (1.1, 1.0), (-1.1, 1.0))], "window_warm", -AXIS)
    for sx in (-1.0, 1.0):
        out = np.array([-sx, -1.0, 0.0]) / math.sqrt(2.0)
        up = np.array([-sx, 1.0, 0.0]) / math.sqrt(2.0)
        foot = np.array([sx * HALL[0], HALL[1] - HALL[2], 0.0])
        for k in range(16):
            z = -7.0 + 3.1 * k
            if any(-1.4 < z - c < 2.9 for c in (-3.0, 9.0, 21.0, 33.0)) or chance(k + 32 * (sx > 0), 101) > 0.8:
                continue
            c = foot + up * 5.0 + out * 0.1 + AXIS * z
            heap.flat([c + up * du + AXIS * dz for du, dz in ((-0.7, -0.9), (0.7, -0.9), (0.7, 0.9), (-0.7, 0.9))], "window_warm", out)
    # Lamps under the roof over each berth, and red ones along the floor's edges.
    for z in (-9.0, 3.0, 15.0, 27.0, 39.0):
        for x in (-20.5, -9.0, 9.0, 20.5):
            heap.flat([(x + dx, HALL[1] - 0.08, z + dz) for dx, dz in ((-1.7, -0.45), (1.7, -0.45), (1.7, 0.45), (-1.7, 0.45))], "hall_lamp", -y_)
        for sx in (-1.0, 1.0):
            heap.flat([(sx * (HALL[0] - 0.08), DECK_Y + 5.0 + dy, z + dz) for dy, dz in ((-0.4, -1.4), (0.4, -1.4), (0.4, 1.4), (-0.4, 1.4))], "bay_lamp", (-sx, 0.0, 0.0))
    _solids(heap)
    _points(heap)
    return heap


def _berth(heap: Heap, k: int) -> None:
    """A berth: a platform on legs under the craft's place, edged with lamps, and a loading arm from the back wall to the craft's stern."""
    axes = BERTH_AXES
    wide, _tall, long = CRAFT_M[k]
    half_w, half_l = 0.5 * wide - 1.2, 0.5 * long - 2.6
    mid = berth(k, RUN_M[k], 0.0, DECK_Y - 0.8)
    heap.block(mid, axes, (half_w, half_l, 0.8), "bay_deck", 0.0)
    for sx in (-1.0, 1.0):
        heap.block(berth(k, RUN_M[k], sx * (half_w - 0.55), DECK_Y + 0.02), axes, (0.5, half_l - 0.4, 0.1), "hazard", 0.05, bottom=False)
        for j in range(6):
            at = berth(k, RUN_M[k] + half_l * (-0.86 + 0.344 * j), sx * (half_w - 1.8), DECK_Y + 0.1)
            heap.flat([at + axes[0] * dx + axes[1] * dz for dx, dz in ((-0.35, -0.35), (0.35, -0.35), (0.35, 0.35), (-0.35, 0.35))], "window", (0.0, 1.0, 0.0))
        for share in (-0.72, 0.0, 0.72):
            out = abs(float(berth(k, 0.0, sx * (half_w - 1.8))[0])) + 0.7
            floor = -HALL[1] + max(0.0, out - (HALL[0] - HALL[2]))  # the hall's lower corners slant: an outer leg is shorter
            foot = berth(k, RUN_M[k] + share * half_l, sx * (half_w - 1.8), 0.5 * (DECK_Y - 1.5 + floor))
            heap.block(foot, axes, (0.7, 0.7, 0.5 * (DECK_Y - 1.5 - floor) + 0.1), "bay_metal", bottom=False)
    line = berth(k, RUN_M[k], 0.0, DECK_Y + 0.08)  # the middle line a pilot lands along
    heap.flat([line + axes[0] * dx + axes[1] * dz for dx, dz in ((-0.25, -half_l + 1.0), (0.25, -half_l + 1.0), (0.25, half_l - 1.0), (-0.25, half_l - 1.0))], "hazard", (0.0, 1.0, 0.0))
    # The loading arm: a tunnel from the back wall, its mouth a little short of the craft's stern.
    stern = berth(k, RUN_M[k] + 0.5 * long + 0.8, 0.0, -1.0)
    root = berth(k, HALL_Z[1] - DOOR_Z + 0.3, 0.0, -1.0)
    square = lambda p, r: np.array([p + axes[0] * x * r + axes[2] * y * r for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))])  # noqa: E731
    if float((root - stern) @ axes[1]) > 1.0:
        heap.body([square(root, 2.4), square(stern + axes[1] * 1.2, 2.1), square(stern, 1.7)], "bay_metal", None, "machine")
        heap.body([square(stern + axes[1] * 1.7, 2.6), square(stern + axes[1] * 0.9, 2.6)], "hazard")
        heap.solid(np.concatenate([square(root, 2.4), square(stern, 2.1)]))


def _solids(heap: Heap) -> None:
    """The hall's walls and floors for shots and craft: the room between them stays open."""
    x_, y_, _ = np.eye(3)
    z0, z1 = HALL_Z
    mid, half = 0.5 * (z0 + z1), 0.5 * (z1 - z0)
    for a, b in zip(ROOM, np.roll(ROOM, -1, axis=0), strict=True):
        way = b - a
        out = np.array([way[1], -way[0]]) / math.sqrt(float(way @ way))
        heap.solid(np.array([(*p, z) for p in (a, b, a + 1.2 * out, b + 1.2 * out) for z in (z0, z1)]))
    heap.solid_box((0.0, 0.0, z1 + 0.6), np.array([x_, y_, AXIS]), (HALL[0], HALL[1], 0.6))
    for k in range(2):
        wide, _tall, long = CRAFT_M[k]
        heap.solid_box(berth(k, RUN_M[k], 0.0, DECK_Y - 0.8), BERTH_AXES, (0.5 * wide - 1.2, 0.5 * long - 2.6, 0.8))
    heap.solid_box((0.0, DECK_Y - 0.7, 31.0), np.array([x_, AXIS, y_]), (3.9, 13.9, 0.7))
    heap.solid_box((0.0, DECK_Y + 0.9, 25.7), np.array([x_, AXIS, y_]), (3.5, 6.3, 0.9))  # the crates on the quay
    for sx in (-1.0, 1.0):  # the stacks of crates
        heap.solid_box((sx * 17.75, -HALL[1] + 2.9, -5.3), np.array([x_, AXIS, y_]), (4.0, 5.0, 2.9))
    heap.solid_box((0.0, HALL[1] - 3.4, 15.0), np.array([x_, AXIS, y_]), (17.0, 1.4, 1.5))  # the crane
    heap.solid_box((0.0, 13.0, z1 - 1.6), np.array([x_, y_, AXIS]), (13.0, 2.9, 1.7))


def bay_params() -> dict:
    """What docking reads of the bay (``BayBerths`` in the game)."""
    outline = [[round(float(x), 3) + 0.0, round(float(y) - DECK_Y, 3) + 0.0] for x, y in OPEN]
    return {"exit": (0.0, DECK_Y * 2.0 / 6.0, DOOR_Z), "mouth_m": [round(2.0 * ARM_X, 3), round(-2.0 * DECK_Y, 3)], "depth_m": round(HALL_Z[1] - DOOR_Z, 3), "craft": CRAFT[0], "capacity": len(CRAFT),
            "berths": len(CRAFT), "berth_use": ["own"] * len(CRAFT), "berth_craft": list(CRAFT), "berth_across_m": list(ACROSS_M), "berth_run_m": list(RUN_M),
            "berth_height_m": [round(DECK_Y + 0.5 * tall, 3) for _wide, tall, _long in CRAFT_M],
            "aperture_m": [2.0 * OPENING[0], 2.0 * OPENING[1]], "aperture_outline": outline, "visitors": True, "visitors_only": True}  # fmt: skip


def _points(heap: Heap) -> None:
    """The bay with its berths, its red light, and the warm lamps over the berths, lit with the door shut too."""
    ahead, up = (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)
    heap.points.append(cp.Hardpoint(NAME, cp.BAY, (0.0, DECK_Y / 3.0, 0.5 * (DOOR_Z + HALL_Z[1])), ahead, up, bay_params()))
    lamp = lambda name, at, color, energy, reach, fall, **more: cp.Hardpoint(name, cp.LIGHT, at, ahead, up, {  # noqa: E731
        "role": "bay", "colour": list(color), "range_m": reach, "energy": energy, "attenuation": fall, "specular": 0.0, **more})
    heap.points.append(lamp(f"{NAME}_light", (0.0, 2.0, -33.0), RED, 9.0, 44.0, 0.9, steady=True))
    for k, word in enumerate(("starboard", "port")):
        at = berth(k, RUN_M[k] - 6.0, 0.0, 14.0)
        heap.points.append(lamp(f"{NAME}_berth_{word}", tuple(float(v) for v in at), WARM, 7.0, 46.0, 0.9, bay=NAME))


def modules(style: Style) -> list[cp.Module]:
    """The tube, the lock and the hall, all in the damage section ``bay``."""
    return [tube().module("tube", "bay", style), lock().module("lock", "bay", style, cp.SKIN_FITTING), way_in().module("way_in", "bay", style, cp.SKIN_FITTING),
            hall().module("hall", "bay", style, cp.SKIN_FITTING)]  # fmt: skip


__all__ = ["ACROSS_M", "ARM_X", "BERTH_AXES", "CARRY_M", "CRAFT", "CRAFT_M", "DECK_Y", "DOOR_Z", "HALL", "HALL_Z", "HOUSING", "INSIDE", "LOCK_Z", "MOUTH_Z", "NAME", "OPEN", "OPENING", "ROOM", "RUN_M", "bay_params", "berth", "indoors",
           "modules"]  # fmt: skip
