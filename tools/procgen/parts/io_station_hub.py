"""The still middle of the transfer station at Io, but for its docking bay (``io_station_bay.py``) and its back (``io_station_back.py``): two pairs of
hoops round the axis, dark red with pale lips, a dark wall with ribs between them, and three houses on the outer hoops.

The hoops and the houses are measured from the source model; the show's middle is a tenth smaller, and that is followed (:data:`SHARE`). The turning
collar with its spokes runs between the front half and the rear half, so nothing here may stand near the ring's plane outside the drum
(:data:`GAP_M`, ``io_station_ring.swept``).
"""

from __future__ import annotations

import numpy as np

from ..styles import Style
from . import capital as cp
from . import capital_fittings as fittings
from .io_station_ring import COLLAR, MODEL, WORK_LIGHT, chance
from .io_station_solids import AXIS, Heap, frame, on, outline_of

SHARE = 70.2 / MODEL["hoops"][-1][1]  # the show's middle against the model's: still 01, from its fitted camera
SIDES = 72
OUTER = (62.5, 70.2)  # the outer hoops: their inner and outer radius
OUTER_Z = 22.0  # how far they reach along the axis from the ring's plane
INNER = (44.6, 49.8)  # the inner hoops, which the collar runs between
INNER_Z = 18.6
GAP_M = 5.4  # half the slot the spokes turn in
WALL_Z = 12.0  # the ribbed wall between the hoops
DRUM_R = 39.4  # the drum that joins the two halves inside the collar
LIP = 0.7
HOUSES_DEG = (0.0, 90.0, 180.0)  # at both ends of the mouth's long side, and on top
RIBS = 16


def cross() -> np.ndarray:
    """The tube's outline (x, y), pale lip and ribs apart: a wide cross with a tall middle, its arms thinner to their ends."""
    (mx, my), (_, ay), (bx, _), (tx, ty) = MODEL["tube"]["outline"]
    wide, high = 33.8 / tx, 21.6 / my  # as the show's mouth, still 01
    return outline_of([(tx * wide, ty * high), (bx * wide, ay * high), (mx * wide, ay * high), (mx * wide, my * high - 1.6), (mx * wide - 1.6, my * high)])


def inset(outline: np.ndarray, by: float) -> np.ndarray:
    """An outline with its sides moved in (or out, below 0)."""
    way = np.roll(outline, -1, axis=0) - outline
    n = np.stack([way[:, 1], -way[:, 0]], axis=1)
    n /= np.sqrt((n * n).sum(axis=1, keepdims=True))
    before = np.roll(n, 1, axis=0)
    turn = 1.0 + (before * n).sum(axis=1, keepdims=True)
    return outline - by * (before + n) / turn


def circle(radius: float, sides: int = SIDES) -> np.ndarray:
    return on(radius, 360.0 * np.arange(sides) / sides, 0.0)[:, :2]


def _hoop(heap: Heap, radii: tuple[float, float], z0: float, z1: float, angles: np.ndarray, bands: tuple[float, ...] = ()) -> None:
    """A hoop in red with a pale lip along both its edges and round at ``bands``, its section walked with the outside on the left; ``z0`` is its front."""
    a, b = radii
    wide = 1.5
    points: list[tuple[float, float]] = []
    roles: list[str] = []

    def to(r: float, z: float, role: str) -> None:
        points.append((r, z))
        roles.append(role)

    # Down the outside from the back to the front, across the front, up the inside.
    to(b + LIP, z1, "hoop")
    to(b + LIP, z1 - wide, "hoop")
    to(b, z1 - wide, "red")
    for band in sorted(bands, reverse=True):
        to(b, band + 0.6, "hoop")
        to(b + 0.6 * LIP, band + 0.6, "hoop")
        to(b + 0.6 * LIP, band - 0.6, "hoop")
        to(b, band - 0.6, "red")
    to(b, z0 + wide, "hoop")
    to(b + LIP, z0 + wide, "hoop")
    to(b + LIP, z0, "hoop")
    to(b - 1.2, z0, "hoop")
    to(b - 1.2, z0 + 0.6, "red")
    to(a + 1.2, z0 + 0.6, "hoop")
    to(a + 1.2, z0, "hoop")
    to(a - LIP, z0, "hoop")
    to(a - LIP, z0 + wide, "hoop")
    to(a, z0 + wide, "red")
    to(a, z1 - wide, "hoop")
    to(a - LIP, z1 - wide, "hoop")
    to(a - LIP, z1, "hoop")
    to(a + 1.2, z1, "hoop")
    to(a + 1.2, z1 - 0.6, "red")
    to(b - 1.2, z1 - 0.6, "hoop")
    to(b - 1.2, z1, "hoop")
    points.append(points[0])
    heap.turned(points, roles, angles)


def half(side: float) -> Heap:
    """The hoops and the wall of the front half (``side`` -1) or the rear one."""
    heap = Heap()
    angles = np.linspace(0.0, 360.0, SIDES + 1)
    lo, hi = (-OUTER_Z, -GAP_M) if side < 0.0 else (GAP_M, OUTER_Z)
    _hoop(heap, OUTER, lo, hi, angles, (0.5 * (lo + hi),))
    lo, hi = (-INNER_Z, -GAP_M) if side < 0.0 else (GAP_M, INNER_Z)
    _hoop(heap, INNER, lo, hi, angles)
    # The wall between them: dark, its outer face ribbed, its inner one smooth beside the turning spokes.
    outward, slot = side * WALL_Z, side * (GAP_M + 1.4)
    for (r0, r1), z, aft, role in (((INNER[1] - 0.5, OUTER[0] + 0.5), outward, side > 0.0, "red_dark"), ((INNER[1] - 0.5, OUTER[0] + 0.5), slot, side < 0.0, "machine"),
                                   ((DRUM_R - 0.6, INNER[0] + 0.5), slot, side < 0.0, "machine")):  # fmt: skip
        heap.between(circle(r0), circle(r1), z, role, aft)
    if side < 0.0:
        heap.between(cross_wall(), circle(INNER[0] + 0.5), outward, "red_dark", False)
    for k in range(RIBS):
        a = 360.0 * (k + 0.5) / RIBS
        axes = frame(a)
        up = np.array([axes[1], axes[0], side * AXIS])
        wide = 1.5 if k % 2 else 0.8
        heap.block(on(0.5 * (INNER[1] + OUTER[0]), a, outward + side * 1.6), up, (wide, 0.5 * (OUTER[0] - INNER[1]) + 0.4, 2.0), "red" if k % 2 else "machine", 0.4, bottom=False)
        if k % 2 == 0:  # boxes of machinery between the ribs
            for j in range(2):
                b = a + 360.0 / RIBS * (0.33 + 0.34 * j)
                turn = frame(b)
                r = 53.5 + 5.0 * chance(k * 4 + j, 51)
                size = (1.6 + 1.4 * chance(k * 4 + j, 53), 1.4 + 1.8 * chance(k * 4 + j, 57), 1.0 + 1.4 * chance(k * 4 + j, 59))
                heap.block(on(r, b, outward + side * (size[2] - 0.4)), np.array([turn[1], turn[0], side * AXIS]), size, "machine" if j else "steel", 0.3, bottom=False)
    # Four broad struts from the drum's side to the inner hoop, as the model's rods, and eight onward to the outer hoop.
    for k in range(8):
        a = 22.5 + 45.0 * k
        heap.bar(on(INNER[1] - 0.6, a, outward + side * 4.4), on(OUTER[0] + 0.6, a, outward + side * 7.6), 0.95, "hoop", 8)
    lo, hi = sorted((side * GAP_M, side * OUTER_Z))
    heap.solid_sectors([(OUTER[0], lo), (OUTER[1], lo), (OUTER[1], hi), (OUTER[0], hi)], 0.0, 360.0, 14)
    lo, hi = sorted((side * GAP_M, side * (WALL_Z + 2.4)))
    heap.solid_sectors([(INNER[0], lo), (OUTER[0], lo), (OUTER[0], hi), (INNER[0], hi)], 0.0, 360.0, 10)
    lo, hi = sorted((side * GAP_M, side * INNER_Z))
    heap.solid_sectors([(INNER[0] - 1.0, lo), (INNER[1], lo), (INNER[1], hi), (INNER[0] - 1.0, hi)], 0.0, 360.0, 10)
    if side < 0.0:  # the wall round the tube, which stays open
        ring = cross_wall()
        rim = ring * (INNER[0] / np.sqrt((ring * ring).sum(axis=1, keepdims=True)))
        for k in range(len(ring)):
            j = (k + 1) % len(ring)
            heap.solid(np.array([(*p, z) for p in (ring[k], ring[j], rim[j], rim[k]) for z in (-WALL_Z, -GAP_M)]))
    return heap


def cross_wall() -> np.ndarray:
    """The tube's outline a little within its skin, where the front wall ends in it."""
    return inset(cross(), 0.5)


def drum() -> Heap:
    """The drum in the collar's bearing."""
    heap = Heap()
    end = GAP_M + 1.8
    heap.turned([(DRUM_R, end), (DRUM_R, COLLAR[2] + 0.5), (DRUM_R + 0.5, COLLAR[2] + 0.5), (DRUM_R + 0.5, -COLLAR[2] - 0.5), (DRUM_R, -COLLAR[2] - 0.5), (DRUM_R, -end)],
                ["machine", "steel", "steel", "steel", "machine"], np.linspace(0.0, 360.0, 49))  # fmt: skip
    heap.solid_sectors([(DRUM_R - 4.2, -end), (DRUM_R, -end), (DRUM_R, end), (DRUM_R - 4.2, end)], 0.0, 360.0, 8)
    return heap


def house(index: int, side: float) -> Heap:
    """The front or the rear half of a house on the outer hoops: a broad gabled block with a taller middle, lit windows, and masts on the top one."""
    heap = Heap()
    a = HOUSES_DEG[index]
    top = index == 1
    axes = frame(a)
    r0 = OUTER[1] - 1.2
    z0, z1 = side * (GAP_M + 0.2), side * (OUTER_Z + (3.0 if side < 0.0 else 1.0))
    ring = lambda w0, w1, low, high, z: np.array([axes[1] * x + axes[0] * r + AXIS * z for x, r in ((-w0, low), (w0, low), (w0, 0.5 * (low + high) - 0.5), (w1, high), (-w1, high), (-w0, 0.5 * (low + high) - 0.5))])  # noqa: E731, E501
    # The hoop falls away to both sides under the house: its walls reach down to meet it.
    heap.body([ring(17.4, 11.6, r0 - 3.2, r0 + 5.4, z0), ring(17.4, 11.6, r0 - 3.2, r0 + 5.4, z1 - side * 3.0), ring(15.0, 9.0, r0 - 2.0, r0 + 4.2, z1)], "house")
    heap.body([ring(8.6, 6.4, r0 + 3.0, r0 + 9.0, z0 + side * 1.6), ring(8.6, 6.4, r0 + 3.0, r0 + 9.0, z1 - side * 5.4), ring(7.6, 5.4, r0 + 3.0, r0 + 7.8, z1 - side * 3.6)], "house")
    for x in (-13.6, 13.6):  # side pods
        heap.block(axes[1] * x + axes[0] * (r0 + 3.4) + AXIS * (z0 + side * 7.0), np.array([axes[1], side * AXIS, axes[0]]), (2.0, 4.6, 1.8), "steel", 0.5)
    # Windows: a wide front window under the gable of the control room, rows along the others.
    end = z1 - side * 3.6
    face_r, wide = r0 + 6.2, 5.8 if top else 5.0
    count = 6
    for k in range(count):
        x = (k - 0.5 * (count - 1)) * 2.0 * wide / count
        w = wide / count - 0.2
        c = [axes[1] * (x + dx) + axes[0] * (face_r + dr) + AXIS * (end + side * 0.12) for dx, dr in ((-w, -0.75), (w, -0.75), (w, 0.75), (-w, 0.75))]
        heap.flat(c, "window_front" if top and side < 0.0 else "window" if chance(index * 64 + k + (32 if side > 0.0 else 0), 61) < 0.7 else "window_dark", side * AXIS)
    for x in (-1.0, 1.0):  # rows in the long side walls
        for k in range(5):
            z = z0 + side * (2.6 + 2.3 * k)
            if chance(index * 128 + k + (16 if x > 0.0 else 0) + (64 if side > 0.0 else 0), 67) < 0.7:
                c = [axes[1] * x * 17.52 + axes[0] * (r0 - 0.2 + dr) + AXIS * (z + dz) for dz, dr in ((-0.8, -0.45), (0.8, -0.45), (0.8, 0.45), (-0.8, 0.45))]
                heap.flat(c, "window", x * axes[1])
    if side < 0.0:
        tall = 12.0 if top else 7.0
        for x, share in ((-4.6, 0.7), (4.6, 1.0)):
            foot = axes[1] * x + axes[0] * (r0 + 8.6) + AXIS * (z0 - 6.0)
            heap.bar(foot, foot + axes[0] * tall * share, 0.32, "spoke", 6, 0.16)
        if top:
            heap.points.append(fittings.tip_light("mast_light", foot + axes[0] * tall, axes[0], (1.0, 0.09, 0.05), 3.0, 1.0, blink=True))
        heap.block(axes[0] * (r0 + 9.6) + AXIS * (z0 - 7.0), np.array([axes[1], side * AXIS, axes[0]]), (3.4, 2.2, 1.0), "steel", 0.4)
        heap.points.append(fittings.tip_light(f"house_{index + 1}_light", axes[0] * (r0 + 5.0) + axes[1] * 12.0 + AXIS * (z1 + 1.6), -AXIS, WORK_LIGHT, 2.6, 0.8))
    heap.solid(np.concatenate([ring(17.4, 11.6, r0 - 3.2, r0 + 5.4, z0), ring(16.4, 10.4, r0 - 2.6, r0 + 5.0, z1)]))
    heap.solid(np.concatenate([ring(8.6, 6.4, r0 + 3.0, r0 + 9.0, z0 + side * 1.6), ring(8.6, 6.4, r0 + 3.0, r0 + 9.0, z1 - side * 4.4)]))
    return heap


def modules(style: Style) -> list[cp.Module]:
    """The middle's front half (``hub_fore``), its rear half (``hub_aft``), and the control room on top of the front one (``control``)."""
    out = [half(-1.0).module("hoops_fore", "hub_fore", style), half(1.0).module("hoops_aft", "hub_aft", style), drum().module("drum", "bay", style, cp.SKIN_FITTING)]
    for k in range(len(HOUSES_DEG)):
        out.append(house(k, -1.0).module(f"house_{k + 1}_fore", "control" if k == 1 else "hub_fore", style, cp.SKIN_FITTING))
        out.append(house(k, 1.0).module(f"house_{k + 1}_aft", "hub_aft", style, cp.SKIN_FITTING))
    return out


__all__ = ["DRUM_R", "GAP_M", "HOUSES_DEG", "INNER", "INNER_Z", "OUTER", "OUTER_Z", "SHARE", "SIDES", "WALL_Z", "circle", "cross", "cross_wall", "drum", "half", "house", "inset", "modules"]
