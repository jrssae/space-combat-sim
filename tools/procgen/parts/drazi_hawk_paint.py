"""Where the paints of the two Drazi cruisers go, on what they share (``parts/drazi_hawk_hull.py``): each face's material by the part it is of,
and the marks painted over the plating, in the manner of the show's Sunhawk (nothing of its stills is copied; every pattern is drawn here):

* the racks round the waist are red, and red-brown bars stand on a yellow ring aft of it;
* the front ends of the three pods are pale, and dark joints and soft grime lie over the gray.

Places are written for a ship of 197 m, as the hull's are, and scaled by its unit.
"""

from __future__ import annotations

from collections.abc import Callable, Sequence
from dataclasses import dataclass

import numpy as np

from ..core.markings import Marking, Vec3
from ..core.portable_math import hypot
from .centauri_primus_hull import _flat
from .centauri_primus_marks import _noise

Cover = Callable[[np.ndarray, np.ndarray], np.ndarray]
SOFT_M = 0.2
AXIS_Y = 8.46  # the fuselage's axis
PODS = ("pod_r", "pod_low")


def soft(depth_m: np.ndarray) -> np.ndarray:
    """A painted edge: 0 outside to 1 inside, by the depth from it."""
    return np.clip(0.5 + depth_m / (2.0 * SOFT_M), 0.0, 1.0)


# --- each face's material -------------------------------------------------------------------------------------------------------------
def _barrel(shell: np.ndarray, size: np.ndarray, at: np.ndarray, way: np.ndarray, unit: float) -> np.ndarray:
    """A gun's barrel: a darker tip, black inside."""
    low = shell.reshape(-1, 3).min(axis=0)
    out = np.where(at[:, 2] < low[2] + 3.0 * unit, "muzzle", "barrel").astype(object)
    across = at[:, :2] - (low + 0.5 * size)[:2]
    out[((across * way[:, :2]).sum(axis=1) < 0.0) & (hypot(*across.T) < 0.75 * unit) & (np.abs(way[:, 2]) < 0.9)] = "bore"
    return out


def role(name: str, soup: np.ndarray, unit: float) -> np.ndarray:
    """Each face's material on one shell of module ``name``."""
    shell = soup[..., :3]
    points = shell.reshape(-1, 3)
    size, front = np.ptp(points, axis=0) / unit, float(points[:, 2].min()) / unit
    at, way = shell.mean(axis=1), _flat(shell)
    whole = lambda what: np.full(len(soup), what, dtype=object)  # noqa: E731
    if name == "nose":
        if len(soup) >= 900:
            return _barrel(shell, size * unit, at, way, unit)
        return whole("hull" if front > 29.0 else "tip")
    if name == "racks":
        return whole("band" if size[2] > 10.0 else "steel")
    if name == "waist_fins":
        return whole("bar")
    if name == "gun_pod_r":
        if len(soup) >= 900:
            return _barrel(shell, size * unit, at, way, unit)
        return whole("hull_panel" if size[2] < 25.0 and size[1] < 8.0 and size[0] < 12.0 else "pod")
    if name in PODS:
        if size[2] > 50.0:  # the pod's body
            out = whole("pod")
            z = at[:, 2] / unit
            out[(way[:, 2] < -0.45) & (z < 57.0)] = "cap"
            out[(way[:, 2] > 0.3) & (z > 112.0)] = "hull_dark"
            return out
        if size[2] < 4.0:  # a nozzle: dark down its throat
            out = whole("nozzle")
            middle = 0.5 * (points.min(axis=0) + points.max(axis=0))
            across = at[:, :2] - middle[:2]
            out[(across * way[:, :2]).sum(axis=1) < -1e-3] = "nozzle_throat"
            return out
        return whole("hull" if size[1] > 12.0 else "hull_dark" if size[0] < 1.0 else "steel")
    return whole("hull")


# --- what is painted over it ----------------------------------------------------------------------------------------------------------
RINGS_Z = (48.0, 61.0, 78.0, 90.0, 117.0, 131.0)  # the joints round the fuselage
JOINT_HALF_M = 0.24
# Joints along it: from and to (z), and the bearing round the axis, degrees up from the beam; the same to port.
RUNS = ((34.0, 61.0, 14.0), (48.0, 78.0, -38.0), (61.0, 78.0, 52.0), (78.0, 97.0, 16.0), (78.0, 97.0, -52.0), (117.0, 140.0, 40.0), (117.0, 140.0, -20.0))
YELLOW_Z = (100.0, 114.0)  # the ring under the bars


@dataclass(frozen=True)
class Marks:
    """The paints laid over the hull (linear), and how strongly the wear covers it."""

    joint: Vec3
    dirt: Vec3
    yellow: Vec3
    grime: float


def _joints(unit: float) -> Cover:
    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        z, y = p[:, 2], p[:, 1] - AXIS_Y * unit
        out = soft(JOINT_HALF_M - np.min([np.abs(z - at * unit) for at in RINGS_Z], axis=0))
        r, bearing = hypot(p[:, 0], y), np.degrees(np.arctan2(y, np.abs(p[:, 0])))
        for a, b, at in RUNS:
            out = np.maximum(out, soft(JOINT_HALF_M - np.abs(bearing - at) * np.pi / 180.0 * r) * (z > a * unit) * (z < b * unit))
        return out

    return cover


def _grime(share: float, unit: float) -> Cover:
    """Soft dark blotches, and streaks that run along the ship."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        blotch = 0.6 * _noise(p * np.array([1.0, 1.0, 0.6]), 8.0 * unit, 3) + 0.4 * _noise(p, 2.8 * unit, 4)
        streak = _noise(p * np.array([1.0, 1.0, 0.05]), 0.9 * unit, 5)
        return share * (0.6 * np.clip((blotch - 0.42) / 0.4, 0.0, 1.0) + 0.4 * np.clip((streak - 0.52) / 0.36, 0.0, 1.0))

    return cover


def ring(unit: float, z: tuple[float, float] = YELLOW_Z) -> Cover:
    """The yellow ring under the bars; the Warbird's is aft of the waist."""
    low, high = (at * unit for at in z)
    return lambda p, n: soft(np.minimum(p[:, 2] - low, high - p[:, 2]))


GRIMY = ("fuselage_nose", "fuselage_waist", "fuselage_after", "nose", "canopy", "racks", "waist_fins", "bulb", "pod_low", "pod_r", "pod_l", "wing_r", "wing_l", "gun_pod_r", "gun_pod_l")
FUSELAGE = GRIMY[:3]


def markings(marks: Marks, unit: float, over: Sequence[tuple[str, Marking]] = (), band: tuple[str, tuple[float, float]] = ("fuselage_after", YELLOW_Z)) -> tuple[tuple[str, Marking], ...]:
    """The hull's marks by module: the shared ones, with the ship's own (``over``) between the yellow ring and the joints. ``band`` is the
    ring's module and where it starts and ends."""
    key, z = band
    out = [(key, Marking.paint(key, marks.yellow, ring(unit, z), placed=True)), *over]
    out += [(key, Marking.paint(key, marks.joint, _joints(unit), placed=True)) for key in FUSELAGE]
    return (*out, *((key, Marking.paint(key, marks.dirt, _grime(marks.grime, unit), placed=True)) for key in GRIMY))


__all__ = ["AXIS_Y", "PODS", "Marks", "markings", "ring", "role", "soft"]
