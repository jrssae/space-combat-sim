"""Drazi Sky Serpent heavy fighter parts (docs/design-references.md, "Drazi Sky Serpent heavy fighter"; docs/assets-fighters.md,
"Sky Serpent").

Since T93 every part is a loft measured off the reference's own shells (``tools/refview/sky_serpent_measure.py`` writes
``sky_serpent_data.json``): at each station its floor and top and its left and right edges at fixed heights, so the flutes,
the strakes, the dorsal housing, the collars and the pods' domes keep the reference's sections, and its small fittings (the gun
boxes, rails, hatches, the cone's spikes) are boxes and bars over their measured extents. The egg-section stations below (T39)
still give the fuselage's and the pods' collision boxes.

Authored frame of the reference: x to starboard, y up, z aft from the cone's tip (z = 0), metres, x and y on the reference's box
centre.
"""

from __future__ import annotations

import json
from collections.abc import Sequence
from dataclasses import dataclass
from functools import cache
from pathlib import Path

import numpy as np

from ..core.geometry import Material, Mesh
from . import Collision, Part
from .ea_omega_loft import piece_triangles
from .frazi import fitted_box, outward
from .narn import LoftSolid
from .starfury import section_loft

EGG_POINTS = 24
DATA = Path(__file__).with_name("sky_serpent_data.json")
LOFT_AXES = {"z": (0, 1, 2), "x": (2, 1, 0), "y": (0, 2, 1)}  # the (u, v, along) world axes of a loft along each axis


@dataclass(frozen=True)
class EggStation:
    """One section at ``z``: ``half_w`` either side of the centre line, from ``y_lo`` to ``y_hi``, widest at ``y_w``; ``power`` the
    superellipse's exponent (1 a diamond, 2 an ellipse, higher squarer)."""

    z: float
    half_w: float
    y_lo: float
    y_hi: float
    y_w: float
    power: float = 2.0

    def ring(self, x0: float = 0.0, points: int = EGG_POINTS) -> np.ndarray:
        t = 2.0 * np.pi * (np.arange(points) + 0.5) / points
        c, s = np.cos(t), np.sin(t)
        k = 2.0 / self.power
        x = x0 + self.half_w * np.sign(c) * np.abs(c) ** k
        up, down = max(self.y_hi - self.y_w, 1e-3), max(self.y_w - self.y_lo, 1e-3)
        y = self.y_w + np.where(s >= 0.0, up, down) * np.sign(s) * np.abs(s) ** k
        return np.column_stack([x, y, np.full(points, self.z)])


def shifted(rows: Sequence[EggStation], dz: float = 0.0, dy: float = 0.0) -> tuple[EggStation, ...]:
    """The same sections moved along z and up (one pod table, three pods)."""
    return tuple(EggStation(s.z + dz, s.half_w, s.y_lo + dy, s.y_hi + dy, s.y_w + dy, s.power) for s in rows)


def egg_loft(rows: Sequence[EggStation], material: Material, name: str, x0: float = 0.0) -> tuple[Part, LoftSolid]:
    """A smooth body through the sections and its burial test."""
    rings = [s.ring(x0) for s in rows]
    mesh = outward(section_loft(rings, [material] * EGG_POINTS, material, creases=[]))
    return Part(name, mesh), LoftSolid(2, tuple(s.z for s in rows), tuple(r[:, :2] for r in rings))


def egg_boxes(rows: Sequence[EggStation], runs: Sequence[tuple[int, int]], name: str, x0: float = 0.0) -> list[Collision]:
    """Collision boxes round a loft, one a run of sections."""
    rings = [s.ring(x0) for s in rows]
    return [fitted_box(np.concatenate(rings[a : b + 1]), f"{name}_{k}" if name else str(k)) for k, (a, b) in enumerate(runs)]


@cache
def measured() -> dict:
    """The measured lofts and fittings."""
    return json.loads(DATA.read_text(encoding="utf-8"))


def measured_rings(name: str) -> tuple[int, list[np.ndarray]]:
    """A measured loft's axis and its rings in the ship's frame, one a station: a round shell's from its centre's reach along fixed
    angles, the others' up the right edge and down the left."""
    loft = measured()["lofts"][name]
    u, v, w = LOFT_AXES[loft["axis"]]
    rings = []
    for t, *rest in loft["stations"]:
        if loft["kind"] == "polar":
            cu, cv, reach = rest
            r = np.asarray(reach, dtype=float)
            a = 2.0 * np.pi * np.arange(len(r)) / len(r)
            across, up = cu + r * np.cos(a), cv + r * np.sin(a)
        else:
            lo, hi, left, right = rest
            levels = np.linspace(lo, hi, len(left))
            across, up = np.concatenate([right, left[::-1]]), np.concatenate([levels, levels[::-1]])
        ring = np.empty((len(across), 3))
        ring[:, u], ring[:, v], ring[:, w] = across, up, t
        rings.append(ring)
    return w, rings


def measured_loft(name: str, material: Material, part: str, dz: Sequence[float] = (0.0, 0.0, 0.0)) -> tuple[Part, LoftSolid, list[np.ndarray]]:
    """A measured shell as a part, moved by ``dz``, its burial test and its rings. The test takes its sections as convex, so in a
    flute it calls a point outside: it errs towards keeping a sample, never burying a showing one."""
    axis, rings = measured_rings(name)
    rings = [r + np.asarray(dz, dtype=float) for r in rings]
    mesh = outward(section_loft(rings, [material] * len(rings[0]), material, creases=[]))
    others = [i for i in range(3) if i != axis]
    solid = LoftSolid(axis, tuple(float(r[0, axis]) for r in rings), tuple(r[:, others] for r in rings))
    return Part(part, mesh), solid, rings


def flat_uv(tris: np.ndarray) -> np.ndarray:
    """UVs in metres for a small piece: its corners projected onto its two longest sides (one chart; the faces may share texels)."""
    span = np.ptp(tris.reshape(-1, 3), axis=0)
    a, b = np.argsort(span)[::-1][:2]
    return tris[:, :, [a, b]]


def round_uv(tris: np.ndarray, centre: np.ndarray) -> np.ndarray:
    """UVs in metres for a skin round the z axis through ``centre``: unrolled round it, along z."""
    d = tris[:, :, :2] - centre[:2]
    r = float(np.linalg.norm(d, axis=2).mean())
    ang = np.unwrap(np.arctan2(d[:, :, 1], d[:, :, 0]), axis=1)
    return np.stack([ang * r, tris[:, :, 2]], axis=2)


def _soup(pieces: Sequence[tuple[np.ndarray, Material, np.ndarray]]) -> Mesh:
    """Triangles (n, 3, 3), each batch in its material and one atlas chart with its UVs (metres), as one mesh."""
    pieces = [(np.asarray(t, dtype=float).reshape(-1, 3, 3), m, uv) for t, m, uv in pieces if len(t)]
    tris = np.concatenate([t for t, _, _ in pieces])
    materials = tuple(dict.fromkeys(m for _, m, _ in pieces))
    index = np.concatenate([np.full(len(t), materials.index(m)) for t, m, _ in pieces])
    chart = np.concatenate([np.full(len(t), k) for k, (t, _, _) in enumerate(pieces)])
    uv = np.concatenate([u for _, _, u in pieces])
    return Mesh(tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), index, materials, chart, uv)


def _band(a: np.ndarray, b: np.ndarray, centre: np.ndarray, outward_: bool) -> np.ndarray:
    """The strip between two rings of equal size, its faces turned away from (or towards) the axis through ``centre``."""
    j = np.roll(np.arange(len(a)), -1)
    tris = np.concatenate([np.stack([a, a[j], b[j]], 1), np.stack([a, b[j], b], 1)])
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    mid = tris.mean(axis=1)
    away = mid[:, :2] - centre[:2]
    flip = ((n[:, :2] * away).sum(1) < 0) == outward_
    tris[flip] = tris[flip][:, ::-1]
    return tris


def _reach(poly: np.ndarray, c: np.ndarray, angles: np.ndarray) -> np.ndarray:
    """How far each ray from ``c`` runs to the closed 2D polygon (the nearest crossing)."""
    a, e = poly, np.roll(poly, -1, axis=0) - poly
    out = np.empty(len(angles))
    for k, ang in enumerate(angles):
        d = np.array([np.cos(ang), np.sin(ang)])
        den = d[0] * e[:, 1] - d[1] * e[:, 0]
        with np.errstate(divide="ignore", invalid="ignore"):
            t = ((a[:, 0] - c[0]) * e[:, 1] - (a[:, 1] - c[1]) * e[:, 0]) / den
            u = ((a[:, 0] - c[0]) * d[1] - (a[:, 1] - c[1]) * d[0]) / den
        ok = (np.abs(den) > 1e-12) & (u >= 0) & (u <= 1) & (t > 1e-9)
        out[k] = t[ok].min() if ok.any() else 0.0
    return out


def bored_pod(rings: Sequence[np.ndarray], bore_dx: float, bore_r: float, bore_from: float, hull: Material, wall: Material,
              floor: Material, sides: int = 16) -> Mesh:
    """A pod's measured skin with its twin drive bores sunk into the tail: closed up to the bores' floor (which glows), then an open
    housing, the two bores' walls and the tail's end face round them."""
    z = np.array([float(r[0, 2]) for r in rings])
    k = int(np.searchsorted(z, bore_from))
    f = (bore_from - z[k - 1]) / (z[k] - z[k - 1])
    start = (1.0 - f) * rings[k - 1] + f * rings[k]
    fore = outward(section_loft([*rings[:k], start], [hull] * len(start), floor, creases=[]))
    housing = [start, *rings[k:]]
    centre = housing[-1].mean(axis=0)
    shell = np.concatenate([_band(a, b, centre, True) for a, b in zip(housing[:-1], housing[1:], strict=True)])
    tail = float(housing[-1][0, 2])
    ang = 2.0 * np.pi * np.arange(sides) / sides
    walls, faces = [], []
    last = housing[-1][:, :2]
    for side in (-1.0, 1.0):
        c = np.array([centre[0] + side * bore_dx, centre[1]])
        circle = lambda zz: np.column_stack([c[0] + bore_r * np.cos(ang), c[1] + bore_r * np.sin(ang), np.full(sides, zz)])  # noqa: E731
        walls.append(_band(circle(bore_from), circle(tail), np.array([*c, 0.0]), False))
        half = last[(last[:, 0] - centre[0]) * side >= 0.0]  # this bore's half of the end face, closed along the centre line
        half = half[np.argsort(np.arctan2(half[:, 1] - c[1], half[:, 0] - c[0]))]
        reach = np.maximum(_reach(half, c, ang), bore_r + 0.01)
        outer = np.column_stack([c[0] + reach * np.cos(ang), c[1] + reach * np.sin(ang), np.full(sides, tail)])
        face = _band(circle(tail), outer, np.array([*c, 0.0]), True)
        n = np.cross(face[:, 1] - face[:, 0], face[:, 2] - face[:, 0])
        face[n[:, 2] < 0] = face[n[:, 2] < 0][:, ::-1]  # the end face looks aft
        faces.append(face)
    pieces = [(shell, hull, round_uv(shell, centre)), *[(w, wall, round_uv(w, w.reshape(-1, 3).mean(0))) for w in walls],
              *[(f, hull, f[:, :, :2]) for f in faces]]
    return Mesh.concatenate([fore, _soup(pieces)])


def ring_boxes(rings: Sequence[np.ndarray], cuts: Sequence[float], name: str) -> list[Collision]:
    """Collision boxes round a lofted z-shell, one a run of its stations between ``cuts`` (z)."""
    z = np.array([float(r[0, 2]) for r in rings])
    edges = [z[0] - 1.0, *cuts, z[-1] + 1.0]
    out = []
    for k, (a, b) in enumerate(zip(edges[:-1], edges[1:], strict=True)):
        run = [r for r, zz in zip(rings, z, strict=True) if a <= zz <= b]
        if run:
            out.append(fitted_box(np.concatenate(run), f"{name}_{k}" if name else str(k)))
    return out


def fittings(material: Material, boxes: Sequence[Sequence[float]], name: str) -> Part:
    """Small fittings as one part: a box over each measured extent, a bar where the fitting is round."""
    each = [piece_triangles(b[0:3], b[3:6], int(b[6])) for b in boxes]
    return Part(name, _soup([(t, material, flat_uv(t)) for t in each]))


__all__ = ["DATA", "bored_pod", "EGG_POINTS", "EggStation", "egg_boxes", "egg_loft", "fittings", "measured", "measured_loft", "measured_rings",
           "ring_boxes", "shifted"]
