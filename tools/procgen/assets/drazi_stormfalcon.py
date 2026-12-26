"""``drazi_stormfalcon`` (820 m): the Drazi Stormfalcon, heavy cruiser and carrier, on the capital framework (``core/capital.py``;
docs/assets-capital/ships/drazi_stormfalcon.md).

The hull is ``parts/drazi_stormfalcon_hull.py``: a fan model's own faces ("badhaircut55", CC BY-NC-SA, under Git LFS in
``assets/source/drazi_stormfalcon``), closed and thinned. The built asset keeps the model's license (docs/third-party.md,
"Reference-derived data").

* The solar cannon on the spine, four heavy particle barrels on the inner pods and four plasma guns round the bow are locked straight
  ahead; the ball under the waist is an interceptor (``parts/drazi_stormfalcon_guns.py``).
* One bay under the bow, which the model lacks, holds 13 Sky Serpents (``parts/drazi_stormfalcon_bay.py``).
* The drive is reaction: eight nozzles astern, two on each wing pod. They are dark; the game lights them by the thrust.

Options: ``spacing``, ``atlas_px``, ``detail_px`` (``core/capital.build``).
"""

from __future__ import annotations

import functools

from ..core import capital as cap
from ..core import collision as col
from ..core.context import AssetOutputs, BuildContext
from ..parts import capital as cp
from ..parts import drazi_stormfalcon_hull as hull
from ..parts import drazi_stormfalcon_source as source
from ..parts import drazi_stormfalcon_marks as marks
from ..styles.drazi_stormfalcon import BAY_GLOW, LIGHTS, drazi_stormfalcon, trims

ASSET_ID = "drazi_stormfalcon"
GENERATOR_VERSION = 1
SHIP_CLASS = "capital"
LENGTH_M = hull.LENGTH_M
ATLAS_PX = 4096
REACTOR_BLAST_J = 5.0e6 * 2400.0  # 5e6 J a point of D0
SECTIONS = (
    cap.Section("bow", "hangar", 0.12),
    cap.Section("core", "structure", 0.16),
    cap.Section("spine", "structure", 0.06),
    cap.Section("waist", "bridge", 0.10),
    cap.Section("keel", "structure", 0.05),
    cap.Section("bulb", "reactor", 0.15, REACTOR_BLAST_J),
    cap.Section("wing_r", "structure", 0.05),  # and its port twin, wing_l; so the next two
    cap.Section("gun_pod_r", "engine", 0.06),
    cap.Section("outer_pod_r", "engine", 0.07),
)
JUMP_POINT = cap.JumpPoint(ahead_m=1250.0)  # its own opens this far ahead of the bow
BRIDGE = (0.0, 104.0, 520.0)  # over the waist's well: the game's stand-in for a bridge camera; the model shows no bridge
PIECES = (cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX, high_quality_color=True, backs=True),)
COLLISION = col.Budget(max_shapes=64, max_excess_m=2.5)


@functools.lru_cache(maxsize=1)
def _drawn() -> tuple[cp.Module, ...]:
    """The modules, drawn once in a process."""
    return tuple(hull.modules(drazi_stormfalcon().style, BAY_GLOW))


def modules() -> list[cp.Module]:
    """Every module in its place and section (the middle ones and the starboard one of each pair)."""
    return list(_drawn())


def spec() -> cap.CapitalSpec:
    return cap.CapitalSpec(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=_drawn(),
        sections=SECTIONS,
        style=drazi_stormfalcon(),
        markings=marks.markings(trims(), LIGHTS),
        bridge=cap.Pose(BRIDGE),
        pieces=PIECES,
        jump_point=JUMP_POINT,
        collision=COLLISION,
        cover_tolerance_m=1.5,
        cover_reach_m=11.0,
        notes=("the bow is the pointed end; the bay's mouth is under it",),
    )


def missing() -> str:
    """Why the hull cannot be built here, or an empty string."""
    return source.missing()


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the Stormfalcon into ``ctx.out_dir``."""
    return cap.build(spec(), ctx)


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "LENGTH_M", "PIECES", "SECTIONS", "SHIP_CLASS", "build", "missing", "modules", "spec"]
