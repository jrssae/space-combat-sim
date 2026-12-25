"""``drakh_raider`` (200 m): the Drakh raider, on the capital framework (``core/capital.py``; docs/assets-capital/ships/drakh_raider.md).
A cruiser by its budget class.

The structure is ``parts/drakh_raider_hull.py``: the source model's own faces ("Badhaircut55", CC BY-NC-SA, under Git LFS in
``assets/source/drakh_raider``), rounded, with its sections, collision and one gun; the stripes and the lights are
``parts/drakh_raider_paint.py``'s, the colors ``styles/drakh_raider.py``'s. The built asset keeps the model's license
(docs/third-party.md, "Reference-derived data").

Layout (authored frame: x to starboard, y up, z aft from the nose): a ribbed, glowing nose dome under a hood; a neck with five scoops
round it; a waist; the body with five ridges, each carrying a long blade that reaches forward beside the ship and aft past the stern.

What the ship is, as decided (Q264, Q282, Q315):

* one weapon, a teal beam with bright pulses that travel along it, straight ahead from the nose dome;
* its own drive: no engine, nozzle or plume; the teal lights (the ``drive`` materials) glow dimly at rest and brighten with thrust;
* no jump point, no bay, no bridge view; it hangs by its top blade (``carrier_grip``) in a slot of the Drakh carrier's belly.

No options of its own (``spacing``, ``atlas_px``, ``detail_px``: ``core/capital.build``).
"""

from __future__ import annotations

import functools

from ..core import capital as cap
from ..core import collision as col
from ..core.context import AssetOutputs, BuildContext
from ..parts import capital as cp
from ..parts import drakh_raider_hull as hull
from ..parts import drakh_raider_paint as paint
from ..parts import drakh_raider_source as source
from ..styles.drakh_raider import drakh_raider, lights, paints

ASSET_ID = "drakh_raider"
GENERATOR_VERSION = 1
SHIP_CLASS = "cruiser"
LENGTH_M = hull.LENGTH_M
ATLAS_PX = 4096

REACTOR_BLAST_J = 5.0e6 * 700.0  # docs/assets-capital.md, "Sections, mounts and blasts"
SECTIONS = (
    cap.Section("nose", "structure", 0.16),
    cap.Section("neck", "bridge", 0.18),
    cap.Section("core", "reactor", 0.24, REACTOR_BLAST_J),
    cap.Section("stern", "structure", 0.07),
    cap.Section("blade_top", "structure", 0.07),
    cap.Section("blade_low_r", "structure", 0.07),  # and its port twin, blade_low_l
    cap.Section("blade_high_r", "structure", 0.07),
)
BUDGET = col.Budget(max_shapes=32, max_hull_points=28)
BRIDGE = (0.0, 11.0, 12.0)  # over the hood: the game's stand-in for a bridge camera; the ship has no bridge view


@functools.lru_cache(maxsize=1)
def _drawn() -> tuple[cp.Module, ...]:
    """The modules, drawn once in a process: the build and whoever asks for them share one set."""
    return tuple(hull.modules(drakh_raider().style))


def modules() -> list[cp.Module]:
    """Every module in its place and section (the middle and top ones and the starboard one of each pair)."""
    return list(_drawn())


def spec() -> cap.CapitalSpec:
    return cap.CapitalSpec(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=_drawn(),
        sections=SECTIONS,
        style=drakh_raider(),
        bridge=cap.Pose(BRIDGE),
        pieces=(cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX, high_quality_color=True),),
        collision=BUDGET,
        cover_tolerance_m=1.5,
        cover_reach_m=6.0,
        markings=paint.markings(paints(), lights()),
    )


def missing() -> str:
    """Why the asset cannot be built here, or an empty string."""
    return source.missing()


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the raider into ``ctx.out_dir``."""
    return cap.build(spec(), ctx)


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "LENGTH_M", "SECTIONS", "SHIP_CLASS", "build", "missing", "modules", "spec"]
