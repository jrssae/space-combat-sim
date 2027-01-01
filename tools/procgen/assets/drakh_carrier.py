"""``drakh_carrier`` (7 000 m): the Drakh carrier, on the capital framework (``core/capital.py``;
docs/assets-capital/ships/drakh_carrier.md).

The hull is ``parts/drakh_carrier_hull.py``: a fan model's rough shape ("Badhaircut55", CC BY-NC-SA, under Git LFS in
``assets/source/drakh_carrier``) rounded to the pictures' curves, with what the model lacks and the ship needs (Q264):

* one great beam from a mouth in the snout, between the horns (the bow is the end with the horns);
* six pods that turn and fire beams, each from two barrels, two on the head and four at the stern;
* forty shallow recesses in the belly, a raider hanging in each; they drop clear to launch;
* a gravity drive: the arms' inner faces glow teal, faintly at rest; no nozzle and no plume.

The paint is ``parts/drakh_carrier_paint.py``'s over ``styles/drakh_carrier.py``'s colors.

Sections: bow (the head with horns, snout, fang and mast), belly (the raiders'), stern (the middle hull astern of the
shoulders, the reactor) and an arm each side (the drive).

Options: ``drive`` (``full``, the default, or ``rest``: how bright the drive's light is baked, for the look sheets; the game dims
the full light to the thrust) and ``core/capital.build``'s (``spacing``, ``atlas_px``, ``detail_px``, ``far_mesh``).
"""

from __future__ import annotations

import dataclasses
import functools
import json
from pathlib import Path

import numpy as np

from ..core import capital as cap
from ..core import collision as col
from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Material
from ..core.textures import Marking
from ..parts import capital as cp
from ..parts import capital_gun_rigs as rigs
from ..parts import drakh_carrier_body as source
from ..parts import drakh_carrier_guns as guns
from ..parts import drakh_carrier_hull as hull
from ..parts import drakh_carrier_paint as paint
from ..styles import drakh_carrier as look

ASSET_ID = "drakh_carrier"
GENERATOR_VERSION = 2
SHIP_CLASS = "dreadnought"
LENGTH_M = hull.LENGTH_M
ATLAS_PX = 4096
BLAST_J = 5.0e6 * 9000.0  # the reactor's: 5e6 J a point of D0
SECTIONS = (
    cap.Section("bow", "bridge", 0.26),
    cap.Section("belly", "hangar", 0.30),
    cap.Section("stern", "reactor", 0.20, BLAST_J),
    cap.Section("arm_r", "engine", 0.12),  # and its port twin, arm_l
)
# It opens its own jump point (Q67), this far ahead of the horns' tips.
JUMP_POINT = cap.JumpPoint(ahead_m=9000.0)
CHASE_ANCHOR = (0.0, 3600.0, 12500.0)  # above and behind, far enough for the whole ship
BRIDGE = (0.0, 260.0, 1300.0)  # in the head, under the mast; it has no bridge view (Q253)
# Cut between the rows of recesses and clear of the pods, the fang and the ribs.
HULL_SLICES = ("head", "belly", "shoulders", "stern")
HULL_SLICE_Z = (2380.0, 4000.0, 5500.0)
PIECES = (cap.PieceSpec(cap.HULL_PIECE, ATLAS_PX, slices=HULL_SLICES, slice_z=HULL_SLICE_Z),)
COLLISION = col.Budget(max_shapes=96, max_hull_points=32, max_excess_m=60.0)
COVER_TOLERANCE_M, COVER_REACH_M = 45.0, 120.0
COVER_SPACING_M = 12.0
NOTES = ("the gun pods are the models their mounts' `rig` names; the hull holds the necks they stand on",
         "cradles[]: a raider hangs under each (`hangs`), nose to the bow and `tilt_deg` down, and leaves straight down",
         "engines[]: the drive's two places on the arms' inner faces; it has no nozzle and draws no plume")


@functools.lru_cache(maxsize=1)
def _drawn() -> tuple[cp.Module, ...]:
    """The modules, drawn once in a process."""
    s = look.drakh_carrier().style
    return tuple(_driven(m, s.material("drive")) if m.name.startswith("arm_") else m for m in hull.modules(s.material("hull"), s.material("hull_dark")))


def _driven(arm: cp.Module, drive: Material) -> cp.Module:
    """An arm with every face that holds the drive's light in the ``drive`` material, which the game dims with the thrust."""
    mesh = arm.part.mesh
    corners = mesh.vertices[mesh.faces]
    normals = np.cross(corners[:, 1] - corners[:, 0], corners[:, 2] - corners[:, 0])
    normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-12)
    smooth = mesh.vertex_normal[mesh.faces] if mesh.vertex_normal is not None else np.repeat(normals[:, None], 3, axis=1)
    # A face is lit when its middle or any corner is, by its own or the skin's smooth direction.
    places = np.concatenate([corners, corners.mean(axis=1, keepdims=True), corners], axis=1)
    ways = np.concatenate([smooth, normals[:, None], np.repeat(normals[:, None], 3, axis=1)], axis=1)
    lit = (paint.drive_faces(places.reshape(-1, 3), ways.reshape(-1, 3)).reshape(len(corners), -1) > 0.0).any(axis=1)
    painted = dataclasses.replace(mesh, face_material=np.where(lit, len(mesh.materials), mesh.face_material), materials=(*mesh.materials, drive))
    return dataclasses.replace(arm, part=dataclasses.replace(arm.part, mesh=painted))


def modules() -> list[cp.Module]:
    """Every module in its place and section (center modules and the starboard one of each pair)."""
    return list(_drawn())


def markings(drive: float = look.DRIVE_FULL) -> tuple[tuple[str, Marking], ...]:
    """Every coat of paint over the base, every light and the skin's uneven gloss, on every module."""
    colors, lights = look.paints(), look.lights(drive)

    def laid(strength: float, cover: paint.Cover) -> paint.Cover:
        return lambda p, n: strength * cover(p, n)

    out = []
    for module in cp.with_twins(_drawn()):
        name = module.name
        fitting = not module.part.mesh.materials[0].name.endswith("_skin")
        for role, strength, cover in paint.COATS:
            if fitting and role not in ("cloud", "band", "band_core"):
                continue
            out.append((name, Marking.paint(name, colors[role], laid(strength, cover), placed=True)))
        if not fitting:
            out += [(name, Marking.glow(name, *lights[role], cover)) for role, cover in paint.GLOWS]
            out += [(name, Marking.finish(name, look.FINISH[role], cover, placed=True)) for role, cover in paint.FINISHES]
    return tuple(out)


def spec(drive: float = look.DRIVE_FULL) -> cap.CapitalSpec:
    return cap.CapitalSpec(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        ship_class=SHIP_CLASS,
        modules=_drawn(),
        sections=SECTIONS,
        style=look.drakh_carrier(),
        bridge=cap.Pose(BRIDGE),
        pieces=PIECES,
        jump_point=JUMP_POINT,
        collision=COLLISION,
        cover_tolerance_m=COVER_TOLERANCE_M,
        cover_reach_m=COVER_REACH_M,
        notes=NOTES,
        markings=markings(drive),
    )


def missing() -> str:
    """Why the hull cannot be built here, or an empty string."""
    return source.missing()


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the carrier into ``ctx.out_dir``."""
    drive = look.DRIVE_REST if ctx.option("drive", "full") == "rest" else look.DRIVE_FULL
    # The skin has millions of samples: the collision's cover is measured on one every COVER_SPACING_M.
    outputs = cap.build(spec(drive), dataclasses.replace(ctx, options={"cover_spacing": COVER_SPACING_M, **ctx.options}))
    path = Path(ctx.out_dir) / cap.HARDPOINTS_NAME
    data = json.loads(path.read_text(encoding="utf-8"))
    data["chase_anchor"]["position"] = list(CHASE_ANCHOR)
    path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8", newline="\n")
    return outputs


def _build_pod(ctx: BuildContext, name: str) -> AssetOutputs:
    style = look.pod_style()
    return rigs.write_rig(ctx, guns.rig(name, style), style, look.POD_COAT, guns.shapes(name))


def build_pod_bow(ctx: BuildContext) -> AssetOutputs:
    """Generate the bow pods' model into ``ctx.out_dir``."""
    return _build_pod(ctx, "bow")


def build_pod_stern_upper(ctx: BuildContext) -> AssetOutputs:
    """Generate the upper stern pods' model into ``ctx.out_dir``."""
    return _build_pod(ctx, "stern_upper")


def build_pod_stern_lower(ctx: BuildContext) -> AssetOutputs:
    """Generate the lower stern pods' model into ``ctx.out_dir``."""
    return _build_pod(ctx, "stern_lower")


__all__ = ["ASSET_ID", "GENERATOR_VERSION", "HULL_SLICES", "HULL_SLICE_Z", "LENGTH_M", "PIECES", "SECTIONS", "SHIP_CLASS", "build", "build_pod_bow", "build_pod_stern_lower",
           "build_pod_stern_upper", "markings", "missing",
           "modules", "spec"]
