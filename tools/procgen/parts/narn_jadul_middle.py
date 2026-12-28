"""The Jadul station's middle: the ribbed dome with its glass, the ring of dark horns round it, the pale collar, the second pale saucer under
that with its lit blocks, the towers that fill the corners between the arms, and the thin rods that hang lowest.

Frame: the upright axis is y, its zero at the decks' lower edge; meters. The arms point ahead and 120 degrees to either side, so the corners
between them look astern and 60 degrees to either side.
"""

from __future__ import annotations

import numpy as np

from ..styles import narn_station as shared
from .narn_jadul_arm import SEED, on_wall
from .narn_station_solids import Heap, between, place

# The dome's outline and the cap on it, the collar's, and the second saucer's: (radius, height).
DOME = ((190.0, 125.0), (187.0, 152.0), (176.0, 177.3), (158.0, 200.6), (135.0, 221.1), (106.0, 237.9), (73.0, 250.3))
CAP = ((79.0, 238.0), (104.0, 242.4), (94.0, 246.5), (82.0, 250.5), (69.0, 254.3), (55.0, 257.7), (38.0, 260.6), (20.0, 262.8), (0.0, 264.3))
COLLAR = ((0.0, -36.0), (318.0, -36.0), (327.0, -28.0), (327.0, -6.0), (315.0, 43.5), (274.0, 124.0), (262.0, 128.0), (186.0, 126.5), (0.0, 126.0))
SAUCER = ((0.0, -168.0), (214.0, -166.0), (276.0, -147.0), (292.0, -133.0), (292.0, -125.0), (270.0, -114.0), (0.0, -108.0))
SIDES, RIBS, HORNS = 96, 12, 15
MASTS = ((-6.0, 0.0, 353.0), (8.0, -3.0, 334.0), (-1.0, 9.0, 314.0))  # the thin masts on the crown: x, z, and how high they reach
TOP_M = 353.0
CORNERS = (60.0, 180.0, 300.0)  # where the corners between the arms look
RODS = ((-54.0, -13.0, 1390.0, 5.0), (-51.0, -42.0, 1295.0, 4.0), (-26.0, 19.0, 1362.0, 4.0), (-24.0, 47.0, 1278.0, 5.0), (-15.0, -58.0, 1420.0, 4.0), (-6.0, -35.0, 1505.0, 5.0), (17.0, -50.0, 1278.0, 4.0),
        (15.0, 58.0, 1440.0, 5.0), (22.0, 2.0, 1490.0, 4.0), (46.0, -4.0, 1300.0, 5.0), (47.0, -76.0, 1405.0, 4.0), (52.0, 24.0, 1215.0, 4.0))  # each rod's x and z, its lower end's depth and its radius
RODS_TOP = -900.0


def _round(angle: float, r: float, y: float) -> np.ndarray:
    a = np.radians(angle)
    return np.array([r * np.sin(a), y, -r * np.cos(a)])


def _frame(angle: float) -> tuple[np.ndarray, np.ndarray]:
    """The ways out and to the right at a bearing."""
    a = np.radians(angle)
    return np.array([np.sin(a), 0.0, -np.cos(a)]), np.array([np.cos(a), 0.0, np.sin(a)])


def dome(heap: Heap) -> None:
    """The dome: a steel shell with dark glass between broad ribs, and the shallow cap on its crown."""
    heap.turned_body([*((r, y, "dome") for r, y in DOME), (0.0, 251.0, "dome")], SIDES)
    heap.turned_body([(0.0, 237.0, "steel"), *((r, y, "steel" if k < 2 else "dome") for k, (r, y) in enumerate(CAP))], 48)
    heap.hulls.append(np.array([_round(a, r, y) for a in np.arange(12) * 30.0 for r, y in ((190.0, 125.0), (178.0, 177.0), (135.0, 221.0), (106.0, 243.0), (55.0, 258.0))][:60]))
    for k in range(RIBS):
        middle = 360.0 * k / RIBS
        out, right = _frame(middle)
        # A broad rib from the collar to the cap, its foot spread, and between it and the next one the glass.
        line = [(191.0, 127.0, 15.0), (188.0, 152.0, 9.0), (177.0, 177.3, 7.5), (159.0, 200.6, 7.0), (136.0, 221.1, 6.5), (107.0, 239.0, 6.0)]
        loops = []
        for r, y, half in line:
            slope = np.array([0.86, 0.5]) if r > 170.0 else np.array([0.55, 0.84])
            foot, top = out * (r - 6.0 * slope[0]) + (0.0, y - 6.0 * slope[1], 0.0), out * (r + 6.5 * slope[0]) + (0.0, y + 6.5 * slope[1], 0.0)
            loops.append(np.array([foot - half * right, foot + half * right, top + 0.6 * half * right, top - 0.6 * half * right]))
        heap.body(loops, "pale" if k % 2 == 0 else "steel")
        for (r0, y0), (r1, y1), part in zip(DOME[:-2], DOME[1:-1], (0.80, 0.80, 0.80, 0.78, 0.74), strict=True):
            half = part * 180.0 / RIBS
            for left, right_ in ((-half, -0.4), (0.4, half)):  # two panes side by side: one would be too flat to clear the round shell
                q = np.array([_round(middle + 180.0 / RIBS + turn, r, y) for turn, r, y in ((left, r0, y0), (right_, r0, y0), (right_, r1, y1), (left, r1, y1))])
                q = q[::-1] if np.cross(q[1] - q[0], q[2] - q[0]) @ (q.mean(axis=0) - (0.0, 100.0, 0.0)) < 0.0 else q
                heap.plate(between(q, (0.02, 0.98), (0.07, 0.93)), 2.6, 0.8, "glass", sunk=6.0)
    for k in range(5):  # the cap's fittings
        out, _ = _frame(72.0 * k + 20.0)
        heap.bar(out * 52.0 + (0.0, 255.0, 0.0), out * 50.0 + (0.0, 268.0, 0.0), 3.2, "hull_dark", 6, 2.4)
    heap.bar((0.0, 260.0, 0.0), (0.0, 269.0, 0.0), 17.0, "hull_dark", 10, 13.0)
    for x, z, top in MASTS:
        heap.bar((x, 262.0, z), (x, top, z), 2.6, "steel", 6, 1.5)
    heap.hulls.append(np.array([(x + dx, y, z + dz) for x, z, top in MASTS for y in (258.0, top) for dx, dz in ((-2.6, 0.0), (2.6, 0.0), (0.0, 2.6), (0.0, -2.6))]))


def horns(heap: Heap) -> None:
    """The dark horns round the dome: a thick foot on the collar and a point bent up and in."""
    outline_ = [(262.0, 121.0), (269.0, 158.0), (236.0, 163.0), (223.0, 222.0), (218.0, 217.0), (211.0, 137.0), (217.0, 121.0)]
    for k in range(HORNS):
        out, right = _frame(360.0 * k / HORNS)
        half = {0: 13.0, 1: 12.0, 2: 12.0, 3: 4.0, 4: 4.0, 5: 14.0, 6: 14.0}
        a = np.array([out * r + (0.0, y, 0.0) - half[i] * right for i, (r, y) in enumerate(outline_)])
        b = np.array([out * r + (0.0, y, 0.0) + half[i] * right for i, (r, y) in enumerate(outline_)])
        lower, upper = [0, 1, 2, 5, 6], [2, 3, 4, 5]
        for part in (lower, upper):
            heap.body([a[part], b[part]], "horn", solid=True)
        mid = 0.5 * (a + b)
        heap.plate(np.array([a[1], b[1], b[2], a[2]])[::-1] if np.cross(b[1] - a[1], b[2] - a[1])[1] < 0.0 else np.array([a[1], b[1], b[2], a[2]]), 3.0, 3.0, "steel")
        heap.bar(mid[0] + (0.0, 9.0, 0.0), mid[0] + 9.0 * out + (0.0, 9.0, 0.0), 5.0, "machine", 6)


def collar(heap: Heap) -> np.ndarray:
    """The pale collar the arms come out of, with its raised plates and a row of windows in its lower wall; and the machinery between it and the
    dome. Gives the windows."""
    roles = ("trench", "ledge", "collar", "collar", "collar", "steel", "trench", "trench")
    heap.turned_body([(r, y, role) for (r, y), role in zip(COLLAR, (*roles, "trench"), strict=True)], SIDES)
    for sector in range(6):  # its collision: six wedges
        heap.hulls.append(np.array([_round(60.0 * sector + turn, r, y) for turn in (0.0, 15.0, 30.0, 45.0, 60.0) for r, y in ((327.0, -36.0), (327.0, -6.0), (274.0, 126.0))] + [(0.0, -36.0, 0.0), (0.0, 126.0, 0.0)]))
    panes = []
    for corner in CORNERS:  # the arms cover the rest
        for k, turn in enumerate(np.linspace(-27.0, 27.0, 7)):
            half = 3.9
            a = corner + turn
            q = np.array([_round(a - half, 315.6, 41.0), _round(a + half, 315.6, 41.0), _round(a + half, 276.0, 119.0), _round(a - half, 276.0, 119.0)])
            q = q[::-1] if np.cross(q[1] - q[0], q[2] - q[0]) @ (q.mean(axis=0) * (1.0, 0.0, 1.0)) < 0.0 else q
            heap.plate(between(q, (0.0, 1.0), (0.05, 0.95) if k % 2 else (0.35, 0.95)), 2.6 + 0.3 * (k % 3), 1.0, "collar" if k % 3 else "hull_panel", sunk=4.0)
            if k % 2 == 0:
                heap.plate(between(q, (0.2, 0.8), (0.05, 0.28)), 1.6, 0.5, "trench", sunk=4.0)
            out, right = _frame(a)
            wall = out * (327.0 * np.cos(np.radians(half))) - 20.0 * right
            panes.append(shared.window_panes(wall, right, (0.0, 1.0, 0.0), 40.0, 8.0, (4.4, 2.6), (-22.0, -14.0), 1.0, 0.7, SEED + 40 + k + int(corner), off_m=1.1))
    rng = np.random.default_rng(SEED + 5)
    for k in range(48):  # the machinery in the dark ring between dome and collar
        out, right = _frame(7.5 * k + float(rng.uniform(-1.5, 1.5)))
        r, w, d, h = float(rng.uniform(196.0, 206.0)), float(rng.uniform(5.0, 10.0)), float(rng.uniform(4.0, 9.0)), float(rng.uniform(5.0, 17.0))
        foot = np.array([out * (r + a * d) + b * w * right for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
        heap.body([foot + (0.0, 122.0, 0.0), foot + (0.0, 126.0 + h, 0.0)], str(rng.choice(["machine", "hull_dark", "steel"])))
    return _outward(np.concatenate(panes))


def _outward(panes: np.ndarray) -> np.ndarray:
    """Panes that all look away from the axis."""
    at, n = panes[:, 0, :3], panes[:, 0, 3:]
    wrong = (at[:, 0] * n[:, 0] + at[:, 2] * n[:, 2]) < 0.0
    panes[wrong] = panes[wrong][:, ::-1] * np.array([1, 1, 1, -1, -1, -1])
    return panes


def saucer(heap: Heap) -> None:
    """The second pale saucer, seen in the corners between the arms."""
    roles = ("trench", "ledge", "collar", "pale", "collar", "collar", "hull_dark")
    heap.turned_body([(r, y, role) for (r, y), role in zip(SAUCER, roles, strict=True)], SIDES)
    for sector in range(4):
        heap.hulls.append(np.array([_round(90.0 * sector + turn, r, y) for turn in (0.0, 22.5, 45.0, 67.5, 90.0) for r, y in ((292.0, -133.0), (290.0, -122.0), (225.0, -164.0))] + [(0.0, -166.0, 0.0), (0.0, -110.0, 0.0)]))
    for corner in CORNERS:
        for turn in np.linspace(-18.0, 18.0, 5):
            q = np.array([_round(corner + turn - 3.4, 268.0, -114.1), _round(corner + turn + 3.4, 268.0, -114.1), _round(corner + turn + 3.4, 232.0, -113.0), _round(corner + turn - 3.4, 232.0, -113.0)])
            q = q[::-1] if np.cross(q[1] - q[0], q[2] - q[0])[1] < 0.0 else q
            heap.plate(q, 2.8, 1.0, "collar", sunk=4.0)


# The hub's stepped core and the towers in each corner between the arms: (how far out they begin and end, half width, top, underside).
CORE = ((206.0, -30.0, -560.0), (158.0, -550.0, -1010.0), (92.0, -1000.0, -1092.0))
CORNER_TOWERS = ((150.0, 262.0, 44.0, -29.2, -118.0), (150.0, 236.0, 66.0, -150.0, -330.0), (150.0, 226.0, 30.0, -320.0, -690.0), (140.0, 209.0, 62.0, -322.0, -543.5),
                 (120.0, 188.0, 44.0, -535.0, -880.0), (90.0, 160.0, 26.0, -870.0, -1036.0))  # fmt: skip


def core(heap: Heap, part: int) -> None:
    """One step of the hub's core, a twelve-sided drum with a ledge at its foot."""
    r, top, low = CORE[part]
    turn = np.arange(12) * 30.0 + 15.0
    loops = [np.array([_round(a, q, y) for a in turn]) for q, y in ((r - 12.0, low - 11.0), (r, low), (r, top))]
    heap.body(loops, "slab_b", solid=True)
    if part:
        return
    ring = [np.array([_round(a, r + 7.0, y) for a in turn]) for y in (-540.0, -524.0)]
    heap.body(ring, "machine")


def corner_towers(heap: Heap, upper: bool, panes: list[np.ndarray]) -> None:
    """The towers in the corner between two arms, drawn in the first arm's frame and turned to their corner by the caller: lit blocks between the
    two saucers and right under the lower one, and plain slabs below."""
    rng = np.random.default_rng(SEED + (7 if upper else 8))
    for k, (s0, s1, half, top, low) in enumerate(CORNER_TOWERS):
        if (low > -340.0) != upper:
            continue
        lit = k < 2
        heap.block((s0, -half, low), (s1, half, top), "slab_b", solid=True)
        n = max(2, round(half / 14.0))
        cols = np.linspace(-half, half, n + 1)
        for t0, t1 in zip(cols, cols[1:], strict=False):
            q = place([(s1, t1 - 1.0, low - float(rng.uniform(0.0, 16.0))), (s1, t0 + 1.0, low + 2.0), (s1, t0 + 1.0, top - 1.0), (s1, t1 - 1.0, top - 1.0)])
            q[0][1] = q[1][1]
            up = float(rng.uniform(4.0, 10.0))
            heap.plate(q, up, 1.3, "slab" if k % 2 else "slab_b")
            if lit or rng.random() < 0.18:
                right = q[1] - q[0]
                start = q[0] + 3.0 * right / np.linalg.norm(right) + np.array([0.0, 0.0, -up])
                rows = np.arange(10.0, min(top - low - 10.0, 90.0), 8.0)
                panes.append(shared.window_panes(start, right, (0.0, 1.0, 0.0), float(np.linalg.norm(right)) - 6.0, 6.6, (3.6, 2.8), rows, 1.0, 0.62 if lit else 0.5, int(rng.integers(1, 1 << 20)), off_m=0.3))
        for sign in (-1.0, 1.0):
            for a, b in ((0.42, 0.68), (0.71, 0.98)):
                q = on_wall(s0 + (s1 - s0) * a, s0 + (s1 - s0) * b, low + float(rng.uniform(-6.0, 20.0)), top - 1.0, sign * half)
                heap.plate(q, float(rng.uniform(3.0, 8.0)), 1.2, "slab")


def rods(heap: Heap) -> list[np.ndarray]:
    """The thin rods under the middle, bright at their ends; gives their lower ends."""
    ends = []
    for x, z, deep, radius in RODS:
        heap.bar((x, RODS_TOP, z), (x, -deep + 60.0, z), radius, "rod", 6, solid=True)
        heap.bar((x, -deep + 64.0, z), (x, -deep, z), 0.62 * radius, "pale", 6, 0.3 * radius, solid=True)
        heap.bar((x, -1092.0 - 0.3 * (deep - 1092.0), z), (x, -1092.0 - 0.3 * (deep - 1092.0) - 14.0, z), radius + 3.0, "machine", 6)
        ends.append(np.array([x, -deep, z]))
    return ends


__all__ = ["CAP", "COLLAR", "CORE", "CORNERS", "DOME", "MASTS", "RODS", "SAUCER", "TOP_M", "collar", "core", "corner_towers", "dome", "horns", "rods", "saucer"]
