"""The Narn defense platform's body, drawn from the show's one still (docs/assets-capital/ships/narn_defense_platform.md): an upside-down
pyramid with a flat gray deck and red plated sides, dark machinery and long spikes at its foot, and the post its gun house turns on. The gun
house with the crescent is a model of its own (``narn_platform_guns.py``).

The frame: ``x`` the way the guns look at rest, ``y`` to port, ``z`` up from the middle of the deck, in half the deck's width (``UNIT_M``).
"""

from __future__ import annotations

import functools
from collections.abc import Callable, Sequence

import numpy as np

from ..core.portable_math import hypot
from ..styles import Style
from . import capital as cp
from .centauri_platform_solids import RING_M, Point, Solids, turn
from .centauri_platform_solids import place as _place
from .narn_station_solids import UNSEEN, between, flat, shut_in

UNIT_M = 100.0 / 4.76  # the crescent is 4.76 units from tip to tip, and 100 m
LONG, WIDE, DEEP = 0.87, 1.0, 0.89  # the deck's half length and half width, and the body's depth
EDGE, SLOPE_END, SLOPE_SHARE, FOOT_SHARE = 0.035, 0.70, 0.30, 0.13  # the deck's rim; where the slope ends, and the plan's share there and at the foot
CUT = 0.45  # how deep the foot begins, a damage section of its own
MOUNT = (-0.12, -0.25)  # where the gun house stands on the deck
POST_TOP = 0.295
SPIKES = (((0.46, 0.02, -0.55), 1.12, 0.017), ((-0.20, 0.24, -0.70), 0.55, 0.014), ((-0.44, -0.05, -0.55), 0.70, 0.014), ((0.10, -0.26, -0.68), 0.85, 0.014))
SEED = 5


def place(p: np.ndarray | Point) -> np.ndarray:
    """Points of the drawing's frame in the authored frame, meters."""
    return _place(np.asarray(p, dtype=float) * (UNIT_M / RING_M))


class PlatformSolids(Solids):
    """The shared solids, drawn in this platform's unit."""

    def loft(self, loops: Sequence[Sequence[Point]], role: str, crease_deg: float = 1.0, solid: bool = False) -> None:
        super().loft([np.asarray(loop, dtype=float) * (UNIT_M / RING_M) for loop in loops], role, crease_deg, solid)

    def closed(self, tris: np.ndarray, role: str) -> None:
        """A closed body by its own triangles, in the drawing's frame."""
        at = place(tris)
        self.solids.append(at)
        self.add(flat(at), role)

    def paint_last(self, roles: Callable[[np.ndarray], np.ndarray]) -> None:
        """Paints the last solid's triangles by their middles, in the drawing's frame."""
        at = self.soup[-1][..., :3].mean(axis=1) / UNIT_M
        self.roles[-1] = np.asarray(roles(np.stack([-at[:, 2], -at[:, 0], at[:, 1]], axis=1)), dtype=object)


def deck_plan(share: float, z: float, corner: float = 0.16, steps: int = 5) -> np.ndarray:
    """The deck's outline: a diamond with sharp ends ahead and astern and rounded ones abeam."""
    out: list[np.ndarray] = []
    ahead, astern = np.array([LONG, 0.0]), np.array([-LONG, 0.0])
    for start, end, side in ((ahead, astern, np.array([0.0, WIDE])), (astern, ahead, np.array([0.0, -WIDE]))):
        out.append(start)
        p, q = side + (start - side) * corner, side + (end - side) * corner
        out += [(1 - t) ** 2 * p + 2 * t * (1 - t) * side + t * t * q for t in np.linspace(0.0, 1.0, steps)]
    return np.array([(x * share, y * share, z) for x, y in out])


def _share(depth: float) -> float:
    """The plan's share of the deck's at a depth."""
    return float(np.interp(depth, (0.0, EDGE, SLOPE_END, DEEP), (1.0, 1.0, SLOPE_SHARE, FOOT_SHARE)))


def _slope_loop(depth: float) -> np.ndarray:
    return deck_plan(_share(depth), -depth)


def _side_faces(top: float, low: float) -> list[np.ndarray]:
    """The four flat sides between two depths, each from its lower corners up, counter-clockwise seen from outside (authored frame)."""
    out = []
    corner = 0.16
    for x, y in ((1, 1), (-1, 1), (-1, -1), (1, -1)):
        ends = np.array([[x * LONG, 0.0], [x * LONG * corner, y * WIDE * (1 - corner)]])
        quad = np.array([(*(ends[k] * _share(d)), -d) for k, d in ((0, low), (1, low), (1, top), (0, top))])
        c = place(quad)
        outward = np.cross(c[1] - c[0], c[2] - c[0]) @ place((x, y, -0.4)) > 0.0
        out.append(c if outward else c[[1, 0, 3, 2]])
    return out


def _plated(s: Solids, top: float, low: float, rows: Sequence[tuple[float, float]], seed: int) -> None:
    """Large red plates in courses on the four sides, some of them nearly black, with thin joints between."""
    rng = np.random.default_rng(seed)
    for face in _side_faces(top, low):
        for k, (v0, v1) in enumerate(rows):
            cuts = [0.010, *(np.array([0.38, 0.70]) - (0.12 if k % 2 else 0.0) + rng.uniform(-0.05, 0.05, 2)), 0.990]
            for a, b in zip(cuts, cuts[1:], strict=False):
                s.plate(between(face, (a + 0.003, b - 0.003), (v0, v1)), 0.10, 0.08, "red_dark" if rng.uniform() < 0.4 else "red", sunk=0.5)


def body() -> PlatformSolids:
    """The deck and the upper part of the pyramid."""
    s = PlatformSolids()
    s.loft([_slope_loop(CUT), _slope_loop(EDGE), _slope_loop(0.0)], "joint", solid=True)
    s.paint_last(lambda p: np.where(p[:, 2] > -1e-4, "stone", np.where(p[:, 2] > -EDGE, "stone", np.where(p[:, 2] < -CUT + 1e-4, UNSEEN, "joint"))))
    _plated(s, EDGE + 0.012, CUT - 0.004, ((0.0, 0.44), (0.452, 0.985)), SEED)
    return s


def deck_marks() -> PlatformSolids:
    """What stands on the deck: two groups of dark slots with pale blocks at their ends, a row of pale ribs, and small machines."""
    s = PlatformSolids()
    for x0, x1, ys, step, block in ((0.62, 0.02, (0.10, 0.17, 0.24, 0.31), -0.055, 0.03), (-0.22, -0.64, (0.09, 0.17, 0.25, 0.33), 0.044, 0.02)):
        for i, y in enumerate(ys):
            shift = step * i
            s.box(((x0 + x1) / 2 + shift, y, 0.002), ((x0 - x1) / 2 - 0.03, 0.017, 0.010), "slot")
            s.box((x1 + shift + block - 0.035, y, 0.008), (0.018, 0.024, 0.022), "pale")
    for i in range(9):
        s.box((0.20 - 0.052 * i, -0.004, 0.045), (0.012, 0.045, 0.055), "pale")
    rng = np.random.default_rng(SEED)
    taken: list[tuple[float, float]] = []
    while len(taken) < 17:
        x, y = rng.uniform(-0.70, 0.70), rng.uniform(-0.85, 0.82)
        clear = all(hypot(x - a, y - b) > 0.12 for a, b in taken)
        if clear and abs(x) / LONG + abs(y) / WIDE < 0.86 and not 0.0 < y < 0.42 and not (abs(x + 0.12) < 0.48 and -0.66 < y < 0.12):
            taken.append((x, y))
            s.box((x, y, 0.008), (rng.uniform(0.015, 0.045), rng.uniform(0.015, 0.045), rng.uniform(0.014, 0.036)), "machine")
    return s


def foot() -> PlatformSolids:
    """The pyramid's lower part and the blunt end under it."""
    s = PlatformSolids()
    s.loft([_slope_loop(DEEP), _slope_loop(SLOPE_END), _slope_loop(CUT)], "joint", solid=True)
    s.paint_last(lambda p: np.where(p[:, 2] > -CUT - 1e-4, UNSEEN, np.where(p[:, 2] < -SLOPE_END, "machine", "joint")))
    _plated(s, CUT + 0.004, SLOPE_END - 0.10, ((0.03, 0.985),), SEED + 1)
    s.lathe([(0.002, -0.99), (0.05, -0.98), (0.09, -0.90), (0.09, -0.86)], "machine", 8)
    return s


def machinery() -> PlatformSolids:
    """Dark machines round the foot, and the brackets some spikes hang from."""
    s = PlatformSolids()
    rng = np.random.default_rng(SEED + 2)
    for sx, sy in ((1, 1), (-1, 1), (-1, -1), (1, -1)):
        a, b = np.array([SLOPE_SHARE * LONG * sx, 0.0]), np.array([0.0, SLOPE_SHARE * WIDE * sy])
        for i in range(8):
            z = -SLOPE_END + rng.uniform(-0.09, 0.08)
            flat = (a + (b - a) * (i + 0.5) / 8) * _share(-z) / SLOPE_SHARE
            s.box((*(flat * 1.02), z), (rng.uniform(0.026, 0.050), rng.uniform(0.026, 0.050), rng.uniform(0.03, 0.07)), "machine", turn("z", 45.0 * sx * sy + rng.uniform(-4, 4)))
    s.box((-0.17, 0.205, -0.63), (0.07, 0.045, 0.06), "machine", turn("z", 50.0))
    for sx in (1, -1):
        s.box((0.485 * sx, 0.0, -0.50), (0.035, 0.05, 0.10), "machine", turn("y", 38.0 * sx))
    return s


def spikes() -> PlatformSolids:
    """The thin dark spikes that hang straight down, and the leaning rod."""
    s = PlatformSolids()
    for (x, y, z), long, radius in SPIKES:
        s.rod((x, y, z + 0.05), (x, y, z - 0.12), 2.3 * radius, "machine", 8, 1.5 * radius)
        s.rod((x, y, z - 0.10), (x, y, z - long), radius, "spike", 6, 0.004)
    s.rod((-0.02, 0.40, -0.48), (0.16, 0.36, -0.88), 0.030, "spike", 8, 0.012)
    return s


def post() -> PlatformSolids:
    """The round post the gun house turns on, in its square base."""
    s = PlatformSolids()
    x, y = MOUNT
    s.lathe([(0.36, -0.01), (0.36, 0.05), (0.27, 0.09), (0.235, 0.15), (0.225, POST_TOP)], "post", 28, (x, y, 0.0), solid=True)
    s.box((x, y, 0.072), (0.30, 0.17, 0.075), "machine")
    for k in range(6):
        q = np.radians(30.0 + 60.0 * k)
        s.box((x + 0.335 * np.cos(q), y + 0.335 * np.sin(q), 0.052), (0.030, 0.018, 0.022), "steel", turn("z", 30.0 + 60.0 * k))
    return s


# Each module: how it is drawn, its damage section, and whether it is skin or a fitting.
MODULES: dict[str, tuple[Callable[[], PlatformSolids], str, str]] = {
    "body": (body, "body", cp.SKIN_HULL), "deck_marks": (deck_marks, "body", cp.SKIN_FITTING),
    "foot": (foot, "foot", cp.SKIN_HULL), "machinery": (machinery, "foot", cp.SKIN_FITTING), "spikes": (spikes, "foot", cp.SKIN_FITTING),
    "post": (post, "mount", cp.SKIN_FITTING),
}  # fmt: skip


@functools.lru_cache(maxsize=1)
def drawn() -> dict[str, PlatformSolids]:
    return {name: draw() for name, (draw, _, _) in MODULES.items()}


def _convex() -> list[np.ndarray]:
    """The body in pieces without a hollow, for what they shut in."""
    s = PlatformSolids()
    s.loft([_slope_loop(CUT), _slope_loop(EDGE), _slope_loop(0.0)], "joint")
    s.loft([_slope_loop(SLOPE_END), _slope_loop(CUT)], "joint")
    s.loft([_slope_loop(DEEP), _slope_loop(SLOPE_END)], "joint")
    return s.solids


def modules(style: Style, points: Callable[[str], Sequence[cp.Hardpoint]]) -> list[cp.Module]:
    """Every module in its section; ``points`` gives the hardpoints a module carries."""
    convex = _convex()
    return [drawn()[name].module(name, section, style, points(name), skin, shut_in(drawn()[name].shells(), convex)) for name, (_, section, skin) in MODULES.items()]


__all__ = ["CUT", "DEEP", "LONG", "MODULES", "MOUNT", "POST_TOP", "SPIKES", "UNIT_M", "WIDE", "PlatformSolids", "drawn", "modules", "place"]
