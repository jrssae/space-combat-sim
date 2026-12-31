"""``narn_frazi``: the Narn Frazi heavy fighter, a pooled AI fighter (M10-T38; docs/assets-capital.md, "Frazi").

Composition only: the hull is the source model's own faces (``parts/narn_frazi_source.py``, ``parts/narn_frazi_hull.py``; Q255) at 22 m, in the
Frazi's paint on the Narn texture pack (``styles/narn_frazi.py``), the surface drawn by ``layouts.frazi()``, the pilot's cockpit from
``parts/narn_frazi_cockpit.py``, and every output derived from the placed parts by the faction fighters' shared writer
(``faction_fighter``), so the mesh, the OBJ, the hardpoints and the chunks agree by construction.

Authored frame, meters: x to starboard, y up from the model's middle, z aft from the wing prongs' tips (Godot's -Z forward):

* a flat arrowhead 11.0 m across at its corners (z = 11.5), a long prong a side ahead of it and one behind;
* the cockpit in the forward notch, its faceted canopy rising into the body; a gun housing either side of it with a long barrel
  forward; a round tank under each, a toothed retro port in its face;
* in the aft notch two engine boxes with an oval nozzle and two toothed jets each, the spine between them; a fin on each aft prong,
  bent like a ">" from ahead, its lamps on the inside.

The sample set is exactly mirror-symmetric in x; the samples' centroid's y and z are moved to the origin, so the hardpoints frame
equals the rendered frame. Class budget (M10 Q38): a fighter, one 2 048 px atlas with a 4 096 px normal map; the low texture set a
mip level down, its glow map included (Q52).
"""

from __future__ import annotations

from typing import Any

import numpy as np

from ..core.color import capture_albedo
from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Mesh
from ..core.obj import write_obj
from ..core.portable_math import hypot
from ..core.sampling import sample_mesh
from ..core.textured_mesh import TexturedPart, phase_steps
from ..core.textures import Marking, value_noise
from ..parts import Part, layouts
from ..parts import narn_frazi_cockpit as cockpit
from ..parts import narn_frazi_hull as hull
from ..parts.mouths import mouth
from ..parts.narn_frazi_source import missing
from ..parts.propulsion import pilot_tags
from ..styles import Style
from ..styles.ea_civilian import lin
from ..styles.narn_frazi import CHEVRON, FIN_LIGHT, FIN_LIGHT_STRENGTH, FRAZI, LINE, PALE, STREAK, STREAK_COVER
from .faction_fighter import FighterFiles, collision_entries, mass_properties, rounded, write_fighter
from .starfury_aurora import Placed, centre

ASSET_ID = "narn_frazi"
STYLE = FRAZI
GENERATOR_VERSION = 4
TEXEL_M = 0.012  # the packer grows it until the hull fits the atlas

# The source model: its file's axes onto (right, up, aft) at the built length, for the scores.
REFERENCE_LENGTH_M = 22.0
REFERENCE_MAPPING = ("-x", "+z", "+y")

DEFAULT_SPACING_M = 0.08  # the surface samples' spacing: the centroid, the chunks, the inertia
CHASE_ANCHOR = (0.0, 5.0, 23.0)  # behind and above the centroid
CHUNK_ORDER = ("hull", "wing_l", "wing_r", "engine_l", "engine_r")
MUZZLE_ORDER = ("left", "right")  # the two barrels take turns (ALTERNATING)
POD_SIDES = (("l", "left"), ("r", "right"))
WING_ROOT = (1.8, 0.5, 10.0)  # where a wing leaves the body: its chunk's joint, the delta damage layout's wing line
NAV_LIGHT_CLEARANCE_M = 0.12
NAV_LAMP_HEIGHT_M = 2.8
NAV_LAMP_RANGE_M = 7.0
NAV_CABIN_RANGE_M = 1.8
SHOWING_SKIN_M2 = 530.0  # the hull that shows, for the mass (44 t): the model's shells overlap, and some faces are drawn from both sides
SIDE_PORT = (4.79, 0.32, 14.1)  # the sideways jet: on the wing's edge abeam of the ribs beside the engine


def build_parts(style: Style, ctx: BuildContext, spacing: float) -> list[Placed]:
    """Every part in the authored frame, sampled, the port side mirrored from the starboard one (so the set is exactly symmetric)."""
    surface = layouts.frazi(hull.OUTLINE)

    def sampled(part: Part) -> Any:
        return sample_mesh(part.mesh, spacing, ctx.rng("surface", part.name))

    middle, starboard = hull.parts(style)
    out = []
    for part in middle:
        placed = part.renamed(part.name, group="hull").with_seams(surface[part.name].mirrored_too())
        out.append(Placed(placed, sampled(placed).symmetrized("x")))
    for part in starboard:
        right = part.renamed(f"{part.name}_r")
        if part.name != "gun":
            right = right.with_seams(surface[right.name])
        samples = sampled(right)
        out += [Placed(right, samples), Placed(right.mirrored("x").renamed(f"{part.name}_l"), samples.mirrored("x"))]
    interior = Part("cockpit_interior", cockpit.interior(hull.EYE, style), group="hull")
    return [*out, Placed(interior, None, hull=False)]


def chunk_of(part_name: str) -> str:
    """The break-up chunk a part belongs to: a wing and its fin, an engine and its nozzle, everything else the hull."""
    kind, _, side = part_name.rpartition("_")
    if kind in ("wing", "fin"):
        return f"wing_{side}"
    if kind == "engine":
        return f"engine_{side}"
    return "hull"


# --- paint ----------------------------------------------------------------------------------------------------------------
# The pale panel on the top and the belly (authored frame), across the body and both wings: a green band ahead of it and one behind,
# a narrow green edge outboard, as the stills show it.
PANEL_Z = (7.75, 12.55)
FRAME_M = 0.34  # the green edge's width inside the outline
LINE_M = 0.26  # the dark line round the panel
# One bold chevron a side, its point outboard and its two tips turned back in: its outline, (x, z), placed from both stills.
CHEVRON_OUTLINE = ((1.65, 10.0), (3.5, 8.55), (4.4, 10.45), (3.1, 12.3), (2.45, 11.55), (3.0, 11.68), (3.78, 10.45), (3.28, 9.42))
# The fins wear the hull's scheme too: a pale panel inset from their edges inside a green border.
FIN_FRAME_M, FIN_LINE_M = 0.3, 0.1
# The orange mark on the upper half of each fin's outer face, traced from the second still: three broken strokes, each a line of
# (z, y) points and its width.
FIN_MARK = (
    (((18.04, 1.56), (17.79, 1.13), (18.6, 0.98)), 0.15),
    (((18.53, 1.28), (18.7, 1.59), (19.01, 1.26), (19.22, 1.59), (19.46, 1.42), (19.68, 1.8)), 0.11),
    (((19.13, 0.96), (20.2, 1.19), (20.01, 1.54)), 0.21),
)  # fmt: skip
# The pale plates' streaks (across, along) in meters, and each layer's share: smears, runs, fine lines.
STREAK_LAYERS = (((0.75, 2.6), 0.46), ((0.24, 2.0), 0.40), ((0.07, 1.6), 0.14))
# The red light on each fin's inner face (Q114): three floods standing off the lamp blocks at the fin's root, so the light is brightest
# there and fades toward the tips and the edges.
FIN_FLOOD_X, FIN_FLOOD_Z = 1.3, (17.2, 18.7, 20.2)
FIN_FLOOD_RANGE_M = 4.4
FIN_FLOOD_CONE_DEG = (88.0, 10.0)  # outer, inner


def _within(values: np.ndarray, lo: float, hi: float, soft: float = 0.05) -> np.ndarray:
    return np.clip((np.minimum(values - lo, hi - values)) / soft + 0.5, 0.0, 1.0)


def _polygon_inset(x: np.ndarray, y: np.ndarray, outline: tuple[tuple[float, float], ...]) -> np.ndarray:
    """How far inside a closed outline each point lies, meters (negative outside it)."""
    inside = np.zeros(len(x), dtype=bool)
    near = np.full(len(x), np.inf)
    for (ax, ay), (bx, by) in zip(outline, (*outline[1:], outline[0]), strict=True):
        dx, dy = bx - ax, by - ay
        t = np.clip(((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy), 0.0, 1.0)
        near = np.minimum(near, hypot(x - ax - t * dx, y - ay - t * dy))
        if ay != by:
            crosses = (ay > y) != (by > y)
            inside ^= crosses & (x < ax + (y - ay) * dx / dy)
    return np.where(inside, near, -near)


def _panel_inset(a: np.ndarray) -> np.ndarray:
    """How far inside the pale panel each point lies (authored frame, meters; negative outside it)."""
    x, z = np.abs(a[:, 0]), a[:, 2]
    edge = np.interp(z, [p[0] for p in hull.OUTLINE], [p[1] for p in hull.OUTLINE]) - FRAME_M
    return np.minimum.reduce([edge - x, z - PANEL_Z[0], PANEL_Z[1] - z])


def _faces_up_or_down(normals: np.ndarray) -> np.ndarray:
    return (np.abs(normals[:, 1]) > 0.3).astype(float)


def line_cover(points: np.ndarray, normals: np.ndarray, offset: np.ndarray) -> np.ndarray:
    """The dark line round the pale panel, laid under it so only its rim shows (centered frame)."""
    return _within(_panel_inset(points + offset), -LINE_M, 99.0) * _faces_up_or_down(normals)


def panel_cover(points: np.ndarray, normals: np.ndarray, offset: np.ndarray) -> np.ndarray:
    """The pale panel inside the green frame, on the top and the belly (centered frame)."""
    return _within(_panel_inset(points + offset), 0.0, 99.0) * _faces_up_or_down(normals)


def chevron_cover(points: np.ndarray, normals: np.ndarray, offset: np.ndarray) -> np.ndarray:
    """Where the chevrons lie (centered frame): one bold chevron a side on the panel, its point outboard, top and belly."""
    a = points + offset
    return _within(_polygon_inset(np.abs(a[:, 0]), a[:, 2], CHEVRON_OUTLINE), 0.0, 99.0) * _faces_up_or_down(normals)


def fin_cover(points: np.ndarray, normals: np.ndarray, offset: np.ndarray, inset: float) -> np.ndarray:
    """What lies more than ``inset`` inside a fin's outline, on its two broad faces (centered frame)."""
    a = points + offset
    return _within(_polygon_inset(a[:, 1], a[:, 2], hull.FIN), inset, 99.0) * (np.abs(normals[:, 0]) > 0.5)


def fin_mark_cover(points: np.ndarray, normals: np.ndarray, offset: np.ndarray) -> np.ndarray:
    """The orange mark on a fin's outer face (centered frame)."""
    a = points + offset
    inset = np.full(len(a), -np.inf)
    for line, width in FIN_MARK:
        for (az, ay), (bz, by) in zip(line[:-1], line[1:], strict=True):
            dz, dy = bz - az, by - ay
            long = hypot(dz, dy)
            along = ((a[:, 2] - az) * dz + (a[:, 1] - ay) * dy) / long
            off = np.abs((a[:, 2] - az) * dy - (a[:, 1] - ay) * dz) / long
            inset = np.maximum(inset, np.minimum(0.5 * width - off, np.minimum(along, long - along)))
        for z, y in line[1:-1]:  # the corners between the strokes
            inset = np.maximum(inset, 0.5 * width - hypot(a[:, 2] - z, a[:, 1] - y))
    return _within(inset, 0.0, 99.0) * (normals[:, 0] * np.sign(a[:, 0]) > 0.5)


def streak_cover(points: np.ndarray, offset: np.ndarray, across: int) -> np.ndarray:
    """How dark the pale plates are streaked, fore and aft (centered frame); ``across`` is the axis the streaks lie side by side on."""
    a = points + offset
    total = np.zeros(len(a))
    for layer, ((wide, long), share) in enumerate(STREAK_LAYERS):
        flat = np.column_stack([a[:, across] / wide, a[:, 2] / long, np.zeros(len(a))])
        total += share * value_noise(flat, 1.0, 71 + layer)
    return STREAK_COVER * np.clip((total - 0.46) / 0.3, 0.0, 1.0)


def fin_floods(sign: float) -> list[tuple[np.ndarray, np.ndarray]]:
    """Where the floods that light a fin's inner face stand and which way they shine (authored frame): inboard of its root, shining out
    at it, so only the face toward the other fin catches the red."""
    return [(np.array([sign * FIN_FLOOD_X, hull.FIN_ROOT_Y, z]), np.array([sign, 0.0, 0.0])) for z in FIN_FLOOD_Z]


def markings_for(placed: list[Placed], offset: np.ndarray) -> dict[str, tuple[Marking, ...]]:
    """What the maps paint on each part beyond its plating (centered frame): soot behind each nozzle and round each jet and retro port; on
    the body and the wings the pale panel inside the green frame, its dark line and the orange chevrons; on the fins a pale panel in a
    green border, an orange mark on the outer faces and the red light on the inner ones; every pale panel is streaked fore and aft."""
    off = np.asarray(offset, dtype=float)
    line, panel, streak, chevron = (capture_albedo(c) for c in (LINE, PALE, STREAK, CHEVRON))
    light = lin(FIN_LIGHT)
    out: dict[str, list[Marking]] = {}
    for p in placed:
        name, kind = p.part.name, p.part.name.rpartition("_")[0]
        marks = out.setdefault(name, [])
        if kind == "engine":
            for point, radius, length, strength in (("main", 0.5, 0.4, 0.8), ("jet_up", 0.2, 0.25, 0.6), ("jet_down", 0.2, 0.25, 0.6)):
                a = p.part.anchor(point)
                marks.append(Marking.soot(name, a.position, a.direction, radius, length, strength))
        elif kind == "tank":
            a = p.part.anchor("retro")
            marks.append(Marking.soot(name, a.position, a.direction, 0.25, 0.25, 0.6))
        elif kind == "wing" or name == "body":
            marks.append(Marking.paint(name, line, lambda q, n: line_cover(q, n, off)))
            marks.append(Marking.paint(name, panel, lambda q, n: panel_cover(q, n, off)))
            marks.append(Marking.paint(name, streak, lambda q, n: panel_cover(q, n, off) * streak_cover(q, off, 0)))
            marks.append(Marking.paint(name, chevron, lambda q, n: chevron_cover(q, n, off)))
        elif kind == "fin":
            marks.append(Marking.paint(name, line, lambda q, n: fin_cover(q, n, off, FIN_FRAME_M - FIN_LINE_M)))
            marks.append(Marking.paint(name, panel, lambda q, n: fin_cover(q, n, off, FIN_FRAME_M)))
            marks.append(Marking.paint(name, streak, lambda q, n: fin_cover(q, n, off, FIN_FRAME_M) * streak_cover(q, off, 1)))
            marks.append(Marking.paint(name, chevron, lambda q, n: fin_mark_cover(q, n, off)))
            marks += [Marking.flood(name, lamp - off, direction, *FIN_FLOOD_CONE_DEG, FIN_FLOOD_RANGE_M, light, FIN_LIGHT_STRENGTH)
                      for lamp, direction in fin_floods(-1.0 if name.endswith("_l") else 1.0)]
    return {name: tuple(marks) for name, marks in out.items() if marks}


def textured_parts(placed: list[Placed], offset: np.ndarray) -> list[TexturedPart]:
    """The hull parts as the textured mesh takes them: mesh, panel phase, markings and drawn surface; no livery."""
    marks = markings_for(placed, offset)
    return [TexturedPart(p.part.mesh, phase_steps(p.part.name, True), marks.get(p.part.name, ()), p.part.name, 0, p.part.seams)
            for p in placed if p.hull]


# --- hardpoints -----------------------------------------------------------------------------------------------------------
def _rcs_ports(by_name: dict[str, Part], offset: np.ndarray) -> list[tuple[str, str, np.ndarray, np.ndarray, float]]:
    """The maneuvering jets (centered frame): the toothed knobs above and below each engine box, and a small port on each wing's edge."""
    out = []
    for side, sign in (("r", 1.0), ("l", -1.0)):
        for place in ("jet_up", "jet_down"):
            a = by_name[f"engine_{side}"].anchor(place)
            out.append((f"{side}_{place}", side, a.position, a.direction, hull.JET_RADIUS_M))
        flip = np.array([sign, 1.0, 1.0])
        out.append((f"{side}_side", side, np.array(SIDE_PORT) * flip - offset, np.array([sign, 0.0, 0.0]), 0.06))
    return out


def hardpoints(placed: list[Placed], offset: np.ndarray, chunks: list[dict[str, Any]]) -> dict[str, Any]:
    """The hardpoints document (centered Godot frame) from the placed parts; ``chunks`` are the ``write_chunks`` entries."""
    by_name = {p.part.name: p.part for p in placed}
    lo, hi = Mesh.concatenate(p.part.mesh for p in placed if p.hull).bounds()
    thrust_y = float(np.mean([by_name[f"engine_{s}"].anchor("main").position[1] for s, _ in POD_SIDES]))
    mass = mass_properties(placed, thrust_y, SHOWING_SKIN_M2)

    pods = []
    for name, side in POD_SIDES:
        engine = by_name[f"engine_{name}"]
        main, retro = engine.anchor("main"), by_name[f"tank_{name}"].anchor("retro")
        pods.append({
            "name": name,
            "side": side,
            "center": rounded(engine.anchor("center").position),
            "main": {"position": rounded(main.position), "exhaust": rounded(main.direction), "radius": hull.NOZZLE_HALF_M[1]},
            "retro": {"position": rounded(retro.position), "exhaust": rounded(retro.direction), "radius": hull.RETRO_RADIUS_M},
        })
    rcs = [{"name": n, "pod": pod, "position": rounded(at), "exhaust": rounded(ex), "tags": pilot_tags(at, ex, mass.center_of_mass), "radius": r}
           for n, pod, at, ex, r in _rcs_ports(by_name, offset)]
    # The oval slot in each engine's box, where its flare is widest; it lies tilted as the box does.
    lean = np.radians(hull.NOZZLE_LEAN_DEG)
    mouths = [mouth(f"{s}_slot", by_name[f"engine_{s}"].anchor("main").position, hull.NOZZLE_MOUTH_HALF_M, (s,), corner_m=hull.NOZZLE_MOUTH_HALF_M[1],
                    up=(sign * -np.sin(lean), np.cos(lean), 0.0)) for s, sign in (("l", -1.0), ("r", 1.0))]
    muzzles = [{"name": n, "position": rounded(by_name[f"gun_{s}"].anchor("muzzle").position), "direction": rounded(by_name[f"gun_{s}"].anchor("muzzle").direction)}
               for n, s in zip(MUZZLE_ORDER, ("l", "r"), strict=True)]
    joints = {"hull": np.array([0.0, thrust_y, 0.0])}
    for s, sign in (("l", -1.0), ("r", 1.0)):
        flip = np.array([sign, 1.0, 1.0])
        joints[f"wing_{s}"] = np.array(WING_ROOT) * flip - offset
        joints[f"engine_{s}"] = np.array([hull.NOZZLE_AT[0], hull.NOZZLE_AT[1], hull.ENGINE_FRONT_Z]) * flip - offset
    eye = by_name["cockpit"].anchor("eye")
    corner = max(hull.OUTLINE, key=lambda p: p[1])
    wing_tip = np.array([corner[1] + NAV_LIGHT_CLEARANCE_M, 0.32, corner[0]]) - offset
    body_top = float(by_name["body"].mesh.bounds()[1][1])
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
        "chase_anchor": {"position": list(CHASE_ANCHOR)},
        "muzzles": muzzles,
        "weapons": [{"name": "guns", "kind": "gun", "weapon": "frazi_gun", "muzzles": list(MUZZLE_ORDER)}],
        "pods": pods,
        "rcs": rcs,
        "mouths": mouths,
        "collision": collision_entries(placed),
        "nav_lights": {
            "port": rounded(wing_tip * np.array([-1.0, 1.0, 1.0])),
            "starboard": rounded(wing_tip),
            "top": rounded((0.0, body_top + NAV_LIGHT_CLEARANCE_M, 12.4 - offset[2])),
            "top_lamp": rounded((0.0, body_top + NAV_LAMP_HEIGHT_M, 10.5 - offset[2])),
            "top_lamp_range_m": NAV_LAMP_RANGE_M,
            "cabin": rounded(eye.position),
            "cabin_range_m": NAV_CABIN_RANGE_M,
        },
        "screens": {name: {key: rounded(screen[key]) for key in ("center", "size", "normal", "up")} | {"corner": round(float(screen["corner"]), 5)}
                    for name, screen in cockpit.screens(eye.position).items()},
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
    placed, offset = centre(build_parts(STYLE, ctx, spacing))
    interior = next(p.part.mesh for p in placed if p.part.name == "cockpit_interior")
    ctx.out_dir.mkdir(parents=True, exist_ok=True)
    cabin, light = cockpit.lit(interior, np.array(hull.EYE) - offset)
    comments = (f"{ASSET_ID} generator v{GENERATOR_VERSION} seed {ctx.seed}",)
    # The light's square root keeps its dark steps fine in the 8 bits a vertex color has.
    paths = write_obj(ctx.out_dir / "cockpit_interior.obj", cabin, "cockpit_interior", comments, colors=np.sqrt(light))
    files = FighterFiles(ASSET_ID, GENERATOR_VERSION, STYLE, CHUNK_ORDER, chunk_of, TEXEL_M, extra_paths=tuple(paths), far_mesh=True)
    return write_fighter(ctx, files, placed, offset, textured_parts(placed, offset), lambda chunks: hardpoints(placed, offset, chunks))


__all__ = ["ASSET_ID", "CHUNK_ORDER", "GENERATOR_VERSION", "REFERENCE_LENGTH_M", "REFERENCE_MAPPING", "STYLE", "build", "build_parts", "chunk_of",
           "hardpoints", "markings_for", "missing"]
