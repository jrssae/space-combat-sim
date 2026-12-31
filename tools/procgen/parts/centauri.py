"""Centauri Brezebel parts (docs/design-references.md, "Centauri Brezebel transport"; docs/assets-civilian.md,
"centauri_brezebel"): the lens hull's bow and arms with the main nozzles in their tips, and the Centauri turret. The
fairings, fins, dorsal fitting, engine bay and fittings are measured off the reference (``parts/brezebel.py``, M10-T97).

Authored frame of the design references: x to starboard, y up, z aft from the nose tip, metres, x and y centred on the
reference model's box. The hull is mirror-symmetric about its own centre plane ``CENTRE_Y`` (0.1 m below the box centre,
since only the upper fins carry lights). Right-hand parts are built for x > 0 and the asset mirrors them. Every shape is
our own geometry through the sizes measured off the reference views and sections: no reference geometry is copied.

Each part comes as a :class:`Piece`: the part, the solid that hides what other parts push into it, and its side.
"""

from __future__ import annotations

import math
from collections.abc import Sequence
from dataclasses import dataclass

import numpy as np

from ..core.geometry import Material, Mesh, lathe, rotation_x
from ..styles import Style
from . import Anchor, Collision, Part
from .narn import stations
from .propulsion import NozzleSpec, nozzle
from .solids import Solid, lathe_solid
from .starfury import section_loft
from .weapons import BarrelSpec, gun_barrel

CENTRE_Y = -0.105  # the hull's centre plane in the box-centred authored frame
CENTRE, RIGHT = "centre", "right"
_Z_TO_Y = rotation_x(-0.5 * math.pi)  # takes local +Z to +Y


@dataclass
class Piece:
    """A part with its burial volume (``None``: it hides nothing) and its side (centre line or right, mirrored)."""

    part: Part
    solid: Solid | None
    side: str


# --- helpers --------------------------------------------------------------------------------------------------------
def _without_caps(mesh: Mesh, rings: int, ring_points: int, keep_start: bool, keep_end: bool) -> Mesh:
    """A ``section_loft`` with its start or end cap dropped, where a neighbouring part closes the end."""
    tube = 2 * ring_points * (rings - 1)
    keep = np.zeros(mesh.face_count, dtype=bool)
    keep[:tube] = True
    keep[tube : tube + ring_points] = keep_start
    keep[tube + ring_points :] = keep_end
    return mesh.face_subset(keep)


def _fan(points: np.ndarray, material: Material, facing: Sequence[float]) -> Mesh:
    """A flat convex panel through ``points`` whose faces look along ``facing``."""
    p = np.asarray(points, dtype=float)
    verts = np.vstack([p, p.mean(axis=0, keepdims=True)])
    n = len(p)
    faces = np.array([[n, j, (j + 1) % n] for j in range(n)])
    normal = np.cross(verts[faces[0, 1]] - verts[n], verts[faces[0, 2]] - verts[n])
    if float(normal @ np.asarray(facing, dtype=float)) < 0.0:
        faces = faces[:, ::-1]
    return Mesh(verts, faces, np.zeros(n, dtype=np.int64), (material,))


def stretch_boxes(mesh: Mesh, cuts: Sequence[float], name: str) -> list[Collision]:
    """One box per z stretch, the boxes meeting at the cuts: hit volumes that follow a tapering part. Each box's width
    and height take in the sections just outside its stretch, so the part between two sections stays inside."""
    v = mesh.vertices
    zs = np.unique(v[:, 2])
    z_lo, z_hi = float(zs[0]), float(zs[-1])
    out = []
    for k, (z0, z1) in enumerate(zip(cuts[:-1], cuts[1:], strict=True)):
        a, b = max(z0, z_lo), min(z1, z_hi)
        if b <= a:
            continue
        below, above = zs[zs <= a + 1e-9], zs[zs >= b - 1e-9]
        sel = v[(v[:, 2] >= below[-1] - 1e-9) & (v[:, 2] <= above[0] + 1e-9)]
        lo, hi = sel.min(axis=0), sel.max(axis=0)
        lo[2], hi[2] = a, b
        out.append(Collision("box", 0.5 * (lo + hi), size=hi - lo, name=f"{name}{k}"))
    return out


# --- the lens hull --------------------------------------------------------------------------------------------------
@dataclass(frozen=True)
class LensSpec:
    """The hull's one law: every section of bow and arms is an ellipse about the centre line, half-width ``W(z)`` and
    half-height ``H(z)``. Ahead of ``plan_b`` both follow a quarter ellipse from the nose (the bow's round plan and
    side profile); behind it they taper straight to the arm tips. The arms are that ellipse outboard of ``inner_x``;
    their tips round off from ``tip_z[0]`` and end in a flat face at ``tip_z[1]`` that holds the main nozzle."""

    plan_a: float = 19.56  # the bow's half-width at its widest
    plan_b: float = 17.0  # where it is widest, from the nose
    height: float = 4.375  # half-height on the centre line there
    width_taper: float = 0.1402  # half-width lost per metre aft of plan_b
    height_taper: float = 0.0389
    nose_z: float = 0.02
    rear_z: float = 19.0  # the bow's rear face between the arms
    inner_x: float = 10.67  # the arms' inner walls
    bay_end_z: float = 25.4  # the inner walls are the engine bay's dark walls up to here
    tip_z: tuple[float, float] = (58.3, 59.4)
    tip_length: float = 1.7  # the rounding's reach (the reference's tip ends at z 60)
    tip_exponent: float = 2.5
    band_deg: float = 9.0  # the pale band either side of the bow's rim
    ring_points: int = 32  # 9 cm off the true ellipse at the bow's widest (M10-T97: thinned from 64)
    arm_points: int = 17
    arm_step_m: float = 6.0  # the arms taper straight, so their stations only break up long faces
    bow_rings: int = 18  # the round bow's stations, at equal steps of its plan's angle (M10-T97: thinned from 30)
    bow_mass_kg: float = 300_000.0
    arm_mass_kg: float = 110_000.0

    def half_width(self, z: np.ndarray | float) -> np.ndarray:
        z = np.asarray(z, dtype=float)
        u = np.clip((self.plan_b - z) / self.plan_b, 0.0, 1.0)
        return np.where(z < self.plan_b, self.plan_a * np.sqrt(1.0 - u * u), self.plan_a - self.width_taper * (z - self.plan_b))

    def half_height(self, z: np.ndarray | float) -> np.ndarray:
        z = np.asarray(z, dtype=float)
        u = np.clip((self.plan_b - z) / self.plan_b, 0.0, 1.0)
        return np.where(z < self.plan_b, self.height * np.sqrt(1.0 - u * u), self.height - self.height_taper * (z - self.plan_b))

    def rim_z(self, x: float) -> float:
        """Where the bow's rim, on the centre plane, is ``x`` out from the centre line."""
        return self.plan_b * (1.0 - math.sqrt(1.0 - (x / self.plan_a) ** 2))

    def tip_scale(self, z: np.ndarray | float) -> np.ndarray:
        """How far the arm's section has shrunk towards its inner edge at ``z``: 1 ahead of the tip."""
        t = np.clip((np.asarray(z, dtype=float) - self.tip_z[0]) / self.tip_length, 0.0, 1.0)
        n = self.tip_exponent
        return (1.0 - t**n) ** (1.0 / n)

    def top(self, x: np.ndarray | float, z: np.ndarray | float) -> np.ndarray:
        """The hull's top at ``(x, z)`` (bow or arm, before the tip rounding)."""
        w = self.half_width(z)
        return CENTRE_Y + self.half_height(z) * np.sqrt(np.clip(1.0 - (np.asarray(x) / w) ** 2, 0.0, None))

    def bow_ring(self, z: float) -> tuple[np.ndarray, list[bool]]:
        """The bow's section at ``z``: points counter-clockwise from the starboard rim, and per edge whether it is rim band."""
        b = math.radians(self.band_deg)
        uniform = list(np.linspace(0.0, 2.0 * math.pi, self.ring_points, endpoint=False))
        angles = sorted({round(a, 9) for a in uniform + [b, math.pi - b, math.pi + b, 2.0 * math.pi - b]})
        w, h = float(self.half_width(z)), float(self.half_height(z))
        ring = np.array([[w * math.cos(a), CENTRE_Y + h * math.sin(a), z] for a in angles])
        mids = [0.5 * (a0 + a1) for a0, a1 in zip(angles, angles[1:] + [2.0 * math.pi], strict=True)]
        band = [min(abs(math.sin(m)), 1.0) < math.sin(b) - 1e-9 for m in mids]
        return ring, band

    def arm_ring(self, z: float) -> np.ndarray:
        """The right arm's section at ``z``: the ellipse from the inner wall's foot round the rim to its top; the closing
        edge (the last) is the inner wall."""
        w, h = float(self.half_width(z)), float(self.half_height(z))
        edge = math.acos(min(self.inner_x / w, 1.0))
        a = np.linspace(-edge, edge, self.arm_points)
        x, y = w * np.cos(a), h * np.sin(a)
        x[[0, -1]] = self.inner_x
        s = float(self.tip_scale(z))
        return np.column_stack([self.inner_x + s * (x - self.inner_x), CENTRE_Y + s * y, np.full(len(a), z)])

    def bow_solid(self) -> Solid:
        def test(p: np.ndarray, margin: float) -> np.ndarray:
            z = p[:, 2]
            w, h = self.half_width(z), self.half_height(z)
            ok = (z > self.nose_z + margin) & (z < self.rear_z - margin) & (w > margin)
            q = np.clip(1.0 - (p[:, 0] / np.maximum(w, 1e-9)) ** 2, 0.0, None)
            return ok & (np.abs(p[:, 0]) < w - margin) & (np.abs(p[:, 1] - CENTRE_Y) < h * np.sqrt(q) - margin)

        a, h = self.plan_a, self.height
        return Solid(test, ((-a, CENTRE_Y - h, 0.0), (a, CENTRE_Y + h, self.rear_z)))

    def arm_solid(self) -> Solid:
        def test(p: np.ndarray, margin: float) -> np.ndarray:
            z = p[:, 2]
            s = np.maximum(self.tip_scale(z), 1e-6)
            w, h = self.half_width(z), self.half_height(z)
            x0 = self.inner_x + (p[:, 0] - self.inner_x) / s
            yr = (p[:, 1] - CENTRE_Y) / s
            q = np.clip(1.0 - (x0 / w) ** 2, 0.0, None)
            ok = (z > self.rear_z + margin) & (z < self.tip_z[1] - margin) & (p[:, 0] > self.inner_x + margin)
            return ok & (x0 < w - margin / s) & (np.abs(yr) < h * np.sqrt(q) - margin / s)

        w0, h0 = float(self.half_width(self.rear_z)), float(self.half_height(self.rear_z))
        return Solid(test, ((self.inner_x, CENTRE_Y - h0, self.rear_z), (w0, CENTRE_Y + h0, self.tip_z[1])))

    def bow_stations(self) -> list[float]:
        """Dense near the round nose (equal steps of the plan's angle), then on to the rear face."""
        phis = np.linspace(math.acos(1.0 - self.nose_z / self.plan_b), 0.5 * math.pi, self.bow_rings)
        front = [self.plan_b * (1.0 - math.cos(p)) for p in phis]
        front[0] = self.nose_z
        return front + list(np.linspace(self.plan_b, self.rear_z, 4)[1:])

    def arm_stations(self) -> list[float]:
        body = stations([self.rear_z, self.bay_end_z, self.tip_z[0]], self.arm_step_m)
        tip = list(np.linspace(self.tip_z[0], self.tip_z[1], 7)[1:])
        return body + tip


def bow(spec: LensSpec, style: Style) -> Piece:
    """The round bow from the nose to its rear face, the pale band round its rim; the rear face between the arms is
    the engine bay's dark back wall (the arms close the rest)."""
    hull, trim, dark = style.material("hull"), style.material("trim_light"), style.material("hull_dark")
    zs = spec.bow_stations()
    rings, band = zip(*(spec.bow_ring(z) for z in zs), strict=True)
    edges = [trim if b else hull for b in band[0]]
    creases = [j for j in range(len(edges)) if edges[j] != edges[j - 1]]
    shell = _without_caps(section_loft(list(rings), edges, hull, creases), len(zs), len(edges), True, False)
    # The back wall: the bow's last section between the two inner walls.
    w, h = float(spec.half_width(spec.rear_z)), float(spec.half_height(spec.rear_z))
    edge = math.acos(spec.inner_x / w)
    top = [(w * math.cos(a), h * math.sin(a)) for a in np.linspace(edge, math.pi - edge, 24)]
    wall = np.array([[x, CENTRE_Y + y, spec.rear_z] for x, y in top + [(-x, -y) for x, y in top]])
    mesh = Mesh.concatenate([shell, _fan(wall, dark, (0.0, 0.0, 1.0))])
    cuts = [0.0, *(min(zs, key=lambda z, c=c: abs(z - c)) for c in (4.0, 10.0)), spec.rear_z]  # on stations, so no box overshoots
    collision = stretch_boxes(shell, cuts, "s")
    return Piece(Part("bow", mesh, collision=collision, mass_kg=spec.bow_mass_kg), spec.bow_solid(), CENTRE)


@dataclass(frozen=True)
class TipNozzleSpec:
    """The main nozzle set into an arm's flat tip face, its exit on the reference's tip (z 60)."""

    x: float = 12.0  # the tip face's middle
    nozzle: NozzleSpec = NozzleSpec(throat_r=0.85, exit_r=1.2, length=0.6, wall=0.05, segments=32, mass_kg=3_000.0)


@dataclass(frozen=True)
class RetroSpec:
    """The retro on the fairing's axis, forward out of a small nozzle that stands on the bow's rim, where that line leaves the skin: its
    radius and the z of its mouth."""

    x: float = 14.6
    radius: float = 0.5
    mouth_z: float = 4.9


def arm(spec: LensSpec, tip: TipNozzleSpec, retro: RetroSpec, style: Style) -> list[Piece]:
    """The right arm with its tip nozzle. The arm's anchors: ``main`` (the nozzle's exit, aft) and ``retro``
    (on the bow's rim, forward)."""
    hull, dark = style.material("hull"), style.material("hull_dark")
    zs = spec.arm_stations()
    split = zs.index(spec.bay_end_z)
    n = spec.arm_points
    creases = [0, n - 1]
    pieces = []
    for k, (z_run, wall) in enumerate(((zs[: split + 1], dark), (zs[split:], hull))):
        rings = [spec.arm_ring(z) for z in z_run]
        edges = [hull] * (n - 1) + [wall]
        pieces.append(_without_caps(section_loft(rings, edges, hull, creases), len(rings), n, False, k == 1))
    shell = Mesh.concatenate(pieces)
    bell = nozzle(tip.nozzle, style).translated((tip.x, CENTRE_Y, spec.tip_z[1]))
    collision = stretch_boxes(Mesh.concatenate([shell, bell.mesh]), [spec.rear_z, 26.0, 34.0, 42.0, 50.0, 61.0], "s")
    anchors = {"main": bell.anchor("exit"), "retro": Anchor((retro.x, CENTRE_Y, spec.rim_z(retro.x)), (0.0, 0.0, -1.0))}
    arm_part = Part("arm_r", Mesh.concatenate([shell, bell.mesh]), anchors=anchors, collision=collision,
                    mass_kg=spec.arm_mass_kg + tip.nozzle.mass_kg)  # fmt: skip
    return [Piece(arm_part, spec.arm_solid(), RIGHT)]


# --- the turret -----------------------------------------------------------------------------------------------------
@dataclass(frozen=True)
class CentauriTurretSpec:
    """A teardrop pod lying fore and aft on a short stalk, twin barrels with gold collars. Turret frame: the pivot at
    the origin on the mount, +Y up, the barrels along -Z, their muzzles ``barrel_m`` ahead of the turning axis."""

    flange: tuple[float, float] = (0.75, 0.15)  # radius, height
    stalk: tuple[float, float] = (0.32, 0.8)  # radius, top
    pod_radius: float = 1.1  # 2.2 m across
    pod_nose: float = -1.2  # the round front's tip (z)
    pod_tail: float = 1.9  # the tapered back's point (z)
    pod_y: float = 1.75  # the pod's axis: the barrels' trunnion
    barrel: BarrelSpec = BarrelSpec(length=2.0, radius=0.09, base_radius=0.15, base_length=0.4, bore_radius=0.05,
                                    bore_depth=0.06, segments=14, mass_kg=0.0)  # fmt: skip
    barrel_x: float = 0.45
    barrel_m: float = 2.6
    collars: tuple[tuple[float, float, float], ...] = ((-1.28, -1.02, 0.2), (-2.42, -2.28, 0.14))  # z0, z1, radius
    mass_kg: float = 3_000.0

    def pod_profile(self, steps: int = 14) -> list[tuple[float, float]]:
        """The pod's outline ``(z, r)``: a round front to its widest, then a smooth taper to the tail's point."""
        r = self.pod_radius
        mid = self.pod_nose + r
        front = [(mid - r * math.cos(a), r * math.sin(a)) for a in np.linspace(0.0, 0.5 * math.pi, steps)]
        back = [(mid + (self.pod_tail - mid) * t, r * math.cos(0.5 * math.pi * t)) for t in np.linspace(0.0, 1.0, steps)[1:]]
        return [(float(z), float(max(rr, 0.0))) for z, rr in front + back]

    def solids(self) -> list[Solid]:
        fr, fh = self.flange
        sr, st = self.stalk
        pod = [(z, r) for z, r in self.pod_profile() if r > 0.0]
        return [
            lathe_solid([(0.0, fr), (fh, fr)]).transformed(_Z_TO_Y),
            lathe_solid([(0.0, sr), (st, sr)]).transformed(_Z_TO_Y),
            lathe_solid(pod).translated((0.0, self.pod_y, 0.0)),
        ]


def centauri_turret(spec: CentauriTurretSpec, style: Style) -> Part:
    """The turret model in its own frame. Anchors: ``pivot`` (up), ``trunnion`` (where the barrels elevate, on the
    turning axis), ``muzzle_l`` and ``muzzle_r`` (forward)."""
    hull, dark, gold = style.material("hull"), style.material("hull_dark"), style.material("stripe")
    fr, fh = spec.flange
    sr, st = spec.stalk
    flange = lathe([(0.0, 0.0), (0.0, fr), (fh, fr), (fh, 0.0)], 32, dark, creases={1, 2}).transformed(_Z_TO_Y)
    stalk = lathe([(0.0, sr), (st, sr)], 24, hull).transformed(_Z_TO_Y)
    pod = lathe(spec.pod_profile(), 36, hull).translated((0.0, spec.pod_y, 0.0))
    mount_z = spec.barrel.length - spec.barrel_m
    anchors = {"pivot": Anchor((0.0, 0.0, 0.0), (0.0, 1.0, 0.0)), "trunnion": Anchor((0.0, spec.pod_y, 0.0))}
    meshes = [flange, stalk, pod]
    for name, x in (("muzzle_r", spec.barrel_x), ("muzzle_l", -spec.barrel_x)):
        b = gun_barrel(spec.barrel, style).translated((x, spec.pod_y, mount_z))
        meshes.append(b.mesh)
        anchors[name] = b.anchor("muzzle")
        for z0, z1, r in spec.collars:
            collar = lathe([(z0, 0.0), (z0, r), (z1, r), (z1, 0.0)], 14, gold, creases={1, 2})
            meshes.append(collar.translated((x, spec.pod_y, 0.0)))
    return Part("turret", Mesh.concatenate(meshes), anchors=anchors, mass_kg=spec.mass_kg)


__all__ = [
    "BaySpec",
    "CENTRE",
    "CENTRE_Y",
    "CentauriTurretSpec",
    "DorsalSpec",
    "FairingSpec",
    "FinSpec",
    "LensSpec",
    "Piece",
    "RIGHT",
    "RailSpec",
    "RetroSpec",
    "TipNozzleSpec",
    "arm",
    "bow",
    "centauri_turret",
    "dorsal_fitting",
    "engine_bay",
    "fairing",
    "stretch_boxes",
    "tip_fin",
]
