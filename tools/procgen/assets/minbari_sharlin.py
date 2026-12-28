"""``minbari_sharlin`` (1 600 m): the Minbari Sharlin-class warcruiser, on the capital framework (``core/capital.py``;
docs/assets-capital/ships/minbari_sharlin.md).

The hull is ``parts/minbari_sharlin_hull.py``: a fan model's own faces (under Git LFS in ``assets/source/minbari_sharlin``). Its rings,
bands and windows are ``parts/minbari_sharlin_paint.py``'s, its beams' seats ``parts/minbari_sharlin_guns.py``'s:

* 6 main beams, 13 small ones and a place for a tractor beam, all on bulbs that do not turn: each beam swings within its arc;
* one docking bay, its hexagonal mouth in the bow plate between the four small prongs, for the ship's Nials and every visitor, with a door
  of leaves (``parts/minbari_sharlin_door.py``).

The drive is gravitic: no nozzle, no thrust to see and no glow from it anywhere, the lobes' open stern ends included. Its three places
(``hull.DRIVE``) only say where the push comes from.

Sections: bow (its plate and the stalks round it), which takes the fire of a ship it fights bow-on, bridge (the dish and its neck, over
the bow), core and reactor (the fore and the aft half of the lobes), the docking bay, tail, dorsal fin, and a ventral fin, a side
vane and an aft vane each side.

Options: ``spacing``, ``atlas_px``, ``detail_px``, ``far_mesh`` (``core/capital.build``).
"""

from __future__ import annotations

import dataclasses
import functools
import json
from pathlib import Path

from ..core import capital as cap
from ..core import collision as col
from ..core import far_backing
from ..core import far_mesh
from ..core import wire_mesh
from ..core.context import AssetOutputs, BuildContext
from ..core.manifest import validate_manifest, write_manifest
from ..core.textures import Marking
from ..parts import capital as cp
from ..parts import minbari_sharlin_door as door
from ..parts import minbari_sharlin_guns as guns
from ..parts import minbari_sharlin_halls as halls
from ..parts import minbari_sharlin_hull as hull
from ..parts import minbari_sharlin_paint as paint
from ..parts import minbari_sharlin_source as source
from ..parts import minbari_sharlin_wire as wire
from ..styles.centauri import _lin
from ..styles.minbari_sharlin import WINDOW, WINDOW_GLOW, WINDOW_STRENGTH, minbari_sharlin, paints

ASSET_ID = "minbari_sharlin"
GENERATOR_VERSION = 1
SHIP_CLASS = "capital"
LENGTH_M = source.LENGTH_M
ATLAS_PX = 4096
DOOR = "triangle"  # of ``door.DESIGNS``
FAR_CARE = far_mesh.FarCare(hold_tips=True, by_area=True, prepare=far_backing.with_backs)  # else the blades end in stumps and the windows run into white patches
BLAST_J = 5.0e6 * 4500.0  # the reactor's: 5e6 J a point of D0
SECTIONS = (
    cap.Section("bow", "structure", 0.14),
    cap.Section("bridge", "bridge", 0.06),
    cap.Section("core", "structure", 0.22),
    cap.Section("reactor", "reactor", 0.18, BLAST_J),
    cap.Section("tail", "engine", 0.05),
    cap.Section("dorsal", "structure", 0.07),
    cap.Section("bay", "hangar", 0.12),
    cap.Section("ventral_r", "structure", 0.04),
    cap.Section("side_vane_r", "structure", 0.02),
    cap.Section("aft_vane_r", "engine", 0.02),
)
# Its own jump point opens this far ahead of the foremost stalk.
JUMP_POINT = cap.JumpPoint(ahead_m=1500.0)
CHASE_ANCHOR = (0.0, 1800.0, 3600.0)  # high enough to see a target dead ahead over the dorsal fin's tip, and far enough back for the whole ship
BRIDGE = (0.0, -190.0, 272.0)  # before the bow plate's window field, under the stalks
# Cut clear of every window field (z 566 to 790) and of the docking bay's hall (it ends at 482): ahead of both, and astern of the lobes' ends (1 015).
HULL_SLICES = ("fore", "midship", "stern")
HULL_SLICE_Z = (558.0, 1052.0)
PIECES = (cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX, slices=HULL_SLICES, slice_z=HULL_SLICE_Z, walls_inside=True, backs=True),)
COLLISION = col.Budget(max_shapes=96, max_excess_m=6.0)  # the ribs, one by one, and the webs between them
COVER_TOLERANCE_M, COVER_REACH_M = 4.0, 16.0


def _points(key: str) -> list[cp.Hardpoint]:
    """Every hardpoint a module carries: its beams, the drive's push and the docking bay's mouth."""
    return [*guns.points_on(key), *hull.drive_points(key), *(halls.points() if key == "hall" else ())]


@functools.lru_cache(maxsize=1)
def _drawn() -> tuple[cp.Module, ...]:
    """The modules, drawn once in a process."""
    return tuple(hull.modules(minbari_sharlin().style, _points))


def modules() -> list[cp.Module]:
    """Every module in its place and section."""
    return list(_drawn())


def markings() -> tuple[tuple[str, Marking], ...]:
    """Every coat of paint over the base, and the faint light round the windows."""
    laid = paints()
    out = []
    for key, region in hull.regions().items():
        out += paint.on_part(region.part, laid, key)
    out += [(key, Marking.glow(key, _lin(WINDOW), WINDOW_GLOW * WINDOW_STRENGTH, paint.window_glow(key))) for key in paint.panes()]
    return tuple(out)


def spec() -> cap.CapitalSpec:
    return cap.CapitalSpec(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=_drawn(),
        sections=SECTIONS,
        style=minbari_sharlin(),
        bridge=cap.Pose(BRIDGE),
        pieces=PIECES,
        jump_point=JUMP_POINT,
        collision=COLLISION,
        cover_tolerance_m=COVER_TOLERANCE_M,
        cover_reach_m=COVER_REACH_M,
        notes=("every beam leaves a bulb that does not turn: `arc_deg` is half the cone the hull leaves clear",
               "the seat named `tractor` is where a tractor beam goes; nothing uses it yet",
               "the drive shows no thrust and no light"),
        markings=markings(),
    )  # fmt: skip


def missing() -> str:
    """Why the hull cannot be built here, or an empty string."""
    return source.missing()


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the Sharlin into ``ctx.out_dir``. Its far mesh asks for more than the framework's (``FAR_CARE``), so it is made here.
    The HUD's wireframe has a mesh of its own."""
    outputs = cap.build(spec(), dataclasses.replace(ctx, options={**ctx.options, "far_mesh": False}))
    hardpoints = Path(ctx.out_dir) / cap.HARDPOINTS_NAME
    data = json.loads(hardpoints.read_text(encoding="utf-8"))
    data["chase_anchor"]["position"] = list(CHASE_ANCHOR)
    hardpoints.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8", newline="\n")
    files = wire_mesh.add_wire(Path(ctx.out_dir), outputs.manifest, cap.HULL_PIECE, *wire.mesh())
    if ctx.option("far_mesh", True):
        files += far_mesh.add_far_meshes(ctx.out_dir, outputs.manifest, SHIP_CLASS, care=FAR_CARE)
    files += door.add_door(Path(ctx.out_dir), outputs.manifest, ctx.seed, DOOR)
    validate_manifest(outputs.manifest)
    write_manifest(ctx.out_dir, outputs.manifest)
    return dataclasses.replace(outputs, files=(*outputs.files, *files))


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "HULL_SLICES", "HULL_SLICE_Z", "LENGTH_M", "PIECES", "SECTIONS", "SHIP_CLASS", "build", "markings", "missing", "modules", "spec"]
