"""``isa_whitestar`` (268 m): the Interstellar Alliance's White Star-class cruiser, on the capital framework (``core/capital.py``;
docs/assets-capital/ships/isa_whitestar.md).

The hull is ``parts/isa_whitestar_hull.py``: a fan model's own faces (under Git LFS in ``assets/source/isa_whitestar``), painted by
``parts/isa_whitestar_paint.py``. The door of its tail is part of it while shut, the model's own skin in one piece on the ``door`` surfaces; the
plates that slide away are a second model beside the hull's (``parts/isa_whitestar_door.py``), drawn in its place while the door is not shut.

* five guns, all fixed ahead: a neutron laser in the mouth, a neutron cannon in each bow recess, a fusion cannon in each wing pod;
* a bay in the tail for two Nials, one behind the other, its door the tail's own skin;
* a gravity drive with three nozzles, one in each pod and one in the belly, painted dark: the game draws their light;
* the bare metal of the guns and the machinery on the ``lamps`` surface, which here holds no light: so the hexagons and the sheen stay on the skin;
* a docking collar in the belly, not drawn while it is in: its sleeves are a third model (``parts/isa_whitestar_collar.py``);
* wing lights that never go out.

Options: ``spacing``, ``atlas_px``, ``detail_px``, ``far_mesh`` (``core/capital.build``).
"""

from __future__ import annotations

import dataclasses
import functools
from pathlib import Path

from ..core import capital as cap
from ..core import collision as col
from ..core.context import AssetOutputs, BuildContext
from ..core.manifest import validate_manifest, write_manifest
from ..core.textured_mesh import DOOR_SURFACE, LAMP_SURFACE
from ..core.textures import Marking
from ..parts import capital as cp
from ..parts import isa_whitestar_collar as collar
from ..parts import isa_whitestar_door as door
from ..parts import isa_whitestar_far as far
from ..parts import isa_whitestar_hull as hull
from ..parts import isa_whitestar_paint as paint
from ..parts import isa_whitestar_source as source
from ..styles import isa_whitestar as look

ASSET_ID = "isa_whitestar"
GENERATOR_VERSION = 1
SHIP_CLASS = "cruiser"
LENGTH_M = source.LENGTH_M
ATLAS_PX = 4096
BLAST_J = 5.0e6 * 700.0
SECTIONS = (
    cap.Section("bridge", "bridge", 0.10),
    cap.Section("bow", "structure", 0.18),
    cap.Section("core", "structure", 0.14),
    cap.Section("reactor", "reactor", 0.16, BLAST_J),
    cap.Section("bay", "hangar", 0.10),
    cap.Section("wing_r", "structure", 0.06),
    cap.Section("pod_r", "engine", 0.06),
    cap.Section("fin_r", "structure", 0.04),
)
JUMP_POINT = cap.JumpPoint(ahead_m=650.0)
BRIDGE = (0.0, 20.9, 83.4)  # at the canopy's panes
PIECES = (cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX),)
COLLISION = col.Budget(max_shapes=64, max_excess_m=4.0)
LIT_BY = ("spine", "wing_upper", "wing_lower")  # the parts the lights round the wing opening shine on
BARE_METAL = (LAMP_SURFACE, f"{DOOR_SURFACE}_{LAMP_SURFACE}")  # the surfaces of the machinery and the guns, apart from the skin's


@functools.lru_cache(maxsize=1)
def _drawn() -> tuple[cp.Module, ...]:
    return tuple(hull.modules(look.white_star().style))


def markings() -> tuple[tuple[str, Marking], ...]:
    """Every coat of paint over the base."""
    masks, laid, out = paint.Masks(), look.paints(), []
    for key, region in hull.regions().items():
        if region.part not in hull.UNPAINTED:
            worn = paint.coats(hull.PAINTED_AS.get(region.part, key), masks, laid, look.STRENGTH, region.part in hull.MACHINES)
            out += [(key, dataclasses.replace(m, part=key)) for m in worn]
            if region.part in LIT_BY:
                out += [(key, paint.spill(key, line, look.wing_light(), look.SPILL_STRENGTH)) for line in hull.light_lines()]
    return tuple(out)


def spec() -> cap.CapitalSpec:
    return cap.CapitalSpec(
        asset_id=ASSET_ID, generator_version=GENERATOR_VERSION, ship_class=SHIP_CLASS, modules=_drawn(), sections=SECTIONS, style=look.white_star(),
        bridge=cap.Pose(BRIDGE), pieces=PIECES, jump_point=JUMP_POINT, collision=COLLISION, cover_tolerance_m=2.0, cover_reach_m=6.0,
        notes=("every gun is fixed ahead", "the `lamps` surface is the bare metal of the guns and the machinery", "the `door` surfaces are the shut door; its plates are in the hardpoints' `doors`"), markings=markings(),
    )  # fmt: skip


def missing() -> str:
    """Why the hull cannot be built here, or an empty string."""
    return source.missing()


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the White Star into ``ctx.out_dir``."""
    outputs = cap.build(spec(), dataclasses.replace(ctx, options={**ctx.options, "far_mesh": False}))
    for piece in outputs.manifest["pieces"].values():
        for surface in piece["mesh"]["surfaces"]:
            if surface["name"] in BARE_METAL:  # the hexagons and the sheen are the skin's alone
                surface.pop("world_detail", None)
                surface.pop("sheen", None)
    files = door.add_door(Path(ctx.out_dir), outputs.manifest, ctx.seed, min(door.ATLAS_PX, int(ctx.option("atlas_px", door.ATLAS_PX))))
    files += collar.add_collar(Path(ctx.out_dir), outputs.manifest, ctx.seed, min(collar.ATLAS_PX, int(ctx.option("atlas_px", collar.ATLAS_PX))))
    if ctx.option("far_mesh", True):
        files += far.add_far_mesh(Path(ctx.out_dir), outputs.manifest, SHIP_CLASS)
    validate_manifest(outputs.manifest)
    write_manifest(Path(ctx.out_dir), outputs.manifest)
    return dataclasses.replace(outputs, files=(*outputs.files, *files))


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "LENGTH_M", "PIECES", "SECTIONS", "SHIP_CLASS", "build", "markings", "missing", "spec"]
