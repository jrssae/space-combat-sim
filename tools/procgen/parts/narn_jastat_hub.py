"""The Narn Jastat station's hub: the ring the blades stand on, the core on its axis with mast and aerial, the crown with its fins, and the
five links between the blades; ``parts/narn_jastat_hull.py`` puts them in the station.

The outlines are measured on the source model (``narn_jastat_data/profiles.json``) and turned anew, far rounder than its 24-sided ones. The
model leaves the hub bare, so the windows, the ring's plates, pipes and ribs and the docking ports' faces are added here.

Frame: the station's. What repeats five times is drawn ahead (at ``-z``) and turned; ``half`` turns stand between two blades.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable

import numpy as np

from . import narn_jastat_source as source
from .ea_warlock_kit import Kit, Shape, beam, lathe, panes, pipe, place, plate, slab
from .narn_jastat_blade import AWAY, UP, _share

AXIS = place((0.0, 0.0, 0.0), UP, AWAY)
RING_SIDES, CROWN_SIDES, CORE_SIDES, MAST_SIDES, AERIAL_SIDES, LINK_SIDES = 80, 48, 32, 20, 10, 12
SPOKE = ((6.0, 8.4), (107.6, 8.4), (123.0, 4.6))  # out along it, radius
BRACE = ((9.9, 25.7), (21.0, 34.4), (43.0, 52.2), (54.0, 57.5))  # (out, height) from the mast's foot to under the crown
FIN_X, FIN_THICK_M = 8.7, 1.5  # off the middle of its pair; the model's half meter would shimmer
FIN_UP = ((-0.9, 65.0), (-7.1, 73.7), (-2.6, 101.4), (2.6, 101.4), (7.1, 73.7), (0.9, 65.0))  # (across, height)
FIN_DOWN = ((0.9, 63.0), (7.1, 55.0), (2.6, 29.9), (-2.6, 29.9), (-7.1, 55.0), (-0.9, 63.0))
PORT_HALF_W, PORT_HALF_H, PORT_OUT = 23.0, 10.5, (152.0, 189.0)  # a docking port on the ring, between two blades
LINK_OUT, LINK_CORE_R = 408.7, 3.62  # the links' middle, and the rod in the cage
LINK_CAGE = ((-31.0, 6.4), (-20.0, 18.2), (20.0, 18.2), (31.0, 6.4))  # a bar of the cage: (along, off the axis)
BEACON_Y = 134.0  # over the top of the mast


def turned(shape: Shape, turn: np.ndarray) -> Shape:
    return shape._replace(tris=shape.tris @ turn.T, normals=shape.normals @ turn.T)


def around(kit: Kit, build: Callable[[Kit], None], turns: Iterable[float]) -> None:
    """Draws what ``build`` puts ahead at every one of the turns."""
    one = Kit()
    build(one)
    for k in turns:
        for shape, section in one.shapes:
            kit.shapes.append((turned(shape, source.turn(k)), section))


def _outline(name: str) -> list[tuple[float, float]]:
    """A round part's outline as the lathe takes it: (height, radius)."""
    return [(float(h), float(r)) for r, h in source.profiles()[name]]


HALF = tuple(k + 0.5 for k in range(source.BLADES))


# --- the ring ----------------------------------------------------------------------------------------------------------------------
def ring(kit: Kit) -> None:
    """The big ring: its bent roof and floor, its walls with rows of windows, ribs, plates, a pipe round it and the five docking ports."""
    p = _outline("ring")
    for a, b, role in ((0, 2, "ring"), (2, 3, "ring"), (3, 4, "ring_wall"), (4, 5, "ring"), (5, 7, "ring"), (7, 8, "ring_wall")):
        kit.add(lathe(AXIS, p[a : b + 1], RING_SIDES, role), solid=True)
    kit.add(lathe(AXIS, [p[8], p[0]], RING_SIDES, "ring"), solid=True)
    lit = []
    for wall, count, rows, share in ((173.0, 160, (-1.9, 1.9), 0.42), (-121.1, 110, (-5.2, 0.0, 5.2), 0.38)):
        flat = abs(wall) * np.cos(np.pi / RING_SIDES) + (0.35 if wall > 0.0 else -0.55)  # the wall is bent, a window is flat
        for row, y in enumerate(rows):
            for k in range(count):
                a = 2.0 * np.pi * (k + 0.5) / count
                port = abs((a / (2.0 * np.pi) * 5.0) % 1.0 - 0.5)  # from the middle between two blades
                hidden = wall > 0.0 and (port < 0.12 or port > 0.34)
                if hidden or _share(k // 5 + 100 * row, 31 + row) < 0.3 or _share(k + 1000 * row, 37) > share / 0.7:
                    continue
                way = np.array([-np.sin(a), 0.0, -np.cos(a)])
                lit.append(place(way * (abs(wall) + 0.3 if wall > 0.0 else flat) + UP * y, way * np.sign(wall), np.cross(UP, way)))
    kit.add(panes(lit, 3.0, 1.5, "window"))
    for side in (1.0, -1.0):
        slope = np.array([0.0, side * 22.5, -8.7])  # off the outer slope
        inner = np.array([0.0, side * 20.8, -4.3])

        def fittings(one: Kit, side: float = side, slope: np.ndarray = slope, inner: np.ndarray = inner) -> None:
            for deg in (0.0, 24.0, 48.0):  # ribs over both slopes
                turn = source.turn(deg / 72.0)
                one.add(turned(slab(place((0.0, side * 8.7, -161.8), slope, AWAY), 22.0, 3.0, 1.3, "steel"), turn),
                        turned(slab(place((0.0, side * 15.2, -140.1), inner, AWAY), 19.0, 3.0, 1.3, "steel"), turn))
            for k, (deg, r, long, wide, high, role) in enumerate(((8.0, 161.0, 9.0, 20.0, 1.2, "pale"), (15.5, 162.0, 12.0, 12.0, 2.6, "machine"), (33.0, 160.0, 11.0, 22.0, 1.2, "hull_panel"),
                                                                  (41.0, 163.0, 8.0, 9.0, 3.4, "machine"), (57.0, 161.0, 12.0, 18.0, 1.2, "pale"), (65.0, 162.0, 9.0, 11.0, 2.8, "machine"))):  # fmt: skip
                if side < 0.0 and k % 3 == 0:
                    continue
                one.add(turned(slab(place((0.0, side * (4.4 + (173.0 - r) * 8.7 / 22.5), -r), slope, AWAY), long, wide, high, role, bevel=0.5), source.turn(deg / 72.0)))

        around(kit, fittings, range(source.BLADES))
        round_, turn = 2.0 * np.pi * np.arange(41) / 40.0, side * 14.9 + side * 2.2
        kit.add(pipe([(142.0 * np.sin(a), turn, -142.0 * np.cos(a)) for a in round_], 1.5, "steel_bright", 4))
    around(kit, _port, HALF)


def _port(kit: Kit) -> None:
    """A docking port: a block with cut corners on the ring's outer wall, its face framed round a dark lock."""
    w, h, (root, end) = PORT_HALF_W, PORT_HALF_H, PORT_OUT
    ring_ = [(w, 0.45 * h), (0.68 * w, h), (-0.68 * w, h), (-w, 0.45 * h), (-w, -0.45 * h), (-0.68 * w, -h), (0.68 * w, -h), (w, -0.45 * h)]
    kit.add(plate([(x, y, -root) for x, y in ring_], AWAY, end - root, "hull"), solid=True)
    face = place((0.0, 0.0, -end), AWAY, UP)
    kit.add(slab(face.moved(0.0), 11.0, 15.0, 0.5, "interior"), slab(face.moved(6.6), 2.0, 19.0, 1.8, "steel"), slab(face.moved(-6.6), 2.0, 19.0, 1.8, "steel"))
    for x in (-8.7, 8.7):
        kit.add(slab(face.moved(0.0, 0.0, x), 11.2, 2.0, 1.8, "steel"))
    kit.add(panes([face.moved(3.2, 0.0, x) for x in (-18.0, -13.6, 13.6, 18.0)], 1.4, 2.8, "window"))


# --- the core, mast and aerial -----------------------------------------------------------------------------------------------------
def core(kit: Kit) -> None:
    """The body under the hub, its five spokes to the ring and its windows."""
    p = _outline("core")
    kit.add(lathe(AXIS, [(p[0][0], 0.0), p[0]], CORE_SIDES, "hull_dark"), solid=True)
    for a, b, role in ((0, 3, "steel"), (3, 5, "hull"), (5, 6, "ring"), (6, 7, "machine"), (7, 9, "ring"), (9, 11, "hull"), (11, 12, "machine"), (12, 15, "hull"), (15, 16, "machine"), (16, 19, "hull"), (19, 20, "steel"), (20, 21, "steel")):
        kit.add(lathe(AXIS, p[a : b + 1], CORE_SIDES, role), solid=True)
    around(kit, _spoke, HALF)
    lit = []
    for y, r, count, share in ((-36.8, 34.1, 40, 0.5), (-30.8, 36.1, 44, 0.5), (-24.7, 34.0, 40, 0.5), (-82.0, 42.1, 48, 0.45)):
        for k in range(count):
            if _share(k // 4 + int(y), 43) > 0.3 and _share(k + 60 * int(y), 47) < share:
                a = 2.0 * np.pi * (k + 0.5) / count
                way = np.array([-np.sin(a), 0.0, -np.cos(a)])
                lit.append(place(way * (r + 0.15) + UP * y, way, np.cross(UP, way)))
    kit.add(panes(lit, 1.8, 1.1, "window"))
    for k in range(10):  # ribs and boxes round the lower disc's roof and the shoulder
        def one(q: Kit, k: int = k) -> None:
            q.add(slab(place((0.0, -76.4, -26.0), (0.0, 32.1, -5.3), AWAY), 24.0 if k % 2 else 15.0, 2.2, 1.2, "steel"))
            q.add(slab(place((0.0, -40.1, -28.0), (0.0, -12.1, -3.4), AWAY), 8.0, 4.0 if k % 2 else 7.0, 1.6, "machine" if k % 2 else "hull_panel"))
            q.add(slab(place((0.0, -64.0, -9.5), (0.0, 1.3, -18.4), UP), 13.0, 2.2, 1.6, "steel"))
        around(kit, one, [k / 2.0 + 0.25])


def _spoke(kit: Kit) -> None:
    """A spoke of the ring with its collars, two conduits and a walk on top."""
    axis = place((0.0, 0.0, 0.0), AWAY, UP)
    kit.add(lathe(axis, SPOKE, 12, "hull"), solid=True)
    for out in (47.0, 77.0, 104.0):
        kit.add(lathe(axis, [(out - 2.5, 8.2), (out - 2.5, 9.6), (out + 2.5, 9.6), (out + 2.5, 8.2)], 12, "steel"))
    for x in (-9.0, 9.0):
        kit.add(pipe([(0.4 * x, 3.0, -28.0), (x, 3.5, -33.0), (x, 3.5, -106.0), (0.25 * x, 1.5, -124.0)], 1.1, "steel_bright", 5))
    for out in (38.0, 62.0, 90.5):
        kit.add(slab(place((0.0, 8.2, -out), UP, AWAY), 11.0, 5.0, 1.5, "machine"))


def mast(kit: Kit) -> None:
    """The mast on the core with its two collars and the five braces that hold the crown."""
    p = _outline("mast")
    for a, b, role in ((1, 3, "steel"), (3, 6, "hull"), (6, 7, "ring"), (7, 8, "ring"), (8, 9, "ring_wall"), (9, 11, "ring"), (11, 13, "hull_dark"), (13, 14, "steel_bright"), (14, 15, "hull"), (15, 16, "machine"), (16, 18, "hull"), (18, 21, "steel"), (21, 22, "steel")):
        kit.add(lathe(AXIS, p[a : b + 1], MAST_SIDES if b < 14 or 14 <= a < 18 else 8, role), solid=b < 12 or a >= 14)

    def brace(one: Kit) -> None:
        one.add(pipe([(0.0, y, -out) for out, y in BRACE], 1.5, "steel", 6))
        one.add(lathe(place((0.0, BRACE[-1][1] - 1.6, -51.8), UP, AWAY), [(0.0, 0.0), (0.0, 5.2), (2.2, 5.2), (2.2, 0.0)], 8, "steel"))
        one.add(slab(place((0.0, 26.0, -11.0), AWAY, UP), 6.0, 5.0, 2.6, "machine"))

    around(kit, brace, HALF)
    lit = []
    for k in range(20):
        if _share(k, 53) < 0.55:
            a = 2.0 * np.pi * (k + 0.5) / 20
            way = np.array([-np.sin(a), 0.0, -np.cos(a)])
            lit.append(place(way * 17.75 + UP * 49.4, way, np.cross(UP, way)))
    kit.add(panes(lit, 1.8, 1.1, "window"))


def crown(kit: Kit) -> None:
    """The small ring round the mast, its windows and ribs."""
    p = _outline("crown")
    for a, b, role in ((0, 3, "ring"), (3, 4, "ring_wall"), (4, 7, "ring"), (7, 8, "ring_wall")):
        kit.add(lathe(AXIS, p[a : b + 1], CROWN_SIDES, role), solid=True)
    kit.add(lathe(AXIS, [p[8], p[0]], CROWN_SIDES, "ring"), solid=True)
    lit = []
    for k in range(80):
        a = 2.0 * np.pi * (k + 0.5) / 80
        if abs((a / (2.0 * np.pi) * 5.0) % 1.0 - 0.5) > 0.2 and _share(k // 4, 59) > 0.25 and _share(k, 61) < 0.6:
            way = np.array([-np.sin(a), 0.0, -np.cos(a)])
            lit.append(place(way * 68.2 + UP * 64.2, way, np.cross(UP, way)))
    kit.add(panes(lit, 2.0, 1.2, "window"))

    def ribs(one: Kit) -> None:
        for side in (1.0, -1.0):
            y, slope = 64.15 + side * 3.7, (0.0, side * 8.9, -3.6)
            one.add(slab(place((0.0, y, -63.5), slope, AWAY), 9.0, 2.0, 0.9, "steel"), turned(slab(place((0.0, y, -63.5), slope, AWAY), 5.5, 7.0, 1.2, "hull_panel"), source.turn(0.25)))

    around(kit, ribs, [k / 2.0 + 0.25 for k in range(10)])


def fins(kit: Kit) -> None:
    """The ten pairs of fins on the crown, an upper and a lower one each: thin plates that catch the light."""

    def pair(one: Kit) -> None:
        for x in (-FIN_X, FIN_X):
            one.add(slab(place((x, 64.0, -67.4), AWAY, UP), 4.6, 2.6, 2.6, "steel"))
            for outline, top, foot, role in ((FIN_UP, (101.4, 69.5), (62.0, 69.2), "fin"), (FIN_DOWN, (66.0, 69.2), (29.9, 84.0), "fin")):
                at = [(x + a, y, -float(np.interp(y, (foot[0], top[0]), (foot[1], top[1])))) for a, y in outline]
                out = np.array([0.0, foot[1] - top[1], -(top[0] - foot[0])])
                one.add(plate(at, out, 0.5 * FIN_THICK_M, role, sink=0.5 * FIN_THICK_M), _back(plate(at, -out, 0.5 * FIN_THICK_M, role, sink=-0.5 * FIN_THICK_M + 0.02)))

    around(kit, pair, HALF)


def _back(p: Shape) -> Shape:
    """Only the far face of a plate, its underside; the rim is the other plate's."""
    keep = np.abs((p.normals[:, 0] * p.normals[-1, 0]).sum(axis=1)) > 0.99
    return p._replace(tris=p.tris[keep], normals=p.normals[keep], uv=p.uv[keep])


def aerial(kit: Kit) -> None:
    """The antenna under the core, with its stays."""
    p = _outline("aerial")
    kit.add(lathe(AXIS, p[1:], AERIAL_SIDES, "steel"), solid=True)

    def stay(one: Kit) -> None:
        one.add(beam((0.0, -149.0, -0.9), (0.0, -97.5, -10.0), 0.7, 0.7, "steel"))

    around(kit, stay, [k * 5.0 / 8.0 for k in range(8)])


# --- the links ---------------------------------------------------------------------------------------------------------------------
def link(kit: Kit) -> None:
    """The link between two blades, ahead: tanks on a rod, and in the middle a cage of bars round two discs."""
    axis = place((0.0, 0.0, -LINK_OUT), (1.0, 0.0, 0.0), UP)
    line = [(float(a), float(r)) for a, r in source.profiles()["link"]]
    middle = next(k for k, (a, _r) in enumerate(line) if a > 0.0)
    ends = line[: middle - 1], line[middle + 1 :]  # without the plain tube that stands for the cage
    kit.add(lathe(axis, [(line[0][0], 0.0), *ends[0], (-24.0, 11.4), (-24.0, LINK_CORE_R)], LINK_SIDES, "hull"), solid=True)
    kit.add(lathe(axis, [(24.0, LINK_CORE_R), (24.0, 11.4), *ends[1], (line[-1][0], 0.0)], LINK_SIDES, "hull"), solid=True)
    kit.add(lathe(axis, [(-24.0, LINK_CORE_R), (24.0, LINK_CORE_R)], 8, "machine"))
    for at in (-3.8, 3.8):
        kit.add(lathe(axis.moved(0.0, at), [(-1.2, 3.0), (-1.2, 11.4), (1.2, 11.4), (1.2, 3.0)], LINK_SIDES, "steel"))
    for k in range(8):
        a = np.pi * (k + 0.5) / 4.0
        way = np.cos(a) * UP + np.sin(a) * AWAY
        mid = np.array([0.0, 0.0, -LINK_OUT])
        kit.add(pipe([mid + np.array([s, 0.0, 0.0]) + way * r for s, r in LINK_CAGE], 1.3, "steel_bright", 4))


def kits() -> dict[str, Kit]:
    """The hub's shapes by module, and one ``link``, ahead."""
    out: dict[str, Kit] = {}
    for build in (core, ring, mast, crown, fins, aerial, link):
        out[build.__name__] = Kit()
        build(out[build.__name__])
    return out


__all__ = ["AXIS", "BEACON_Y", "HALF", "LINK_OUT", "PORT_HALF_H", "PORT_HALF_W", "PORT_OUT", "SPOKE", "around", "kits", "turned"]
