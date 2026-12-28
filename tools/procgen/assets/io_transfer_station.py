"""``io_transfer_station`` (400 m across its ring): the transfer station near the moon Io, on the capital framework (``core/capital.py``;
docs/assets-capital/ships/io_transfer_station.md).

A ring with forty openings turns once in 66 seconds round a still middle: two pairs of hoops, a tube with a cross-shaped mouth and a docking bay behind it,
and a rounded back with its machinery in the open. The shape's measurements are a fan model's (under Git LFS in ``assets/source/io_transfer_station``),
everything is drawn here (``parts/io_station_*.py``).

It is moored and unarmed: it has no engines, and the game holds it in its place (``src/capital/mooring.gd``).

Sections: the ring's four quarters, each with its spoke and thrusters (``ring_1`` to ``ring_4``, one turning piece), the middle's front half, the control
room on it, the docking bay, the rear half with the dome, and the reactor.

Options: ``spacing``, ``cover_spacing``, ``atlas_px``, ``detail_px`` (``core/capital.build``).
"""

from __future__ import annotations

import dataclasses
import functools
import math
from pathlib import Path

from ..core import capital as cap
from ..core import collision as col
from ..core import far_levels
from ..core.context import AssetOutputs, BuildContext
from ..core.manifest import validate_manifest, write_manifest
from ..parts import capital as cp
from ..parts import io_station_back as back
from ..parts import io_station_bay as bay
from ..parts import io_station_door as door
from ..parts import io_station_far as far
from ..parts import io_station_hub as hub
from ..parts import io_station_ring as ring
from ..styles.io_transfer_station import io_transfer_station

ASSET_ID = "io_transfer_station"
GENERATOR_VERSION = 1
SHIP_CLASS = "capital"
ATLAS_PX = 4096
RING_M = 2.0 * ring.RIM_R
TURN_S = 66.0  # the ring's turn
SPIN_RAD_S = -2.0 * math.pi / TURN_S  # counterclockwise to one who looks into the mouth
RING_PIECE = "ring"
BLAST_J = 5.0e6 * 4000.0  # 5e6 J a point of D0
SECTIONS = (
    *(cap.Section(ring.section_name(k), "habitat", 0.11, piece=RING_PIECE) for k in range(ring.QUARTERS)),
    cap.Section("hub_fore", "structure", 0.12),
    cap.Section("control", "bridge", 0.06),
    cap.Section("bay", "hangar", 0.16),
    cap.Section("hub_aft", "structure", 0.12),
    cap.Section("reactor", "reactor", 0.10, BLAST_J),
)
BRIDGE = (0.0, hub.OUTER[1] + 9.0, -hub.OUTER_Z + 0.5)  # in the control room's window, over the mouth
PIECES = (cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX), cap.PieceSpec(RING_PIECE, ATLAS_PX, (0.0, 0.0, 0.0), (0.0, 0.0, 1.0), SPIN_RAD_S, band_shrink=2))
COLLISION = col.Budget(max_shapes=100, max_excess_m=2.5)  # hoops and walls in sectors, the open tube and the hall: a merge would shut them
# The station is more than twice as wide as it is long, and the swap is counted in lengths.
FAR_LEVELS = (far_levels.FarLevel(lengths=18.0),)
COVER_TOLERANCE_M, COVER_REACH_M = 2.5, 6.0  # rails, pipes and lips stand this far off the shapes


@functools.lru_cache(maxsize=1)
def _drawn() -> tuple[cp.Module, ...]:
    """The modules, drawn once in a process."""
    style = io_transfer_station().style
    return tuple(m for part in (ring, hub, bay, back) for m in part.modules(style))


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
        style=io_transfer_station(),
        bridge=cap.Pose(BRIDGE),
        pieces=PIECES,
        collision=COLLISION,
        cover_tolerance_m=COVER_TOLERANCE_M,
        cover_reach_m=COVER_REACH_M,
        notes=("a station: moored, unarmed, without engines", "the bay has its lanes and berths; the game's data keeps docking there switched off"),
        indoors={cap.HULL_PIECE: bay.indoors},
        far_care=far.CARE,
        far_levels=FAR_LEVELS,
        mass_off_axis=True,
        origin=(0.0, 0.0),
    )


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the station into ``ctx.out_dir``, the leaves of its bay's door beside it."""
    outputs = cap.build(spec(), ctx)
    files = door.add_door(Path(ctx.out_dir), outputs.manifest, ctx.seed, min(door.ATLAS_PX, int(ctx.option("atlas_px", ATLAS_PX))))
    validate_manifest(outputs.manifest)
    write_manifest(ctx.out_dir, outputs.manifest)
    return dataclasses.replace(outputs, files=(*outputs.files, *files))


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "PIECES", "RING_M", "RING_PIECE", "SECTIONS", "SHIP_CLASS", "SPIN_RAD_S", "TURN_S", "build", "modules", "spec"]
