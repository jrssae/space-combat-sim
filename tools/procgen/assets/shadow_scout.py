"""``shadow_scout``: the Shadows' scout, 200 m from its feelers to its limbs' knees, on the capital framework (``core/capital.py``;
docs/assets-capital/ships/shadow_scout.md).

The hull is the source model's own shell, rounded (``parts/shadow_scout_hull.py``), its skin the battlecrab's
(``styles/shadow_craft.py``):

* one gun, ``bolt_head``: small rapid bolts from the cleft in the head, up to 60 degrees off the bow;
* no engine, no plume, no light, no bay and no jump point: the ship is gravitic and leaves by fading (the skin's ``phase``);
* it never breaks into hulks: the sections are for damage only, and the ``body`` takes the whole ship with it.

Options: ``core/capital.build``'s (``spacing``, ``atlas_px``, ``detail_px``, ``far_mesh``).
"""

from __future__ import annotations

import functools

from ..core import capital as cap
from ..core import collision as col
from ..core import far_mesh
from ..core.context import AssetOutputs, BuildContext
from ..parts import capital as cp
from ..parts import shadow_scout_hull as hull
from ..styles import shadow_craft as look

ASSET_ID = "shadow_scout"
GENERATOR_VERSION = 1
SHIP_CLASS = "cruiser"
ATLAS_PX = 2048  # the atlas holds one black and the bake's shading: the pattern is the shader's
BODY_BLAST_J = 5.0e6 * 1000.0  # the battlecrab's blast, less by its share of the hull points
NOTES = ("surfaces[].shadow_skin: lengths in the authored frame; the material adds the piece's origin (skin_origin)",)
SECTIONS = (
    cap.Section("head", "bridge", 0.20),
    cap.Section("body", "reactor", 0.36, BODY_BLAST_J),
    cap.Section("upper_r", "structure", 0.11),  # and its port twin, upper_l; so the lower ones
    cap.Section("lower_r", "structure", 0.11),
)
BRIDGE = (0.0, 6.0, 60.0)  # over the head; no view is drawn from it


def missing() -> str:
    """Why the asset cannot be built here, or an empty string."""
    return hull.missing()


@functools.lru_cache(maxsize=1)
def modules() -> tuple[cp.Module, ...]:
    """Every module in its place and section (the middle ones and the starboard one of each pair)."""
    return tuple(hull.modules(look.scout_style().style.material("hull")))


def spec() -> cap.CapitalSpec:
    return cap.CapitalSpec(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=modules(),
        sections=SECTIONS,
        style=look.scout_style(),
        bridge=cap.Pose(BRIDGE),
        pieces=(cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX),),
        collision=col.Budget(max_shapes=40, max_hull_points=32, max_excess_m=2.0),
        cover_tolerance_m=1.0,
        cover_reach_m=3.0,
        notes=NOTES,
        far_care=far_mesh.FarCare(smooth=True),
    )


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the scout into ``ctx.out_dir``."""
    return cap.build(spec(), ctx)


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "SECTIONS", "SHIP_CLASS", "build", "missing", "modules", "spec"]
