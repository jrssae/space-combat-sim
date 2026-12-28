"""``vorlon_fighter``: the Vorlon light fighter, 36 m, flown by the player and by AI pilots (docs/assets-fighters/ships/vorlon_fighter.md).

Composition only: the source model's own shells (``parts/vorlon_fighter_source.py``; "Badhaircut55", CC BY-NC-SA, under Git LFS in
``assets/source/vorlon_fighter``; the built asset keeps the model's license, docs/third-party.md) as the parts of
``parts/vorlon_fighter.py`` in ``styles/vorlon_fighter.py``'s paint, and every output derived from the placed parts by the faction
fighters' shared writer (``faction_fighter``).

Frame: x to starboard, y up, z aft from the tendrils' tips (Godot's -Z ahead); x and y are zero on the ship's axis:

* four tendrils lead, at the top, the bottom and the sides, each out of a lobe along the body; from their tips four green beams meet on
  the axis between them, and one beam goes on ahead from there;
* four petals stand out from the stern on the diagonals, each on its arm, open; in a fight and in a bay they lie along the body. Each is
  a chunk of its own with its hinge (``data/ships/wing_folds.json`` has the same turn);
* a ring of sixteen slots at the stern, the gravity drive's light: no nozzle, no plume, no attitude jet.

The port side is the starboard one mirrored, so the samples are symmetric in x; their centroid's y and z are moved to the origin, so the
hardpoints frame is the drawn one.
"""

from __future__ import annotations

from typing import Any

import numpy as np

from ..core import bleed
from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Mesh
from ..core.sampling import sample_mesh
from ..core.textured_mesh import TexturedPart, phase_steps
from ..core.textures import Marking
from ..parts import vorlon_fighter as fighter
from ..parts import vorlon_fighter_source as source
from ..styles.vorlon_fighter import DRIVE_GLOW, DRIVE_STRENGTH, SHEEN, VORLON_FIGHTER
from .faction_fighter import FighterFiles, collision_entries, mass_properties, rounded, write_fighter
from .starfury_aurora import Placed, centre

ASSET_ID = "vorlon_fighter"
STYLE = VORLON_FIGHTER
GENERATOR_VERSION = 2
TEXEL_M = 0.012  # the packer grows it until the hull fits the atlas
DEFAULT_SPACING_M = 0.2  # the surface samples' spacing: the centroid, the buried faces, the chunks, the inertia
CHASE_ANCHOR = (0.0, 13.1, 34.0)  # behind and high enough above the centroid that the open petals stay under the crosshair
CHUNK_ORDER = ("hull", "petal_tl", "petal_tr", "petal_bl", "petal_br")
MAIN_X, MAIN_R = 0.5, 1.0  # the drive as the flight model's two main thrusters, side by side in the slots' ring
RETRO_Z = 20.0
CABIN_LAMP = (0.10, 0.16, 0.05)  # the dim green of the cabin's own light
CABIN_RANGE_M = 1.4
MIRRORED = {"tr": "tl", "br": "bl", "r": "l"}
missing = source.missing


def _buried(points: np.ndarray, own: str, solids: dict[str, np.ndarray]) -> np.ndarray:
    """Which of a part's points lie inside another part of the model."""
    out = np.zeros(len(points), dtype=bool)
    for name, tris in solids.items():
        if name == own:
            continue
        lo, hi = tris.min(axis=(0, 1)), tris.max(axis=(0, 1))
        near = np.flatnonzero(~out & np.all((points > lo) & (points < hi), axis=1))
        if len(near):
            out[near] = bleed.inside(points[near], tris)
    return out


def build_parts(ctx: BuildContext, spacing: float) -> list[Placed]:
    """Every part, sampled: samples inside another part are dropped, and the port side is the starboard one mirrored."""
    out = []
    solids = source.shells()
    for part in fighter.parts(STYLE):
        samples = sample_mesh(part.mesh, spacing, ctx.rng("surface", part.name))
        samples = samples.subset(~_buried(samples.positions, part.name, solids))
        kind, _, where = part.name.rpartition("_")
        if where in MIRRORED:
            out += [Placed(part, samples), Placed(part.mirrored("x").renamed(f"{kind}_{MIRRORED[where]}"), samples.mirrored("x"))]
        else:
            out.append(Placed(part, samples.symmetrized("x")))
    return out


def chunk_of(part_name: str) -> str:
    """The break-up chunk a part belongs to: a petal with its arm is one, everything else the hull."""
    return part_name if part_name.startswith("petal_") else "hull"


def showing_area(placed: list[Placed], spacing: float) -> float:
    """The hull's showing skin, for its mass: the model's shells overlap, and what one buries inside another is not hull."""
    return sum(len(p.samples) for p in placed if p.samples is not None) * spacing * spacing


def textured_parts(placed: list[Placed], offset: np.ndarray) -> list[TexturedPart]:
    """The hull parts as the textured mesh takes them, with the drive's light on the stern."""
    light = {"body": (Marking.glow("body", DRIVE_GLOW, DRIVE_STRENGTH, lambda q, n: fighter.drive_glow(q + offset, n)),)}
    return [TexturedPart(p.part.mesh, phase_steps(p.part.name, True), light.get(p.part.name, ()), p.part.name, 0, p.part.seams) for p in placed]


def hardpoints(placed: list[Placed], offset: np.ndarray, spacing: float, chunks: list[dict[str, Any]]) -> dict[str, Any]:
    """The hardpoints document (centered Godot frame) from the placed parts; ``chunks`` are the ``write_chunks`` entries."""
    lo, hi = Mesh.concatenate(p.part.mesh for p in placed).bounds()
    thrust_y = -float(offset[1])
    mass = mass_properties(placed, thrust_y, area=showing_area(placed, spacing))
    place = lambda at: np.asarray(at, dtype=float) - offset  # noqa: E731
    pods = [{"name": name, "side": side, "center": rounded(place((sign * MAIN_X, 0.0, 0.5 * (fighter.DRIVE_Z + RETRO_Z)))),
             "main": {"position": rounded(place((sign * MAIN_X, 0.0, fighter.DRIVE_Z))), "exhaust": [0.0, 0.0, 1.0], "radius": MAIN_R},
             "retro": {"position": rounded(place((sign * MAIN_X, 0.0, RETRO_Z))), "exhaust": [0.0, 0.0, -1.0], "radius": MAIN_R}}
            for name, side, sign in (("l", "left", -1.0), ("r", "right", 1.0))]
    joints = {"hull": place((0.0, 0.0, 26.0)), **{f"petal_{k}": place(fighter.hinge(at)[0]) for k, at in source.DIAGONALS.items()}}
    eye, meeting = rounded(place(fighter.EYE)), rounded(place(fighter.MEETING_POINT))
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
        "cockpit_camera": {"position": eye, "forward": [0.0, 0.0, -1.0], "up": [0.0, 1.0, 0.0]},
        "chase_anchor": {"position": list(CHASE_ANCHOR)},
        "muzzles": [{"name": "meeting", "position": meeting, "direction": [0.0, 0.0, -1.0]}],
        "weapons": [{"name": "guns", "kind": "gun", "weapon": "vorlon_fighter_lance", "muzzles": ["meeting"]}],
        "emitters": [{"name": f"tendril_{k}", "position": rounded(place(at)), "forward": [0.0, 0.0, -1.0]} for k, at in fighter.tips().items()],
        "meeting_point": {"name": "meeting", "position": meeting},
        "pods": pods,
        "rcs": [],
        "collision": collision_entries(placed),
        "nav_lights": {"cabin": eye, "cabin_range_m": CABIN_RANGE_M, "cabin_color": list(CABIN_LAMP)},
        "chunks": [{**c, "joint": rounded(joints[c["name"]])} for c in chunks],
    }


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the fighter into ``ctx.out_dir``.

    Options: ``spacing`` (m, the surface samples'), ``atlas_px``, ``texel_m``, ``occlusion``, ``far_mesh``.
    """
    spacing = float(ctx.option("spacing", DEFAULT_SPACING_M))
    if spacing <= 0.0:
        raise ValueError("spacing must be positive")
    if reason := missing():
        raise FileNotFoundError(f"{ASSET_ID}: {reason}")
    placed, offset = centre(build_parts(ctx, spacing))
    files = FighterFiles(ASSET_ID, GENERATOR_VERSION, STYLE, CHUNK_ORDER, chunk_of, TEXEL_M, far_mesh=True, sheen=SHEEN.to_json(),
                         prongs=fighter.prongs(offset))
    return write_fighter(ctx, files, placed, offset, textured_parts(placed, offset), lambda chunks: hardpoints(placed, offset, spacing, chunks))


__all__ = ["ASSET_ID", "CHUNK_ORDER", "GENERATOR_VERSION", "STYLE", "build", "build_parts", "chunk_of", "hardpoints", "missing", "showing_area", "textured_parts"]
