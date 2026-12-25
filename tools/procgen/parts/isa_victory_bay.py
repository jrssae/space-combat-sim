"""The Victory's hangar: a hall in the blade under the neck, its door, and the deck and chin before it (docs/assets-capital/ships/isa_victory.md).

All of it is the source model's own at its own size: the deck runs from the chin under the boom's ten tubes to a door between the blade and
the neck, and the hall lies behind the door. Only three things are ours: a plain wall that closes the slot over the hall's back wall, the
lamps, and the cut between the door's two leaves along the model's seam (``isa_victory_door`` makes them move).

Craft fly out along the deck, dip with the chin and pass under the forward pod; the ones coming home take the same lane the other way.
How they lie and fly is :data:`BERTHS`, :data:`BEND_Z`, :data:`DIP_DEG` and :data:`ROUND_M`; what the hall, the deck and the door wear is
one table in the style (``styles/isa_victory.py``, ``HANGAR``).

Authored frame: the ship's (``isa_victory_hull``).
"""

from __future__ import annotations

from typing import NamedTuple

import numpy as np

from . import capital as cp
from . import capital_bays as bays
from .isa_whitestar_bay import split

NAME = "bay_fore"
LO, HI = np.array([-38.0, -311.2, 1395.25]), np.array([38.0, -259.0, 1583.0])  # the hall, behind the door's frame
END_Z = 1590.0  # the blade is the hangar's section ahead of here and the spine's behind it
DECK_Z, DECK_Y = (1117.0, 1395.25), (-311.5, -309.5)  # the flat deck before the door
CHIN_Z, CHIN_WIDE_M = 1117.0, 24.0  # ahead of here the deck slopes down to the chin's tip, between two low rims
FIGHTER, FIGHTERS, SHUTTLE = "starfury_ally", 12, "ea_atmo_shuttle"
LAMP = {"role": bays.BAY_LIGHT_ROLE, "colour": [0.86, 0.91, 1.0], "range_m": 150.0, "energy": 0.7, "attenuation": 0.8, "specular": 0.3, "steady": True}
PORCH_LAMP = {"role": bays.BAY_LIGHT_ROLE, "bay": NAME, "colour": [1.0, 0.89, 0.76], "range_m": 70.0, "energy": 1.4, "attenuation": 0.9, "specular": 0.3, "steady": True}
SLOT = (35.3, -273.6, -259.2, 1582.6)  # over the hall's back wall the model is open: half its width, its foot, its top and where the wall stands


# --- where craft lie and fly ------------------------------------------------------------------------------------------------------------
class Berth(NamedTuple):
    """A place craft launch from and come home to: whose it is, the craft it takes (none: any visitor that fits the door), how far to starboard
    it lies, and where: the height and place aft of a craft's middle, or of a visitor's stern on the deck. ``alone``: its craft needs the
    whole door. ``stands``: where its craft wait in sight, how far to starboard, up and aft of it."""

    use: str
    craft: str
    x: float
    y: float
    z: float
    alone: bool = False
    stands: tuple[tuple[float, float, float], ...] = ()


# The fighters wait on the deck before the door, under the roof there: three rows, each with one on the deck and one hanging above on both sides
# of the lane. One that launches comes over into the lane first, low or high.
ROWS_Z = (1334.0, 1356.0, 1378.0)
STAND_X, LOW_Y, HIGH_Y = 21.4, (-304.5, -305.4), (-290.4, -289.4)  # a lane's height and that of the craft beside it
LANE_Y = -297.5
BERTHS = (
    *(Berth("own", FIGHTER, 0.0, lane, z, False, tuple((s * STAND_X, round(y - lane, 3), 0.0) for s in (1.0, -1.0))) for z in ROWS_Z for lane, y in (LOW_Y, HIGH_Y)),
    Berth("own", SHUTTLE, 0.0, LANE_Y, 1480.0, True),
    Berth("visitor", "", 0.0, float(LO[1]), 1565.0, True),
)
# The lanes run level to here, then down by so much, the corner rounded: clear over the chin and under the forward pod.
BEND_Z, DIP_DEG, ROUND_M = 1080.0, 12.5, 600.0
# The way through the door and between the parked fighters, x to starboard and y in the ship's frame. The door's own gap is wider halfway up.
OPENING = ((13.7, -309.3), (14.7, -297.0), (13.7, -284.6), (-13.7, -284.6), (-14.7, -297.0), (-13.7, -309.3))
PORCH_Z, PORCH_Y = 1318.0, -284.0  # the deck is roofed from here to the door, under the boom's tubes: out of the sun

# --- the door ----------------------------------------------------------------------------------------------------------------------------
SEAM_Y = -292.35  # the upper leaf is over it and the lower one under it
UP_M, DOWN_M = 17.6, 18.3  # how far they slide: out of the opening, into the neck and into the blade
DOOR_AT, DOOR_M = (0.0, -291.9, 1393.84), (61.8, 36.9, 1.2)
OPEN_S = 3.5


def leaves(soup: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The door's upper and lower leaf from its one shell, each closed where the seam parts them."""
    low, high = split(soup, 1, SEAM_Y)
    (x0, _, z0), (x1, _, z1) = soup[..., :3].min(axis=(0, 1)), soup[..., :3].max(axis=(0, 1))
    edge = [(x0, SEAM_Y, z0), (x1, SEAM_Y, z0), (x1, SEAM_Y, z1), (x0, SEAM_Y, z1)]
    return np.concatenate([high, quad(*edge, (0.0, -1.0, 0.0))]), np.concatenate([low, quad(*edge, (0.0, 1.0, 0.0))])


# --- what is the hangar's among the model's faces --------------------------------------------------------------------------------------------
def cut(soup: np.ndarray) -> np.ndarray:
    """A shell round the hangar with no face across the hall's two ends, so each face is the hall's or the hull's."""
    for z in (LO[2], HI[2]):
        soup = np.concatenate(split(soup, 2, float(z)))
    return soup


def roles_of(name: str, soup: np.ndarray) -> np.ndarray:
    """The hangar's paint on each face of a shell, None where the hull goes on: the hall's floor and its walls and roof, the flat deck, and all of
    the door and its frame."""
    if name in ("door", "door_frame"):
        return np.full(len(soup), f"bay_{name.removeprefix('door_')}", dtype=object)
    c, up = soup[..., :3].mean(axis=1), soup[..., 4].mean(axis=1)
    hall = ((c > LO) & (c < HI)).all(axis=1)
    deck = (c[:, 2] > DECK_Z[0]) & (c[:, 2] < DECK_Z[1]) & (c[:, 1] > DECK_Y[0]) & (c[:, 1] < DECK_Y[1]) & (np.abs(c[:, 0]) < 32.0) & (up > 0.9)
    out = np.full(len(soup), None, dtype=object)
    out[hall] = np.where(up[hall] > 0.9, "bay_deck", "bay_metal")
    out[deck] = "bay_apron"
    return out


# --- ours ----------------------------------------------------------------------------------------------------------------------------------
def quad(a, b, c, d, way) -> np.ndarray:  # noqa: ANN001
    """Two faces looking along ``way``."""
    p = np.array([[a, b, c], [a, c, d]], dtype=float)
    way = np.asarray(way, dtype=float)
    if np.cross(p[0, 1] - p[0, 0], p[0, 2] - p[0, 0]) @ way < 0.0:
        p = p[:, ::-1]
    return np.concatenate([p, np.broadcast_to(way, p.shape)], axis=2)


def added() -> tuple[np.ndarray, np.ndarray]:
    """The hull's faces that are not the model's, (n, 3, 6), and the paint of each: the wall over the hall's back wall. What the hall is lined
    with is a model of its own (``isa_victory_hall``)."""
    half, foot, top, z = SLOT
    wall = quad((-half, foot, z), (half, foot, z), (half, top, z), (-half, top, z), (0.0, 0.0, -1.0))
    return wall, np.full(len(wall), "bay_metal", dtype=object)


def lined(name: str, soup: np.ndarray, roles: np.ndarray) -> np.ndarray:
    """Which faces of a shell the hall's lining stands in front of: the model's own floor and walls behind the door, left out of the hull."""
    c = soup[..., :3].mean(axis=1)
    return (name == "blade") & np.isin(roles, ("bay_metal", "bay_deck")) & (np.abs(c[:, 0]) < 36.5) & (c[:, 1] < -274.5)


def indoors(points: np.ndarray) -> np.ndarray:
    """Which of the hull's faces the roof over the deck and the hall keep the sun off, beside the hall's own: the deck there, the door and its frame."""
    p = np.asarray(points, dtype=float).reshape(-1, 3)
    return (np.abs(p[:, 0]) < 36.0) & (p[:, 2] > PORCH_Z) & (p[:, 2] < LO[2] + 1.0) & (p[:, 1] > DECK_Y[0] - 1.0) & ((p[:, 1] < PORCH_Y) | (p[:, 2] > 1392.0))


def lane(z: np.ndarray, y: float = LANE_Y) -> np.ndarray:
    """The height of a lane at places along the ship, for a craft whose middle leaves its berth at ``y``."""
    dip = np.radians(DIP_DEG)
    start = BEND_Z + ROUND_M * np.tan(0.5 * dip)  # where the rounding begins
    end = start - ROUND_M * np.sin(dip)
    z = np.asarray(z, dtype=float)
    round_ = ROUND_M - np.sqrt(np.maximum(ROUND_M**2 - np.clip(start - z, 0.0, start - end) ** 2, 0.0))
    return y - round_ - np.maximum(end - z, 0.0) * np.tan(dip)


def points() -> list[cp.Hardpoint]:
    """The hangar, its door and its two lamps. Craft go out ahead."""
    z, middle = float(LO[2]), 0.5 * (LO[1] + HI[1])
    w, h, depth = (float(v) for v in HI - LO)
    out, up = (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)
    dip = np.radians(DIP_DEG)
    bay = {bays.EXIT: (0.0, middle - h / 6.0, z), "mouth_m": [round(w, 3), round(h, 3)], "depth_m": round(depth, 3), "craft": FIGHTER, "capacity": FIGHTERS, "berths": len(BERTHS),
           "berth_use": [b.use for b in BERTHS], "berth_craft": [b.craft for b in BERTHS], "berth_across_m": [b.x for b in BERTHS], "berth_run_m": [round(b.z - z, 3) for b in BERTHS],
           "berth_height_m": [round(b.y - middle, 3) for b in BERTHS], "berth_alone": [b.alone for b in BERTHS],
           "berth_stands": [[list(at) for at in b.stands] for b in BERTHS], "porch_m": round(z - PORCH_Z, 3), "break_up": -1,
           "lane": {"bend_m": round(z - BEND_Z, 3), "out": [0.0, round(-float(np.sin(dip)), 6), round(-float(np.cos(dip)), 6)], "round_m": ROUND_M},
           "aperture_outline": [[x, round(y - float(LO[1]), 3)] for x, y in OPENING], "visitors": True}  # fmt: skip
    door = {"kind": "plates", "size_m": list(DOOR_M), "roll_s": OPEN_S}
    return [cp.Hardpoint(NAME, cp.BAY, (0.0, middle - h / 6.0, z + 0.5 * depth), out, up, bay), cp.Hardpoint(f"{NAME}_door", cp.DOOR, DOOR_AT, out, up, door),
            cp.Hardpoint(f"{NAME}_light", cp.LIGHT, (0.0, -281.0, z + 0.45 * depth), (0.0, -1.0, 0.0), (0.0, 0.0, 1.0), dict(LAMP)),
            cp.Hardpoint(f"{NAME}_porch_light", cp.LIGHT, (0.0, -289.0, ROWS_Z[1]), (0.0, -1.0, 0.0), (0.0, 0.0, 1.0), dict(PORCH_LAMP))]  # fmt: skip


__all__ = ["BEND_Z", "BERTHS", "CHIN_WIDE_M", "CHIN_Z", "DECK_Z", "DIP_DEG", "DOOR_AT", "DOWN_M", "END_Z", "HI", "LANE_Y", "LO", "NAME", "OPENING", "PORCH_Z", "ROUND_M", "ROWS_Z", "SEAM_Y", "UP_M", "added", "cut", "indoors", "lane", "leaves", "lined", "points", "quad", "roles_of"]
