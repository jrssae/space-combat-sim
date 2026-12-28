"""The frame the EA Aegis platform is drawn in, and the solids it needs beside the shared ones (``centauri_platform_solids.py``).

The frame is the model kit's own, in its units: ``z`` runs along the big gun from the base ring at 0 to the muzzle at 80.9, ``x`` through the
two missile pods, and bearings turn round ``z`` from ``x``. :func:`place` turns that to the authored frame in meters, the gun ahead.
"""

from __future__ import annotations

from collections.abc import Sequence

import numpy as np

from .centauri_platform_solids import Point, Solids, _round_frame, rounded, turn
from .narn_station_solids import UNSEEN, rings

SPAN_M = 400.0  # the circle through the three heat exchangers' tips
TIP = 84.25  # their tips, from the axis
UNIT_M = SPAN_M / (2.0 * TIP)
MIDDLE_Z = 38.4  # the authored frame's origin: halfway between base and muzzle, in the pods' plane


def place(p: np.ndarray | Point) -> np.ndarray:
    """Points of the kit's frame in the authored frame, meters."""
    q = np.asarray(p, dtype=float)
    return UNIT_M * np.stack([-q[..., 0], q[..., 1], MIDDLE_Z - q[..., 2]], axis=-1)


def about(p: np.ndarray | Point) -> np.ndarray:
    """The same without the shift, for a part drawn about its own pin."""
    q = np.asarray(p, dtype=float)
    return UNIT_M * np.stack([-q[..., 0], q[..., 1], -q[..., 2]], axis=-1)


def way(degrees: float) -> np.ndarray:
    """The way straight out from the axis at a bearing."""
    a = np.radians(degrees)
    return np.array([np.cos(a), np.sin(a), 0.0])


def polar(r: float, degrees: float, z: float) -> np.ndarray:
    return r * way(degrees) + (0.0, 0.0, z)


class Works(Solids):
    """The platform's solids, in the kit's frame."""

    place = staticmethod(place)

    def turned_bands(self, profile: Sequence[tuple[float, float, str]], sides: int, at: Point = (0.0, 0.0, 0.0), axis: Point = (0.0, 0.0, 1.0),
                     crease_deg: float = 25.0, ends: tuple[str, str] = (UNSEEN, UNSEEN), solid: bool = False) -> None:  # fmt: skip
        """A turned body of (radius, height, role of the band that starts there), its two ends painted ``ends``."""
        along = np.asarray(axis, dtype=float) / np.linalg.norm(axis)
        u, v = _round_frame(along)
        a = 2.0 * np.pi * np.arange(sides) / sides
        circle = np.cos(a)[:, None] * u + np.sin(a)[:, None] * v
        loops = [self.place(np.asarray(at) + r * circle + h * along) for r, h, _ in profile]
        tris = rings(loops)
        roles = np.concatenate([np.full(2 * sides, role, dtype=object) for _, _, role in profile[:-1]] + [np.full(sides - 2, role, dtype=object) for role in ends])
        self.solids.append(tris)
        self.add(rounded(tris, crease_deg), roles, np.concatenate(loops) if solid else None)

    def block(self, r: float, bearing: float, z: float, half: Point, role: str, lean: float = 0.0, solid: bool = False) -> None:
        """A box out from the axis at a bearing: half sizes outward, sideways and along the gun, leaned outward by ``lean`` degrees."""
        self.box(polar(r, bearing, z), half, role, turn("z", bearing) @ turn("y", lean), solid)

    def ring(self, middle: Point, axis: Point, radius: float, thick: float, role: str, sides: int = 20, cut: int = 6) -> None:
        """A closed hoop of round bar about ``axis``."""
        u, v = _round_frame(np.asarray(axis, dtype=float) / np.linalg.norm(axis))
        n = np.asarray(axis, dtype=float) / np.linalg.norm(axis)
        loops = []
        for q in 2.0 * np.pi * np.arange(sides) / sides:
            out = np.cos(q) * u + np.sin(q) * v
            loops.append(self.place([np.asarray(middle) + (radius + thick * np.cos(c)) * out + thick * np.sin(c) * n for c in 2.0 * np.pi * np.arange(cut) / cut]))
        tris = rings([*loops, loops[0]], (False, False))
        self.solids.append(tris)
        self.add(rounded(tris, 70.0), role)

    def lattice(self, bearing: float, r0: float, r1: float, z: float, half: float, role: str, bay: float = 2.6) -> None:
        """A square lattice boom straight out from the axis: four long bars and one brace in each bay of each side."""
        out, side, up = way(bearing), way(bearing + 90.0), np.array([0.0, 0.0, 1.0])
        corners = ((1, 1), (1, -1), (-1, -1), (-1, 1))
        at = lambda r, c: r * out + half * c[0] * side + (z + half * c[1]) * up  # noqa: E731
        for c in corners:
            self.beam(at(r0, c), at(r1, c), 0.24, 0.24, up, role)
        stops = np.linspace(r0, r1, max(2, round((r1 - r0) / bay)) + 1)
        for k, (a, b) in enumerate(zip(stops, stops[1:], strict=False)):
            for c, d in zip(corners, (*corners[1:], corners[0]), strict=True):
                p, q = (c, d) if k % 2 else (d, c)
                self.beam(at(a, p), at(b, q), 0.15, 0.15, up if c[1] != d[1] else side, role)


class AboutPin(Works):
    """Solids of a turning part, drawn about its own pin."""

    place = staticmethod(about)


__all__ = ["MIDDLE_Z", "SPAN_M", "TIP", "UNIT_M", "AboutPin", "Works", "about", "place", "polar", "turn", "way"]
