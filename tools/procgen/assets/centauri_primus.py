"""``centauri_primus`` (1 670 m): the Centauri Primus-class battlecruiser, on the capital framework (``core/capital.py``;
docs/assets-capital/ships/centauri_primus.md), and the two twin turrets that turn on it, ``centauri_primus_big_turret`` and
``centauri_primus_small_turret``.

The hull is ``parts/centauri_primus_hull.py``: a fan model's own faces (under Git LFS in ``assets/source/centauri_primus``) without the
mass driver it carries. The emblems, windows and lights are ``parts/centauri_primus_marks.py``'s, the turrets
``parts/centauri_primus_guns.py``'s:

* 4 big twin turrets, two over and two under the shoulders, and 4 small ones, two over and two under the forward arms. Each turns all the
  way round and tilts below level as well: the mount's ``rig`` names the turret's model and its ``arc`` says how far it goes;
* 1 docking bay facing the bow between the prongs, with two berths for visitors, which come and go by themselves.

The drive is gravimetric: four engines astern, no side or retro nozzles.

Sections: bridge (the forward arms and the crown behind them), bay (the docking bay between the prongs), core (the body), reactor (the
stern), and a prong, a wing and an engine pair each side.

Options: ``spacing``, ``atlas_px``, ``detail_px`` (``core/capital.build``) and the turrets' ``model_atlas_px``.
"""

from __future__ import annotations

import dataclasses
import functools
from pathlib import Path

from ..core import capital as cap
from ..core import collision as col
from ..core import wire_mesh
from ..core.context import AssetOutputs, BuildContext
from ..core.manifest import write_manifest
from ..core.textured_mesh import import_sidecar
from ..parts import capital as cp
from ..parts import capital_gun_rigs as rigs
from ..parts import centauri_primus_guns as guns
from ..parts import centauri_primus_hull as hull
from ..parts import centauri_primus_marks as marks
from ..parts import centauri_primus_source as source
from ..parts import centauri_primus_wire as wire
from ..styles.centauri_primus import COAT, LIGHTS, centauri_primus, trims, turret_style

ASSET_ID = "centauri_primus"
GENERATOR_VERSION = 1
SHIP_CLASS = "capital"
LENGTH_M = hull.LENGTH_M
ATLAS_PX = 4096
FINE_MAPS = ("albedo", "emissive")  # the maps imported with the better compression, twice the size
BLAST_J = 5.0e6 * 4500.0  # the reactor's: 5e6 J a point of D0
SECTIONS = (
    cap.Section("bridge", "bridge", 0.10),
    cap.Section("bay", "hangar", 0.08),
    cap.Section("core", "structure", 0.28),
    cap.Section("reactor", "reactor", 0.18, BLAST_J),
    cap.Section("prong_r", "structure", 0.05),
    cap.Section("wing_r", "structure", 0.07),
    cap.Section("engine_r", "engine", 0.06),
)
# Its own jump point opens this far ahead of the prongs' tips.
JUMP_POINT = cap.JumpPoint(ahead_m=1500.0)
BRIDGE = (0.0, 48.0, 700.0)  # over the crown, looking out between the prongs


# The hull's render sections, so the far end of a 1.7 km hull draws coarse and what is out of view is culled: cut behind the emblems and
# the forward arms, between the big turrets' pads and the tail fins, and astern of the engines; never through the bay or a mark.
HULL_SLICES = ("fore", "midship", "stern", "spike")
HULL_SLICE_Z = (787.0, 960.0, 1262.0)
PIECES = (cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX, slices=HULL_SLICES, slice_z=HULL_SLICE_Z, walls_inside=True, backs=True),)
COLLISION = col.Budget(max_shapes=64, max_excess_m=2.5)
COVER_TOLERANCE_M, COVER_REACH_M = 1.5, 9.0


def _points(key: str) -> list[cp.Hardpoint]:
    """Every hardpoint a module of the hull carries: its lights and engines, its turrets, and the docking bay."""
    return [*marks.points_on(LIGHTS)(key), *guns.points_on(key), *(hull.bay_points(LIGHTS.bay[0]) if key == "bay" else ())]


@functools.lru_cache(maxsize=1)
def _drawn() -> tuple[cp.Module, ...]:
    """The modules, drawn once in a process."""
    return tuple(hull.modules(centauri_primus().style, _points, marks.panes(LIGHTS.windows)))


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
        style=centauri_primus(),
        bridge=cap.Pose(BRIDGE),
        pieces=PIECES,
        jump_point=JUMP_POINT,
        collision=COLLISION,
        cover_tolerance_m=COVER_TOLERANCE_M,
        cover_reach_m=COVER_REACH_M,
        notes=("the turrets are the models their mounts' `rig` names; the hull holds only the pads they stand on",
               "the docking bay's berths stand side by side: `berth_across_m` says how far to starboard of its middle"),
        markings=marks.markings(trims(), LIGHTS),
    )  # fmt: skip


def missing() -> str:
    """Why the hull cannot be built here, or an empty string."""
    return source.missing()


def finish(out: AssetOutputs, ctx: BuildContext, asset_id: str) -> AssetOutputs:
    """What the framework's build of a Primus leaves to do. Its color and glow maps take the better compression: the usual one turns dark
    grays pink and green block by block. The HUD's wireframe has a mesh of its own."""
    manifest = out.manifest
    wired = wire_mesh.add_wire(Path(ctx.out_dir), manifest, cap.HULL_PIECE, *wire.mesh())
    write_manifest(Path(ctx.out_dir), manifest)
    fine = {f"{asset_id}_{key}{low}.png.import": key for key in FINE_MAPS for low in ("", "_low")} | {f"{asset_id}_detail_albedo.png.import": "albedo"}
    for path in out.files:
        if path.name in fine:
            path.write_text(import_sidecar(fine[path.name], high_quality=True), encoding="utf-8", newline="\n")
    return dataclasses.replace(out, files=(*out.files, *wired))


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the Primus into ``ctx.out_dir``."""
    return finish(cap.build(spec(), ctx), ctx, ASSET_ID)


def _build_turret(ctx: BuildContext, kind: str) -> AssetOutputs:
    style = turret_style()
    return rigs.write_rig(ctx, guns.rig(kind, style), style, COAT, guns.shapes(kind))


def build_big_turret(ctx: BuildContext) -> AssetOutputs:
    """Generate the big twin turret into ``ctx.out_dir``."""
    return _build_turret(ctx, guns.BIG)


def build_small_turret(ctx: BuildContext) -> AssetOutputs:
    """Generate the small twin turret into ``ctx.out_dir``."""
    return _build_turret(ctx, guns.SMALL)


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "HULL_SLICES", "HULL_SLICE_Z", "LENGTH_M", "PIECES", "SECTIONS", "SHIP_CLASS", "build", "build_big_turret", "build_small_turret", "finish", "missing", "modules", "spec"]
