"""``narn_gquan`` (1 200 m): the Narn G'Quan-class heavy cruiser, on the capital framework (``core/capital.py``;
docs/assets-capital/ships/narn_gquan.md).

The hull is ``parts/narn_gquan_hull.py``: a fan model's own faces (under Git LFS in ``assets/source/narn_gquan``). The paint's pattern and the
lights are ``parts/narn_gquan_marks.py``'s, the guns ``parts/narn_gquan_guns.py``'s:

* 2 heavy lasers in the bow tubes and 2 particle cannons in the wingtip pods, locked straight ahead;
* 2 energy mine throwers, the upper cell racks in the bow trench;
* 2 fighter halls, one over the other between the lasers' tubes, 12 Frazi in each.

The drive is reaction: three engines astern, no side or retro nozzles. Their nozzles are dark; the game lights them by the thrust.

Sections: the bow's halls and pipes (bow), a prong each side with its laser's tube (prow), the bow trench's machinery with the mines
(magazine), the hull amidships (core), the two pods over and under it (bridge), the arms with the wingtip pods (arm), the stern's quarters
with their wings (quarter), the stern trench (reactor), and the three engines.

Options: ``spacing``, ``atlas_px``, ``detail_px`` (``core/capital.build``).
"""

from __future__ import annotations

import functools
from pathlib import Path

from ..core import capital as cap
from ..core import collision as col
from ..core.context import AssetOutputs, BuildContext
from ..core.far_mesh import FarCare
from ..core.manifest import write_manifest
from ..parts import capital as cp
from ..parts import narn_gquan_far as far
from ..parts import narn_gquan_guns as guns
from ..parts import narn_gquan_hull as hull
from ..parts import narn_gquan_marks as marks
from ..parts import narn_gquan_source as source
from ..styles.narn_gquan import LIGHTS, narn_gquan, trims

ASSET_ID = "narn_gquan"
GENERATOR_VERSION = 1
SHIP_CLASS = "capital"
LENGTH_M = hull.LENGTH_M
ATLAS_PX = 4096
BLAST_J = {"reactor": 5.0e6 * 4500.0, "magazine": 5.0e6 * 1200.0}  # 5e6 J a point of D0
SECTIONS = (
    cap.Section("bow", "hangar", 0.08),
    cap.Section("magazine", "magazine", 0.08, BLAST_J["magazine"]),
    cap.Section("core", "structure", 0.20),
    cap.Section("bridge", "bridge", 0.08),
    cap.Section("reactor", "reactor", 0.11, BLAST_J["reactor"]),
    cap.Section("engine_top", "engine", 0.03),
    cap.Section("engine_r", "engine", 0.03),
    cap.Section("prow_r", "structure", 0.08),
    cap.Section("arm_r", "structure", 0.05),
    cap.Section("quarter_r", "structure", 0.05),
)
# Its own jump point opens this far ahead of the bow; its mouth is the ship's size rule.
JUMP_POINT = cap.JumpPoint(ahead_m=1500.0)
BRIDGE = (0.0, 84.0, 440.0)  # over the front of the upper pod
# The hull's render sections, cut behind the halls, between the core and the stern trench's bulkhead, and ahead of the nozzles' ribs. The
# cuts cross thin arms and pipes, so the walls that hide the joints are held inside the hull.
HULL_SLICES = ("bow", "midship", "quarter", "stern")
HULL_SLICE_Z = (320.0, 620.0, 866.0)
PIECES = (cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX, slices=HULL_SLICES, slice_z=HULL_SLICE_Z, high_quality_color=True, walls_inside=True),)
COLLISION = col.Budget(max_shapes=64, max_excess_m=2.5)
COVER_TOLERANCE_M, COVER_REACH_M = 1.5, 11.0


def _points(key: str) -> list[cp.Hardpoint]:
    """Every hardpoint a module of the hull carries: its lights and engines, its weapons, and the two halls."""
    return [*marks.points_on(LIGHTS)(key), *guns.points_on(key), *(hull.bay_points(LIGHTS.bay[0]) if key == "halls" else ())]


@functools.lru_cache(maxsize=1)
def _drawn() -> tuple[cp.Module, ...]:
    """The modules, drawn once in a process."""
    return tuple(hull.modules(narn_gquan().style, _points, marks.panes()))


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
        style=narn_gquan(),
        bridge=cap.Pose(BRIDGE),
        pieces=PIECES,
        jump_point=JUMP_POINT,
        collision=COLLISION,
        cover_tolerance_m=COVER_TOLERANCE_M,
        cover_reach_m=COVER_REACH_M,
        notes=("the bow is the forked end; the two halls' mouths face ahead between the lasers' tubes",),
        markings=marks.markings(trims(), LIGHTS),
        far_care=FarCare(prepare=far.prepare(HULL_SLICE_Z)),
    )


def missing() -> str:
    """Why the hull cannot be built here, or an empty string."""
    return source.missing()


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the G'Quan into ``ctx.out_dir``."""
    outputs = cap.build(spec(), ctx)
    if ctx.option("far_mesh", True):
        far.matte(Path(ctx.out_dir), outputs.manifest["pieces"][cap.HULL_PIECE]["mesh"])
        write_manifest(Path(ctx.out_dir), outputs.manifest)
    return outputs


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "HULL_SLICES", "HULL_SLICE_Z", "LENGTH_M", "PIECES", "SECTIONS", "SHIP_CLASS", "build", "missing", "modules", "spec"]
