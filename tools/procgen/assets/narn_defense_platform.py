"""``narn_defense_platform`` (100 m over its crescent): the Narn defense platform, on the capital framework (``core/capital.py``;
docs/assets-capital/ships/narn_defense_platform.md), and ``narn_defense_platform_guns``, the gun house with the crescent that turns on it.

It is automated: no crew, no escape pods. It holds a post in space (``src/capital/capital_post.gd``) on a gravitic drive without nozzles.

Sections: the body with the reactor, the foot with the fuel, and the gun mount, where all that turns is hit.

Options: ``spacing``, ``cover_spacing``, ``atlas_px``, ``detail_px`` (``core/capital.build``).
"""

from __future__ import annotations

import functools

from ..core import capital as cap
from ..core import collision as col
from ..core import far_levels
from ..core.context import AssetOutputs, BuildContext
from ..parts import capital as cp
from ..parts import capital_gun_rigs as rigs
from ..parts import narn_platform_guns as guns
from ..parts import narn_platform_hull as hull
from ..styles.narn_platform import COAT, gun_style, narn_platform

ASSET_ID, GUNS_ID = "narn_defense_platform", guns.RIG_ID
GENERATOR_VERSION = 1
SHIP_CLASS = "cruiser"
ATLAS_PX = 2048
SPAN_M = 100.0  # over the crescent
BLAST_J = 5.0e6 * 90.0  # the reactor's: 5e6 J a point of its blast's damage, so small a hull's being the least there is (`blasts.scaling`)
SECTIONS = (cap.Section("mount", "bridge", 0.36), cap.Section("foot", "fuel", 0.24, 0.3 * BLAST_J), cap.Section("body", "reactor", 0.40, BLAST_J))
BRIDGE = tuple(float(v) for v in hull.place((0.62, -0.25, 0.10)))  # low over the deck under the barrels, looking ahead
PIECES = (cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX, high_quality_color=True),)
COLLISION = col.Budget(max_shapes=24, max_excess_m=2.0)
COVER_TOLERANCE_M, COVER_REACH_M = 1.5, 6.0
FAR_LEVELS = (far_levels.FarLevel(lengths=12.0, triangles=1500, cells=110), far_levels.FarLevel(lengths=40.0, triangles=400, cells=50, suffix="far2"))


def _points(key: str) -> list[cp.Hardpoint]:
    """Every hardpoint a module carries: the gun house on the post, and the weapons on it."""
    return guns.points() if key == "post" else []


@functools.lru_cache(maxsize=1)
def _drawn() -> tuple[cp.Module, ...]:
    """The modules, drawn once in a process."""
    return tuple(hull.modules(narn_platform().style, _points))


def modules() -> list[cp.Module]:
    """Every module in its section."""
    return list(_drawn())


def spec() -> cap.CapitalSpec:
    return cap.CapitalSpec(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=_drawn(),
        sections=SECTIONS,
        style=narn_platform(),
        bridge=cap.Pose(BRIDGE),
        pieces=PIECES,
        collision=COLLISION,
        cover_tolerance_m=COVER_TOLERANCE_M,
        cover_reach_m=COVER_REACH_M,
        notes=("automated: no crew and no escape pods", "the gun house on the post is the model the hardpoint `guns` names; the hull holds only its place"),
        far_levels=FAR_LEVELS,
        origin=(0.0, 0.0),
    )


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the platform into ``ctx.out_dir``."""
    return cap.build(spec(), ctx)


def build_guns(ctx: BuildContext) -> AssetOutputs:
    """Generate the turning gun house into ``ctx.out_dir``."""
    style = gun_style()
    return rigs.write_rig(ctx, guns.rig(style), style, COAT, guns.shapes())


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "GUNS_ID", "PIECES", "SECTIONS", "SHIP_CLASS", "SPAN_M", "build", "build_guns", "modules", "spec"]
