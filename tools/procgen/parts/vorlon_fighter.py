"""The Vorlon fighter's parts: the source model's shells (``parts/vorlon_fighter_source.py``), each a part in its paint with its
collision boxes, in the model's frame (x to starboard, y up, z aft from the tendrils' tips, meters).

The body and the lobes are the ``hull``, with the four tendrils; each petal is a part with its arm, since the two swing together about
the petal's hinge at the stern (``hinge``), out as the model has them and in along the body.
"""

from __future__ import annotations

import math

import numpy as np

from ..core.geometry import Mesh
from ..core.portable_math import hypot
from ..styles import Style
from . import Collision, Part
from . import vorlon_fighter_source as source
from .brakiri_avioki_hull import _mesh
from .frazi import fitted_box
from .nial import radial_axes, radial_basis

# --- the places on the model ------------------------------------------------------------------------------------------------
EYE = (0.0, 2.1, 27.0)  # the pilot's, over the axis, so that the ball of light where the beams meet lies below the aim point
MEETING_POINT = (0.0, 0.0, 0.0)  # where the four beams meet, midway between the tendrils' tips
# What the pilot sees of the tendrils from within: all of the hull ahead of ``from_z`` that is within ``half_m`` of one of the two planes through
# the axis and farther from it than ``out_m``, which narrows by ``narrows`` a meter ahead; they come in from there to ``whole_z``,
# and the upper one, whose far side the pilot below it cannot see, from ``over_from_z`` to ``over_whole_z``, short of the crest of its bow.
PRONGS = {"from_z": 19.0, "whole_z": 12.5, "over_from_z": 9.5, "over_whole_z": 4.0, "out_m": 3.09, "narrows": 0.1, "half_m": 0.65}
TIP_IN_M = 0.05  # a beam starts this far inside its tendril's tip
DRIVE_Z = 35.3  # the ring of slots at the stern
SLOTS, SLOT_RADII_M, SLOT_HALF_M = 16, (1.23, 1.80), 0.21  # how many round the ring, the radii each spans, and half its width
DRIVE_FROM_Z = 34.94  # aft of this the stern holds the drive's light, which follows the thrust
DRIVE_FACES_FROM_Z = 34.90  # the faces wholly aft of this are the drive's: the ring of faces the light starts on is one of them
SPILL_M, SPILL = 0.45, 0.22  # the slots' light on the skin round them: how far it reaches, and its share of theirs
# A petal's hinge: how far out from the axis on its diagonal, its station, and how far the petal swings in to lie along the body.
HINGE_OUT_M, HINGE_Z, CLOSED_DEG = 3.5, 34.5, 45.0
PETAL_LEAN_DEG = 46.0  # how far an open petal stands out from the axis

BODY_RUNS = (10.0, 17.0, 24.0, 31.0, 36.0)
LOBE_RUNS = (13.4, 18.0, 23.0, 28.9)
TENDRIL_RUNS = (0.0, 5.0, 10.0, 15.0, 23.3)
PETAL_RUNS = 4  # boxes along a petal


def _box_runs(tris: np.ndarray, basis: np.ndarray, axis: int, cuts: tuple[float, ...], name: str = "") -> list[Collision]:
    """A box square to ``basis`` round the faces' share between each two cuts along its ``axis``."""
    own = np.asarray(tris, dtype=float) @ basis
    a, b = own.reshape(-1, 3), np.roll(own, -1, axis=1).reshape(-1, 3)
    out = []
    for k, (lo, hi) in enumerate(zip(cuts, cuts[1:], strict=False)):
        points = [a[(a[:, axis] >= lo) & (a[:, axis] <= hi)]]
        for at in (lo, hi):
            cross = (a[:, axis] - at) * (b[:, axis] - at) < 0.0
            share = (at - a[cross, axis]) / (b[cross, axis] - a[cross, axis])
            points.append(a[cross] + share[:, None] * (b[cross] - a[cross]))
        out.append(fitted_box(np.concatenate(points) @ basis.T, f"{name}{k}", basis))
    return out


def leaning_basis(theta_deg: float) -> np.ndarray:
    """A right-handed basis for the petal on the diagonal ``theta_deg``: across it, out of its face, and along it to its tip."""
    out, across = radial_axes(theta_deg)
    lean = math.radians(PETAL_LEAN_DEG)
    along = math.sin(lean) * out - math.cos(lean) * np.array([0.0, 0.0, 1.0])
    return np.column_stack([across, np.cross(along, across), along])


def hinge(theta_deg: float) -> tuple[np.ndarray, np.ndarray]:
    """Where the petal on the diagonal ``theta_deg`` hinges, and the axis it turns about, right-handed, to close."""
    out, across = radial_axes(theta_deg)
    return HINGE_OUT_M * out + np.array([0.0, 0.0, HINGE_Z]), across


def closed(points: np.ndarray, theta_deg: float, share: float = 1.0) -> np.ndarray:
    """A petal's points with it ``share`` of the way in."""
    at, axis = hinge(theta_deg)
    turn = math.radians(CLOSED_DEG * share)
    v = np.asarray(points, dtype=float) - at
    along = (v @ axis)[..., None] * axis
    return at + along + math.cos(turn) * (v - along) + math.sin(turn) * np.cross(np.broadcast_to(axis, v.shape), v)


def _facing(tris: np.ndarray, way: np.ndarray) -> np.ndarray:
    normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    return normal @ way


def drive_glow(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """The drive's light at a place on the stern, 0 to 1: full in the slots, a soft spill on the skin round them."""
    del normals
    p = np.asarray(points, dtype=float)
    radius = hypot(p[:, 0], p[:, 1])
    step = 2.0 * math.pi / SLOTS
    turn = np.arctan2(p[:, 1], p[:, 0])
    side = np.abs(turn - step * np.round(turn / step)) * radius
    off = hypot(np.maximum(side - SLOT_HALF_M, 0.0), np.maximum(np.maximum(SLOT_RADII_M[0] - radius, radius - SLOT_RADII_M[1]), 0.0))
    near = np.clip(1.0 - off / SPILL_M, 0.0, 1.0)
    return np.where(p[:, 2] < DRIVE_FROM_Z, 0.0, np.where(off < 0.01, 1.0, SPILL * near * near))


def _part(name: str, tris: np.ndarray, role: np.ndarray, style: Style, shapes: list[Collision]) -> Part:
    mesh: Mesh = _mesh(source.skin(tris), role, style)
    return Part(name, mesh, collision=shapes)


def _petal(name: str, style: Style) -> Part:
    where = name.rpartition("_")[2]
    theta = source.DIAGONALS[where]
    shells = source.shells()
    petal, arm = shells[name], shells[f"arm_{where}"]
    basis = leaning_basis(theta)
    role = np.where(_facing(petal, basis[:, 1]) > 0.0, "petal", "petal_inside").astype(object)
    along = (petal @ basis)[..., 2]
    cuts = tuple(np.linspace(float(along.min()), float(along.max()), PETAL_RUNS + 1))
    return _part(name, np.concatenate([petal, arm]), np.concatenate([role, np.full(len(arm), "petal", dtype=object)]), style,
                 _box_runs(petal, basis, 2, cuts))


def parts(style: Style) -> list[Part]:
    """The middle parts and the starboard ones; the port side is their mirror image (the model's sides match within 5 mm)."""
    shells = source.shells()
    body = shells["body"]
    out = [_part("body", body, np.where(body[..., 2].min(axis=1) > DRIVE_FACES_FROM_Z, "drive", "skin").astype(object), style, _box_runs(body, np.eye(3), 2, BODY_RUNS))]
    for where in ("top", "bottom", "r"):
        basis = radial_basis(source.QUARTERS[where])
        for kind, role, runs in (("lobe", "skin", LOBE_RUNS), ("tendril", "tendril", TENDRIL_RUNS)):
            tris = shells[f"{kind}_{where}"]
            out.append(_part(f"{kind}_{where}", tris, np.full(len(tris), role, dtype=object), style, _box_runs(tris, basis, 2, runs)))
    return out + [_petal(f"petal_{where}", style) for where in ("tr", "br")]


def prongs(offset: np.ndarray) -> dict[str, float]:
    """``PRONGS`` in the hardpoints frame, whose origin is at ``offset``."""
    return PRONGS | {key: round(PRONGS[key] - float(offset[2]), 4) for key in PRONGS if key.endswith("_z")}


def tips() -> dict[str, np.ndarray]:
    """Where each tendril's beam starts, by the tendril's quarter."""
    out = {}
    for where in source.QUARTERS:
        points = source.shells()[f"tendril_{where}"].reshape(-1, 3)
        fore = points[points[:, 2] < float(points[:, 2].min()) + TIP_IN_M]
        out[where] = np.append(0.5 * (fore.min(axis=0) + fore.max(axis=0))[:2], TIP_IN_M)
    return out


__all__ = ["CLOSED_DEG", "DRIVE_Z", "EYE", "HINGE_OUT_M", "HINGE_Z", "MEETING_POINT", "closed", "drive_glow", "hinge", "leaning_basis", "parts",
           "prongs", "tips"]
