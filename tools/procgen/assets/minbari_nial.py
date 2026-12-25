"""``minbari_nial``: the Minbari Nial heavy fighter, a pooled AI fighter the player can fly (docs/assets-fighters.md, "Nial").

The hull is the source model itself at 16 m (``parts/minbari_nial_source.py``): its shells, each a part, in the Nial's paint on the
Minbari texture pack (``styles/minbari_nial.py``) under the hexagonal grid (``layouts.nial``). Every output comes from the placed parts
through the faction fighters' shared writer (``faction_fighter``), so the mesh, the OBJ, the hardpoints and the chunks agree by
construction; the cockpit interior (``parts/nial_cockpit.py``) stands in the hull's own nose capsule.

Frame: x to starboard, y up, z aft from the foremost point (Godot's -Z ahead); x and y are zero on the ship's axis. The petalled bulb
leads. Round the axis, all in threes (one arm up, two down and out):

* the body, a spindle swelling to 2.55 m; twelve petals round the bow; the nose dome inside them, the one round window; its pointed
  tail, which glows (the gravitic drive);
* a rail along the body on each arm, bored at its bow end for a fusion cannon, running aft into a prong beside the tail;
* a wing web out from each rail to a tube along its outer edge, softly lit, that sweeps in to the rail aft;
* a paddle across the tube's bow with two open pods, a smaller one aft, and under that a pair of spindles, each with a small nozzle.

The port side is the starboard one mirrored (the model's two sides match within 3 mm), so the samples are exactly symmetric in x. Their
centroid's y and z are moved to the origin, so the hardpoints frame is the rendered frame. Class budget: a fighter, one 2 048 px atlas
with a 4 096 px normal map; the low texture set a mip level down, its glow map included.
"""

from __future__ import annotations

from collections.abc import Sequence
from typing import Any

import numpy as np

from ..core import bleed
from ..core.color import capture_albedo
from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Mesh
from ..core.obj import write_obj
from ..core.portable_math import hypot
from ..core.sampling import sample_mesh
from ..core.textured_mesh import TexturedPart, phase_steps
from ..core.textures import Marking
from ..parts import Collision, Part, layouts
from ..parts import minbari_nial_source as source
from ..parts.frazi import fitted_box
from ..parts.nial import at, radial_axes, radial_basis
from ..parts.nial_cockpit import NIAL_COCKPIT, cockpit_interior, cockpit_screens, cockpit_shade
from ..parts.propulsion import pilot_tags
from ..styles import Style
from ..styles.ea_civilian import lin
from ..styles.minbari_nial import (BLUE, CABIN_LAMP, DRIVE_SRGB, DRIVE_STRENGTH, GLOW_SRGB, HEX_M, HEX_TONE, NIAL, RIM_GLOW_STRENGTH, SCREEN_TINT,
                                   VIOLET)
from .faction_fighter import AREAL_DENSITY_KG_M2, FighterFiles, collision_entries, mass_properties, rounded, write_fighter
from .starfury_aurora import Placed, centre

ASSET_ID = "minbari_nial"
STYLE = NIAL
GENERATOR_VERSION = 3
TEXEL_M = 0.008  # the packer grows it until the hull fits the atlas
COCKPIT_NAME = "cockpit_interior.obj"
missing = source.missing

DEFAULT_SPACING_M = 0.06  # the surface samples' spacing: the centroid, the buried faces, the chunks, the inertia
CHASE_ANCHOR = (0.0, 3.6, 17.3)  # behind and above the centroid
CHUNK_ORDER = ("hull", "fin_top", "fin_l", "fin_r")
FIN_KINDS = ("web", "tube", "leaf", "pods")
MUZZLE_ORDER = ("top", "left", "right")  # a fusion cannon in each of the three rails round the bulb, taking turns
SECTOR_OF_GUN = {"top": "top", "left": "l", "right": "r"}
NAV_LIGHT_CLEARANCE_M = 0.12
NAV_LAMP_HEIGHT_M = 1.6
NAV_LAMP_RANGE_M = 4.5
NAV_CABIN_RANGE_M = 1.4

# --- the places on the model (its frame, meters) ----------------------------------------------------------------------------
LENGTH_M = source.LENGTH_M
UP, LOWER = source.SECTORS["top"], source.SECTORS["r"]  # the arms' planes round the axis: the lone fin's and the starboard one's
EYE = (0.0, -0.045, 1.4)  # on the axis behind the nose dome, a hand below it, so the window stands a little high in the view
WINDOW_TO_Z = 0.70  # the nose dome shows ahead of this, inside the petals
NOZZLE_IN_M = 0.03  # how far in from the spindles' ends their small nozzles' faces lie
MOUTH_DEPTH_M = {"tube": 0.20, "pods": 0.15}  # how deep the open bow ends of these run
MUZZLE_OUT_M = 0.02  # how far ahead of the bore's mouth a shot starts
MAIN_X, MAIN_Z, MAIN_R = 0.1, 16.0, 0.12
RETRO_X, RETRO_Z, RETRO_R = 0.25, 0.64, 0.12  # behind the window, close to the axis, so braking on one side hardly turns the ship; the lower
# paddles' pods draw it from their open bow ends, where it does not blind the pilot
BRAKE_XY, BRAKE_Z, BRAKE_R = ((2.74, -2.19), (3.27, -1.27)), 0.05, 0.16
DRIVE_Z = (14.3, 15.9)  # the tail's glow comes up between these
DRIVE_FROM_Z = 14.1  # and aft of this the tail is the drive's own material, whose light can follow the thrust
HEX_TO_Z = 9.0  # the body wears its hexagons as far aft as this: beyond, it is as thin as they are
PRONG_Z = (9.0, 13.5)  # and the rails turn from the body's pale to the prongs' blue between these

# The collision boxes: each part cut across z at these places, each piece in a box square to its arm.
BODY_RUNS = (0.27, 1.6, 7.4, 16.0)
ARM_RUNS = {"rail": (1.5, 7.0, 16.0), "tube": (0.6, 5.6, 8.9, 13.1), "web": (1.2, 5.6, 8.0, 12.5), "leaf": (0.4, 2.9, 5.7), "pods": (0.0, 1.8),
            "tail_leaf": (9.0, 13.6), "spindles": (9.7, 12.2)}  # fmt: skip


# --- parts ------------------------------------------------------------------------------------------------------------------
def _mesh(tris: np.ndarray, role: np.ndarray, style: Style) -> Mesh:
    """Faces as a smooth-shaded mesh in their roles' paints; a crease shades hard, as the model's shape asks."""
    skin = source.skin(tris).reshape(-1, 6)
    keys = np.column_stack([np.round(skin[:, :3] / 1e-4), np.round(skin[:, 3:] / 0.02)]).astype(np.int64)
    _, first, faces = np.unique(keys, axis=0, return_index=True, return_inverse=True)
    names = sorted(set(role))
    index = {name: k for k, name in enumerate(names)}
    return Mesh(skin[first, :3], faces.reshape(-1, 3), np.array([index[r] for r in role]), tuple(style.material(r) for r in names),
                vertex_normal=skin[first, 3:])


def _cut(tris: np.ndarray, z0: float, z1: float) -> np.ndarray:
    """The points that bound the faces' share between two planes across z: their corners there and where their edges cross."""
    corners = tris.reshape(-1, 3)
    out = [corners[(corners[:, 2] >= z0) & (corners[:, 2] <= z1)]]
    a, b = corners, np.roll(tris, -1, axis=1).reshape(-1, 3)
    for z in (z0, z1):
        cross = (a[:, 2] - z) * (b[:, 2] - z) < 0.0
        t = (z - a[cross, 2]) / (b[cross, 2] - a[cross, 2])
        out.append(a[cross] + t[:, None] * (b[cross] - a[cross]))
    return np.concatenate(out)


def _boxes(tris: np.ndarray, runs: Sequence[float], basis: np.ndarray) -> list[Collision]:
    single = len(runs) == 2
    return [fitted_box(_cut(tris, z0, z1), "" if single else str(k), basis) for k, (z0, z1) in enumerate(zip(runs, runs[1:], strict=False))]


def _roles(kind: str, tris: np.ndarray) -> np.ndarray:
    """Each face's paint role on a part of ``kind``."""
    paint = {"body": "body", "nose": "canopy_glass", "petals": "petal", "tube": "edge", "pods": "hull_dark", "spindles": "hull_dark"}.get(kind, "hull")
    role = np.full(len(tris), paint, dtype=object)
    if kind in MOUTH_DEPTH_M:
        role[source.mouths(tris, MOUTH_DEPTH_M[kind])] = "mouth"
    if kind == "body":
        role[tris[..., 2].min(axis=1) > DRIVE_FROM_Z] = "drive_skin"
    if kind == "spindles":
        n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
        end = float(tris[..., 2].max())
        role[(np.ptp(tris[..., 2], axis=1) < 1e-3) & (tris[..., 2].mean(axis=1) < end - 0.01) & (tris[..., 2].mean(axis=1) > end - NOZZLE_IN_M) & (n[:, 2] > 0.0)] = "nozzle_glow"
    return role


def _part(name: str, tris: np.ndarray, style: Style) -> Part:
    kind = name.rpartition("_")[0] or name
    if kind == "rail":
        drawn, role, _ = source.bored(tris)
        role = np.where(role == "skin", "hull", role)
    else:
        drawn = tris[tris[..., 2].min(axis=1) < source.NOSE_SEEN_TO_Z] if kind == "nose" else tris
        role = _roles(kind, drawn)
    if kind == "body":
        boxes = _boxes(tris, BODY_RUNS, np.eye(3))
    elif kind in ARM_RUNS:
        boxes = _boxes(tris, ARM_RUNS[kind], radial_basis(source.SECTORS[name.rpartition("_")[2]]))
    else:
        boxes = []  # the nose and the petals stand in the body's first box
    return Part(name, _mesh(drawn, role, style), collision=boxes)


def _buried(points: np.ndarray, own: str, solids: dict[str, np.ndarray]) -> np.ndarray:
    """Which of a part's points lie inside another part of the model. A part of several closed shells is told apart by shell."""
    out = np.zeros(len(points), dtype=bool)
    for name, tris in solids.items():
        if name.split("#")[0] == own:
            continue
        lo, hi = tris.min(axis=(0, 1)), tris.max(axis=(0, 1))
        near = np.flatnonzero(~out & np.all((points > lo) & (points < hi), axis=1))
        if len(near):
            out[near] = bleed.inside(points[near], tris)
    return out


def _solids() -> dict[str, np.ndarray]:
    """The model's closed shells, whole, for the burial test: a part of several shells as ``name#k``."""
    out = {}
    for name, tris in source.shells().items():
        for k, shell in enumerate(source.split(tris)):
            if name != "petals":  # their roots are open inside the body
                out[f"{name}#{k}"] = shell
    return out


def build_parts(style: Style, ctx: BuildContext, spacing: float) -> list[Placed]:
    """Every part, sampled: samples inside another part are dropped, and the port side is the starboard one mirrored."""
    shells, solids = source.shells(), _solids()
    names = [n for n in shells if not n.endswith("_l")]
    surface = layouts.nial(HEX_M, HEX_TONE, HEX_TO_Z, source.SECTORS)
    out = []
    for name in names:
        part = _part(name, shells[name], style)
        side = name.endswith("_r")
        if name in surface:
            part = part.with_seams(surface[name])
        samples = sample_mesh(part.mesh, spacing, ctx.rng("surface", name))
        samples = samples.subset(~_buried(samples.positions, name, solids))
        if side:
            out += [Placed(part, samples), Placed(part.mirrored("x").renamed(f"{name[:-2]}_l"), samples.mirrored("x"))]
        else:
            out.append(Placed(part, samples.symmetrized("x")))
    return out


def chunk_of(part_name: str) -> str:
    """The break-up chunk a part belongs to: a fin with its tube, its paddle and its pods; everything else the hull."""
    kind, _, side = part_name.rpartition("_")
    return f"fin_{side}" if kind in FIN_KINDS else "hull"


def showing_area(placed: list[Placed], spacing: float) -> float:
    """The hull's showing skin, for its mass: the model's shells overlap, and what one buries inside another is not hull."""
    return sum(len(p.samples) for p in placed if p.hull and p.samples is not None) * spacing * spacing


# --- paint ----------------------------------------------------------------------------------------------------------------
IRIDESCENT_WAVE_M = 2.5  # how far along the hull the purple comes and goes


def violet_cover(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """Where the iridescence turns purple over the pale body: soft waves along the hull and round it, more on the faces turned up,
    so the purple comes and goes with no line between it and the pale (Q108: the pale stays the main colour)."""
    p = np.asarray(points, dtype=float)
    n = np.asarray(normals, dtype=float)
    wave = np.sin(p[:, 2] * (2.0 * np.pi / IRIDESCENT_WAVE_M) + 1.3 * np.arctan2(p[:, 1], p[:, 0]))
    v = 0.3 + 0.25 * n[:, 1] - 0.15 * n[:, 2] + 0.5 * wave
    return np.clip(v, 0.0, 1.0) ** 1.5


def _rise(x: np.ndarray, span: tuple[float, float]) -> np.ndarray:
    """0 to 1 across ``span``, easing at both ends."""
    t = np.clip((np.asarray(x, dtype=float) - span[0]) / (span[1] - span[0]), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def blue_cover(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """The wing webs: blue, paling a little towards their faces turned up."""
    n = np.asarray(normals, dtype=float)
    return np.clip(1.0 - 0.15 * np.maximum(n[:, 1], 0.0), 0.0, 1.0)


RIM_LAMP_STEP_M = 0.25  # lamps along a tube: their pools run together into one soft line
RIM_LAMP_OUT_M = 0.25  # how far outside the tube's outer face each lamp sits, shining back at it
RIM_LAMP_RANGE_M = 0.54
RIM_LAMP_SHARE = 0.45  # of the tube's light each lamp gives, since about two reach every place


def rim_lamps(theta: float) -> list[np.ndarray]:
    """Where the lamps that light a fin's tube from within sit: along its outer face, every ``RIM_LAMP_STEP_M``."""
    r, _ = radial_axes(theta)
    p = source.shells()["tube_r"].reshape(-1, 3)
    out_at, z = p @ radial_axes(LOWER)[0], p[:, 2]
    stations = np.unique(np.round(z, 1))
    outer = [out_at[np.abs(z - s) < 0.12].max() for s in stations]
    zs = np.arange(1.0, 12.9, RIM_LAMP_STEP_M)
    return [at(theta, rho + RIM_LAMP_OUT_M, 0.0, s, 0.0)[0] for rho, s in zip(np.interp(zs, stations, outer), zs, strict=True)]


def markings_for(placed: list[Placed], offset: np.ndarray) -> dict[str, tuple[Marking, ...]]:
    """What the maps paint on each part beyond its hexagons (centred frame): the purple of the iridescence in waves over the pale
    parts, the wing webs and the tail's prongs blue with a touch of it, the drive's light on the body's tail, and the tubes' soft
    glow, a soft line of light that breaks on the hexagons' seams."""
    violet, blue = capture_albedo(VIOLET), capture_albedo(BLUE)
    off = np.asarray(offset, dtype=float)
    out: dict[str, tuple[Marking, ...]] = {}
    for p in placed:
        name = p.part.name
        kind, _, sector = name.rpartition("_")
        if kind == "tube":
            r, _ = radial_axes(source.SECTORS[sector])
            out[name] = tuple(Marking.flood(name, lamp - off, -r, 80.0, 25.0, RIM_LAMP_RANGE_M, lin(GLOW_SRGB), RIM_LAMP_SHARE * RIM_GLOW_STRENGTH)
                              for lamp in rim_lamps(source.SECTORS[sector]))
        elif kind == "web":
            out[name] = (Marking.paint(name, blue, blue_cover), Marking.paint(name, violet, lambda q, n: 0.25 * violet_cover(q, n)))
        elif kind == "rail":
            out[name] = (Marking.paint(name, violet, violet_cover), Marking.paint(name, blue, lambda q, n: _rise(q[:, 2] + off[2], PRONG_Z)))
        elif name == "body":
            out[name] = (Marking.paint(name, violet, violet_cover),
                         Marking.glow(name, lin(DRIVE_SRGB), DRIVE_STRENGTH, lambda q, n: _rise(q[:, 2] + off[2], DRIVE_Z)))
        elif kind in ("leaf", "tail_leaf"):
            out[name] = (Marking.paint(name, violet, violet_cover),)
    return out


def textured_parts(placed: list[Placed], offset: np.ndarray) -> list[TexturedPart]:
    """The hull parts as the textured mesh takes them: mesh, panel phase, markings and drawn surface; no livery."""
    marks = markings_for(placed, offset)
    return [TexturedPart(p.part.mesh, phase_steps(p.part.name, True), marks.get(p.part.name, ()), p.part.name, 0, p.part.seams)
            for p in placed if p.hull]


# --- hardpoints -----------------------------------------------------------------------------------------------------------
def muzzle(gun: str) -> np.ndarray:
    """Where a cannon's shots start: just ahead of its bore's mouth, square on the arm's plane."""
    sector = SECTOR_OF_GUN[gun]
    _, _, mouth = source.bored(source.shells()["rail_r" if sector != "top" else "rail_top"])
    return at(source.SECTORS[sector], float(hypot(mouth[0], mouth[1])), 0.0, mouth[2] - MUZZLE_OUT_M, 0.0)[0]


def _rcs_ports(offset: np.ndarray) -> list[tuple[str, str, np.ndarray, np.ndarray]]:
    """Cosmetic RCS ports (centred frame): on the lower paddles' two tips and their outer faces, on the small aft paddles' tips, and
    outboard on the body; the port side mirrors starboard. The pods' open bow ends draw the braking."""
    r, t = radial_axes(LOWER)
    starboard = (
        ("tip_u", at(LOWER, 3.29, 1.68, 1.7, 0.0)[0], t), ("tip_d", at(LOWER, 3.29, -1.68, 1.7, 0.0)[0], -t),
        ("tip_x", at(LOWER, 3.77, 0.0, 1.8, 0.0)[0], r), ("tail_u", at(LOWER, 1.24, 0.68, 10.6, 0.0)[0], t),
        ("tail_d", at(LOWER, 1.24, -0.68, 10.6, 0.0)[0], -t), ("body_x", np.array([1.26, 0.0, 3.2]), np.array([1.0, 0.0, 0.0])),
    )  # fmt: skip
    out = []
    for side, sign in (("r", 1.0), ("l", -1.0)):
        flip = np.array([sign, 1.0, 1.0])
        for place, where, exhaust in starboard:
            out.append((f"{side}_{place}", side, np.asarray(where) * flip - offset, np.asarray(exhaust) * flip))
    return out


def screens(eye: np.ndarray) -> dict[str, Any]:
    """The cockpit's screens in the hardpoints' rounding, so the game builds them where the interior's cartouches expect them."""
    tint = lin(SCREEN_TINT)
    out = {}
    for name, screen in cockpit_screens(NIAL_COCKPIT, eye, tint).items():
        out[name] = {key: rounded(v) if isinstance(v, list) else round(float(v), 5) for key, v in screen.items()}
    return out


def hardpoints(placed: list[Placed], offset: np.ndarray, spacing: float, chunks: list[dict[str, Any]]) -> dict[str, Any]:
    """The hardpoints document (centred Godot frame) from the placed parts; ``chunks`` are the ``write_chunks`` entries."""
    lo, hi = Mesh.concatenate(p.part.mesh for p in placed if p.hull).bounds()
    thrust_y = -float(offset[1])
    mass = mass_properties(placed, thrust_y, area=showing_area(placed, spacing))
    pods = []
    for name, side, sign in (("l", "left", -1.0), ("r", "right", 1.0)):
        main = np.array([sign * MAIN_X, 0.0, MAIN_Z]) - offset
        retro = np.array([sign * RETRO_X, 0.0, RETRO_Z]) - offset
        pods.append({
            "name": name,
            "side": side,
            "center": rounded(0.5 * (main + retro)),
            "main": {"position": rounded(main), "exhaust": rounded((0.0, 0.0, 1.0)), "radius": MAIN_R},
            "retro": {"position": rounded(retro), "exhaust": rounded((0.0, 0.0, -1.0)), "radius": RETRO_R},
        })
    rcs = [{"name": n, "pod": pod, "position": rounded(where), "exhaust": rounded(ex), "tags": pilot_tags(where, ex, mass.center_of_mass)}
           for n, pod, where, ex in _rcs_ports(offset)]
    rcs += [{"name": f"{pod}_brake_{k}", "pod": pod, "position": rounded(np.array([sign * x, y, BRAKE_Z]) - offset), "exhaust": [0.0, 0.0, -1.0],
             "tags": ["retro"], "radius": BRAKE_R} for pod, sign in (("r", 1.0), ("l", -1.0)) for k, (x, y) in enumerate(BRAKE_XY)]
    muzzles = [{"name": n, "position": rounded(muzzle(n) - offset), "direction": [0.0, 0.0, -1.0]} for n in MUZZLE_ORDER]

    def fin_joint(sector: str) -> np.ndarray:
        return at(source.SECTORS[sector], 1.0, 0.0, 6.3, 0.0)[0] - offset

    joints = {"hull": np.array([0.0, thrust_y, 0.0]), **{f"fin_{s}": fin_joint(s) for s in ("top", "l", "r")}}
    eye = np.array(EYE) - offset
    r, _ = radial_axes(LOWER)
    tip = at(LOWER, 3.42, 1.55, 1.7, 0.0)[0] + NAV_LIGHT_CLEARANCE_M * r - offset
    top = at(UP, 3.765 + NAV_LIGHT_CLEARANCE_M, 0.0, 1.7, 0.0)[0] - offset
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
        "cockpit_camera": {"position": rounded(eye), "forward": [0.0, 0.0, -1.0], "up": [0.0, 1.0, 0.0]},
        "chase_anchor": {"position": list(CHASE_ANCHOR)},
        "screens": screens(eye),
        "muzzles": muzzles,
        "weapons": [{"name": "guns", "kind": "gun", "weapon": "nial_fusion", "muzzles": list(MUZZLE_ORDER)}],
        "pods": pods,
        "rcs": rcs,
        "collision": collision_entries(placed),
        "nav_lights": {
            "port": rounded(tip * np.array([-1.0, 1.0, 1.0])),
            "starboard": rounded(tip),
            "top": rounded(top),
            "top_lamp": rounded(top + np.array([0.0, NAV_LAMP_HEIGHT_M, 0.0])),
            "top_lamp_range_m": NAV_LAMP_RANGE_M,
            "cabin": rounded(eye),
            "cabin_range_m": NAV_CABIN_RANGE_M,
            "cabin_color": list(CABIN_LAMP),
        },
        "chunks": [{**c, "joint": rounded(joints[c["name"]])} for c in chunks],
    }


# --- build ------------------------------------------------------------------------------------------------------------------
def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the fighter into ``ctx.out_dir``.

    Options: ``spacing`` (m, the surface samples'), ``atlas_px``, ``texel_m``, ``occlusion``, ``far_mesh``.
    """
    spacing = float(ctx.option("spacing", DEFAULT_SPACING_M))
    if spacing <= 0.0:
        raise ValueError("spacing must be positive")
    if reason := missing():
        raise FileNotFoundError(f"{ASSET_ID}: {reason}")
    placed, offset = centre(build_parts(STYLE, ctx, spacing))
    ctx.out_dir.mkdir(parents=True, exist_ok=True)
    interior = cockpit_interior(NIAL_COCKPIT, np.array(EYE) - offset, STYLE)
    comments = (f"{ASSET_ID} generator v{GENERATOR_VERSION} seed {ctx.seed}",)
    cabin = tuple(write_obj(ctx.out_dir / COCKPIT_NAME, interior, "cockpit_interior", comments, colors=np.sqrt(cockpit_shade(NIAL_COCKPIT, interior, np.array(EYE) - offset))))
    files = FighterFiles(ASSET_ID, GENERATOR_VERSION, STYLE, CHUNK_ORDER, chunk_of, TEXEL_M, extra_files={"cockpit_mesh": COCKPIT_NAME},
                         extra_paths=cabin, far_mesh=True)
    return write_fighter(ctx, files, placed, offset, textured_parts(placed, offset), lambda chunks: hardpoints(placed, offset, spacing, chunks))


__all__ = ["ASSET_ID", "CHUNK_ORDER", "COCKPIT_NAME", "EYE", "GENERATOR_VERSION", "LENGTH_M", "MUZZLE_ORDER", "STYLE", "build", "build_parts", "chunk_of",
           "hardpoints", "markings_for", "missing", "muzzle", "showing_area", "violet_cover"]
