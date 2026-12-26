"""``drazi_sunhawk`` (350 m): the Drazi Sunhawk on the capital framework (``core/capital.py``; docs/assets-capital/ships/drazi_sunhawk.md).
A cruiser by its budget class.

The structure is ``parts/drazi_sunhawk_hull.py``: the source model's own faces ("badhaircut55", CC BY-NC-SA, under Git LFS in
``assets/source/drazi_sunhawk``), closed and thinned, with its sections, collision, weapons and drive. The paint is
``styles/drazi_sunhawk.py`` and ``parts/drazi_sunhawk_marks.py``. The built asset keeps the model's license (docs/third-party.md,
"Reference-derived data").

What the ship is, as decided (Q237, Q251 to Q253):

* the three fuselage barrels fire together as the main beam, the four gun-pod barrels fire plasma, the twelve waist racks missiles;
* the stern bulb is its gravity drive (``drive`` material); the six pod nozzles are maneuvering jets (``cp.JET``), which add no thrust;
* no bay, no cradle, no jump point of its own, no bridge view.

Options: ``full_maps`` (every map at the atlas's size and none in the better compression: 66.7 MB in place of 53.3), and ``spacing``,
``atlas_px``, ``detail_px`` (``core/capital.build``).
"""

from __future__ import annotations

import dataclasses
import functools

from ..core import capital as cap
from ..core import collision as col
from ..core.context import AssetOutputs, BuildContext
from ..parts import capital as cp
from ..parts import drazi_sunhawk_hull as hull
from ..parts import drazi_sunhawk_marks as paint
from ..parts import drazi_sunhawk_source as source
from ..styles.drazi_sunhawk import LIGHTS, drazi_sunhawk, marks, red

ASSET_ID = "drazi_sunhawk"
GENERATOR_VERSION = 1
SHIP_CLASS = "cruiser"
LENGTH_M = hull.LENGTH_M
ATLAS_PX = 4096

REACTOR_BLAST_J, MAGAZINE_BLAST_J = 5.0e6 * 400.0, 5.0e6 * 200.0  # docs/assets-capital.md, "Sections, mounts and blasts"
SECTIONS = (
    cap.Section("nose", "structure", 0.16),
    cap.Section("bridge", "bridge", 0.08),
    cap.Section("waist", "magazine", 0.14, MAGAZINE_BLAST_J),
    cap.Section("after", "reactor", 0.18, REACTOR_BLAST_J),
    cap.Section("stern", "engine", 0.16),
    cap.Section("pod_low", "structure", 0.06),
    cap.Section("pod_r", "structure", 0.04),  # and its port twin, pod_l; so the next two
    cap.Section("wing_r", "structure", 0.03),
    cap.Section("gun_pod_r", "structure", 0.04),
)
BUDGET = col.Budget(max_shapes=64, max_hull_points=28)
BRIDGE = (0.0, 24.0 * hull.UNIT, 36.0 * hull.UNIT)  # over the canopy: the game's stand-in for a bridge camera; the ship has no bridge view



def hull_piece(full_maps: bool = False) -> cap.PieceSpec:
    """The hull of either cruiser. Its shape is all in its faces, so its normal map is all but empty and goes at half size, as the crease
    band's distances do; what that saves pays for a color map without the usual compression's blotches. ``full_maps``: every map at the atlas's
    size in the usual compression, over the class's budget."""
    whole = cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX, walls_inside=True)
    return whole if full_maps else dataclasses.replace(whole, normal_shrink=2, band_shrink=2, fine_color=True)


@functools.lru_cache(maxsize=1)
def _drawn() -> tuple[cp.Module, ...]:
    """The modules, drawn once in a process: the build and whoever asks for them share one set."""
    return tuple(hull.modules(drazi_sunhawk().style))


def modules() -> list[cp.Module]:
    """Every module in its place and section (the middle ones and the starboard one of each pair)."""
    return list(_drawn())


def spec(full_maps: bool = False) -> cap.CapitalSpec:
    return cap.CapitalSpec(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=_drawn(),
        sections=SECTIONS,
        style=drazi_sunhawk(),
        bridge=cap.Pose(BRIDGE),
        pieces=(hull_piece(full_maps),),
        collision=BUDGET,
        markings=paint.markings(marks(), red(), LIGHTS, hull.UNIT),
        cover_tolerance_m=2.0,
        cover_reach_m=10.0,
    )


def missing() -> str:
    """Why the asset cannot be built here, or an empty string."""
    return source.missing()


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the ship into ``ctx.out_dir``."""
    return cap.build(spec(bool(ctx.option("full_maps", False))), ctx)


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "LENGTH_M", "SECTIONS", "SHIP_CLASS", "build", "hull_piece", "missing", "modules", "spec"]
