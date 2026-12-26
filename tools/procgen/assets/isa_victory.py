"""``isa_victory`` (2 990 m): the Interstellar Alliance's Victory-class destroyer, on the capital framework (``core/capital.py``;
docs/assets-capital/ships/isa_victory.md), and the turret that stands on it fifteen times, ``isa_victory_turret``.

The hull is ``parts/isa_victory_hull.py``: a fan model's own faces (under Git LFS in ``assets/source/isa_victory``), thinned. Its coats
and windows are ``parts/isa_victory_paint.py``'s, its guns ``parts/isa_victory_guns.py``'s:

* 4 green beams locked ahead in the forward pod and 4 looking back from the stern plate;
* the big gun's places: the three wing-tip pods' noses and the forward pod's middle barrel;
* 15 turrets, folded until a fight, each with a beam between two interceptor barrels;
* 1 hangar in the blade under the neck, ``parts/isa_victory_bay.py``'s, with a deck before it and a door of two leaves
  (``parts/isa_victory_door.py``), lined with frames, lamps and places for its fighters (``parts/isa_victory_fittings.py``).

The drive is gravitic: a blue-white light on each wing-tip pod's aft face, which the game draws; the maps are dark there.

Sections: bow (the forward pod), neck, bay (the ventral blade's fore part: the deck and the hangar), spine (the rest of the blade and the
dorsal housing), core (the lower hull, the reactor), stern, bridge (the disc), upper body, belly (the ventral pod), and the upper wing and the
two lower ones, each with its pod.

Options: ``spacing``, ``atlas_px``, ``detail_px``, ``far_mesh`` (``core/capital.build``) and the turret's ``model_atlas_px``.
"""

from __future__ import annotations

import dataclasses
import functools
import json
from pathlib import Path

from ..core import capital as cap
from ..core import collision as col
from ..core import far_mesh
from ..core.context import AssetOutputs, BuildContext
from ..core.manifest import validate_manifest, write_manifest
from ..core.textures import Marking
from ..parts import capital as cp
from ..parts import capital_gun_rigs as rigs
from ..parts import isa_victory_bay as bay
from ..parts import isa_victory_door as door
from ..parts import isa_victory_far as far
from ..parts import isa_victory_fittings as fittings
from ..parts import isa_victory_guns as guns
from ..parts import isa_victory_hull as hull
from ..parts import isa_victory_paint as paint
from ..parts import isa_victory_source as source
from ..styles.centauri import _lin
from ..styles.isa_victory import COAT, EDGE, EDGE_STRENGTH, WINDOW, WINDOW_GLOW, WINDOW_STRENGTH, isa_victory, paints, turret_style

ASSET_ID = "isa_victory"
GENERATOR_VERSION = 1
SHIP_CLASS = "dreadnought"
LENGTH_M = source.LENGTH_M
ATLAS_PX = 4096
FAR_CARE = far_mesh.FarCare(hold_tips=True, by_area=True, prepare=far.with_closed_pod)
BLAST_J = 5.0e6 * 9000.0  # the reactor's: 5e6 J a point of D0
SECTIONS = (
    cap.Section("bow", "structure", 0.12),
    cap.Section("neck", "structure", 0.08),
    cap.Section("bay", "hangar", 0.05),
    cap.Section("spine", "structure", 0.04),
    cap.Section("core", "reactor", 0.18, BLAST_J),
    cap.Section("stern", "structure", 0.08),
    cap.Section("bridge", "bridge", 0.05),
    cap.Section("upper_body", "structure", 0.10),
    cap.Section("belly", "structure", 0.05),
    cap.Section("wing_top", "structure", 0.05),
    cap.Section("pod_top", "engine", 0.05),
    cap.Section("wing_r", "structure", 0.04),
    cap.Section("pod_r", "engine", 0.035),
)
JUMP_POINT = cap.JumpPoint(ahead_m=3500.0)  # its own jump point opens this far ahead of the forward pod's nose
CHASE_ANCHOR = (0.0, 1500.0, 4900.0)  # high enough to see a target dead ahead over the upper wing's pod
BRIDGE = (0.0, -24.0, 1846.0)  # the disc's front
# Cut between the forward pod and the neck, ahead of the housing and ahead of the wings: clear of every window, turret and beam.
HULL_SLICES = ("fore", "neck", "midship", "stern")
HULL_SLICE_Z = (716.0, 1330.0, 1850.0)
PIECES = (cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX, slices=HULL_SLICES, slice_z=HULL_SLICE_Z, high_quality_color=True, backs=True),)
COLLISION = col.Budget(max_shapes=32, max_excess_m=9.0)
COVER_TOLERANCE_M, COVER_REACH_M = 9.0, 30.0


def _points(key: str) -> list[cp.Hardpoint]:
    """Every hardpoint a module carries: its guns, its drive and the hangar with its door."""
    return [*guns.points_on(key), *hull.engine_points(key), *(bay.points() if key == "bay_hall" else ())]


@functools.lru_cache(maxsize=1)
def _drawn() -> tuple[cp.Module, ...]:
    """The modules, drawn once in a process."""
    return tuple(hull.modules(isa_victory().style, _points))


def modules() -> list[cp.Module]:
    """Every module in its place and section."""
    return list(_drawn())


def markings() -> tuple[tuple[str, Marking], ...]:
    """Every coat of paint over the base, the light in the wings' leading edges and the faint light round the windows."""
    laid, out = paints(), []
    for key in hull.regions():
        out += paint.on_module(key, laid)
        if key.startswith("wing") and hull.FITTINGS not in key:
            out.append((key, Marking.glow(key, _lin(EDGE), EDGE_STRENGTH, paint.leading_edge)))
    out += [(key, Marking.glow(key, _lin(WINDOW), WINDOW_GLOW * WINDOW_STRENGTH, paint.window_glow(key))) for key in paint.panes()]
    return tuple(out)


def spec() -> cap.CapitalSpec:
    return cap.CapitalSpec(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=_drawn(),
        sections=SECTIONS,
        style=isa_victory(),
        bridge=cap.Pose(BRIDGE),
        pieces=PIECES,
        jump_point=JUMP_POINT,
        collision=COLLISION,
        cover_tolerance_m=COVER_TOLERANCE_M,
        cover_reach_m=COVER_REACH_M,
        notes=("the turrets are the model their mounts' `rig` names: they lie folded until a fight, and the arcs and collision are for the raised gun",
               "the seats `big_gun_pod_*` are where the big gun's arcs leave, `meet` the way from each to where they meet ahead of its barrel",
               "a turret's first barrel is a beam's (`beam_turret_*`), the other two are interceptors"),
        markings=markings(),
        indoors={cap.HULL_PIECE: bay.indoors},
        mass_off_axis=True,
    )  # fmt: skip


def missing() -> str:
    """Why the hull cannot be built here, or an empty string."""
    return source.missing()


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the Victory into ``ctx.out_dir``. Its far mesh asks for more than the framework's (``FAR_CARE``), so it is made here."""
    outputs = cap.build(spec(), dataclasses.replace(ctx, options={**ctx.options, "far_mesh": False}))
    hardpoints = Path(ctx.out_dir) / cap.HARDPOINTS_NAME
    data = json.loads(hardpoints.read_text(encoding="utf-8"))
    data["chase_anchor"]["position"] = list(CHASE_ANCHOR)
    hardpoints.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8", newline="\n")
    files = door.add_door(Path(ctx.out_dir), outputs.manifest, ctx.seed, min(door.ATLAS_PX, int(ctx.option("atlas_px", door.ATLAS_PX))))
    files += fittings.add_fittings(Path(ctx.out_dir), outputs.manifest, ctx.seed, min(fittings.ATLAS_PX, int(ctx.option("atlas_px", fittings.ATLAS_PX))))
    files += far_mesh.add_far_meshes(ctx.out_dir, outputs.manifest, SHIP_CLASS, care=FAR_CARE) if ctx.option("far_mesh", True) else ()
    validate_manifest(outputs.manifest)
    write_manifest(ctx.out_dir, outputs.manifest)
    return dataclasses.replace(outputs, files=(*outputs.files, *files))


def build_turret(ctx: BuildContext) -> AssetOutputs:
    """Generate the folding turret into ``ctx.out_dir``."""
    style = turret_style()
    return rigs.write_rig(ctx, guns.rig(style), style, COAT, guns.shapes())


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "HULL_SLICES", "HULL_SLICE_Z", "LENGTH_M", "PIECES", "SECTIONS", "SHIP_CLASS", "build", "build_turret", "markings", "missing", "modules", "spec"]
