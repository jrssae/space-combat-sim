"""What only the Drazi Warbird wears over the paint of the two Drazi cruisers (``parts/drazi_hawk_paint.py``): a red nose cone that runs out in
ragged fingers, red strips along its pods, a dark cowl over the stern, and the glowing cells in the cowl's sixteen windows. The places of the
reds come from a picture of the hull; the patterns are drawn here.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from ..core.markings import Marking, Vec3
from ..core.portable_math import hypot
from . import drazi_hawk_paint as shared
from . import panes
from .centauri_primus_marks import _hash
from .drazi_cells import Cells
from .drazi_hawk_paint import soft

# --- each face's material -------------------------------------------------------------------------------------------------------------
CANOPY_BEND_DEG, CANOPY_PANE_M2 = 30.0, (4.0, 5.5)  # the canopy's two panes, on a ship of 197 m
COWL_BEND_DEG, STRIP_M2 = 20.0, (65.0, 80.0)  # the four strips along the cowl


def _canopy(soup: np.ndarray, unit: float) -> np.ndarray:
    piece = panes.pieces(soup[..., :3], CANOPY_BEND_DEG)
    way, size = panes.outward(soup[..., :3], piece, shared.AXIS_Y * unit)
    glass = (way > 0.0) & (size > CANOPY_PANE_M2[0] * unit**2) & (size < CANOPY_PANE_M2[1] * unit**2)
    return np.where(glass[piece], "canopy_glass", "canopy_frame").astype(object)


def _cowl(soup: np.ndarray, unit: float) -> np.ndarray:
    """The cowl: dark plating, its four strips lighter, the flanks of its windows darkest."""
    shell = soup[..., :3]
    piece = panes.pieces(shell, COWL_BEND_DEG)
    way, size = panes.outward(shell, piece, shared.AXIS_Y * unit)
    z = shell[..., 2]
    low, high = np.full(len(size), np.inf), np.full(len(size), -np.inf)
    np.minimum.at(low, piece, z.min(axis=1))
    np.maximum.at(high, piece, z.max(axis=1))
    long, flank = high - low > 30.0 * unit, np.abs(way) < 0.6
    strip = long & (flank | ((size > STRIP_M2[0] * unit**2) & (size < STRIP_M2[1] * unit**2)))
    out = np.where(strip, "cage", np.where(flank & ~long & (low > 141.0 * unit), "reveal", "cowl"))
    return out[piece].astype(object)


def role(name: str, soup: np.ndarray, unit: float) -> np.ndarray:
    """Each face's material on one shell of module ``name``."""
    if name == "canopy":
        return _canopy(soup, unit)
    return _cowl(soup, unit) if name == "bulb" else shared.role(name, soup, unit)


# --- the reds -------------------------------------------------------------------------------------------------------------------------
CONE_Z = 20.0  # solid red to here
FINGERS = 12  # as many as the fins round the nose, one behind each
FINGER_Z = (28.5, 33.0)  # where a finger ends, from the shortest to the longest
BETWEEN_Z = (21.5, 25.5)  # the short ones between them


def cone(unit: float) -> shared.Cover:
    """The nose, solid red, then a finger under each fin and a short one between two."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        z, y = p[:, 2] / unit, p[:, 1] - shared.AXIS_Y * unit
        out = soft((CONE_Z - z) * unit)
        turn = np.arctan2(y, p[:, 0]) / (2.0 * np.pi) * FINGERS
        r = hypot(p[:, 0], y)
        for shift, ends, half, seed in ((0.0, FINGER_Z, 0.27, 5), (0.5, BETWEEN_Z, 0.16, 6)):
            k = np.floor(turn + shift + 0.5).astype(np.int64)
            off = np.abs(turn + shift - k) * 2.0 * np.pi / FINGERS * r
            k = np.mod(k, FINGERS)
            end = ends[0] + (ends[1] - ends[0]) * _hash(k, k + 1, k + 2, np.full(len(p), seed))
            wide = half * 2.0 * np.pi / FINGERS * np.minimum(r, 8.7 * unit)
            out = np.maximum(out, soft(np.minimum(wide - off, (end - z) * unit)))
        return out

    return cover


STRIP_Z, STRIP_HALF_M, STRIP_GAP_M = (61.0, 94.3), 1.95, 0.22
STRIP_JOINTS_Z = (69.0, 78.5, 87.0)
POD_X, POD_Y = {"pod_r": 32.04, "pod_low": 0.0}, {"pod_r": 17.03, "pod_low": -17.7}  # the pods' middles
POD_HALF_M = 3.95  # half a pod's height: the wing's and the pylon's roots stand beyond it


def strips(pod: str, unit: float) -> shared.Cover:
    """The red strip on the flat top and the flat underside of a pod, in four lengths, from the louver at its front to the block at its back."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        z = p[:, 2] / unit
        inside = np.minimum(np.minimum(z - STRIP_Z[0], STRIP_Z[1] - z), STRIP_HALF_M - np.abs(np.abs(p[:, 0]) / unit - POD_X[pod])) * unit
        joint = np.min([np.abs(z - at) for at in STRIP_JOINTS_Z], axis=0) * unit
        return soft(np.minimum(inside, joint - 0.5 * STRIP_GAP_M * unit)) * (np.abs(n[:, 1]) > 0.7) * (np.abs(p[:, 1] / unit - POD_Y[pod]) < POD_HALF_M)

    return cover


# --- the windows ----------------------------------------------------------------------------------------------------------------------
CELLS = Cells(size_m=4.2, web_half_m=0.42, soft_m=0.25, ragged_m=0.35, ragged_size_m=1.4, closed=0.06)


def cells(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """How deep each point lies in one of the drive's glowing cells, 0 in the web to 1."""
    return CELLS.cover(p)


def web(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The red between the cells."""
    return 1.0 - cells(p, n)


@dataclass(frozen=True)
class Lights:
    """The colors (linear) and strengths of the windows at full thrust."""

    cell: tuple[Vec3, float]
    web: tuple[Vec3, float]


def markings(marks: shared.Marks, red: Vec3, lights: Lights, unit: float) -> tuple[tuple[str, Marking], ...]:
    """The hull's marks by module."""
    reds = [("fuselage_nose", Marking.paint("fuselage_nose", red, cone(unit), placed=True))]
    for pod, names in (("pod_r", ("pod_r", "pod_l")), ("pod_low", ("pod_low",))):
        reds += [(key, Marking.paint(key, red, strips(pod, unit), placed=True)) for key in names]
    glow = (("windows", Marking.glow("windows", *lights.cell, cells)), ("windows", Marking.glow("windows", *lights.web, web)))
    return (*shared.markings(marks, unit, reds), *glow)


__all__ = ["CELLS", "Lights", "cells", "cone", "markings", "role", "strips", "web"]
