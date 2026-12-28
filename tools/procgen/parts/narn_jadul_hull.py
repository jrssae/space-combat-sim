"""Puts the Jadul station together: its solids (``narn_jadul_arm.py``, ``narn_jadul_middle.py``, ``narn_jadul_guns.py``) as capital modules in
their damage sections. One arm is drawn once and turned about the middle for the other two."""

from __future__ import annotations

import dataclasses
import functools
from collections.abc import Callable, Sequence

import numpy as np

from ..core.portable_math import hypot
from ..styles import Style
from . import capital as cp
from . import narn_jadul_arm as arm
from . import narn_jadul_guns as guns
from . import narn_jadul_middle as middle
from .narn_station_solids import Heap, shut_in, turned

ARMS = {"a": 0.0, "r": 120.0, "l": 240.0}  # each arm's letter and how far it is turned to starboard of dead ahead
CITY_CUT = 5  # the cell of each layer where the city's outer half begins, for its damage sections
DECK_CUT = 4  # the deck's section (``arm.DECK``) where its outer half begins, behind the hump
# How wide the slabs of each layer are and how far they stand off it, outermost layer first.
SLABS = (((17.0, 58.0), (4.0, 15.0)), ((15.0, 52.0), (3.5, 12.0)), ((15.0, 48.0), (3.5, 14.0)))


TOWER_FEET: list[np.ndarray] = []  # filled as the arm is drawn


def tower_feet() -> list[np.ndarray]:
    """The lower ends of the lone towers on the arm that points ahead."""
    arm_heaps()
    return list(TOWER_FEET)


@functools.lru_cache(maxsize=1)
def arm_heaps() -> dict[str, Heap]:
    """One arm's solids by module, as they stand on the arm that points ahead."""
    rng = np.random.default_rng(arm.SEED + 1)
    out = {name: Heap() for name in ("deck_in", "deck_out", "fittings_in", "fittings_out", "pods", "city_in", "city_out", "towers", "lamps")}
    arm.deck(out["deck_in"], 0, DECK_CUT)
    arm.deck(out["deck_out"], DECK_CUT, len(arm.DECK) - 1)
    plating = Heap()
    arm.armor(plating, rng)
    arm.side_panels(plating)
    _share(plating, -arm.DECK[DECK_CUT][0], out["fittings_in"], out["fittings_out"])
    arm.pits(out["fittings_out"], rng)
    arm.masts(out["fittings_in"])
    guns.pods(out["pods"])
    lamps = [arm.band(out["fittings_out"], rng)]
    panes: list[np.ndarray] = []
    layers = arm.layers()
    for k, layer in enumerate(layers):
        over = layers[k - 1] if k else None
        for half, part in (("city_in", layer.part(0, CITY_CUT)), ("city_out", layer.part(CITY_CUT, None))):
            part.draw(out[half], "slab_b", "slab_b")
            for sign in (-1.0, 1.0):
                arm.clothe(out[half], part, over, sign, *SLABS[k], rng, panes)
            arm.undersides(out[half], part, rng)
            arm.ends(out[half], part, layer, over, rng)
    TOWER_FEET[:] = arm.towers(out["towers"], rng, panes)
    out["lamps"].add(np.concatenate([*lamps, *panes]), "window")
    return out


def _share(whole: Heap, z: float, inner: Heap, outer: Heap) -> None:
    """Hands a heap's solids to the inner or the outer half by which side of ``z`` they lie on."""
    for soup, roles in zip(whole.soup, whole.roles, strict=True):
        (inner if soup[..., 2].mean() > z else outer).add(soup, roles)
    for h in whole.hulls:
        (inner if h[:, 2].mean() > z else outer).hulls.append(h)


@functools.lru_cache(maxsize=1)
def middle_heaps() -> dict[str, Heap]:
    """The middle's solids by module."""
    out = {name: Heap() for name in ("dome", "horns", "collar", "saucer", "core", "keel", "rods", "corners_up", "corners_low", "windows")}
    middle.dome(out["dome"])
    middle.horns(out["horns"])
    panes = [middle.collar(out["collar"])]
    middle.saucer(out["saucer"])
    middle.core(out["core"], 0)
    middle.core(out["keel"], 1)
    middle.core(out["keel"], 2)
    middle.rods(out["rods"])
    for name, upper in (("corners_up", True), ("corners_low", False)):
        corner, lit = Heap(), []
        middle.corner_towers(corner, upper, lit)
        if lit:
            corner.add(np.concatenate(lit), "window")
        for turn in middle.CORNERS:
            there = corner.turned(turn)
            for soup, roles in zip(there.soup, there.roles, strict=True):
                out[name].add(soup, roles)
            out[name].hulls += there.hulls
    out["windows"].add(np.concatenate(panes), "window")
    return out


ARM_SECTIONS = {"deck_in": "deck_in", "fittings_in": "deck_in", "deck_out": "deck_out", "fittings_out": "deck_out", "pods": "deck_out", "city_in": "city_in", "city_out": "city_out",
                "towers": "city_out", "lamps": "city_in"}  # fmt: skip
MIDDLE_SECTIONS = {"dome": "dome", "horns": "dome", "collar": "collar", "saucer": "collar", "windows": "collar", "corners_up": "collar", "core": "core", "corners_low": "keel", "keel": "keel", "rods": "keel"}
FITTINGS = ("fittings_in", "fittings_out", "towers", "lamps", "windows", "horns", "rods")


@functools.lru_cache(maxsize=1)
def unseen() -> dict[str, np.ndarray]:
    """The triangles of each module, of one arm and of the middle, that lie shut inside another solid."""
    ahead = [h for heap in arm_heaps().values() for h in heap.solids]
    inner = [h for heap in middle_heaps().values() for h in heap.solids]
    everywhere = [*inner, *ahead, *(h @ turned(t).T for t in ARMS.values() if t for h in ahead if hypot(h[..., 0], h[..., 2]).min() < 330.0)]
    out = {name: shut_in(heap.shells(), [*ahead, *inner]) for name, heap in arm_heaps().items()}
    return {**out, **{name: shut_in(heap.shells(), everywhere) for name, heap in middle_heaps().items()}}


def shells() -> np.ndarray:
    """Every closed solid of the station, the faces shut inside others too."""
    one = np.concatenate([heap.shells() for heap in arm_heaps().values()])
    return np.concatenate([*(heap.shells() for heap in middle_heaps().values()), *(one @ turned(t).T for t in ARMS.values())])


def modules(style: Style, points: Callable[[str], Sequence[cp.Hardpoint]]) -> list[cp.Module]:
    """Every module in its place; ``points`` gives the hardpoints a module carries."""
    out = []
    for name, heap in middle_heaps().items():
        out.append(heap.module(name, MIDDLE_SECTIONS[name], style, points(name), cp.SKIN_FITTING if name in FITTINGS else cp.SKIN_HULL, unseen()[name]))
    for name, heap in arm_heaps().items():
        one = heap.module(name, "", style, (), cp.SKIN_FITTING if name in FITTINGS else cp.SKIN_HULL, unseen()[name])
        for letter, turn in ARMS.items():
            own = f"{name}_{section_word(letter)}"
            there = one.transformed(turned(turn)) if turn else one
            out.append(dataclasses.replace(there, part=there.part.renamed(own), hardpoints=tuple(points(own)), section=f"{ARM_SECTIONS[name]}_{section_word(letter)}",
                                           shapes=tuple(q.renamed(f"{own}_{k}") for k, q in enumerate(there.shapes))))
    return out


def section_word(letter: str) -> str:
    """How an arm's sections end: never in ``_r``, which would ask the framework for a mirrored twin."""
    return {"a": "ahead", "r": "right", "l": "left"}[letter]


__all__ = ["ARMS", "arm_heaps", "middle_heaps", "modules", "section_word", "shells", "tower_feet", "unseen"]
