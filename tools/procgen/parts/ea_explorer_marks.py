"""The Explorer's lights, engines, bays and lettering. Its paint is not here yet: the hull is plain gray.

Frame and numbers as ``parts/ea_explorer_hull.py``'s.
"""

from __future__ import annotations

import functools
from collections.abc import Callable
from dataclasses import dataclass

import numpy as np

from ..core.markings import Marking, Vec3
from . import capital as cp
from . import capital_fittings as fittings
from . import ea_explorer_hull as hull
from . import ea_explorer_source as source


@dataclass(frozen=True)
class Lights:
    """The colors (linear) and strengths of what burns on the hull."""

    dome: tuple[Vec3, float]
    bay: tuple[Vec3, float]
    flood: tuple[Vec3, float]
    tip: tuple[Vec3, float]  # its radius, m


TIPS = 8  # how many antenna tips carry a lamp


@functools.lru_cache(maxsize=1)
def _tips() -> list[tuple[np.ndarray, np.ndarray]]:
    """The antenna tips that carry a lamp: the longest whips above and below, then the long booms ahead."""
    found = []
    for e in source.entries():
        if e["name"] != "antenna":
            continue
        lo, hi = np.array(e["box"][:3]), np.array(e["box"][3:])
        axis = int(np.argmax(hi - lo))
        middle_at = 0.5 * (lo + hi)
        tip = middle_at.copy()
        way = np.zeros(3)
        way[axis] = (1.0 if middle_at[1] > 0.0 else -1.0) if axis == 1 else -1.0 if middle_at[2] < 800.0 else 1.0
        tip[axis] = hi[axis] if way[axis] > 0.0 else lo[axis]
        found.append((axis, float((hi - lo)[axis]), tip, way))
    whips = sorted((f for f in found if f[0] == 1), key=lambda f: (-round(abs(f[2][1]), 1), f[2][2], f[2][0]))
    booms = sorted((f for f in found if f[0] == 2 and f[3][2] < 0.0), key=lambda f: (round(f[2][2], 1), f[2][1], f[2][0]))
    return [(f[2], f[3]) for f in (*whips[: TIPS - 2], *booms[:2])]


PANEL_X = 341.6
NAME_Z, NAME_HEIGHT_M, NAME_INK = 545.5, 27.0, (0.80, 0.80, 0.78)


def points_on(lights: Lights) -> Callable[[str], list[cp.Hardpoint]]:
    """The lights, engines, bays and lettering a module of the hull carries."""

    def points(key: str) -> list[cp.Hardpoint]:
        if key.startswith("nozzles"):
            side = key[-2:]
            out = []
            for name, share in ((f"engine_main{side}", 0.23), *((f"{k}{side}", 0.09) for k in hull.OUTER)):
                x, y = hull.axis_of(name)
                (floor, mouth), (floor_r, mouth_r), lip, ahead = hull.throat_of(name)
                out.append(cp.Hardpoint(name, cp.ENGINE, (x, y, mouth), hull.AHEAD, hull.UP, {"share": share, "radius_m": mouth_r, "throat": cp.throat(mouth_r, mouth_r, round(floor_r / mouth_r, 3), round(mouth - floor, 2)), "housing": cp.housing(lip, round(mouth - ahead, 1))}))  # fmt: skip
            return out
        if key == "bays":
            return hull.bay_points(lights.bay[0])
        if key.startswith("panels"):
            side = 1.0 if key.endswith("_r") else -1.0
            return [fittings.hull_mark(f"mark_name{key[-2:]}", (side * (PANEL_X + 0.15), 0.0, NAME_Z), (side, 0.0, 0.0), hull.UP, NAME_HEIGHT_M, colour=NAME_INK, text="name", stretch=1.15)]
        if key == "fittings_bow":
            return [fittings.tip_light(f"lamp_tip_{k}", tip, way, *lights.tip) for k, (tip, way) in enumerate(_tips())]
        return []

    return points


@dataclass(frozen=True)
class Trims:
    """The colors laid over the hull's own (linear)."""

    red: Vec3
    red_dull: Vec3  # inside the panels, the hall and the bays
    black: Vec3
    white: Vec3
    tank_red: Vec3
    dome_dark: Vec3
    dirt: Vec3
    rust: Vec3
    pale: Vec3
    deck: Vec3
    line: Vec3


def markings(trims: Trims, lights: Lights) -> tuple[tuple[str, Marking], ...]:
    """What the hull's maps bake: nothing yet."""
    return ()


__all__ = ["Lights", "NAME_Z", "Trims", "markings", "points_on"]
