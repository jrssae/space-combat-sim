"""``brakiri_falkosi``: the Brakiri Falkosi light fighter, 15 m, flown by the player and by AI pilots (docs/assets-fighters.md, "Falkosi").

Composition only: the source model's own faces, rounded and cut into parts (``parts/brakiri_falkosi.py``; "Badhaircut55", CC BY-NC-SA, under
Git LFS in ``assets/source/brakiri_falkosi``; the built asset keeps the model's license, docs/third-party.md), in the Avioki's paint
(``styles/brakiri_falkosi.py``), the plates drawn by ``layouts.falkosi()``, the pilot's cabin (``parts/brakiri_falkosi_cockpit.py``), and
every output derived from the placed parts by the faction fighters' shared writer (``faction_fighter``).

Authored frame, meters: the nose at z = 0 and +z aft, x and y on the model's box center:

* a flat nose with the cabin under one large sunk pane, and a gun on each side in the groove round it;
* two upper booms and a lower one back to the stern body, a collar on each;
* two upper wings and a lower one, yellow bands near their tips, a badge on the upper two;
* in the stern's opening a blunt dome, the gravity drive: a soft yellow light round its foot, no nozzle and no plume (Q282).

The samples are mirror-symmetric in x; their centroid's y and z are moved to the origin, so the hardpoints frame equals the drawn one.
The canopy's glass is drawn but is no part of the hull's OBJ, which the cockpit view looks out through.
"""

from __future__ import annotations

from typing import Any

import numpy as np

from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Mesh
from ..core.obj import write_obj
from ..core.sampling import sample_mesh
from ..core.textured_mesh import TexturedPart, phase_steps
from ..core.textures import Marking
from ..parts import brakiri_falkosi as falkosi
from ..parts import brakiri_falkosi_source as source
from ..parts import layouts
from ..parts.brakiri_falkosi_cockpit import falkosi_cabin, falkosi_screens
from ..parts.propulsion import pilot_tags
from ..styles.brakiri_falkosi import COAT, DRIVE, FALKOSI, PAINT
from .faction_fighter import FighterFiles, collision_entries, mass_properties, rounded, write_fighter
from .starfury_aurora import Placed, centre

ASSET_ID = "brakiri_falkosi"
STYLE = FALKOSI
GENERATOR_VERSION = 1
TEXEL_M = 0.009  # the packer grows it until the hull fits the atlas
COCKPIT_NAME = "cockpit_interior.obj"

REFERENCE_LENGTH_M = 15.0
REFERENCE_MAPPING = ("-x", "+z", "+y")
DEFAULT_SPACING_M = 0.05
CHUNK_ORDER = ("hull", "nose", "wing_l", "wing_r", "fin")
MUZZLE_ORDER = ("left", "right")  # taking turns
CHASE_ANCHOR = (0.0, 4.0, 18.5)
MAIN_X, MAIN_R, RETRO_R = 0.3, 0.42, falkosi.RETRO_R  # the drive as the flight model's two main thrusters, side by side in the dome
NAV_LIGHT_CLEARANCE_M = 0.12
NAV_LAMP_HEIGHT_M = 2.0
NAV_LAMP_RANGE_M = 5.0
NAV_CABIN_RANGE_M = 1.4

# The cuts the shape is held to against the source model: (part, axis, value, window (u0, u1, v0, v1)), scored at SECTION_PIXEL_M.
SECTION_PIXEL_M = 0.02
_ALL = (-6.2, 6.2, -4.5, 4.5)
SECTION_PLANES = (
    *[("nose", 2, z, (-1.6, 1.6, 0.6, 3.2)) for z in (0.3, 1.0, 2.0, 3.0, 4.0)],
    *[("booms", 2, z, (-1.6, 1.6, 0.6, 3.2)) for z in (5.5, 7.0, 8.4, 9.6)],
    *[("body", 2, z, (-2.0, 2.0, 0.0, 4.0)) for z in (11.0, 12.0, 13.0, 14.0)],
    ("dome", 2, 14.5, (-0.8, 0.8, 1.0, 2.7)),
    ("wings", 2, 11.4, _ALL), ("wings aft", 2, 12.4, _ALL),
    ("upper wing", 0, 3.5, (10.0, 14.5, 2.5, 4.0)), ("wing tip", 0, 5.4, (10.0, 14.5, 3.4, 4.5)),
    ("lower wing", 1, -1.5, (-0.6, 0.6, 10.0, 14.5)), ("lower tip", 1, -3.8, (-0.6, 0.6, 10.0, 14.5)),
    ("middle", 0, 0.02, (-0.2, 15.2, -4.5, 4.5)),
)  # fmt: skip


def missing() -> str:
    """Why the asset cannot be built here, or an empty string."""
    return source.missing()


def build_parts(ctx: BuildContext, spacing: float) -> list[Placed]:
    """Every part in the authored frame, sampled; the port side mirrored from the starboard one."""
    middle, side = falkosi.middle_parts(STYLE), falkosi.side_parts(STYLE)
    surface = layouts.falkosi([p.name for p in middle] + [f"{p.name}_r" for p in side])
    out = []
    for part in middle:
        own = part.renamed(part.name, group="hull")
        own = own if part.name in ("canopy", "dome") else own.with_seams(surface[part.name].mirrored_too())
        out.append(Placed(own, sample_mesh(part.mesh, spacing, ctx.rng("surface", part.name)).symmetrized("x"), hull=part.name != "canopy"))
    for part in side:
        own = part.renamed(f"{part.name}_r")
        own = own.with_seams(surface[own.name]) if part.name == "wing" else own
        right = Placed(own, sample_mesh(part.mesh, spacing, ctx.rng("surface", part.name)))
        out += [right, Placed(own.mirrored("x").renamed(f"{part.name}_l"), right.samples.mirrored("x"))]
    return out


def chunk_of(part_name: str) -> str:
    """The break-up chunk a part belongs to."""
    if part_name.startswith("wing") or part_name == "fin":
        return part_name
    return "nose" if part_name in ("nose", "canopy", "gun_l", "gun_r") else "hull"


def markings_for(offset: np.ndarray) -> dict[str, tuple[Marking, ...]]:
    """The paint and the lights on each part, their fields moved to the centered frame."""
    off = np.asarray(offset, dtype=float)
    moved = lambda cover: lambda q, n: cover(q + off, n)  # noqa: E731
    out: dict[str, tuple[Marking, ...]] = {}
    for kind in {*falkosi.COATS, *falkosi.GLOWS}:
        for name in ((f"{kind}_r", f"{kind}_l") if kind == "wing" else (kind,)):
            marks = [Marking.paint(name, tuple(PAINT[role]), moved(cover)) for role, cover in falkosi.COATS.get(kind, ())]
            if kind in falkosi.GLOWS:
                marks.append(Marking.glow(name, *DRIVE, moved(falkosi.GLOWS[kind])))
            out[name] = tuple(marks)
    return out


def textured_parts(placed: list[Placed], offset: np.ndarray) -> list[TexturedPart]:
    marks = markings_for(offset)
    return [TexturedPart(p.part.mesh, phase_steps(p.part.name, True), marks.get(p.part.name, ()), p.part.name, 0, p.part.seams) for p in placed]


def _rcs_ports(offset: np.ndarray) -> list[tuple[str, str, np.ndarray, np.ndarray]]:
    out = []
    for side, sign in (("r", 1.0), ("l", -1.0)):
        flip = np.array([sign, 1.0, 1.0])
        out += [(f"{side}_{name}", side, np.asarray(at) * flip - offset, np.asarray(way) * flip) for name, at, way in falkosi.jets()]
    return out


def hardpoints(placed: list[Placed], offset: np.ndarray, chunks: list[dict[str, Any]]) -> dict[str, Any]:
    """The hardpoints document (centered Godot frame) from the placed parts; ``chunks`` are the ``write_chunks`` entries."""
    by_name = {p.part.name: p.part for p in placed}
    lo, hi = Mesh.concatenate(p.part.mesh for p in placed if p.hull).bounds()
    main = by_name["dome"].anchor("main")
    thrust_y = float(main.position[1])
    mass = mass_properties(placed, thrust_y)
    pods = []
    for name, side, sign in (("l", "left", -1.0), ("r", "right", 1.0)):
        retro = by_name[f"jets_{name}"].anchor("retro")
        at = np.asarray(main.position) + (sign * MAIN_X, 0.0, 0.0)
        pods.append({"name": name, "side": side, "center": rounded(at - (0.0, 0.0, 1.0)),
                     "main": {"position": rounded(at), "exhaust": [0.0, 0.0, 1.0], "radius": MAIN_R},
                     "retro": {"position": rounded(retro.position), "exhaust": rounded(retro.direction), "radius": RETRO_R}})
    rcs = [{"name": n, "pod": pod, "position": rounded(at), "exhaust": rounded(way), "tags": pilot_tags(at, way, mass.center_of_mass)}
           for n, pod, at, way in _rcs_ports(offset)]
    muzzles = [{"name": n, "position": rounded(by_name[f"gun_{n[0]}"].anchor("muzzle").position), "direction": [0.0, 0.0, -1.0]} for n in MUZZLE_ORDER]
    place = lambda x, y, z: np.array([x, y, z]) - offset  # noqa: E731
    joints = {"hull": place(0.0, 1.9, 12.0), "nose": place(0.0, 1.9, 7.0), "wing_l": place(-1.9, 2.5, 12.0), "wing_r": place(1.9, 2.5, 12.0), "fin": place(0.0, -0.1, 12.0)}
    eye = by_name["nose"].anchor("eye")
    tip, top = place(6.04 + NAV_LIGHT_CLEARANCE_M, 4.25, 11.4), place(0.0, 3.78 + NAV_LIGHT_CLEARANCE_M, 12.6)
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
        "cockpit_camera": {"position": rounded(eye.position), "forward": rounded(eye.direction), "up": [0.0, 1.0, 0.0]},
        "screens": falkosi_screens(eye.position),
        "chase_anchor": {"position": list(CHASE_ANCHOR)},
        "muzzles": muzzles,
        "weapons": [{"name": "guns", "kind": "gun", "weapon": "falkosi_bolt", "muzzles": list(MUZZLE_ORDER)}],
        "pods": pods,
        "rcs": rcs,
        "collision": collision_entries(placed),
        "nav_lights": {
            "port": rounded(tip * np.array([-1.0, 1.0, 1.0])),
            "starboard": rounded(tip),
            "top": rounded(top),
            "top_lamp": rounded(top + np.array([0.0, NAV_LAMP_HEIGHT_M, 0.0])),
            "top_lamp_range_m": NAV_LAMP_RANGE_M,
            "cabin": rounded(eye.position),
            "cabin_range_m": NAV_CABIN_RANGE_M,
        },
        "chunks": [{**c, "joint": rounded(joints[c["name"]])} for c in chunks],
    }


def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the fighter into ``ctx.out_dir``.

    Options: ``spacing`` (m, the surface samples'), ``atlas_px``, ``texel_m``, ``occlusion``, ``far_mesh``.
    """
    spacing = float(ctx.option("spacing", DEFAULT_SPACING_M))
    if spacing <= 0.0:
        raise ValueError("spacing must be positive")
    placed, offset = centre(build_parts(ctx, spacing))
    files = FighterFiles(ASSET_ID, GENERATOR_VERSION, STYLE, CHUNK_ORDER, chunk_of, TEXEL_M, coat=dict(COAT), far_mesh=True)
    out = write_fighter(ctx, files, placed, offset, textured_parts(placed, offset), lambda chunks: hardpoints(placed, offset, chunks))
    eye = np.asarray(falkosi.EYE) - offset
    cabin = write_obj(ctx.out_dir / COCKPIT_NAME, falkosi_cabin(eye, STYLE), "cockpit_interior", (f"{ASSET_ID} generator v{GENERATOR_VERSION} seed {ctx.seed}",))
    return AssetOutputs(out.asset_id, out.out_dir, out.manifest, out.files + tuple(cabin), out.warnings if hasattr(out, "warnings") else ())


__all__ = ["ASSET_ID", "CHUNK_ORDER", "GENERATOR_VERSION", "MUZZLE_ORDER", "REFERENCE_LENGTH_M", "REFERENCE_MAPPING", "SECTION_PIXEL_M", "SECTION_PLANES", "STYLE",
           "build", "build_parts", "chunk_of", "hardpoints", "missing"]
