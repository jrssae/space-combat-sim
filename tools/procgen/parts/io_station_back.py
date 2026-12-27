"""The back of the transfer station at Io, which no picture shows and the source model leaves open: the middle closes in a dome with the same pale
hoops as its front, and wears the station's machinery in the open: tanks, pipes, rails, and frames, and on the axis the reactor on its truss,
styled after Babylon 5's reactor and spine and the survey shuttle's underside.
"""

from __future__ import annotations

import numpy as np

from ..styles import Style
from . import capital as cp
from . import capital_fittings as fittings
from .io_station_hub import INNER_Z, SIDES, WALL_Z
from .io_station_ring import chance
from .io_station_solids import AXIS, Heap, frame, on, unit

# The dome's section (radius, z), from inside the rear inner hoop to the axis; it clears the hall's corners all the way.
DOME = ((47.2, INNER_Z - 1.0), (47.0, 25.0), (45.4, 33.0), (42.2, 41.0), (37.0, 48.5), (29.8, 54.5), (21.0, 59.0), (11.0, 61.6), (0.0, 62.4))
HOOPS = (0.16, 0.36, 0.56, 0.76)  # where the pale hoops lie, as shares of the way over the dome
HOOP_M, HOOP_HIGH_M = 2.6, 1.3
SOLID_OVER_M = 1.4  # its collision stands this far over it, half as high as the rails and pipes
RAILS = 6  # frames that run over the dome from the hoop to the reactor
REACTOR_Z = (60.0, 88.0)
REACTOR_R = 8.6
END_Z = 104.0  # the tip of the aft mast


def _over() -> tuple[np.ndarray, np.ndarray]:
    p = np.array(DOME)
    step = np.sqrt((np.diff(p, axis=0) ** 2).sum(axis=1))
    along = np.concatenate([[0.0], np.cumsum(step)])
    return along / along[-1], p


def dome(share: np.ndarray | float, degrees: np.ndarray | float, over_m: float = 0.0) -> tuple[np.ndarray, np.ndarray]:
    """A place over the dome, a share of the way from its foot to the axis, and the way out of it there."""
    along, p = _over()
    share, degrees = np.broadcast_arrays(np.asarray(share, dtype=float), np.asarray(degrees, dtype=float))
    r, z = np.interp(share, along, p[:, 0]), np.interp(share, along, p[:, 1])
    lo, hi = np.clip(share - 0.04, 0.0, 1.0), np.clip(share + 0.04, 0.0, 1.0)
    dr, dz = np.interp(hi, along, p[:, 0]) - np.interp(lo, along, p[:, 0]), np.interp(hi, along, p[:, 1]) - np.interp(lo, along, p[:, 1])
    n = unit(np.stack([dz, -dr], axis=-1))
    a = np.radians(degrees)
    out = np.stack([np.cos(a), np.sin(a), np.zeros_like(a)], axis=-1)
    way = out * n[..., :1] + AXIS * n[..., 1:]
    return out * r[..., None] + AXIS * z[..., None] + over_m * way, way


def _shell(heap: Heap) -> None:
    angles = np.linspace(0.0, 360.0, SIDES + 1)
    path = list(DOME)[::-1]  # from the axis outward: the outside lies on the left hand
    heap.turned(path, ["red", "red", "red_dark", "red", "red_dark", "red", "red_dark", "red"], angles, smooth=True)
    for share in HOOPS:
        half = 0.5 * HOOP_M / 84.0
        (p0, n0), (p1, n1) = dome(share - half, 0.0), dome(share + half, 0.0)
        flat = lambda v: np.array([v[0], v[2]])  # noqa: E731
        a, b, na, nb = flat(p0), flat(p1), flat(n0), flat(n1)
        ring = [tuple(q) for q in (b - 0.6 * nb, b + HOOP_HIGH_M * nb, a + HOOP_HIGH_M * na, a - 0.6 * na)]
        heap.turned(ring, ["hoop"] * 3, angles)
    # Windows between the first two hoops: the crew's quarters behind the hall.
    for k in range(48):
        if chance(k // 4, 111) < 0.55 and chance(k, 113) < 0.8:
            a = 7.5 * k + 3.75
            for share in (0.24, 0.275):
                c = np.array([dome(share + ds, a + da, 0.13)[0] for ds, da in ((-0.008, -1.3), (-0.008, 1.3), (0.008, 1.3), (0.008, -1.3))])
                heap.flat(c, "window", dome(share, a)[1])
    # What stops shots and craft: a band round the hall's end, whose room stays open, and the cap behind the hall's back wall.
    over = [(r + SOLID_OVER_M * n[0], z + SOLID_OVER_M * n[1]) for (r, z), n in zip(DOME, (unit(np.array(v)) for v in ((1.0, 0.0), (1.0, 0.1), (1.0, 0.3), (1.0, 0.5), (0.8, 0.8), (0.5, 1.0), (0.3, 1.0), (0.1, 1.0))), strict=False)]
    heap.solid_sectors([(35.5, over[0][1]), over[0], over[2], (35.5, over[2][1])], 0.0, 360.0, 10)
    heap.solid_sectors([(35.5, over[2][1]), over[2], over[4], (35.5, over[4][1])], 0.0, 360.0, 10)
    ring = 360.0 * np.arange(8) / 8.0
    for (r0, z0), (r1, z1) in ((over[4], over[6]), (over[6], over[7])):
        heap.solid(np.concatenate([on(r0 / np.cos(np.pi / 8), ring, z0), on(r1 / np.cos(np.pi / 8), ring, z1)]))


def _tank(heap: Heap, a: np.ndarray, b: np.ndarray, radius: float, role: str) -> None:
    """A pressure tank with round ends, two bands round it, and its collision."""
    long = float(np.sqrt(((b - a) ** 2).sum()))
    ends = 0.55 * radius
    heap.lathe(a, b - a, [(0.0, 0.0, role), (0.18 * radius, 0.55 * radius, role), (ends, 0.9 * radius, role), (radius, radius, role), (long - radius, radius, role),
                          (long - ends, 0.9 * radius, role), (long - 0.18 * radius, 0.55 * radius, role), (long, 0.0, role)], 12, smooth=True)  # fmt: skip
    way = unit(b - a)
    for share in (0.32, 0.62):
        heap.lathe(a + way * (share * long), way, [(0.0, radius, "machine"), (0.0, radius + 0.25, "machine"), (0.9, radius + 0.25, "machine"), (0.9, radius, "machine")], 12)
    heap.solid_bar(a + 0.5 * radius * way, b - 0.5 * radius * way, radius)


def _machinery(heap: Heap) -> None:
    """What stands on the dome and in the trough round it."""
    for k in range(RAILS):  # a pair of rails with rungs over the dome, held off it by posts
        a = 60.0 * k + 30.0
        path = np.linspace(0.02, 0.86, 9)
        for x in (-1.7, 1.7):
            places = [dome(s, a, 3.0)[0] + frame(a)[1] * x for s in path]
            for p, q in zip(places, places[1:], strict=False):
                heap.bar(p, q, 0.34, "steel", 5, caps=False)
            for s in path[::2]:
                heap.bar(dome(s, a, -0.3)[0] + frame(a)[1] * x, dome(s, a, 3.0)[0] + frame(a)[1] * x, 0.28, "steel", 4, caps=False)
        for s in np.linspace(0.05, 0.83, 14):
            p = dome(s, a, 3.0)[0]
            heap.bar(p - frame(a)[1] * 1.7, p + frame(a)[1] * 1.7, 0.2, "steel", 4, caps=False)
    for k in range(RAILS):  # tanks lie between the rails, a pair in every other gap, boxes and pipes in the rest
        a = 60.0 * k
        if k % 2 == 0:
            for d in (-9.0, 9.0):
                _tank(heap, dome(0.40, a + d, 3.2)[0], dome(0.66, a + d * 1.25, 3.2)[0], 3.3, "tank" if d < 0.0 else "tank_red")
            heap.pipe([dome(s, a, o)[0] for s, o in ((0.30, -0.5), (0.31, 2.0), (0.52, 2.4), (0.72, 2.0), (0.80, 0.0))], 0.7, "hoop", 6)
        else:
            for j, (s, d) in enumerate(((0.44, -8.0), (0.48, 7.0), (0.67, 0.0))):
                p, n = dome(s, a + d)
                side = unit(np.cross(AXIS, n))
                size = (3.4 + 1.6 * chance(k * 8 + j, 121), 2.4 + 1.4 * chance(k * 8 + j, 123), 1.4 + 1.0 * chance(k * 8 + j, 127))
                heap.block(p + n * (size[2] - 0.5), np.array([side, np.cross(n, side), n]), size, ("machine", "steel", "machine")[j], 0.5, bottom=False)
            for d in (-3.2, -1.4, 1.4, 3.2):
                heap.pipe([dome(s, a + d, o)[0] for s, o in ((0.22, -0.4), (0.24, 1.2), (0.45, 1.3), (0.62, 1.2), (0.74 + 0.012 * abs(d), 1.2), (0.80 + 0.012 * abs(d), 0.0))], 0.42, "hoop" if abs(d) > 2.0 else "spoke", 5)
    for share, off, radius in ((0.30, 1.9, 0.55), (0.70, 1.9, 0.5)):  # mains round the dome
        ring = [dome(share, 7.5 * k, off)[0] for k in range(49)]
        for p, q in zip(ring, ring[1:], strict=False):
            heap.bar(p, q, radius, "spoke", 6, caps=False)
    for k in range(12):  # small tanks in the trough between the hoops
        a = 30.0 * k + 15.0
        turn = frame(a)
        if k % 3:
            c = on(56.2, a, WALL_Z + 2.9)
            _tank(heap, c - turn[1] * 7.0, c + turn[1] * 7.0, 3.0, "tank" if k % 2 else "steel")
        else:
            heap.block(on(56.2, a, WALL_Z + 2.4), np.array([turn[1], turn[0], AXIS]), (5.4, 3.6, 3.0), "machine", 0.8, bottom=False)


def _reactor(heap: Heap) -> None:
    """The reactor on the axis: a dark drum with pale rings and vanes, held by a truss, and a mast with a beacon behind it."""
    z0, z1 = REACTOR_Z
    r = REACTOR_R
    heap.lathe((0.0, 0.0, z0 - 1.0), AXIS, [(0.0, 13.0, "machine"), (3.4, 13.0, "machine"), (5.0, r + 1.0, "steel"), (6.4, r, "machine"), (z1 - z0 - 5.0, r, "machine"), (z1 - z0 - 2.0, r - 2.4, "steel"),
                                               (z1 - z0 + 1.0, r - 2.4, "steel"), (z1 - z0 + 1.0, 0.0, "machine")], 24)  # fmt: skip
    for z in (z0 + 5.4, z0 + 11.2, z0 + 17.0):
        heap.lathe((0.0, 0.0, z), AXIS, [(0.0, r - 0.2, "hoop"), (0.0, r + 1.2, "hoop"), (2.0, r + 1.2, "hoop"), (2.0, r - 0.2, "hoop")], 24)
        heap.lathe((0.0, 0.0, z + 3.4), AXIS, [(0.0, r + 0.08, "reactor_glow"), (1.0, r + 0.08, "reactor_glow")], 24)
    for k in range(4):  # four vanes that shed its heat
        axes = frame(45.0 + 90.0 * k)
        root = [axes[0] * q + AXIS * z for q, z in ((r - 0.5, z0 + 6.0), (r - 0.5, z1 - 6.0))]
        tip = [axes[0] * q + AXIS * z for q, z in ((25.0, z1 - 4.0), (25.0, z0 + 14.0))]
        plate = np.array([*root, *tip])
        heap.body([plate - axes[1] * 0.45, plate + axes[1] * 0.45], "vane")
        heap.bar(tip[0], tip[1], 0.7, "steel", 6)
        heap.solid(np.concatenate([plate - axes[1] * 0.45, plate + axes[1] * 0.45]))
    for k in range(4):  # the truss round it, from the dome to its end
        a = 90.0 * k
        foot, top = dome(0.80, a, -0.4)[0], on(r + 2.6, a, z1 - 1.0)
        heap.bar(foot, top, 0.55, "steel", 6)
        beside = frame(a)[1]
        for z in (z0 + 9.0, z0 + 15.0, z1 - 7.4):
            q = foot + (top - foot) * ((z - foot[2]) / (top[2] - foot[2]))
            heap.bar(q, on(r - 0.6, a, z + 1.0), 0.32, "steel", 5, caps=False)
        for x in (-2.0, 2.0):  # and coolant lines
            heap.bar(on(12.4, a, z0 + 2.0) + beside * x, on(r - 0.9, a, z1 - 6.0) + beside * x, 0.5, "hoop", 6, caps=False)
    heap.bar((0.0, 0.0, z1 - 0.5), (0.0, 0.0, END_Z), 0.7, "steel", 8, 0.35)
    for z, w in ((z1 + 5.0, 4.2), (z1 + 9.0, 2.8)):
        heap.bar((-w, 0.0, z), (w, 0.0, z), 0.28, "steel", 5)
        heap.bar((0.0, -w, z), (0.0, w, z), 0.28, "steel", 5)
    heap.points.append(fittings.tip_light("aft_light", (0.0, 0.0, END_Z), AXIS, (1.0, 0.09, 0.05), 3.4, 1.0, blink=True))
    ring = 360.0 * np.arange(8) / 8.0
    heap.solid(np.concatenate([on(13.6, ring, z0 - 1.0), on(13.6, ring, z0 + 2.6), on(r + 1.6, ring, z0 + 4.4)]))
    heap.solid(np.concatenate([on(r + 1.4, ring, z0 + 4.0), on(r + 1.4, ring, z1)]))
    heap.solid_bar((0.0, 0.0, z1), (0.0, 0.0, END_Z), 0.7)


def modules(style: Style) -> list[cp.Module]:
    """The dome (``hub_aft``) with its machinery, and the ``reactor``."""
    shell, works, core = Heap(), Heap(), Heap()
    _shell(shell)
    _machinery(works)
    _reactor(core)
    return [shell.module("dome", "hub_aft", style), works.module("machinery", "hub_aft", style, cp.SKIN_FITTING), core.module("reactor", "reactor", style, cp.SKIN_FITTING)]


__all__ = ["DOME", "END_Z", "REACTOR_R", "REACTOR_Z", "dome", "modules"]
