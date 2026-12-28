"""``narn_jadul`` (3,100 m from arm tip to arm tip): the Narn Jadul station, on the capital framework (``core/capital.py``;
docs/assets-capital/ships/narn_jadul.md), and ``narn_jadul_turret``, the gun on its pods.

Three alike arms round a domed middle, a city of upright slabs hanging under them. The outline, the deck's sections and the middle's profiles are a fan
model's (under Git LFS in ``assets/source/narn_jadul``); the finer shapes are drawn here (``parts/narn_jadul_arm.py``, ``narn_jadul_middle.py``).
Either side of each arm's end carries a gun pod (``narn_jadul_guns.py``): two heavy lasers and two turrets of twin particle cannons.

It is moored: it has no engines, and the game holds it in its place (``src/capital/mooring.gd``).

Sections: the dome (bridge), the collar with the saucer and the lit corners under it (collar), the core (reactor) and the keel under it, and on each arm the
deck's inner and outer half, the outer one with the guns, and the city's inner and outer half.

Options: ``spacing``, ``cover_spacing``, ``atlas_px``, ``detail_px`` (``core/capital.build``).
"""

from __future__ import annotations

import dataclasses
import functools

from ..core import capital as cap
from ..core import collision as col
from ..core import far_levels
from ..core.context import AssetOutputs, BuildContext
from ..parts import capital as cp
from ..parts import capital_gun_rigs as rigs
from ..parts import narn_jadul_far as far
from ..parts import narn_jadul_guns as guns
from ..parts import narn_jadul_hull as hull
from ..parts import narn_jadul_marks as marks
from ..styles.narn_jadul import narn_jadul

ASSET_ID = "narn_jadul"
GENERATOR_VERSION = 1
SHIP_CLASS = "capital"
ATLAS_PX = 4096
SPAN_M = 3100.0  # from one arm's tip to another's
BLAST_J = 5.0e6 * 9000.0  # 5e6 J a point of D0
MIDDLE = (cap.Section("dome", "bridge", 0.07), cap.Section("collar", "habitat", 0.10), cap.Section("core", "reactor", 0.09, BLAST_J), cap.Section("keel", "structure", 0.08))
ARM = (("deck_in", "structure", 0.05), ("deck_out", "structure", 0.07), ("city_in", "habitat", 0.05), ("city_out", "habitat", 0.05))
SECTIONS = (*MIDDLE, *(cap.Section(f"{name}_{hull.section_word(letter)}", kind, share) for letter in hull.ARMS for name, kind, share in ARM))
BRIDGE = (0.0, 262.0, -40.0)  # over the dome's crown, looking along the first arm
# The render sections, cut across z: the first arm's outer half, its inner half, the middle, and what lies astern on the other two arms.
HULL_SLICES = ("ahead", "fore", "middle", "aft")
HULL_SLICE_Z = (-893.0, -331.5, 331.5)
PIECES = (cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX, slices=HULL_SLICES, slice_z=HULL_SLICE_Z, high_quality_color=True, walls_inside=True),)
COLLISION = col.Budget(max_shapes=96)  # the parts' own hulls, as they are: a merge would bridge the open air between slabs
# The far mesh takes over at 13.6 km, cut on a grid coarser than the standard one: the station is as wide as it is long and very deep.
FAR_LEVELS = (far_levels.FarLevel(lengths=5.0, triangles=6000, cells=240),)
COVER_TOLERANCE_M, COVER_REACH_M, COVER_SPACING_M = 12.0, 45.0, 12.0  # the skin is 50 square km: its cover is measured on one sample every so far


@functools.lru_cache(maxsize=1)
def _drawn() -> tuple[cp.Module, ...]:
    """The modules, drawn once in a process."""
    return tuple(hull.modules(narn_jadul().style, marks.points_on))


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
        style=narn_jadul(),
        bridge=cap.Pose(BRIDGE),
        pieces=PIECES,
        collision=COLLISION,
        cover_tolerance_m=COVER_TOLERANCE_M,
        cover_reach_m=COVER_REACH_M,
        notes=("a station: moored, without engines", "the turrets are the model their mounts' `rig` names; the hull holds only the seats they stand on"),
        far_care=far.care(HULL_SLICE_Z),
        far_levels=FAR_LEVELS,
        mass_off_axis=True,
        origin=(0.0, 0.0),
        shells=hull.shells,
    )


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the station into ``ctx.out_dir``."""
    return cap.build(spec(), dataclasses.replace(ctx, options={"cover_spacing": COVER_SPACING_M, **ctx.options}))


def build_turret(ctx: BuildContext) -> AssetOutputs:
    """Generate the pods' turret into ``ctx.out_dir``."""
    look = narn_jadul()
    return rigs.write_rig(ctx, guns.rig(look.style), look.style, look.surface["coat"], guns.shapes())


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "HULL_SLICES", "HULL_SLICE_Z", "PIECES", "SECTIONS", "SHIP_CLASS", "SPAN_M", "build", "build_turret", "modules", "spec"]
