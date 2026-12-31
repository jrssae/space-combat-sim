"""``raider_fighter``: the raiders' Delta-V flying wing, a pooled AI fighter (docs/assets-raider.md).

Composition only: the hull is the source model's own faces (``parts/raider_fighter_source.py``, ``parts/raider_fighter_hull.py``) at its
16 m length, cream with soft brown patches (``styles/raider.py``, :func:`patches`), the surface drawn by ``layouts.raider()``, the pilot's cockpit
from ``parts/raider_fighter_cockpit.py``, and every output derived from the placed parts by the faction fighters' shared writer
(``faction_fighter``), so the mesh, the OBJ, the hardpoints and the chunks agree by construction.

Authored frame, meters: x to starboard, y up from the wing's middle plane, z aft from the nose (Godot's -Z forward):

* a flying wing 34.7 m across, its leading edge one straight line from the nose to the tip, a notch cut into it 5.9 to 7.6 m out where two
  short guns sit in their mounts, a straight trailing edge;
* a narrow ridge along the middle line: a sunk channel of dark glass between two blades over the nose, the windscreen where it ends, the hump
  behind;
* the engine housings either side of the ridge, seven cooling vanes a side standing in the intakes ahead of them, and at the stern two open
  engine bays a side, above and below the wing, with a wedge on the wing's edge between them and a small round pod outboard.

The sample set is exactly mirror-symmetric in x; the samples' centroid's y and z are moved to the origin, so the hardpoints frame equals the
rendered frame.
"""

from __future__ import annotations

import math
from typing import Any

import numpy as np

from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Mesh
from ..core.obj import write_obj
from ..core.plating import value_noise
from ..core.portable_math import tanh
from ..core.sampling import sample_mesh
from ..core.seams import MAJOR, SeamLayout
from ..core.textured_mesh import TexturedPart, phase_steps
from ..core.textures import Marking
from ..parts import Part, layouts
from ..parts import raider_fighter_cockpit as cockpit
from ..parts import raider_fighter_hull as hull
from ..parts.mouths import mouth
from ..parts.propulsion import pilot_tags
from ..parts.raider_fighter_source import missing
from ..styles import Style
from ..styles.raider import COAT, FIGHTER, PATCH
from .faction_fighter import FighterFiles, collision_entries, rounded, write_fighter
from .starfury_aurora import Placed, centre

ASSET_ID = "raider_fighter"
STYLE = FIGHTER
GENERATOR_VERSION = 12  # 11: the slits its plumes leave; 12: the braking nozzles
HARDPOINTS_NAME = "hardpoints.json"
DETAIL_LEVELS = {"low": MAJOR}  # the second texture set, major seams only, for `settings.texture_detail`
TEXEL_M = 0.012  # the packer grows it until the hull fits the atlas

# The source model: its file's axes onto (right, up, aft) at the built length, for the scores.
REFERENCE_LENGTH_M = 16.0
REFERENCE_MAPPING = ("-x", "+z", "+y")

DEFAULT_SPACING_M = 0.12  # the surface samples' spacing: the centroid, the chunks
CHUNK_ORDER = ("wing_l", "wing_r", "hump", "nacelle_l", "nacelle_r")
MUZZLE_ORDER = ("root_l", "root_r", "nacelle_l", "nacelle_r")  # left and right take turns in ALTERNATING fire
MUZZLE_GUNS = {"root": "inner_gun", "nacelle": "outer_gun"}  # the muzzles' names are the hardpoints contract's; both guns sit in the notch

# The drawn surface is laid out on the planform at the size it was first measured at and grown to the ship's.
PLANFORM = {"le_ratio": 1.104, "half_span": 8.0, "trailing_z": 7.374, "notch": (2.68, 3.10), "body_x": 2.44, "lobe_z": (3.70, 6.80),
            "lobe_x": (0.20, 1.07), "canopy_z": (1.15, 2.95)}  # fmt: skip
SCALE = REFERENCE_LENGTH_M / PLANFORM["trailing_z"]

# The flight numbers' own, as they were before the hull was drawn from the model (the ship flies by ``raider_delta_v.tres``).
MASS_KG = 204_305.7
INERTIA_KG_M2 = (244_478.1, 4_473_250.7, 4_231_594.6)
CENTER_OF_MASS_Z = 9.61728  # its y is the engines' line, so the mains make no pitch
# Running lights and cameras, authored frame.
CHASE_ANCHOR = (0.0, 7.59425, 30.377)
NAV_TIP = (17.619, 0.0, 15.9414)
NAV_TOP_Z, NAV_LIGHT_CLEARANCE_M = 9.0, 0.26
NAV_LAMP, NAV_LAMP_RANGE_M = (0.0, 6.58791, 11.33712), 11.934
NAV_CABIN_RANGE_M = 1.8
# The maneuvering jets, all on the wing tips' skin: up, down, and sideways out of the edge.
TIP_JETS = (("tip_u", (17.141, 0.0943, 15.9414), (0.0, 1.0, 0.0)), ("tip_d", (17.141, -0.0943, 15.9414), (0.0, -1.0, 0.0)),
            ("edge_x", (17.359, 0.0, 15.9414), (1.0, 0.0, 0.0)))  # fmt: skip


def surface_layouts() -> dict[str, SeamLayout]:
    """The drawn surface by part, on :data:`PLANFORM`."""
    return layouts.raider(**PLANFORM)


def build_parts(style: Style, ctx: BuildContext, spacing: float) -> list[Placed]:
    """Every part in the authored frame, sampled, the port side mirrored from the starboard one (so the set is exactly symmetric)."""
    surface = {name: layout.transformed(SCALE * np.eye(3)) for name, layout in surface_layouts().items()}

    def sampled(part: Part) -> Any:
        return sample_mesh(part.mesh, spacing, ctx.rng("surface", part.name))

    middle, starboard = hull.parts(style)
    out = []
    for part in middle:
        placed = part.with_seams(surface[part.name]) if part.name in surface else part
        out.append(Placed(placed, sampled(placed).symmetrized("x")))
    for part in starboard:
        right = part.renamed(f"{part.name}_r", group=f"{part.group}_r")
        if right.name in surface:
            right = right.with_seams(surface[right.name])
        samples = sampled(right)
        left = right.mirrored("x").renamed(f"{part.name}_l", group=f"{part.group}_l")
        out += [Placed(right, samples), Placed(left, samples.mirrored("x"))]
    # Neither sampled nor weighed, so the ship's middle and its other hardpoints stay where they are without them.
    return out + [Placed(part, None) for part in hull.BRAKE.parts(style, "")]


def chunk_of(part_name: str) -> str:
    """The break-up chunk a part belongs to: a wing with its guns, an engine housing with its vanes, the ridge with the tail."""
    kind, _, side = part_name.rpartition("_")
    return f"{hull.GROUPS[kind]}_{side}" if side in ("l", "r") else "hump"


# --- paint ----------------------------------------------------------------------------------------------------------------
# The brown patches: blotches of three sizes thresholded over a wide soft edge, as (size m, share, turn in degrees, seed). Each size's grid is
# turned its own way and its space bent, so that no row or square corner shows.
BLOTCHES = ((2.1, 0.50, 27.0, 3336), (1.25, 0.32, 71.0, 3348), (0.7, 0.18, 49.0, 3364))
BEND_M, BEND_SIZE_M = 0.9, 2.1
PATCH_AT, PATCH_SOFT = 0.57, 0.14  # the blotches' height where a patch is half its color, and how far either way it fades
PATCH_MIDDLE, PATCH_MIDDLE_X_M = 0.035, 6.0  # a little more brown inside this, over the housings
FACES_APART_M, FACE_BAND_M = 5.0, 0.25  # the noise's space is pulled apart at the wing's middle plane: top and belly differ
PATCHED = ("wing", "hump", "nacelle", "tail")
SOOT_RADIUS_M, SOOT_LENGTH_M, SOOT = 1.3, 0.98, 0.45  # round each pair of engine bays


def patches(points: np.ndarray) -> np.ndarray:
    """How brown the hull is at each point of the authored frame, 0 (cream) to 1: the same on every raider, unlike on its two sides."""
    p = np.array(points, dtype=float)
    p[:, 1] += FACES_APART_M * tanh(p[:, 1] / FACE_BAND_M)
    p = p + BEND_M * (np.column_stack([value_noise(p, BEND_SIZE_M, seed) for seed in (853, 857, 859)]) - 0.5)
    height = np.zeros(len(p))
    for size, share, turn, seed in BLOTCHES:
        c, s = math.cos(math.radians(turn)), math.sin(math.radians(turn))
        height += share * value_noise(p @ np.array([[c, 0.3 * s, s], [0.0, 1.0, 0.0], [-s, 0.3 * c, c]]), size, seed)
    height = height + PATCH_MIDDLE * np.clip(1.0 - (points[:, 0] / PATCH_MIDDLE_X_M) ** 2, 0.0, 1.0)
    t = np.clip((height - PATCH_AT) / (2.0 * PATCH_SOFT) + 0.5, 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _on_the_skin(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """1 on the painted hull, 0 on the dark glass ahead of the pilot, inside the open stern and in the engine bays."""
    x, y, z = np.abs(points[:, 0]), points[:, 1], points[:, 2]
    glass = (x < hull.CHANNEL_X + 0.04) & (z > hull.CHANNEL_Z[0] - 0.2) & (z < hull.PANE_Z[1]) & (y > 0.8) & (normals[:, 1] > 0.4)
    return 1.0 - (glass | hull.in_bays(points, normals) | ((x < hull.STERN_BOX_X) & (z > hull.STERN_WALL_Z)))


def markings_for(placed: list[Placed], offset: np.ndarray, style: Style) -> dict[str, tuple[Marking, ...]]:
    """What the maps paint beyond the plating (centered frame): the brown patches, and soot round the engine bays."""
    off = np.asarray(offset, dtype=float)
    out: dict[str, tuple[Marking, ...]] = {}
    for p in placed:
        name = p.part.name
        kind = name.rpartition("_")[0] or name
        if kind in PATCHED:
            out[name] = (Marking.paint(name, PATCH, lambda q, n: patches(q + off) * _on_the_skin(q + off, n)),)
        if kind == "nacelle":
            stern = p.part.anchor("stern")
            out[name] += (Marking.soot(name, stern.position, stern.direction, SOOT_RADIUS_M, SOOT_LENGTH_M, SOOT),)
    return out


def textured_parts(placed: list[Placed], offset: np.ndarray, style: Style) -> list[TexturedPart]:
    """The hull parts as the textured mesh takes them: mesh, panel phase, markings and drawn surface; no livery."""
    marks = markings_for(placed, offset, style)
    return [TexturedPart(p.part.mesh, phase_steps(p.part.name, False), marks.get(p.part.name, ()), p.part.name, seams=p.part.seams)
            for p in placed if p.hull]


# --- hardpoints -----------------------------------------------------------------------------------------------------------
def nav_lights(by_name: dict[str, Part], offset: np.ndarray) -> dict[str, Any]:
    """Running lights: red and green past the wing tips, white on the hump behind the windscreen, a lamp standing over it, and the cabin's."""
    top = float(by_name["hump"].mesh.bounds()[1][1]) + NAV_LIGHT_CLEARANCE_M
    return {
        "port": rounded(np.array(NAV_TIP) * np.array([-1.0, 1.0, 1.0]) - offset),
        "starboard": rounded(np.array(NAV_TIP) - offset),
        "top": rounded((0.0, top, NAV_TOP_Z - offset[2])),
        "top_lamp": rounded(np.array(NAV_LAMP) - offset),
        "top_lamp_range_m": NAV_LAMP_RANGE_M,
        "cabin": rounded(by_name["hump"].anchor("eye").position),
        "cabin_range_m": NAV_CABIN_RANGE_M,
    }


def hardpoints(placed: list[Placed], offset: np.ndarray, chunks: list[dict[str, Any]]) -> dict[str, Any]:
    """The hardpoints document (centered Godot frame) from the placed parts; ``chunks`` are the ``write_chunks`` entries."""
    by_name = {p.part.name: p.part for p in placed}
    lo, hi = Mesh.concatenate(p.part.mesh for p in placed if p.hull).bounds()
    thrust_y = float(by_name["nacelle_r"].anchor("main").position[1])
    com = np.array([0.0, thrust_y, CENTER_OF_MASS_Z - offset[2]])
    pods = []
    for name, side in (("l", "left"), ("r", "right")):
        housing = by_name[f"nacelle_{name}"]
        main = housing.anchor("main")
        pods.append({
            "name": name,
            "side": side,
            "center": rounded(housing.anchor("axis_centre").position),
            "main": {"position": rounded(main.position), "exhaust": rounded(main.direction), "radius": hull.MAIN_RADIUS_M},
            "retro": hull.BRAKE.hardpoint(-1.0 if name == "l" else 1.0, offset),
        })
    muzzles = []
    for key in MUZZLE_ORDER:
        kind, side = key.split("_")
        a = by_name[f"{MUZZLE_GUNS[kind]}_{side}"].anchor("muzzle")
        muzzles.append({"name": key, "position": rounded(a.position), "direction": rounded(a.direction)})
    rcs = []
    for pod, flip in (("r", np.array([1.0, 1.0, 1.0])), ("l", np.array([-1.0, 1.0, 1.0]))):
        for name, at, way in TIP_JETS:
            position, exhaust = np.array(at) * flip - offset, np.array(way) * flip + 0.0
            rcs.append({"name": f"{pod}_{name}", "pod": pod, "position": rounded(position), "exhaust": rounded(exhaust), "tags": pilot_tags(position, exhaust, com)})
    eye = by_name["hump"].anchor("eye")
    dome = cockpit.target_dome(eye.position)
    return {
        "asset_id": ASSET_ID,
        "generator_version": GENERATOR_VERSION,
        "frame": "godot",
        "units": "m",
        "length_m": round(float(hi[2] - lo[2]), 3),
        "span_m": round(float(hi[0] - lo[0]), 3),
        "height_m": round(float(hi[1] - lo[1]), 3),
        "mass_kg": MASS_KG,
        "inertia_estimate_kg_m2": list(INERTIA_KG_M2),
        "center_of_mass": rounded(com),
        "cockpit_camera": {"position": rounded(eye.position), "forward": rounded(eye.direction), "up": [0.0, 1.0, 0.0]},
        "chase_anchor": {"position": rounded(np.array(CHASE_ANCHOR) - offset)},
        "muzzles": muzzles,
        "pods": pods,
        "mouths": [mouth(f"{pod}_{name}", np.array(at) * (flip, 1.0, 1.0) - offset, hull.SLIT_HALF_M, (pod,), corner_m=hull.SLIT_CORNER_M)
                   for pod, flip in (("l", -1.0), ("r", 1.0)) for name, at in hull.SLITS],
        "rcs": rcs,
        "collision": collision_entries(placed),
        "nav_lights": nav_lights(by_name, offset),
        "screens": {name: {key: rounded(screen[key]) for key in ("center", "size", "normal", "up")}
                    | {key: round(float(screen[key]), 5) for key in ("corner", "texels_per_m") if key in screen}
                    for name, screen in cockpit.screens(eye.position).items()},
        "target_dome": {"center": rounded(dome["center"]), "radius_m": round(float(dome["radius_m"]), 5)},
        "chunks": chunks,
    }


# --- build ------------------------------------------------------------------------------------------------------------------
def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the fighter into ``ctx.out_dir``.

    Options: ``spacing`` (m, the surface samples'), ``atlas_px``, ``texel_m``, ``occlusion``, ``far_mesh``.
    """
    spacing = float(ctx.option("spacing", DEFAULT_SPACING_M))
    if spacing <= 0.0:
        raise ValueError("spacing must be positive")
    placed, offset = centre(build_parts(STYLE, ctx, spacing))
    ctx.out_dir.mkdir(parents=True, exist_ok=True)
    cabin, light = cockpit.lit(np.array(hull.EYE) - offset)
    comments = (f"{ASSET_ID} generator v{GENERATOR_VERSION} seed {ctx.seed}",)
    # The light's square root keeps its dark steps fine in the 8 bits a vertex color has.
    paths = write_obj(ctx.out_dir / "cockpit_interior.obj", cabin, "cockpit_interior", comments, colors=np.sqrt(light))
    files = FighterFiles(ASSET_ID, GENERATOR_VERSION, STYLE, CHUNK_ORDER, chunk_of, TEXEL_M, extra_paths=tuple(paths), coat=COAT, far_mesh=True)
    return write_fighter(ctx, files, placed, offset, textured_parts(placed, offset, STYLE), lambda chunks: hardpoints(placed, offset, chunks))


__all__ = ["ASSET_ID", "CHUNK_ORDER", "GENERATOR_VERSION", "REFERENCE_LENGTH_M", "REFERENCE_MAPPING", "STYLE", "build", "build_parts", "chunk_of",
           "hardpoints", "markings_for", "missing", "patches", "surface_layouts"]
