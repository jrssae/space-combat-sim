"""Narn Frazi heavy fighter parts (docs/design-references.md, "Narn Frazi heavy fighter"; docs/assets-capital.md, "Frazi"): the
lens-shaped centre body, a wing a side (its forward prong, the body's outer panel and its aft prong in one loft), the cockpit with
its belly tub, the gun housings and their barrels, the belly tanks, the engine boxes with their oval nozzles, the aft spine and the
canted fins.

Authored frame of the reference: x to starboard, y up, z aft from the barrels' muzzles (z = 0), metres, x and y on the
reference's box centre (the wing's plane lies at y = 0.2). Right-hand parts are built for x > 0 and the asset mirrors them.

The lofts and the oriented boxes are kept generic (``wing_loft``, ``fitted_box``, ``oval_nozzle``, ``canted_fin``) so the next
faction fighters build on them.
"""

from __future__ import annotations

import math
from collections.abc import Sequence
from dataclasses import dataclass

import numpy as np

from ..core.geometry import Material, Mesh, lathe, superellipse_ring
from ..styles import Style
from . import Anchor, Collision, Part
from .narn import LoftSolid, lerp_table, painted_loft
from .propulsion import NozzleSpec, nozzle
from .starfury import section_loft
from .weapons import BarrelSpec, gun_barrel

Table = tuple[tuple[float, float], ...]


# --- generic helpers ---------------------------------------------------------------------------------------------------
def outward(mesh: Mesh) -> Mesh:
    """``mesh`` with its faces turned outwards (a closed loft wound either way)."""
    v = mesh.vertices[mesh.faces]
    signed = float(np.einsum("ij,ij->i", v[:, 0], np.cross(v[:, 1], v[:, 2])).sum())
    return mesh if signed >= 0.0 else mesh.flipped()


def yaw_basis(direction: Sequence[float]) -> np.ndarray:
    """A basis whose local z runs along ``direction`` (laid flat in x and z) and whose local y stays up."""
    d = np.array([direction[0], 0.0, direction[1]] if len(direction) == 2 else direction, dtype=float)
    d[1] = 0.0
    z = d / np.linalg.norm(d)
    y = np.array([0.0, 1.0, 0.0])
    return np.column_stack([np.cross(y, z), y, z])


def fitted_box(points: np.ndarray, name: str, basis: np.ndarray | None = None, pad: float = 0.0) -> Collision:
    """The box round ``points`` along ``basis``'s axes (world axes by default), ``pad`` metres bigger on every side."""
    b = np.eye(3) if basis is None else np.asarray(basis, dtype=float)
    local = np.asarray(points, dtype=float).reshape(-1, 3) @ b
    lo, hi = local.min(axis=0) - pad, local.max(axis=0) + pad
    return Collision("box", b @ (0.5 * (lo + hi)), b, size=np.maximum(hi - lo, 0.02), name=name)


# --- the lens body and the wings -----------------------------------------------------------------------------------------
@dataclass(frozen=True)
class LensSpec:
    """The body's section: the top and the belly as heights over the share ``u`` of the local half width (0 on the centre
    line, 1 at the wing's tip edge)."""

    top: Table
    bottom: Table
    tip_y: float = 0.2

    def at(self, u: np.ndarray | float) -> tuple[np.ndarray, np.ndarray]:
        u = np.clip(np.abs(u), 0.0, 1.0)
        return lerp_table(self.top, u), lerp_table(self.bottom, u)


@dataclass(frozen=True)
class WingStation:
    """One section of a wing: its inner wall at ``x_in`` from ``y_low`` to ``y_high``, its tip at ``x_out``. ``lens`` 0 runs the
    faces straight from the wall to the tip (``flat`` above 1 keeps them level longer: a blunt prong), 1 follows the body's lens."""

    z: float
    x_in: float
    x_out: float
    y_low: float
    y_high: float
    lens: float = 0.0
    flat: float = 1.0


WING_POINTS = 4  # faces between the wall and the tip, above and below


def _wing_ring(s: WingStation, lens: LensSpec, half_width: float) -> np.ndarray:
    """The section of a wing: up the inner wall, out along the top to the tip, back along the belly (starboard frame)."""
    t = np.linspace(0.0, 1.0, WING_POINTS + 1)
    x = s.x_in + t * (s.x_out - s.x_in)
    straight = 1.0 - t**s.flat
    top_lens, bottom_lens = lens.at(x / half_width)
    top = (1.0 - s.lens) * (lens.tip_y + (s.y_high - lens.tip_y) * straight) + s.lens * top_lens
    bottom = (1.0 - s.lens) * (lens.tip_y + (s.y_low - lens.tip_y) * straight) + s.lens * bottom_lens
    top[0], bottom[0] = (s.y_high, s.y_low) if s.lens < 1.0 else (top[0], bottom[0])
    top[-1] = bottom[-1] = lens.tip_y
    upper = [(x[i], top[i]) for i in range(WING_POINTS + 1)]
    lower = [(x[i], bottom[i]) for i in range(WING_POINTS - 1, 0, -1)]
    return np.array([(x[0], bottom[0]), *upper, *lower])


def wing_rings(stations: Sequence[WingStation], lens: LensSpec, half_width) -> list[np.ndarray]:
    """Every station's section as an ``(n, 3)`` ring; ``half_width(z)`` is the body's half width there (the lens's scale)."""
    return [np.column_stack([r[:, 0], r[:, 1], np.full(len(r), s.z)]) for s in stations for r in (_wing_ring(s, lens, float(half_width(s.z))),)]


def wing_loft(stations: Sequence[WingStation], lens: LensSpec, half_width, material: Material, name: str) -> Part:
    """A wing as one closed loft (starboard): flat facets along the inner wall, smooth over the top and the belly. Two stations at
    one z make a step (where the prong's wall meets the body's)."""
    rings = wing_rings(stations, lens, half_width)
    n = len(rings[0])
    creases = [0, 1, 1 + WING_POINTS]  # the wall's two corners and the tip
    mesh = outward(section_loft(rings, [material] * n, material, creases=creases))
    return Part(name, mesh)


def wing_solid(stations: Sequence[WingStation], lens: LensSpec, half_width) -> LoftSolid:
    """The burial test of a wing loft (its convex hull section by section)."""
    rings = wing_rings(stations, lens, half_width)
    keep = [0] + [i for i in range(1, len(rings)) if rings[i][0, 2] > rings[i - 1][0, 2] + 1e-6]
    return LoftSolid(2, tuple(float(rings[i][0, 2]) for i in keep), tuple(rings[i][:, :2] for i in keep))


def body_rings(zs: Sequence[float], lens: LensSpec, half_width, x_edge: float, columns: int = 6) -> list[np.ndarray]:
    """The centre body between ``-x_edge`` and ``x_edge``: across the top from starboard to port, back along the belly."""
    xs = np.linspace(x_edge, -x_edge, 2 * columns + 1)
    out = []
    for z in zs:
        w = float(half_width(z))
        top, bottom = lens.at(xs / w)
        ring = [(x, y) for x, y in zip(xs, top, strict=True)] + [(x, y) for x, y in zip(xs[::-1], bottom[::-1], strict=True)]
        out.append(np.array([(x, y, z) for x, y in ring]))
    return out


def lens_body(zs: Sequence[float], lens: LensSpec, half_width, x_edge: float, material: Material) -> tuple[Part, LoftSolid]:
    """The centre body (both sides at once) and its burial test."""
    rings = body_rings(zs, lens, half_width, x_edge)
    n = len(rings[0])
    half = n // 2
    mesh = outward(section_loft(rings, [material] * n, material, creases=[0, half - 1, half, n - 1]))
    return Part("body", mesh, collision=[fitted_box(np.concatenate(rings), "")]), LoftSolid(2, tuple(float(z) for z in zs), tuple(r[:, :2] for r in rings))


# --- the cockpit and its belly tub ---------------------------------------------------------------------------------------
@dataclass(frozen=True)
class HexStation:
    """A six-sided section: the ridge at ``top``, a shoulder at ``(shoulder_x, shoulder_y)``, a chine at ``(chine_x, chine_y)``
    and the keel's corner at ``(keel_x, keel_y)``; port mirrors starboard."""

    z: float
    top: float
    shoulder_x: float
    shoulder_y: float
    chine_x: float
    chine_y: float
    keel_x: float
    keel_y: float

    def ring(self) -> np.ndarray:
        half = [(self.keel_x, self.keel_y), (self.chine_x, self.chine_y), (self.shoulder_x, self.shoulder_y)]
        pts = [*half, (0.0, self.top), *[(-x, y) for x, y in reversed(half)]]
        return np.array([(x, y, self.z) for x, y in pts])


def hex_loft(stations: Sequence[HexStation], paints: Sequence[Sequence[Material]], cap: Material) -> tuple[Mesh, LoftSolid]:
    """A faceted loft through six-sided sections, each segment painted by its row of ``paints`` (one material an edge: keel
    flank, chine flank, shoulder, the two roof faces, ...), and its burial test."""
    rings = [s.ring() for s in stations]
    mesh = outward(painted_loft(rings, paints, cap))
    return mesh, LoftSolid(2, tuple(s.z for s in stations), tuple(r[:, :2] for r in rings))


# --- boxes, tanks and nozzles --------------------------------------------------------------------------------------------
def chamfered_box(lo: Sequence[float], hi: Sequence[float], chamfer: float, material: Material, cap: Material | None = None) -> Mesh:
    """A box from ``lo`` to ``hi`` along z with its four long edges chamfered (eight-sided sections)."""
    (x0, y0, z0), (x1, y1, z1) = lo, hi
    c = chamfer
    ring = [(x0 + c, y0), (x1 - c, y0), (x1, y0 + c), (x1, y1 - c), (x1 - c, y1), (x0 + c, y1), (x0, y1 - c), (x0, y0 + c)]
    rings = [np.array([(x, y, z) for x, y in ring]) for z in (z0, z1)]
    return outward(section_loft(rings, [material] * len(ring), cap or material))


def capsule_tank(radius: float, length: float, material: Material, segments: int = 16, end_steps: int = 4) -> Mesh:
    """A tank along z from 0 to ``length``: a cylinder of ``radius`` with half-round ends."""
    ends = [(radius * (1.0 - math.cos(a)), radius * math.sin(a)) for a in np.linspace(0.0, 0.5 * math.pi, end_steps + 1)]
    profile = [(0.0, 0.0), *ends[1:], *[(length - z, r) for z, r in reversed(ends[1:])], (length, 0.0)]
    return lathe(profile, segments, [material] * (len(profile) - 1))


def oval_nozzle(width: float, height: float, depth: float, wall: float, style: Style, segments: int = 24) -> Part:
    """A flat oval exhaust (the Frazi's engines) along +z from 0 to ``depth``: a rim ``wall`` thick round a glowing throat set
    ``0.7 depth`` in. Anchor ``exit`` at the rim's centre, facing aft."""
    rim, throat = style.material("nozzle"), style.material("nozzle_throat")
    outer = superellipse_ring(width, height, segments, 3.0)
    inner = superellipse_ring(width - 2.0 * wall, height - 2.0 * wall, segments, 3.0)
    at = lambda ring, z: np.column_stack([ring[:, 0], ring[:, 1], np.full(len(ring), z)])  # noqa: E731
    # The closed tubes are turned outwards first, then their mouths dropped: the rim keeps its front, the well its floor.
    walls_and_front = np.arange(3 * segments)
    shell = outward(section_loft([at(outer, 0.0), at(outer, depth)], [rim] * segments, rim, creases=[]))
    shell = Mesh(shell.vertices, shell.faces[walls_and_front], shell.face_material[walls_and_front], shell.materials)
    well = outward(section_loft([at(inner, 0.3 * depth), at(inner, depth)], [throat] * segments, throat, creases=[])).flipped()
    well = Mesh(well.vertices, well.faces[walls_and_front], well.face_material[walls_and_front], well.materials)
    lip_v = np.concatenate([at(outer, depth), at(inner, depth)])
    lip_f = []
    for a in range(segments):
        b = (a + 1) % segments
        lip_f += [[a, b, segments + b], [a, segments + b, segments + a]]
    lip = Mesh(lip_v, np.array(lip_f), np.zeros(len(lip_f), dtype=np.int64), (rim,))
    if float(lip.face_normals()[:, 2].mean()) < 0.0:
        lip = lip.flipped()
    mesh = Mesh.concatenate([shell, lip, well])
    return Part("nozzle", mesh, {"exit": Anchor([0.0, 0.0, depth], [0.0, 0.0, 1.0])})


def retro_port(radius: float, style: Style) -> Part:
    """A small retro bell facing forward (along -z), its exit at z = 0."""
    spec = NozzleSpec(throat_r=0.55 * radius, exit_r=radius, length=1.4 * radius, wall=0.15 * radius, segments=12, profile_steps=3)
    part = nozzle(spec, style)
    flip = np.diag([1.0, 1.0, -1.0]) @ np.diag([-1.0, 1.0, 1.0])  # turned to face forward, handedness kept
    return part.transformed(flip, (0.0, 0.0, spec.length))


# --- the fins --------------------------------------------------------------------------------------------------------------
@dataclass(frozen=True)
class FinSpec:
    """A fin through the wing's plane: a plate ``thickness`` thick whose outline runs from ``root`` (at ``root_y``: leading and
    trailing z) to ``upper`` and ``lower`` tips (y, leading z, trailing z), canted so its mid-plane is at ``x_root`` at the root and
    ``x_tip`` at both tips (from ahead, a shallow ">")."""

    root_y: float = 0.2
    root: tuple[float, float] = (12.4, 16.8)
    upper: tuple[float, float, float] = (1.75, 13.85, 15.45)
    lower: tuple[float, float, float] = (-1.75, 13.45, 15.25)
    x_root: float = 2.02
    x_tip: float = 1.64
    thickness: float = 0.1


def canted_fin(spec: FinSpec, material: Material, name: str = "fin") -> Part:
    """The fin as a loft from its lower tip through the root to its upper tip (starboard); anchors ``upper_tip`` and
    ``lower_tip`` on its outer corners."""
    h = 0.5 * spec.thickness
    levels = [(spec.lower[0], spec.lower[1], spec.lower[2], spec.x_tip), (spec.root_y, *spec.root, spec.x_root),
              (spec.upper[0], spec.upper[1], spec.upper[2], spec.x_tip)]
    rings = [np.array([(x - h, y, a), (x + h, y, a), (x + h, y, b), (x - h, y, b)]) for y, a, b, x in levels]
    mesh = outward(section_loft(rings, [material] * 4, material))
    upper_mid = 0.5 * (spec.upper[1] + spec.upper[2])
    lower_mid = 0.5 * (spec.lower[1] + spec.lower[2])
    anchors = {"upper_tip": Anchor([spec.x_tip, spec.upper[0], upper_mid], [0.0, 1.0, 0.0]),
               "lower_tip": Anchor([spec.x_tip, spec.lower[0], lower_mid], [0.0, -1.0, 0.0])}
    collision = []
    for tip, label in ((levels[2], "upper"), (levels[0], "lower")):
        y0, y1 = spec.root_y, tip[0]
        corners = np.array([[spec.x_root, y0, spec.root[0]], [spec.x_root, y0, spec.root[1]], [tip[3], y1, tip[1]], [tip[3], y1, tip[2]]])
        rise = np.array([tip[3] - spec.x_root, y1 - y0, 0.0])
        up = rise / np.linalg.norm(rise)
        basis = np.column_stack([np.cross(up, [0.0, 0.0, 1.0]), up, [0.0, 0.0, 1.0]])
        if np.linalg.det(basis) < 0.0:
            basis[:, 0] *= -1.0
        collision.append(fitted_box(corners, label, basis, pad=h))
    return Part(name, mesh, anchors, collision)


# --- the guns --------------------------------------------------------------------------------------------------------------
def frazi_gun(barrel: BarrelSpec, mount_z: float, style: Style) -> Part:
    """A barrel pointing forward from its mount at ``mount_z`` (on its axis at x = y = 0): anchor ``muzzle`` at its tip."""
    part = gun_barrel(barrel, style)
    return part.translated((0.0, 0.0, mount_z))


__all__ = [
    "FinSpec", "HexStation", "LensSpec", "WING_POINTS", "WingStation", "body_rings", "canted_fin", "capsule_tank", "chamfered_box",
    "fitted_box", "frazi_gun", "hex_loft", "lens_body", "outward", "oval_nozzle", "retro_port", "wing_loft", "wing_rings", "wing_solid",
    "yaw_basis",
]
