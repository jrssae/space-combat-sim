"""The Minbari Sharlin's hangar halls (docs/assets-capital/ships/minbari_sharlin.md, "Hangars"): the model has only slanted round pockets
where its two aftmost upper rib openings lie, so each is carried on inboard. A throat runs from the pocket's own rim to a framed door,
and behind the door lies a room as wide and high as the opening's clear box, with frames, deck strips and a shut inner door.

The room stays inside the clear box to the last face: the framework puts just those faces in the mesh the sun does not light
(``capital_bays.inside_halls``), and a wall half in and half out of it shows as light and dark wedges.

Frame: the Sharlin's own (1 600 m; x to starboard, y up, z aft). Everything is drawn to starboard and mirrored to port.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np


@dataclass(frozen=True)
class Opening:
    """One opening: the hub of its floor's fan of faces in the model, its clear box (middle y and z, size along the ship and up), and
    where the framed door stands."""

    hub: tuple[float, float, float]
    middle: tuple[float, float]
    clear: tuple[float, float]
    door_x: float


OPENINGS = {
    "aft": Opening((126.9, -105.0, 892.0), (-104.1, 890.5), (29.0, 17.0), 106.0),
    "fore": Opening((130.3, -107.1, 811.7), (-106.3, 811.0), (25.0, 16.5), 110.0),
}
BACK_X = 84.0  # how far from the middle plane the shut inner door stands
INSET_M = 0.02  # the room lies this far inside the clear box
JAMB_M, JAMB_OUT_M = 1.1, 1.6  # the door's frame: how broad, and how far it stands out
FRAME_M, FRAME_OUT_M = 0.9, 0.55  # the room's frames
WALL_OUT_M = 2.2  # the back wall stands this far before the shut door in it

# What a face of the hall is, by its place in the list :func:`room` gives.
THROAT, JAMB, WALL, DECK, FRAME, DOOR = "hall_throat", "hall_jamb", "hall", "hall_deck", "hall_frame", "hall_door"


def _quad(a: tuple, b: tuple, c: tuple, d: tuple) -> list[list[tuple]]:
    return [[a, b, c], [a, c, d]]


def _box(lo: tuple[float, float, float], hi: tuple[float, float, float], leave: str = "") -> list[list[tuple]]:
    """A block's faces, looking outward; ``leave`` names the sides that lie on a wall (``x``, ``Y`` ...; a capital is the high side)."""
    (x0, y0, z0), (x1, y1, z1) = lo, hi
    sides = {
        "x": _quad((x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0)), "X": _quad((x1, y0, z0), (x1, y1, z0), (x1, y1, z1), (x1, y0, z1)),
        "y": _quad((x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)), "Y": _quad((x0, y1, z0), (x0, y1, z1), (x1, y1, z1), (x1, y1, z0)),
        "z": _quad((x0, y0, z0), (x0, y1, z0), (x1, y1, z0), (x1, y0, z0)), "Z": _quad((x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)),
    }  # fmt: skip
    return [t for k, faces in sides.items() if k not in leave for t in faces]


def _bridge(outer: np.ndarray, inner: np.ndarray, middle: np.ndarray) -> np.ndarray:
    """Faces between two rings of points round one middle, given (y, z) turning the same way: the shorter way across at each step."""
    turn = [np.unwrap(np.arctan2(r[:, 1] - middle[0], r[:, 2] - middle[1])) for r in (outer, inner)]
    turn[1] += 2.0 * np.pi * np.round((turn[0][0] - turn[1][0]) / (2.0 * np.pi))
    first = int(np.abs(turn[1] - turn[0][0]).argmin())
    inner = np.roll(inner, -first, axis=0)
    a, b = np.append(turn[0], turn[0][0] + 2.0 * np.pi), np.append(np.roll(turn[1], -first), 0.0)
    b = np.unwrap(np.append(b[:-1], b[0]))
    b[-1] = b[0] + 2.0 * np.pi
    out, i, j = [], 0, 0
    while i < len(outer) or j < len(inner):
        if j == len(inner) or (i < len(outer) and a[i + 1] <= b[j + 1]):
            out.append([outer[i], outer[(i + 1) % len(outer)], inner[j % len(inner)]])
            i += 1
        else:
            out.append([outer[i % len(outer)], inner[(j + 1) % len(inner)], inner[j]])
            j += 1
    return np.array(out)


def _facing(tris: np.ndarray, towards: np.ndarray) -> np.ndarray:
    """The faces turned to look towards a point."""
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    away = ((towards - tris.mean(axis=1)) * n).sum(axis=1) < 0.0
    out = tris.copy()
    out[away] = tris[away][:, ::-1]
    return out


def _ring(y0: float, y1: float, z0: float, z1: float, x: float, parts: int = 4) -> np.ndarray:
    """A rectangle's points at ``x``, a few to a side so the throat's faces stay well shaped, turning from low z over high y."""
    at = np.arange(parts) / parts
    y = np.concatenate([y0 + (y1 - y0) * at, np.full(parts, y1), y1 + (y0 - y1) * at, np.full(parts, y0)])
    z = np.concatenate([np.full(parts, z0), z0 + (z1 - z0) * at, np.full(parts, z1), z1 + (z0 - z1) * at])
    return np.column_stack([np.full(4 * parts, x), y, z])


def bounds(o: Opening) -> tuple[float, float, float, float]:
    """The room's low and high y and z."""
    (y, z), (w, h) = o.middle, o.clear
    return y - 0.5 * h + INSET_M, y + 0.5 * h - INSET_M, z - 0.5 * w + INSET_M, z + 0.5 * w - INSET_M


def room(o: Opening, rim: np.ndarray) -> tuple[np.ndarray, list[str]]:
    """One hall to starboard, and what each of its faces is. ``rim`` is the ring of points where the model's own pocket ends."""
    y0, y1, z0, z1 = bounds(o)
    middle = np.array([0.5 * (y0 + y1), 0.5 * (z0 + z1)])
    faces: list[np.ndarray] = []
    kinds: list[str] = []

    def put(tris: list | np.ndarray, kind: str) -> None:
        faces.append(np.asarray(tris, dtype=float))
        kinds.extend([kind] * len(tris))

    # The throat, and the door's frame standing out of its end.
    door, out = o.door_x, o.door_x + JAMB_OUT_M
    order = np.argsort(np.arctan2(rim[:, 1] - middle[0], rim[:, 2] - middle[1]), kind="stable")
    wide = _ring(y0 - JAMB_M, y1 + JAMB_M, z0 - JAMB_M, z1 + JAMB_M, door)
    wide = wide[np.argsort(np.arctan2(wide[:, 1] - middle[0], wide[:, 2] - middle[1]), kind="stable")]
    ahead = np.array([200.0, *middle])
    put(_facing(_bridge(rim[order], wide, middle), np.array([out, *middle])), THROAT)
    front, back_ring = wide + np.array([JAMB_OUT_M, 0.0, 0.0]), _ring(y0, y1, z0, z1, out)
    back_ring = back_ring[np.argsort(np.arctan2(back_ring[:, 1] - middle[0], back_ring[:, 2] - middle[1]), kind="stable")]
    after = np.roll(np.arange(len(wide)), -1)
    side = np.concatenate([np.stack([wide, wide[after], front[after]], axis=1), np.stack([wide, front[after], front], axis=1)])
    put(_facing(side, np.array([door, *middle]))[:, ::-1], JAMB)
    put(_facing(_bridge(front, back_ring, middle), ahead), JAMB)

    # The room: its four walls run back from the frame's face.
    wall_x = BACK_X + WALL_OUT_M
    put(_quad((out, y0, z0), (wall_x, y0, z0), (wall_x, y0, z1), (out, y0, z1)), DECK)
    roof = _quad((out, y1, z0), (out, y1, z1), (wall_x, y1, z1), (wall_x, y1, z0))
    put(roof, WALL)
    put([np.asarray(tri)[::-1] for tri in roof], WALL)  # its upper side, seen from above between the ribs
    put(_quad((out, y0, z0), (out, y1, z0), (wall_x, y1, z0), (wall_x, y0, z0)), WALL)
    put(_quad((out, y0, z1), (wall_x, y0, z1), (wall_x, y1, z1), (out, y1, z1)), WALL)
    # Frames round the walls and the roof, and strips along the deck.
    for x in np.linspace(door - 3.0, wall_x + 4.0, 3):
        a, b = float(x) - 0.5 * FRAME_M, float(x) + 0.5 * FRAME_M
        put(_box((a, y0, z0), (b, y1, z0 + FRAME_OUT_M), "yYz"), FRAME)
        put(_box((a, y0, z1 - FRAME_OUT_M), (b, y1, z1), "yYZ"), FRAME)
        put(_box((a, y1 - FRAME_OUT_M, z0 + FRAME_OUT_M), (b, y1, z1 - FRAME_OUT_M), "YzZ"), FRAME)
    span = z1 - z0
    for share in (0.2, 0.44, 0.56, 0.8):
        z = z0 + share * span
        put(_box((wall_x, y0, z - 0.45), (out - 2.0, y0 + 0.22, z + 0.45), "xy"), FRAME)
    # The back wall: a lintel, two broad jambs with a rail each, and the shut door behind them in two leaves with bars across.
    d0, d1, top = z0 + 0.2 * span, z1 - 0.2 * span, y0 + 0.76 * (y1 - y0)
    put(_quad((wall_x, y0, z0), (wall_x, y1, z0), (wall_x, y1, d0), (wall_x, y0, d0)), WALL)
    put(_quad((wall_x, y0, d1), (wall_x, y1, d1), (wall_x, y1, z1), (wall_x, y0, z1)), WALL)
    put(_quad((wall_x, top, d0), (wall_x, y1, d0), (wall_x, y1, d1), (wall_x, top, d1)), WALL)
    put(_quad((wall_x, y0, d0), (wall_x, top, d0), (BACK_X, top, d0), (BACK_X, y0, d0)), FRAME)
    put(_quad((wall_x, y0, d1), (BACK_X, y0, d1), (BACK_X, top, d1), (wall_x, top, d1)), FRAME)
    put(_quad((wall_x, top, d0), (wall_x, top, d1), (BACK_X, top, d1), (BACK_X, top, d0)), FRAME)
    put(_quad((wall_x, y0, d0), (BACK_X, y0, d0), (BACK_X, y0, d1), (wall_x, y0, d1)), DECK)
    put(_quad((BACK_X, y0, d0), (BACK_X, top, d0), (BACK_X, top, d1), (BACK_X, y0, d1)), DOOR)
    mid = 0.5 * (d0 + d1)
    for lo, hi in ((mid - 0.35, mid + 0.35), (d0 + 0.24 * (d1 - d0) - 0.3, d0 + 0.24 * (d1 - d0) + 0.3), (d1 - 0.24 * (d1 - d0) - 0.3, d1 - 0.24 * (d1 - d0) + 0.3)):
        put(_box((BACK_X, y0, lo), (BACK_X + 0.6, top, hi), "xyY"), FRAME)
    for share in (0.34, 0.68):
        y = y0 + share * (top - y0)
        put(_box((BACK_X, y - 0.3, d0), (BACK_X + 0.35, y + 0.3, d1), "xzZ"), WALL)
    for lo, hi in ((z0 + 0.6, d0 - 0.9), (d1 + 0.9, z1 - 0.6)):  # lockers against the jambs, and a gallery over the door
        put(_box((wall_x, y0, lo), (wall_x + 1.8, y0 + 0.3 * (y1 - y0), hi), "xy"), FRAME)
    put(_box((wall_x, top + 0.8, z0 + 0.6), (wall_x + 1.5, top + 1.5, z1 - 0.6), "x"), FRAME)
    return np.concatenate(faces), kinds


__all__ = ["BACK_X", "DECK", "DOOR", "FRAME", "JAMB", "OPENINGS", "THROAT", "WALL", "Opening", "bounds", "room"]
