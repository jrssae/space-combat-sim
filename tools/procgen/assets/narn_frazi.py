"""``narn_frazi``: the Narn Frazi heavy fighter, a pooled AI fighter (M10-T38; docs/assets-capital.md, "Frazi").

Composition only: parts from ``parts/frazi.py`` in the Frazi's paint on the Narn texture pack (``styles/narn_frazi.py``), the
surface drawn by ``layouts.frazi()``, and every output derived from the placed parts by the faction fighters' shared writer
(``faction_fighter``), so the mesh, the OBJ, the hardpoints and the chunks agree by construction.

The shape is the reference model's (``references/Narn_Fighter.stl`` at 16.8 m, Q67; never committed), held to the 90 % rule.
Authored frame, metres: the reference's ship frame, the barrels' muzzles at z = 0 and +z aft (Godot's -Z forward), x and y on the
reference's box centre (the wing's plane at y = 0.2):

* a flat arrowhead: a lens-section body 8.4 m across at its corners (z = 8.95), a forward prong a side ahead of it and an aft
  prong behind it, each a thin wedge along the outline's edge;
* the cockpit in the forward notch, its faceted canopy rising into the body, its tub running on under the belly; a gun housing
  either side of it, each with a long barrel forward and a retro port in its face; a round tank under each wing root;
* in the aft notch two engine boxes with an oval nozzle each and the spine between them; a fin through each aft prong, canted
  out above the wing and in below it (from ahead a shallow ">").

The sample set is exactly mirror-symmetric in x; the samples' centroid's y and z are moved to the origin, so the hardpoints frame
equals the rendered frame. Class budget (M10 Q38): a fighter, one 2 048 px atlas with a 4 096 px normal map; the low texture set a
mip level down, its glow map included (Q52).
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any

import numpy as np

from ..core.color import capture_albedo
from ..core.context import AssetOutputs, BuildContext
from ..core.geometry import Mesh, lathe
from ..core.portable_math import hypot
from ..core.sampling import sample_mesh
from ..core.textured_mesh import TexturedPart, phase_steps
from ..core.textures import Marking
from ..parts import Anchor, Collision, Part, layouts
from ..parts.frazi import (
    FinSpec,
    HexStation,
    LensSpec,
    WingStation,
    canted_fin,
    capsule_tank,
    chamfered_box,
    fitted_box,
    hex_loft,
    lens_body,
    oval_nozzle,
    retro_port,
    wing_loft,
    wing_rings,
    wing_solid,
    yaw_basis,
)
from ..parts.narn import LoftSolid
from ..parts.propulsion import pilot_tags
from ..parts.solids import box_solid
from ..styles import Style
from ..styles.ea_civilian import lin
from ..styles.narn_frazi import CHEVRON, FIN_LIGHT, FIN_LIGHT_STRENGTH, FRAZI, LINE, PALE
from .faction_fighter import FighterFiles, collision_entries, mass_properties, rounded, write_fighter
from .starfury_aurora import Placed, centre

ASSET_ID = "narn_frazi"
STYLE = FRAZI
GENERATOR_VERSION = 2
TEXEL_M = 0.012  # the packer grows it until the hull fits the atlas

# The reference model: its file's axes onto (right, up, aft) at Q67's length; the 90 % rule scores against it.
REFERENCE_LENGTH_M = 16.8
REFERENCE_MAPPING = ("-x", "+z", "+y")

DEFAULT_SPACING_M = 0.06  # the surface samples' spacing: the centroid, the buried faces, the chunks, the inertia
BURIED_MARGIN_M = 0.01
CHASE_ANCHOR = (0.0, 4.0, 18.0)  # behind and above the centroid
CHUNK_ORDER = ("hull", "wing_l", "wing_r", "engine_l", "engine_r")
MUZZLE_ORDER = ("left", "right")  # the two barrels take turns (ALTERNATING)
POD_SIDES = (("l", "left"), ("r", "right"))
WING_ROOT_X = 1.8  # where a wing leaves the body: its chunk's joint, the delta damage layout's wing line
NAV_LIGHT_CLEARANCE_M = 0.12
NAV_LAMP_HEIGHT_M = 2.2
NAV_LAMP_RANGE_M = 5.5
NAV_CABIN_RANGE_M = 1.4


# --- the parametric description (authored frame; measured off the reference's silhouettes and sections) -----------------
# The outline's outer edge, (z, x): the forward prong's tip, the body's corner, the aft prong's end at the fin.
OUTLINE = ((0.0, 2.05), (0.5, 2.2), (8.95, 4.21), (15.4, 2.11))
LENS = LensSpec(
    top=((0.0, 1.19), (0.07, 1.18), (0.14, 1.15), (0.24, 1.08), (0.33, 1.02), (0.43, 0.94), (0.52, 0.87), (0.62, 0.78), (0.71, 0.70),
         (0.81, 0.57), (0.90, 0.41), (1.0, 0.2)),
    bottom=((0.0, -0.18), (0.24, -0.20), (0.38, -0.25), (0.52, -0.25), (0.62, -0.15), (0.71, -0.04), (0.81, 0.05), (0.90, 0.13), (1.0, 0.2)),
)  # fmt: skip


def half_width(z: float) -> float:
    """The outline's half width at ``z``."""
    return float(np.interp(z, [p[0] for p in OUTLINE], [p[1] for p in OUTLINE]))


def _stations(rows: tuple[tuple[float, ...], ...]) -> tuple[WingStation, ...]:
    """Wing stations from ``(z, x_in, y_low, y_high, lens, flat)`` rows, the tip on the outline."""
    return tuple(WingStation(z, x_in, half_width(z), lo, hi, lens, flat) for z, x_in, lo, hi, lens, flat in rows)


BODY_Z = (5.3, 6.2, 7.1, 8.0, 8.95, 9.9)
PRONG = _stations((
    # z, inner wall x, its foot and top, the lens's share, bluntness
    (0.0, 1.85, 0.20, 0.32, 0.0, 1.0), (0.5, 1.86, 0.17, 0.34, 0.0, 1.0), (1.3, 1.95, 0.10, 0.39, 0.0, 1.0), (2.1, 2.05, 0.04, 0.42, 0.0, 1.0),
    (3.3, 2.30, 0.06, 0.42, 0.0, 1.0), (3.7, 2.35, 0.04, 0.43, 0.0, 1.2), (4.1, 2.35, 0.01, 0.49, 0.3, 1.5), (4.7, 2.35, -0.05, 0.61, 0.7, 2.0),
    (5.3, 2.35, 0.0, 0.0, 1.0, 1.0),
))  # fmt: skip
PANEL = _stations(tuple((z, 1.8, 0.0, 0.0, 1.0, 1.0) for z in BODY_Z))
AFT_PRONG = _stations((
    (9.9, 2.15, 0.0, 0.0, 1.0, 1.0), (10.6, 2.15, -0.12, 0.72, 0.6, 2.0), (11.6, 2.15, 0.0, 0.50, 0.0, 3.0), (12.4, 2.05, 0.06, 0.44, 0.0, 3.0),
    (13.3, 2.05, 0.09, 0.40, 0.0, 2.0), (14.3, 2.05, 0.12, 0.33, 0.0, 1.5), (15.4, 2.05, 0.17, 0.24, 0.0, 1.0),
))  # fmt: skip
COCKPIT = tuple(HexStation(*row) for row in (
    # z, ridge, shoulder x and y, chine x and y, keel x and y
    (2.85, 0.17, 0.42, 0.14, 0.55, 0.00, 0.32, -0.10), (3.5, 0.50, 0.62, 0.36, 0.72, 0.05, 0.50, -0.25),
    (4.0, 0.79, 0.76, 0.47, 0.88, -0.06, 0.50, -0.39), (4.5, 1.07, 0.86, 0.64, 0.92, -0.12, 0.52, -0.47),
    (5.0, 1.15, 0.90, 0.71, 0.92, -0.14, 0.55, -0.47), (5.4, 1.17, 0.90, 0.74, 0.90, -0.25, 0.58, -0.52),
    (6.2, 1.00, 0.70, 0.80, 0.78, -0.30, 0.58, -0.62), (6.9, 1.00, 0.70, 0.80, 0.78, -0.32, 0.55, -0.74),
    (7.6, 1.00, 0.70, 0.80, 0.78, -0.28, 0.55, -0.52), (8.3, 1.00, 0.60, 0.80, 0.70, -0.20, 0.45, -0.22),
))  # fmt: skip
CANOPY_Z = (3.5, 5.4)  # the glass: the two roof faces between these stations
SPINE = tuple(HexStation(*row) for row in (
    (9.7, 1.13, 0.38, 1.05, 0.38, -0.10, 0.30, -0.17), (10.5, 1.05, 0.38, 0.97, 0.38, -0.10, 0.30, -0.17),
    (11.6, 0.95, 0.36, 0.87, 0.36, -0.10, 0.30, -0.17), (12.0, 0.90, 0.34, 0.80, 0.34, -0.10, 0.28, -0.17),
    (12.15, 0.62, 0.32, 0.54, 0.32, -0.10, 0.26, -0.16), (12.25, 0.30, 0.30, 0.22, 0.30, -0.08, 0.24, -0.14),
))  # fmt: skip


@dataclass(frozen=True)
class FraziSpec:
    """Everything else, by its place in the authored frame (starboard where there are two)."""

    housing: tuple[tuple[float, float, float], tuple[float, float, float]] = ((0.95, -0.03, 3.3), (2.15, 0.70, 5.45))
    barrel_at: tuple[float, float, float] = (1.43, 0.35, 0.40)  # the muzzle, at the bore's mouth
    # (z behind the muzzle, radius): the bore's glowing floor and wall (0.13 m across, 0.3 m deep), the sleeve's chamfered face,
    # the sleeve, a thin run, a flared foot
    barrel: tuple[tuple[float, float], ...] = ((0.3, 0.0), (0.3, 0.065), (0.0, 0.065), (0.0, 0.13), (0.03, 0.16), (0.6, 0.16), (0.6, 0.12),
                                               (2.6, 0.12), (2.9, 0.22), (2.95, 0.22), (2.95, 0.0))
    retro_at: tuple[float, float, float] = (1.98, 0.12, 3.29)
    retro_radius: float = 0.09
    tank_at: tuple[float, float, float] = (1.45, -0.2, 5.4)  # the tank's front on its axis
    tank_radius: float = 0.45
    tank_length: float = 3.25
    engine: tuple[tuple[float, float, float], tuple[float, float, float]] = ((0.5, -0.05, 9.8), (2.12, 0.84, 11.7))
    nozzle_at: tuple[float, float, float] = (1.32, 0.42, 11.6)
    nozzle_size: tuple[float, float] = (1.15, 0.56)  # width, height
    nozzle_depth: float = 0.14
    fin: FinSpec = FinSpec()
    eye: tuple[float, float, float] = (0.0, 0.72, 4.5)


DEFAULT_SPEC = FraziSpec()


# --- parts ------------------------------------------------------------------------------------------------------------------
def _barrel(spec: FraziSpec, style: Style) -> Part:
    """A barrel along -z from its mount to the muzzle at the origin: a bore with a faintly glowing floor in a sleeve at the muzzle,
    a thin run, a flared foot."""
    profile = list(spec.barrel)
    materials = [style.material("gun_glow"), style.material("bore")] + [style.material("barrel")] * (len(profile) - 3)
    mesh = lathe(profile, 16, materials, creases=set(range(1, len(profile) - 1)))
    length, radius = profile[-1][0], max(r for _, r in profile)
    hit = Collision("capsule", (0.0, 0.0, 0.5 * length), radius=radius, height=length)
    return Part("gun", mesh, {"muzzle": Anchor([0.0, 0.0, 0.0], [0.0, 0.0, -1.0])}, [hit])


def _loft_boxes(stations: tuple[WingStation, ...], groups: tuple[tuple[int, int], ...], name: str) -> list:
    """Collision boxes round a wing loft, one a run of stations, each laid along its run's mid-line."""
    rings = wing_rings(stations, LENS, half_width)
    out = []
    for k, (a, b) in enumerate(groups):
        pts = np.concatenate(rings[a : b + 1])
        mid_a, mid_b = rings[a][:, [0, 2]].mean(axis=0), rings[b][:, [0, 2]].mean(axis=0)
        out.append(fitted_box(pts, f"{name}_{k}", yaw_basis(mid_b - mid_a)))
    return out


def _wing(style: Style) -> Part:
    """A wing (starboard): the forward prong, the body's outer panel and the aft prong, each its own loft, as one part."""
    hull = style.material("hull")
    pieces = [wing_loft(s, LENS, half_width, hull, "wing") for s in (PRONG, PANEL, AFT_PRONG)]
    collision = [*_loft_boxes(PRONG, ((0, 3), (3, 8)), "prong"), *_loft_boxes(PANEL, ((0, 5),), "panel"),
                 *_loft_boxes(AFT_PRONG, ((0, 2), (2, 6)), "aft")]
    panel = np.concatenate(wing_rings(PANEL, LENS, half_width))
    collision.append(fitted_box(panel[panel[:, 0] > 3.3], "tip", yaw_basis((0.0, 1.0))))
    return Part("wing", Mesh.concatenate(p.mesh for p in pieces), collision=collision)


def _cockpit(style: Style) -> Part:
    """The cockpit and its belly tub, the glass on the roof's two faces over the notch."""
    hull, glass = style.material("hull"), style.material("canopy_glass")
    paints = []
    for a, b in zip(COCKPIT[:-1], COCKPIT[1:], strict=True):
        roof = glass if CANOPY_Z[0] <= a.z and b.z <= CANOPY_Z[1] else hull
        paints.append([hull, hull, roof, roof, hull, hull, hull])
    mesh, _ = hex_loft(COCKPIT, paints, hull)
    pts = np.concatenate([s.ring() for s in COCKPIT])
    nose = pts[pts[:, 2] <= 5.4]
    tub = pts[(pts[:, 2] >= 5.4) & (pts[:, 1] < 0.0)]
    return Part("cockpit", mesh, {"eye": Anchor(DEFAULT_SPEC.eye, [0.0, 0.0, -1.0])},
                [fitted_box(nose, "nose"), fitted_box(tub, "tub")])


def _spine(style: Style) -> Part:
    hull = style.material("hull")
    mesh, _ = hex_loft(SPINE, [[hull] * 7] * (len(SPINE) - 1), hull)
    return Part("spine", mesh, collision=[fitted_box(np.concatenate([s.ring() for s in SPINE]), "")])


def _housing(spec: FraziSpec, style: Style) -> Part:
    lo, hi = spec.housing
    mesh = chamfered_box(lo, hi, 0.08, style.material("hull_panel"))
    retro = retro_port(spec.retro_radius, style).translated(spec.retro_at)
    return Part("housing", Mesh.concatenate([mesh, retro.mesh]), {"retro": retro.anchor("exit")}, [fitted_box(np.array([lo, hi]), "")])


def _engine(spec: FraziSpec, style: Style) -> Part:
    lo, hi = spec.engine
    mesh = chamfered_box(lo, hi, 0.06, style.material("hull_panel"))
    noz = oval_nozzle(*spec.nozzle_size, spec.nozzle_depth, 0.1, style).translated(spec.nozzle_at)
    centre_at = 0.5 * (np.array(lo) + np.array(hi))
    return Part("engine", Mesh.concatenate([mesh, noz.mesh]), {"main": noz.anchor("exit"), "center": Anchor(centre_at)},
                [fitted_box(np.array([lo, (hi[0], hi[1], hi[2] + spec.nozzle_depth)]), "")])


def _solids(spec: FraziSpec) -> dict[str, Any]:
    """What a part's hidden faces lie inside, by the name of the part that owns it (authored frame, both sides at once)."""
    _, body = lens_body(BODY_Z, LENS, half_width, WING_ROOT_X, STYLE.material("hull"))
    _, cockpit = hex_loft(COCKPIT, [[STYLE.material("hull")] * 7] * (len(COCKPIT) - 1), STYLE.material("hull"))
    _, spine = hex_loft(SPINE, [[STYLE.material("hull")] * 7] * (len(SPINE) - 1), STYLE.material("hull"))
    wing = [wing_solid(s, LENS, half_width) for s in (PRONG, PANEL, AFT_PRONG)]
    (hx0, hy0, hz0), (hx1, hy1, hz1) = spec.housing
    (ex0, ey0, ez0), (ex1, ey1, ez1) = spec.engine
    housing = box_solid((hx1 - hx0, hy1 - hy0, hz1 - hz0), (0.5 * (hx0 + hx1), 0.5 * (hy0 + hy1), 0.5 * (hz0 + hz1)))
    engine = box_solid((ex1 - ex0, ey1 - ey0, ez1 - ez0), (0.5 * (ex0 + ex1), 0.5 * (ey0 + ey1), 0.5 * (ez0 + ez1)))
    tx, ty, tz = spec.tank_at

    def sided(test):
        def inside(points: np.ndarray, margin: float) -> np.ndarray:
            p = np.array(points, dtype=float).reshape(-1, 3)
            p[:, 0] = np.abs(p[:, 0])
            return test(p, margin)

        return inside

    def tank(p: np.ndarray, margin: float) -> np.ndarray:
        r, z0, z1 = spec.tank_radius, tz + spec.tank_radius, tz + spec.tank_length - spec.tank_radius
        along = np.clip(p[:, 2], z0, z1)
        return np.sqrt((p[:, 0] - tx) ** 2 + (p[:, 1] - ty) ** 2 + (p[:, 2] - along) ** 2) < r - margin

    def union(solids: list[LoftSolid]):
        return lambda p, m: np.any([s.contains(p, m) for s in solids], axis=0)

    return {"body": body.contains, "cockpit": cockpit.contains, "spine": spine.contains, "wing": sided(union(wing)),
            "housing": sided(housing.contains), "engine": sided(engine.contains), "tank": sided(tank)}


def build_parts(spec: FraziSpec, style: Style, ctx: BuildContext, spacing: float) -> list[Placed]:
    """Every part in the authored frame, sampled, the port side mirrored from the starboard one (so the set is exactly symmetric);
    samples inside another body are dropped."""
    surface = layouts.frazi(tuple((z, x) for z, x in OUTLINE))
    solids = _solids(spec)

    def placed(part: Part, own: str, symmetric: bool) -> Placed:
        samples = sample_mesh(part.mesh, spacing, ctx.rng("surface", part.name))
        buried = np.zeros(len(samples), dtype=bool)
        for name, inside in solids.items():
            if name != own:
                buried |= inside(samples.positions, BURIED_MARGIN_M)
        samples = samples.subset(~buried)
        return Placed(part, samples.symmetrized("x") if symmetric else samples)

    def middle(part: Part, layout: str, own: str) -> Placed:
        return placed(part.renamed(part.name, group="hull").with_seams(surface[layout].mirrored_too()), own, True)

    body, _ = lens_body(BODY_Z, LENS, half_width, WING_ROOT_X, style.material("hull"))
    centre_parts = [middle(body, "body", "body"), middle(_cockpit(style), "cockpit", "cockpit"), middle(_spine(style), "spine", "spine")]
    tank_hit = Collision("capsule", (0.0, 0.0, 0.5 * spec.tank_length), radius=spec.tank_radius, height=spec.tank_length)
    tank = Part("tank", capsule_tank(spec.tank_radius, spec.tank_length, style.material("hull_panel")), collision=[tank_hit])
    starboard = [
        (_wing(style).with_seams(surface["wing_r"]), "wing"),
        (canted_fin(spec.fin, style.material("hull")).with_seams(surface["fin_r"]), "fin"),
        (_housing(spec, style).with_seams(surface["housing_r"]), "housing"),
        (_barrel(spec, style).translated(spec.barrel_at), "gun"),
        (tank.translated(spec.tank_at).with_seams(surface["tank_r"]), "tank"),
        (_engine(spec, style).with_seams(surface["engine_r"]), "engine"),
    ]
    sides: list[Placed] = []
    for part, own in starboard:
        right = placed(part.renamed(f"{part.name}_r"), own, False)
        left = Placed(right.part.mirrored("x").renamed(f"{part.name}_l"), right.samples.mirrored("x"))
        sides += [right, left]
    return centre_parts + sides


def chunk_of(part_name: str) -> str:
    """The break-up chunk a part belongs to: a wing and its fin, an engine and its nozzle, everything else the hull."""
    kind, _, side = part_name.rpartition("_")
    if kind in ("wing", "fin"):
        return f"wing_{side}"
    if kind == "engine":
        return f"engine_{side}"
    return "hull"


# --- paint ----------------------------------------------------------------------------------------------------------------
# The pale panel on the top and the belly (authored frame): from behind the canopy, its front edge swept forward outboard, back to
# the aft prongs' roots, inset from the outline so the green frame shows round it.
PANEL_FRONT_Z = 5.7
PANEL_FRONT_SWEEP = 0.3  # metres forward for each metre outboard
PANEL_BACK_Z = 10.3
FRAME_M = 0.5  # the green frame's width inside the outline
LINE_M = 0.12  # the dark line round the panel
# One chevron a side, its point outboard: (x, z) of the point and of its two arms' inboard ends.
CHEVRON_POINT = (3.0, 7.7)
CHEVRON_ENDS = ((1.6, 6.5), (1.6, 8.9))
CHEVRON_WIDTH_M = 0.35
# The fins wear the hull's scheme too: a pale panel inset from their edges inside a green border.
FIN_FRAME_M = 0.28
# The red light on each fin's inner face (Q114): a lamp at the fin's root by the engines, one above the wing and one below, so the
# light is brightest there and fades toward the tips and the edges.
FIN_LAMP_Z = 14.4
FIN_LAMP_RISE = 0.25  # metres above and below the wing's plane
FIN_LAMP_TILT = 0.35  # how far each lamp leans toward its tip, per metre outboard
FIN_LAMP_IN_M = 0.55
FIN_LAMP_RANGE_M = 3.0
FIN_LAMP_CONE_DEG = (85.0, 15.0)  # outer, inner


def _within(values: np.ndarray, lo: float, hi: float, soft: float = 0.01) -> np.ndarray:
    return np.clip((np.minimum(values - lo, hi - values)) / soft + 0.5, 0.0, 1.0)


def _panel_inset(a: np.ndarray) -> np.ndarray:
    """How far inside the pale panel each point lies (authored frame, metres; negative outside it)."""
    x, z = np.abs(a[:, 0]), a[:, 2]
    edge = np.interp(z, [p[0] for p in OUTLINE], [p[1] for p in OUTLINE]) - FRAME_M
    return np.minimum.reduce([edge - x, z - (PANEL_FRONT_Z - PANEL_FRONT_SWEEP * x), PANEL_BACK_Z - z])


def _faces_up_or_down(normals: np.ndarray) -> np.ndarray:
    return (np.abs(normals[:, 1]) > 0.3).astype(float)


def line_cover(points: np.ndarray, normals: np.ndarray, offset: np.ndarray) -> np.ndarray:
    """The dark line round the pale panel, laid under it so only its rim shows (centred frame)."""
    return _within(_panel_inset(points + offset), -LINE_M, 99.0) * _faces_up_or_down(normals)


def panel_cover(points: np.ndarray, normals: np.ndarray, offset: np.ndarray) -> np.ndarray:
    """The pale panel inside the green frame, on the top and the belly (centred frame)."""
    return _within(_panel_inset(points + offset), 0.0, 99.0) * _faces_up_or_down(normals)


def _segment_distance(x: np.ndarray, z: np.ndarray, a: tuple[float, float], b: tuple[float, float]) -> np.ndarray:
    ax, az, dx, dz = a[0], a[1], b[0] - a[0], b[1] - a[1]
    t = np.clip(((x - ax) * dx + (z - az) * dz) / (dx * dx + dz * dz), 0.0, 1.0)
    return hypot(x - ax - t * dx, z - az - t * dz)


def chevron_cover(points: np.ndarray, normals: np.ndarray, offset: np.ndarray) -> np.ndarray:
    """Where the chevrons lie (centred frame): one bold chevron a side on the panel, its point outboard, top and belly."""
    a = points + offset
    x, z = np.abs(a[:, 0]), a[:, 2]
    d = np.minimum(*(_segment_distance(x, z, CHEVRON_POINT, end) for end in CHEVRON_ENDS))
    return _within(d, -1.0, 0.5 * CHEVRON_WIDTH_M) * _faces_up_or_down(normals)


def _fin_inset(a: np.ndarray, spec: FinSpec) -> np.ndarray:
    """How far inside a fin's outline each point lies, along its span and its chord (authored frame, metres)."""
    y, z = a[:, 1], a[:, 2]
    ys = [spec.lower[0], spec.root_y, spec.upper[0]]
    lead = np.interp(y, ys, [spec.lower[1], spec.root[0], spec.upper[1]])
    trail = np.interp(y, ys, [spec.lower[2], spec.root[1], spec.upper[2]])
    return np.minimum.reduce([z - lead, trail - z, spec.upper[0] - y, y - spec.lower[0]])


def fin_line_cover(points: np.ndarray, normals: np.ndarray, offset: np.ndarray, spec: FinSpec) -> np.ndarray:
    """The dark line round each fin's pale panel, on its two broad faces (centred frame)."""
    return _within(_fin_inset(points + offset, spec), FIN_FRAME_M - LINE_M, 99.0) * (np.abs(normals[:, 0]) > 0.5)


def fin_panel_cover(points: np.ndarray, normals: np.ndarray, offset: np.ndarray, spec: FinSpec) -> np.ndarray:
    """Each fin's pale panel inside its green border, on its two broad faces (centred frame)."""
    return _within(_fin_inset(points + offset, spec), FIN_FRAME_M, 99.0) * (np.abs(normals[:, 0]) > 0.5)


def fin_lamps(spec: FinSpec, sign: float) -> list[tuple[np.ndarray, np.ndarray]]:
    """Where the lamps that light a fin's inner face sit and which way they shine (authored frame): at its root, inboard of it,
    shining out at it, so only the face toward the other fin and the hull catches the red, and most of it near the root."""
    x = sign * (spec.x_root - FIN_LAMP_IN_M)
    return [(np.array([x, spec.root_y + up * FIN_LAMP_RISE, FIN_LAMP_Z]), np.array([sign, up * FIN_LAMP_TILT, 0.0]) / hypot(1.0, FIN_LAMP_TILT))
            for up in (1.0, -1.0)]


def markings_for(placed: list[Placed], offset: np.ndarray) -> dict[str, tuple[Marking, ...]]:
    """What the maps paint on each part beyond its plating (centred frame): soot behind each nozzle and each retro port; on the
    body and the wings the pale panel inside the green frame, its dark line and the orange chevrons; on the fins a pale panel in a
    green border and the red light on their inner faces."""
    off = np.asarray(offset, dtype=float)
    line, panel, chevron = capture_albedo(LINE), capture_albedo(PALE), capture_albedo(CHEVRON)
    fin, light = DEFAULT_SPEC.fin, lin(FIN_LIGHT)
    out: dict[str, list[Marking]] = {}
    for p in placed:
        name, kind = p.part.name, p.part.name.rpartition("_")[0]
        marks = out.setdefault(name, [])
        if kind == "engine":
            a = p.part.anchor("main")
            marks.append(Marking.soot(name, a.position, a.direction, 0.45, 0.4, 0.8))
        elif kind == "housing":
            a = p.part.anchor("retro")
            marks.append(Marking.soot(name, a.position, a.direction, 0.15, 0.2, 0.6))
        elif kind == "wing" or name == "body":
            marks.append(Marking.paint(name, line, lambda q, n: line_cover(q, n, off)))
            marks.append(Marking.paint(name, panel, lambda q, n: panel_cover(q, n, off)))
            marks.append(Marking.paint(name, chevron, lambda q, n: chevron_cover(q, n, off)))
        elif kind == "fin":
            marks.append(Marking.paint(name, line, lambda q, n: fin_line_cover(q, n, off, fin)))
            marks.append(Marking.paint(name, panel, lambda q, n: fin_panel_cover(q, n, off, fin)))
            sign = -1.0 if name.endswith("_l") else 1.0
            marks += [Marking.flood(name, lamp - off, direction, *FIN_LAMP_CONE_DEG, FIN_LAMP_RANGE_M, light, FIN_LIGHT_STRENGTH)
                      for lamp, direction in fin_lamps(fin, sign)]
    return {name: tuple(marks) for name, marks in out.items() if marks}


def textured_parts(placed: list[Placed], offset: np.ndarray) -> list[TexturedPart]:
    """The hull parts as the textured mesh takes them: mesh, panel phase, markings and drawn surface; no livery."""
    marks = markings_for(placed, offset)
    return [TexturedPart(p.part.mesh, phase_steps(p.part.name, True), marks.get(p.part.name, ()), p.part.name, 0, p.part.seams)
            for p in placed if p.hull]


# --- hardpoints -----------------------------------------------------------------------------------------------------------
def _rcs_ports(offset: np.ndarray) -> list[tuple[str, str, np.ndarray, np.ndarray]]:
    """Cosmetic RCS ports (centred frame): up, down and outboard at each prong's front, up and down at each wing corner, and
    outboard at each aft prong; the port side mirrors starboard."""
    starboard = (
        ("nose_u", (2.15, 0.26, 0.9), (0.0, 1.0, 0.0)), ("nose_d", (2.15, 0.13, 0.9), (0.0, -1.0, 0.0)),
        ("nose_x", (2.30, 0.24, 1.1), (1.0, 0.0, 0.0)), ("tip_u", (3.95, 0.325, 8.95), (0.0, 1.0, 0.0)),
        ("tip_d", (3.95, 0.155, 8.95), (0.0, -1.0, 0.0)), ("tail_x", (2.55, 0.25, 14.0), (1.0, 0.0, 0.0)),
    )  # fmt: skip
    out = []
    for side, sign in (("r", 1.0), ("l", -1.0)):
        flip = np.array([sign, 1.0, 1.0])
        for place, at, exhaust in starboard:
            out.append((f"{side}_{place}", side, np.array(at) * flip - offset, np.array(exhaust) * flip))
    return out


def hardpoints(placed: list[Placed], offset: np.ndarray, chunks: list[dict[str, Any]]) -> dict[str, Any]:
    """The hardpoints document (centred Godot frame) from the placed parts; ``chunks`` are the ``write_chunks`` entries."""
    by_name = {p.part.name: p.part for p in placed}
    lo, hi = Mesh.concatenate(p.part.mesh for p in placed if p.hull).bounds()
    thrust_y = float(np.mean([by_name[f"engine_{s}"].anchor("main").position[1] for s, _ in POD_SIDES]))
    mass = mass_properties(placed, thrust_y)

    pods = []
    for name, side in POD_SIDES:
        engine, housing = by_name[f"engine_{name}"], by_name[f"housing_{name}"]
        main, retro = engine.anchor("main"), housing.anchor("retro")
        pods.append({
            "name": name,
            "side": side,
            "center": rounded(engine.anchor("center").position),
            "main": {"position": rounded(main.position), "exhaust": rounded(main.direction), "radius": round(0.5 * DEFAULT_SPEC.nozzle_size[1], 3)},
            "retro": {"position": rounded(retro.position), "exhaust": rounded(retro.direction), "radius": DEFAULT_SPEC.retro_radius},
        })
    rcs = [{"name": n, "pod": pod, "position": rounded(at), "exhaust": rounded(ex), "tags": pilot_tags(at, ex, mass.center_of_mass)}
           for n, pod, at, ex in _rcs_ports(offset)]
    muzzles = [{"name": n, "position": rounded(by_name[f"gun_{s}"].anchor("muzzle").position), "direction": rounded(by_name[f"gun_{s}"].anchor("muzzle").direction)}
               for n, s in zip(MUZZLE_ORDER, ("l", "r"), strict=True)]
    root_y = 0.5 * (LENS.at(WING_ROOT_X / half_width(7.6))[0] + LENS.at(WING_ROOT_X / half_width(7.6))[1])
    joints = {
        "hull": np.array([0.0, thrust_y, 0.0]),
        **{f"wing_{s}": np.array([sign * WING_ROOT_X, float(root_y), 7.6]) - offset for s, sign in (("l", -1.0), ("r", 1.0))},
        **{f"engine_{s}": np.array([sign * 1.31, 0.4, DEFAULT_SPEC.engine[0][2]]) - offset for s, sign in (("l", -1.0), ("r", 1.0))},
    }
    eye = by_name["cockpit"].anchor("eye")
    wing_tip = np.array([OUTLINE[2][1] + NAV_LIGHT_CLEARANCE_M, LENS.tip_y, OUTLINE[2][0]]) - offset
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
        "collision": collision_entries(placed),
        "nav_lights": {
            "port": rounded(wing_tip * np.array([-1.0, 1.0, 1.0])),
            "starboard": rounded(wing_tip),
            "top": rounded((0.0, body_top + NAV_LIGHT_CLEARANCE_M, 9.4 - offset[2])),
            "top_lamp": rounded((0.0, body_top + NAV_LAMP_HEIGHT_M, 8.0 - offset[2])),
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


__all__ = ["ASSET_ID", "CHUNK_ORDER", "DEFAULT_SPEC", "GENERATOR_VERSION", "OUTLINE", "REFERENCE_LENGTH_M", "REFERENCE_MAPPING", "STYLE",
           "FraziSpec", "build", "build_parts", "chunk_of", "half_width", "hardpoints", "markings_for"]
