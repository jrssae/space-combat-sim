"""The EA Aegis platform's body: the big gun on its collar, the round plated body, the waist with its gold boxes and tanks, the flared foot,
three heat exchangers, and three lattice booms with their instruments (docs/assets-capital/ships/ea_aegis.md).

It is drawn new from closed solids to the outlines of Badhaircut55's kit (``assets/source/ea_aegis``), which a test holds it to. The plasma
turrets and the missile pods turn, so they are models of their own (``ea_aegis_guns.py``). Frame and units: ``ea_aegis_solids``.
"""

from __future__ import annotations

import functools
from collections.abc import Callable, Sequence

import numpy as np

from ..styles import Style
from . import capital as cp
from .ea_aegis_solids import UNIT_M, Works, place, polar, turn, way
from .narn_station_solids import UNSEEN, flat, rings, shut_in

SEED = 302
SIDES = 64
PANELS = (30.0, 150.0, 270.0)  # the bearings of the three heat exchangers, and of the three booms between them
PLATE_BOOM, CLUSTER_BOOM, DISH_BOOM = -30.0, -150.0, 90.0
TURRETS = (0.0, 120.0, -120.0)  # the plasma turrets on the shoulder
TURRET_R, SHOULDER_Z, SEAT_Z = 12.9, 53.4, 54.35
STUD_Z, STUD_END = 38.74, 22.45  # the pods' studs: their height and where a pod begins
MOUTH_Z = 80.9
ROD_END = 75.0  # the tips of the two rods, from the axis, as long as in the show's stills
EXCHANGER_OUT = 5.5  # the show has them this much farther out than the kit
# Radius and height of the body from foot to shoulder, the role of the band above each, by module.
FOOT = ((2.7, -4.2, "under"), (8.0, -3.6, "under"), (11.5, -2.2, "under"), (14.5, -0.3, "cone"), (13.0, 4.0, "cone"), (11.5, 8.9, "cone"))
WAIST = ((11.5, 8.9, "waist"), (11.7, 18.9, "waist_dark"), (14.2, 24.0, "waist_dark"))
BODY = ((14.2, 24.0, "plate"), (15.6, 26.4, "plate"), (16.4, 28.4, "plate"), (17.2, 32.6, "plate"), (17.55, 36.6, "plate"), (17.6, 38.4, "seam"), (17.6, 39.0, "plate"), (17.55, 41.0, "plate"),
        (17.2, 44.9, "plate"), (16.55, 48.8, "plate"))  # fmt: skip
COLLAR = ((16.55, 48.8, "seam"), (16.4, 49.2, "collar"), (15.6, 51.6, "collar"), (14.9, SHOULDER_Z, "collar"))
GUN = ((8.7, SHOULDER_Z - 0.4, "joint"), (8.7, SHOULDER_Z + 0.5, "gun"), (5.75, 60.9, "joint"), (4.95, 60.95, "gun"), (4.9, 67.6, "gun"), (4.9, 68.6, "joint"), (4.4, 68.75, "joint"),
       (4.35, 69.3, "gun"), (2.75, 77.4, "joint"), (2.62, 78.0, "gun"), (3.05, 79.0, "gun"), (3.35, 80.0, "gun"), (2.75, 80.0, "bore"), (2.0, 77.5, "bore"), (1.6, 75.5, "bore"))  # fmt: skip
OUTLINE = np.array([(21.0, 2.4), (17.25, 7.0), (24.6, 11.4), (78.75, 5.3), (78.75, -5.3), (24.6, -11.4), (17.25, -7.0), (21.0, -2.4)])  # a heat exchanger: out from the axis, along the gun
FACES = ((0, 1, 2), (0, 2, 3), (0, 3, 4), (0, 4, 7), (7, 4, 5), (7, 5, 6))
BLUE_LAMPS = ((17.6, -160.0, 25.6), (16.6, -149.0, 28.4))  # low between the starboard pod and the body

# The small thrusters: four on the foot's ring that burn aft, and four on the waist that burn along it, by turns one way and the other.
JET_BEARINGS = (45.0, 135.0, 225.0, 315.0)
JET_R, JET_FOOT, JET_WAIST = 0.42, (17.7, -1.9), (12.7, 13.5)  # a nozzle's half width; radius and height of each kind's mouth
JET_ASIDE = 1.5  # how far a waist jet's mouth stands to the side of its block's middle


def _drum(*rings: tuple[float, float]) -> np.ndarray:
    """The corners of a collision hull round the axis through ``rings`` (radius, height), few enough to be kept as they are."""
    return np.array([polar(r / np.cos(np.pi / 32.0), q, z) for r, z in rings for q in np.arange(0.0, 360.0, 22.5)])


def _profile_radius(z: float) -> float:
    at = [(r, h) for part in (FOOT, WAIST, BODY, COLLAR) for r, h, _ in part]
    return float(np.interp(z, [h for _, h in at], [r for r, _ in at]))


def gun() -> Works:
    """The big gun: a cone, a barrel with four rails, and a mouth with three prongs."""
    s = Works()
    s.turned_bands(GUN, SIDES, ends=(UNSEEN, "bore"))
    for low, high in ((GUN[1], GUN[2]), (GUN[3], GUN[5]), (GUN[7], (3.35, MOUTH_Z))):
        s.hull(_drum(low[:2], high[:2]))
    for bearing in (45.0, 135.0, 225.0, 315.0):
        s.block(4.95, bearing, 65.1, (0.42, 0.85, 4.0), "gun_pale")
        for t in (-0.5, 0.0, 0.5):
            at = polar(5.36, bearing, 65.1) + t * way(bearing + 90.0)
            s.box(at, (0.06, 0.09, 3.8), "joint", turn("z", bearing))
        s.block(7.22, bearing, 57.8, (0.25, 1.3, 1.7), "gun_pale", -21.8)
    for bearing in (90.0, 210.0, 330.0):
        s.block(3.38, bearing, 80.0, (0.24, 0.85, 1.0), "gun", 13.0)
    return s


def _scoop(s: Works, bearing: float) -> None:
    """One long low scoop on the shoulder, swept round as it runs out."""
    loops = []
    for t, wide, high in ((0.0, 0.25, 0.10), (0.12, 0.85, 0.55), (0.40, 1.15, 0.95), (0.75, 1.25, 0.85), (0.94, 0.95, 0.45), (1.0, 0.35, 0.08)):
        r, at = 9.7 + 4.0 * t, bearing + 9.0 * t
        out, side = way(at), way(at + 90.0)
        cut = [(1.0, 0.0), (0.72, 0.68), (0.0, 1.0), (-0.72, 0.68), (-1.0, 0.0), (-0.9, -1.0), (0.9, -1.0)]
        loops.append([r * out + a * wide * side + (0.0, 0.0, SHOULDER_Z + (b * high if b >= 0.0 else -0.3)) for a, b in cut])
    s.loft(loops, "scoop", 60.0)


def collar() -> Works:
    """The dark collar with the scoops on its shoulder, the turrets' seats, and three pale frames."""
    s = Works()
    s.turned_bands(COLLAR, SIDES, ends=(UNSEEN, "collar_top"))
    s.hull(_drum(COLLAR[0][:2], COLLAR[-1][:2]))
    for k in range(15):
        _scoop(s, 120.0 * (k // 5) + 24.0 + 16.0 * (k % 5) - 4.0)
    for k in range(48):
        if min(abs((7.5 * k - q + 180.0) % 360.0 - 180.0) for q in TURRETS) > 14.0:
            s.block(14.35, 7.5 * k, SHOULDER_Z + 0.05, (0.22, 0.55, 0.28), "joint")
    for bearing in TURRETS:
        s.turned_bands([(2.55, SHOULDER_Z - 1.2, "seat"), (2.55, SEAT_Z - 0.25, "seat"), (2.2, SEAT_Z, "seat")], 20, polar(TURRET_R, bearing, 0.0), ends=(UNSEEN, "seat"))
        s.block(14.2, bearing, 51.6, (1.5, 1.9, 2.0), "seat", -14.0)
    for bearing in (40.0, 160.0, 280.0):
        r, lean = _profile_radius(50.9) + 0.02, turn("z", bearing) @ turn("y", -18.0)
        s.box(polar(r, bearing, 50.9), (0.12, 1.15, 1.35), "frame_pale", lean)
        s.box(polar(r + 0.05, bearing, 50.9), (0.14, 0.62, 0.8), "collar_top", lean)
    return s


def body() -> Works:
    """The round plated body."""
    s = Works()
    s.turned_bands(BODY, SIDES)
    s.hull(_drum(BODY[0][:2], (17.4, 35.0)))
    s.hull(_drum((17.4, 35.0), (17.4, 42.5)))
    s.hull(_drum((17.4, 42.5), BODY[-1][:2]))
    return s


def body_marks() -> Works:
    """What stands on the body: small plates and boxes, the rods' sockets, and two blue lamps on a bracket."""
    s = Works()
    rng = np.random.default_rng(SEED)
    for k in range(46):
        bearing, z = 360.0 * (k * 0.618034 % 1.0), float(rng.uniform(27.5, 47.5))
        near_mount = min(abs((bearing - q + 180.0) % 360.0 - 180.0) for q in (0.0, 90.0, 180.0, 270.0, 45.0, 135.0, 225.0, 315.0)) < 13.0 and abs(z - 38.8) < 4.5
        if near_mount or abs(z - 38.7) < 1.6:
            continue
        slope = np.degrees(np.arctan((_profile_radius(z + 0.5) - _profile_radius(z - 0.5))))
        s.block(_profile_radius(z), bearing, z, (0.16, float(rng.uniform(0.35, 1.5)), float(rng.uniform(0.25, 0.9))), "patch" if k % 3 else "joint", slope)
    for bearing in (90.0, 270.0):
        s.turned_bands([(1.5, 16.8, "stud"), (1.5, 17.9, "stud"), (1.0, 18.4, "stud")], 16, (0.0, 0.0, STUD_Z), way(bearing), ends=(UNSEEN, "stud"))
    for r, bearing, z in BLUE_LAMPS:
        foot = _profile_radius(z) - 0.4
        s.rod(polar(foot, bearing, z), polar(r, bearing, z), 0.42, "stud", 10)
        s.turned_bands([(0.62, 0.0, "stud"), (0.62, 0.5, "blue_lamp"), (0.45, 0.85, "blue_lamp"), (0.15, 1.0, "blue_lamp")], 14, polar(r - 0.1, bearing, z), way(bearing), ends=("stud", "blue_lamp"))
    return s


def rods() -> Works:
    """The two long white rods with a ring at the end."""
    s = Works()
    for bearing in (90.0, 270.0):
        at = lambda r, b=bearing: polar(r, b, STUD_Z)  # noqa: E731
        s.rod(at(18.0), at(26.0), 0.62, "rod", 12, 0.5)
        s.rod(at(25.9), at(ROD_END - 2.5), 0.42, "rod", 10, 0.34)
        s.ring(at(ROD_END - 1.4), way(bearing + 90.0), 1.1, 0.3, "rod")
    return s


def sensors() -> Works:
    """The four aiming heads round the middle: an arm, three fins, and small pink lenses."""
    s = Works()
    for bearing in (45.0, 135.0, 225.0, 315.0):
        out, side, up = way(bearing), way(bearing + 90.0), np.array([0.0, 0.0, 1.0])
        middle = np.array([0.0, 0.0, 38.8])
        s.rod(middle + 17.0 * out, middle + 21.6 * out, 1.05, "stud", 8)
        for fin in (up, np.sqrt(0.75) * side - 0.5 * up, -np.sqrt(0.75) * side - 0.5 * up):
            s.beam(middle + 20.8 * out + 0.4 * fin, middle + 22.7 * out + 3.8 * fin, 0.9, 0.55, np.cross(fin, out), "stud")
            s.ball(middle + 21.75 * out + 0.62 * fin, 0.34, "lens", 8)
    return s


def waist() -> Works:
    """The waist under the body."""
    s = Works()
    s.turned_bands(WAIST, SIDES)
    s.hull(_drum(WAIST[0][:2], WAIST[-1][:2]))
    return s


def jet_side(k: int) -> np.ndarray:
    """The way the waist's jet ``k`` burns: round the body, by turns one way and the other."""
    return (1.0 if k % 2 == 0 else -1.0) * way(JET_BEARINGS[k] + 90.0)


def waist_marks() -> Works:
    """Eight boxes in gold foil and four pale round tanks."""
    s = Works()
    for bearing in (30.0, 60.0, 120.0, 150.0, 210.0, 240.0, 300.0, 330.0):
        lean = turn("z", bearing) @ turn("y", 24.0)
        at = polar(13.6, bearing, 20.5)
        s.box(at, (2.2, 2.35, 2.3), "gold", lean)
        s.box(at + lean @ (2.2, 0.0, 0.0), (0.05, 1.75, 1.7), "gold_dark", lean)
        for a, b, deep, wide, high in ((0.0, 2.07, 0.30, 2.42, 0.28), (0.0, -2.07, 0.30, 2.42, 0.28), (2.14, 0.0, 0.27, 0.27, 1.8), (-2.14, 0.0, 0.27, 0.27, 1.8)):
            s.box(at + lean @ (2.35, a, b), (deep, wide, high), "gold", lean)
    for bearing in (0.0, 90.0, 180.0, 270.0):
        s.ball(polar(13.2, bearing, 21.5), 2.25, "tank", 20)
    for k, bearing in enumerate(JET_BEARINGS):
        r, z = JET_WAIST
        s.block(12.2, bearing, z, (1.1, 0.8, 0.95), "hub")
        _nozzle(s, polar(r, bearing, z) + jet_side(k) * JET_ASIDE, jet_side(k))
    return s


def foot() -> Works:
    """The flared foot with its struts, the ring round it, and the brackets the exchangers and booms are held by."""
    s = Works()
    s.turned_bands(FOOT, SIDES, ends=("under", UNSEEN))
    s.hull(_drum((8.0, -3.9), (17.4, -0.55)))
    s.hull(_drum((17.4, -0.55), (12.4, 9.0)))
    a = 2.0 * np.pi * np.arange(SIDES) / SIDES
    loops = [s.place([(r * np.cos(q), r * np.sin(q), z) for r, z in ((15.9, -0.55), (16.9, -0.55), (16.9, 0.55), (15.9, 0.55))]) for q in a]
    tris = rings([*loops, loops[0]], (False, False))
    s.solids.append(tris)
    s.add(tris, "strut")
    for k in range(12):
        bearing = 15.0 + 30.0 * k
        s.beam(polar(11.3, bearing, 9.0), polar(16.2, bearing, 0.3), 1.35, 1.1, way(bearing), "strut")
    for bearing in range(30, 390, 60):
        s.block(14.6, bearing, -0.1, (3.6, 1.3, 2.2), "hub")
        s.block(18.3, bearing, 0.0, (1.1, 1.0, 1.6), "strut")
    for bearing in JET_BEARINGS:
        r, z = JET_FOOT
        s.block(r - 0.2, bearing, -0.1, (0.85, 0.8, 0.95), "hub")
        _nozzle(s, polar(r, bearing, z), np.array([0.0, 0.0, -1.0]))
    return s


def _nozzle(s: Works, mouth: np.ndarray, burns: np.ndarray) -> None:
    """A small thruster whose mouth is at ``mouth`` and burns along ``burns``."""
    s.turned_bands([(0.30, -1.0, "stud"), (0.34, -0.75, "stud"), (JET_R + 0.06, 0.0, "stud"), (JET_R - 0.04, 0.0, "nozzle"), (0.22, -0.4, "nozzle")], 14, mouth, burns, ends=("stud", "nozzle_throat"))


def _outline(out: float) -> np.ndarray:
    return OUTLINE + (out, 0.0)


def _inset(poly: np.ndarray, by: float) -> np.ndarray:
    """A flat outline drawn in by ``by`` from each side."""
    ahead, back = np.roll(poly, -1, axis=0) - poly, poly - np.roll(poly, 1, axis=0)
    unit = lambda v: v / np.linalg.norm(v, axis=1, keepdims=True)  # noqa: E731
    a, b = unit(back), unit(ahead)
    after = np.roll(poly, -1, axis=0)
    turning = np.sign((poly[:, 0] * after[:, 1] - after[:, 0] * poly[:, 1]).sum())
    na, nb = turning * np.stack([-a[:, 1], a[:, 0]], axis=1), turning * np.stack([-b[:, 1], b[:, 0]], axis=1)
    return poly + by * (na + nb) / (1.0 + (na * nb).sum(axis=1, keepdims=True))


def exchanger(bearing: float) -> Works:
    """One heat exchanger: a blue panel in its gray frame on a short hub."""
    s = Works()
    out, side, up = way(bearing), way(bearing + 90.0), np.array([0.0, 0.0, 1.0])
    at = lambda poly, t: poly[:, :1] * out + poly[:, 1:] * up + t * side  # noqa: E731
    outer = _outline(EXCHANGER_OUT)
    inner, middle = _inset(outer, 0.95), _inset(outer, 0.45)
    # The panel: its two faces and its rim, which lies inside the frame.
    low, high = s.place(at(middle, -0.34)), s.place(at(middle, 0.34))
    lid = [tri for f in FACES for tri in (high[list(f)], low[list(f)][::-1])]
    rim = [t for k in range(8) for t in (np.stack([low[k], low[(k + 1) % 8], high[(k + 1) % 8]]), np.stack([low[k], high[(k + 1) % 8], high[k]]))]
    tris = np.array([*lid, *rim])
    volume = float((tris[:, 0] * np.cross(tris[:, 1], tris[:, 2])).sum())
    tris = tris if volume > 0.0 else tris[:, ::-1]
    s.solids.append(tris)
    s.add(flat(tris), "blue")
    s.hull(np.concatenate([at(outer[[1, 2, 3, 4, 5, 6]], t) for t in (-0.5, 0.5)]))
    loops = [s.place(np.concatenate([at(p[k : k + 1], t) for p, t in ((outer, -0.57), (outer, 0.57), (inner, 0.57), (inner, -0.57))])) for k in range(8)]
    frame = rings([*loops, loops[0]], (False, False))
    s.solids.append(frame)
    s.add(frame, "frame")
    s.rod(19.0 * out, 27.0 * out, 1.0, "strut", 14)
    s.block(21.9, bearing, 0.0, (1.7, 2.3, 2.3), "hub")
    s.hull(_bar(bearing, 17.2, 23.6, 0.0, 2.3, 2.3))
    for z in (-1.5, 1.5):
        s.block(24.6, bearing, z, (1.3, 0.35, 0.35), "strut")
    return s


def _bar(bearing: float, r0: float, r1: float, z: float, wide: float, high: float) -> list[np.ndarray]:
    """The corners of a box from ``r0`` to ``r1`` along a bearing, ``wide`` and ``high`` to each side."""
    return [polar(r, bearing, z + high * b) + wide * a * way(bearing + 90.0) for r in (r0, r1) for a in (-1.0, 1.0) for b in (-1.0, 1.0)]


def booms() -> Works:
    """The three lattice booms with a speckled plate, a dish, and four discs on arms."""
    s = Works()
    z = -0.5
    for bearing, end in ((PLATE_BOOM, 62.0), (CLUSTER_BOOM, 53.3), (DISH_BOOM, 54.5)):
        s.lattice(bearing, 18.6, end, z, 0.55, "truss")
        s.hull(_bar(bearing, 17.2, end, z, 1.0, 1.2))
    b = PLATE_BOOM
    s.block(50.0, b, z, (2.6, 1.5, 1.7), "hub")
    s.block(62.6, b, z, (1.3, 1.85, 1.85), "collar")
    s.block(66.0, b, z, (0.63, 2.82, 2.94), "speckled")
    s.block(64.6, b, z, (0.95, 0.8, 0.8), "stud")
    for side in (1.0, -1.0):
        at = polar(62.4, b, z) + side * 2.4 * way(b + 90.0)
        s.box(at, (0.35, 0.75, 0.35), "stud", turn("z", b))
        s.box(at + side * 0.85 * way(b + 90.0), (1.7, 0.3, 0.34), "stud", turn("z", b))
    s.hull(_bar(b, 61.3, 66.6, z, 2.9, 2.6))
    b = CLUSTER_BOOM
    s.block(25.0, b, z, (1.2, 2.6, 2.6), "hub", solid=True)
    s.block(53.6, b, z, (0.55, 1.05, 1.0), "stud")
    s.block(54.5, b, z, (0.40, 1.45, 1.4), "collar")
    for a in (1.0, -1.0):
        for c in (1.0, -1.0):
            tip = polar(55.05, b, z + 1.87 * c) + 2.65 * a * way(b + 90.0)
            s.beam(polar(54.5, b, z + 0.95 * c) + 1.1 * a * way(b + 90.0), tip, 0.4, 0.25, way(b), "stud")
            s.turned_bands([(0.75, -0.13, "gun"), (0.75, 0.13, "gun")], 8, tip, way(b), ends=("gun", "gun"))
    s.hull(_bar(b, 53.0, 55.2, z, 2.7, 2.4))
    b = DISH_BOOM
    s.turned_bands([(2.7, 53.7, "collar"), (2.8, 57.6, "gun"), (7.4, 59.6, "gun"), (7.75, 60.6, "gun"), (7.4, 60.6, "dish"), (2.5, 58.6, "dish")], 28, (0.0, 0.0, z), way(b), ends=("collar", "dish"))
    s.rod(polar(58.4, b, z), polar(62.2, b, z), 0.22, "rod", 8, 0.05)
    s.hull(_bar(b, 53.7, 60.4, z, 2.6, 2.6))
    s.hull([polar(r, b, z) + 7.4 * (np.cos(q) * way(b + 90.0) + np.sin(q) * np.array([0.0, 0.0, 1.0])) for r in (59.4, 60.6) for q in np.arange(0.0, 6.2, 0.7)])
    return s


def stud(side: float) -> Works:
    """What a missile pod turns on: an eight-sided stud out of the body with a round collar at its end."""
    s = Works()
    axis = np.array([side, 0.0, 0.0])
    s.turned_bands([(3.4, 15.9, "stud"), (3.4, 18.4, "stud"), (2.7, 18.9, "stud"), (2.7, 21.3, "stud")], 8, (0.0, 0.0, STUD_Z), axis, ends=(UNSEEN, "stud"), solid=True)
    s.turned_bands([(3.1, 21.0, "seat"), (3.1, STUD_END - 0.15, "seat"), (2.9, STUD_END, "seat")], 24, (0.0, 0.0, STUD_Z), axis, ends=("seat", "seat"))
    return s


# Each module: how it is drawn, its damage section, and whether it is skin or a fitting.
MODULES: dict[str, tuple[Callable[[], Works], str, str]] = {
    "gun": (gun, "gun", cp.SKIN_HULL), "collar": (collar, "collar", cp.SKIN_FITTING), "body": (body, "body", cp.SKIN_HULL), "body_marks": (body_marks, "body", cp.SKIN_FITTING),
    "rods": (rods, "body", cp.SKIN_FITTING), "sensors": (sensors, "body", cp.SKIN_FITTING), "waist": (waist, "waist", cp.SKIN_HULL), "waist_marks": (waist_marks, "waist", cp.SKIN_FITTING),
    "foot": (foot, "foot", cp.SKIN_HULL), "booms": (booms, "foot", cp.SKIN_FITTING), "stud_port": (lambda: stud(1.0), "pod_port", cp.SKIN_FITTING), "stud_starboard": (lambda: stud(-1.0), "pod_starboard", cp.SKIN_FITTING),
    **{f"exchanger_{k + 1}": (functools.partial(exchanger, bearing), f"exchanger_{k + 1}", cp.SKIN_FITTING) for k, bearing in enumerate(PANELS)},
}  # fmt: skip


@functools.lru_cache(maxsize=1)
def drawn() -> dict[str, Works]:
    return {name: draw() for name, (draw, _, _) in MODULES.items()}


def shells() -> np.ndarray:
    """Every closed solid of the body, the faces shut inside others too."""
    return np.concatenate([s.shells() for s in drawn().values()])


def _convex() -> list[np.ndarray]:
    """The body in pieces without a hollow, each between two heights: what lies inside one is not drawn."""
    s = Works()
    for part in (FOOT[:4], FOOT[3:5], FOOT[4:], WAIST[:2], WAIST[1:], BODY, COLLAR):
        s.turned_bands(part, SIDES)
    s.turned_bands(GUN[1:3], SIDES)
    s.turned_bands(GUN[3:6], SIDES)
    return s.solids


def modules(style: Style, points: Callable[[str], Sequence[cp.Hardpoint]]) -> list[cp.Module]:
    """Every module in its section; ``points`` gives the hardpoints a module carries."""
    convex = _convex()
    return [drawn()[name].module(name, section, style, points(name), skin, shut_in(drawn()[name].shells(), convex)) for name, (_, section, skin) in MODULES.items()]


__all__ = ["BLUE_LAMPS", "BODY", "COLLAR", "EXCHANGER_OUT", "JET_ASIDE", "JET_BEARINGS", "JET_FOOT", "JET_R", "JET_WAIST", "MODULES", "MOUTH_Z", "OUTLINE", "PANELS", "ROD_END", "SEAT_Z", "SHOULDER_Z", "STUD_END", "STUD_Z", "TURRETS", "TURRET_R", "UNIT_M", "WAIST",
           "drawn", "jet_side", "modules", "place", "shells", "stud"]
