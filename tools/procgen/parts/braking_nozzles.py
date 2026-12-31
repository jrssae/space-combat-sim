"""The small nozzles a ship's braking jets leave, for a hull whose model has none at the place: a housing that grows out of the skin and
a short bell in it with a dark bore, in the ship's own paint.

They are drawn only: neither sampled nor weighed, so the ship's middle, its mass and its other hardpoints stay as they were."""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any

import numpy as np

from ..core.civilian import HullPart, left_name, scaled_part
from ..core.civilian import r as rounded
from ..core.mesh import Mesh
from ..core.primitives import lathe
from ..styles import Style
from . import Part

PART = "brake"  # the parts' name, before ``_r`` and ``_l``
AHEAD = np.diag([-1.0, 1.0, -1.0])  # a lathe's profile runs toward +z; turned round, it looks ahead
FACETED_SIDES = 8  # a housing of this many sides or fewer has hard edges
BELL_SIDES = 24


@dataclass(frozen=True)
class BrakingNozzle:
    """The starboard nozzle of a pair. ``at``: the middle of its mouth, where the jet leaves ahead; ``radius`` the mouth's; ``root_m``: how
    far aft of the mouth the housing's foot lies, inside the hull. ``foot`` and ``collar``: the housing's radius there and round the bell,
    in mouth radii; ``neck_m``: how far aft of the mouth it is as narrow as its foot already, to pass a fitting beside it (0: it runs straight
    down to the foot); ``deep``: the bore's depth in mouth radii, ``stand``: how far the bell stands out of the housing; ``sides``: the
    housing's, a flat one on top when they are few."""

    at: tuple[float, float, float]
    radius: float
    root_m: float
    foot: float = 1.45
    collar: float = 1.35
    neck_m: float = 0.0
    deep: float = 0.7
    stand: float = 0.4
    sides: int = BELL_SIDES
    name: str = PART
    housing: str = "hull"
    bell: str = "nozzle"
    bore: str = "bore"

    @property
    def port(self) -> tuple[float, float, float, float]:
        """The braking port's hardpoint: x (mirrored), y, z and radius."""
        return (*self.at, self.radius)

    def hardpoint(self, side: float, offset: np.ndarray) -> dict[str, Any]:
        """The braking port on one side (1 starboard, -1 port) as the hardpoints of a hull with the body origin at ``offset`` have it."""
        at = np.array(self.at) * (side, 1.0, 1.0) - offset
        return {"position": rounded(at), "exhaust": [0.0, 0.0, -1.0], "radius": self.radius}

    def mounted(self, style: Style) -> Mesh:
        """The housing, its mouth at the origin and the exhaust toward +z."""
        r, back, body = self.radius, self.stand * self.radius, style.material(self.housing)
        neck = [(-self.neck_m, self.foot * r)] if self.neck_m else []
        housing = lathe([(-self.root_m, self.foot * r), *neck, (-back - 0.12 * r, self.collar * r), (-back, (self.collar - 0.12) * r), (-back, r)],
                        self.sides, body, creases={1 + len(neck), 2 + len(neck)}, phase=np.pi / self.sides)  # fmt: skip
        if self.sides <= FACETED_SIDES:
            housing = Mesh(housing.vertices[housing.faces].reshape(-1, 3), np.arange(3 * housing.face_count), housing.face_material,
                           housing.materials, housing.face_chart, housing.face_uv)  # fmt: skip
        return housing

    def mesh(self, style: Style) -> Mesh:
        """The nozzle in the authored frame."""
        r, back, deep = self.radius, self.stand * self.radius, self.deep * self.radius
        metal, dark = style.material(self.bell), style.material(self.bore)
        bell = lathe([(-back - 0.05 * r, 1.08 * r), (-0.06 * r, 1.17 * r), (0.0, 1.14 * r), (0.0, r), (-0.4 * deep, 0.92 * r), (-deep, 0.62 * r),
                      (-deep, 0.0)], BELL_SIDES, [metal, metal, metal, dark, dark, dark], creases={1, 2, 3, 5})  # fmt: skip
        return Mesh.concatenate([self.mounted(style), bell]).transformed(AHEAD, self.at)

    def parts(self, style: Style, group: str) -> tuple[Part, Part]:
        """The starboard nozzle and its port twin, in the break-up chunk ``group``."""
        right = Part(f"{self.name}_r", self.mesh(style), group=group)
        return right, right.mirrored("x").renamed(f"{self.name}_l", group=left_name(group))

    def hull_parts(self, style: Style, group: str, offset: np.ndarray, scale: float = 1.0) -> list[HullPart]:
        """Both nozzles for ``civilian.write_hull``, in the body frame; ``scale``: the built hull's over the authored one's."""
        return [HullPart(p.name, p.group, scaled_part(p, scale).mesh.translated(-np.asarray(offset)), np.zeros((0, 3)), f"{self.name}_r")
                for p in self.parts(style, group)]  # fmt: skip


@dataclass(frozen=True)
class DrumNozzle(BrakingNozzle):
    """A nozzle that closes the end of a drum ``drum_r`` in radius: the drum's rim, a dark floor sunk in it, and the bell in the middle."""

    drum_r: float = 0.0
    rim: float = 0.12  # the rim's width over the drum's radius
    sunk: float = 0.35  # how far the floor lies in, in mouth radii
    floor: str = "hull_dark"

    def mounted(self, style: Style) -> Mesh:
        inner, sunk, edge = (1.0 - self.rim) * self.drum_r, self.sunk * self.radius, style.material(self.housing)
        return lathe([(0.0, self.drum_r), (0.0, inner), (-sunk, inner), (-sunk, self.radius)], self.sides, [edge, edge, style.material(self.floor)],
                     creases={1, 2})


__all__ = ["PART", "BrakingNozzle", "DrumNozzle"]
