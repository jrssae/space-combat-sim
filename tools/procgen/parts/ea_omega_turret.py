"""The Omega's turret as the source model has it: an octagonal plate, a round lugged ring, and on it an open yoke of three side
plates holding a heavy barrel on its trunnion drum and a thin one beside it. Drawn for the starboard top gun of the fore ring in
the ship's frame (its pivot :data:`PIVOT`, firing ahead) and carried from there to the other seats. ``ea_omega_guns.py`` says where they are.
"""

from __future__ import annotations

from collections.abc import Sequence

import numpy as np

from ..core import collision as col
from . import ea_omega_gunworks as gw

PIVOT = np.array([60.065, 82.58, 424.205])
RING_XZ, RING_TOP_Y = (61.0, 422.9), 75.0  # the ring's middle on the plate, and the yoke's underside
# The yoke's side plates from the side (y, z), in two convex halves, and where the three stand across it (x).
FRONT = ((75.8, 408.4), (80.5, 408.4), (81.8, 409.3), (87.1, 425.0), (74.4, 425.0), (74.4, 409.8))
REAR = ((74.4, 425.0), (90.0, 425.0), (90.7, 426.6), (90.7, 432.7), (87.1, 440.0), (78.5, 440.0), (74.4, 432.7))
PLATES = ((46.3, 49.8), (55.6, 59.1), (71.1, 73.8))
HEAVY, THIN = (65.47, 83.58), (52.77, 86.17)  # the barrels' middles: x, y
TRUNNION = (83.6, 431.2)  # the drum the heavy barrel tilts on: y, z
HOUSE, DARK, BORE = "casing", "casing_dark", "bore"


def ring() -> list[gw.Piece]:
    """The turning ring with eight lugs round it."""
    x, z = RING_XZ
    outside = ((67.3, 0.0, DARK), (67.3, 15.1, DARK), (69.5, 14.3, HOUSE), (71.5, 13.4, DARK), (71.5, 9.4, DARK), (RING_TOP_Y, 9.4, DARK), (RING_TOP_Y, 0.0, DARK))
    lugs = []
    for k in range(8):
        turn = np.pi * k / 4.0
        out, along = np.array([np.cos(turn), np.sin(turn)]), np.array([-np.sin(turn), np.cos(turn)])
        corners = [(*(np.array([x, z]) + r * out + w * along), y) for r, ys in ((12.6, (67.3, 72.3)), (15.8, (67.3, 70.4))) for w in (-1.6, 1.6) for y in ys]
        lugs.append(gw.solid([(px, y, pz) for px, pz, y in corners], HOUSE))
    return [*gw.turned((x, 0.0, z), "y", outside, 16), *lugs]


def yoke() -> list[gw.Piece]:
    """The three side plates, the floor between them, the block closing the back, and the fittings on them."""
    x0, x1 = PLATES[0][0], PLATES[-1][1]
    plates = [gw.slab(half, "x", span, HOUSE) for span in PLATES for half in (FRONT, REAR)]
    floor = gw.block((x0 + 0.3, 74.6, 409.9), (x1 - 0.3, 76.2, 433.0), DARK)
    lip = gw.block((x0 + 0.3, 75.9, 408.7), (x1 - 0.3, 80.3, 411.6), HOUSE)
    back = gw.slab(((76.0, 433.2), (90.2, 433.2), (86.8, 439.7), (78.7, 439.7)), "x", (x0 + 0.3, x1 - 0.3), HOUSE)
    bosses = [piece for x in ((45.4, x0 + 0.2), (x1 - 0.2, 74.7)) for piece in gw.turned((0.0, *TRUNNION), "x", ((x[0], 0.0, DARK), (x[0], 2.3, DARK), (x[1], 2.3, DARK), (x[1], 0.0, DARK)), 8)]
    pads = [gw.block((a, 74.1, 421.3), (b, 78.0, 431.0), DARK) for a, b in ((45.5, x0 + 0.2), (x1 - 0.2, 74.6))]
    return [*plates, floor, lip, back, *bosses, *pads, gw.block((62.6, 88.8, 429.9), (70.1, 91.4, 433.4), DARK)]


def heavy_barrel() -> list[gw.Piece]:
    """The heavy barrel: a belled muzzle, a ringed tube, the receiver round its root and the drum it tilts on."""
    profile = ((418.0, 0.0, BORE), (418.0, 2.2, BORE), (401.5, 3.6, HOUSE), (401.5, 5.0, HOUSE), (402.0, 5.7, DARK), (404.0, 6.3, DARK), (405.9, 5.7, DARK), (407.0, 3.8, DARK),
               (409.4, 4.0, HOUSE), (411.1, 4.5, DARK), (431.2, 4.4, DARK), (431.2, 0.0, DARK))
    receiver = gw.block((60.2, 78.4, 425.6), (70.7, 88.8, 430.5), HOUSE)
    drum = gw.turned((0.0, *TRUNNION), "x", ((59.0, 0.0, DARK), (59.0, 5.3, DARK), (71.2, 5.3, DARK), (71.2, 0.0, DARK)), 10)
    return [*gw.turned((*HEAVY, 0.0), "z", profile, 14), receiver, *drum]


def thin_barrel() -> list[gw.Piece]:
    """The thin barrel beside it, out of a thicker sleeve."""
    profile = ((414.6, 0.0, BORE), (414.6, 0.8, HOUSE), (414.6, 1.3, HOUSE), (417.2, 1.3, HOUSE), (417.4, 2.3, HOUSE), (433.4, 2.3, HOUSE), (433.4, 0.0, HOUSE))
    return gw.turned((*THIN, 0.0), "z", profile, 8)


def _carry(points: np.ndarray, pivot: np.ndarray, up: float, ahead: float) -> np.ndarray:
    """Points of the drawn turret to another seat: over or under the ship, firing ahead or astern."""
    return (points - PIVOT) * (1.0, up, ahead) + pivot


def pieces(pivot: np.ndarray, up: float, ahead: float) -> list[gw.Piece]:
    """The turret on the seat at ``pivot``, standing ``up`` (1 or -1) and firing ahead (1) or astern (-1)."""
    flipped = up * ahead < 0.0
    out = []
    for tris, role in (*ring(), *yoke(), *heavy_barrel(), *thin_barrel()):
        t = _carry(tris, pivot, up, ahead)
        out.append((t[:, ::-1] if flipped else t, role))
    return out


def shapes(name: str, pivot: np.ndarray, up: float, ahead: float) -> list[col.Shape]:
    """What a shot meets: the ring, the yoke and the barrel. The barrel's shape reaches back over the pivot, where the gun's line of
    fire starts: from outside it, the turret's own barrel would stand in the line and the gun would never fire."""
    x0, x1 = PLATES[0][0], PLATES[-1][1]
    turn = np.arange(8) * np.pi / 4.0  # the ring's corners on its lugs
    round_ = lambda r, y: [(RING_XZ[0] + r * np.cos(a), y, RING_XZ[1] + r * np.sin(a)) for a in turn]  # noqa: E731
    thin_tip = (THIN[0], THIN[1] + 0.5, 415.0)  # it lies proud of the yoke's sloping front: a corner of the yoke's shape
    solids: Sequence[list] = (round_(15.8, 67.3) + round_(15.8, 70.4) + round_(12.9, 72.3) + round_(9.6, RING_TOP_Y),
                              [(x, y, z) for y, z in (*FRONT, *REAR) for x in (x0, x1)] + [thin_tip],
                              [(HEAVY[0] + r * np.cos(a), HEAVY[1] + r * np.sin(a), z) for a in turn for r, z in ((5.4, 401.6), (6.3, 404.0), (6.3, 431.0))])
    return [col.hull(f"{name}_{k}", _carry(np.array(p, dtype=float), pivot, up, ahead)) for k, p in enumerate(solids)]


__all__ = ["PIVOT", "heavy_barrel", "pieces", "ring", "shapes", "thin_barrel", "yoke"]
