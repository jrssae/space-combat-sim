"""``narn_jastat`` (2 000 m across): the Narn Jastat station, five blades round an open ring, on the capital framework (``core/capital.py``;
docs/assets-capital/ships/narn_jastat.md).

The hull is ``parts/narn_jastat_hull.py``: a fan model's blade (under Git LFS in ``assets/source/narn_jastat``) placed five times round a hub
turned from its outlines. The paint and the lights are ``parts/narn_jastat_marks.py``'s, the machinery's baked red light
``parts/narn_jastat_light.py``'s.

It never moves and has no drive. Sections: the crown and the mast (hub, the bridge), the body under it (core, the reactor), the ring, and a
blade each with the link to the next one.

Options: ``spacing``, ``atlas_px``, ``detail_px`` (``core/capital.build``).
"""

from __future__ import annotations

import functools

from ..core import capital as cap
from ..core import collision as col
from ..core.context import AssetOutputs, BuildContext
from ..core.far_mesh import FarCare
from ..parts import capital as cp
from ..parts import capital_gun_rigs as rigs
from ..parts import narn_jastat_guns as guns
from ..parts import narn_jastat_hull as hull
from ..parts import narn_jastat_marks as marks
from ..parts import narn_jastat_source as source
from ..styles import narn_station
from ..styles.narn_jastat import LIGHTS, narn_jastat, trims

ASSET_ID = "narn_jastat"
GENERATOR_VERSION = 1
SHIP_CLASS = "capital"
SPAN_M = hull.SPAN_M
ATLAS_PX = 4096
BLAST_J = 5.0e6 * 6000.0  # the reactor's; 5e6 J a point of D0
SECTIONS = (
    cap.Section("hub", "bridge", 0.10),
    cap.Section("core", "reactor", 0.14, BLAST_J),
    cap.Section("ring", "structure", 0.21),
    *(cap.Section(name, "structure", 0.11) for name in hull.BLADES),
)
BRIDGE = (0.0, 76.0, -55.0)  # over the crown's forward edge
# The hull's render sections, cut across the blades: the blade ahead, the hub with the two beside it, and the two astern.
HULL_SLICES = ("ahead", "hub", "aft", "astern")
HULL_SLICE_Z = (-340.0, 190.0, 520.0)
PIECES = (cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX, slices=HULL_SLICES, slice_z=HULL_SLICE_Z, high_quality_color=True, walls_inside=True),)
COLLISION = col.Budget(max_shapes=64, max_excess_m=3.0)
COVER_TOLERANCE_M, COVER_REACH_M = 3.0, 28.0  # the reach: inside the crown, where the mast's shape meets the crown's


@functools.lru_cache(maxsize=1)
def _drawn() -> tuple[cp.Module, ...]:
    """The modules, drawn once in a process."""
    return tuple(hull.modules(narn_jastat().style, marks.points_on(narn_station.nav_light, narn_station.beacon)))


def modules() -> list[cp.Module]:
    """Every module in its place and section."""
    return list(_drawn())


def spec() -> cap.CapitalSpec:
    return cap.CapitalSpec(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=_drawn(),
        sections=SECTIONS,
        style=narn_jastat(),
        bridge=cap.Pose(BRIDGE),
        pieces=PIECES,
        collision=COLLISION,
        cover_tolerance_m=COVER_TOLERANCE_M,
        cover_reach_m=COVER_REACH_M,
        notes=("five blades alike round the hub's axis; the first points ahead", "the hull holds only the rings its ten gun mounts stand on"),
        markings=marks.markings(trims(), LIGHTS),
        far_care=FarCare(),
        origin=(0.0, 0.0),
    )


def build_turret(ctx: BuildContext) -> AssetOutputs:
    """Generate the blades' small gun mount into ``ctx.out_dir``."""
    look = narn_jastat()
    return rigs.write_rig(ctx, guns.rig(look.style), look.style, look.surface["coat"], guns.shapes())


def missing() -> str:
    """Why the station cannot be built here, or an empty string."""
    return source.missing()


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the Jastat into ``ctx.out_dir``."""
    return cap.build(spec(), ctx)


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "HULL_SLICES", "HULL_SLICE_Z", "PIECES", "SECTIONS", "SHIP_CLASS", "SPAN_M", "build", "build_turret", "missing", "modules", "spec"]
