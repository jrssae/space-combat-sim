"""What is painted and lit on Earthforce One: the seal on the saucer's face in the light of its own flood lamp, the pale spokes of plating round it,
the blue wedges to either side, the wings' cells, the seams on the columns, and the red lights on the wings, which burn steadily.

Fields take points and normals in the authored frame (x to starboard, y up, z aft from the bow, m) and give 0 to 1.
"""

from __future__ import annotations

import dataclasses
import math

import numpy as np

from ..core import hull_decals
from ..core.color import capture_albedo
from ..core.markings import Marking
from ..core.plating import value_noise
from ..core.portable_math import hypot
from ..styles import Style
from . import capital as cp
from . import capital_fittings as fittings
from . import capital_lofts as lofts
from . import ea_earthforce_one as hull
from . import ea_earthforce_one_source as source
from .ea_hyperion_marks import Flood, _linear

S = source.M_PER_U
SEAL_R_U, SEAL_M = 106.0, 24.0  # how far out the seal's middle stands, and how large it is
FACE = ((-151.4, 85.3), (-148.3, 126.5))  # the gray face's inner and outer edge: length, distance from the axis
STRIPS, STRIP_U, STRIP_STRENGTH = 15, 3.6, 0.45  # the paler strips across the face and the saucer's back
WEDGE_U = (3.0, 11.5)  # half the blue wedges' height at the face's inner and outer edge
PALE, BLUE, SEAM = 0xDCD6E2, 0x2470EC, 0x23232B
CELL_M = (4.6, 3.1)  # a wing cell along the ship and out along the wing
FLOOD_WHITE = (246, 246, 255)
RED_RANGE_M, RED_GLOW_M = 260.0, 2.6


def _soft(inside_m: np.ndarray, edge_m: float = 0.12) -> np.ndarray:
    return np.clip(inside_m / (2.0 * edge_m) + 0.5, 0.0, 1.0)


def _round(p: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """How far from the axis points stand, in the model's units, and how far round from the top, in turns."""
    return hypot(p[:, 0], p[:, 1]) / S, np.arctan2(p[:, 0], p[:, 1]) / (2.0 * math.pi)


def strips(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The paler strips, one behind each block of windows' gaps, over the gray face and the gray backs."""
    r, turn = _round(p)
    k = turn * STRIPS + 0.5
    off = np.abs(k - np.round(k)) / STRIPS * 2.0 * math.pi * r * S
    front = (r > FACE[0][1]) & (r < FACE[1][1]) & (n[:, 2] < -0.5)
    back = (r > 74.0) & (n[:, 2] > 0.3)
    return _soft(0.5 * STRIP_U * S - off) * (front | back) * STRIP_STRENGTH


def wedges(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The blue wedges that open outward across the face, to port and to starboard."""
    r, _ = _round(p)
    half = np.interp(r, [FACE[0][1], FACE[1][1]], WEDGE_U) * S
    return _soft(half - np.abs(p[:, 1])) * (r > FACE[0][1] + 0.8) * (r < FACE[1][1] + 1.0) * (n[:, 2] < -0.5)


def seams(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Fine dark rings round the gray backs of the saucer and the disc behind it."""
    r, _ = _round(p)
    near = np.min([np.abs(r - at) for at in (62.0, 84.0, 144.0, 158.0, 172.0)], axis=0) * S
    return _soft(0.16 - near, 0.08) * (n[:, 2] > 0.3) * 0.5


def _wing_place(p: np.ndarray, level: bool) -> tuple[np.ndarray, np.ndarray]:
    return np.abs(p[:, 0] if level else p[:, 1]), p[:, 2]


def cells(level: bool, line: bool):  # noqa: ANN201 - a field over points and normals
    """A wing's cells: the thin dark lines between them, or how much darker each is than the paint."""
    def field(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        out, along = _wing_place(p, level)
        flat = np.abs(n[:, 1] if level else n[:, 0]) > 0.9
        i, j = np.floor(along / CELL_M[0]), np.floor(out / CELL_M[1])
        if line:
            a = np.minimum(along - i * CELL_M[0], (i + 1.0) * CELL_M[0] - along)
            b = np.minimum(out - j * CELL_M[1], (j + 1.0) * CELL_M[1] - out)
            return _soft(0.11 - np.minimum(a, b), 0.07) * flat * 0.45
        spot = np.column_stack([i * 3.7 + 0.5, j * 5.3 + 0.5, np.full(len(p), 11.0 if level else 47.0)])
        return value_noise(spot, 2.3, 71) * flat * 0.35
    return field


def column_seams(p: np.ndarray, _n: np.ndarray) -> np.ndarray:
    """Fine rings round the columns, where their drums are joined."""
    joins = np.array([source.z_of(u) for u in (34.0, 44.0, 54.0, 64.0, 78.0, 91.0, 105.0, 114.0, 122.0)])
    return _soft(0.14 - np.abs(p[:, 2][:, None] - joins).min(axis=1), 0.08) * 0.55


def _seal_place() -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """The middle of the seal on the face, the way off it, and the way up along it."""
    (u0, r0), (u1, r1) = FACE
    z0, z1 = source.z_of(u0), source.z_of(u1)
    up = np.array([0.0, (r1 - r0) * S, z1 - z0])
    up /= np.linalg.norm(up)
    off = np.array([0.0, up[2], -up[1]])
    share = (SEAL_R_U - r0) / (r1 - r0)
    return np.array([0.0, SEAL_R_U * S, z0 + share * (z1 - z0)]) + 0.12 * off, off, up


def flood() -> Flood:
    """The lamp on the end of the top spoke, shining up over the seal and the blue above it."""
    y, z = 82.0 * S, source.z_of(-171.0)
    return Flood("flood_seal", (0.0, y, z), (0.0, 113.0 * S, source.z_of(-149.5)), 31.0, 6.0, 62.0, FLOOD_WHITE, 2.4, parts=("saucer",), centre=True, section="saucer")


def seal() -> cp.Hardpoint:
    at, off, up = _seal_place()
    return fittings.hull_image("mark_seal", tuple(at), tuple(off), tuple(up), hull_decals.SEAL, SEAL_M, SEAL_M, flood().glow(at, off, up))


def lights(s: Style) -> list[tuple[str, cp.Module]]:
    """The flood's lamp on its arm, and each wing's two red lights: a lamp, and a glow the game draws so it is seen from far off."""
    f = flood()
    arm = hull.part("flood_arm", hull.block((-0.5, f.lamp[1] - 2.0, f.lamp[2] - 0.5), (0.5, f.lamp[1] - 0.6, source.z_of(-152.0))), "works", s, skin=cp.SKIN_FITTING)
    out = [("saucer", arm), ("saucer", lofts.greeble(fittings.lamp("flood_seal_lamp", "flood", (0.92, 0.92, 1.0), f.range_m, 1.8)).mounted(f.lamp, tuple(f.direction())))]
    for turn, q in enumerate(hull.QUARTERS):
        for name, at, way in hull.red_lights(turn):
            forward = (0.0, 0.0, -1.0) if abs(way[2]) < 0.5 else (0.0, 1.0, 0.0)
            lamp = fittings.lamp(name, "beacon", hull.RED, RED_RANGE_M, 1.5).mounted(tuple(at), tuple(way), forward)
            glow = fittings.tip_light(f"{name}_glow", at + 0.8 * way, way, hull.RED, RED_GLOW_M, 0.6)
            out.append((f"wing_{q}", dataclasses.replace(lamp, hardpoints=(*lamp.hardpoints, glow))))
    return out


def markings() -> tuple[tuple[str, Marking], ...]:
    """Everything painted or lit in the hull's maps, by the part it lies on."""
    pale, blue, seam = (capture_albedo(c) for c in (PALE, BLUE, SEAM))
    out = [("saucer", Marking.paint("saucer", pale, strips, placed=True)), ("saucer", Marking.paint("saucer", blue, wedges, placed=True)),
           ("saucer", Marking.paint("saucer", seam, seams, placed=True)), ("back_disc", Marking.paint("back_disc", pale, strips, placed=True)),
           ("back_disc", Marking.paint("back_disc", seam, seams, placed=True))]
    for turn, q in enumerate(hull.QUARTERS):
        name = f"wing_{q}"
        out += [(name, Marking.paint(name, seam, cells(turn % 2 == 1, False), placed=True)), (name, Marking.paint(name, seam, cells(turn % 2 == 1, True), placed=True))]
        out.append((f"column_{q}", Marking.paint(f"column_{q}", seam, column_seams, placed=True)))
    f = flood()
    out.append(("saucer", Marking.flood("saucer", f.lamp, tuple(f.direction()), f.outer_deg, f.inner_deg, f.range_m, _linear(f.colour), f.strength)))
    return tuple(out)


__all__ = ["SEAL_M", "flood", "lights", "markings", "seal", "strips", "wedges"]
