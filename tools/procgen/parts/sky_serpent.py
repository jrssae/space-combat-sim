"""Drazi Sky Serpent heavy fighter parts (docs/design-references.md, "Drazi Sky Serpent heavy fighter"; docs/assets-fighters.md,
"Sky Serpent").

Since T93 every part is a loft measured off the reference's own shells (``tools/refview/sky_serpent_measure.py`` writes
``sky_serpent_data.json``): at each station its floor and top and its left and right edges at fixed heights, so the flutes,
the strakes, the dorsal housing, the collars and the pods' domes keep the reference's sections, and its small fittings (the gun
boxes, rails, hatches, the cone's spikes) are boxes and bars over their measured extents. The egg-section stations below (T39)
still give the fuselage's and the pods' collision boxes.

The table samples every shell evenly, so the mesh is built from a lean subset of it (T94, ``lean``): the stations and ring points
the kept ones predict within ``LEAN_TOL_M`` are left out, while the burial tests and collision boxes keep the full table.

Authored frame of the reference: x to starboard, y up, z aft from the cone's tip (z = 0), metres, x and y on the reference's box
centre.
"""

from __future__ import annotations

import json
from collections.abc import Callable, Sequence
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
# The (u, v, along) world axes of a loft along each axis; "xf" a flat shell along x, read at levels along its chord.
LOFT_AXES = {"z": (0, 1, 2), "x": (2, 1, 0), "y": (0, 2, 1), "xf": (1, 2, 0)}
LEAN_TOL_M = 0.01  # how far a left-out station or ring point may lie from the surface the kept ones make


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
    """A measured loft's axis and its rings (``loft_rings``)."""
    return loft_rings(measured()["lofts"][name])


def loft_rings(loft: dict) -> tuple[int, list[np.ndarray]]:
    """One table loft's axis and its rings in the ship's frame, one a station: a round shell's from its centre's reach along fixed
    angles, the others' up the right edge and down the left."""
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


Hidden = Callable[[np.ndarray], np.ndarray]  # which of some points (m, 3) lie buried inside the other shells


def _nearest(p: np.ndarray, a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """The nearest point to each point on the segment a-b (broadcast over the leading axes)."""
    ab = b - a
    t = np.clip(((p - a) * ab).sum(-1) / np.maximum((ab * ab).sum(-1), 1e-18), 0.0, 1.0)
    return a + t[..., None] * ab


def _nearest_on_ring(p: np.ndarray, ring: np.ndarray) -> np.ndarray:
    """The nearest point to each point (m, 3) on a closed ring (n, 3)."""
    q = _nearest(p[:, None], ring[None], np.roll(ring, -1, axis=0)[None])
    return q[np.arange(len(p)), np.linalg.norm(q - p[:, None], axis=-1).argmin(axis=1)]


def _miss(p: np.ndarray, q: np.ndarray, tol: float, hidden: Hidden | None, hidden_p: np.ndarray | None = None) -> float:
    """The worst gap from the points ``p`` to their stand-ins ``q``, a gap past ``tol`` counting nothing where both lie buried
    (``hidden_p`` says which of ``p`` are, when known)."""
    gap = np.linalg.norm(p - q, axis=-1).reshape(-1)
    both = gap > tol
    if hidden is not None and both.any():
        p, q = p.reshape(-1, 3), q.reshape(-1, 3)
        if hidden_p is None:
            both[both] = hidden(p[both])
        else:
            both &= hidden_p.reshape(-1)
        both[both] = hidden(q[both])
        gap = np.where(both, 0.0, gap)
    return float(gap.max(initial=0.0))


def _greedy(count: int, ends: int, cost, tol: float, closed: bool) -> list[int]:
    """Indices left after dropping, cheapest first, every one whose neighbours stand in for it within ``tol``."""
    keep = list(range(count))
    known: dict[tuple[int, int], float] = {}

    def gap(a: int, b: int) -> float:
        if (a, b) not in known:
            known[(a, b)] = cost(a, b)
        return known[(a, b)]

    while len(keep) > ends:
        inner = range(len(keep)) if closed else range(1, len(keep) - 1)
        costs = [(gap(keep[i - 1], keep[(i + 1) % len(keep)]), i) for i in inner]
        worst, i = min(costs)
        if worst > tol:
            break
        keep.pop(i)
    return keep


def _lean_points(full: np.ndarray, tol: float, hid: np.ndarray, hidden: Hidden | None) -> list[int]:
    """The ring points to keep, the same at every station (a loft needs rings of one size): a point goes where the chord between
    its kept neighbours passes within ``tol`` of it at every station (a flat side needs only its corners)."""
    n = full.shape[1]

    def cost(a: int, b: int) -> float:
        between = [(a + k) % n for k in range(1, (b - a) % n)]
        p = full[:, between]
        return _miss(p, _nearest(p, full[:, a, None], full[:, b, None]), tol, hidden, hid[:, between])

    return _greedy(n, 4, cost, tol, closed=True)


def _lean_stations(full: np.ndarray, thin: np.ndarray, axis: int, tol: float, hid: np.ndarray, hidden: Hidden | None) -> list[int]:
    """The stations to keep: the ends, and every one the thinned stations either side of it cannot stand in for within ``tol`` of
    its full ring, both ways round (a straight run needs only its ends)."""
    t = full[:, 0, axis]

    def cost(a: int, b: int) -> float:
        worst = 0.0
        for m in range(a + 1, b):
            f = (t[m] - t[a]) / (t[b] - t[a])
            guess = (1.0 - f) * thin[a] + f * thin[b]
            out = _miss(full[m], _nearest_on_ring(full[m], guess), tol, hidden, hid[m])
            back = _miss(guess, _nearest_on_ring(guess, full[m]), tol, hidden)
            worst = max(worst, out, back)
        return worst

    return _greedy(len(full), 2, cost, tol, closed=False)


def lean(rings: Sequence[np.ndarray], axis: int, hidden: Hidden | None = None, tol: float | None = LEAN_TOL_M) -> list[np.ndarray]:
    """A loft's rings with what the rest stands in for left out (T94): an evenly sampled table spends most of its triangles on
    straight runs and flat sides. The lean surface stays within ``tol`` of every measured ring, except where both lie buried inside
    the other shells (``hidden``), which no one sees; the shell stays closed, so its sections still fill. No ``tol``: the full table."""
    if tol is None:
        return [np.asarray(r, dtype=float) for r in rings]
    full = np.stack([np.asarray(r, dtype=float) for r in rings])
    hid = np.zeros(full.shape[:2], dtype=bool) if hidden is None else hidden(full.reshape(-1, 3)).reshape(full.shape[:2])
    thin = full[:, _lean_points(full, tol, hid, hidden)]
    return list(thin[_lean_stations(full, thin, axis, tol, hid, hidden)])


def measured_solid(name: str) -> LoftSolid:
    """A measured shell's burial test, from its full table. It takes the sections as convex, so in a flute it calls a point outside:
    it errs towards keeping a sample, never burying a showing one."""
    axis, rings = measured_rings(name)
    others = [i for i in range(3) if i != axis]
    return LoftSolid(axis, tuple(float(r[0, axis]) for r in rings), tuple(r[:, others] for r in rings))


def measured_loft(name: str, material: Material, part: str, hidden: Hidden | None = None,
                  tol: float | None = LEAN_TOL_M) -> tuple[Part, list[np.ndarray]]:
    """A measured shell as a part, lofted through its lean rings (``lean``), and its full rings."""
    axis, rings = measured_rings(name)
    thin = lean(rings, axis, hidden, tol)
    return Part(part, outward(section_loft(thin, [material] * len(thin[0]), material, creases=[]))), rings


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
              floor: Material, sides: int = 16, open_front: bool = False) -> Mesh:
    """A pod's measured skin with its twin drive bores sunk into the tail: closed up to the bores' floor (which glows), then an open
    housing, the two bores' walls and the tail's end face round them. ``open_front``: no face on the front, where a gun's bore
    (``gun_mouth``) goes in."""
    z = np.array([float(r[0, 2]) for r in rings])
    k = int(np.searchsorted(z, bore_from))
    f = (bore_from - z[k - 1]) / (z[k] - z[k - 1])
    start = (1.0 - f) * rings[k - 1] + f * rings[k]
    fore = outward(section_loft([*rings[:k], start], [hull] * len(start), floor, creases=[]))
    if open_front:
        n = len(start)
        first_cap = 2 * n * k  # section_loft's faces: the tube's, then the front cap's n, then the back cap's
        index = np.arange(fore.face_count)
        fore = fore.face_subset((index < first_cap) | (index >= first_cap + n))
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


def gun_mouth(face: np.ndarray, axis: Sequence[float], bore_r: float, depth: float, hull: Material, wall: Material,
              floor: Material, sides: int = 16, reach: Callable[[np.ndarray], np.ndarray] | None = None) -> Mesh:
    """A gun's bore in a pod's front ``face`` (a ring at one z, round the gun's ``axis`` (x, y)): the face round the mouth, a dark
    barrel ``depth`` deep and its glowing floor. The face zips the bore's few points onto the ring's many, so it stays lean.
    ``reach``: a mouth that is not round, its radius at each angle in place of ``bore_r``."""
    c = np.asarray(axis, dtype=float)
    ring = np.asarray(face, dtype=float)
    z0 = float(ring[0, 2])
    phi = np.unwrap(np.arctan2(ring[:, 1] - c[1], ring[:, 0] - c[0]))
    if phi[-1] < phi[0]:
        ring, phi = ring[::-1], phi[::-1]
    psi = phi[0] + 2.0 * np.pi * np.arange(sides) / sides
    r = bore_r if reach is None else reach(psi)
    circle = lambda zz: np.column_stack([c[0] + r * np.cos(psi), c[1] + r * np.sin(psi), np.full(sides, zz)])  # noqa: E731
    mouth, m = circle(z0), len(ring)
    front, i, j = [], 0, 0
    while i < m or j < sides:  # walk both loops by angle, each step a triangle
        next_out = phi[i + 1] if i + 1 < m else phi[0] + 2.0 * np.pi
        if j < sides and (i == m or psi[j] + np.pi / sides < next_out):
            front.append([ring[i % m], mouth[j], mouth[(j + 1) % sides]])
            j += 1
        else:
            front.append([ring[i % m], mouth[j % sides], ring[(i + 1) % m]])
            i += 1
    front = np.array(front)
    n = np.cross(front[:, 1] - front[:, 0], front[:, 2] - front[:, 0])
    front[n[:, 2] > 0] = front[n[:, 2] > 0][:, ::-1]  # the face looks forward
    centre = np.array([*c, z0])
    tube = _band(mouth, circle(z0 + depth), centre, False)
    back = circle(z0 + depth)
    k = np.roll(np.arange(sides), -1)
    base = np.stack([np.repeat([[*c, z0 + depth]], sides, axis=0), back, back[k]], axis=1)
    n = np.cross(base[:, 1] - base[:, 0], base[:, 2] - base[:, 0])
    base[n[:, 2] > 0] = base[n[:, 2] > 0][:, ::-1]  # the floor looks out of the mouth
    return _soup([(front, hull, front[:, :, :2]), (tube, wall, round_uv(tube, centre)), (base, floor, base[:, :, :2])])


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


__all__ = ["DATA", "bored_pod", "EGG_POINTS", "EggStation", "egg_boxes", "egg_loft", "fittings", "gun_mouth", "Hidden", "LEAN_TOL_M", "lean", "loft_rings",
           "measured", "measured_loft", "measured_solid", "measured_rings", "ring_boxes", "shifted"]
