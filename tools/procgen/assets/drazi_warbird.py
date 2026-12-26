"""``drazi_warbird`` (350 m): the Drazi Warbird on the capital framework (``core/capital.py``; docs/assets-capital/ships/drazi_warbird.md).
A cruiser by its budget class.

The structure is ``parts/drazi_warbird_hull.py``: the source model's own faces ("badhaircut55", CC BY, under Git LFS in
``assets/source/drazi_warbird``), closed and thinned. It is the Sunhawk's model but for the cowl over the stern, so the hull, the seats, the
sections and the collision are the code both ships share (``parts/drazi_hawk_hull.py``). The built asset keeps the model's credit
(docs/third-party.md, "Reference-derived data"). The paint is ``styles/drazi_warbird.py`` and ``parts/drazi_warbird_marks.py``.

* The three fuselage barrels fire together as the main beam, the four gun-pod barrels fire plasma, the twelve waist racks missiles.
* The windows of the stern cowl are the light of its gravity drive (``drive`` material); the six pod nozzles are maneuvering jets.
* No bay, no cradle, no jump point of its own, no bridge view.

Options: ``full_maps`` (every map at the atlas's size and none in the better compression: 66.7 MB in place of 53.3), ``spacing``, ``atlas_px``, ``detail_px`` (``core/capital.build``).
"""

from __future__ import annotations

import functools

from ..core import capital as cap
from ..core.context import AssetOutputs, BuildContext
from ..parts import capital as cp
from ..parts import drazi_warbird_hull as hull
from ..parts import drazi_warbird_marks as paint
from ..parts import drazi_warbird_source as source
from ..styles.drazi_warbird import LIGHTS, drazi_warbird, marks, red
from .drazi_sunhawk import BUDGET, SECTIONS, SHIP_CLASS, hull_piece

ASSET_ID = "drazi_warbird"
GENERATOR_VERSION = 1
LENGTH_M = hull.LENGTH_M
ATLAS_PX = 4096
BRIDGE = (0.0, 27.8 * hull.UNIT, 36.0 * hull.UNIT)  # over the canopy: the game's stand-in for a bridge camera; the ship has no bridge view


@functools.lru_cache(maxsize=1)
def _drawn() -> tuple[cp.Module, ...]:
    """The modules, drawn once in a process: the build and whoever asks for them share one set."""
    return tuple(hull.modules(drazi_warbird().style))


def modules() -> list[cp.Module]:
    """Every module in its place and section (the middle ones and the starboard one of each pair)."""
    return list(_drawn())


def spec(full_maps: bool = False) -> cap.CapitalSpec:
    return cap.CapitalSpec(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=_drawn(),
        sections=SECTIONS,
        style=drazi_warbird(),
        bridge=cap.Pose(BRIDGE),
        pieces=(hull_piece(full_maps),),
        collision=BUDGET,
        markings=paint.markings(marks(), red(), LIGHTS, hull.UNIT),
        cover_tolerance_m=2.0,
        cover_reach_m=10.0,
    )


def missing() -> str:
    """Why the asset cannot be built here, or an empty string."""
    return source.missing()


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the ship into ``ctx.out_dir``."""
    return cap.build(spec(bool(ctx.option("full_maps", False))), ctx)


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "LENGTH_M", "SECTIONS", "SHIP_CLASS", "build", "missing", "modules", "spec"]
