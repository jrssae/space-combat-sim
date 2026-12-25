"""``shadow_fighter``: the Shadows' fighter, 40 m from snout to spine tips (docs/assets-fighters/ships/shadow_fighter.md).

Composition only: the hull is the source model's own shell, rounded (``parts/shadow_fighter_hull.py``), its skin the battlecrab's
at the fighter's scale (``styles/shadow_craft.py``), and every output comes from the faction fighters' shared writer.

* one gun, ``muzzle_snout``: a glowing ball that forms just ahead of the snout's rim;
* no nozzle and no plume: the ship is gravitic, and its drive gives no light at all;
* no running lights, no canopy: the pilot looks out through the skin (the ``inside_*`` numbers of the skin).

Authored frame: x starboard, y up (0 in the middle of the box), z aft from the snout's rim. Option: ``spacing`` (m, the surface
samples'), ``atlas_px``, ``texel_m``, ``occlusion``, ``far_mesh``.
"""

from __future__ import annotations

from typing import Any

import numpy as np

from ..core.context import AssetOutputs, BuildContext
from ..core.far_mesh import FarCare
from ..core.geometry import Mesh
from ..core.manifest import write_manifest
from ..core.sampling import sample_mesh
from ..core.textured_mesh import TexturedPart, phase_steps
from ..parts import shadow_fighter_hull as hull
from ..styles import shadow_craft as look
from .faction_fighter import FighterFiles, collision_entries, mass_properties, rounded, write_fighter
from .starfury_aurora import Placed, centre

ASSET_ID = "shadow_fighter"
GENERATOR_VERSION = 1
ATLAS_PX = 1024  # the atlas holds one black and the bake's shading: the pattern is the shader's
TEXEL_M = 0.02
DEFAULT_SPACING_M = 0.16

EYE = (0.0, 2.0, 6.5)  # between the horns' roots, inside the neck: the snout sinks below the aim point
MUZZLE = (0.0, 0.31, -1.3)  # the ball, 2.6 m across, clears the rim
CHASE_ANCHOR = (0.0, 9.0, 44.0)
DRIVE_AT = (1.6, 0.3, 24.0)  # where each side's thrust acts: inside the stern
DRIVE_R = 0.8
JOINTS = {"core": (0.0, 0.3, 15.0), "snout": (0.0, 0.8, hull.SNOUT_Z), "side_r": (hull.SIDE_X, 0.0, 14.0), "side_l": (-hull.SIDE_X, 0.0, 14.0),
          "stern": (0.0, 0.4, hull.STERN_Z)}


def missing() -> str:
    """Why the asset cannot be built here, or an empty string."""
    return hull.missing()


def build_parts(ctx: BuildContext, spacing: float) -> list[Placed]:
    """The hull's pieces with their surface samples, exactly mirrored in x."""
    made = {p.name: p for p in hull.parts(look.FIGHTER_STYLE.material("hull"))}
    out = {}
    for name, part in made.items():
        if name == "side_l":
            continue
        samples = sample_mesh(part.mesh, spacing, ctx.rng("surface", name))
        out[name] = Placed(part, samples if name == "side_r" else samples.symmetrized("x"))
    out["side_l"] = Placed(made["side_l"], out["side_r"].samples.mirrored("x"))
    return [out[name] for name in hull.CHUNKS]


def hardpoints(placed: list[Placed], offset: np.ndarray, chunks: list[dict[str, Any]]) -> dict[str, Any]:
    """The hardpoints document (centered frame) from the placed pieces."""
    lo, hi = Mesh.concatenate(p.part.mesh for p in placed).bounds()
    thrust_y = DRIVE_AT[1] - float(offset[1])
    mass = mass_properties(placed, thrust_y)
    pods = []
    for name, side, sign in (("l", "left", -1.0), ("r", "right", 1.0)):
        at = np.array(DRIVE_AT) * [sign, 1.0, 1.0] - offset
        pods.append({"name": name, "side": side, "center": rounded(at),
                     "main": {"position": rounded(at), "exhaust": [0.0, 0.0, 1.0], "radius": DRIVE_R},
                     "retro": {"position": rounded(at), "exhaust": [0.0, 0.0, -1.0], "radius": DRIVE_R}})
    return {
        "asset_id": ASSET_ID,
        "generator_version": GENERATOR_VERSION,
        "frame": "godot",
        "units": "m",
        "length_m": round(float(hi[2] - lo[2]), 3),
        "span_m": round(float(hi[0] - lo[0]), 3),
        "height_m": round(float(hi[1] - lo[1]), 3),
        "mass_kg": mass.mass_kg,
        "inertia_estimate_kg_m2": rounded(mass.inertia),
        "center_of_mass": rounded(mass.center_of_mass),
        "cockpit_camera": {"position": rounded(np.array(EYE) - offset), "forward": [0.0, 0.0, -1.0], "up": [0.0, 1.0, 0.0]},
        "chase_anchor": {"position": list(CHASE_ANCHOR)},
        "muzzles": [{"name": "snout", "position": rounded(np.array(MUZZLE) - offset), "direction": [0.0, 0.0, -1.0]}],
        "weapons": [{"name": "guns", "kind": "gun", "weapon": "shadow_fighter_ball", "muzzles": ["snout"]}],
        "pods": pods,
        "rcs": [],
        "collision": collision_entries(placed),
        "chunks": [{**c, "joint": rounded(np.array(JOINTS[c["name"]]) - offset)} for c in chunks],
    }


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the fighter into ``ctx.out_dir``."""
    spacing = float(ctx.option("spacing", DEFAULT_SPACING_M))
    if spacing <= 0.0:
        raise ValueError("spacing must be positive")
    placed, offset = centre(build_parts(ctx, spacing))
    files = FighterFiles(ASSET_ID, GENERATOR_VERSION, look.FIGHTER_STYLE, hull.CHUNKS, lambda name: name, TEXEL_M, ATLAS_PX,
                         far_mesh=True, far_care=FarCare(smooth=True))
    textured = [TexturedPart(p.part.mesh, phase_steps(p.part.name, True), (), p.part.name) for p in placed]
    out = write_fighter(ctx, files, placed, offset, textured, lambda chunks: hardpoints(placed, offset, chunks))
    mesh = out.manifest["mesh"]
    for entry in (mesh, *mesh["lods"]):
        for surface in entry["surfaces"]:
            surface["shadow_skin"] = look.FIGHTER.to_json()
    write_manifest(ctx.out_dir, out.manifest)
    return out


__all__ = ["ASSET_ID", "EYE", "GENERATOR_VERSION", "MUZZLE", "build", "build_parts", "hardpoints", "missing"]
