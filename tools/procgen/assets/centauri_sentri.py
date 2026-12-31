"""``centauri_sentri``: the Centauri Sentri medium fighter, a pooled AI fighter (docs/assets-fighters/ships/centauri_sentri.md).

Composition only: the hull is the source model's own faces (``parts/centauri_sentri_source.py``, ``parts/centauri_sentri_hull.py``) at
15.45 m, in the Sentri's paint on the Centauri texture pack (``styles/centauri_sentri.py``, ``parts/centauri_sentri_marks.py``), the surface
drawn by ``layouts.sentri()``, the pilot's cockpit from ``parts/centauri_sentri_cockpit.py``, and every output derived from the placed
parts by the faction fighters' shared writer (``faction_fighter``), so the mesh, the OBJ, the hardpoints and the chunks agree by construction.

Authored frame, meters: x to starboard, y up from the model's middle, z aft from the horns' tips (Godot's -Z forward):

* a crescent 25 m across, bent into an arc across the span (its root high, its horns drooping), its leading edge a lattice of open bays;
  drawn as the deck under the pod and, a side, the inner wing and the horn;
* the pod on the deck, its window at the front, tapering to a point at the stern; under its nose a strut down to the leading edge;
* a gun a side ahead of the leading edge near the root, under a fairing on the crescent's top;
* four engines in the deck's rear bay; the retros in the leading edge's bays ahead of them.

The sample set is exactly mirror-symmetric in x; the samples' centroid's y and z are moved to the origin, so the hardpoints frame
equals the rendered frame. Class budget (M10 Q38): a fighter, one 2 048 px atlas with a 4 096 px normal map; the low texture set a
mip level down, its glow map included (Q52).
"""

from __future__ import annotations

from collections.abc import Callable
from typing import Any

import numpy as np

from ..core.color import capture_albedo
from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Mesh
from ..core.obj import write_obj
from ..core.sampling import sample_mesh
from ..core.textured_mesh import TexturedPart, phase_steps
from ..core.textures import Marking
from ..parts import Part, layouts
from ..parts import centauri_sentri_cockpit as cockpit
from ..parts import centauri_sentri_hull as hull
from ..parts import centauri_sentri_marks as marks
from ..parts.centauri_sentri_source import HORN_ROOT_X, WING_ROOT_X, missing
from ..parts.propulsion import pilot_tags
from ..styles import Style
from ..styles.centauri_sentri import COAT, DULL_ROUGHNESS, GOLD, GOLD_METAL, GOLD_ROUGHNESS, PAINT, SENTRI, SMUDGE, sheen
from .faction_fighter import FighterFiles, collision_entries, mass_properties, rounded, write_fighter
from .starfury_aurora import Placed, centre

ASSET_ID = "centauri_sentri"
STYLE = SENTRI
GENERATOR_VERSION = 4
TEXEL_M = 0.009  # the packer grows it until the hull fits the atlas

# The source model: its file's axes onto (right, up, aft) at the built length, for the scores.
REFERENCE_LENGTH_M = 15.45
REFERENCE_MAPPING = ("+y", "+z", "+x")

DEFAULT_SPACING_M = 0.07  # the surface samples' spacing: the centroid, the chunks, the inertia
CHASE_ANCHOR = (0.0, 4.2, 18.0)  # behind and above the centroid
CHUNK_ORDER = ("hull", "wing_l", "wing_r", "horn_l", "horn_r")
MUZZLE_ORDER = ("left", "right")  # the two barrels take turns (ALTERNATING)
POD_SIDES = (("lo", "left", "l", 1), ("li", "left", "l", 0), ("ri", "right", "r", 0), ("ro", "right", "r", 1))  # name, side, part's side, engine
NAV_LIGHT_CLEARANCE_M = 0.12
NAV_LAMP_HEIGHT_M = 1.6
NAV_LAMP_RANGE_M = 4.6
NAV_CABIN_RANGE_M = 1.4
SHOWING_SKIN_M2 = 481.0  # the hull that shows, for the mass (40 t): the model's shells overlap
PORT_PAINT_M = 0.055  # the dark disc round each maneuvering port
PORTS = (  # the maneuvering ports: name, part, place and exhaust, starboard; each drawn onto the skin where a line along its exhaust meets it
    ("nose_u", "pod", (0.62, 2.9, 8.75), (0.0, 1.0, 0.0)), ("nose_d", "deck", (1.0, 1.2, 8.75), (0.0, -1.0, 0.0)),
    ("nose_x", "pod", (1.2, 2.3, 8.75), (1.0, 0.0, 0.0)), ("tip_u", "horn_r", (11.45, -1.9, 4.6), (0.0, 1.0, 0.0)),
    ("tip_d", "horn_r", (11.45, -1.9, 4.6), (0.0, -1.0, 0.0)), ("tail_x", "deck", (2.6, 1.7, 13.3), (1.0, 0.0, 0.0)),
)  # fmt: skip


def build_parts(style: Style, ctx: BuildContext, spacing: float) -> list[Placed]:
    """Every part in the authored frame, sampled, the port side mirrored from the starboard one (so the set is exactly symmetric)."""
    surface = layouts.sentri(hull.ARC_CENTER_Z)

    def sampled(part: Part) -> Any:
        return sample_mesh(part.mesh, spacing, ctx.rng("surface", part.name))

    middle, starboard = hull.parts(style)
    out = []
    for part in middle:
        placed = part.renamed(part.name, group="hull")
        if part.name in surface:
            placed = placed.with_seams(surface[part.name].mirrored_too())
        out.append(Placed(placed, sampled(placed).symmetrized("x")))
    for part in starboard:
        right = part.renamed(f"{part.name}_r")
        if right.name in surface:
            right = right.with_seams(surface[right.name])
        samples = sampled(right)
        out += [Placed(right, samples), Placed(right.mirrored("x").renamed(f"{part.name}_l"), samples.mirrored("x"))]
    interior = Part("cockpit_interior", cockpit.interior(hull.EYE, style), group="hull")
    nozzles = [Placed(part, None) for brake in hull.BRAKES for part in brake.parts(style, "hull")]  # neither sampled nor weighed
    return [*out, *nozzles, Placed(interior, None, hull=False)]


def chunk_of(part_name: str) -> str:
    """The break-up chunk a part belongs to: an inner wing with its gun and fairing, a horn, everything else the hull."""
    kind, _, side = part_name.rpartition("_")
    if kind in ("wing", "fairing", "gun"):
        return f"wing_{side}"
    if kind == "horn":
        return f"horn_{side}"
    return "hull"


# --- paint ----------------------------------------------------------------------------------------------------------------
def _disc(at: np.ndarray, facing: np.ndarray, radius: float) -> Callable[[np.ndarray, np.ndarray], np.ndarray]:
    """The cover of a small round port on the faces that look its way."""

    def cover(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
        d = points - at
        return np.clip((radius - np.sqrt((d * d).sum(axis=1))) / 0.01 + 0.5, 0.0, 1.0) * (normals @ facing > 0.3)

    return cover


def markings_for(placed: list[Placed], offset: np.ndarray) -> dict[str, tuple[Marking, ...]]:
    """What the maps paint on each part beyond its plating (centered frame): soot in the engines' bay and round the retro ports, the retros'
    and the maneuvering jets' dark ports, the gold panels with their small purple scrolls, the gold scroll on each wing, and
    smudges over them."""
    off = np.asarray(offset, dtype=float)
    dark, smudge, gold, purple = capture_albedo(0x100C12), sheen(SMUDGE), sheen(GOLD), sheen(PAINT["hull"])
    out: dict[str, list[Marking]] = {p.part.name: [] for p in placed}
    by_name = {p.part.name: p.part for p in placed}

    gilt: dict[str, Callable[[np.ndarray, np.ndarray], np.ndarray]] = {}

    def paint(name: str, color: Any, cover: Callable[[np.ndarray, np.ndarray], np.ndarray]) -> None:
        out[name].append(Marking.paint(name, color, lambda q, n: cover(q + off, n)))
        if color is gold:
            gilt[name] = cover
            out[name].append(Marking.finish(name, GOLD_ROUGHNESS, lambda q, n: cover(q + off, n), GOLD_METAL))

    for name in out:
        kind = name.rpartition("_")[0] or name
        if kind in ("deck", "wing", "fairing"):
            paint(name, gold, marks.root_cover)
            paint(name, purple, lambda a, n: marks.small_cover(a, n, marks.ROOT_SCROLL))
        elif kind == "pod":
            paint(name, gold, marks.pod_cover)
            paint(name, purple, lambda a, n: marks.small_cover(a, n, marks.POD_SCROLL))
            paint(name, purple, marks.spike_cover)
        elif kind == "horn":
            paint(name, gold, marks.scroll_cover)
        elif kind == "engines":
            for k in range(2):
                main, retro = by_name[name].anchor(f"main_{k}"), by_name[name].anchor(f"retro_{k}")
                out[name].append(Marking.soot(name, main.position, main.direction, 0.32, 0.3, 0.8))
                out["deck"].append(Marking.paint("deck", dark, _disc(retro.position, retro.direction, hull.RETRO_RADIUS_M)))
                out["deck"].append(Marking.soot("deck", retro.position, retro.direction, 0.16, 0.2, 0.6))
    for name in ("deck", "wing_r", "wing_l", "horn_r", "horn_l", "fairing_r", "fairing_l", "pod"):
        paint(name, smudge, marks.smudge_cover)
        out[name].append(Marking.finish(name, DULL_ROUGHNESS, lambda q, n, bare=gilt[name]: marks.dull_cover(q + off, n) * (1.0 - bare(q + off, n))))
    for _, _, part, at, exhaust in rcs_ports(by_name, off):
        out[part].append(Marking.paint(part, dark, _disc(at, exhaust, PORT_PAINT_M)))
    return {name: tuple(m) for name, m in out.items() if m}


def textured_parts(placed: list[Placed], offset: np.ndarray) -> list[TexturedPart]:
    """The hull parts as the textured mesh takes them: mesh, panel phase, markings and drawn surface; no livery."""
    painted = markings_for(placed, offset)
    return [TexturedPart(p.part.mesh, phase_steps(p.part.name, True), painted.get(p.part.name, ()), p.part.name, 0, p.part.seams)
            for p in placed if p.hull]


# --- hardpoints -----------------------------------------------------------------------------------------------------------
def on_skin(mesh: Mesh, start: np.ndarray, way: np.ndarray) -> np.ndarray:
    """Where a line from ``start`` along ``way`` leaves the mesh for the last time."""
    a, b, c = (mesh.vertices[mesh.faces[:, k]] for k in range(3))
    e1, e2 = b - a, c - a
    q = np.cross(np.broadcast_to(way, e2.shape), e2)
    det = (e1 * q).sum(axis=1)
    safe = np.where(np.abs(det) > 1e-12, det, np.inf)
    s = start - a
    u = (s * q).sum(axis=1) / safe
    r = np.cross(s, e1)
    v, t = (r @ way) / safe, (e2 * r).sum(axis=1) / safe
    hit = (u >= 0.0) & (v >= 0.0) & (u + v <= 1.0) & (np.abs(det) > 1e-12)
    if not hit.any():
        raise ValueError(f"no skin along {way} from {start}")
    return start + way * float(t[hit].max())


def rcs_ports(by_name: dict[str, Part], offset: np.ndarray) -> list[tuple[str, str, str, np.ndarray, np.ndarray]]:
    """The maneuvering ports on the skin (centered frame): name, pod, part, place, exhaust; the port side mirrors starboard."""
    out = []
    for place, part, at, exhaust in PORTS:
        skin = on_skin(by_name[part].mesh, np.array(at) - offset, np.array(exhaust))
        for side, pod, sign in (("r", "ro", 1.0), ("l", "lo", -1.0)):
            flip = np.array([sign, 1.0, 1.0])
            own = part if side == "r" or not part.endswith("_r") else f"{part[:-2]}_l"
            out.append((f"{side}_{place}", pod, own, skin * flip, np.array(exhaust) * flip))
    return out


def hardpoints(placed: list[Placed], offset: np.ndarray, chunks: list[dict[str, Any]]) -> dict[str, Any]:
    """The hardpoints document (centered Godot frame) from the placed parts; ``chunks`` are the ``write_chunks`` entries."""
    by_name = {p.part.name: p.part for p in placed}
    lo, hi = Mesh.concatenate(p.part.mesh for p in placed if p.hull).bounds()
    thrust_y = float(by_name["engines_r"].anchor("main_0").position[1])
    mass = mass_properties(placed, thrust_y, SHOWING_SKIN_M2)

    pods = []
    for name, side, s, k in POD_SIDES:
        engines = by_name[f"engines_{s}"]
        main = engines.anchor(f"main_{k}")
        pods.append({
            "name": name,
            "side": side,
            "center": rounded(engines.anchor(f"center_{k}").position),
            "main": {"position": rounded(main.position), "exhaust": rounded(main.direction), "radius": hull.BELL_RADIUS_M},
            "retro": hull.BRAKES[k].hardpoint(-1.0 if s == "l" else 1.0, offset),
        })
    rcs = [{"name": n, "pod": pod, "position": rounded(at), "exhaust": rounded(ex), "tags": pilot_tags(at, ex, mass.center_of_mass)}
           for n, pod, _, at, ex in rcs_ports(by_name, offset)]
    muzzles = [{"name": n, "position": rounded(by_name[f"gun_{s}"].anchor("muzzle").position), "direction": rounded(by_name[f"gun_{s}"].anchor("muzzle").direction)}
               for n, s in zip(MUZZLE_ORDER, ("l", "r"), strict=True)]

    def joint(part: str, x: float) -> np.ndarray:
        """The middle of a crescent piece's cut at its inner end."""
        v = by_name[part].mesh.vertices
        cut = v[np.abs(np.abs(v[:, 0]) - x) < 1e-3]
        return 0.5 * (cut.min(axis=0) + cut.max(axis=0))

    joints = {"hull": np.array([0.0, thrust_y, 0.0])}
    for s in ("l", "r"):
        joints |= {f"wing_{s}": joint(f"wing_{s}", WING_ROOT_X), f"horn_{s}": joint(f"horn_{s}", HORN_ROOT_X)}
    eye = by_name["pod"].anchor("eye")
    horn = by_name["horn_r"].mesh.vertices
    outer = horn[np.argmax(horn[:, 0])]
    tip = horn[horn[:, 0] > outer[0] - 0.02].mean(axis=0) + np.array([NAV_LIGHT_CLEARANCE_M, 0.0, 0.0])
    pod_top = float(by_name["pod"].mesh.bounds()[1][1])
    back = on_skin(by_name["pod"].mesh, np.array([0.02, 2.5, 10.4]) - offset, np.array([0.0, 1.0, 0.0]))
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
        "weapons": [{"name": "guns", "kind": "gun", "weapon": "sentri_gun", "muzzles": list(MUZZLE_ORDER)}],
        "pods": pods,
        "rcs": rcs,
        "collision": collision_entries(placed),
        "nav_lights": {
            "port": rounded(tip * np.array([-1.0, 1.0, 1.0])),
            "starboard": rounded(tip),
            "top": rounded((0.0, back[1] + NAV_LIGHT_CLEARANCE_M, back[2])),
            "top_lamp": rounded((0.0, pod_top + NAV_LAMP_HEIGHT_M, 9.0 - offset[2])),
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
    files = FighterFiles(ASSET_ID, GENERATOR_VERSION, STYLE, CHUNK_ORDER, chunk_of, TEXEL_M, extra_paths=tuple(paths), coat=dict(COAT), far_mesh=True)
    return write_fighter(ctx, files, placed, offset, textured_parts(placed, offset), lambda chunks: hardpoints(placed, offset, chunks))


__all__ = ["ASSET_ID", "CHUNK_ORDER", "GENERATOR_VERSION", "REFERENCE_LENGTH_M", "REFERENCE_MAPPING", "STYLE", "build", "build_parts", "chunk_of",
           "hardpoints", "markings_for", "missing", "rcs_ports"]
