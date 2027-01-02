"""The Omega's gun houses (M10-T68, the spec's ``gun_houses`` region): twelve in three rings of four at z 424, 1 016 and 1 139,
each a house on a platform over a spine's corner, all measured from the Agamemnon. Each house is a turret's seat (:func:`seats`):
the pulse turrets (``assets/ea_omega.py``) are these houses themselves, drawn by ``ea_omega_turret.py`` at the model's sizes (what turns is a model of its own), their pivots on their rings' middles, so no second turret
is ever drawn over one (the maintainer, 2026-12-03: turrets only where the model has them). Also the numbers the other weapon
mounts take their places from: the red pod grids (missiles and interceptors on them) and the greeble wrapper.
Frame and numbers as ``parts/ea_omega.py``'s.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from ..core.geometry import Mesh
from ..styles import Style
from . import capital as cp
from . import ea_omega as om
from . import ea_omega_gunworks as gw
from . import ea_omega_loft as loft
from . import ea_omega_turret as turret

REGION = "gun_houses"
# The red pod grids on the spines' flanks (two rows a flank, six to a grid): a pod's radius, how far out it stands, its base,
# its rows' height, the pitch along a grid and the count; each grid's name, section and first pod's z (the Agamemnon's).
POD_R, POD_OUT, POD_BASE, POD_ROW_Y, POD_PITCH, POD_COUNT = 4.7, 65.2, (62.3, 13.0), 9.0, 14.12, 6
POD_GRIDS = (("pods_fore_r", "spine_fore", 381.8), ("pods_mid_r", "magazine", 985.8), ("pods_aft_r", "spine_aft", 1108.4))


def greeble(name: str, meshes: list[Mesh], section: str, side: str = cp.CENTRE) -> cp.Module:
    """``meshes`` as one greeble part in ``section``: drawn and painted, shots pass through it."""
    mesh = Mesh.concatenate(meshes)
    part = cp.Part(name, mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), "")
    return cp.Module(part, (), (), None, side, 1.0, section, cp.SKIN_FITTING, False)


@dataclass(frozen=True)
class Seat:
    """A gun house the Agamemnon shows: ``pivot`` its house's middle (where the turret's mount stands), ``up`` off the spine's
    corner, ``forward`` the way its gun points at rest; ``pieces`` its measured boxes (platform, house, gun block and fittings)."""

    name: str
    pivot: np.ndarray
    up: tuple[float, float, float]
    forward: tuple[float, float, float]
    pieces: tuple[tuple[float, ...], ...]


RING_GAP_M = 50.0  # the rings of houses stand further apart than this along the spine
RINGS = ("fore", "mid", "aft")


def _volume(p: tuple[float, ...]) -> float:
    return float(np.prod(np.subtract(p[3:6], p[0:3])))


def seats() -> list[Seat]:
    """The starboard gun houses (the port ones are their twins), top and low in each ring, fore to aft: every piece of the measured
    ``gun_houses`` region on the starboard side, grouped by deck and ring. The biggest piece of a group is its house; the gun block
    reaching out past the house's end says which way it points (the aft ring's point aft, as the Agamemnon's)."""
    pieces = [tuple(float(v) for v in p) for p in loft.region(REGION)["pieces"] if 0.5 * (p[0] + p[3]) > 0.0]
    zs = sorted(0.5 * (p[2] + p[5]) for p in pieces)
    starts = [zs[0], *(b for a, b in zip(zs, zs[1:]) if b - a > RING_GAP_M)]
    ring = lambda p: sum(0.5 * (p[2] + p[5]) >= z for z in starts) - 1  # noqa: E731
    out = []
    for k, tag in enumerate(RINGS):
        for deck, sign in (("top", 1.0), ("low", -1.0)):
            group = tuple(p for p in pieces if ring(p) == k and np.sign(p[1] + p[4]) == sign)
            house = max(group, key=_volume)
            lo, hi = np.array(house[0:3]), np.array(house[3:6])
            inside = [p for p in group if p is not house and lo[1] <= 0.5 * (p[1] + p[4]) <= hi[1]]
            gun = max(inside, key=_volume)
            fore = gun[2] < lo[2]
            out.append(Seat(f"pulse_{tag}_{deck}", 0.5 * (lo + hi), (0.0, sign, 0.0), (0.0, 0.0, -1.0 if fore else 1.0), group))
    return out


def seat_module(seat: Seat, s: Style) -> cp.Module:
    """What stands still of a gun house's turret, with its collision."""
    way = (seat.pivot, seat.up[1], -seat.forward[2])
    return cp.module(seat.name, gw.mesh(turret.pieces(*way), s), turret.shapes(seat.name, *way), skin=cp.SKIN_FITTING)


def mount_at(seat: Seat) -> np.ndarray:
    """Where the turret on a seat turns, and so where the weapons in it stand."""
    return turret.axis(seat.pivot, seat.up[1], -seat.forward[2])


def turning(seat: Seat, side: float = 1.0) -> dict:
    """What a weapon's mount on a seat (``side`` -1: on its port twin) says of the model that turns there."""
    way = 1.0 if seat.forward[2] < 0.0 else -1.0
    arc = {"side": "round", "from_deg": -180.0, "to_deg": 180.0, "rest_deg": 0.0 if way > 0.0 else 180.0, "tilt_deg": list(turret.TILT_DEG), "barrels_meet": True}
    return {"rig": turret.RIGS[turret.hand(seat.up[1], way, side)], "rig_up": list(seat.up), "arc": arc}


def _key(p) -> tuple[float, ...]:
    """A piece to the metre: the port pieces are the starboard ones mirrored, give or take a few centimetres."""
    return tuple(round(float(v)) for v in p)


def modules(s: Style) -> list[cp.Module]:
    """The region's measured fittings that are no gun house's (none today: every piece is a seat's, :func:`seats`), by section."""
    seated = {_key(p) for seat in seats() for p in seat.pieces}
    rest = [p for p in loft.region(REGION)["pieces"] if _key((abs(p[3]), p[1], p[2], abs(p[0]), *p[4:])) not in seated and _key(p) not in seated]
    return om.fitting_list("gun_house_fittings", rest, s, roles=om.DARK) if rest else []


__all__ = ["POD_BASE", "POD_COUNT", "POD_GRIDS", "POD_OUT", "POD_PITCH", "POD_R", "POD_ROW_Y", "RINGS", "Seat", "greeble", "modules", "mount_at", "seat_module", "seats", "turning"]
