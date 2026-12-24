"""The Hyperion's sizes and the small helpers every part of it builds with.

Two sources. The reference model (``ea_hyperion_data/stations.json``, written by ``tools/refview/ea_hyperion_measure.py``) gives the shape and
the proportions; it is a print miniature, so what it does not have (the paint, the marks, the lamps) and where the show's pictures clearly
show a part at another size or place, the size is read off the picture named beside it, with a camera fitted on the model. The pictures:
01.jpg to 04.jpg and "Pasted image (4)", "(6)" and "(7)", written (4), (6) and (7) here.

Frame: x to starboard from the hull's axis, y up from the middle of the model's box, z aft from the antenna rods' tips, m. The rods run
from 0 to 87 m, the body from there to 1 144 m and the bells to 1 188 m.
"""

from __future__ import annotations

import json
from functools import cache
from pathlib import Path

import numpy as np

from . import capital as cp
from .capital_hull import HullRoles

DATA = Path(__file__).with_name("ea_hyperion_data") / "stations.json"


@cache
def measured() -> dict:
    """The reference model's own sizes (its table's ``_comment`` says what each row holds)."""
    return json.loads(DATA.read_text(encoding="utf-8"))


LENGTH_M = 1188.0
BOW_Z, FORE_END_Z = 87.4, 510.4  # the bow's face and the forward hull's square aft end
ROOF_Y = 36.0
BOW_BANDS = ((BOW_Z, 103.0), (151.0, 198.0))  # the blue ring round the nose and the bow band (01.jpg, (4), (6))
AFT_BAND = (410.0, 450.0)  # (6), 02.jpg
MAGAZINE_Z = 277.0  # where the hull stops widening: the bow's section ends and the magazine's begins
# The forward hull's half width and floor: the model's from the bow band aft; the show's nose is a quarter narrower at the face ((4), (7), 04.jpg).
HALF_W = [(BOW_Z, 37.6), (103.0, 42.0), (151.0, 54.7), *((z, w) for z, w, _, _ in measured()["fore"] if z > 190.0)]
FLOOR_Y = [(BOW_Z, -11.5), (96.0, -15.6), *((z, y) for z, _, y, _ in measured()["fore"] if z > 100.0)]
EDGE_R = 11.5  # the hull's rounded edges ((4), 03.jpg)

DECK_Z = (165.0, 178.0, 217.0, 442.0)  # the raised deck's nose, the gun well's ends (01.jpg) and its end inside the tower
DECK_W = 34.5
DECK_TOP = [(165.0, 36.3), (171.0, 38.0), (178.0, 41.5), (185.0, 45.4), (200.0, 52.4), (217.0, 58.2), (230.0, 61.8), (250.0, 64.2), (277.0, 65.0), (442.0, 65.0)]  # its nose rounder than the model's (02.jpg, (6))
WELL_W, WELL_FLOOR = 19.5, 36.8  # the open well in the deck's slope where the roof cannons stand (01.jpg)
KEEL_W = 29.8
KEEL_BOTTOM = [(142.0, -26.0), (149.0, -37.0), (175.0, -66.0), (190.0, -72.0), (240.0, -73.0), (287.0, -71.0), (345.0, -60.0), (417.0, -47.8)]  # (4), (6), (7)
CHIN = (15.0, -44.0, 178.0)  # the dark opening in the keel pod's front, up to the hull's floor: half width, foot ((4), (7)), and where its back stands
LINE_X = (40.0, 47.8)  # the blue line along the roof from the bow band to the aft band (01.jpg)
FLOOR_LINE_X = (31.0, 38.0)  # and along the floor beside the pod (4)

WING_PLAN = [(z, w) for z, w in measured()["wing"]]  # the stubby side wings
WING_Z = (426.0, FORE_END_Z)
WING_Y = (-6.4, -48.6)

TOWER_TOP, TOWER_BOTTOM = 123.6, -124.7
TOWER_AFT_Z = 562.4
TOWER_BANDS = ((72.5, 95.5), (-85.0, -60.0))  # (6), 04.jpg, (4)
_FRONT = {y: z for y, z in measured()["tower_front"]}
TOWER_FRONT = [(TOWER_BOTTOM, 489.0), (-106.5, _FRONT[-106.5]), (-80.0, _FRONT[-80.0]), (-64.0, _FRONT[-64.0]), (-53.0, 447.0), (58.0, 447.0), (74.6, _FRONT[74.6]), (85.2, _FRONT[85.2]),
               (106.5, _FRONT[106.5]), (TOWER_TOP, 488.0)]
TOWER_W = [(TOWER_BOTTOM, 26.8), *((y, w) for y, w in measured()["tower_width"]), (TOWER_TOP, 28.0)]
BLADE_Z = 605.3  # the fin behind the tower
BLADE = ((88.0, -85.0), (57.0, -65.0))  # its top and foot at the tower and at its aft edge: the show's slopes down from the blue bands (6)
BLADE_W = (27.7, 16.8)

SPINE_W, COVER_Y, BEAM_W, BEAM_Y = 18.8, (34.0, 55.7), 26.0, (20.8, 34.0)  # the light cover over the spine's deep beam ((6), 03.jpg)
AFT_COVER_W, AFT_COVER_Y, AFT_COVER_R, AFT_BEAM_W, AFT_BEAM_Y = 17.8, (36.0, 52.4), 2.5, 16.0, (28.6, 36.0)  # the same aft of the module
AFT_RIDGE_W, AFT_RIDGE_Y = 6.8, (27.0, 55.7)  # the low ridge on its top and the rib under it
BUMP_Z, BUMP_TOP = (624.0, 650.0, 782.0, 804.0), 68.4  # the hangar bump; the show's runs on to the module (6)
CHORD_W, CHORD_H = 16.4, 14.0
CHORD_FORE, CHORD_AFT = [(603.0, -66.5), (808.0, -6.0)], [(890.0, 2.3), (1071.8, -41.5)]  # the lower chords' undersides ((6); the model)
MODULE_Z, MODULE_W, MODULE_Y = (806.6, 891.3), 73.5, (-5.6, 70.1)
BLOCK_Z, BLOCK_W, BLOCK_Y, BLOCK_R = (1070.8, 1144.1), 152.7, (-62.0, 70.1), 22.0  # as wide as the model's, its floor deeper ((4), (6))
ENGINE_Y, NOZZLE_X, NOZZLE_R = 4.0, 80.2, 34.1  # the bells stand at the middle of the block's height (6)
TANK_X, TANK_YS, TANK_R, TANK_Z = 80.3, (46.0, -44.0), 10.3, 1005.0  # the radius from (6)

# Three single-Starfury bays in each flank of the bump. The doors are sized for a 17.9 x 8.1 m Starfury with 2 m clear, whatever the hull's
# length; each stands in a dark frame of the size the pictures show the whole door at ((6), 03.jpg). The halls are 15.5 m deep, back to back.
FURY_BAY_ZS = (677.0, 720.0, 763.0)
FURY_BAY_Y, FURY_BAY_MOUTH, FURY_BAY_DEPTH, FURY_BAY_WALL = 49.5, (21.9, 12.1), 15.5, 0.5
FURY_FRAME, FURY_FRAME_X = (36.0, 23.0), 20.4  # each frame's size (along z, up) and its face, where the door is
STARFURIES_PER_BAY = 1
FURY = "starfury_ally"
PORT_Y, PORT_R = 106.0, 6.5  # the docking port on the tower's aft face, midway between the fin and the roof

HULL = HullRoles(side="hull", deck="hull_panel", keel="hull")  # the show's ship is light all over, its keel too
DARK = HullRoles(side="hull_dark", deck="hull_dark", keel="hull_dark")
BEAM = HullRoles(side="spine_beam", deck="spine_beam", keel="spine_beam")
PANEL = HullRoles(side="hull_panel", deck="hull_panel", keel="hull_panel")
BAND = HullRoles(side="stripe", deck="stripe", keel="stripe", cap="stripe")
LAMP = HullRoles(side="white_lamp", deck="white_lamp", keel="white_lamp")
WELL_LAMP = HullRoles(side="well_lamp", deck="well_lamp", keel="well_lamp")  # the dim strips behind the roof cannons
TEAL = HullRoles(side="teal", deck="teal", keel="teal")


def put(section: str, m: cp.Module, side: str = cp.CENTRE) -> cp.Module:
    return m.in_section(section).on_side(side)


def at(v: float, table: list[tuple[float, float]]) -> float:
    return float(np.interp(v, [a for a, _ in table], [b for _, b in table]))


def eased(table: list[tuple[float, float]], v: float, reach: float = 7.5) -> list[tuple[float, float]]:
    """The table with its bend at ``v`` rounded over ``reach`` to each side, straight through ``v`` itself so two parts that meet there share a normal."""
    value, step = at(v, table), 1.0
    before, after = (value - at(v - step, table)) / step, (at(v + step, table) - value) / step
    curve = {v + d: value + before * d + (after - before) * (d + reach) ** 2 / (4.0 * reach) for d in (-reach, -0.5 * reach, 0.5 * reach, reach)}
    curve[v] = 0.5 * (curve[v - 0.5 * reach] + curve[v + 0.5 * reach])
    return sorted([(a, b) for a, b in table if abs(a - v) >= reach] + list(curve.items()))


def painted(v: float, bands: tuple[tuple[float, float], ...]) -> bool:
    return any(lo < v < hi for lo, hi in bands)
