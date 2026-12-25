"""How the Explorer's skin shines, in the manner of the show's still: its bare structure is worn, blotchy metal with hard, nearly white glints beside dull
patches; the striped panels are mottled paint whose glint breaks into grain, chipped through to the metal here and there. Only roughness and metal are set
here, never a color.

A finish takes points, normals and the maps' roughness and metal, and gives both back. Frame and numbers as ``parts/ea_explorer_hull.py``'s.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass

import numpy as np

from ..core.markings import Marking
from . import ea_explorer_hull as hull
from .centauri_primus_marks import _noise
from .ea_explorer_marks import tank_bands

Finish = Callable[[np.ndarray, np.ndarray, np.ndarray, np.ndarray], tuple[np.ndarray, np.ndarray]]
Span = tuple[float, float]


def _spread(v: np.ndarray, low: float, high: float) -> np.ndarray:
    """0 under ``low``, 1 over ``high``, smooth between."""
    t = np.clip((v - low) / (high - low), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _blotches(p: np.ndarray, size: float, seed: int) -> np.ndarray:
    """Patches of three sizes with ragged edges, 0 to 1 and half on the whole."""
    v = 0.40 * _noise(p, size, seed) + 0.36 * _noise(p, 0.4 * size, seed + 1) + 0.24 * _noise(p, 0.16 * size, seed + 2)
    return _spread(v, 0.32, 0.68)


@dataclass(frozen=True)
class Metal:
    """Bare metal: from its dull patches to its polished ones, the roughness and the metal; ``patch`` how large the patches are, m."""

    rough: Span
    metal: Span
    patch: float


@dataclass(frozen=True)
class Paint:
    """Mottled paint: its roughness from dull to glossy, the grain's size (m), and the share of it chipped through to metal of ``bare`` (roughness, metal)."""

    rough: Span
    grain: float
    chips: float
    bare: Span


def worn_metal(look: Metal, seed: int) -> Finish:
    def finish(p: np.ndarray, n: np.ndarray, rough: np.ndarray, metal: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        polish = _blotches(p, look.patch, seed)
        shine = np.clip(0.75 * polish + 0.25 * _blotches(p, 0.45 * look.patch, seed + 7), 0.0, 1.0)
        return look.rough[0] + (look.rough[1] - look.rough[0]) * shine, look.metal[0] + (look.metal[1] - look.metal[0]) * polish

    return finish


def worn_paint(look: Paint, seed: int) -> Finish:
    def finish(p: np.ndarray, n: np.ndarray, rough: np.ndarray, metal: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        gloss = _blotches(p, look.grain, seed)
        chip = _spread(0.6 * _noise(p, 0.55 * look.grain, seed + 11) + 0.4 * _noise(p, 0.25 * look.grain, seed + 12), 0.69 - look.chips, 0.81 - look.chips)
        paint = look.rough[0] + (look.rough[1] - look.rough[0]) * gloss
        return paint + (look.bare[0] - paint) * chip, metal * (1.0 - chip) + look.bare[1] * chip

    return finish


def _blend(a: Finish, b: Finish, share: Callable[[np.ndarray, np.ndarray], np.ndarray]) -> Finish:
    """``a``, and ``b`` over it where ``share`` says."""

    def finish(p: np.ndarray, n: np.ndarray, rough: np.ndarray, metal: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        s = share(p, n)
        (ra, ma), (rb, mb) = a(p, n, rough, metal), b(p, n, rough, metal)
        return ra + (rb - ra) * s, ma + (mb - ma) * s

    return finish


@dataclass(frozen=True)
class Look:
    """The whole ship's finish: its light structure, its dark works, the panels' paint and the checked rings' enamel."""

    skin: Metal
    works: Metal
    panels: Paint
    enamel: Paint


LOOK = Look(
    skin=Metal((0.68, 0.17), (0.30, 0.70), 16.0),
    works=Metal((0.64, 0.20), (0.35, 0.72), 13.0),
    panels=Paint((0.78, 0.40), 6.5, 0.13, (0.32, 0.55)),
    enamel=Paint((0.50, 0.20), 7.0, 0.06, (0.25, 0.50)),
)
SKINNED = ("hull_bow", "blocks", "pods_r", "pods_l", "stern", "tubes", "belly_tanks", "collar", "dome", "bays", "wheel", "nozzles_r", "nozzles_l")
WORKS = ("truss", "vanes", "fittings_hangar", "fittings_truss", "fittings_tubes", "fittings_vanes", "fittings_struts_r", "fittings_struts_l")


def _painted_inside(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The striped walls of the open hall and the checked ones of the bays."""
    return 1.0 * (hull.in_hall(p, n) | hull.in_bay(p, n))


def finishes(look: Look = LOOK) -> list[tuple[str, Marking]]:
    """Every part's finish, by module."""
    skin, works = worn_metal(look.skin, 51), worn_metal(look.works, 61)
    out: dict[str, Finish] = {**dict.fromkeys(SKINNED, skin), **dict.fromkeys(WORKS, works)}
    out |= dict.fromkeys(("hull_bow", "bays"), _blend(skin, worn_paint(look.panels, 81), _painted_inside))
    out |= dict.fromkeys(("tanks_r", "tanks_l"), _blend(skin, worn_paint(look.enamel, 71), tank_bands))
    out |= dict.fromkeys(("panels_r", "panels_l"), worn_paint(look.panels, 81))
    return [(key, Marking.refinish(key, field)) for key, field in out.items()]
