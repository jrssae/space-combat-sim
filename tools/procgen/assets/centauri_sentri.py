"""``centauri_sentri``: the Centauri Sentri medium fighter, a pooled AI fighter (M10-T38; docs/assets-capital.md, "Sentri").

Composition only: parts from ``parts/sentri.py`` (and the Frazi's generic ones in ``parts/frazi.py``) in the Sentri's paint on the
Centauri texture pack (``styles/centauri_sentri.py``), the surface drawn by ``layouts.sentri()``, and every output derived from the
placed parts by the faction fighters' shared writer (``faction_fighter``), so the mesh, the OBJ, the hardpoints and the chunks agree
by construction.

The shape is the reference model's (``references/Centari_Sentri_Fighter.stl`` at 22.25 m; never committed), held to the 90 % rule.
Authored frame, metres: the reference's ship frame, the horns' tips at z = 0 and +z aft (Godot's -Z forward), x and y on the
reference's box centre:

* a crescent 36 m across: a slab bent into an arc across the span (its root high, its horns drooping 4.7 m below the box centre),
  flat fore and aft, cut to the crescent's outline, its leading edge a square face; built as the root's deck and, a side, the
  inner wing and the horn;
* the pod fuselage on the root, its canopy at the front, tapering to a point at the stern; under the pod's nose a strut down to
  the crescent's leading edge;
* a gun barrel each side ahead of the leading edge near the root, under a fairing on the crescent's top;
* four engines in the root's rear bay; under the root a belly tray on two slanted walls.

The sample set is exactly mirror-symmetric in x; the samples' centroid's y and z are moved to the origin, so the hardpoints frame
equals the rendered frame. Class budget (M10 Q38): a fighter, one 2 048 px atlas with a 4 096 px normal map; the low texture set a
mip level down, its glow map included (Q52).
"""

from __future__ import annotations

import math
from dataclasses import dataclass, replace
from typing import Any

import numpy as np

from ..core.color import capture_albedo
from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Mesh, lathe
from ..core.sampling import sample_mesh
from ..core.textured_mesh import TexturedPart, phase_steps
from ..core.textures import Marking
from ..parts import Anchor, Collision, Part, layouts
from ..parts.frazi import HexStation, chamfered_box, fitted_box, hex_loft, retro_port
from ..parts.propulsion import NozzleSpec, nozzle, pilot_tags
from ..parts.narn import LoftSolid
from ..parts.sentri import OvalStation, SpanStation, oval_loft, oval_solid, prism, span_boxes, span_loft, span_solid
from ..parts.solids import box_solid
from ..styles import Style
from ..styles.centauri_sentri import RECESS, RIB, SENTRI
from .faction_fighter import FighterFiles, collision_entries, mass_properties, rounded, write_fighter
from .starfury_aurora import Placed, centre

ASSET_ID = "centauri_sentri"
STYLE = SENTRI
GENERATOR_VERSION = 1
TEXEL_M = 0.02  # the packer grows it until the hull fits the atlas

# The reference model: its file's axes onto (right, up, aft) at T01's length; the 90 % rule scores against it.
REFERENCE_LENGTH_M = 22.25
REFERENCE_MAPPING = ("+y", "+z", "+x")

DEFAULT_SPACING_M = 0.08  # the surface samples' spacing: the centroid, the buried faces, the chunks, the inertia
BURIED_MARGIN_M = 0.01
CHASE_ANCHOR = (0.0, 6.0, 26.0)  # behind and above the centroid
CHUNK_ORDER = ("hull", "wing_l", "wing_r", "horn_l", "horn_r")
MUZZLE_ORDER = ("left", "right")  # the two barrels take turns (ALTERNATING)
POD_SIDES = (("lo", "left", -1.0, 1), ("li", "left", -1.0, 0), ("ri", "right", 1.0, 0), ("ro", "right", 1.0, 1))  # name, side, sign, engine
WING_ROOT_X = 4.5  # where the inner wing leaves the root's deck: its chunk's joint
HORN_ROOT_X = 11.0  # where the horn leaves the inner wing
NAV_LIGHT_CLEARANCE_M = 0.12
NAV_LAMP_HEIGHT_M = 2.2
NAV_LAMP_RANGE_M = 6.5
NAV_CABIN_RANGE_M = 1.4
RETRO_PROUD_M = 0.02  # how far a retro port's mouth stands out of the leading edge's face

# The crescent's ribs fan out from this point on the centre line (z, authored), roughly the centre of the leading edge's arc.
CRESCENT_CENTRE_Z = -9.8
RIB_ANGLES_DEG = (5.0, 10.5, 15.0, 22.0, 27.0, 32.0, 36.5, 41.0, 45.0, 49.0, 53.0, 57.0)


# --- the parametric description (authored frame; measured off the reference's silhouettes and sections) -----------------
# How the crescent's edges thin along the span, (|x|, metres): the leading edge's face runs back this far to the top, the belly
# slopes up to the trailing edge from this far ahead of it. The root's rear bay (|x| <= 4) ends square round the engines.
LE_RUN = ((0.0, 0.6), (12.0, 0.6), (14.0, 1.0), (16.0, 1.1), (17.5, 0.8), (18.02, 0.25))
TE_RUN = ((4.05, 0.6), (9.0, 0.7), (12.0, 0.9), (13.0, 1.2), (14.0, 1.2), (16.0, 0.9), (18.02, 0.25))
LIP_M = 0.15  # the leading edge's lip under its face
EDGE_M = 0.08  # the trailing edge's thickness
BAY_X = 4.0  # the rear bay's side wall: inboard of it the trailing edge is square


def _station(x: float, z_le: float, z_te: float, y_low: float, y_high: float) -> SpanStation:
    """A crescent section with its edges thinned as the span tables say."""
    chord, thick = z_te - z_le, y_high - y_low
    le_run = min(float(np.interp(x, *zip(*LE_RUN, strict=True))), 0.35 * chord)
    lip = min(LIP_M, 0.4 * thick)
    if x <= BAY_X:  # square: the rear face holds the engines
        return SpanStation(x, z_le, z_te, y_low, y_high, lip, le_run, 0.02, 0.5 * thick)
    te_run = min(float(np.interp(x, *zip(*TE_RUN, strict=True))), 0.35 * chord)
    return SpanStation(x, z_le, z_te, y_low, y_high, lip, le_run, te_run, min(EDGE_M, 0.4 * thick))


def _stations(rows: tuple[tuple[float, ...], ...]) -> tuple[SpanStation, ...]:
    return tuple(_station(*row) for row in rows)


# x, leading edge z, trailing edge z, belly y, top y: the root's deck (starboard half; the rear bay ends at x = 4),
DECK = _stations((
    (0.0, 11.62, 20.75, 1.17, 3.30), (0.5, 11.57, 20.74, 1.12, 3.26), (1.0, 11.51, 20.72, 1.08, 3.22), (2.0, 11.39, 20.68, 0.98, 3.15),
    (3.0, 11.23, 20.64, 0.88, 3.05), (4.0, 11.05, 20.6, 0.77, 2.92), (4.05, 11.04, 19.72, 0.76, 2.91), (4.5, 10.93, 19.71, 0.66, 2.85),
))  # fmt: skip
# the inner wing,
WING = _stations((
    (4.5, 10.93, 19.71, 0.66, 2.85), (5.0, 10.81, 19.58, 0.63, 2.72), (5.5, 10.70, 19.45, 0.56, 2.60), (6.0, 10.54, 19.32, 0.46, 2.47),
    (6.5, 10.37, 19.19, 0.36, 2.34), (7.0, 10.20, 19.04, 0.26, 2.19), (7.5, 10.02, 18.84, 0.14, 2.01), (8.0, 9.80, 18.63, -0.03, 1.82),
    (9.0, 9.36, 18.23, -0.34, 1.46), (10.0, 8.80, 17.70, -0.69, 1.05), (11.0, 8.20, 17.10, -1.07, 0.58),
))  # fmt: skip
# and the horn, out to its tip.
HORN = _stations((
    (11.0, 8.20, 17.10, -1.07, 0.58), (12.0, 7.54, 16.36, -1.46, 0.08), (13.0, 6.73, 15.53, -1.91, -0.48), (14.0, 5.82, 14.31, -2.39, -1.12),
    (15.0, 4.82, 12.86, -2.90, -1.82), (16.0, 3.53, 10.97, -3.46, -2.58), (16.5, 2.70, 9.76, -3.75, -3.02), (17.0, 1.78, 8.10, -4.08, -3.48),
    (17.3, 1.19, 6.80, -4.27, -3.78), (17.6, 0.47, 5.00, -4.47, -4.12), (17.8, 0.05, 3.50, -4.60, -4.36), (17.94, 0.0, 2.20, -4.71, -4.57),
    (18.02, 0.5, 1.30, -4.73, -4.65),
))  # fmt: skip
SPAN = DECK[:-1] + WING[:-1] + HORN  # the whole starboard half, for lookups

POD = tuple(HexStation(*row) for row in (
    # z, ridge, shoulder x and y, chine x and y, keel x and y
    (8.5, 3.70, 0.55, 3.62, 0.79, 3.35, 0.60, 3.16), (9.0, 3.98, 0.85, 3.86, 1.17, 3.30, 0.92, 3.04),
    (10.0, 4.23, 1.04, 4.14, 1.67, 3.30, 1.15, 2.92), (11.0, 4.43, 1.32, 4.12, 1.94, 3.30, 1.25, 2.87),
    (12.5, 4.72, 1.35, 4.45, 2.03, 3.25, 1.25, 2.82), (15.0, 4.51, 1.16, 4.24, 1.67, 3.25, 1.05, 2.82),
    (17.5, 4.11, 0.70, 3.97, 1.04, 3.20, 0.73, 2.85), (20.0, 3.73, 0.40, 3.60, 0.53, 3.20, 0.45, 2.89),
    (22.25, 3.32, 0.04, 3.30, 0.06, 3.25, 0.04, 3.20),
))  # fmt: skip
CANOPY_Z = (8.5, 12.5)  # the glass: the roof faces between these stations
FAIRING = tuple(OvalStation(*row) for row in (
    # z, centre x, half width, belly y, top y
    (10.15, 7.75, 0.35, 1.80, 2.40), (10.4, 7.62, 0.72, 1.47, 2.68), (10.7, 7.38, 0.96, 1.48, 2.66), (11.0, 7.27, 1.02, 1.48, 2.63),
    (12.2, 7.27, 0.88, 1.47, 2.51), (13.4, 7.26, 0.68, 1.46, 2.24), (14.66, 7.23, 0.42, 1.45, 1.95),
))  # fmt: skip


@dataclass(frozen=True)
class SentriSpec:
    """Everything else, by its place in the authored frame (starboard where there are two)."""

    barrel_at: tuple[float, float, float] = (7.09, 1.21, 6.19)  # the muzzle
    barrel: tuple[tuple[float, float], ...] = (
        (0.08, 0.0), (0.08, 0.07), (0.0, 0.07), (0.0, 0.14), (0.6, 0.2), (0.8, 0.3), (1.2, 0.36), (2.0, 0.47), (2.25, 0.45), (2.4, 0.39),
        (3.6, 0.41), (3.8, 0.5), (4.0, 0.64), (4.6, 0.72), (5.58, 0.66), (5.58, 0.0),
    )  # (z behind the muzzle, radius); the flash suppressor's bulb, the barrel, the breech in the wing  # fmt: skip
    engines_x: tuple[float, float] = (1.05, 2.96)  # inboard, outboard
    engine_y: float = 2.12
    engine_exit_z: float = 21.42
    engine: NozzleSpec = NozzleSpec(throat_r=0.3, exit_r=0.44, length=1.0, wall=0.07, segments=20, profile_steps=4)
    retro_y: float = 1.9
    retro_radius: float = 0.12
    strut: tuple[tuple[float, float, float], tuple[float, float, float]] = ((-0.18, 1.68, 10.22), (0.18, 3.04, 11.79))
    tray: tuple[tuple[float, float, float], tuple[float, float, float]] = ((-3.45, -0.17, 17.4), (3.45, 0.28, 20.5))
    wall: tuple[tuple[float, float], ...] = ((3.3, -0.17), (3.6, -0.17), (5.4, 0.55), (4.2, 0.85), (3.3, 0.28))  # a slanted wall's section (x, y)
    wall_z: tuple[float, float] = (16.6, 19.55)
    eye: tuple[float, float, float] = (0.0, 3.95, 10.8)


DEFAULT_SPEC = SentriSpec()


def at_span(x: float) -> SpanStation:
    """The crescent's section at ``|x|`` (linear between the tabled stations)."""
    xs = [s.x for s in SPAN]
    v = abs(float(x))
    return SpanStation(v, *(float(np.interp(v, xs, [getattr(s, k) for s in SPAN])) for k in ("z_le", "z_te", "y_low", "y_high", "lip", "le_run",
                                                                                          "te_run", "edge")))


def _mirrored(stations: tuple[SpanStation, ...]) -> tuple[SpanStation, ...]:
    """A centre piece's stations from port to starboard."""
    port = tuple(replace(s, x=-s.x) for s in reversed(stations) if s.x > 0.0)
    return port + stations


# --- parts ------------------------------------------------------------------------------------------------------------------
def _barrel(spec: SentriSpec, style: Style) -> Part:
    """A barrel along -z from its breech to the muzzle at the origin: a slim tip, the flash suppressor's bulb, the barrel, the
    breech."""
    profile = list(spec.barrel)
    materials = [style.material("bore")] * 2 + [style.material("barrel")] * (len(profile) - 3)
    mesh = lathe(profile, 16, materials, creases=set(range(1, len(profile) - 1)))
    length = profile[-1][0]
    hit = Collision("capsule", (0.0, 0.0, 0.5 * length), radius=0.5, height=length)
    return Part("gun", mesh, {"muzzle": Anchor([0.0, 0.0, 0.0], [0.0, 0.0, -1.0])}, [hit])


def _deck(style: Style) -> Part:
    """The crescent's root under the pod, both sides at once, the rear bay's engines facing aft out of its back."""
    stations = _mirrored(DECK)
    part = span_loft(stations, style.material("hull"), "deck")
    middle = [s for s in stations if abs(s.x) <= 4.0]
    sides = [fitted_box(np.concatenate([s.ring() for s in stations if sign * s.x >= 4.0]), f"side_{n}") for sign, n in ((1.0, "r"), (-1.0, "l"))]
    return Part("deck", part.mesh, collision=[fitted_box(np.concatenate([s.ring() for s in middle]), "root"), *sides])


def _wing(style: Style) -> Part:
    """The inner wing (starboard), from the deck to the horn, the gun's fairing on its top."""
    part = span_loft(WING, style.material("hull"), "wing")
    return Part("wing", part.mesh, collision=span_boxes(WING, ((0, 4), (4, 7), (7, 10)), "span"))


def _horn(style: Style) -> Part:
    """The horn (starboard), from the inner wing to its tip."""
    part = span_loft(HORN, style.material("hull"), "horn")
    return Part("horn", part.mesh, collision=span_boxes(HORN, ((0, 2), (2, 4), (4, 6), (6, 8), (8, 12)), "span"))


def _pod(spec: SentriSpec, style: Style) -> Part:
    """The pod fuselage, its canopy on the roof of the nose."""
    hull, glass = style.material("hull"), style.material("canopy_glass")
    paints = []
    for a, b in zip(POD[:-1], POD[1:], strict=True):
        roof = glass if CANOPY_Z[0] <= a.z and b.z <= CANOPY_Z[1] else hull
        paints.append([hull, hull, roof, roof, hull, hull, hull])
    mesh, _ = hex_loft(POD, paints, hull)
    pts = np.concatenate([s.ring() for s in POD])
    boxes = [fitted_box(pts[(pts[:, 2] >= z0) & (pts[:, 2] <= z1)], name) for name, z0, z1 in (("nose", 8.5, 11.0), ("mid", 11.0, 15.0), ("tail", 15.0, 22.25))]
    return Part("pod", mesh, {"eye": Anchor(spec.eye, [0.0, 0.0, -1.0])}, boxes)


def _engines(spec: SentriSpec, style: Style) -> Part:
    """The rear bay's two engines a side (starboard), each a bell facing aft, with a retro port ahead of it in the leading edge's
    face."""
    pieces, anchors = [], {}
    for k, x in enumerate(spec.engines_x):
        bell = nozzle(spec.engine, style).translated((x, spec.engine_y, spec.engine_exit_z - spec.engine.length))
        retro = retro_port(spec.retro_radius, style).translated((x, spec.retro_y, at_span(x).z_le - RETRO_PROUD_M))
        pieces += [bell.mesh, retro.mesh]
        anchors |= {f"main_{k}": bell.anchor("exit"), f"retro_{k}": retro.anchor("exit"),
                    f"center_{k}": Anchor((x, spec.engine_y, spec.engine_exit_z - 0.5 * spec.engine.length))}
    r = spec.engine.exit_r + spec.engine.wall
    lo = (spec.engines_x[0] - r, spec.engine_y - r, spec.engine_exit_z - spec.engine.length)
    hi = (spec.engines_x[1] + r, spec.engine_y + r, spec.engine_exit_z)
    return Part("engines", Mesh.concatenate(pieces), anchors, [fitted_box(np.array([lo, hi]), "")])


def _tray(spec: SentriSpec, style: Style) -> Part:
    lo, hi = spec.tray
    return Part("tray", chamfered_box(lo, hi, 0.08, style.material("hull_dark")), collision=[fitted_box(np.array([lo, hi]), "")])


def _wall(spec: SentriSpec, style: Style) -> Part:
    """A slanted wall (starboard) from the tray's edge up into the crescent's belly."""
    z0, z1 = spec.wall_z
    pts = np.array([(x, y, z) for x, y in spec.wall for z in (z0, z1)])
    a, b = np.array(spec.wall[1]), np.array(spec.wall[2])
    rise = np.array([b[0] - a[0], b[1] - a[1], 0.0])
    up = rise / np.linalg.norm(rise)
    basis = np.column_stack([np.cross(up, [0.0, 0.0, 1.0]), up, [0.0, 0.0, 1.0]])
    if np.linalg.det(basis) < 0.0:
        basis[:, 0] *= -1.0
    return Part("wall", prism(spec.wall, z0, z1, style.material("hull_dark")), collision=[fitted_box(pts, "", basis)])


def _strut(spec: SentriSpec, style: Style) -> Part:
    lo, hi = spec.strut
    return Part("strut", chamfered_box(lo, hi, 0.05, style.material("hull_dark")), collision=[fitted_box(np.array([lo, hi]), "")])


def _solids(spec: SentriSpec) -> dict[str, Any]:
    """What a part's hidden faces lie inside, by the name of the part that owns it (authored frame, both sides at once)."""
    hull = STYLE.material("hull")
    _, pod = hex_loft(POD, [[hull] * 7] * (len(POD) - 1), hull)
    deck = span_solid(_mirrored(DECK))
    wing, horn = span_solid(WING), span_solid(HORN)
    (tx0, ty0, tz0), (tx1, ty1, tz1) = spec.tray
    tray = box_solid((tx1 - tx0, ty1 - ty0, tz1 - tz0), (0.5 * (tx0 + tx1), 0.5 * (ty0 + ty1), 0.5 * (tz0 + tz1)))
    (sx0, sy0, sz0), (sx1, sy1, sz1) = spec.strut
    strut = box_solid((sx1 - sx0, sy1 - sy0, sz1 - sz0), (0.5 * (sx0 + sx1), 0.5 * (sy0 + sy1), 0.5 * (sz0 + sz1)))
    fairing = oval_solid(FAIRING)
    wall = LoftSolid(2, spec.wall_z, (np.array(spec.wall), np.array(spec.wall)))
    bx, by, bz = spec.barrel_at
    length = spec.barrel[-1][0]

    def sided(test):
        def inside(points: np.ndarray, margin: float) -> np.ndarray:
            p = np.array(points, dtype=float).reshape(-1, 3)
            p[:, 0] = np.abs(p[:, 0])
            return test(p, margin)

        return inside

    def barrel(p: np.ndarray, margin: float) -> np.ndarray:
        radius = np.interp(p[:, 2] - bz, [z for z, _ in spec.barrel[3:-1]], [r for _, r in spec.barrel[3:-1]])
        along = (p[:, 2] > bz + margin) & (p[:, 2] < bz + length - margin)
        return along & (np.hypot(p[:, 0] - bx, p[:, 1] - by) < radius - margin)

    return {"pod": pod.contains, "deck": deck.contains, "wing": sided(wing.contains), "horn": sided(horn.contains), "tray": tray.contains,
            "strut": strut.contains, "fairing": sided(fairing.contains), "gun": sided(barrel), "wall": sided(wall.contains)}


def build_parts(spec: SentriSpec, style: Style, ctx: BuildContext, spacing: float) -> list[Placed]:
    """Every part in the authored frame, sampled, the port side mirrored from the starboard one (so the set is exactly symmetric);
    samples inside another body are dropped."""
    surface = layouts.sentri(CRESCENT_CENTRE_Z, RIB_ANGLES_DEG)
    solids = _solids(spec)

    def placed(part: Part, own: str, symmetric: bool) -> Placed:
        samples = sample_mesh(part.mesh, spacing, ctx.rng("surface", part.name))
        buried = np.zeros(len(samples), dtype=bool)
        for name, inside in solids.items():
            if name != own:
                buried |= inside(samples.positions, BURIED_MARGIN_M)
        samples = samples.subset(~buried)
        return Placed(part, samples.symmetrized("x") if symmetric else samples)

    def middle(part: Part, own: str) -> Placed:
        seams = surface.get(part.name)
        part = part.renamed(part.name, group="hull")
        return placed(part.with_seams(seams.mirrored_too()) if seams else part, own, True)

    centre_parts = [middle(_deck(style), "deck"), middle(_pod(spec, style), "pod"), middle(_tray(spec, style), "tray"),
                    middle(_strut(spec, style), "strut")]
    starboard = [
        (_wing(style).with_seams(surface["wing_r"]), "wing"),
        (_horn(style).with_seams(surface["horn_r"]), "horn"),
        (oval_loft(FAIRING, style.material("hull_panel"), "fairing").with_seams(surface["fairing_r"]), "fairing"),
        (_barrel(spec, style).translated(spec.barrel_at), "gun"),
        (_engines(spec, style), "engines"),
        (_wall(spec, style).with_seams(surface["wall_r"]), "wall"),
    ]
    sides: list[Placed] = []
    for part, own in starboard:
        right = placed(part.renamed(f"{part.name}_r"), own, False)
        left = Placed(right.part.mirrored("x").renamed(f"{part.name}_l"), right.samples.mirrored("x"))
        sides += [right, left]
    return centre_parts + sides


def chunk_of(part_name: str) -> str:
    """The break-up chunk a part belongs to: an inner wing with its gun and fairing, a horn, everything else the hull."""
    kind, _, side = part_name.rpartition("_")
    if kind in ("wing", "fairing", "gun"):
        return f"wing_{side}"
    if kind == "horn":
        return f"horn_{side}"
    return "hull"


# --- paint ----------------------------------------------------------------------------------------------------------------
RIB_WIDTH_M = 0.16
LE_FRAME_M = 0.14  # the gold frame round each dark bay in the leading edge's face
LE_FACE_DOT = 0.4  # how squarely a face must look forward-inward to be the leading edge's


def _within(values: np.ndarray, lo: float, hi: float, soft: float = 0.01) -> np.ndarray:
    return np.clip((np.minimum(values - lo, hi - values)) / soft + 0.5, 0.0, 1.0)


def _rib_distance(a: np.ndarray) -> np.ndarray:
    """How far (m, across the crescent) each point lies from the nearest rib (authored frame)."""
    x, z = np.abs(a[:, 0]), a[:, 2] - CRESCENT_CENTRE_Z
    radius, turn = np.hypot(x, z), np.arctan2(x, z)
    return np.min([radius * np.abs(np.sin(turn - math.radians(deg))) for deg in RIB_ANGLES_DEG], axis=0)


def _leading_face(a: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """Points on the crescent's leading edge face (authored frame): within its run behind the leading edge, facing forward and in
    towards the crescent's centre."""
    x, z = np.abs(a[:, 0]), a[:, 2] - CRESCENT_CENTRE_Z
    radius = np.maximum(np.hypot(x, z), 1e-6)
    inward = np.column_stack([-np.sign(a[:, 0]) * x / radius, np.zeros(len(a)), -z / radius])
    xs = [s.x for s in SPAN]
    front = np.interp(x, xs, [s.z_le + s.le_run for s in SPAN]) + 0.05
    return (np.einsum("ij,ij->i", normals, inward) > LE_FACE_DOT) & (a[:, 2] <= front)


def rib_cover(points: np.ndarray, normals: np.ndarray, offset: np.ndarray) -> np.ndarray:
    """Where the gold-bronze ribs lie (centred frame): bands across the crescent from its leading edge to its trailing edge, top and
    belly, fanning out from the crescent's centre, and up the leading edge's face as the bays' posts."""
    a = points + offset
    return _within(_rib_distance(a), -1.0, 0.5 * RIB_WIDTH_M)


def recess_cover(points: np.ndarray, normals: np.ndarray, offset: np.ndarray) -> np.ndarray:
    """The dark bays between the ribs in the leading edge's face, each framed in gold (centred frame)."""
    a = points + offset
    face = _leading_face(a, normals)
    x = np.abs(a[:, 0])
    below_top = np.interp(x, [s.x for s in SPAN], [s.y_high for s in SPAN]) - a[:, 1]
    above_belly = a[:, 1] - np.interp(x, [s.x for s in SPAN], [s.y_low for s in SPAN])
    inset = np.minimum(np.minimum(below_top, above_belly), _rib_distance(a) - 0.5 * RIB_WIDTH_M)
    return face * _within(inset, LE_FRAME_M, 99.0)


def le_frame_cover(points: np.ndarray, normals: np.ndarray, offset: np.ndarray) -> np.ndarray:
    """The gold frame round the bays: the whole leading edge's face, the bays painted over it (centred frame)."""
    return _leading_face(points + offset, normals).astype(float)


def markings_for(placed: list[Placed], offset: np.ndarray) -> dict[str, tuple[Marking, ...]]:
    """What the maps paint on each part beyond its plating (centred frame): soot behind the engines and round the retro ports, the
    gold-bronze ribs across the crescent, the gold-framed dark bays in its leading edge's face."""
    off = np.asarray(offset, dtype=float)
    rib, recess = capture_albedo(RIB), capture_albedo(RECESS)
    out: dict[str, list[Marking]] = {}
    for p in placed:
        name, kind = p.part.name, p.part.name.rpartition("_")[0]
        marks = out.setdefault(name, [])
        if kind == "engines":
            for k in range(2):
                main, retro = p.part.anchor(f"main_{k}"), p.part.anchor(f"retro_{k}")
                marks.append(Marking.soot(name, main.position, main.direction, 0.5, 0.4, 0.8))
                marks.append(Marking.soot(name, retro.position, retro.direction, 0.15, 0.2, 0.6))
        elif kind in ("wing", "horn") or name == "deck":
            marks.append(Marking.paint(name, rib, lambda q, n: le_frame_cover(q, n, off)))
            marks.append(Marking.paint(name, recess, lambda q, n: recess_cover(q, n, off)))
            marks.append(Marking.paint(name, rib, lambda q, n: rib_cover(q, n, off) * (1.0 - le_frame_cover(q, n, off))))
    return {name: tuple(marks) for name, marks in out.items() if marks}


def textured_parts(placed: list[Placed], offset: np.ndarray) -> list[TexturedPart]:
    """The hull parts as the textured mesh takes them: mesh, panel phase, markings and drawn surface; no livery."""
    marks = markings_for(placed, offset)
    return [TexturedPart(p.part.mesh, phase_steps(p.part.name, True), marks.get(p.part.name, ()), p.part.name, 0, p.part.seams)
            for p in placed if p.hull]


# --- hardpoints -----------------------------------------------------------------------------------------------------------
def _rcs_ports(offset: np.ndarray) -> list[tuple[str, str, np.ndarray, np.ndarray]]:
    """Cosmetic RCS ports (centred frame): up, down and outboard at the nose, up and down near each horn's tip, outboard at the
    rear bay's corners; the port side mirrors starboard."""
    tip = at_span(16.5)
    starboard = (
        ("nose_u", (0.9, 4.05, 10.0), (0.0, 1.0, 0.0)), ("nose_d", (1.5, at_span(1.5).y_low, 12.2), (0.0, -1.0, 0.0)),
        ("nose_x", (1.67, 3.3, 10.0), (1.0, 0.0, 0.0)), ("tip_u", (16.5, tip.y_high, 6.5), (0.0, 1.0, 0.0)),
        ("tip_d", (16.5, tip.y_low, 6.5), (0.0, -1.0, 0.0)), ("tail_x", (4.05, 2.0, 20.2), (1.0, 0.0, 0.0)),
    )  # fmt: skip
    out = []
    for side, pod, sign in (("r", "ro", 1.0), ("l", "lo", -1.0)):
        flip = np.array([sign, 1.0, 1.0])
        for place, at, exhaust in starboard:
            out.append((f"{side}_{place}", pod, np.array(at) * flip - offset, np.array(exhaust) * flip))
    return out


def hardpoints(placed: list[Placed], offset: np.ndarray, chunks: list[dict[str, Any]]) -> dict[str, Any]:
    """The hardpoints document (centred Godot frame) from the placed parts; ``chunks`` are the ``write_chunks`` entries."""
    by_name = {p.part.name: p.part for p in placed}
    lo, hi = Mesh.concatenate(p.part.mesh for p in placed if p.hull).bounds()
    thrust_y = float(by_name["engines_r"].anchor("main_0").position[1])
    mass = mass_properties(placed, thrust_y)

    pods = []
    for name, side, sign, k in POD_SIDES:
        engines = by_name["engines_r" if sign > 0.0 else "engines_l"]
        main, retro = engines.anchor(f"main_{k}"), engines.anchor(f"retro_{k}")
        pods.append({
            "name": name,
            "side": side,
            "center": rounded(engines.anchor(f"center_{k}").position),
            "main": {"position": rounded(main.position), "exhaust": rounded(main.direction), "radius": DEFAULT_SPEC.engine.exit_r},
            "retro": {"position": rounded(retro.position), "exhaust": rounded(retro.direction), "radius": DEFAULT_SPEC.retro_radius},
        })
    rcs = [{"name": n, "pod": pod, "position": rounded(at), "exhaust": rounded(ex), "tags": pilot_tags(at, ex, mass.center_of_mass)}
           for n, pod, at, ex in _rcs_ports(offset)]
    muzzles = [{"name": n, "position": rounded(by_name[f"gun_{s}"].anchor("muzzle").position), "direction": rounded(by_name[f"gun_{s}"].anchor("muzzle").direction)}
               for n, s in zip(MUZZLE_ORDER, ("l", "r"), strict=True)]

    def joint(x: float) -> np.ndarray:
        s = at_span(x)
        return np.array([x, 0.5 * (s.y_low + s.y_high), 0.5 * (s.z_le + s.z_te)])

    joints = {
        "hull": np.array([0.0, thrust_y, 0.0]),
        **{f"wing_{s}": joint(sign * WING_ROOT_X) - offset for s, sign in (("l", -1.0), ("r", 1.0))},
        **{f"horn_{s}": joint(sign * HORN_ROOT_X) - offset for s, sign in (("l", -1.0), ("r", 1.0))},
    }
    eye = by_name["pod"].anchor("eye")
    tip = HORN[-1]
    wing_tip = np.array([tip.x + NAV_LIGHT_CLEARANCE_M, 0.5 * (tip.y_low + tip.y_high), 0.5 * (tip.z_le + tip.z_te)]) - offset
    pod_top = float(by_name["pod"].mesh.bounds()[1][1])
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
            "port": rounded(wing_tip * np.array([-1.0, 1.0, 1.0])),
            "starboard": rounded(wing_tip),
            "top": rounded((0.0, pod_top - 0.25 + NAV_LIGHT_CLEARANCE_M, 15.0 - offset[2])),
            "top_lamp": rounded((0.0, pod_top + NAV_LAMP_HEIGHT_M, 13.0 - offset[2])),
            "top_lamp_range_m": NAV_LAMP_RANGE_M,
            "cabin": rounded(eye.position),
            "cabin_range_m": NAV_CABIN_RANGE_M,
        },
        "chunks": [{**c, "joint": rounded(joints[c["name"]])} for c in chunks],
    }


# --- build ------------------------------------------------------------------------------------------------------------------
def build(ctx: BuildContext) -> AssetOutputs:
    """Generate the fighter into ``ctx.out_dir``.

    Options: ``spacing`` (m, the surface samples'), ``atlas_px``, ``texel_m``, ``occlusion``.
    """
    spacing = float(ctx.option("spacing", DEFAULT_SPACING_M))
    if spacing <= 0.0:
        raise ValueError("spacing must be positive")
    placed, offset = centre(build_parts(DEFAULT_SPEC, STYLE, ctx, spacing))
    files = FighterFiles(ASSET_ID, GENERATOR_VERSION, STYLE, CHUNK_ORDER, chunk_of, TEXEL_M)
    return write_fighter(ctx, files, placed, offset, textured_parts(placed, offset), lambda chunks: hardpoints(placed, offset, chunks))


__all__ = ["ASSET_ID", "CHUNK_ORDER", "DEFAULT_SPEC", "GENERATOR_VERSION", "HORN", "REFERENCE_LENGTH_M", "REFERENCE_MAPPING", "STYLE",
           "SentriSpec", "at_span", "build", "build_parts", "chunk_of", "hardpoints", "markings_for"]
