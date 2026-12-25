"""A cockpit canopy of broad flat panes in raised, bevelled frames round a low nose cap (the Starfury's, after its reference
model; docs/third-party.md). ``parts/wedge_fuselage.py`` puts it ahead of a fuselage's first station.

It is authored as lines on the right-hand side, from the middle of the top round to the middle of the bottom, each running from
the cap back to the cabin. Two neighbouring lines bound one flat face: the narrow ones between are the frame bars' bevels, the
wide ones carry the panes."""

from __future__ import annotations

import math
from collections.abc import Callable
from dataclasses import dataclass
from itertools import pairwise

import numpy as np

from ..core.geometry import Material, Mesh, box, inset_convex_polygon, lathe, unit
from ..styles import Style

Point = tuple[float, float, float]
AddFace = Callable[[np.ndarray, Material, np.ndarray], None]  # a convex polygon, its material, the way it faces


@dataclass(frozen=True)
class CanopyLine:
    """One line of the frame on the right-hand side: where it leaves the cap, where it ends, and which corner of the collar behind
    it runs into. ``pane``: the face between this line and the next carries a pane."""

    cap: Point
    aft: Point
    collar: int
    pane: bool = False


@dataclass(frozen=True)
class FramedCanopySpec:
    """``lines`` as the module describes; the first and the last also bound the middle panes, above (``top_pane``) and below.
    ``crown`` is the nose cap's flat front, a half ring from the top to the bottom. ``collar`` is the bevel behind the frame, the
    same eight corners, keel centre to top centre, as the right half of a fuselage station: the cabin's sides join the two."""

    lines: tuple[CanopyLine, ...]
    crown: tuple[Point, ...]
    collar: tuple[Point, ...]
    pane_margin: float = 0.045  # the frame's width round a pane
    pane_depth: float = 0.06  # how deep a pane sits in it
    pane_corner: float = 0.03  # how much of each of a pane's corners is cut
    hinge: tuple[float, float, float] | None = None  # (y, z, half width) of the hinge row along the top edge

    def __post_init__(self) -> None:
        if len(self.collar) != 8 or self.collar[0][0] != 0.0 or self.collar[-1][0] != 0.0:
            raise ValueError("the collar runs from the keel's centre to the top's in eight corners")
        if any(b.collar > a.collar for a, b in pairwise(self.lines)):
            raise ValueError("the lines run from the top down to the keel")

    @property
    def nose_z(self) -> float:
        return min(p[2] for p in (*self.crown, *(line.cap for line in self.lines)))

    @property
    def centre(self) -> np.ndarray:
        """A point well inside, which every face looks away from."""
        ends = np.array([line.aft for line in self.lines])
        return np.array([0.0, 0.5 * (ends[:, 1].min() + ends[:, 1].max()), ends[:, 2].max()])


def _mirror(points: np.ndarray) -> np.ndarray:
    return points * np.array([-1.0, 1.0, 1.0])


def _panel(a: CanopyLine, b: CanopyLine) -> np.ndarray:
    """The face between two lines, without the corner two lines may share."""
    corners = [np.array(p, dtype=float) for p in (a.cap, a.aft, b.aft, b.cap)]
    return np.array([p for k, p in enumerate(corners) if np.linalg.norm(p - corners[k - 1]) > 1e-9])


def panels(spec: FramedCanopySpec) -> list[tuple[np.ndarray, bool]]:
    """Every face between lines, both sides, and whether it carries a pane: the top one, each side's, the bottom one."""
    first, last = spec.lines[0], spec.lines[-1]
    middle = [np.array([line.cap, line.aft, _mirror(np.array(line.aft)), _mirror(np.array(line.cap))], dtype=float) for line in (first, last)]
    out = [(middle[0], True)]
    for a, b in pairwise(spec.lines):
        face = _panel(a, b)
        out += [(face, a.pane), (_mirror(face), a.pane)]
    return [*out, (middle[1], True)]


def _basis(face: np.ndarray, centre: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Two axes in a face's plane and its normal, looking away from ``centre``: right-handed, so a ring keeps its sense."""
    normal = unit(np.cross(face[1] - face[0], face[2] - face[0]))
    if float(normal @ (face.mean(axis=0) - centre)) < 0.0:
        normal = -normal
    u = unit(face[1] - face[0])
    return u, np.cross(normal, u), normal


def _cut_corners(ring: np.ndarray, cut: float) -> np.ndarray:
    out = []
    for k, corner in enumerate(ring):
        for other in (ring[k - 1], ring[(k + 1) % len(ring)]):
            edge = other - corner
            out.append(corner + edge * min(cut / float(np.linalg.norm(edge)), 0.3))
    return np.array(out)


def pane_ring(spec: FramedCanopySpec, face: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """A pane's outline on its frame's face, the pane itself, sunk into it, and the face's corners in the outline's order: two
    of the outline's points stand at each."""
    u, v, normal = _basis(face, spec.centre)
    flat = np.column_stack([(face - face[0]) @ u, (face - face[0]) @ v])
    ahead = np.roll(flat, -1, axis=0)
    corners = face
    if float(np.sum(flat[:, 0] * ahead[:, 1] - flat[:, 1] * ahead[:, 0])) < 0.0:
        flat, corners = flat[::-1], face[::-1]
    ring = _cut_corners(inset_convex_polygon(flat, spec.pane_margin), spec.pane_corner)
    lip = face[0] + ring[:, :1] * u + ring[:, 1:] * v
    return lip, lip - spec.pane_depth * normal, corners


def _wall(add: AddFace, front: np.ndarray, back: np.ndarray, material: Material, away_from: np.ndarray, closed: bool) -> None:
    """The strip between two matching lines of points, facing away from ``away_from``, in triangles (a strip may twist)."""
    n = len(front)
    for j in range(n if closed else n - 1):
        k = (j + 1) % n
        for tri in ((front[j], front[k], back[k]), (front[j], back[k], back[j])):
            t = np.array(tri)
            if np.linalg.norm(np.cross(t[1] - t[0], t[2] - t[0])) > 1e-9:
                add(t, material, t.mean(axis=0) - away_from)


def _hinge_row(spec: FramedCanopySpec, style: Style) -> Mesh:
    """The canopy's hinge along its top edge: a rod in two collars between two ribbed blocks."""
    y, z, half = spec.hinge
    metal, dark = style.material("canopy_frame"), style.material("canopy_shell")
    rod = lathe([(-0.52 * half, 0.0), (-0.52 * half, 0.022), (0.52 * half, 0.022), (0.52 * half, 0.0)], 10, metal, creases={1, 2})
    turned = np.array([[0.0, 0.0, 1.0], [0.0, 1.0, 0.0], [-1.0, 0.0, 0.0]])
    meshes = [rod.transformed(turned, [0.0, y, z])]
    for side in (1.0, -1.0):
        meshes.append(box((0.05, 0.075, 0.06), metal, center=(side * 0.3 * half, y, z)))
        meshes.append(box((0.34 * half, 0.05, 0.05), dark, center=(side * 0.76 * half, y, z)))
        meshes += [box((0.014, 0.08, 0.07), metal, center=(side * half * x, y, z)) for x in np.linspace(0.62, 0.9, 5)]
    return Mesh.concatenate(meshes)


def build(spec: FramedCanopySpec, cabin: np.ndarray, style: Style, add: AddFace) -> list[Mesh]:
    """Adds the canopy's faces: cap, bars and panes, the collar behind them and the cabin's sides back to ``cabin`` (the fuselage's
    first station, the right half's eight corners, keel centre to top centre). Returns the pieces that are solids of their own."""
    glass, frame, shell = style.material("canopy_glass"), style.material("canopy_frame"), style.material("canopy_shell")
    centre = spec.centre
    for face, pane in panels(spec):
        _, _, normal = _basis(face, centre)
        if not pane:
            add(face, frame, normal)
            continue
        lip, sunk, outer = pane_ring(spec, face)
        middle = lip.mean(axis=0)
        # The frame's flat: from each of the pane's edges out to the face's own edge or corner.
        for j in range(len(lip)):
            k = (j + 1) % len(lip)
            corners = [lip[j], lip[k], outer[k // 2]] + ([outer[j // 2]] if j // 2 != k // 2 else [])
            add(np.array(corners), frame, normal)
            add(np.array([lip[j], lip[k], sunk[k], sunk[j]]), frame, middle - 0.5 * (lip[j] + lip[k]))
        add(sunk, glass, normal)
    # The nose cap: its slanted ring and its flat front.
    ring = np.array([line.cap for line in spec.lines], dtype=float)
    ring = ring[[0, *(k for k in range(1, len(ring)) if np.linalg.norm(ring[k] - ring[k - 1]) > 1e-9)]]
    crown = np.array(spec.crown, dtype=float)
    for flip in (lambda p: p, _mirror):
        _zip(add, flip(ring), flip(crown), frame, centre)
    for a, b in ((ring[0], crown[0]), (ring[-1], crown[-1])):
        add(np.array([a, b, _mirror(b), _mirror(a)]), frame, 0.5 * (a + b) * [0.0, 1.0, 1.0] - centre)
    for a, b in pairwise(crown):
        add(np.array([a, b, _mirror(b), _mirror(a)]), frame, np.array([0.0, 0.0, -1.0]))
    # The collar's bevel behind the bars, then the cabin's sides.
    collar = np.array(spec.collar, dtype=float)
    inner = centre + np.array([0.0, 0.0, 0.4])
    ends = np.array([line.aft for line in spec.lines], dtype=float)
    for flip in (lambda p: p, _mirror):
        for k, (a, b) in enumerate(pairwise(spec.lines)):
            _wall(add, flip(ends[k:k + 2]), flip(collar[[a.collar, b.collar]]), frame, inner, closed=False)
        _wall(add, flip(collar), flip(cabin), shell, np.array([0.0, inner[1], 0.5 * (collar[0, 2] + cabin[0, 2])]), closed=False)
    for end, corner in ((ends[0], collar[spec.lines[0].collar]), (ends[-1], collar[spec.lines[-1].collar])):
        add(np.array([end, corner, _mirror(corner), _mirror(end)]), frame, 0.5 * (end + corner) * [0.0, 1.0, 1.0] - inner)
    return [] if spec.hinge is None else [_hinge_row(spec, style)]


def _zip(add: AddFace, outer: np.ndarray, inner: np.ndarray, material: Material, centre: np.ndarray) -> None:
    """The band between two half rings with different numbers of points: each step goes to the nearer next one."""
    i = j = 0
    while i < len(outer) - 1 or j < len(inner) - 1:
        step_outer = j == len(inner) - 1 or (
            i < len(outer) - 1 and np.linalg.norm(outer[i + 1] - inner[j]) <= np.linalg.norm(inner[j + 1] - outer[i]))
        nxt = outer[i + 1] if step_outer else inner[j + 1]
        tri = np.array([outer[i], inner[j], nxt])
        add(tri, material, tri.mean(axis=0) - centre)
        i, j = (i + 1, j) if step_outer else (i, j + 1)


def contains(spec: FramedCanopySpec, cabin: np.ndarray, points: np.ndarray, margin: float = 0.0) -> np.ndarray:
    """True for points at least ``margin`` inside the canopy and the cabin's sides behind it: behind every flat of the frame and
    the cap, and within the sides between the collar and ``cabin``."""
    p = np.asarray(points, dtype=float).reshape(-1, 3)
    inside = p[:, 2] <= float(cabin[0, 2])
    inside &= p[:, 2] >= spec.nose_z + margin
    for face, pane in panels(spec):
        if pane:
            _, _, normal = _basis(face, spec.centre)
            inside &= (p - face[0]) @ normal < -margin
    return inside & _within(np.array(spec.collar, dtype=float), cabin, p, margin)


def _within(collar: np.ndarray, cabin: np.ndarray, p: np.ndarray, margin: float) -> np.ndarray:
    """Points inside the sides' outline at their own z (carried on ahead of the collar), one edge after another."""
    ok = np.ones(len(p), dtype=bool)
    mirrored = np.column_stack([np.abs(p[:, 0]), p[:, 1:]])
    for k in range(len(collar) - 1):
        z0, z1 = float(collar[k:k + 2, 2].mean()), float(cabin[k:k + 2, 2].mean())
        t = np.clip((p[:, 2] - z0) / (z1 - z0), 0.0, 1.0)[:, None]
        a = (1.0 - t) * collar[k, :2] + t * cabin[k, :2]
        b = (1.0 - t) * collar[k + 1, :2] + t * cabin[k + 1, :2]
        edge = b - a
        rel = mirrored[:, :2] - a
        ok &= (edge[:, 0] * rel[:, 1] - edge[:, 1] * rel[:, 0]) / np.maximum(np.linalg.norm(edge, axis=1), 1e-9) > margin
    return ok


def lining(cabin: np.ndarray, spec: FramedCanopySpec, inset: float, material: Material, add: AddFace) -> None:
    """The cabin's sides from inside, ``inset`` within them: what shows through the panes."""
    collar, back = np.array(spec.collar, dtype=float), np.array(cabin, dtype=float)
    axis = np.array([0.0, float(spec.centre[1]), 0.0])

    def shrunk(ring: np.ndarray) -> np.ndarray:
        rel = (ring - axis) * [1.0, 1.0, 0.0]
        size = np.linalg.norm(rel, axis=1, keepdims=True)
        return ring - rel / size * inset

    front, rear = shrunk(collar), shrunk(back)
    for flip in (lambda p: p, _mirror):
        for k in range(len(front) - 1):
            quad = flip(np.array([front[k], front[k + 1], rear[k + 1], rear[k]]))
            inwards = axis - quad.mean(axis=0) * [1.0, 1.0, 0.0]
            add(quad[[0, 1, 2]], material, inwards)
            add(quad[[0, 2, 3]], material, inwards)
