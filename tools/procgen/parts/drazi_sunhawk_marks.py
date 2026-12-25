"""What only the Drazi Sunhawk wears over the paint of the two Drazi cruisers (``parts/drazi_hawk_paint.py``), in the manner of the show's
stills (nothing of them is copied; every pattern is drawn here): a yellow band round the waist with the twelve racks as its dark bars, a
red prow with a torn edge, a red panel along the tops of the pods with a lamp at its after end, and the glowing cells of the stern bulb.

Places are written for a ship of 197 m and scaled by its unit, as the shared ones are.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from ..core.markings import Marking, Vec3
from . import drazi_hawk_paint as shared
from . import panes
from .centauri_primus_marks import _hash, _noise
from .drazi_cells import Cells
from .drazi_hawk_paint import soft

# --- each face's material -------------------------------------------------------------------------------------------------------------
CANOPY_BEND_DEG, CANOPY_PANE_M2 = 30.0, (4.0, 5.5)  # the canopy's two panes


def _panes(soup: np.ndarray, unit: float) -> np.ndarray:
    """Which faces of the canopy are its two windows."""
    piece = panes.pieces(soup[..., :3], CANOPY_BEND_DEG)
    way, size = panes.outward(soup[..., :3], piece, shared.AXIS_Y * unit)
    return ((way > 0.0) & (size > CANOPY_PANE_M2[0] * unit**2) & (size < CANOPY_PANE_M2[1] * unit**2))[piece]


def role(name: str, soup: np.ndarray, unit: float) -> np.ndarray:
    """Each face's material on one shell of module ``name``."""
    if name == "bulb":
        return np.full(len(soup), "drive", dtype=object)
    if name == "canopy":
        return np.where(_panes(soup, unit), "window", "canopy_frame").astype(object)
    if name == "waist_fins":
        return np.full(len(soup), "hull_panel", dtype=object)
    if name in shared.PODS and 15.0 * unit < np.ptp(soup[..., 2]) < 50.0 * unit:  # the block behind the red panel
        return np.full(len(soup), "pod", dtype=object)
    out = shared.role(name, soup, unit)
    out[out == "band"] = "bar"
    return out


# --- the band, the prow and the pods --------------------------------------------------------------------------------------------------
BAND_Z = (63.6, 81.8)  # a little wider than the racks are long
PROW_Z, TORN_M, TEETH = 24.5, 7.0, 20  # solid red to here, then teeth up to so long, so many round the prow


def prow(unit: float) -> shared.Cover:
    """The red prow, its after edge torn into short uneven teeth."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        y = p[:, 1] - shared.AXIS_Y * unit
        at = np.arctan2(y, p[:, 0]) / (2.0 * np.pi) * TEETH
        k = np.floor(at).astype(np.int64)
        long = 0.25 + 0.75 * _hash(np.mod(k, TEETH), np.full(len(p), 23))
        taper = 1.0 - 0.7 * np.abs(2.0 * (at - k) - 1.0)  # a tooth is longest along its middle
        ragged = 0.3 * (_noise(p, 1.1 * unit, 24) - 0.5)
        return soft((PROW_Z + TORN_M * np.clip(long * taper + ragged, 0.0, 1.0) - p[:, 2] / unit) * unit)

    return cover


PANEL_Z, PANEL_HALF_M, PANEL_GAP_M = (61.5, 113.2), 2.2, 0.22
PANEL_JOINTS_Z = (74.0, 87.0, 94.0)
POD_X, POD_Y = {"pod_r": 32.04, "pod_low": 0.0}, {"pod_r": 16.85, "pod_low": -17.88}  # the pods' middles
LAMP_Z, LAMP_HALF_M = 113.9, (0.75, 0.45)  # on the after end of the block behind the panel
SIDE = {"pod_r": 1.0, "pod_low": -1.0}  # the face the panel lies on: the wing pods' top, the low pod's underside


def panel(pod: str, unit: float) -> shared.Cover:
    """The red panel along the outer face of a pod, in four lengths."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        z = p[:, 2] / unit
        inside = np.minimum(np.minimum(z - PANEL_Z[0], PANEL_Z[1] - z), PANEL_HALF_M - np.abs(np.abs(p[:, 0]) / unit - POD_X[pod])) * unit
        joint = np.min([np.abs(z - at) for at in PANEL_JOINTS_Z], axis=0) * unit
        return soft(np.minimum(inside, joint - 0.5 * PANEL_GAP_M * unit)) * (SIDE[pod] * (p[:, 1] / unit - POD_Y[pod]) > 1.0) * (SIDE[pod] * n[:, 1] > 0.3)

    return cover


def lamp(pod: str, unit: float) -> shared.Cover:
    """A small lamp on the block at the panel's after end."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        x, z = np.abs(np.abs(p[:, 0]) / unit - POD_X[pod]), np.abs(p[:, 2] / unit - LAMP_Z)
        return soft(np.minimum(LAMP_HALF_M[0] - x, LAMP_HALF_M[1] - z) * unit) * (SIDE[pod] * (p[:, 1] / unit - POD_Y[pod]) > 1.0) * (SIDE[pod] * n[:, 1] > 0.05)

    return cover


# --- the bulb -------------------------------------------------------------------------------------------------------------------------
CELLS = Cells(size_m=5.2, web_half_m=0.30, soft_m=0.40, ragged_m=0.25, ragged_size_m=2.4, closed=0.0, along=0.45, strewn=0.72, round_m=0.28)


def cells(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """How deep each point lies in one of the drive's glowing cells, 0 in the web to 1."""
    return CELLS.cover(p)


def web(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The red between the cells."""
    return 1.0 - cells(p, n)


@dataclass(frozen=True)
class Lights:
    """The colors (linear) and strengths of the ship's lights, the bulb's at full thrust."""

    cell: tuple[Vec3, float]
    web: tuple[Vec3, float]
    window: tuple[Vec3, float]
    lamp: tuple[Vec3, float]


def markings(marks: shared.Marks, red: Vec3, lights: Lights, unit: float) -> tuple[tuple[str, Marking], ...]:
    """The hull's marks by module."""
    over = [("fuselage_nose", Marking.paint("fuselage_nose", red, prow(unit), placed=True))]
    glow = [("bulb", Marking.glow("bulb", *lights.cell, cells)), ("bulb", Marking.glow("bulb", *lights.web, web))]
    for pod, names in (("pod_r", ("pod_r", "pod_l")), ("pod_low", ("pod_low",))):
        over += [(key, Marking.paint(key, red, panel(pod, unit), placed=True)) for key in names]
        glow += [(key, Marking.glow(key, *lights.lamp, lamp(pod, unit))) for key in names]
    return (*shared.markings(marks, unit, over, ("fuselage_waist", BAND_Z)), *glow)


__all__ = ["BAND_Z", "CELLS", "Lights", "cells", "lamp", "markings", "panel", "prow", "role", "web"]
