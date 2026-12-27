"""``centauri_blockade_platform`` (100 m over its gun pods): the Centauri blockade platform, on the capital framework (``core/capital.py``;
docs/assets-capital/ships/centauri_blockade_platform.md), and ``centauri_blockade_platform_ring``, the ring with its four guns that turns
round its cap.

It is automated: no crew, no escape pods. It holds a post in space (``src/capital/capital_post.gd``) on a gravitic drive without nozzles.

Sections: the cap (its command center), the stern with the tanks, and the body with the reactor.

Options: ``spacing``, ``cover_spacing``, ``atlas_px``, ``detail_px`` (``core/capital.build``).
"""

from __future__ import annotations

import functools

from ..core import capital as cap
from ..core import collision as col
from ..core import far_levels
from ..core.context import AssetOutputs, BuildContext
from ..parts import capital as cp
from ..parts import capital_fittings as fittings
from ..parts import capital_gun_rigs as rigs
from ..parts import centauri_platform_guns as guns
from ..parts import centauri_platform_hull as hull
from ..parts.centauri_platform_solids import RING_M, place
from ..styles.centauri import _lin
from ..styles.centauri_platform import COAT, centauri_platform, gun_style, markings

ASSET_ID, RING_ID = "centauri_blockade_platform", guns.RIG_ID
GENERATOR_VERSION = 1
SHIP_CLASS = "cruiser"
ATLAS_PX = 2048
SPAN_M = 100.0  # over the gun pods
BLAST_J = 5.0e6 * 90.0  # the reactor's: 5e6 J a point of its blast's damage, so small a hull's being the least there is (`blasts.scaling`)
SECTIONS = (cap.Section("cap", "bridge", 0.36), cap.Section("stern", "fuel", 0.24, 0.3 * BLAST_J), cap.Section("body", "reactor", 0.40, BLAST_J))
BRIDGE = tuple(float(v) for v in place((0.72, 0.0, 0.30)))  # over the lit panel on the dome, looking ahead
PIECES = (cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX, high_quality_color=True),)
COLLISION = col.Budget(max_shapes=24, max_excess_m=2.0)
COVER_TOLERANCE_M, COVER_REACH_M = 1.5, 6.0
FAR_LEVELS = (far_levels.FarLevel(lengths=12.0, triangles=3000, cells=130), far_levels.FarLevel(lengths=40.0, triangles=600, cells=60, suffix="far2"))
TIP_WHITE = _lin(0xF2F0FF)


def _points(key: str) -> list[cp.Hardpoint]:
    """Every hardpoint a module carries: the guns' mount on the cap, and the light on the aerial's tip."""
    if key == "cap":
        return guns.points()
    if key == "bridge":
        return [fittings.tip_light("aerial", place(hull.ANTENNA_TOP), (0.0, 1.0, 0.0), TIP_WHITE, 1.2, 0.3, blink=True)]
    return []


@functools.lru_cache(maxsize=1)
def _drawn() -> tuple[cp.Module, ...]:
    """The modules, drawn once in a process."""
    return tuple(hull.modules(centauri_platform().style, _points))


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
        style=centauri_platform(),
        bridge=cap.Pose(BRIDGE),
        pieces=PIECES,
        collision=COLLISION,
        cover_tolerance_m=COVER_TOLERANCE_M,
        cover_reach_m=COVER_REACH_M,
        notes=("automated: no crew and no escape pods", "the guns on the turning ring are the model their mount's `rig` names; the hull holds only the seat"),
        markings=markings(),
        far_levels=FAR_LEVELS,
        origin=(round(-0.45 * RING_M, 2), 0.0),
    )


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the platform into ``ctx.out_dir``."""
    return cap.build(spec(), ctx)


def build_ring(ctx: BuildContext) -> AssetOutputs:
    """Generate the turning ring with its guns into ``ctx.out_dir``."""
    style = gun_style()
    return rigs.write_rig(ctx, guns.rig(style), style, COAT, guns.shapes())


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "PIECES", "RING_ID", "SECTIONS", "SHIP_CLASS", "SPAN_M", "build", "build_ring", "modules", "spec"]
