"""The Victory's hangar in the ventral pod's aft end (docs/assets-capital/ships/isa_victory.md): the hall, its lamp and its door.

The source model has nine bars on a flat plate there and nothing behind them. The game draws the bars as the door, so they and the plate
are taken off the hull (:func:`cleared`), and what the pod's shells have inside the hall's room is cut out of it.

Authored frame: the ship's (``isa_victory_hull``).
"""

from __future__ import annotations

import numpy as np

from . import capital as cp
from . import capital_bays as bays
from ..core.portable_math import hypot
from .isa_whitestar_bay import split

NAME = "bay_aft"
LO, HI = np.array([-37.0, -475.0, 2488.0]), np.array([37.0, -366.0, 2608.0])  # the hall
MOUTH_AT = (0.0, -419.65, 2617.0)  # the shut door's middle
MOUTH_M = (71.0, 106.0)
FIGHTER, FIGHTERS, SHUTTLE, SHUTTLES = "starfury_ally", 12, "ea_atmo_shuttle", 2
LAMP = {"role": bays.BAY_LIGHT_ROLE, "colour": [0.74, 0.84, 1.0], "range_m": 240.0, "energy": 9.0, "attenuation": 0.7, "specular": 0.4}

# --- the door -------------------------------------------------------------------------------------------------------------------------
# Nine slats, each a plate with a proud bar along its middle. They lie on the source's bars, whose lengths follow the opening.
SLATS = 9
BAR_LENGTHS_M = (49.2, 65.2, 70.2, 70.8, 70.8, 70.2, 68.4, 64.4, 57.2)  # from the lowest up
BAR_M = (4.65, 5.0)  # a bar's height, and how far it stands out of its plate
PLATE_M = 1.6
DOOR_COLOR = [0.36, 0.39, 0.46]  # the hull's panels, sRGB
ROLL_S = 5.0
_SLATS_LO, _SLATS_HI = np.array([-39.0, -476.0, 2612.0]), np.array([39.0, -364.0, 2622.0])


def is_door(soup: np.ndarray) -> bool:
    """Whether a shell is one of the source's bars or the plate behind them."""
    p = soup[..., :3].reshape(-1, 3)
    return bool((p > _SLATS_LO).all() and (p < _SLATS_HI).all())


def cleared(soup: np.ndarray, lo: np.ndarray = LO, hi: np.ndarray = HI) -> np.ndarray:
    """A shell without what lies in the hall's room, cut exactly at its walls."""
    p = soup[..., :3]
    near = ((p.min(axis=1) < hi) & (p.max(axis=1) > lo)).all(axis=1)
    kept, left = [soup[~near]], soup[near]
    for axis in range(3):
        for at, outside in ((lo[axis], 0), (hi[axis], 1)):
            if len(left):
                parts = split(left, axis, float(at))
                kept.append(parts[outside])
                left = parts[1 - outside]
    return np.concatenate(kept)


# --- the hall ---------------------------------------------------------------------------------------------------------------------------
FRAMES, FRAME_M = 6, (2.2, 2.6)  # the ribs round the hall, how far they stand out and how long they are
FOLDED_Z = HI[2] - 36.0  # the open door's halves lie along the walls as far in as this
GALLERIES_Y, GALLERY_M = (-447.0, -412.0), (5.0, 1.6)  # the walkways along both walls, their width and thickness


def _quad(a, b, c, d, way) -> np.ndarray:  # noqa: ANN001
    """Two faces looking along ``way``."""
    p = np.array([[a, b, c], [a, c, d]], dtype=float)
    way = np.asarray(way, dtype=float)
    if np.cross(p[0, 1] - p[0, 0], p[0, 2] - p[0, 0]) @ way < 0.0:
        p = p[:, ::-1]
    return np.concatenate([p, np.broadcast_to(way, p.shape)], axis=2)


def _box(lo, hi, inward: bool = False, leave: tuple[tuple[int, int], ...] = ()) -> np.ndarray:  # noqa: ANN001
    """A box's sides, seen from outside or from inside, less those ``leave`` names (axis, 0 low or 1 high)."""
    ends, out = np.array([lo, hi], dtype=float), []
    for axis in range(3):
        u, v = (axis + 1) % 3, (axis + 2) % 3
        for side in (0, 1):
            if (axis, side) in leave:
                continue
            ring = []
            for i, j in ((0, 0), (1, 0), (1, 1), (0, 1)):
                q = np.empty(3)
                q[axis], q[u], q[v] = ends[side, axis], ends[i, u], ends[j, v]
                ring.append(q)
            way = np.zeros(3)
            way[axis] = (1.0 if side else -1.0) * (-1.0 if inward else 1.0)
            out.append(_quad(*ring, way))
    return np.concatenate(out)


def _front(rim: np.ndarray) -> np.ndarray:
    """The hall's front wall seen from inside: from the opening's outline (x, y) out to the hall's own."""
    middle = np.array([0.0, MOUTH_AT[1]])
    turns = np.arctan2(*(rim - middle).T[::-1])
    order = np.argsort(turns)
    rim, turns = rim[order], turns[order]
    corners = np.array([(x, y) for x in (LO[0], HI[0]) for y in (LO[1], HI[1])])
    angles = np.unique(np.concatenate([turns, np.arctan2(*(corners - middle).T[::-1])]))
    way = np.column_stack([np.cos(angles), np.sin(angles)])
    with np.errstate(divide="ignore"):
        reach = np.minimum(np.where(way[:, 0] > 0, HI[0], LO[0]) / way[:, 0], (np.where(way[:, 1] > 0, HI[1], LO[1]) - middle[1]) / way[:, 1])
    far = hypot(*(rim - middle).T)
    inner = np.minimum(np.interp(angles, turns, far, period=2.0 * np.pi), reach)
    a, b, z = middle + inner[:, None] * way, middle + reach[:, None] * way, HI[2] - 0.1
    k = np.arange(len(angles))
    return np.concatenate([_quad((*a[i], z), (*b[i], z), (*b[j], z), (*a[j], z), (0.0, 0.0, -1.0)) for i, j in zip(k, np.roll(k, -1), strict=True)])


def hall(rim: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The hall's faces with normals, (n, 3, 6), and the paint of each. ``rim`` is the opening's outline."""
    parts: list[tuple[str, np.ndarray]] = [("bay_metal", _box(LO, HI, inward=True, leave=((2, 1), (1, 0)))), ("bay_metal", _front(rim))]
    deck = _box(LO, HI, inward=True)
    parts.append(("bay_deck", deck[deck[:, 0, 4] > 0.5]))
    out, long = FRAME_M
    for z in np.linspace(LO[2] + 6.0, FOLDED_Z - 2.0 * long, FRAMES):
        z0, z1 = float(z), float(z) + long
        for s in (0, 1):
            x = (LO[0], LO[0] + out) if s == 0 else (HI[0] - out, HI[0])
            parts.append(("bay_deck", _box((x[0], LO[1], z0), (x[1], HI[1], z1), leave=((0, s), (1, 0), (1, 1)))))
        parts.append(("bay_deck", _box((LO[0] + out, HI[1] - out, z0), (HI[0] - out, HI[1], z1), leave=((1, 1), (0, 0), (0, 1)))))
    wide, thick = GALLERY_M
    for y in GALLERIES_Y:
        for s in (-1.0, 1.0):
            x = sorted((s * HI[0], s * (HI[0] - wide)))
            parts.append(("bay_metal", _box((x[0], y, LO[2]), (x[1], y + thick, FOLDED_Z), leave=((2, 0), (0, 1 if s > 0 else 0)))))
            edge = s * (HI[0] - wide - 0.05)  # a line of light along the walkway's edge
            parts.append(("bay_lamp", _quad((edge, y + 0.5, LO[2] + 2.0), (edge, y + 1.1, LO[2] + 2.0), (edge, y + 1.1, FOLDED_Z - 2.0), (edge, y + 0.5, FOLDED_Z - 2.0), (-s, 0.0, 0.0))))
    for x in (-13.0, 13.0):
        parts.append(("bay_metal", _box((x - 1.2, LO[1], LO[2] + 4.0), (x + 1.2, LO[1] + 0.7, HI[2] - 4.0), leave=((1, 0),))))  # the launch rails
        parts.append(("bay_lamp", _box((x - 1.5, HI[1] - out - 0.8, LO[2] + 8.0), (x + 1.5, HI[1] - out, FOLDED_Z - 6.0), leave=((1, 1),))))  # the roof's lamps
    z = float(LO[2])  # a tall inner door in the back wall
    parts += [("bay_deck", _box((-24.0, LO[1], z), (24.0, -404.0, z + 1.5), leave=((2, 0), (1, 0)))), ("bay_lamp", _box((-24.0, -402.6, z), (24.0, -401.6, z + 0.8), leave=((2, 0),)))]
    parts += [("bay_metal", _box((x, LO[1] + 2.0, z + 1.5), (x + 21.0, -406.0, z + 2.6), leave=((2, 0),))) for x in (-22.0, 1.0)]
    return np.concatenate([p for _, p in parts]), np.concatenate([np.full(len(p), role, dtype=object) for role, p in parts])


def rim_of(shells: list[np.ndarray]) -> np.ndarray:
    """The opening's outline where the hall begins, (n, 2), from the pod's shells round it."""
    p = np.concatenate([s[..., :3].reshape(-1, 3) for s in shells])
    p = p[(np.abs(p[:, 2] - HI[2]) < 1.0) & (np.abs(p[:, 0]) < 37.0) & (p[:, 1] > -478.0) & (p[:, 1] < -362.0)][:, :2]
    return np.unique(np.round(p, 1), axis=0)


def points() -> list[cp.Hardpoint]:
    """The hangar, its door and its lamp. Craft go out astern."""
    x, y, z = 0.0, 0.5 * (LO[1] + HI[1]), float(HI[2])
    w, h, depth = (float(v) for v in HI - LO)
    out, up = (0.0, 0.0, 1.0), (0.0, 1.0, 0.0)
    bay = {bays.EXIT: (x, y - h / 6.0, z), "mouth_m": [w, h], "depth_m": depth, "craft": FIGHTER, "capacity": FIGHTERS, "berths": SHUTTLES, "berth_craft": [SHUTTLE], "visitors": True}
    door = {"kind": "blind", "size_m": [*MOUTH_M, PLATE_M], "slats": SLATS, "widths_m": list(BAR_LENGTHS_M), "bar_m": list(BAR_M), "colour": DOOR_COLOR, "roll_s": ROLL_S}
    return [cp.Hardpoint(NAME, cp.BAY, (x, y - h / 6.0, z - 0.5 * depth), out, up, bay), cp.Hardpoint(f"{NAME}_door", cp.DOOR, MOUTH_AT, out, up, door),
            cp.Hardpoint(f"{NAME}_light", cp.LIGHT, (x, HI[1] - 22.0, z - 0.45 * depth), (0.0, -1.0, 0.0), (0.0, 0.0, 1.0), dict(LAMP))]  # fmt: skip


__all__ = ["HI", "LO", "MOUTH_AT", "MOUTH_M", "NAME", "SLATS", "cleared", "hall", "is_door", "points", "rim_of"]
