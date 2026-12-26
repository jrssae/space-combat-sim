"""``ea_explorer`` (6 103 m): the Earth Alliance Explorer-class exploration vessel, on the capital framework (``core/capital.py``;
docs/assets-capital/ships/ea_explorer.md).

The hull is ``parts/ea_explorer_hull.py``: a fan model's own faces (under Git LFS in ``assets/source/ea_explorer``) with the show's middle, a
toothed wheel that turns round the truss and two pairs of vanes behind it. The paint's patterns and the lights are
``parts/ea_explorer_marks.py``'s, how it shines ``parts/ea_explorer_finish.py``'s. It is unarmed: 24 Starfuries, 12 in each of the two octagonal
bays under its bow to port, are its defense.

The drive is reaction: two main nozzles and six outer ones astern. They are dark; the game lights them by the thrust.

Sections: the bow with its open hall (bow), the dome (bridge), the two bays (hangar), the corner tanks each side (fuel), the arc panels each
side (panels), the truss with the ship's lines (truss), the wheel (wheel, a piece that turns), its collar and the vanes (vanes), the stern block
(reactor) and the engines each side.

Options: ``spacing``, ``cover_spacing``, ``atlas_px``, ``detail_px`` (``core/capital.build``).
"""

from __future__ import annotations

import dataclasses
import functools

from ..core import capital as cap
from ..core import collision as col
from ..core import far_levels, far_mesh
from ..core.context import AssetOutputs, BuildContext
from ..parts import capital as cp
from ..parts import ea_explorer_finish as finish
from ..parts import ea_explorer_hull as hull
from ..parts import ea_explorer_marks as marks
from ..parts import ea_explorer_middle as middle
from ..parts import ea_explorer_source as source
from ..styles.ea_explorer import LIGHTS, ea_explorer, trims

ASSET_ID = "ea_explorer"
GENERATOR_VERSION = 1
SHIP_CLASS = "dreadnought"
LENGTH_M = hull.LENGTH_M
ATLAS_PX, WHEEL_PX = 4096, 2048
WHEEL_SPIN_RAD_S = 0.05  # a tenth of a g at the rim, a turn in two minutes: at 760 m across it moves as fast as the Omega's arms do
BLAST_J = {"reactor": 5.0e6 * 9000.0, "fuel": 5.0e6 * 1500.0}  # 5e6 J a point of D0
SECTIONS = (
    cap.Section("bow", "structure", 0.18),
    cap.Section("bridge", "bridge", 0.05),
    cap.Section("hangar", "hangar", 0.07),
    cap.Section("fuel_r", "fuel", 0.05, BLAST_J["fuel"]),  # and its port twin, as the panels and the engines have
    cap.Section("panels_r", "structure", 0.05),
    cap.Section("truss", "structure", 0.14),
    cap.Section("wheel", "habitat", 0.10, piece="wheel"),
    cap.Section("vanes", "structure", 0.05),
    cap.Section("reactor", "reactor", 0.11, BLAST_J["reactor"]),
    cap.Section("engine_r", "engine", 0.05),
)
# Its own jump point opens a ship's length ahead of the bow.
JUMP_POINT = cap.JumpPoint(ahead_m=LENGTH_M)
BRIDGE = (0.0, 246.0, 330.0)  # over the front of the dome
# The hull's render sections (authored z): cut across the open truss, clear of its posts, where only tubes, longerons and braces cross.
HULL_SLICES = ("bow", "truss_fore", "middle", "truss_aft", "stern")
HULL_SLICE_Z = (1860.0, 2950.0, 3660.0, 5250.0)
PIECES = (
    cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX, slices=HULL_SLICES, slice_z=HULL_SLICE_Z, high_quality_color=True, walls_inside=True),
    cap.PieceSpec("wheel", WHEEL_PX, middle.WHEEL_AT, (0.0, 0.0, 1.0), WHEEL_SPIN_RAD_S),
)
# The one far mesh other hulls have would take over 48 km off, about as far as the camera draws: this one's stand nearer. A pixel is 17 m wide
# where the first takes over and 33 m where the last does.
# The hull is some eight hundred plain closed parts round an open truss: thinned as they are they keep its outline, which a skin does not.
FAR_LEVELS = (far_levels.FarLevel(lengths=2.2, triangles=16_000, cells=600, suffix="mid"), far_levels.FarLevel(lengths=4.2))
FAR_CARE = far_mesh.FarCare(own_shells=True)
COLLISION = col.Budget(max_shapes=64, max_excess_m=6.0)
COVER_TOLERANCE_M, COVER_REACH_M, COVER_SPACING_M = 6.0, 50.0, 12.0  # the reach: the nozzles' deep cones and the shoulders behind the hall are filled in


def _points(key: str) -> list[cp.Hardpoint]:
    return marks.points_on(LIGHTS)(key)


@functools.lru_cache(maxsize=1)
def _drawn() -> tuple[cp.Module, ...]:
    """The modules, drawn once in a process."""
    style = ea_explorer().style
    return (*hull.modules(style, _points), *marks.lamps(style))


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
        style=ea_explorer(),
        bridge=cap.Pose(BRIDGE),
        pieces=PIECES,
        jump_point=JUMP_POINT,
        collision=COLLISION,
        far_levels=FAR_LEVELS,
        far_care=FAR_CARE,
        cover_tolerance_m=COVER_TOLERANCE_M,
        cover_reach_m=COVER_REACH_M,
        notes=("the bow is the end with the dome and the open hall; its two octagonal bays are to port, its two round tubes to starboard",),
        markings=(*marks.markings(trims(), LIGHTS), *finish.finishes()),
    )


def missing() -> str:
    """Why the hull cannot be built here, or an empty string."""
    return source.missing()


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the Explorer into ``ctx.out_dir``."""
    return cap.build(spec(), dataclasses.replace(ctx, options={"cover_spacing": COVER_SPACING_M, **ctx.options}))


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "HULL_SLICES", "HULL_SLICE_Z", "LENGTH_M", "PIECES", "SECTIONS", "SHIP_CLASS", "build", "missing", "modules", "spec"]
