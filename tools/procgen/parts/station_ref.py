"""The Babylon 5 station taken from a reference model (``assets/babylon5_station_ref.py``): where the model sits, how big it is
drawn, and how its loose parts are dealt out to the render sections.

The model is Chris Kuhn's "Babylon 5 Station" (CC0, ``assets/source/babylon5_classic``). Its units
are arbitrary, its bow points along +X and Y is up. The station frame is the game's: bow at z 0, aft along +z, y up, the drum's
axis at x = y = 0.
"""

from __future__ import annotations

import math
from collections.abc import Sequence
from dataclasses import dataclass

import numpy as np

from ..core.far_mesh import components
from ..core import hidden_faces
from ..core.fbx import FbxMesh
from ..core.sections import SectionCut

# The one size everything else follows: the wide cylinder behind the Cobra arms is 5 miles long.
WIDE_CYLINDER_M = 8046.72
# Measured on the model, in its own units: the bow tip and the aft face, the drum's axis, the wide cylinder's two ends (fore edge to
# aft rim) and its outer radius, and the drum's front.
BOW_X, AFT_X = 2202.94977, -3067.82665
AXIS_Y, AXIS_Z = 492.48074, -0.01017
WIDE_FORE_X, WIDE_AFT_X = 1157.30435, -906.60914
WIDE_R = 301.3763
DRUM_FORE_X = 1900.34971

M_PER_UNIT = WIDE_CYLINDER_M / (WIDE_FORE_X - WIDE_AFT_X)
LENGTH_M = (BOW_X - AFT_X) * M_PER_UNIT
DRUM_MIDDLE_Z = (BOW_X - 0.5 * (DRUM_FORE_X + WIDE_AFT_X)) * M_PER_UNIT
STANDARD_GRAVITY = 9.80665
DRUM_SPIN_RAD_S = math.sqrt(STANDARD_GRAVITY / (WIDE_R * M_PER_UNIT))  # 1 g on the wide cylinder's skin

DRUM_OBJECTS = ("Main_Cylinder", "Main_Cylinder_Accessories", "Cobra_Bays")
FRAME_OBJECTS = ("Main_Chassis", "Base_Assembly", "Reactor_Assembly")

# The model is thousands of loose parts laid on a few long shells. A part stays whole, in the section its middle lies in, when it
# is no longer than this, or when no more than a sliver of it reaches out of that section.
WHOLE_PART_M = 750.0
SLIVER_M = 100.0
WELD_DIGITS = 2  # corners that round to the same centimetre join their triangles into one part
CUT = -1  # the home of a part the planes cut


@dataclass
class Faces:
    """A piece's triangles as corners (positions, normals, atlas UVs) and each one's section, or ``CUT``."""

    positions: np.ndarray
    normals: np.ndarray
    uvs: np.ndarray
    home: np.ndarray

    def __len__(self) -> int:
        return len(self.home)


def to_station(points: np.ndarray) -> np.ndarray:
    """Points of the model in the station frame, m."""
    return np.stack([points[..., 2] - AXIS_Z, points[..., 1] - AXIS_Y, BOW_X - points[..., 0]], axis=-1) * M_PER_UNIT


def turned(directions: np.ndarray) -> np.ndarray:
    """Directions of the model in the station frame."""
    return np.stack([directions[..., 2], directions[..., 1], -directions[..., 0]], axis=-1)


def part_of_face(positions: np.ndarray) -> np.ndarray:
    """Which connected part each triangle (its corners) belongs to, numbered from 0."""
    _, vertex = np.unique(np.round(positions.reshape(-1, 3), WELD_DIGITS), axis=0, return_inverse=True)
    faces = vertex.reshape(-1, 3)
    label = components(faces, int(faces.max()) + 1)
    return np.unique(label[faces[:, 0]], return_inverse=True)[1]


def part_homes(lo: np.ndarray, hi: np.ndarray, cuts: Sequence[SectionCut]) -> np.ndarray:
    """The section each part stays whole in, given the z its part starts and ends at, or ``CUT`` for one the planes cut."""
    home = np.searchsorted(np.array([c.z0 for c in cuts[1:]]), 0.5 * (lo + hi), side="right")
    z0, z1 = np.array([c.z0 for c in cuts])[home], np.array([c.z1 for c in cuts])[home]
    outside = np.maximum(z0 - lo, hi - z1)
    return np.where((hi - lo <= WHOLE_PART_M) | (outside <= SLIVER_M), home, CUT)


def faces_of(mesh: FbxMesh, uvs: np.ndarray, shift: np.ndarray, cuts: Sequence[SectionCut]) -> Faces:
    """One of the model's objects in its piece's frame (the station frame less ``shift``) with its UVs on the piece's atlas."""
    positions = to_station(mesh.positions) - shift
    part = part_of_face(positions)
    z = positions[:, :, 2]
    lo, hi = np.full(part.max() + 1, np.inf), np.full(part.max() + 1, -np.inf)
    np.minimum.at(lo, part, z.min(axis=1))
    np.maximum.at(hi, part, z.max(axis=1))
    return Faces(positions, turned(mesh.normals), uvs, part_homes(lo, hi, cuts)[part])


def joined(faces: Sequence[Faces]) -> Faces:
    return Faces(*(np.concatenate([getattr(f, k) for f in faces]) for k in ("positions", "normals", "uvs", "home")))


def without_hidden(faces: Faces) -> tuple[Faces, dict[str, float]]:
    """``faces`` less what the model draws twice in one plane (``core/hidden_faces``): a face under another's loses the covered
    part, so the two cannot flicker; and what was taken out (triangles repeated, trimmed and removed, and the area)."""
    source, weights, stats = hidden_faces.trim(faces.positions)
    normals = hidden_faces.apply(weights, faces.normals[source])
    length = np.sqrt(np.einsum("kij,kij->ki", normals, normals))[:, :, None]
    normals = np.divide(normals, length, out=np.zeros_like(normals), where=length > 0.0)
    out = Faces(hidden_faces.apply(weights, faces.positions[source]), normals, hidden_faces.apply(weights, faces.uvs[source]),
                faces.home[source])
    return out, {key: round(value, 3) for key, value in stats.items()}


__all__ = ["CUT", "DRUM_MIDDLE_Z", "DRUM_OBJECTS", "DRUM_SPIN_RAD_S", "FRAME_OBJECTS", "LENGTH_M", "M_PER_UNIT", "WIDE_CYLINDER_M", "Faces",
           "faces_of", "joined", "part_homes", "part_of_face", "to_station", "turned", "without_hidden"]
