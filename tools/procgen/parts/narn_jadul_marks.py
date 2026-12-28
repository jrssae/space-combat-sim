"""The Jadul station's hardpoints by module: the guns on the arms' pods, the red beacon on the tallest mast, and red and white navigation
lights round the arms' ends and along the bottom."""

from __future__ import annotations

import dataclasses
import functools

import numpy as np

from ..styles.narn_station import beacon, nav_light
from . import capital as cp
from . import narn_jadul_arm as arm
from . import narn_jadul_guns as guns
from . import narn_jadul_middle as middle
from .narn_jadul_hull import ARMS, section_word, tower_feet
from .narn_station_solids import place, turned

DOWN = (0.0, -1.0, 0.0)


def _arm_end() -> list[cp.Hardpoint]:
    """The lights round one arm's end: red on the deck's corners and the pods' sides, white on the ledge and the pods' blunt ends."""
    out = []
    ahead = np.array([0.0, 0.0, -1.0])
    for side, sign in (("right", 1.0), ("left", -1.0)):
        out_ = np.array([sign, 0.0, 0.0])
        out.append(nav_light(f"nav_deck_{side}", place((1667.0, sign * 188.0, 12.0)), (0.5 * sign, 0.7, -0.5), True))
        out.append(nav_light(f"nav_rim_{side}", place((1481.0, sign * 164.0, 83.0)), (0.3 * sign, 1.0, 0.0), False))
        out.append(nav_light(f"nav_ledge_{side}", place((arm.LEDGE[1], sign * 160.0, -46.0)), ahead, False))
        out.append(nav_light(f"nav_pod_{side}", place((guns.POD_S[1] - 62.0, sign * (guns.POD_T + guns.POD_HALF_T + 3.0), guns.POD_W)), out_, True))
        out.append(nav_light(f"nav_pod_end_{side}", place((guns.POD_S[0], sign * (guns.POD_T + 34.0), guns.POD_W)), -ahead, False))
    return out


def _bottom() -> list[cp.Hardpoint]:
    """The lights under the middle: a ring round the core's foot, red and white in turn, and one on each of the longest rods."""
    out = []
    r, _, low = middle.CORE[2]
    for k in range(6):
        a = np.radians(60.0 * k + 30.0)
        way = np.array([np.sin(a), 0.0, -np.cos(a)])
        out.append(nav_light(f"nav_core_{k + 1}", (r - 3.0) * way + (0.0, low + 14.0, 0.0), way, k % 2 == 0))
    longest = sorted(middle.RODS, key=lambda rod: -rod[2])[:4]
    return out + [nav_light(f"nav_rod_{k + 1}", (x, -deep, z), DOWN, k % 2 == 0, 4.0) for k, (x, z, deep, _) in enumerate(longest)]


@functools.lru_cache(maxsize=1)
def by_module() -> dict[str, list[cp.Hardpoint]]:
    """Every module's hardpoints, the arms' turned to their own arm and named for it."""
    x, z, top = max(middle.MASTS, key=lambda m: m[2])
    out = {"dome": beacon("beacon", (x, top, z), (0.0, 1.0, 0.0)), "keel": _bottom()}
    feet = [nav_light(f"nav_tower_{k + 1}", at, DOWN, k % 2 == 0, 4.0) for k, at in enumerate(tower_feet())]
    pods = [h for group in guns.points().values() for h in group]
    for letter, turn in ARMS.items():
        word, r = section_word(letter), turned(turn)
        for name, points in (("pods", [*pods, *_arm_end()]), ("towers", feet)):
            out[f"{name}_{word}"] = [_named(h, word, r) for h in points]
    return out


def _named(h: cp.Hardpoint, word: str, r: np.ndarray) -> cp.Hardpoint:
    moved = h.transformed(r)
    params = dict(moved.params)
    return dataclasses.replace(moved, name=f"{h.name}_{word}", params=params)


def points_on(key: str) -> list[cp.Hardpoint]:
    return by_module().get(key, [])


__all__ = ["by_module", "points_on"]
