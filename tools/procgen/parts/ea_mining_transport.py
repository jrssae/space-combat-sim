"""The mining transport's sphere, which opens: its two halves, the hold between them, the pins they slide on and the gears, on the
capital library. The bow and the engines are the source model's own faces (``ea_mining_transport_hull.py``).

Authored frame: x to starboard, y up from the sphere's axis, z aft from the saucer's nose; meters; closed, 632 m long. Open, the forward
half with the bow stands ``OPEN_M`` further forward and the ship is 716 m long.

The dimensions are read off the source model. Its sphere is two halves of the same shell, the aft one the mirror image of the forward
one about ``MIRROR_Z``, so everything on the skin (the sunken bands, the clamps) is given once and turned round for the other half. What
the model cuts in printer's steps (the hold's walls) is smooth here.

Bow to stern:

* **face** (180 to 194 m): the flat face inside the collar, with the hexagonal mouth below the spine, a shutter across it;
* **forward half** (to ``PART_Z``): the orange ring, the sunken dark band with the lit windows and twelve clamps, and the warning
  stripes along its edge; inside it the hold, whose rim carries work lights;
* **pins** (282 to 372 m closed): twenty rods inside the shell which the halves slide on; open, they bridge the gap;
* **gears** (339 to 351 m): a sun, three planets and the toothed ring round them, in the aft half's mouth: the crusher;
* **aft half** (``PART_Z`` to 461 m): the hold's other half, the band's mirror image and the round recess the engines stand in.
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
from . import capital_solids as cs
from . import ea_asimov as liner
from .capital_hull import HullRoles
from .raider_carrier import flat
from .solids import Solid

LENGTH_M, OPEN_M = 632.4, 83.9  # the ship's length closed, and how far its halves part
PART_Z = 332.0  # where the sphere parts
SEAM_M = 0.15  # each half ends this far short of it
SPHERE_Z, SPHERE_R = 331.5, 173.7  # the forward half's centre and radius
MIRROR_Z = 327.25  # the aft half is the forward one's mirror image about this plane
SIDES = 96  # segments round the axis

# --- the forward half's skin, (z, radius) ---
FACE_Z = 180.4
FACE_INNER_R, FACE_EDGE = 47.8, ((178.6, 80.4), (180.4, 84.7), (181.5, 86.8))  # the skin begins under the collar's own
RING_Z = (187.0, 202.0)  # the painted ring round the face
GROOVE = ((226.2, 137.8), (230.6, 139.0), (235.0, 140.4), (241.3, 145.0), (243.1, 147.6), (245.4, 150.84))
STRIPES_M, STRIPE_CELLS = 8.0, 96  # the warning stripes along each door edge: how wide the band is, and how many round (yellow and black)
STERN_Z, STERN_R = 461.2, 104.7  # the aft half's flat end, and the recess in it the engines stand in
RECESS_R, RECESS_Z = 91.0, 449.5
# --- the hold ---
WALL_M = 5.8  # how thick the shell is
RIM_R, RIM_M = 159.0, 5.6  # the rim round each half's mouth reaches in to this radius, and is this deep
HOLD_FRONT_Z, HOLD_BACK_Z = 206.0, 400.0  # the hold's two ends
HOLD_RIBS = (0.35, 0.62, 0.84)  # its wall's rings, by their place between the rim and the end
RIB_M = (2.4, 3.2)  # how far they stand in, how wide they are
GIRDERS, GIRDER_M = 24, (1.6, 1.8)  # and the girders along it: how many, how far they stand in, half their width
# --- the pins ---
PIN_R, PIN_AT_R, PIN_Z = 3.0, 162.5, (282.25, 372.25)
PINS_DEG = (2.9, 16.9, 38.5, 52.4, 83.1, 97.0, 127.7, 141.6, 163.1, 177.0)  # and their port twins below the axis
PINS_OPEN_M = 37.6  # they go not quite half as far as the forward half, and then stand as deep in either rim
# --- the gears: where they stand, and their teeth ---
GEARS_Z = (338.6, 351.1)
PLANET_AT_R, PLANETS_DEG = 85.4, (180.0, -60.0, 60.0)
TEETH_SUN, TEETH_PLANET, TEETH_RING = 11, 22, 55
SHAFT_R, AXLE_R = 11.5, 8.0
CRUSH_RAD_S = 0.10  # a planet turns once in about a minute
# --- the mouth in the face, (x, y) ---
HEX = ((21.7, -21.7), (13.0, -7.8), (-13.0, -7.8), (-21.7, -21.7), (-13.0, -35.6), (13.0, -35.6))
SHUTTER_Z, SLATS, SLAT_DEEP_M = 184.6, 12, 0.5
# --- the clamps on each band: their outline as (z, radius), in two convex parts ---
CLAMP = (((217.3, 130.4), (220.2, 133.5), (225.5, 138.8), (228.1, 140.2), (229.7, 140.0), (226.6, 137.3)),
         ((228.1, 140.2), (229.7, 140.0), (231.0, 141.0), (232.6, 143.0), (233.8, 145.0), (232.8, 145.4), (231.3, 143.3), (230.1, 141.8)))
CLAMP_COUNT, CLAMP_HALF_M = 12, 3.5
# --- the docking collars, on the teeth of this ship's collar ---
COLLAR_TEETH_DEG = (-36.0, -72.0)
# --- the work lights: a fixture on each rim between the pins, and the lamps that light the hold ---
FIXTURES, FIXTURE_M, FIXTURE_AT_R = 24, (9.0, 2.2), 169.6
LAMPS_DEG, LAMP_AT_R, LAMP_Z = (90.0, 210.0, 330.0), 150.0, 300.0
HOLD_LIGHT = {"role": "hold", "colour": [1.0, 0.93, 0.82], "range_m": 300.0, "energy": 45.0, "attenuation": 0.7, "specular": 0.1}

WALL_SECTORS = 16
WALL_CUTS = (FACE_EDGE[-1][0], 204.0, 226.2, 245.4, 285.0, PART_Z - SEAM_M - RIM_M, PART_Z - SEAM_M)
DARK = HullRoles(side="hull_dark", deck="hull_dark", keel="hull_dark", cap="hull_dark")
RODS = HullRoles(side="rod", deck="rod", keel="rod", cap="rod")


def mirrored(z: float) -> float:
    """The place on the aft half of what stands at ``z`` on the forward one."""
    return 2.0 * MIRROR_Z - z


def sphere_r(z: float) -> float:
    """The forward half's radius across the axis at ``z``."""
    return math.sqrt(max(SPHERE_R**2 - (z - SPHERE_Z) ** 2, 0.0))


def skin_r(z: float) -> float:
    """The forward half's own skin at ``z``, its sunken band and all."""
    if z <= FACE_EDGE[-1][0]:
        return float(np.interp(z, *zip(*FACE_EDGE, strict=True)))
    if GROOVE[0][0] <= z <= GROOVE[-1][0]:
        return float(np.interp(z, *zip(*GROOVE, strict=True)))
    return sphere_r(z)


def wall_r(z: float) -> float:
    """The hold's wall in the forward half at ``z``."""
    r = SPHERE_R - WALL_M
    return math.sqrt(max(r * r - (z - SPHERE_Z) ** 2, 0.0))


def _arc(z0: float, z1: float, radius=sphere_r, step_deg: float = 3.75) -> list[tuple[float, float]]:  # noqa: ANN001 - radius(z)
    """An outline from ``z0`` to ``z1`` as (z, r), a point every ``step_deg`` of the sphere's polar angle."""
    a0, a1 = (math.acos(np.clip((z - SPHERE_Z) / SPHERE_R, -1.0, 1.0)) for z in (z0, z1))
    n = max(1, int(math.ceil(abs(a1 - a0) / math.radians(step_deg))))
    zs = [SPHERE_Z + SPHERE_R * math.cos(a) for a in np.linspace(a0, a1, n + 1)]
    zs[0], zs[-1] = z0, z1
    return [(z, radius(z)) for z in zs]


# --- the two halves ---------------------------------------------------------------------------------------------------------------
def _painted_rings(s: Style, stops: Sequence[tuple[float, str]], end: float) -> tuple[list[tuple[float, float]], list[Material], set[int]]:
    """The skin's outline through ``stops`` (each the z a paint begins at) to ``end``, a material a step, and its creases."""
    points, mats, creases = [], [], set()
    for (z0, role), (z1, _) in zip(stops, [*stops[1:], (end, "")], strict=True):
        if role == "groove":
            own, role = list(GROOVE), "hull_dark"
            creases |= {len(points), len(points) + len(own) - 1}
        else:
            own = _arc(z0, z1)
        points += own[:-1]
        mats += [s.material(role)] * (len(own) - 1)
    return [*points, (end, skin_r(end))], mats, creases


def _hold_wall(s: Style, z0: float, z1: float) -> tuple[list[tuple[float, float]], list[Material], set[int]]:
    """The hold's side of a half from its rim at ``z0`` in to its end at ``z1`` (both on the forward half): the rim, the ribbed wall and the end."""
    deep = z0 - RIM_M
    marks = [(deep, "rim"), *((deep + k * (z1 - deep), "rib") for k in HOLD_RIBS), (z1, "")]
    points = [(z0, skin_r(z0)), (z0, RIM_R), (deep, RIM_R)]
    roles = ["hull_dark", "hold_dark", "hold_dark"]
    creases = {0, 1, 2, 3}
    for (za, _), (zb, kind) in zip(marks, marks[1:], strict=False):
        start = za - (RIB_M[1] if za != deep else 0.0)
        wall = _arc(start, zb, wall_r, 7.5)
        points += wall
        roles += ["hold"] * (len(wall) - 1)
        creases.add(len(points) - 1)
        if kind == "rib":
            creases |= {len(points), len(points) + 1, len(points) + 2}
            points += [(zb, wall_r(zb) - RIB_M[0]), (zb - RIB_M[1], wall_r(zb) - RIB_M[0])]
            roles += ["hold_dark"] * 3
    return [*points, (z1, 0.0)], [s.material(r) for r in (*roles, "hold_dark")], creases


def _turned(points: Sequence[tuple[float, float]], mats: Sequence[Material], creases: set[int], aft: bool) -> Mesh:
    """An outline of the forward half lathed round the axis, or the aft half's: its mirror image."""
    if not aft:
        return lathe(list(points), SIDES, list(mats), creases=creases)
    n = len(points) - 1
    return lathe([(mirrored(z), r) for z, r in reversed(points)], SIDES, list(reversed(mats)), creases={n - k for k in creases})


def warning_stripes(s: Style, aft: bool) -> Mesh:
    """The yellow and black stripes along a half's door edge, slanting at 45 degrees, on the same facets the skin is turned in."""
    edge = PART_Z + SEAM_M if aft else PART_Z - SEAM_M
    z0, z1 = (edge, edge + STRIPES_M) if aft else (edge - STRIPES_M, edge)
    count = 2 * STRIPE_CELLS  # two steps to a stripe, one of them its slant
    step = 2.0 * math.pi / count
    flat_r = math.cos(step)  # a corner between two of the skin's own lies on the straight line between them

    def ring(z: float) -> tuple[np.ndarray, np.ndarray]:
        own = mirrored(z) if aft else z
        k = np.arange(count)
        r = skin_r(own) * np.where(k % (count // SIDES) == 0, 1.0, flat_r)
        out = np.stack([np.cos(k * step), np.sin(k * step)], axis=1)
        lean = (own - SPHERE_Z) / SPHERE_R * (-1.0 if aft else 1.0)
        return np.column_stack([out * r[:, None], np.full(count, z)]), np.column_stack([out * math.sqrt(1.0 - lean * lean), np.full(count, lean)])

    (low, low_n), (high, high_n) = ring(z0), ring(z1)
    faces, paint = [], []
    for k in range(count):
        a, b, c = k, (k + 1) % count, (k + 2) % count
        faces += [[a, b, count + c], [a, count + c, count + b]]
        paint += [(k - (1 if aft else 0)) // 2 % 2] * 2  # the aft half's go on where the forward one's end
    return Mesh(np.concatenate([low, high]), np.array(faces), np.array(paint), (s.material("warning"), s.material("warning_dark")),
                vertex_normal=np.concatenate([low_n, high_n]))


def _girders(s: Style, aft: bool) -> Mesh:
    """The girders that run along the hold's wall from the rim to its end."""
    first, last = (mirrored(PART_Z + SEAM_M), mirrored(HOLD_BACK_Z)) if aft else (PART_Z - SEAM_M, HOLD_FRONT_Z)
    line = _arc(last, first - RIM_M, wall_r, 15.0)
    metal, bars = s.material("hold_dark"), []
    for k in range(GIRDERS):
        a = (k + 0.5) * 2.0 * math.pi / GIRDERS
        out, along = np.array([math.cos(a), math.sin(a), 0.0]), np.array([-math.sin(a), math.cos(a), 0.0])
        rows = [[(r + deep) * out + w * GIRDER_M[1] * along + np.array([0.0, 0.0, mirrored(z) if aft else z]) for deep, w in ((1.0, -1.0), (-GIRDER_M[0], -1.0), (-GIRDER_M[0], 1.0), (1.0, 1.0))]
                for z, r in line]
        for near, far in zip(rows, rows[1:], strict=False):
            middle = 0.25 * (near[0] + near[3] + far[0] + far[3])
            bars += [flat([near[i], near[i + 1], far[i + 1], far[i]], metal, middle) for i in range(3)]
    return Mesh.concatenate(bars)


def _fixtures(s: Style, aft: bool) -> Mesh:
    """The work lights' fixtures round a half's rim, facing the gap."""
    glow = s.material("work_light")
    z = PART_Z + (SEAM_M - 0.12 if aft else 0.12 - SEAM_M)
    quads = []
    for k in range(FIXTURES):
        a = (k + 0.5) * 2.0 * math.pi / FIXTURES
        out, along = np.array([math.cos(a), math.sin(a), 0.0]), np.array([-math.sin(a), math.cos(a), 0.0])
        middle = FIXTURE_AT_R * out + np.array([0.0, 0.0, z])
        corners = [middle + 0.5 * (u * FIXTURE_M[0] * along + v * FIXTURE_M[1] * out) for u, v in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        quads.append(flat(corners, glow, middle + np.array([0.0, 0.0, 10.0 if not aft else -10.0]) * -1.0))
    return Mesh.concatenate(quads)


def _shell_solid(aft: bool) -> Solid:
    """What a half buries: only what lies between its skin and the hold's wall."""
    lo, hi = (PART_Z, STERN_Z) if aft else (FACE_Z, PART_Z)

    def test(p: np.ndarray, margin: float) -> np.ndarray:
        z = np.clip(2.0 * MIRROR_Z - p[:, 2] if aft else p[:, 2], FACE_Z, PART_Z)
        r = hypot(p[:, 0], p[:, 1])
        outer = np.sqrt(np.maximum(SPHERE_R**2 - (z - SPHERE_Z) ** 2, 0.0))
        band = (z >= GROOVE[0][0]) & (z <= GROOVE[-1][0])
        outer = np.where(band, np.interp(z, *zip(*GROOVE, strict=True)), outer)
        inner = np.sqrt(np.maximum((SPHERE_R - WALL_M) ** 2 - (z - SPHERE_Z) ** 2, 0.0))
        end = mirrored(HOLD_BACK_Z) if aft else HOLD_FRONT_Z
        return (p[:, 2] > lo + margin) & (p[:, 2] < hi - margin) & (r < outer - margin) & ((r > inner + margin) | (z < end - margin)) & (z > (mirrored(RECESS_Z) if aft else FACE_Z) + margin)

    return Solid(test, ((-SPHERE_R, -SPHERE_R, lo), (SPHERE_R, SPHERE_R, hi)))


def wall_shapes(name: str, aft: bool) -> list[col.Shape]:
    """Collision for a half: a ring of sectors round the hold for each step of its shell, and the solid ends."""
    count, step = WALL_SECTORS, 2.0 * math.pi / WALL_SECTORS
    reach = 1.0 / math.cos(0.25 * step)
    end = mirrored(HOLD_BACK_Z) if aft else HOLD_FRONT_Z
    cuts = [z for z in WALL_CUTS if z > end + 4.0]
    cuts = [end, *cuts]
    out = []

    def at(z: float) -> float:
        return mirrored(z) if aft else z

    for i, (z0, z1) in enumerate(zip(cuts, cuts[1:], strict=False)):
        rim = i == len(cuts) - 2
        for k in range(count):
            a = k * step
            pts = [(r * math.cos(b), r * math.sin(b), at(z)) for z in (z0, z1) for r, b in
                   ((RIM_R if rim else wall_r(z), a), (RIM_R if rim else wall_r(z), a + step), (skin_r(z) * reach, a), (skin_r(z) * reach, a + 0.5 * step), (skin_r(z) * reach, a + step))]
            out.append(col.hull(f"{name}_wall_{i}_{k:02d}", np.array(pts)))
    first = mirrored(STERN_Z) if aft else FACE_Z
    ring = [(math.cos(a), math.sin(a)) for a in np.linspace(0.0, 2.0 * math.pi, 16, endpoint=False)]
    stops = [first, *(z for z in WALL_CUTS if first + 4.0 < z < end - 4.0), end]
    if aft:  # the engines stand in the recess: the end is a ring round it and a plate across it
        out += [col.hull(f"{name}_stern_{k:02d}", np.array([(r * math.cos(b), r * math.sin(b), at(z)) for z in stops[:2] for r, b in
                                                            ((RECESS_R - 4.0, k * step), (RECESS_R - 4.0, (k + 1) * step), (skin_r(z) * reach, k * step), (skin_r(z) * reach, (k + 0.5) * step), (skin_r(z) * reach, (k + 1) * step))]))
                for k in range(count)]
        stops = [mirrored(RECESS_Z), *stops[1:]]
    for k, (z0, z1) in enumerate(zip(stops, stops[1:], strict=False)):
        out.append(col.hull(f"{name}_end_{k}", np.array([(skin_r(z) * 1.01 * x, skin_r(z) * 1.01 * y, at(z)) for z in (z0, z1) for x, y in ring])))
    return out


def _put(section: str, m: cp.Module, side: str = cp.CENTRE) -> cp.Module:
    return m.in_section(section).on_side(side)


def in_hold(aft: bool):  # noqa: ANN201 - points to a mask
    """Which points lie in a half's side of the hold, where the sun never shines while the ship is closed."""
    def test(p: np.ndarray) -> np.ndarray:
        z = 2.0 * MIRROR_Z - p[:, 2] if aft else p[:, 2]
        middle = np.array([0.5 * (skin_r(q) + wall_r(q)) for q in np.clip(z, HOLD_FRONT_Z, PART_Z)])  # of the shell, sunken band and all
        inside = hypot(p[:, 0], p[:, 1]) < middle
        end = mirrored(HOLD_BACK_Z) if aft else HOLD_FRONT_Z
        edge = mirrored(PART_Z + SEAM_M) if aft else PART_Z - SEAM_M
        return inside & (z > end - 1.0) & (z < edge - 0.05)

    return test


def forward_half(s: Style, section: str = "sphere_fore") -> list[cp.Module]:
    """The sphere's forward half: its painted skin, the hold's wall inside it, the stripes, the windows and the clamps."""
    edge = PART_Z - SEAM_M
    stops = ((FACE_EDGE[-1][0], "hull"), (RING_Z[0], "stripe"), (RING_Z[1], "hull"), (GROOVE[0][0], "groove"), (GROOVE[-1][0], "hull"))
    points, mats, creases = _painted_rings(s, stops, edge - STRIPES_M)
    skin = _turned([*FACE_EDGE[:-1], *points], [s.material("hull_panel")] * 2 + mats, {0, 2, *(k + 2 for k in creases)}, False)
    hold = _turned(*_hold_wall(s, edge, HOLD_FRONT_Z), False)
    shell = cp.module("fore_shell", Mesh.concatenate([skin, warning_stripes(s, False), hold, _girders(s, False), _fixtures(s, False)]), wall_shapes("fore", False), solid=_shell_solid(False))
    windows = dataclasses.replace(liner.groove_windows("fore_windows", s, GROOVE), shapes=(), covered=False)
    return [_put(section, shell), _put(section, windows), _put(section, clamps("clamps_fore", s, False))]


def aft_half(s: Style, section: str = "sphere_aft") -> list[cp.Module]:
    """The sphere's aft half: the forward one's mirror image back to its flat end and the recess the engines stand in, the hold's
    wall, the axles the gears turn on, and the hold's lamps."""
    edge, end = mirrored(PART_Z + SEAM_M), mirrored(STERN_Z)
    points, mats, creases = _painted_rings(s, ((end, "hull"), (GROOVE[0][0], "groove"), (GROOVE[-1][0], "hull")), edge - STRIPES_M)
    recess = [(mirrored(RECESS_Z), 0.0), (mirrored(RECESS_Z), RECESS_R), (end, RECESS_R)]
    skin = _turned([*recess, *points], [s.material("hull_dark"), s.material("hull_dark"), s.material("hull_panel"), *mats], {1, 2, 3, *(k + 3 for k in creases)}, True)
    hold = _turned(*_hold_wall(s, edge, mirrored(HOLD_BACK_Z)), True)
    axles = [cs.round_body(f"axle_{k}", (x, y, HOLD_BACK_Z), (x, y, GEARS_Z[0]), [(0.0, r + 3.0), (40.0, r + 3.0), (43.0, r), (HOLD_BACK_Z - GEARS_Z[0] + 1.2, r), (HOLD_BACK_Z - GEARS_Z[0] + 1.2, 0.0)], s,
                           s.material("rod"), sides=16, creases={1, 2, 3}) for k, (x, y, r) in enumerate(((0.0, 0.0, SHAFT_R), *((*at, AXLE_R) for at in planets())))]
    lamps = tuple(cp.Hardpoint(f"hold_lamp_{k + 1}", cp.LIGHT, (LAMP_AT_R * math.cos(math.radians(d)), LAMP_AT_R * math.sin(math.radians(d)), LAMP_Z), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0), dict(HOLD_LIGHT))
                  for k, d in enumerate(LAMPS_DEG))
    mesh = Mesh.concatenate([skin, warning_stripes(s, True), hold, _girders(s, True), _fixtures(s, True)])
    shell = cp.module("aft_shell", mesh, wall_shapes("aft", True), lamps, solid=_shell_solid(True))
    return [_put(section, shell), _put(section, cs.compound("axles", axles), cp.LONE), _put(section, clamps("clamps_aft", s, True))]


def clamps(name: str, s: Style, aft: bool) -> cp.Module:
    """The twelve clamps that reach over the edge of a half's sunken band."""
    parts = []
    for k in range(CLAMP_COUNT):
        a = k * 2.0 * math.pi / CLAMP_COUNT
        out, along = np.array([math.cos(a), math.sin(a), 0.0]), np.array([-math.sin(a), math.cos(a), 0.0])
        for j, outline in enumerate(CLAMP):
            pts = [r * out + w * CLAMP_HALF_M * along + np.array([0.0, 0.0, mirrored(z) if aft else z]) for z, r in outline for w in (-1.0, 1.0)]
            parts.append(cs.convex(f"{name}_{k}_{j}", pts, s, HullRoles(side="hull_panel", deck="hull_panel", keel="hull_panel", cap="hull_panel"), skin=cp.SKIN_FITTING))
    joined = [col.hull(f"{name}_{k}", np.concatenate([q.shapes[0].points for q in parts[2 * k: 2 * k + 2]])) for k in range(CLAMP_COUNT)]
    return dataclasses.replace(cs.compound(name, parts), shapes=tuple(joined))


# --- the face ----------------------------------------------------------------------------------------------------------------------
def face(s: Style, section: str = "face") -> list[cp.Module]:
    """The flat face inside the collar, and in it the hexagonal mouth with a shutter across it."""
    dark, slat, frame = s.material("hull_dark"), s.material("hull_panel"), s.material("bore")
    corners = np.array(HEX)
    centre = corners.mean(axis=0)
    angles = sorted({math.atan2(*(p - centre)[::-1]) for p in corners} | set(np.linspace(-math.pi, math.pi, 49)[:-1].tolist()))
    quads = []
    for t0, t1 in zip(angles, angles[1:] + angles[:1], strict=True):
        ends = []
        for t in (t0, t1):
            d = np.array([math.cos(t), math.sin(t)])
            b = float(centre @ d)
            ends.append((liner._ray_to_polygon(centre, d, corners), centre + d * (-b + math.sqrt(b * b - float(centre @ centre) + FACE_INNER_R**2))))
        (ia, oa), (ib, ob) = ends
        quads.append(flat([(*ia, FACE_Z), (*oa, FACE_Z), (*ob, FACE_Z), (*ib, FACE_Z)], dark, (0.0, 0.0, FACE_Z + 10.0)))
    for a, b in zip(HEX, HEX[1:] + HEX[:1], strict=True):
        away = (4.0 * (a[0] + b[0]) - 7.0 * centre[0], 4.0 * (a[1] + b[1]) - 7.0 * centre[1], FACE_Z + 2.0)
        quads.append(flat([(*a, FACE_Z), (*b, FACE_Z), (*b, SHUTTER_Z), (*a, SHUTTER_Z)], frame, away))
    low, high = min(p[1] for p in HEX), max(p[1] for p in HEX)
    rows = np.linspace(low, high, SLATS + 1)
    for y0, y1 in zip(rows, rows[1:], strict=False):  # each slat leans, its lower edge standing proud
        poly = liner._clip_xy(liner._clip_xy(list(HEX), lambda p, y=y0: p[1] - y), lambda p, y=y1: y - p[1])
        lean = [(x, y, SHUTTER_Z - SLAT_DEEP_M * (y1 - y) / (y1 - y0)) for x, y in poly]
        quads.append(flat(lean, slat, (0.0, float(y0), SHUTTER_Z + 20.0)))
        under = [p for p in lean if abs(p[1] - y0) < 1e-6]
        if len(under) == 2:
            quads.append(flat([*under, *((x, y, SHUTTER_Z) for x, y, _ in reversed(under))], dark, (0.0, float(y0) + 5.0, SHUTTER_Z)))
    disc = col.hull("face_plate", np.array([(FACE_INNER_R * math.cos(a), FACE_INNER_R * math.sin(a), z) for z in (FACE_Z, FACE_Z + 4.0) for a in np.linspace(0.0, 2.0 * math.pi, 16, endpoint=False)]))
    collars = liner.docking_collars(s, section, COLLAR_TEETH_DEG)
    return [_put(section, cp.module("face", Mesh.concatenate(quads), [disc])), *collars]


# --- what moves in the hold -------------------------------------------------------------------------------------------------------
def pins(s: Style, section: str = "pins") -> cp.Module:
    """The rods the halves slide on, buried in the shell while the ship is closed."""
    parts = []
    for k, deg in enumerate((*PINS_DEG, *(-d for d in PINS_DEG))):
        a = math.radians(deg)
        x, y = PIN_AT_R * math.cos(a), PIN_AT_R * math.sin(a)
        long = PIN_Z[1] - PIN_Z[0]
        profile = [(0.0, PIN_R - 0.6), (0.6, PIN_R), (long - 0.6, PIN_R), (long, PIN_R - 0.6)]
        parts.append(cs.round_body(f"pin_{k:02d}", (x, y, PIN_Z[0]), (x, y, PIN_Z[1]), profile, s, s.material("rod"), sides=12, creases={1, 2}))
    shapes = [col.hull(f"pin_{k:02d}", np.concatenate([q.points for q in p.shapes])) for k, p in enumerate(parts)]
    return _put(section, dataclasses.replace(cs.compound("pins", parts), shapes=tuple(shapes)))


def planets() -> list[tuple[float, float]]:
    """Where the planet gears' axes stand, (x, y)."""
    return [(PLANET_AT_R * math.cos(math.radians(d)), PLANET_AT_R * math.sin(math.radians(d))) for d in PLANETS_DEG]


def gear_spins() -> dict[str, float]:
    """How fast each gear turns, rad/s: with their axes fixed, each at the rate its teeth run through its neighbors' at."""
    planet = CRUSH_RAD_S
    return {"gear_sun": -planet * TEETH_PLANET / TEETH_SUN, "gear_ring": planet * TEETH_PLANET / TEETH_RING, **{f"gear_{k + 1}": planet for k in range(len(PLANETS_DEG))}}


__all__ = ["CRUSH_RAD_S", "GEARS_Z", "GROOVE", "HOLD_BACK_Z", "HOLD_FRONT_Z", "LENGTH_M", "MIRROR_Z", "OPEN_M", "PART_Z", "PINS_OPEN_M", "PIN_AT_R", "PIN_R", "PIN_Z", "SEAM_M", "SPHERE_R", "SPHERE_Z",
           "STERN_Z", "STRIPES_M", "aft_half", "face", "forward_half", "gear_spins", "in_hold", "mirrored", "pins", "planets", "skin_r", "sphere_r", "wall_r", "wall_shapes", "warning_stripes"]
