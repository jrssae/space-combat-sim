"""The Minbari Sharlin's nineteen beams and its tractor beam, each on a bulb the source model shows; the hull draws the bulbs, this file
holds only the seats (docs/assets-capital/ships/minbari_sharlin.md, "Guns").

* six main beams on the eight biggest bulbs: two on the bow, one on each ventral fin's pod, and a pair in each upper lobe's stern end,
  whose two bulbs fire as one;
* twelve small beams: four on the bow plate, two on the chin, two on each side vane, one on each aft vane;
* the dish, a thirteenth small beam.

Nothing turns: a beam leaves its bulb anywhere within its arc, the widest cone the hull leaves clear
(``tools/refview/minbari_sharlin_guns.py`` sweeps it).
"""

from __future__ import annotations

import functools
import json
from typing import NamedTuple

from . import capital as cp
from . import minbari_sharlin_source as source

MAIN, SMALL = "main", "small"
ARCS_FILE = source.DATA / "arcs.json"
Vec3 = tuple[float, float, float]


class Kind(NamedTuple):
    """One kind of beam: its weapon, its reach, half its width and its lens on the bulb (m)."""

    weapon: str
    range_m: float
    half_width_m: float
    aperture_m: float


KINDS = {MAIN: Kind("minbari_neutron_cannon", 9000.0, 2.5, 9.0), SMALL: Kind("minbari_fusion_cannon", 3000.0, 0.8, 4.0)}
AHEAD, ASTERN = (0.0, 0.0, -1.0), (0.0, 0.0, 1.0)
OFF_M = 4.0  # a beam starts this far off its bulb's tip


class Seat(NamedTuple):
    """One beam: where it leaves the ship, the way it points at rest and how far it swings (half angle). ``bulbs`` are the tips it is drawn
    from: a pair that fires as one has two, and its muzzle stands between them."""

    name: str
    kind: str
    module: str
    forward: Vec3
    bulbs: tuple[Vec3, ...]
    arc_deg: float = 0.0

    @property
    def muzzle(self) -> Vec3:
        n = len(self.bulbs)
        way = self.forward[2]
        z = max(b[2] * way for b in self.bulbs) * way + OFF_M * way
        return (sum(b[0] for b in self.bulbs) / n, sum(b[1] for b in self.bulbs) / n, z)


# The bulbs' tips as measured on the model, starboard; port mirrors a name that ends in ``_r``.
_SEATS = (
    Seat("main_bow_top", MAIN, "stalk_1", AHEAD, ((0.0, -84.5, 37.4),)),
    Seat("main_bow_low", MAIN, "stalk_1", AHEAD, ((0.0, -127.5, 85.8),)),
    Seat("main_pod_r", MAIN, "pod_r", AHEAD, ((168.5, -591.5, 437.7),)),
    Seat("main_stern_r", MAIN, "stalk_8_r", ASTERN, ((122.0, 132.5, 1174.7), (122.0, 164.5, 1139.5))),
    Seat("small_bow_top_r", SMALL, "stalk_2", AHEAD, ((25.5, -192.5, 214.3),)),
    Seat("small_bow_low_r", SMALL, "stalk_2", AHEAD, ((25.5, -211.5, 235.7),)),
    Seat("small_chin_r", SMALL, "stalk_3", AHEAD, ((37.5, -308.5, 247.2),)),
    Seat("small_side_top_r", SMALL, "side_vane_r", AHEAD, ((179.5, -297.5, 434.5),)),
    Seat("small_side_low_r", SMALL, "side_vane_r", AHEAD, ((180.0, -313.5, 417.0),)),
    Seat("small_aft_r", SMALL, "aft_vane_r", ASTERN, ((119.0, -86.5, 1433.6),)),
    Seat("small_dish", SMALL, "dish", AHEAD, ((0.0, 202.0, 414.7),)),
)
# The tractor beam: the thin rod between the bow cluster's two big bulbs, which no gun uses.
TRACTOR = ("tractor", "stalk_1", (0.0, -104.5, 147.8 - OFF_M), 30.0)


def _port(seat: Seat) -> Seat:
    return seat._replace(name=cp.left_name(seat.name), module=cp.left_name(seat.module), bulbs=tuple((-x, y, z) for x, y, z in seat.bulbs))


@functools.lru_cache(maxsize=2)
def seats(arcs: bool = True) -> tuple[Seat, ...]:
    """All nineteen beams. Without ``arcs`` the swept arcs are left at zero (the sweep itself asks so)."""
    out = [s for seat in _SEATS for s in ((seat, _port(seat)) if seat.name.endswith("_r") else (seat,))]
    if arcs:
        swing = json.loads(ARCS_FILE.read_text(encoding="utf-8"))["half_angle_deg"]
        out = [s._replace(arc_deg=float(swing[s.name])) for s in out]
    return tuple(out)


def points_on(module: str) -> list[cp.Hardpoint]:
    """The beams a module carries, the bulbs they are drawn from as seats, and the tractor beam's place."""
    out = []
    for s in seats():
        if s.module != module:
            continue
        kind = KINDS[s.kind]
        out.append(cp.Hardpoint(s.name, cp.BEAM, s.muzzle, s.forward, (0.0, 1.0, 0.0), {"arc_deg": s.arc_deg, "aperture_m": kind.aperture_m, "weapon": kind.weapon}))
        out += [cp.Hardpoint(f"seat_{s.name}_{k + 1}", cp.SEAT, b, s.forward, (0.0, 1.0, 0.0)) for k, b in enumerate(s.bulbs)]
    name, holder, at, arc = TRACTOR
    if module == holder:
        out.append(cp.Hardpoint(name, cp.SEAT, at, AHEAD, (0.0, 1.0, 0.0), {"role": "tractor", "arc_deg": arc}))
    return out


__all__ = ["ARCS_FILE", "KINDS", "MAIN", "SMALL", "TRACTOR", "Seat", "points_on", "seats"]
