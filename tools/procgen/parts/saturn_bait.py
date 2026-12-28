"""The bait ship's own parts (``saturn_4_bait``): a Saturn 4 transport whose cargo boxes are turret pods, with a scaled-down defense
grid interceptor on its spine and bigger flank turrets.

A turret pod has the standard cargo box's shape and hangs on its rails, in blue and white paint. Two twin turrets wait in it behind
sliding doors, one in the top outboard slope toward the pod's front and one in the bottom outboard slope toward its back, so each
has the pod's full depth to itself. The bay, the door pockets and the hazard rim round each opening are the pod's; the doors, the
elevator and the guns are the turret's rig (``assets/saturn_bait_turrets.py``), which :func:`mounts` places.

A mount's frame is the kit's (``parts/grid_turret_kit.py``): +Y out of the slope, -Z ahead, the origin in the opening's middle on
the pod's skin.
"""

from __future__ import annotations

import dataclasses
from collections.abc import Sequence
from dataclasses import dataclass

import numpy as np

from ..core.geometry import Material, Mesh, box, inset_convex_polygon
from ..styles import Style
from ..styles import ea_omega
from ..styles.ea_civilian import EA_CIVILIAN, ea_civilian
from . import Part
from . import saturn as sp
from .turret import TurretSpec

POD_TURRET_ID = "saturn_bait_pod_turret"
INTERCEPTOR_ID = "saturn_bait_interceptor"
# How many times its drawing each gun is built: the station builds them at twice (``grid_turret_kit.SIZE``), these at two fifths of that.
GUN_SIZE = 0.8
# The pods' paint: Earth's blue with a white ridge and white end bands, where a cargo box is gray with a red ridge.
POD_PAINT = ea_civilian({"hull_panel": 0x3A5C96, "hull_patch": 0x2C4878, "stripe": 0xDADCDF})


@dataclass(frozen=True)
class BaySpec:
    """A turret's bay in a pod's slope, meters in the mount's frame: the opening's half sizes, the bay's depth, and the pockets
    under the skin the two door leaves slide into. The rig keeps to these (``assets/saturn_bait_turrets.py``)."""

    half_x: float = 6.08
    half_z: float = 4.48
    depth: float = 6.15
    floor_y: float = -0.42  # the pockets' floor
    ceiling_y: float = -0.05
    pocket_x: float = 6.3
    pocket_z: float = 9.15
    rim_m: float = 0.6
    rim_y: float = 0.14
    from_edge: float = 10.2  # the opening's middle, from the slope's outboard edge
    from_end: float = 12.6  # and from the pod's front (the bottom one: from its back)


BAY = BaySpec()
TOP, BOTTOM = "top", "low"
_SLOPES = {TOP: 3, BOTTOM: 1}  # the outline's edges: the top slope runs in from the outboard face, the bottom one out to it


@dataclass(frozen=True)
class Slope:
    """A bay's place in the pod frame: the opening's middle, the frame's axes as columns, and the hole it leaves in the skin."""

    middle: np.ndarray
    axes: np.ndarray
    opening: sp.Opening


def slope(which: str, spec: sp.PodSpec = sp.POD, bay: BaySpec = BAY) -> Slope:
    body = inset_convex_polygon(spec.outline(), spec.band_step)
    edge = _SLOPES[which]
    a, b = body[edge], body[(edge + 1) % len(body)]
    length = float(np.linalg.norm(b - a))
    along = (b - a) / length
    at = bay.from_edge if which == TOP else length - bay.from_edge
    w = bay.from_end if which == TOP else spec.length - bay.from_end
    up = np.array([along[1], -along[0], 0.0])  # out of an anticlockwise outline
    back = np.array([0.0, 0.0, 1.0])
    axes = np.column_stack([np.cross(up, back), up, back])
    opening = sp.Opening(edge, (at - bay.half_x, at + bay.half_x), (w - bay.half_z, w + bay.half_z))
    return Slope(np.array([*(a + at * along), w]), axes, opening)


def _sheet(corners: Sequence[Sequence[float]], facing: Sequence[float], material: Material) -> Mesh:
    """A flat rectangle by its corners in order, facing ``facing``."""
    p = np.asarray(corners, dtype=float)
    turn = float(np.cross(p[1] - p[0], p[2] - p[0]) @ np.asarray(facing, dtype=float))
    faces = [[0, 1, 2], [0, 2, 3]] if turn > 0.0 else [[0, 2, 1], [0, 3, 2]]
    return Mesh(p, np.array(faces), np.zeros(2, dtype=np.int64), (material,))


def _level(x: tuple[float, float], z: tuple[float, float], y: float, facing: float, material: Material) -> Mesh:
    return _sheet([(x[0], y, z[0]), (x[1], y, z[0]), (x[1], y, z[1]), (x[0], y, z[1])], (0.0, facing, 0.0), material)


def _sides(half_x: float, half_z: float, y: tuple[float, float], material: Material) -> list[Mesh]:
    """The four walls of an upright shaft, seen from inside."""
    out = []
    for s in (-1.0, 1.0):
        out.append(_sheet([(s * half_x, y[0], -half_z), (s * half_x, y[0], half_z), (s * half_x, y[1], half_z), (s * half_x, y[1], -half_z)], (-s, 0.0, 0.0), material))
        out.append(_sheet([(-half_x, y[0], s * half_z), (half_x, y[0], s * half_z), (half_x, y[1], s * half_z), (-half_x, y[1], s * half_z)], (0.0, 0.0, -s), material))
    return out


def _frame(outer: tuple[float, float], inner: tuple[float, float], y: float, facing: float, material: Material) -> list[Mesh]:
    """A level frame between two centered rectangles (half sizes x, z)."""
    (ox, oz), (ix, iz) = outer, inner
    out = [_level((-ox, ox), z, y, facing, material) for z in ((-oz, -iz), (iz, oz))]
    return [*out, *(_level(x, (-iz, iz), y, facing, material) for x in ((-ox, -ix), (ix, ox)))]


def _rim(style: Style, bay: BaySpec) -> list[Mesh]:
    """The raised rim round the opening, in yellow and black blocks about a meter long."""
    y0, y1, m = -0.07, bay.rim_y, bay.rim_m
    paints = (style.material("hazard"), style.material("hazard_dark"))
    out = []
    for s in (-1.0, 1.0):
        for axis, reach in ((0, bay.half_x + m), (2, bay.half_z)):
            count = 2 * round(reach) + 1
            step = 2.0 * reach / count
            for k in range(count):
                size, at = np.array([m, y1 - y0, m]), np.array([0.0, 0.5 * (y0 + y1), 0.0])
                size[axis], at[axis] = step, -reach + (k + 0.5) * step
                across = 2 - axis
                at[across] = s * ((bay.half_z if across == 2 else bay.half_x) + 0.5 * m)
                out.append(box(tuple(size), paints[k % 2], center=tuple(at)))
    return out


def bay_mesh(style: Style, bay: BaySpec = BAY) -> Mesh:
    """One bay in the mount's frame: the shaft with its guide ribs, the pockets the doors slide into, and the rim."""
    dark, steel, back = style.material("hull_dark"), style.material("rcs"), style.material("interior")
    hole = (bay.half_x, bay.half_z)
    meshes = [*_sides(*hole, (-bay.depth, bay.floor_y), dark), _level((-hole[0], hole[0]), (-hole[1], hole[1]), -bay.depth, 1.0, back)]
    pocket = (bay.pocket_x, bay.pocket_z)
    meshes += [*_frame(pocket, hole, bay.floor_y, 1.0, back), *_frame(pocket, hole, bay.ceiling_y, -1.0, back),
               *_sides(*pocket, (bay.floor_y, bay.ceiling_y), back)]
    proud, height = 0.1, bay.depth + bay.floor_y - 0.1
    for s in (-1.0, 1.0):
        ribs = [(x, s * (bay.half_z - 0.5 * proud), 0.3, proud) for x in np.linspace(-0.8, 0.8, 5) * bay.half_x]
        ribs += [(s * (bay.half_x - 0.5 * proud), z, proud, 0.3) for z in np.linspace(-0.7, 0.7, 3) * bay.half_z]
        meshes += [box((sx, height, sz), steel, center=(x, bay.floor_y - 0.05 - 0.5 * height, z)) for x, z, sx, sz in ribs]
    return Mesh.concatenate([*meshes, *_rim(style, bay)])


def turret_pod(style: Style = POD_PAINT, spec: sp.PodSpec = sp.POD) -> list[sp.Piece]:
    """The turret pod in the pod frame: the cargo box with a bay in each outboard slope and white end bands."""
    slopes = [slope(which, spec) for which in (TOP, BOTTOM)]
    pieces = sp.transport_pod(style, spec, [s.opening for s in slopes])
    shell = pieces[0]
    pieces[0] = dataclasses.replace(shell, part=dataclasses.replace(shell.part, mesh=_white_ends(shell.part.mesh, style, spec)))
    bays = Mesh.concatenate([bay_mesh(style).transformed(s.axes, s.middle) for s in slopes])
    pieces.append(sp.Piece(Part("pod_bays", bays, mass_kg=60_000.0)))
    return [dataclasses.replace(p, box=sp.BoxPlace(p.part, np.eye(3), np.zeros(3))) for p in pieces]


def _white_ends(mesh: Mesh, style: Style, spec: sp.PodSpec) -> Mesh:
    """The raised bands round the pod's ends in white."""
    w = mesh.vertices[mesh.faces][:, :, 2]
    plain = mesh.materials.index(style.material("hull_panel"))
    ends = (w.max(axis=1) <= spec.band + 1e-6) | (w.min(axis=1) >= spec.length - spec.band - 1e-6)
    paint = mesh.face_material.copy()
    paint[ends & (paint == plain)] = len(mesh.materials)
    return Mesh(mesh.vertices, mesh.faces, paint, (*mesh.materials, style.material("band_light")))


@dataclass(frozen=True)
class PodMount:
    """A pod turret's mount on the ship (authored frame)."""

    name: str
    position: tuple[float, float, float]
    up: tuple[float, float, float]
    chunk: str


def mounts(section_z: float) -> tuple[PodMount, ...]:
    """The eight pod turrets' mounts for a cargo section starting at ``section_z``: a port pod is the starboard one turned half
    round, so its top turret stands toward its back."""
    out = []
    for i, (z0, _z1) in enumerate(sp.POD_Z):
        for which in (TOP, BOTTOM):
            s = slope(which)
            for side, sx in (("r", 1.0), ("l", -1.0)):
                u, v, w = s.middle
                at = (sx * (sp.POD_INBOARD_X + u), sp.POD_CENTRE_Y + v, section_z + z0 + (w if sx > 0.0 else sp.POD.length - w))
                up = (sx * s.axes[0, 1], s.axes[1, 1], 0.0)
                out.append(PodMount(f"pod_{i + 1}{side}_{which}", tuple(float(c) for c in at), tuple(float(c) for c in up), f"pod_{i + 1}{side}"))
    return tuple(out)


# --- the flank turrets ----------------------------------------------------------------------------------------------------
FLANK_TURRET = TurretSpec().scaled(1.3)


def _omega_paint() -> Style:
    """The civilian style with the light turret's roles in the metal of the Omega's guns: gray casings in plates of clearly different
    grays, near-black fittings and bores, the base's blocks gray and black. The Omega's own plating tile, which draws those plates and
    darkens its guns, is part of the color here."""
    guns = ea_omega.ea_omega().style.materials
    shade = ea_omega.TILE.mean()

    def paint(role: str) -> Material:
        m = guns[role]
        return dataclasses.replace(m, name=f"eac_{role}", albedo=tuple(shade * c for c in m.albedo), paneled=True)

    casing, dark = paint("casing"), paint("casing_dark")
    roles = {"hull": casing, "hull_dark": dark, "hazard": casing, "hazard_dark": dark, "barrel": dark, "bore": dataclasses.replace(dark, name="eac_gun_bore", albedo=(0.004, 0.004, 0.004))}
    return dataclasses.replace(EA_CIVILIAN, materials={**EA_CIVILIAN.materials, **roles})


FLANK_PAINT = _omega_paint()
PLATE_SHADES = (1.3, 1.05, 0.8, 0.55)  # the grays the Omega's plates come in, shares of their mean


def omega_plates(name: str, mesh: Mesh) -> Mesh:
    """The flank turret's dome and mantlet in the Omega's patchwork: plates of four grays, laid in courses."""
    if name not in ("dome", "mantlet"):
        return mesh
    casing = FLANK_PAINT.material("hull")
    greys = tuple(dataclasses.replace(casing, name=f"{casing.name}_{k}", albedo=tuple(shade * c for c in casing.albedo)) for k, shade in enumerate(PLATE_SHADES))
    if name == "mantlet":
        return dataclasses.replace(mesh, materials=tuple(greys[2] for _ in mesh.materials))
    at = mesh.face_centroids()
    course = np.floor(6.0 * (at[:, 1] - at[:, 1].min()) / np.ptp(at[:, 1]) - 1e-6).astype(int)
    plate = np.floor(np.degrees(np.arctan2(at[:, 2], at[:, 0])) / 20.0 + 0.5 * (course % 2)).astype(int) % 18
    plate[course >= 5] = 0  # one round plate closes the top, or its wedges would meet in a point
    paint = np.random.default_rng(7).integers(0, len(greys), size=(8, 18))[np.clip(course, 0, 7), plate]
    return dataclasses.replace(mesh, face_material=paint, materials=greys)


__all__ = ["BAY", "BOTTOM", "FLANK_PAINT", "FLANK_TURRET", "GUN_SIZE", "INTERCEPTOR_ID", "POD_PAINT", "POD_TURRET_ID", "TOP", "BaySpec", "PodMount", "Slope", "bay_mesh", "mounts", "omega_plates",
           "slope", "turret_pod"]
