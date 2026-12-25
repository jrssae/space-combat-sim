"""The Asimov-class liner's sphere and its shuttle bay (M10-T53, Q84), on the capital library: what the source model's own faces
(``ea_asimov_hull.py``) cannot give, since a band of the sphere turns, wears a ship's livery and holds a bay for the traffic.

Authored frame: x to starboard, y up from the sphere's axis, z aft from the saucer's nose; 600 m long (docs/assets-capital.md,
"M10 lengths (T01)"). The sphere, its two sunken bands and its flat faces stand where the source model has them; docs/design-references.md
describes the ship.

Bow to stern:

* **forward face** (171 to 202 m outside, its structure to 226 m): the sphere cut flat at 183 m, a sharp collar round a deep terraced
  bowl (the show's cavity, Q95, not the model's shallow disc) the spine runs into, and in the bowl's floor the hexagonal mouth below
  the spine (open, 45 x 27 m, a frame 2 m deep);
* **shuttle bay** (216 to 321 m, Q84, Q96, Q284): the hall behind the mouth, straight back inside the fixed core the band turns
  round: 110 m wide, 105 m deep, 23.2 m high, a berth for a crew shuttle to starboard, one for a Kestrel with folded wings to port, and
  between them on the middle line a cradle arm for a visitor, each on its own lane through the mouth (``shuttle_bay``);
* **habitat band** (226 to 428 m): the sphere's middle, which turns (its own piece), in two halves split at the equator so the
  luxury variant (T56) can part them; the skin from the ring back (202 to 226 m) turns with it, so a ship's bars run unbroken from
  the ring. Its forward edge is the sunken dark band with the lit windows. A habitat ring: its collision is a ring round the fixed core
  as far back as the core reaches (the sphere's middle), solid aft of it;
* **aft cap** (428 to 493 m): the rest of the sphere from inside the aft sunken band, with a flat stern like the face.
"""

from __future__ import annotations

import dataclasses
import math
from collections.abc import Sequence

import numpy as np

from ..core import collision as col
from ..core.geometry import Material, Mesh, lathe
from ..core.portable_math import hypot
from ..styles import Style
from . import capital as cp
from . import capital_bays as bays
from . import capital_solids as cs
from .capital_hull import HullRoles
from .raider_carrier import flat
from .solids import Solid, lathe_solid

LENGTH_M = 600.0
SPHERE_Z, SPHERE_R = 331.5, 173.7  # the sphere's centre on the axis and its radius
FACE_Z = 183.0  # where the sphere is cut flat for its forward face
COLLAR = (171.5, 60.0, 66.5)  # the collar's sharp ridge round the bowl: its z, the bowl's radius at its foot and the ridge's own
# The bowl inside the collar (Q95: the show's deep cavity): its terraces, each (z it begins at, radius there, radius at its foot),
# a ledge between one and the next, the last standing on the floor.
BOWL = ((174.5, 60.0, 58.5), (183.0, 53.0, 50.5), (198.0, 45.5, 42.0))
BOWL_FLOOR_Z = 214.0
RIB_DEPTH = 2.0  # how far the ribs on the bowl's walls stand out
# The two sunken bands' floors as (z, radius), the source model's, from edge to edge; the habitat band turns from the forward one's fore
# edge to a seam in the middle of the aft one's floor.
FORE_GROOVE = ((226.2, 138.14), (230.6, 139.0), (235.0, 140.4), (241.4, 145.0), (243.1, 147.4), (245.4, 150.86))
AFT_GROOVE = ((418.9, 150.11), (421.2, 147.4), (423.0, 145.0), (429.3, 140.4), (433.7, 139.0), (438.1, 137.14))
FORE_SEAM_Z, AFT_SEAM_Z = FORE_GROOVE[0][0], 428.0
SEAM_WIDTH, SEAM_LIP = 0.3, 1.2  # the gap the band turns past, and how far its edges turn in; a tongue under it hides the inside
STERN = ((482.8, 85.3), (492.8, 66.5), (482.8, 45.0))  # the flat stern's edge, its ridge and the dish inside it, as the face's
BAND_PIVOT = (0.0, 0.0, SPHERE_Z)
# The hexagonal mouth below the spine (the reference's, about 45 x 30 m): its outline in the bowl's floor and how deep it runs.
HEX = ((22.5, -21.5), (11.5, -8.0), (-11.5, -8.0), (-22.5, -21.5), (-11.5, -35.0), (11.5, -35.0))
HEX_BACK_Z = 216.0  # the mouth is a frame this deep; the shuttle bay's hall begins behind it
# The shuttle bay (Q84, Q96): a hall straight back behind the mouth, inside the fixed core the habitat band turns round. Its
# two berths lie either side of the mouth's axis, each on a straight lane through the mouth's middle (a fan: a craft is as
# wide as half the mouth, so two cannot pass it side by side); the deck stands above the mouth's lower edge, where a folded
# Kestrel passes the mouth with the same room above and below.
BAY_NAME = "bay_shuttle"
BAY_SIZE, BAY_DEPTH = (110.0, 23.2), 105.0  # the hall across and up, and how far back it runs
BAY_DECK_Y = -31.2
BAY_CRAFT = ("ea_shuttle", "ea_atmo_shuttle")  # the ship's own berths: the crew shuttle to starboard, the Kestrel to port
VISITOR_GAP_M = 3.0  # a visitor's stern hangs this far ahead of the back wall
# Berth by berth: whose it is, its way out turned this far to starboard of straight ahead, and how far back along that from the mouth's
# plane it lies: an own craft's middle, a visitor's stern (its own length and height set where its middle hangs).
BAY_USE = ("own", "own", "visitor")
BAY_FAN_DEG = (-26.0, 22.0, 0.0)
BAY_RUN_M = (80.0, 90.0, BAY_DEPTH - VISITOR_GAP_M)
BAY_DOOR_M = (45.4, 27.1)  # the shutter across the mouth, inside its frame
ARM_Y, ARM_REACH_M = -21.5, 2.4  # the visitors' cradle arm: its height, the mouth's middle, and how far it stands off the back wall
# The hall's lamp: a warm white (no red bay lamps on a liner, Q253), soft enough to light the walls evenly.
HALL_LIGHT, HALL_LIGHT_ENERGY, HALL_LIGHT_ATTENUATION = (1.0, 0.96, 0.9), 6.0, 0.8
CORE_R, CORE_SIDES, CORE_END_Z = 68.0, 16, SPHERE_Z  # the fixed core the band's collision turns round, and where it ends
# The docking collars (Q84): ahead of the collar's teeth below the spine, at these angles from starboard (the port two are the
# twins), where a crew shuttle backed onto one lies clear of the spine, the saucer and its neighbor.
COLLAR_TEETH_DEG = (-34.5, -70.5)
COLLAR_NAMES = ("collar_upper_r", "collar_lower_r")
COLLAR_AT_R, COLLAR_FACE_Z, COLLAR_BACK_Z = 67.5, 163.4, 170.5  # a lock's middle from the axis, its face, and its root in the tooth
COLLAR_R = 2.6  # a lock's radius
# The lit windows in the forward sunken band: a group in the middle between each two clamps, so many panes round by so many along.
WINDOW_GROUPS, WINDOW_PANES, WINDOW_PITCH_M, WINDOW_ROWS_Z, WINDOW_HALF_M = 12, 4, 8.0, (234.0, 236.2, 238.4), (2.6, 0.65)
SIDES = 96  # the sphere's segments round the axis: a meridian band is a whole number of them

PANEL = HullRoles(side="hull_panel", deck="hull_panel", keel="hull_panel", cap="hull_panel")
@dataclasses.dataclass(frozen=True)
class Pattern:
    """How the sphere is painted (Q95, the show's layout): a band-coloured ring round the forward face from ``ring_z`` to
    ``ring_end_z`` (about as wide as a bar), a white rim inside it, and bars running aft from the ring to the aft groove,
    ``bar_half_m`` to each side of their meridians, white between them. A ship has one of ``bar_counts`` (the game draws the
    bars, by the ship's name)."""

    ring_z: float = 187.0
    ring_end_z: float = 202.0
    bar_counts: tuple[int, ...] = (6, 8)
    bar_half_m: float = 12.5


def sphere_r(z: float) -> float:
    """The sphere's radius across the axis at ``z``."""
    return math.sqrt(max(SPHERE_R**2 - (z - SPHERE_Z) ** 2, 0.0))


def _arc(z0: float, z1: float, step_deg: float = 3.0) -> list[tuple[float, float]]:
    """The sphere's outline from ``z0`` to ``z1`` as (z, r), a point every ``step_deg`` of its polar angle."""
    a0, a1 = (math.acos((z - SPHERE_Z) / SPHERE_R) for z in (z0, z1))
    n = max(2, int(math.ceil(abs(a1 - a0) / math.radians(step_deg))))
    zs = [SPHERE_Z + SPHERE_R * math.cos(a) for a in np.linspace(a0, a1, n + 1)]
    zs[0], zs[-1] = z0, z1
    return [(z, sphere_r(z)) for z in zs]


def _outline(z0: float, z1: float) -> list[tuple[float, float]]:
    """The sphere's collision outline from ``z0`` to ``z1`` as (z, r): steps of at most 15 degrees of arc, on a sphere grown so each
    step's chord touches the surface (the whole zone inside them, none of it much more than a meter and a half out)."""
    a0, a1 = (math.acos(np.clip((z - SPHERE_Z) / SPHERE_R, -1.0, 1.0)) for z in (z0, z1))
    n = max(1, int(math.ceil(abs(a1 - a0) / math.radians(15.0))))
    grown = SPHERE_R / math.cos(0.5 * abs(a1 - a0) / n)
    angles = np.linspace(a0, a1, n + 1)
    zs = [SPHERE_Z + grown * math.cos(a) for a in angles]
    zs[0], zs[-1] = z0, z1
    return [(z, grown * math.sin(a)) for z, a in zip(zs, angles, strict=True)]


def _hull_shapes(name: str, outline: Sequence[tuple[float, float]]) -> list:
    """Collision for a zone of the sphere: a solid convex step between each two points of its ``outline``."""
    z0 = outline[0][0]
    return cs._round_shapes(name, np.array([0.0, 0.0, z0]), np.array([0.0, 0.0, 1.0]), [(z - z0, max(r, 1.0)) for z, r in outline], 32)


def _revolved(name: str, profile: Sequence[tuple[float, float]], mats: Material | Sequence[Material], shapes: list,
              outline: Sequence[tuple[float, float]], creases: Sequence[int] = ()) -> cp.Module:
    """A zone of the sphere: ``profile`` (z, r) lathed round the axis, ``outline`` the (z, r) it buries (increasing z)."""
    mesh = lathe(profile, SIDES, mats, creases=creases)
    return cp.module(name, mesh, shapes, solid=lathe_solid(list(outline)))


def _ring_shapes(name: str, outline: Sequence[tuple[float, float]]) -> list:
    """Collision for a zone of the sphere as a ring round the fixed core: ``_hull_shapes``' steps, each in sectors whose inner
    faces are the core's sides (the band is a habitat ring; the shuttle bay lies in the core, which does not turn)."""
    step = 2.0 * math.pi / CORE_SIDES
    reach = 1.0 / math.cos(0.25 * step)  # three outer corners a sector, as col.ring_sectors
    out = []
    for i, ends in enumerate(zip(outline, outline[1:], strict=False)):
        for k in range(CORE_SIDES):
            b = k * step
            pts = [(r * math.cos(a), r * math.sin(a), z) for z, outer in ends
                   for r, a in ((CORE_R, b), (CORE_R, b + step), (outer * reach, b), (outer * reach, b + 0.5 * step), (outer * reach, b + step))]
            out.append(col.hull(f"{name}_{i}_{k:02d}", np.array(pts)))
    return out


def _round_the_core(solid: Solid) -> Solid:
    """``solid`` without the fixed core: what the band buries, which is nothing of the bay's hall."""
    def test(p: np.ndarray, margin: float) -> np.ndarray:
        return solid.test(p, margin) & ((hypot(p[:, 0], p[:, 1]) > CORE_R) | (p[:, 2] > CORE_END_Z))

    return Solid(test, solid.local_bounds)


def _put(section: str, m: cp.Module, side: str = cp.CENTRE) -> cp.Module:
    return m.in_section(section).on_side(side)


# --- the forward face ----------------------------------------------------------------------------------------------------
def _bowl_r(z: np.ndarray) -> np.ndarray:
    """The bowl's radius at each ``z``, from the collar's ridge in; nothing ahead of it or behind the floor."""
    (ridge_z, foot_r, ridge_r), foot_z = COLLAR, BOWL[0][0]
    out = np.where((z >= ridge_z) & (z < foot_z), ridge_r + (foot_r - ridge_r) * (z - ridge_z) / (foot_z - ridge_z), 0.0)
    ends = [t[0] for t in BOWL[1:]] + [BOWL_FLOOR_Z]
    for (z0, top, foot), z1 in zip(BOWL, ends, strict=True):
        out = np.where((z >= z0) & (z < z1), top + (foot - top) * (z - z0) / (z1 - z0), out)
    return out


def _bowl_floor(material: Material, tunnel: Material, sill: Material) -> Mesh:
    """The bowl's floor, with the hexagonal mouth through it, the mouth's frame and the sill under the bay's deck."""
    hex_pts = np.array(HEX)
    centre = hex_pts.mean(axis=0)
    floor_z, floor_r = BOWL_FLOOR_Z, BOWL[-1][2]
    corners = [math.atan2(*(p - centre)[::-1]) for p in hex_pts]
    angles = sorted(set(corners) | set(np.linspace(-math.pi, math.pi, 73)[:-1].tolist()))
    quads = []
    for a, b in zip(angles, angles[1:] + angles[:1], strict=True):
        pts = []
        for t in (a, b):
            d = np.array([math.cos(t), math.sin(t)])
            inner = _ray_to_polygon(centre, d, hex_pts)
            # Where the ray from the mouth's centre leaves the floor's circle.
            bq = float(centre @ d)
            outer = centre + d * (-bq + math.sqrt(bq * bq - float(centre @ centre) + floor_r**2))
            pts.append((inner, outer))
        (ia, oa), (ib, ob) = pts
        quads.append(flat([(*ia, floor_z), (*oa, floor_z), (*ob, floor_z), (*ib, floor_z)], material, (0.0, 0.0, floor_z + 10.0)))
    axis = (float(centre[0]), float(centre[1]), 0.5 * (floor_z + HEX_BACK_Z))
    walls = [flat([(*a, floor_z), (*b, floor_z), (*b, HEX_BACK_Z), (*a, HEX_BACK_Z)], tunnel, (axis[0] + 3.0 * (a[0] + b[0] - 2 * axis[0]), axis[1] + 3.0 * (a[1] + b[1] - 2 * axis[1]), axis[2]))
             for a, b in zip(HEX, HEX[1:] + HEX[:1], strict=True)]
    below = _clip_xy(list(HEX), lambda p: BAY_DECK_Y - p[1])
    plate = flat([(*p, HEX_BACK_Z) for p in below], sill, (axis[0], axis[1], HEX_BACK_Z + 10.0))
    return Mesh.concatenate([*quads, *walls, plate])


def _ray_to_polygon(origin: np.ndarray, d: np.ndarray, poly: np.ndarray) -> np.ndarray:
    """Where a ray from inside a convex polygon leaves it."""
    best = math.inf
    for a, b in zip(poly, np.roll(poly, -1, axis=0), strict=True):
        e, w = b - a, a - origin
        den = d[0] * e[1] - d[1] * e[0]
        if abs(den) < 1e-12:
            continue
        t = (w[0] * e[1] - w[1] * e[0]) / den
        u = (w[0] * d[1] - w[1] * d[0]) / den
        if t > 1e-9 and -1e-9 <= u <= 1.0 + 1e-9:
            best = min(best, t)
    return origin + best * d


def _clip_xy(poly: list[tuple[float, float]], keep) -> list[tuple[float, float]]:  # noqa: ANN001 - keep(p) linear in p
    """The part of a convex outline where ``keep(p)`` is not negative."""
    out: list[tuple[float, float]] = []
    for a, b in zip(poly, poly[1:] + poly[:1], strict=True):
        fa, fb = keep(a), keep(b)
        if fa >= 0.0:
            out.append(a)
        if (fa >= 0.0) != (fb >= 0.0):
            t = fa / (fa - fb)
            out.append((a[0] + t * (b[0] - a[0]), a[1] + t * (b[1] - a[1])))
    return out


COLLAR_SLOPE = ((181.5, 86.8),)  # the collar's outside between its face and the sphere's edge, as (z, r)


def _cap_solid(z0: float, z1: float) -> Solid:
    """What the forward cap buries under its skin from ``z0`` to ``z1`` (and, from the face, its collar): the sphere there, less
    the bowl (where the spine runs in) and the open mouth."""
    cz, _, c1 = COLLAR
    outline = ((cz, c1), *COLLAR_SLOPE, (FACE_Z, sphere_r(FACE_Z)))
    hex_pts = np.array(HEX)
    edges = [(a, b - a) for a, b in zip(hex_pts, np.roll(hex_pts, -1, axis=0), strict=True)]

    def test(p: np.ndarray, margin: float) -> np.ndarray:
        r = hypot(p[:, 0], p[:, 1])
        z = p[:, 2]
        ball = (z > z0) & (z < z1 - (margin if z1 == FORE_SEAM_Z else 0.0)) & (np.linalg.norm(p - np.array([0.0, 0.0, SPHERE_Z]), axis=1) < SPHERE_R - margin)
        if z0 != FACE_Z:
            ball &= r > c1  # the skin behind the ring buries what stands under it, never the bowl's floor
        ring = (z0 == FACE_Z) & (z > cz + margin) & (z <= FACE_Z) & (r < np.interp(z, [q[0] for q in outline], [q[1] for q in outline]) - margin)
        bowl = (z < BOWL_FLOOR_Z + margin) & (r < _bowl_r(z) + margin)
        in_mouth = z < HEX_BACK_Z + margin
        for a, e in edges:
            in_mouth &= (e[0] * (p[:, 1] - a[1]) - e[1] * (p[:, 0] - a[0])) > -margin  # left of each edge, the outline running anticlockwise
        return (ball | ring) & ~bowl & ~in_mouth

    big = SPHERE_R
    return Solid(test, ((-big, -big, cz if z0 == FACE_Z else z0), (big, big, z1)))


def _bowl_shapes(count: int = 16) -> list:
    """Collision for the collar and the bowl's walls down to its floor, in ``count`` sectors round the axis, a shape a terrace:
    the walls stand a metre in, so the ribs on them are inside."""
    cz, _, c1 = COLLAR
    reach = 1.0 / math.cos(0.25 * 2.0 * math.pi / count)  # three outer corners a sector, as col.ring_sectors
    ends = [t[0] for t in BOWL[1:]] + [BOWL_FLOOR_Z]
    out = []
    for k in range(count):
        a0 = 2.0 * math.pi * k / count
        a1 = a0 + 2.0 * math.pi / count
        for tier, ((z0, top, foot), z1) in enumerate(zip(BOWL, ends, strict=True)):
            inner = ((top - 0.5 * RIB_DEPTH, z0), (foot - 0.5 * RIB_DEPTH, z1))
            outer = ((c1, cz), *((r, z) for z, r in COLLAR_SLOPE), (sphere_r(FACE_Z), FACE_Z)) if tier == 0 else \
                ((sphere_r(z0) + 0.6, z0), (sphere_r(z1) + 0.6, z1))
            pts = [(r * math.cos(a), r * math.sin(a), z) for r, z in inner for a in (a0, a1)]
            pts += [(r * reach * math.cos(a), r * reach * math.sin(a), z) for r, z in outer for a in (a0, 0.5 * (a0 + a1), a1)]
            out.append(col.hull(f"cap_bowl_{tier}_{k:02d}", np.array(pts)))
    return out


def _mouth_shapes() -> list:
    """Collision for the mouth's frame, from the bowl's floor to the bay's hall, round the hexagonal mouth and not across it
    (shuttles fly in there): the parts above and below it and, each side, above and below its pointed end."""
    def edge(a: tuple[float, float], b: tuple[float, float]):  # noqa: ANN202 - the side of the hex edge a-b away from its middle
        centre = np.array(HEX).mean(axis=0)
        n = np.array([b[1] - a[1], a[0] - b[0]])
        n = n if float(n @ (np.array(a) - centre)) > 0.0 else -n
        return lambda p: float(n @ (np.array(p) - np.array(a)))

    top, low = HEX[1][1], HEX[4][1]
    mid = HEX[0][1]
    regions = {
        "top": [lambda p: p[1] - top],
        "low": [lambda p: low - p[1]],
        "side_up_r": [lambda p: top - p[1], lambda p: p[1] - mid, edge(HEX[0], HEX[1]), lambda p: p[0]],
        "side_low_r": [lambda p: mid - p[1], lambda p: p[1] - low, edge(HEX[5], HEX[0]), lambda p: p[0]],
    }
    regions["side_up_l"] = [regions["side_up_r"][0], regions["side_up_r"][1], edge(HEX[2], HEX[3]), lambda p: -p[0]]
    regions["side_low_l"] = [regions["side_low_r"][0], regions["side_low_r"][1], edge(HEX[3], HEX[4]), lambda p: -p[0]]
    sides = 24
    out = []
    for name, keeps in regions.items():
        rings = []
        for z in (BOWL_FLOOR_Z, HEX_BACK_Z):
            r = (sphere_r(z) + 0.6) / math.cos(math.pi / sides)
            poly = [(r * math.cos(a), r * math.sin(a)) for a in np.linspace(0.0, 2.0 * math.pi, sides, endpoint=False)]
            for keep in keeps:
                poly = _clip_xy(poly, keep)
            rings += [(x, y, z) for x, y in poly]
        out.append(col.hull(f"cap_mouth_{name}", np.array(rings)))
    return out


def _on_wall(deg: float) -> bool:
    """Whether the bowl's wall at this angle (from starboard) shows: on the starboard half, clear of the spine above."""
    return -90.0 < deg < 14.0


def bowl_fittings(s: Style, section: str = "face") -> list[cp.Module]:
    """What stands on the bowl's walls (the show's cavity is full of structure): ribs down every terrace, fewer the deeper, and
    a few lit ports low on the inner walls. The starboard half; the spine hides the wall above it."""
    ends = [t[0] for t in BOWL[1:]] + [BOWL_FLOOR_Z]
    ribs: list[Mesh] = []
    lights: list[Mesh] = []
    glow = s.material("window")
    for tier, ((z0, top, foot), z1) in enumerate(zip(BOWL, ends, strict=True)):
        step = (11.25, 15.0, 22.5)[tier]
        for k in range(int(360.0 / step)):
            deg = -180.0 + (k + 0.5) * step
            if not _on_wall(deg):
                continue
            a = math.radians(deg)
            u, v = np.array([math.cos(a), math.sin(a), 0.0]), np.array([-math.sin(a), math.cos(a), 0.0])
            pts = [(r + dr) * u + w * v + np.array([0.0, 0.0, z]) for r, z in ((top, z0 + 0.4), (foot, z1))
                   for dr in (0.4, -RIB_DEPTH) for w in (-0.8, 0.8)]
            ribs.append(cs.convex("rib", pts, s, PANEL, skin=cp.SKIN_FITTING).part.mesh)
            if tier > 0 and deg < -20.0:
                # A lit port between this rib and the next, facing the axis.
                b = math.radians(deg + 0.5 * step)
                z = 0.5 * (z0 + z1)
                r = 0.5 * (top + foot) - 0.15
                p = np.array([r * math.cos(b), r * math.sin(b), z])
                t = np.array([-math.sin(b), math.cos(b), 0.0])
                lights.append(flat([p + su * 1.2 * t + np.array([0.0, 0.0, sv * 0.7]) for su, sv in ((-1, -1), (1, -1), (1, 1), (-1, 1))], glow, (2.0 * p[0], 2.0 * p[1], z)))
    # Their collision is the walls' own; each module's token shape lies buried in the collar.
    mid = 0.5 * (COLLAR[1] + COLLAR[2])
    buried = (mid * math.cos(math.radians(-45.0)), mid * math.sin(math.radians(-45.0)), FACE_Z)
    return [_put(section, cp.module("bowl_ribs_r", Mesh.concatenate(ribs), [col.box("bowl_ribs_r", buried, (2.0, 2.0, 2.0))], skin=cp.SKIN_FITTING), cp.RIGHT),
            _put(section, cp.module("bowl_ports_r", Mesh.concatenate(lights), [col.box("bowl_ports_r", buried, (2.0, 2.0, 2.0))], skin=cp.SKIN_NONE,
                                    fine=0.5), cp.RIGHT)]


def forward_face(s: Style, pattern: Pattern, section: str = "face") -> list[cp.Module]:
    """The sphere's forward cap: the collar, the terraced bowl inside it down to the floor with the open
    hexagonal mouth, and outside a white rim and the ring in the band colour, where its skin ends (the rest turns, ``band``)."""
    panel, dark, white, green = s.material("hull_panel"), s.material("hull_dark"), s.material("hull"), s.material("stripe")
    rim, ring = _arc(FACE_Z, pattern.ring_z), _arc(pattern.ring_z, pattern.ring_end_z)
    cz, _, c1 = COLLAR
    ends = [t[0] for t in BOWL[1:]] + [BOWL_FLOOR_Z]
    # From the floor's edge up the terraces (wall, ledge, wall, ...) to the collar's face, then out and back to the groove.
    profile: list[tuple[float, float]] = []
    mats: list[Material] = []
    for (z0, top, foot), z1 in reversed(list(zip(BOWL, ends, strict=True))):
        profile += [(z1, foot), (z0, top)]
        mats += [dark, panel]  # the wall, then the ledge above it
    mats[-1] = panel  # above the top wall, the collar's face
    profile += [(cz, c1), *COLLAR_SLOPE, *rim, *ring[1:]]
    mats += [panel] * (len(COLLAR_SLOPE) + 1) + [white] * (len(rim) - 1) + [green] * (len(ring) - 1)
    creases = set(range(1, 2 * len(BOWL) + len(COLLAR_SLOPE) + 2))
    mesh = Mesh.concatenate([lathe(profile, SIDES, mats, creases=creases), _bowl_floor(dark, s.material("interior"), s.material("bore"))])
    shapes = [*_bowl_shapes(), *_mouth_shapes()]  # behind the frame the cap's collision is the bay's (``shuttle_bay``)
    cap = cp.module("forward_cap", mesh, shapes, solid=_cap_solid(FACE_Z, pattern.ring_end_z))
    return [_put(section, cap), *bowl_fittings(s, section)]


def _round_a_hall(name: str, z: tuple[float, float], outline, sides: int) -> list:  # noqa: ANN001 - outline(z) a radius
    """Collision for a round block from ``z[0]`` to ``z[1]`` with the bay's hall left open through it: the parts above and
    below the hall and one each side. ``outline(z)`` is the radius of the block's ``sides`` corners there."""
    half, (y0, y1) = 0.5 * BAY_SIZE[0], (BAY_DECK_Y, BAY_DECK_Y + BAY_SIZE[1])
    regions = {
        "top": [lambda p: p[1] - y1],
        "low": [lambda p: y0 - p[1]],
        "side_r": [lambda p: y1 - p[1], lambda p: p[1] - y0, lambda p: p[0] - half],
        "side_l": [lambda p: y1 - p[1], lambda p: p[1] - y0, lambda p: -half - p[0]],
    }
    out = []
    for part, keeps in regions.items():
        rings = []
        for at in z:
            poly = [(outline(at) * math.cos(a), outline(at) * math.sin(a)) for a in np.linspace(0.0, 2.0 * math.pi, sides, endpoint=False)]
            for keep in keeps:
                poly = _clip_xy(poly, keep)
            rings += [(x, y, at) for x, y in poly]
        out.append(col.hull(f"{name}_{part}", np.array(rings)))
    return out


def _bay_shapes() -> list:
    """Collision round the bay's hall: the cap behind the mouth's frame out to the sphere, then the fixed core the band turns
    round (its corners where the band's sectors meet, so the two lie face to face as built), and the core's solid end."""
    cap = _round_a_hall("cap_bay", (HEX_BACK_Z, FORE_SEAM_Z), lambda z: (sphere_r(z) + 0.6) / math.cos(math.pi / 24), 24)
    back = HEX_BACK_Z + BAY_DEPTH
    core = _round_a_hall("core_bay", (FORE_SEAM_Z, back), lambda _z: CORE_R, CORE_SIDES)
    ring = [(CORE_R * math.cos(a), CORE_R * math.sin(a)) for a in np.linspace(0.0, 2.0 * math.pi, CORE_SIDES, endpoint=False)]
    end = col.hull("core_end", np.array([(x, y, z) for z in (back, CORE_END_Z) for x, y in ring]))
    return [*cap, *core, end]


def _bay_front(material: Material) -> Mesh:
    """The hall's front wall, seen from inside: round the mouth, which is cut off at the deck."""
    half, (y0, y1) = 0.5 * BAY_SIZE[0], (BAY_DECK_Y, BAY_DECK_Y + BAY_SIZE[1])
    z = HEX_BACK_Z + 0.1  # a hand inside the hall, so it is lit as the hall is
    mouth = np.array(_clip_xy(list(HEX), lambda p: p[1] - y0))
    wall = np.array([(half, y0), (half, y1), (-half, y1), (-half, y0)])
    centre = mouth.mean(axis=0)
    corners = [math.atan2(*(p - centre)[::-1]) for p in (*mouth, *wall)]
    angles = sorted(set(corners) | set(np.linspace(-math.pi, math.pi, 25)[:-1].tolist()))
    quads = []
    for a, b in zip(angles, angles[1:] + angles[:1], strict=True):
        rays = [np.array([math.cos(t), math.sin(t)]) for t in (a, b)]
        (ia, oa), (ib, ob) = ((_ray_to_polygon(centre, d, mouth), _ray_to_polygon(centre, d, wall)) for d in rays)
        if float(np.linalg.norm(oa - ia)) + float(np.linalg.norm(ob - ib)) > 1e-6:  # along the deck the mouth's edge is the wall's
            quads.append(flat([(*ia, z), (*oa, z), (*ob, z), (*ib, z)], material, (0.0, 0.0, z - 10.0)))
    return Mesh.concatenate(quads)


def _cradle_arm(s: Style) -> Mesh:
    """The visitors' cradle: a round pad on a short arm out of the back wall, on the middle line."""
    back = HEX_BACK_Z + BAY_DEPTH
    at = (0.0, ARM_Y, back)
    profile = [(0.0, 3.4), (0.4, 3.4), (0.4, 0.9), (ARM_REACH_M - 0.5, 0.9), (ARM_REACH_M - 0.5, 2.1), (ARM_REACH_M, 1.9), (ARM_REACH_M, 0.0)]
    dark, metal = s.material("hull_dark"), s.material("bay_metal")
    return cs.round_body("arm", at, (0.0, ARM_Y, back - ARM_REACH_M), profile, s, [metal, metal, dark, metal, metal, dark], sides=16, creases={1, 2, 3, 4, 5}).part.mesh


def shuttle_bay(s: Style, section: str = "face") -> cp.Module:
    """The shuttle bay behind the mouth (Q84, Q96, Q284): a metal-lined hall lit by its own white lamp, its front wall round the
    mouth, a roll-up door across the mouth inside its frame, and the ``bay`` hardpoint with its berths: ``berth_use`` says whose each
    is, ``berth_craft`` names an own berth's craft (none for a visitor's), ``berth_fan_deg`` its lane (the way out, turned to starboard
    of the bay's) and ``berth_run_m`` how far back along it the craft's middle rests, or a visitor's stern hangs. ``mouth_m`` is the
    hall's own section; ``aperture_m`` the mouth's, and ``aperture_outline`` its corners (x to starboard, y up from the deck)."""
    centre_y = BAY_DECK_Y + 0.5 * BAY_SIZE[1]
    hall = bays.launch_bay(BAY_NAME, BAY_SIZE, BAY_DEPTH, s, wall_m=1.0, lit=True, rim=False, metal=True, housing=False, deck_role="bay_deck")
    hall = hall.transformed(np.eye(3), (0.0, centre_y, HEX_BACK_Z))
    mouth_y = float(np.array(HEX)[:, 1].mean())
    door = cp.Hardpoint(f"{BAY_NAME}_door", cp.DOOR, (0.0, mouth_y, 0.5 * (BOWL_FLOOR_Z + HEX_BACK_Z)), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0),
                        {"size_m": [*BAY_DOOR_M, bays.DOOR_THICK_M], "slats": round(BAY_DOOR_M[1] / bays.SLAT_M)})
    mesh = Mesh.concatenate([hall.part.mesh, _bay_front(s.material("bay_metal")), _cradle_arm(s)])
    back = HEX_BACK_Z + BAY_DEPTH
    arm = col.box("bay_arm", (0.0, ARM_Y, back - 0.5 * ARM_REACH_M), (4.0, 4.0, ARM_REACH_M))
    hall = dataclasses.replace(hall, part=dataclasses.replace(hall.part, mesh=mesh), shapes=(*_bay_shapes(), arm), hardpoints=(*hall.hardpoints, door))
    width = float(np.ptp(np.array(HEX)[:, 0]))
    height = float(np.ptp(np.array(HEX)[:, 1]))
    hall = hall.with_params(cp.LIGHT, colour=list(HALL_LIGHT), energy=HALL_LIGHT_ENERGY, attenuation=HALL_LIGHT_ATTENUATION, specular=0.0)
    own = [*BAY_CRAFT, *[""] * (len(BAY_USE) - len(BAY_CRAFT))]
    return _put(section, hall.with_params(cp.BAY, craft=BAY_CRAFT[0], capacity=len(BAY_CRAFT), berths=len(BAY_USE), berth_use=list(BAY_USE), berth_craft=own,
                                          berth_fan_deg=list(BAY_FAN_DEG), berth_run_m=list(BAY_RUN_M), aperture_m=[width, height],
                                          aperture_outline=[[x, round(y - BAY_DECK_Y, 3)] for x, y in HEX], visitors=True))


def docking_collars(s: Style, section: str = "face", teeth_deg: Sequence[float] = COLLAR_TEETH_DEG) -> list[cp.Module]:
    """The starboard docking collars (Q84; their port twins follow): a short lock with a lit rim on a tooth's tip, facing
    forward, and its ``dock`` hardpoint on the lock's face, where a crew shuttle's stern hatch meets it."""
    dark, glow = s.material("hull_dark"), s.material("window")
    out = []
    for name, deg in zip(COLLAR_NAMES, teeth_deg, strict=True):
        a = math.radians(deg)
        x, y = COLLAR_AT_R * math.cos(a), COLLAR_AT_R * math.sin(a)
        reach = COLLAR_BACK_Z - COLLAR_FACE_Z
        profile = [(0.0, COLLAR_R + 0.4), (reach - 1.9, COLLAR_R + 0.4), (reach - 1.9, COLLAR_R), (reach, COLLAR_R), (reach, 0.0)]
        lock = cs.round_body(name, (x, y, COLLAR_BACK_Z), (x, y, COLLAR_FACE_Z), profile, s, [dark, glow, dark, dark], sides=16, creases={1, 2, 3}, skin=cp.SKIN_FITTING)
        point = cp.Hardpoint(name, cp.DOCK, (x, y, COLLAR_FACE_Z), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0), {"radius_m": COLLAR_R})
        out.append(_put(section, dataclasses.replace(lock, hardpoints=(point,)), cp.RIGHT))
    return out


# --- the habitat band and the aft cap ------------------------------------------------------------------------------------
def _groove_r(z: float, groove: Sequence[tuple[float, float]] = FORE_GROOVE) -> float:
    """The forward sunken band's floor radius at ``z``."""
    return float(np.interp(z, *zip(*groove, strict=True)))


def band(s: Style, pattern: Pattern, section: str = "habitat") -> list[cp.Module]:
    """The turning band in two halves split at the equator (the luxury variant parts its sphere there, T56), white (the game draws the
    ship's bars on it), a dark sunken band at both ends, the forward one with the lit windows; and ahead of it the skin from the ring's
    aft edge, turning with it so the bars meet the ring whole."""
    white, dark = s.material("hull"), s.material("hull_dark")
    # Skin only: the forward cap's structure and collision lie under it; its token shape lies buried in the band's.
    lead = cp.module("band_lead", lathe(_arc(pattern.ring_end_z, FORE_SEAM_Z), SIDES, white), [col.box("band_lead", (0.0, 0.0, FORE_SEAM_Z + 10.0), (2.0, 2.0, 2.0))],
                     solid=_cap_solid(pattern.ring_end_z, FORE_SEAM_Z))
    # Open at both ends (nothing inside the sphere takes atlas space); at the aft seam the band turns its own edge in.
    fore = [*FORE_GROOVE, *_arc(FORE_GROOVE[-1][0], SPHERE_Z)[1:]]
    sunk = len(FORE_GROOVE) - 1
    ring = [*_ring_shapes("band_fore_groove", [FORE_GROOVE[k] for k in (0, 2, 5)]), *_ring_shapes("band_fore", _outline(FORE_GROOVE[-1][0], SPHERE_Z))]
    first = _revolved("band_fore", fore, [dark] * sunk + [white] * (len(fore) - 1 - sunk), ring, fore, creases={sunk})
    seam_r = float(np.interp(AFT_SEAM_Z, *zip(*AFT_GROOVE, strict=True)))
    floor = [p for p in AFT_GROOVE if p[0] < AFT_SEAM_Z] + [(AFT_SEAM_Z, seam_r)]
    aft = [*_arc(SPHERE_Z, AFT_GROOVE[0][0])[:-1], *floor]
    profile = [*aft, (AFT_SEAM_Z, seam_r - SEAM_LIP)]
    solid = [*_hull_shapes("band_aft", _outline(SPHERE_Z, AFT_GROOVE[0][0])), *_hull_shapes("band_aft_groove", [floor[0], floor[-1]])]
    second = _revolved("band_aft", profile, [white] * (len(aft) - len(floor)) + [dark] * len(floor), solid, aft, creases={len(aft) - len(floor), len(aft) - 1})
    return [_put(section, lead), _put(section, dataclasses.replace(first, solid=_round_the_core(first.solid))), _put(section, second), _put(section, groove_windows("band_windows", s))]


def groove_windows(name: str, s: Style, groove: Sequence[tuple[float, float]] = FORE_GROOVE) -> cp.Module:
    """The lit windows in the forward sunken band's floor, in groups (the show's) midway between its clamps."""
    glow = s.material("window")
    meshes: list[Mesh] = []
    for g in range(WINDOW_GROUPS):
        middle = (g + 0.5) * 360.0 / WINDOW_GROUPS
        for z in WINDOW_ROWS_Z:
            r = _groove_r(z, groove)
            slope = (_groove_r(z + 0.1, groove) - _groove_r(z - 0.1, groove)) / 0.2
            for k in range(WINDOW_PANES):
                a = math.radians(middle) + (k - 0.5 * (WINDOW_PANES - 1)) * WINDOW_PITCH_M / r
                out, round_ = np.array([math.cos(a), math.sin(a), 0.0]), np.array([-math.sin(a), math.cos(a), 0.0])
                along = (out * slope + np.array([0.0, 0.0, 1.0])) / math.sqrt(1.0 + slope * slope)
                n = np.cross(round_, along)
                p = r * out + np.array([0.0, 0.0, z]) + 0.15 * n
                corners = [p + su * WINDOW_HALF_M[0] * round_ + sv * WINDOW_HALF_M[1] * along for su, sv in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
                meshes.append(flat(corners, glow, (0.0, 0.0, SPHERE_Z)))
    # Its token shape lies buried in the band's.
    token = col.box(name, (0.0, 0.0, FORE_SEAM_Z + 14.0), (2.0, 2.0, 2.0))
    return cp.module(name, Mesh.concatenate(meshes), [token], skin=cp.SKIN_NONE, fine=0.5)


def aft_cap(s: Style, section: str = "sphere_aft") -> list[cp.Module]:
    """The sphere's aft cap from the seam in the aft sunken band: a tongue under the band's edge, the rest of the dark floor, white aft
    of it, and the flat stern's grey dish the engines' frame stands in."""
    white, dark, panel = s.material("hull"), s.material("hull_dark"), s.material("hull_panel")
    z0 = AFT_SEAM_Z + SEAM_WIDTH
    r0 = float(np.interp(z0, *zip(*AFT_GROOVE, strict=True)))
    floor = [(z0, r0), *[p for p in AFT_GROOVE if p[0] > z0]]
    tongue = [(AFT_SEAM_Z - 1.0, r0 - 0.7), (z0, r0 - 0.7)]
    arc = _arc(AFT_GROOVE[-1][0], STERN[0][0])[1:]
    skin = [*floor, *arc]
    profile = [*tongue, *skin, *STERN[1:], (STERN[-1][0], 0.0)]
    mats = [dark] * (1 + len(floor)) + [white] * len(arc) + [panel] * 3
    creases = {1, 2, len(tongue) + len(floor) - 1, *(len(tongue) + len(skin) - 1 + k for k in range(3))}
    shapes = [*_hull_shapes("aft_cap_groove", [(AFT_SEAM_Z, r0), floor[-1]]), *_hull_shapes("aft_cap", [*_outline(AFT_GROOVE[-1][0], STERN[0][0]), STERN[1]])]
    return [_put(section, _revolved("aft_cap", profile, mats, shapes, [*skin, STERN[1]], creases=creases))]


__all__ = ["AFT_GROOVE", "AFT_SEAM_Z", "ARM_REACH_M", "BAND_PIVOT", "BAY_CRAFT", "BAY_DECK_Y", "BAY_DEPTH", "BAY_DOOR_M", "BAY_FAN_DEG", "BAY_NAME", "BAY_RUN_M", "BAY_SIZE", "BAY_USE", "BOWL",
           "BOWL_FLOOR_Z", "COLLAR", "COLLAR_AT_R", "COLLAR_FACE_Z", "COLLAR_NAMES", "COLLAR_R", "COLLAR_TEETH_DEG", "CORE_END_Z", "CORE_R", "CORE_SIDES", "FACE_Z", "FORE_GROOVE", "FORE_SEAM_Z",
           "HALL_LIGHT", "HEX", "HEX_BACK_Z", "LENGTH_M", "Pattern", "RIB_DEPTH", "SEAM_WIDTH", "SPHERE_R", "SPHERE_Z", "STERN", "VISITOR_GAP_M", "aft_cap", "band", "bowl_fittings",
           "docking_collars", "forward_face", "groove_windows", "shuttle_bay", "sphere_r"]
