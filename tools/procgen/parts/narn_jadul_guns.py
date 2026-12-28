"""The Jadul station's guns: a pod on either side of each arm's end, six in all. A pod carries a turret with two particle cannons on its roof
and one under its floor, and a heavy laser's red eye on its upper and on its lower outer slope. Each eye looks over half the sky, so the
two of a pod leave out only what lies behind it, across its own arm, where the pod on the arm's other side looks.

The turret is a model of its own that turns and tilts (``capital_gun_rigs.py``). Its frame: x to its right, y out of the hull, z aft along its
barrels, its origin where its turning axis meets its seat.
"""

from __future__ import annotations

import numpy as np

from ..core import collision as col
from ..styles import Style
from . import capital as cp
from . import capital_gun_rigs as rigs
from . import grid_turret_kit as kit
from .narn_jadul_arm import DECK_HALF_M
from .centauri_primus_hull import mesh_of
from .narn_station_solids import Heap, between, place

POD_S = (1478.0, 1636.0)  # where a pod begins and ends along the arm
POD_T, POD_W, POD_HALF_T, POD_HALF_W, POD_CUT = 233.0, -2.0, 45.0, 60.0, 25.0  # its middle to the side and up, its half width and height, and how much its corners are cut
NOSE_M, NOSE_SHARE = 24.0, 0.66  # how long its tapered ends are, and how much of it is left there
TURRET_S, EYE_S = 1585.0, 1524.0
RING_M, EYE_M = 15.0, 12.0  # a turret's seat and a laser eye's bezel, their radii
LASER, CANNON = "narn_heavy_laser", "narn_twin_particle"
TURRET_ID, RIG_VERSION = "narn_jadul_turret", 1
PIN = (0.0, 12.0, -3.0)  # the axis the barrels tilt on
BARREL_X, MUZZLE_Z, BORE_M = 6.4, -39.0, 1.15  # the barrels' distance from the middle, where they end and how wide they are bored
TILT_DEG = (-8.0, 85.0)
MUZZLE_CLEAR_M = 1.0  # a barrel's collision ends this short of its muzzle, so a shot starts outside it


def section(s: float, share: float = 1.0) -> np.ndarray:
    """A pod's eight corners at ``s``, on the right side of the arm."""
    a, b, c = POD_HALF_T, POD_HALF_W, POD_CUT
    ring = [(a, -b + c), (a, b - c), (a - c, b), (-a + c, b), (-a, b - c), (-a, -b + c), (-a + c, -b), (a - c, -b)]
    return place([(s, POD_T + share * t, POD_W + share * w) for t, w in ring])


def slope(up: float, s0: float, s1: float, share: float = 1.0) -> np.ndarray:
    """A pod's upper (``up`` 1) or lower outer slope between two places, corners counter-clockwise from outside."""
    a, b = section(s0, share), section(s1, share)
    return np.array([a[1], b[1], b[2], a[2]]) if up > 0.0 else np.array([a[7], b[7], b[0], a[0]])


def eye(up: float) -> tuple[np.ndarray, np.ndarray]:
    """Where a heavy laser's eye sits on a pod, and the way it looks."""
    q = slope(up, EYE_S - 1.0, EYE_S + 1.0)
    n = np.cross(q[1] - q[0], q[2] - q[0])
    return q.mean(axis=0), n / np.linalg.norm(n)


def turret_seat(up: float) -> np.ndarray:
    """The middle of a turret's seat on a pod's roof (``up`` 1) or under its floor."""
    return place((TURRET_S, POD_T, POD_W + up * (POD_HALF_W + SEAT_M)))


SEAT_M = 5.0  # how far a seat's ring stands off the pod


def _pod(heap: Heap) -> None:
    s0, s1 = POD_S
    heap.body([section(s0, NOSE_SHARE), section(s0 + NOSE_M), section(s1 - NOSE_M), section(s1, NOSE_SHARE)], "hull", solid=True)
    heap.block((s0 + 20.0, DECK_HALF_M - 34.0, -34.0), (s1 - 20.0, POD_T - POD_HALF_T + 6.0, 34.0), "machine", solid=True)  # the root in the arm's side
    for k, s in enumerate((s0 + 34.0, s1 - 78.0, s1 - 30.0)):  # bands round it
        heap.body([section(s - 5.0, 1.05 + 0.006 * k), section(s + 5.0, 1.05 + 0.006 * k)], "frame")
    for s, way in ((s0, -1.0), (s1, 1.0)):  # a dark shutter with bars in each blunt end
        ring = section(s, 0.5)
        ring = ring if np.cross(ring[1] - ring[0], ring[2] - ring[0])[2] * way < 0.0 else ring[::-1]
        heap.body([ring + (0.0, 0.0, 3.0 * way), ring - (0.0, 0.0, 1.4 * way)], "trench")
        for w in (-18.0, 0.0, 18.0):
            heap.block((s - 2.0 * way, POD_T - 19.0, POD_W + w - 3.4), (s + 4.0 * way, POD_T + 19.0, POD_W + w + 3.4), "steel")
    a, b = section(s0 + NOSE_M + 16.0), section(s1 - NOSE_M - 6.0)
    outer = np.array([a[0], b[0], b[1], a[1]])
    for u0, u1 in ((0.02, 0.40), (0.50, 0.70), (0.78, 0.98)):  # the outer wall's red plates over a dark groove
        heap.plate(between(outer, (u0, u1), (0.06, 0.44)), 3.4, 1.2, "red")
        heap.plate(between(outer, (u0, u1), (0.56, 0.94)), 3.4, 1.2, "red")
        heap.plate(between(outer, (u0 + 0.02, u1 - 0.02), (0.455, 0.545)), 1.2, 0.3, "trench")
    for up in (-1.0, 1.0):
        seat = turret_seat(up)
        way = np.array([0.0, up, 0.0])
        heap.bar(seat - (SEAT_M + 2.0) * way, seat, RING_M + 2.5, "hull_dark", 16, RING_M)
        at, n = eye(up)
        heap.bar(at - 3.0 * n, at + 5.0 * n, EYE_M + 2.0, "frame", 14, EYE_M)
        heap.bar(at + 2.0 * n, at + 6.2 * n, EYE_M - 2.6, "trench", 14, EYE_M - 3.4)
        loops = [_ring(at, n, r, h) for r, h in ((EYE_M - 4.4, 5.0), (EYE_M - 5.2, 8.0), (EYE_M - 7.6, 10.2), (1.2, 11.2))]
        heap.body(loops, "lens")
        for k in range(4):  # the bezel's claws
            turn = np.radians(45.0 + 90.0 * k)
            u, v = _across(n)
            out = np.cos(turn) * u + np.sin(turn) * v
            heap.bar(at + out * (EYE_M + 3.0), at + out * (EYE_M - 3.6) + 10.6 * n, 2.6, "hull_dark", 5, 1.2)
        for s in (EYE_S - 30.0, EYE_S + 30.0, EYE_S + 58.0):  # vents beside the eye
            heap.plate(between(slope(up, s - 9.0, s + 9.0), (0.1, 0.9), (0.2, 0.8)), 2.6, 0.8, "machine")


def _across(n: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    u = np.cross(n, (0.0, 0.0, 1.0))
    u /= np.linalg.norm(u)
    return u, np.cross(n, u)


def _ring(at: np.ndarray, n: np.ndarray, radius: float, height: float, sides: int = 14) -> np.ndarray:
    u, v = _across(n)
    turn = 2.0 * np.pi * np.arange(sides) / sides
    return at + height * n + radius * (np.cos(turn)[:, None] * u + np.sin(turn)[:, None] * v)


def pods(heap: Heap) -> None:
    """The pods on both sides of the arm that points ahead."""
    one = Heap()
    _pod(one)
    flip = np.array([-1.0, 1.0, 1.0])
    for soup, roles in zip(one.soup, one.roles, strict=True):
        heap.add(soup, roles)
        heap.add(np.concatenate([soup[..., :3] * flip, soup[..., 3:] * flip], axis=-1)[:, ::-1], roles)
    heap.hulls += [*one.hulls, *(h * flip for h in one.hulls)]


def points() -> dict[str, list[cp.Hardpoint]]:
    """The mounts on the pods of the arm that points ahead, by a name for each, with the seats the turrets stand on."""
    out: dict[str, list[cp.Hardpoint]] = {}
    astern = np.array([0.0, 0.0, -1.0])
    for side, flip in (("right", np.array([1.0, 1.0, 1.0])), ("left", np.array([-1.0, 1.0, 1.0]))):
        for level, up in (("high", 1.0), ("low", -1.0)):
            at, n = eye(up)
            name = f"{side}_{level}"
            out[f"laser_{name}"] = [cp.Hardpoint(f"laser_{name}", cp.BEAM, (at + 12.0 * n) * flip, n * flip, astern, {"weapon": LASER, "arc_deg": 90.0, "aperture_m": 2.0 * (EYE_M - 5.2)})]
            seat, way = turret_seat(up) * flip, np.array([0.0, up, 0.0])
            ahead = np.array([float(flip[0]), 0.0, 0.0])
            arc = {"side": "round", "from_deg": -180.0, "to_deg": 180.0, "rest_deg": 0.0, "tilt_deg": list(TILT_DEG)}
            params = {"weapon": CANNON, "barrels": 2, "traverse_deg": 180.0, "elevation_deg": list(TILT_DEG), "rig": TURRET_ID, "rig_up": way.tolist(), "arc": arc, "barrel_m": -MUZZLE_Z}
            out[f"cannon_{name}"] = [cp.Hardpoint(f"cannon_{name}", cp.TURRET, seat, ahead, way, params), cp.Hardpoint(f"seat_cannon_{name}", cp.SEAT, seat, ahead, way)]
    return out


# --- the turret --------------------------------------------------------------------------------------------------------------------
def _housing() -> Heap:
    """What turns: a drum, two tall cheeks with claws at their front, a rib between the barrels and an armored back."""
    heap = Heap()
    heap.bar((0.0, 0.2, 0.0), (0.0, 5.0, 0.0), 13.8, "hull_dark", 16, 12.6)
    for sign in (-1.0, 1.0):
        profile = [(9.0, 3.5), (12.5, 9.0), (8.0, 19.0), (-7.0, 20.0), (-13.0, 12.0), (-12.0, 3.5)]  # ahead, up
        heap.body([place([(a, sign * x, w) for a, w in profile]) for x in (9.6, 13.6)], "hull")
        heap.body([place([(0.82 * a - 0.4, sign * x, 0.8 * w + 2.4) for a, w in profile]) for x in (13.0, 14.8)], "red")
        heap.body([place([(a, sign * x, w) for a, w in ((8.0, 6.0), (8.0, 11.0), (21.0, 7.6), (21.0, 6.0))]) for x in (10.6, 12.6)], "frame")
        heap.bar((sign * 9.0, PIN[1], PIN[2]), (sign * 15.6, PIN[1], PIN[2]), 3.0, "steel", 10)
    heap.body([place([(a, x, w) for a, w in ((7.0, 4.0), (9.0, 9.5), (3.0, 15.5), (-9.0, 16.0), (-9.0, 4.0))]) for x in (-2.7, 2.7)], "hull_dark")
    heap.body([place([(a, x, w) for a, w in ((-8.6, 4.0), (-8.6, 18.4), (-12.6, 17.0), (-16.5, 9.0), (-14.0, 4.0))]) for x in (-9.9, 9.9)], "hull")
    for x in (-5.0, 0.0, 5.0):
        heap.block((-17.2, x - 1.1, 5.2), (-13.0, x + 1.1, 10.6), "machine")
    return heap


def _barrels() -> Heap:
    """What tilts, about the pin: two barrels in ribbed sleeves on one yoke."""
    heap = Heap()
    heap.bar((-9.3, 0.0, 0.0), (9.3, 0.0, 0.0), 2.3, "steel", 10)
    end = MUZZLE_Z - PIN[2]
    for sign in (-1.0, 1.0):
        x = sign * BARREL_X
        heap.block((-5.0, x - 2.7, -3.0), (11.0, x + 2.7, 3.0), "hull_dark")
        heap.bar((x, 0.0, -10.0), (x, 0.0, -21.0), 2.5, "steel", 10, 2.1)
        for z in (-12.6, -15.6, -18.6):
            heap.bar((x, 0.0, z), (x, 0.0, z - 1.1), 3.0, "hull_dark", 10)
        heap.bar((x, 0.0, -20.0), (x, 0.0, end + 4.6), 1.7, "barrel", 10)
        heap.bar((x, 0.0, end + 5.0), (x, 0.0, end), 2.5, "steel", 10, 2.1)
        heap.bar((x, 0.0, end + 0.6), (x, 0.0, end - 0.06), BORE_M, "bore", 10)
    return heap


def muzzles() -> tuple[tuple[float, float, float], ...]:
    """The muzzles in the tilting frame, whose origin is the pin."""
    return tuple((sign * BARREL_X, 0.0, MUZZLE_Z - PIN[2]) for sign in (-1.0, 1.0))


def rig(style: Style) -> kit.Rig:
    """The turret's model: the house turns, the barrels tilt too."""
    drawn = [mesh_of(np.concatenate(h.soup), np.concatenate(h.roles), style) for h in (_housing(), _barrels())]
    yaw = kit.Node(kit.YAW, (("housing", drawn[0]),))
    pitch = kit.Node(kit.PITCH, (("barrels", drawn[1].transformed(np.eye(3), PIN)),), kit.YAW, PIN)
    return kit.Rig(TURRET_ID, RIG_VERSION, (yaw, pitch), PIN, muzzles(), volley=2, deploy_s=0.0, traverse_deg=180.0, arc_deg=360.0, muzzle_radius_m=BORE_M, atlas_px=1024, panel_m=4.0,
                   extra={"min_elevation_deg": TILT_DEG[0], "max_elevation_deg": TILT_DEG[1]})  # fmt: skip


def shapes() -> dict[str, tuple[col.Shape, ...]]:
    """The turret's collision by piece: each barrel about the pin, and the house."""
    turn = 2.0 * np.pi * np.arange(10) / 10
    tubes = tuple(col.hull(f"barrel_{k}", np.array([(x + 2.5 * np.cos(a), 2.5 * np.sin(a), w) for a in turn for w in (z + MUZZLE_CLEAR_M, 4.0)])) for k, (x, _, z) in enumerate(muzzles()))
    return {rigs.TILTING: tubes, rigs.TURNING: (col.hull("housing", _housing().shells().reshape(-1, 3), 32, strict=False),)}


__all__ = ["EYE_M", "EYE_S", "PIN", "POD_S", "RING_M", "TILT_DEG", "TURRET_ID", "TURRET_S", "eye", "muzzles", "pods", "points", "rig", "section", "shapes", "turret_seat"]
