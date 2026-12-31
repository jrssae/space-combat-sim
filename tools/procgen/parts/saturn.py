"""Saturn family parts (docs/assets-civilian.md "saturn_family", docs/design-references.md "Saturn family", Q16).

Every part has one size on every variant: the lead ship (antenna, command disc, forward truss, drum frame, engine
section) and the cargo (a transport section: hull cylinder, arms, rails and pods; a tank section: three tanks). The
variants differ only in how many sections they carry and of which kind (``assets/saturn_family.py``).

Frame: x to starboard, y up from the spine axis, z aft from the nose tip, metres (Godot's axes). Parts come as
:class:`Piece`s: a part, the volume that hides whatever other pieces push into it, and whether the piece stands on the
centre line (sampled once and symmetrised) or on the right (mirrored to the left by the asset). A piece's ``group``
says which assembly it belongs to; the asset turns that into a break-up chunk.
"""

from __future__ import annotations

import math
import dataclasses
from collections.abc import Callable, Sequence
from dataclasses import dataclass

import numpy as np

from ..core.geometry import (
    Material,
    Mesh,
    basis_from_z,
    box,
    inset_convex_polygon,
    lathe,
    mirror_matrix,
    prism,
    sweep_rect,
)
from ..styles import Style
from . import Collision, Part
from .braking_nozzles import DrumNozzle
from .solids import Solid, box_solid, difference, lathe_solid, prism_solid, union
from .wing import vent_grille

CENTRE, RIGHT = "c", "r"
_SECTION_STEPS = 64  # round sections of the big cylinders

# --- the lead ship (built from its measured shells: parts/saturn_lead.py) ----------------------------------------
# The points the hardpoints and the cargo are placed by, read off the same reference.
DISC_CENTRE_Z = 19.1
DISC_RADIUS = 14.13
# The reverse thrusters are the two lower drums' black front caps (Q131): their exits, right side, and the plume inside the
# 1.6 m cap.
RETRO_EXIT = (9.26, -10.55, 41.9)
BRAKE = DrumNozzle(RETRO_EXIT, 1.2, 0.0, deep=0.9, sides=12, drum_r=1.598)  # in the end of each lower drum
TRUSS_SIDE = 6.3  # the Saturn 3's truss through its pod stack
LONGERON_RADIUS = 0.3
BRACE_RADIUS = 0.2
DRUM_FRAME_Z = (41.9, 50.1)
TOP_DRUM = (0.0, 5.55)
LOWER_DRUM = (9.27, -10.55)
ENGINE_LENGTH = 22.6
COLLAR_RADIUS = 4.8  # the engine's hit capsule
ENGINE_RCS_Z = 1.06  # the collar's middle, behind its front
ENGINE_RCS_RADIUS = 4.78
MAIN_RADIUS = 2.2  # each half of the split bell

# --- cargo (z from the section's start) ---------------------------------------------------------------------------
SECTION_LENGTH = 100.0
CYLINDER_Z = (12.35, 87.83)
CYLINDER_RADIUS = 17.53 / 2.0
DOME_DEPTH = 5.9
POD_Z = ((3.49, 46.51), (53.49, 96.51))
POD_INBOARD_X = 22.03
POD_CENTRE_Y = -7.29
ARM_X = (9.52, 22.52)
ARM_Y = (-10.43, -5.96)
ARM_Z = ((22.06, 28.02), (72.06, 78.02))
LOWER_TANK = (16.51, -13.53)


@dataclass(frozen=True)
class BoxPlace:
    """Where a part of the standard cargo box hangs: the part in the box's own frame, and the turn and the point that frame takes."""

    part: Part
    rotation: np.ndarray
    origin: np.ndarray

    def placed(self) -> Part:
        return self.part.transformed(self.rotation, self.origin)

    def moved(self, rotation: np.ndarray, translation: Sequence[float]) -> BoxPlace:
        r = np.asarray(rotation, dtype=float)
        return BoxPlace(self.part, r @ self.rotation, r @ self.origin + np.asarray(translation, dtype=float))

    def across(self) -> BoxPlace:
        """The same box on the ship's other side, turned end for end rather than mirrored: its shape is the same from either end."""
        flip = mirror_matrix("x")
        ends = np.diag([1.0, 1.0, -1.0])
        return BoxPlace(self.part, flip @ self.rotation @ ends, flip @ (self.origin + self.rotation @ np.array([0.0, 0.0, POD.length])))


@dataclass
class Piece:
    """One sampled component. ``side`` is :data:`CENTRE` or :data:`RIGHT`; ``fine`` scales the sampling spacing (small
    parts at the extremes, like the antenna, are sampled finer so they still show). ``box`` is set on a part of the standard
    cargo box, which is one object wherever it hangs: its twin is the box turned, not a mirror image."""

    part: Part
    solid: Solid | None = None
    side: str = CENTRE
    fine: float = 1.0
    box: BoxPlace | None = None

    @property
    def name(self) -> str:
        return self.part.name

    @property
    def group(self) -> str:
        return self.part.group

    def transformed(self, rotation: np.ndarray, translation: Sequence[float] = (0.0, 0.0, 0.0)) -> Piece:
        solid = None if self.solid is None else self.solid.transformed(rotation, translation)
        box = None if self.box is None else self.box.moved(rotation, translation)
        return Piece(self.part.transformed(rotation, translation), solid, self.side, self.fine, box)

    def translated(self, offset: Sequence[float]) -> Piece:
        return self.transformed(np.eye(3), offset)

    def mirrored(self, name: str, group: str) -> Piece:
        """The left twin of a right piece."""
        solid = None if self.solid is None else self.solid.mirrored("x")
        part, box = self.part.mirrored("x"), None
        if self.box is not None:
            box = self.box.across()
            part = dataclasses.replace(box.placed(), collision=part.collision)
        return Piece(part.renamed(name, group=group), solid, self.side, self.fine, box)



def _piece(
    name: str,
    mesh: Mesh,
    solid: Solid | None = None,
    side: str = CENTRE,
    group: str = "",
    mass_kg: float = 0.0,
    collision: list[Collision] | None = None,
    fine: float = 1.0,
) -> Piece:
    return Piece(Part(name, mesh, {}, list(collision or []), mass_kg, group), solid, side, fine)


# --- small geometry helpers -----------------------------------------------------------------------------------------
def tube(a: Sequence[float], b: Sequence[float], radius: float, material: Material, segments: int = 10) -> Mesh:
    """A capped round bar from ``a`` to ``b``."""
    a, b = np.asarray(a, dtype=float), np.asarray(b, dtype=float)
    length = float(np.linalg.norm(b - a))
    mesh = lathe([(0.0, 0.0), (0.0, radius), (length, radius), (length, 0.0)], segments, material, creases={1, 2})
    return mesh.transformed(basis_from_z(b - a), a)


def bar(path: Sequence[Sequence[float]], width_axis: Sequence[float], width: float, thickness: float, material: Material) -> Mesh:
    """A square-cut bar along a polyline (``width_axis`` must be perpendicular to the whole path)."""
    p = np.asarray(path, dtype=float)
    return sweep_rect(p, width_axis, [width] * len(p), [thickness] * len(p), material)


def _cells(length: float, cell: float) -> list[float]:
    n = max(1, round(length / cell))
    return list(np.linspace(0.0, 1.0, n + 1))


def walls(
    loop: np.ndarray,
    ws: Sequence[float],
    material: Callable[[int, int, int, float, float], Material | None],
    breaks: Callable[[int, float], Sequence[float]] | None = None,
    inward: bool = False,
) -> Mesh:
    """The side walls of a convex counter-clockwise outline (local X/Y) swept along local Z through the stations ``ws``.

    Each wall is a grid of cells so paint can follow it: ``breaks(edge, length)`` gives the cuts along an edge (0 to 1)
    and ``material(edge, i, j, t, w)`` paints cell ``i`` along the edge and ``j`` along Z (``t``, ``w`` its middle); a cell it gives
    no paint is left open.
    Walls face out of the outline, or into it with ``inward`` (a recess)."""
    loop = np.asarray(loop, dtype=float)
    verts: list[np.ndarray] = []
    faces: list[list[int]] = []
    mats: list[Material] = []
    for e in range(len(loop)):
        a, b = loop[e], loop[(e + 1) % len(loop)]
        length = float(np.linalg.norm(b - a))
        ts = list(breaks(e, length)) if breaks else _cells(length, 3.6)
        start = sum(len(v) for v in verts)
        grid = np.array([[[*(a + t * (b - a)), w] for w in ws] for t in ts])  # (nt, nw, 3)
        verts.append(grid.reshape(-1, 3))
        nw = len(ws)
        for i in range(len(ts) - 1):
            for j in range(nw - 1):
                p00, p10 = start + i * nw + j, start + (i + 1) * nw + j
                p11, p01 = p10 + 1, p00 + 1
                m = material(e, i, j, 0.5 * (ts[i] + ts[i + 1]), 0.5 * (ws[j] + ws[j + 1]))
                if m is None:
                    continue
                tris = [[p00, p10, p11], [p00, p11, p01]]
                faces += [t[::-1] for t in tris] if inward else tris
                mats += [m, m]
    return _mesh(np.concatenate(verts), faces, mats)


def ring_face(outer: np.ndarray, inner: np.ndarray, w: float, facing: float, material: Material) -> Mesh:
    """The flat band between two outlines with matching corners, at ``z = w``, facing +Z or -Z."""
    n = len(outer)
    verts = np.array([[*p, w] for p in outer] + [[*p, w] for p in inner])
    faces = []
    for i in range(n):
        j = (i + 1) % n
        tris = [[i, j, n + j], [i, n + j, n + i]]
        faces += tris if facing > 0 else [t[::-1] for t in tris]
    return Mesh(verts, faces, np.zeros(len(faces), dtype=np.int64), (material,))


def polygon_face(poly: np.ndarray, w: float, facing: float, material: Material) -> Mesh:
    """A convex outline filled at ``z = w``, facing +Z or -Z."""
    n = len(poly)
    verts = np.array([[*p, w] for p in poly] + [[*np.mean(poly, axis=0), w]])
    faces = []
    for i in range(n):
        tri = [n, i, (i + 1) % n]
        faces.append(tri if facing > 0 else tri[::-1])
    return Mesh(verts, faces, np.zeros(len(faces), dtype=np.int64), (material,))


def _mesh(verts: np.ndarray, faces: list[list[int]], mats: list[Material]) -> Mesh:
    table: list[Material] = []
    index = []
    for m in mats:
        if m not in table:
            table.append(m)
        index.append(table.index(m))
    return Mesh(verts, np.array(faces), np.array(index), tuple(table))


def _hash01(*ints: int) -> float:
    h = 2166136261
    for v in ints:
        h = ((h ^ (v & 0xFFFFFFFF)) * 16777619) & 0xFFFFFFFF
    return h / 4294967296.0


def hexagon(width: float, height: float) -> np.ndarray:
    """A hexagon with flat top and bottom and points at the sides, counter-clockwise."""
    hw, hh = 0.5 * width, 0.5 * height
    top = hw - hh * math.tan(math.radians(30.0))
    return np.array([(hw, 0.0), (top, hh), (-top, hh), (-hw, 0.0), (-top, -hh), (top, -hh)])


def hex_module(
    width: float, height: float, length: float, style: Style, recessed: bool = False
) -> tuple[Mesh, Solid]:
    """A hexagonal prism along local Z from 0 to ``length``; ``recessed`` paints two dark panels on each face."""
    outline = hexagon(width, height)
    hull, dark = style.material("hull"), style.material("hull_dark")
    if recessed:
        ws = [0.0, 0.07 * length, 0.46 * length, 0.54 * length, 0.93 * length, length]

        def paint(e: int, i: int, j: int, t: float, w: float) -> Material:
            return dark if i == 1 and j in (1, 3) else hull

        mesh = walls(outline, ws, paint, breaks=lambda e, n: [0.0, 0.15, 0.85, 1.0])
    else:
        ws = list(np.linspace(0.0, length, max(2, round(length / 3.6)) + 1))
        mesh = walls(outline, ws, lambda *_: hull)
    ends = [polygon_face(outline, 0.0, -1.0, hull), polygon_face(outline, length, 1.0, hull)]
    return Mesh.concatenate([mesh, *ends]), prism_solid(outline, 0.0, length)


# --- truss ------------------------------------------------------------------------------------------------------------
def _longerons() -> tuple[np.ndarray, np.ndarray]:
    """The bottom and the right-top longeron's (x, y): a triangle 6.3 m across, apex down, centred on the spine axis."""
    circum = TRUSS_SIDE / math.sqrt(3.0)
    return np.array([0.0, -circum]), np.array([0.5 * TRUSS_SIDE, 0.5 * circum])


def truss(stations: Sequence[float], style: Style, name: str = "truss") -> list[Piece]:
    """Three longerons with V braces on the sides and X braces across the top, one bay between each pair of
    ``stations`` (z). Its hit box rides on the bottom longeron."""
    hull = style.material("hull")
    (bx, by), (rx, ry) = _longerons()
    z0, z1 = stations[0], stations[-1]
    bottom = tube((bx, by, z0), (bx, by, z1), LONGERON_RADIUS, hull)
    side = [tube((rx, ry, z0), (rx, ry, z1), LONGERON_RADIUS, hull)]
    top = []
    for a, b in zip(stations[:-1], stations[1:], strict=True):
        m = 0.5 * (a + b)
        side += [tube((bx, by, a), (rx, ry, m), BRACE_RADIUS, hull), tube((rx, ry, m), (bx, by, b), BRACE_RADIUS, hull)]
        top += [tube((-rx, ry, a), (rx, ry, b), BRACE_RADIUS, hull), tube((rx, ry, a), (-rx, ry, b), BRACE_RADIUS, hull)]
    reach = LONGERON_RADIUS
    lo = (-rx - reach, by - reach)
    hi = (rx + reach, ry + reach)
    hit = Collision("box", (0.0, 0.5 * (lo[1] + hi[1]), 0.5 * (z0 + z1)), size=(hi[0] - lo[0], hi[1] - lo[1], z1 - z0))
    return [
        _piece(f"{name}_bottom", bottom, mass_kg=25_000.0, collision=[hit]),
        _piece(f"{name}_side", Mesh.concatenate(side), side=RIGHT, mass_kg=30_000.0),
        _piece(f"{name}_top", Mesh.concatenate(top), mass_kg=15_000.0),
    ]


def truss_end_plate(style: Style, z: float) -> Piece:
    """Where a truss wider than its engine's collar lands on the collar's front (the Saturn 3's slim engine)."""
    (bx, by), (rx, ry) = _longerons()
    size = (2.0 * rx + 1.2, ry - by + 1.2, 0.8)
    centre = (0.0, 0.5 * (ry + by), z)
    return _piece("truss_end_plate", box(size, style.material("hull_dark"), center=centre), box_solid(size, centre), mass_kg=15_000.0)


# --- hull cylinders and tanks -----------------------------------------------------------------------------------------
def cylinder_profile(steps: int = 8) -> list[tuple[float, float]]:
    """The hull cylinder's outline ``(z, r)`` from the front dome's tip (z = 0): shallow elliptic domes at both ends."""
    length = CYLINDER_Z[1] - CYLINDER_Z[0]
    R, D = CYLINDER_RADIUS, DOME_DEPTH
    front = [(D * (1.0 - math.cos(a)), R * math.sin(a)) for a in np.linspace(0.0, 0.5 * math.pi, steps + 1)]
    back = [(length - z, r) for z, r in reversed(front)]
    return front + back


def hull_cylinder(bands: Sequence[str], style: Style, name: str = "cylinder", mass_kg: float = 600_000.0) -> Piece:
    """The hull cylinder (also every tank): 17.53 m across and 75.5 m long from z = 0, painted in alternating bands
    (``bands[0]`` the front dome, ``bands[-1]`` the aft dome, the barrel split evenly between the rest)."""
    if len(bands) < 3:
        raise ValueError("a cylinder needs a band for each dome and at least one for the barrel")
    outline = cylinder_profile()
    steps = (len(outline) - 2) // 2
    front, back = outline[: steps + 1], outline[steps + 1 :]
    barrel_z0, barrel_z1 = front[-1][0], back[0][0]
    cuts = np.linspace(barrel_z0, barrel_z1, len(bands) - 1)
    profile = front + [(float(z), CYLINDER_RADIUS) for z in cuts[1:-1]] + back
    materials = [style.material(bands[0])] * steps
    materials += [style.material(b) for b in bands[1:-1]]
    materials += [style.material(bands[-1])] * steps
    mesh = lathe(profile, _SECTION_STEPS, materials)
    length = profile[-1][0]
    # The caps' centres sit at the barrel's ends: a half sphere of the cylinder's radius then covers the shallower dome.
    reach = CYLINDER_RADIUS - DOME_DEPTH
    hit = Collision("capsule", (0.0, 0.0, 0.5 * length), radius=CYLINDER_RADIUS, height=length + 2.0 * reach)
    return _piece(name, mesh, lathe_solid(profile), mass_kg=mass_kg, collision=[hit])


def dome_surface_z(rho: float) -> float:
    """How far behind a front dome's tip its surface is at radius ``rho``."""
    q = min(rho / CYLINDER_RADIUS, 1.0)
    return DOME_DEPTH * (1.0 - math.sqrt(1.0 - q * q))


def dome_brackets(style: Style, name: str = "dome_brackets") -> Piece:
    """A flange at a front dome's tip (z = 0) and a ring of 12 radial brackets where a truss or struts land; mirror it
    in z for an aft dome."""
    hull, dark = style.material("hull"), style.material("hull_dark")
    flange_profile = [(-0.6, 0.0), (-0.6, 1.8), (-0.3, 2.2), (0.7, 2.2), (0.7, 0.0)]
    meshes = [lathe(flange_profile, 32, hull, creases={1, 2, 3})]
    for k in range(12):
        a = math.radians(30.0 * k)
        u = np.array([math.cos(a), math.sin(a), 0.0])
        path = [u * rho + (0.0, 0.0, dome_surface_z(rho) - 0.25) for rho in (1.9, 3.4, 4.86)]
        meshes.append(bar(path, (-math.sin(a), math.cos(a), 0.0), 0.5, 0.9, dark))
    return _piece(name, Mesh.concatenate(meshes), lathe_solid(flange_profile[1:-1]), mass_kg=8_000.0)


# --- pods ----------------------------------------------------------------------------------------------------------------
@dataclass(frozen=True)
class PodSpec:
    """The shared transport pod in its own frame: ``u`` outboard from the inboard face, ``v`` up from its middle, ``w``
    along its length from the front. A flat hexagonal prism with a kite section."""

    # The outline is the raised end band's (the widest); the body between the bands is it stepped in by ``band_step``
    # (the reference's sections: band 7.74 / 17.22 / 4.73 m tall at the inboard face, ridge and outboard face, body 6.1 /
    # 15.6 / 3.8 m).
    width: float = 31.06
    height: float = 17.22
    length: float = 43.03
    ridge_u: float = 9.84
    inboard_face: float = 7.74
    outboard_face: float = 4.73
    frame: float = 1.58  # the end frames round the recess
    recess: float = 1.4
    band: float = 3.65  # the raised band round each end
    band_step: float = 0.8
    rail_uv: tuple[float, float] = (-1.78, -0.63)
    rail_radius: float = 1.37
    rail_w: tuple[float, float] = (0.82, 42.21)  # centred along the pod (0.82 m from each end)
    rail_block: tuple[float, float, float] = (4.47, 5.75, 2.38)
    rail_block_uv: tuple[float, float] = (-1.93, 0.04)
    rail_block_w: tuple[float, float] = (0.29, 42.74)  # centred too
    stripe_m: float = 1.6  # the red stripe either side of the top ridge
    hazard: tuple[float, float] = (0.2, 0.8)  # the hazard band's share of the outboard face's height
    mass_kg: float = 2_500_000.0

    @property
    def middle(self) -> np.ndarray:
        """The box's middle, in its own frame."""
        return np.array([0.5 * self.width, 0.0, 0.5 * self.length])

    def outline(self) -> np.ndarray:
        h_in, h_mid, h_out = 0.5 * self.inboard_face, 0.5 * self.height, 0.5 * self.outboard_face
        return np.array([(0.0, -h_in), (self.ridge_u, -h_mid), (self.width, -h_out), (self.width, h_out), (self.ridge_u, h_mid), (0.0, h_in)])


POD = PodSpec()


def _pod_paint(spec: PodSpec, style: Style, body: np.ndarray) -> tuple[Callable, Callable]:
    """Cuts and paint for the pod body's walls: the red stripe along the top ridge, the hazard band on the outboard face, darker
    patches."""
    panel, patch = style.material("hull_panel"), style.material("hull_patch")
    lengths = [float(np.linalg.norm(body[(e + 1) % 6] - body[e])) for e in range(6)]
    low, high = spec.hazard

    def breaks(e: int, length: float) -> list[float]:
        ts = set(_cells(length, 3.6))
        if e == 3:
            ts.add(1.0 - spec.stripe_m / length)
        if e == 4:
            ts.add(spec.stripe_m / length)
        if e == 2:
            ts |= {low, high}
        return sorted(ts)

    def paint(e: int, i: int, j: int, t: float, w: float) -> Material:
        if (e == 3 and t > 1.0 - spec.stripe_m / lengths[3]) or (e == 4 and t < spec.stripe_m / lengths[4]):
            return style.material("stripe")
        if e == 2 and low < t < high:
            return style.material("hazard" if j % 2 == 0 else "hazard_dark")
        return patch if _hash01(e, i, j // 2) < 0.2 else panel

    return breaks, paint


def _open_skin(openings: Sequence[Opening], body: np.ndarray, ws: Sequence[float], breaks: Callable, paint: Callable) -> tuple[Callable, Callable]:
    """The pod body's cuts and paint with ``openings`` cut to their sides and left unpainted (so unbuilt). ``ws`` are the closed
    body's stations: the paint keeps to its cells, whatever cuts the openings add."""
    lengths = [float(np.linalg.norm(body[(e + 1) % 6] - body[e])) for e in range(6)]

    def cuts(e: int, length: float) -> list[float]:
        sides = [a / length for o in openings if o.edge == e for a in o.along]
        return _around(breaks(e, length), sides, OPENING_CELL_M / length)

    def cover(e: int, i: int, j: int, t: float, w: float) -> Material | None:
        at = t * lengths[e]
        hole = any(o.edge == e and o.along[0] < at < o.along[1] and o.w[0] < w < o.w[1] for o in openings)
        return None if hole else paint(e, i, int(np.searchsorted(ws, w)) - 1, t, w)

    return cuts, cover


@dataclass(frozen=True)
class Opening:
    """A rectangle left open in a pod body's skin: the wall it is in (an edge of the outline), its span along that edge (meters from the
    edge's start) and its span along the pod's length."""

    edge: int
    along: tuple[float, float]
    w: tuple[float, float]


OPENING_CELL_M = 0.5  # a cell line this near an opening's side is left out, so no sliver runs beside it


def _around(lines: Sequence[float], sides: Sequence[float], margin: float) -> list[float]:
    """``lines`` with an opening's ``sides`` among them and no other line (the ends aside) within ``margin`` of one."""
    kept = [v for k, v in enumerate(lines) if k in (0, len(lines) - 1) or all(abs(v - at) > margin for at in sides)]
    return sorted({*kept, *sides})


def transport_pod(style: Style, spec: PodSpec = POD, openings: Sequence[Opening] = ()) -> list[Piece]:
    """The standard cargo box with its recessed, ribbed ends, in the pod frame (see :class:`PodSpec`): one shape and one paint on every
    ship. The rail it hangs on is the ship's (:func:`pod_rail`). ``openings`` are left out of its skin (the turret pods' doors)."""
    outer = spec.outline()
    body = inset_convex_polygon(outer, spec.band_step)
    recess = inset_convex_polygon(outer, spec.frame)
    L, band, depth = spec.length, spec.band, spec.recess
    panel, dark, back = style.material("hull_panel"), style.material("hull_dark"), style.material("interior")
    breaks, paint = _pod_paint(spec, style, body)
    n_cells = max(2, round((L - 2.0 * band) / 1.8))
    ws = list(np.linspace(band, L - band, n_cells + 1))
    if openings:
        breaks, paint = _open_skin(openings, body, ws, breaks, paint)
        ws = sorted({*ws, *(w for o in openings for w in o.w)})
    shell = [
        walls(outer, [0.0, band], lambda *_: panel),
        walls(outer, [L - band, L], lambda *_: panel),
        walls(body, ws, paint, breaks),
        ring_face(outer, body, band, 1.0, panel),
        ring_face(outer, body, L - band, -1.0, panel),
        ring_face(outer, recess, 0.0, -1.0, dark),
        ring_face(outer, recess, L, 1.0, dark),
        walls(recess, [0.0, depth], lambda *_: dark, inward=True),
        walls(recess, [L - depth, L], lambda *_: dark, inward=True),
        polygon_face(recess, depth, -1.0, back),
        polygon_face(recess, L - depth, 1.0, back),
    ]
    solid = difference(
        union(prism_solid(outer, 0.0, band), prism_solid(body, band - 0.01, L - band + 0.01), prism_solid(outer, L - band, L)),
        prism_solid(recess, -1.0, depth),
        prism_solid(recess, L - depth, L + 1.0),
    )
    # Ladder ribs in each recess: uprights across it and one rib along its middle.
    u_lo, u_hi = float(recess[:, 0].min()), float(recess[:, 0].max())
    ribs, rib_solids = [], []
    for u in np.linspace(u_lo + 1.2, u_hi - 1.2, 7):
        v_lo, v_hi = _vertical_extent(recess, float(u))
        for w_mid in (0.5 * (0.25 + depth + 0.06), L - 0.5 * (0.25 + depth + 0.06)):
            size, centre = (0.5, v_hi - v_lo + 0.3, depth - 0.19), (float(u), 0.5 * (v_lo + v_hi), w_mid)
            ribs.append(box(size, dark, center=centre))
            rib_solids.append(box_solid(size, centre))
    for w_mid in (0.5 * (0.25 + depth + 0.06), L - 0.5 * (0.25 + depth + 0.06)):
        size, centre = (u_hi - u_lo + 0.3, 1.19, depth - 0.19), (0.5 * (u_lo + u_hi), 0.0, w_mid)
        ribs.append(box(size, dark, center=centre))
        rib_solids.append(box_solid(size, centre))
    hit = Collision("box", spec.middle, size=(spec.width, spec.height, L))
    pieces = [
        _piece("pod", Mesh.concatenate(shell), solid, mass_kg=spec.mass_kg, collision=[hit]),
        _piece("pod_ribs", Mesh.concatenate(ribs), union(*rib_solids), mass_kg=10_000.0),
    ]
    return [dataclasses.replace(p, box=BoxPlace(p.part, np.eye(3), np.zeros(3))) for p in pieces]


def pod_rail(style: Style, spec: PodSpec = POD) -> Piece:
    """The rail a cargo box hangs on along its inboard edge, a block at each end (pod frame): the ship's, left when the box goes."""
    hull = style.material("hull")
    (ru, rv), (w0, w1) = spec.rail_uv, spec.rail_w
    rod_profile = [(w0, 0.0), (w0, spec.rail_radius), (w1, spec.rail_radius), (w1, 0.0)]
    rod = lathe(rod_profile, 24, hull, creases={1, 2}).translated((ru, rv, 0.0))
    blocks = [box(spec.rail_block, hull, center=(*spec.rail_block_uv, w)) for w in spec.rail_block_w]
    rail_solid = union(
        lathe_solid(rod_profile[1:-1]).translated((ru, rv, 0.0)),
        *(box_solid(spec.rail_block, (*spec.rail_block_uv, w)) for w in spec.rail_block_w),
    )
    size = np.array([spec.rail_block[0], spec.rail_block[1], spec.rail_block_w[1] - spec.rail_block_w[0] + spec.rail_block[2]])
    hit = Collision("box", (*spec.rail_block_uv, 0.5 * sum(spec.rail_block_w)), size=size)
    return _piece("pod_rail", Mesh.concatenate([rod, *blocks]), rail_solid, mass_kg=40_000.0, collision=[hit])


def _vertical_extent(poly: np.ndarray, u: float) -> tuple[float, float]:
    """Where a vertical line at ``u`` enters and leaves a convex outline."""
    vs = []
    for e in range(len(poly)):
        a, b = poly[e], poly[(e + 1) % len(poly)]
        if (a[0] - u) * (b[0] - u) <= 0.0 and a[0] != b[0]:
            t = (u - a[0]) / (b[0] - a[0])
            vs.append(a[1] + t * (b[1] - a[1]))
    return min(vs), max(vs)


# --- the transport section's arms -----------------------------------------------------------------------------------------
ARM_PEDESTAL = ((12.8, 17.6), (ARM_Y[1] - 0.2, -2.3))  # x, y: the block on each arm the reference's front view shows


def cargo_arm(style: Style, z0: float, z1: float) -> list[Piece]:
    """One arm under a pod's middle (right side, section frame): a pedestal on it, a brace from the pedestal up to the
    cylinder's flank and a leg from the arm's root, as the reference's front view shows."""
    hull = style.material("hull")
    size = (ARM_X[1] - ARM_X[0], ARM_Y[1] - ARM_Y[0], z1 - z0)
    centre = (0.5 * sum(ARM_X), 0.5 * sum(ARM_Y), 0.5 * (z0 + z1))
    (px0, px1), (py0, py1) = ARM_PEDESTAL
    ped_size = (px1 - px0, py1 - py0, z1 - z0 - 1.6)
    ped_centre = (0.5 * (px0 + px1), 0.5 * (py0 + py1), centre[2])
    struts = []
    for zh in (z0 + 0.9, z1 - 0.9):
        struts.append(bar([(px0 + 0.3, py1 - 0.3, zh), (8.2, 2.6, zh)], (0.0, 0.0, 1.0), 0.8, 0.7, hull))
        struts.append(bar([(ARM_X[0] + 0.3, ARM_Y[1] - 0.2, zh), (8.5, 0.4, zh)], (0.0, 0.0, 1.0), 0.8, 0.7, hull))
    lo = np.array([8.2, ARM_Y[1] - 0.2, z0 + 0.5])
    hi = np.array([px0 + 0.6, 3.0, z1 - 0.5])
    hit = Collision("box", centre, size=size)
    brace_hit = Collision("box", 0.5 * (lo + hi), size=hi - lo, name="braces")
    return [
        _piece("arm", box(size, hull, center=centre), box_solid(size, centre), side=RIGHT, mass_kg=60_000.0, collision=[hit]),
        _piece("arm_pedestal", box(ped_size, hull, center=ped_centre), box_solid(ped_size, ped_centre), side=RIGHT, mass_kg=10_000.0,
               collision=[Collision("box", ped_centre, size=ped_size)]),
        _piece("arm_braces", Mesh.concatenate(struts), side=RIGHT, mass_kg=8_000.0, collision=[brace_hit]),
    ]


# --- tank section ---------------------------------------------------------------------------------------------------------
# The A-frames between each lower tank and the spine tank, traced off the tanker model's sections (section frame, right
# side): two stations near the section's ends, each a pedestal on the lower tank, a block on the spine tank's flank,
# two slanted plates 3.5 m apart between them and a joint block at their top.
TANK_BRACE_Z = (25.7, 74.2)  # section-local stations
TANK_BRACE_LENGTH = 5.0
TANK_PEDESTAL = ((11.0, 16.5), (-6.9, -4.3))  # x, y; its underside a saddle on the tank, which shows once the tank is off
TANK_SADDLE_SINK = 0.1  # how far the saddle reaches into the tank
TANK_BRACE_BLOCKS = (((14.1, 15.9), (-4.3, -2.6)), ((7.7, 9.8), (-1.8, 3.3)))  # on the pedestal; on the spine tank's flank
TANK_BRACE_PLATE = ((15.4, -3.6), (10.3, 3.0), 0.6, 0.3)  # from, to (x, y), in-plane width, thickness along z
TANK_BRACE_PLATE_DZ = 1.75  # the two plates either side of the station
TANK_BRACE_JOINT = ((9.5, 10.7), (2.2, 3.4))


def tank_seat() -> tuple[float, float]:
    """The point (x, y) a lower tank breaks away at: its skin in the middle of its saddles."""
    x = 0.5 * sum(TANK_PEDESTAL[0])
    return x, LOWER_TANK[1] + math.sqrt(CYLINDER_RADIUS**2 - (x - LOWER_TANK[0]) ** 2)


def tank_saddle(style: Style) -> Mesh:
    """The pedestal a lower tank hangs on, centred on its station: a block whose underside follows the tank's round."""
    hull = style.material("hull")
    (x0, x1), (_, top) = TANK_PEDESTAL
    xs = np.linspace(x0, x1, 7)
    under = LOWER_TANK[1] + np.sqrt((CYLINDER_RADIUS - TANK_SADDLE_SINK) ** 2 - (xs - LOWER_TANK[0]) ** 2)
    low = np.column_stack([xs, under])
    slices = [(np.array([a, b, (b[0], top), (a[0], top)]), hull) for a, b in zip(low[:-1], low[1:], strict=True)]
    outline = np.array([*low, (x1, top), (x0, top)])
    return prism(slices, [(outline, hull)], TANK_BRACE_LENGTH)


def tank_braces(style: Style) -> Mesh:
    """The A-frames at their two stations (section frame, right side), as the tanker model's sections show: the ship's arms, left when
    a tank goes."""
    hull = style.material("hull")
    meshes = []
    for z in TANK_BRACE_Z:
        meshes.append(tank_saddle(style).translated((0.0, 0.0, z)))
        for (x0, x1), (y0, y1) in TANK_BRACE_BLOCKS:
            meshes.append(box((x1 - x0, y1 - y0, TANK_BRACE_LENGTH), hull, center=(0.5 * (x0 + x1), 0.5 * (y0 + y1), z)))
        (ax, ay), (bx, by), w, t = TANK_BRACE_PLATE
        (jx0, jx1), (jy0, jy1) = TANK_BRACE_JOINT
        for dz in (-TANK_BRACE_PLATE_DZ, TANK_BRACE_PLATE_DZ):
            meshes.append(bar([(ax, ay, z + dz), (bx, by, z + dz)], (0.0, 0.0, 1.0), t, w, hull))
            meshes.append(box((jx1 - jx0, jy1 - jy0, 0.6), hull, center=(0.5 * (jx0 + jx1), 0.5 * (jy0 + jy1), z + dz)))
    return Mesh.concatenate(meshes)


def tank_brace_collision() -> list[Collision]:
    """One box round each A-frame of :func:`tank_braces` (section frame, right side)."""
    lo = np.array([TANK_BRACE_BLOCKS[1][0][0], TANK_PEDESTAL[1][0], -0.5 * TANK_BRACE_LENGTH])
    hi = np.array([TANK_PEDESTAL[0][1], TANK_BRACE_BLOCKS[1][1][1] + 0.1, 0.5 * TANK_BRACE_LENGTH])
    return [Collision("box", 0.5 * (lo + hi) + (0.0, 0.0, z), size=hi - lo, name=f"z{int(z)}") for z in TANK_BRACE_Z]


# --- junctions ------------------------------------------------------------------------------------------------------------
def transport_junction(style: Style, centre_z: float, dome_aft_z: float, dome_front_z: float) -> list[Piece]:
    """The Saturn 8 transport's hexagonal module (13.3 m across, 10.6 m long) on the axis, held by struts from the aft
    dome before it and the front dome after it."""
    width, height, length = 13.3 / math.cos(math.radians(30.0)), 13.3, 10.6
    module, solid = hex_module(width, height, length, style)
    z0 = centre_z - 0.5 * length
    hit = Collision("box", (0.0, 0.0, 0.5 * (dome_aft_z + dome_front_z)), size=(width, height, dome_front_z - dome_aft_z))
    pieces = [_piece("junction_module", module.translated((0.0, 0.0, z0)), solid.translated((0.0, 0.0, z0)), mass_kg=300_000.0,
                     collision=[hit])]
    hull = style.material("hull")
    struts = []
    for a in (math.radians(40.0), math.radians(-40.0)):
        u = np.array([math.cos(a), math.sin(a), 0.0])
        w_axis = (-math.sin(a), math.cos(a), 0.0)
        struts.append(bar([u * 5.0 + (0, 0, dome_aft_z - dome_surface_z(5.0) - 0.3), u * 3.6 + (0, 0, z0 + 0.4)], w_axis, 0.8, 0.8, hull))
        struts.append(bar([u * 3.6 + (0, 0, z0 + length - 0.4), u * 5.0 + (0, 0, dome_front_z + dome_surface_z(5.0) + 0.3)], w_axis, 0.8, 0.8, hull))
    pieces.append(_piece("junction_struts", Mesh.concatenate(struts), side=RIGHT, mass_kg=20_000.0))
    return pieces


def tanker_junction(style: Style, centre_z: float, dome_aft_z: float, dome_front_z: float) -> list[Piece]:
    """The Saturn 8 tanker's three hexagonal modules (18.3 x 16.8 x 19.1 m, two recessed panels a face), one on each
    tank's axis with a 9.0 m neck to the tank on either side, joined by plates."""
    width, height, length = 18.3, 16.8, 19.1
    z0 = centre_z - 0.5 * length
    module, solid = hex_module(width, height, length, style, recessed=True)
    neck_r = 4.5
    neck_profile_front = [(dome_aft_z - dome_surface_z(neck_r) - 0.4, neck_r), (z0 + 0.4, neck_r)]
    neck_profile_back = [(z0 + length - 0.4, neck_r), (dome_front_z + dome_surface_z(neck_r) + 0.4, neck_r)]
    hull, dark = style.material("hull"), style.material("hull_dark")
    necks, neck_solids = [], []
    for (za, r), (zb, _) in (neck_profile_front, neck_profile_back):
        profile = [(za, 0.0), (za, r), (zb, r), (zb, 0.0)]
        necks.append(lathe(profile, 40, dark, creases={1, 2}))
        neck_solids.append(lathe_solid(profile[1:-1]))
    pieces = []
    for name, (x, y), side in (("junction_spine", (0.0, 0.0), CENTRE), ("junction_low", LOWER_TANK, RIGHT)):
        hit = Collision("box", (x, y, centre_z), size=(width, height, length))
        mesh = Mesh.concatenate([module.translated((x, y, z0)), *(n.translated((x, y, 0.0)) for n in necks)])
        piece_solid = union(solid.translated((x, y, z0)), *(s.translated((x, y, 0.0)) for s in neck_solids))
        pieces.append(_piece(name, mesh, piece_solid, side=side, mass_kg=400_000.0, collision=[hit]))
    plate = bar([(5.0, -6.0, centre_z), (11.5, -8.0, centre_z)], (0.0, 0.0, 1.0), 12.0, 1.2, hull)
    pieces.append(_piece("junction_plate", plate, side=RIGHT, mass_kg=30_000.0))
    return pieces


# --- the Saturn 3's pod stack ---------------------------------------------------------------------------------------------
STACK_FRONT_Z = 64.24  # the pods' front faces (their inboard faces, turned forward)
STACK_EXHAUST_CLEARANCE = 1.5  # Q20: the slim engine's bell exit behind the pods' aft faces
SLIM_ENGINE_SCALE = 2.8 / COLLAR_RADIUS  # Q20: a 5.6 m collar in the 7.0 m gap between the lower pods
LOWER_POD_CENTRE = (25.015, -5.46)  # x of the pod's middle
TOP_POD_CENTRE = (0.0, 13.16)
CROSS_BEAM = ((56.4, 4.4, 1.6), (0.0, -6.9, 49.3))  # size, centre
POD_BLOCK = (6.3, 4.4, 13.4)
POD_BLOCK_Z = (51.0, 64.4)


def stack_pod_rotation() -> np.ndarray:
    """Turns the pod frame for the Saturn 3: its section points fore and aft (u along +z), its length runs across (w
    along -x)."""
    return np.array([[0.0, 0.0, -1.0], [0.0, 1.0, 0.0], [1.0, 0.0, 0.0]])


def stack_pod_origin(centre_x: float, centre_y: float) -> np.ndarray:
    """Where the turned pod frame's origin goes for a pod centred at ``centre_x`` across the ship."""
    return np.array([centre_x + 0.5 * POD.length, centre_y, STACK_FRONT_Z])


def stack_mounts(style: Style) -> list[Piece]:
    """The cross-beam behind the drum frame, a block on each pod's front face (with vent grilles) and the strut from
    the top drum to the top pod's block."""
    hull = style.material("hull")
    (size, centre) = CROSS_BEAM
    pieces = [_piece("cross_beam", box(size, hull, center=centre), box_solid(size, centre), mass_kg=80_000.0,
                     collision=[Collision("box", centre, size=size)])]
    zc = 0.5 * sum(POD_BLOCK_Z)
    for name, (x, y), side in (("pod_block_low", LOWER_POD_CENTRE, RIGHT), ("pod_block_top", TOP_POD_CENTRE, CENTRE)):
        centre_b = (x, y, zc)
        top = y + 0.5 * POD_BLOCK[1]
        grille = vent_grille(4.2, 9.0, 7, style, slat_height=0.35, slat_fill=0.5).translated((x, top, zc))
        grille_solid = box_solid((4.2, 0.45, 9.0), (x, top + 0.1, zc))
        pieces.append(_piece(name, box(POD_BLOCK, hull, center=centre_b), box_solid(POD_BLOCK, centre_b), side=side,
                             mass_kg=40_000.0, collision=[Collision("box", centre_b, size=POD_BLOCK)]))
        pieces.append(_piece(name.replace("block", "grille"), grille, grille_solid, side=side, mass_kg=2_000.0))
    link_size = (2.0, 2.0, POD_BLOCK_Z[0] - (centre[2] + 0.5 * size[2]) + 0.6)
    link_centre = (LOWER_POD_CENTRE[0], -6.4, 0.5 * (centre[2] + 0.5 * size[2] + POD_BLOCK_Z[0]))
    pieces.append(_piece("pod_block_link", box(link_size, hull, center=link_centre), box_solid(link_size, link_centre), side=RIGHT,
                         mass_kg=4_000.0))
    strut = bar([(0.0, TOP_DRUM[1] + 0.9, 47.5), (0.0, TOP_POD_CENTRE[1] - 1.6, 53.0)], (1.0, 0.0, 0.0), 1.4, 1.0, hull)
    pieces.append(_piece("pod_strut", strut, mass_kg=6_000.0))
    return pieces


# --- turret pads --------------------------------------------------------------------------------------------------------------
def turret_pad(position: Sequence[float], up: Sequence[float], depth: float, style: Style, radius: float = 1.6) -> tuple[Mesh, Solid]:
    """The mount a turret stands on: a short drum from ``depth`` inside the host to ``position``, its top dark."""
    hull, dark = style.material("hull"), style.material("hull_dark")
    profile = [(-depth, 0.0), (-depth, radius), (-0.15, radius), (0.0, radius - 0.15), (0.0, 0.0)]
    mesh = lathe(profile, 32, [hull, hull, hull, dark], creases={1, 2, 3})
    rotation = basis_from_z(up, x_hint=(1.0, 0.0, 0.0))
    solid = lathe_solid([(-depth, radius), (0.0, radius)])
    return mesh.transformed(rotation, position), solid.transformed(rotation, position)

