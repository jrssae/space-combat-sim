"""The Hyperion's forward hull: the nose with its antenna array, the wedge with its painted bands, the raised deck with the roof cannons' well,
the keel pod with the chin array, and the stubby side wings. Sizes are in ``ea_hyperion_dims.py``."""

from __future__ import annotations

import dataclasses

import numpy as np

from ..core.geometry import Material
from ..styles import Style
from . import capital as cp
from . import capital_fittings as fittings
from . import capital_lofts as lofts
from . import capital_solids as cs
from .ea_hyperion_dims import (
    AFT_BAND, BAND, BOW_BANDS, BOW_Z, CHIN, DARK, DECK_TOP, DECK_W, DECK_Z, EDGE_R, FLOOR_LINE_X, FLOOR_Y, FORE_END_Z, HALF_W, HULL, KEEL_BOTTOM, KEEL_W, LAMP, LINE_X, MAGAZINE_Z, PANEL,
    ROOF_Y, TEAL, WELL_FLOOR, WELL_LAMP, WELL_W, WING_PLAN, WING_Y, WING_Z, at, eased, painted, put,
)  # fmt: skip

NOSE_FLOOR_Z = BOW_Z + 4.0  # the panel set back inside the blue rim
NOSE_RIM = ((NOSE_FLOOR_Z, 4.2), (BOW_Z + 0.6, 3.6), (BOW_Z, 2.6), (BOW_Z + 0.4, 1.1), (BOW_Z + 2.0, 0.0))  # the rim's rounded lip: z, how far in from the hull's outline


# --- the wedge -----------------------------------------------------------------------------------------------------------------
SIDE, FLOOR = eased(HALF_W, MAGAZINE_Z), eased(FLOOR_Y, MAGAZINE_Z)  # the flank and the floor as drawn; the collision keeps the plain bend outside them


def outline(z: float, inset: float = 0.0) -> list[tuple[float, float]]:
    """The forward hull's cross-section at ``z``, drawn in by ``inset``."""
    return lofts.rounded(at(z, SIDE) - inset, ROOF_Y - inset, at(z, FLOOR) + inset, EDGE_R - inset)


def hit_outline(z: float) -> list[tuple[float, float]]:
    return lofts.octagon(at(z, HALF_W), ROOF_Y, at(z, FLOOR_Y), EDGE_R)


def _wedge_paint(c: np.ndarray, n: np.ndarray) -> str:
    if n[2] < -0.9 and c[2] > NOSE_FLOOR_Z - 0.5:
        return "hull_panel"
    return "stripe" if painted(c[2], (*BOW_BANDS, AFT_BAND)) else "hull"


def fore_hull(s: Style) -> list[cp.Module]:
    """The wedge from the nose's recessed panel to the square aft face, in the bow's and the magazine's halves."""
    stations, bends = sorted({z for z, _ in SIDE} | {z for z, _ in FLOOR}), sorted({z for z, _ in HALF_W} | {z for z, _ in FLOOR_Y})
    bow, aft = [z for z in stations if BOW_Z < z <= MAGAZINE_Z], [z for z in stations if z >= MAGAZINE_Z]
    bow_hits, aft_hits = [z for z in bends if BOW_Z < z <= MAGAZINE_Z], [z for z in bends if z >= MAGAZINE_Z]
    lip = [lofts.ring(outline(BOW_Z if z < BOW_Z + 2.0 else z, inset), z) for z, inset in NOSE_RIM]
    out = [put("bow", lofts.shell("fore_bow", [*lip, *(lofts.ring(outline(z), z) for z in bow)], s, _wedge_paint,
                                  lofts.between([(z, hit_outline(z)) for z in (BOW_Z, *bow_hits)]), cuts=[(2, z) for band in BOW_BANDS for z in band[1:]] + [(2, BOW_BANDS[1][0])])),
           put("magazine", lofts.shell("fore_aft", [lofts.ring(outline(z), z) for z in aft], s, _wedge_paint, lofts.between([(z, hit_outline(z)) for z in (aft_hits[0], aft_hits[1], *aft_hits[-2:])]),
                                       cuts=[(2, z) for z in AFT_BAND]))]
    return [*out, *nose_panel(s), *front_array(s), *aft_face(s)]


# The nose panel's fittings, off (4): boxes (x, y of the middle, width, height, how far proud, role), as seen from ahead with starboard on the left.
_PANEL = (
    *((21.0, 31.2 - 3.3 * k, 8.3, 1.8, 1.6, "hull_dark") for k in range(4)),  # the ladders of short ribs
    *((21.1, 5.4 - 3.3 * k, 8.3, 2.3, 1.6, "hull_dark") for k in range(4)),
    (19.8, 18.0, 32.4, 1.1, 2.2, "hull_dark"), (19.8, 16.7, 32.4, 1.0, 1.7, "nozzle"), (19.8, 10.4, 32.4, 1.1, 2.2, "hull_dark"), (19.8, 9.1, 32.4, 1.0, 1.7, "nozzle"),  # the long pipes
    (-14.2, 30.9, 32.0, 2.2, 1.8, "hull_dark"), (-14.2, -6.0, 32.0, 2.0, 1.8, "hull_dark"),
    *((x, 15.5, 2.5, 21.5, 2.2, "hull_dark") for x in (-5.1, -13.3, -21.2, -29.1)),  # the lamp's channel and the bars beside it
    (-9.1, 21.7, 4.6, 7.2, 0.8, "nozzle"),
)


def nose_panel(s: Style) -> list[cp.Module]:
    """The pipes, ribs and channels on the panel inside the nose's rim."""
    out = []
    for k, (x, y, w, h, proud, role) in enumerate(_PANEL):
        roles = dataclasses.replace(DARK, side=role, deck=role, keel=role)
        out.append(lofts.greeble(cs.box(f"nose_fitting_{k + 1}", (x - 0.5 * w, y - 0.5 * h, NOSE_FLOOR_Z - proud), (x + 0.5 * w, y + 0.5 * h, NOSE_FLOOR_Z + 0.5), s, roles,
                                        skin=cp.SKIN_FITTING)))
    return [put("bow", m, cp.LONE) for m in out]


RED, BLUE = (1.0, 0.1, 0.06), (0.25, 0.4, 1.0)
# The nose array (4): each rod's place on the panel, where its tip stands and the light it carries, if any.
NOSE_RODS = (
    (30.7, 22.3, 28.0, RED), (-24.6, 21.5, 58.0, RED), (28.3, 10.7, 0.0, None), (-16.8, 11.8, 41.5, None), (2.2, 6.3, 77.0, RED), (-8.5, 0.3, 16.0, BLUE),
    (14.9, -2.9, 30.5, None), (-24.6, 0.2, 52.5, BLUE),
)
# The chin array in the keel pod's opening, straight ahead, its lights where (4) and (7) show them.
CHIN_RODS = ((8.6, -29.6, 102.0, BLUE), (9.2, -36.4, 106.0, BLUE), (-0.5, -36.0, 112.0, RED), (-11.5, -35.2, 98.0, RED), (3.8, -32.8, 121.0, None), (-6.2, -40.2, 118.0, None))
NOSE_LAMP = (-14.3, 24.3, BOW_Z - 1.5, 4.8)  # the large white lamp (4): its middle and radius
ROD_R, ROD_TIP_R = 1.5, 0.4


def _rods(name: str, rods: tuple, root_z: float, s: Style) -> cp.Module:
    """Tapered antenna rods standing straight ahead out of ``root_z``, each with its tip light."""
    parts, points = [], []
    for k, (x, y, tip, light) in enumerate(rods):
        length = root_z - tip
        scale = min(1.0, 0.55 + 0.45 * length / 70.0)
        profile = [(0.0, 0.0), (0.0, 1.45 * ROD_R * scale), (2.4, 1.45 * ROD_R * scale), (2.4, ROD_R * scale), (length, ROD_TIP_R), (length, 0.0)]
        parts.append(cs.round_body(f"{name}_{k + 1}", (x, y, root_z), (x, y, tip), profile, s, s.material("antenna"), sides=18, creases={1, 2, 3, 4}, skin=cp.SKIN_NONE))
        if light is not None:
            points.append(fittings.tip_light(f"light_{name}_{k + 1}", (x, y, tip), (0.0, 0.0, -1.0), light, 2.6))
    hits = [cs.round_body(f"{name}_{k + 1}_hit", (x, y, root_z), (x, y, tip), [(0.0, ROD_R), (root_z - tip, ROD_TIP_R)], s, s.material("antenna"), sides=6).shapes[0]
            for k, (x, y, tip, _) in enumerate(rods)]
    return dataclasses.replace(cs.compound(name, parts), shapes=tuple(hits), hardpoints=tuple(points), fine=0.3)


def front_array(s: Style) -> list[cp.Module]:
    """The nose's antenna rods and the large white lamp among them."""
    x, y, z, r = NOSE_LAMP
    arc = [(r - r * np.cos(a), r * np.sin(a)) for a in np.linspace(0.0, 0.8 * np.pi, 9)]
    lamp = cs.round_body("nose_lamp", (x, y, z - r), (x, y, NOSE_FLOOR_Z + 0.5), [*arc, (arc[-1][0], 2.2), (NOSE_FLOOR_Z + 0.5 - z + r, 2.2), (NOSE_FLOOR_Z + 0.5 - z + r, 0.0)],
                         s, [*([s.material("white_lamp")] * 8), *([s.material("hull_dark")] * 3)], sides=20, creases={8, 9, 10}, skin=cp.SKIN_NONE)
    return [put("bow", _rods("nose_rod", NOSE_RODS, NOSE_FLOOR_Z + 0.5, s), cp.LONE), put("bow", lamp, cp.LONE)]


def aft_face(s: Style) -> list[cp.Module]:
    """The forward hull's aft face beside the tower (03.jpg): a framed opening onto machinery, and five teal fins beside it."""
    z = FORE_END_Z
    x0, x1, y0, y1 = 54.5, 69.0, -2.0, 25.0
    out = [cs.box("aft_window_r", (x0, y0, z - 0.5), (x1, y1, z + 0.3), s, dataclasses.replace(DARK, side="bore", deck="bore", keel="bore"), skin=cp.SKIN_NONE)]
    for k, (a, b) in enumerate((((x0 - 2.4, y0 - 2.4), (x1 + 2.4, y0)), ((x0 - 2.4, y1), (x1 + 2.4, y1 + 2.4)), ((x0 - 2.4, y0), (x0, y1)), ((x1, y0), (x1 + 2.4, y1)))):
        out.append(cs.box(f"aft_window_frame_{k + 1}_r", (*a, z - 0.5), (*b, z + 4.5), s, HULL, skin=cp.SKIN_FITTING))
    for k, (cx, cy, w, h, deep) in enumerate(((58.0, 6.0, 4.0, 13.0, 2.8), (64.2, 3.6, 5.0, 8.0, 3.4), (61.6, 17.4, 9.0, 3.4, 3.0), (65.2, 11.6, 2.0, 11.0, 2.2), (57.6, 22.0, 3.0, 4.0, 2.4))):
        out.append(cs.box(f"aft_machine_{k + 1}_r", (cx - 0.5 * w, cy - 0.5 * h, z - 0.4), (cx + 0.5 * w, cy + 0.5 * h, z + deep), s, dataclasses.replace(DARK, side="nozzle", deck="hull_dark"),
                          skin=cp.SKIN_FITTING))
    for k in range(5):
        y = -4.4 + 5.6 * k
        out.append(cs.convex(f"aft_fin_{k + 1}_r", [(x, y + dy, z + dz) for x in (38.5, 50.0) for dy, dz in ((0.0, -0.5), (4.4, -0.5), (0.6, 8.5), (1.8, 8.5))], s, TEAL, skin=cp.SKIN_FITTING))
    return [put("magazine", m if m.name == "aft_window_r" else lofts.greeble(m), cp.RIGHT) for m in out]


# --- the raised deck and the roof cannons' well ----------------------------------------------------------------------------------
def deck_outline(z: float) -> list[tuple[float, float]]:
    """The deck's cross-section: upright flanks, the edges rounded, leaning in toward the tower."""
    top = at(z, DECK_TOP)
    w = at(z, [(165.0, 21.0), (168.0, 25.0), (174.0, 28.5), (185.0, 32.0), (200.0, DECK_W)])
    lean = at(z, [(MAGAZINE_Z, 0.0), (DECK_Z[3], 5.4)])
    foot = ROOF_Y - 1.5
    r = min(13.0, 0.85 * (top - foot))
    arc = [(w - lean - r + r * np.cos(a), top - r + r * np.sin(a)) for a in np.linspace(0.0, 0.5 * np.pi, 7)]
    return [(w, foot), *arc, *((-x, y) for x, y in reversed(arc)), (-w, foot)]


def _deck_hit(z: float) -> list[tuple[float, float]]:
    ring = deck_outline(z)
    return [ring[0], ring[1], ring[4], ring[7], ring[8], ring[11], ring[14], ring[15]]


def _well_side(z: float) -> list[tuple[float, float]]:
    """The deck's starboard part beside the well."""
    ring = deck_outline(z)[:8]
    top = ring[-1][1]
    return [*ring[:-1], (max(ring[-1][0], WELL_W + 0.2), top), (WELL_W, top), (WELL_W, ring[0][1])]


def deck(s: Style) -> list[cp.Module]:
    """The raised deck: its sloping nose, the open well with the lit panels in its back wall, the flat to the tower, and the blue line along
    the roof and the floor on each side."""
    z0, z1, z2, z3 = DECK_Z
    paint = lambda c, n: "hull_panel" if n[1] > 0.6 else "hull"  # noqa: E731
    nose = [z0, 168.0, 171.0, 174.0, z1]
    slope = [z1, 185.0, 192.0, 200.0, 208.0, z2]
    flat = [z2, 223.0, 230.0, 240.0, 250.0, 263.0, MAGAZINE_Z, 330.0, 385.0, z3]

    def body(name: str, zs: list[float], outline_of, hits: list[float], hit_of) -> cp.Module:  # noqa: ANN001 - outlines by z
        return lofts.shell(name, [lofts.ring(outline_of(z), z) for z in zs], s, paint, lofts.between([(z, hit_of(z)) for z in hits]))
    out = [put("bow", body("deck_nose", nose, deck_outline, [z0, 171.0, z1], _deck_hit)),
           put("bow", body("deck_well_side_r", slope, _well_side, [z1, 200.0, z2], _well_side), cp.RIGHT),
           put("bow", cs.box("deck_well_floor", (-WELL_W - 1.0, ROOF_Y - 1.0, z1 - 1.0), (WELL_W + 1.0, WELL_FLOOR, z2 + 1.0), s, DARK)),
           put("bow", cs.box("deck_well_back", (-WELL_W, WELL_FLOOR - 0.5, z2 - 0.6), (WELL_W, 57.0, z2 + 0.5), s, DARK, skin=cp.SKIN_FITTING)),
           put("magazine", body("deck_flat", flat, deck_outline, [z2, 230.0, 250.0, MAGAZINE_Z, 385.0, z3], _deck_hit))]
    out += [put("bow", lofts.greeble(cs.box(f"deck_well_lamp_{k + 1}_r", (x - 2.2, 41.0, z2 - 1.1), (x + 2.2, 55.4, z2 - 0.5), s, WELL_LAMP, skin=cp.SKIN_NONE)), cp.RIGHT)
            for k, x in enumerate((3.8, 15.0))]
    x0, x1 = LINE_X
    out.append(put("magazine", lofts.greeble(cs.box("roof_line_r", (x0, ROOF_Y - 0.2, BOW_BANDS[1][1]), (x1, ROOF_Y + 0.2, AFT_BAND[0]), s, BAND, skin=cp.SKIN_FITTING)), cp.RIGHT))
    stops = [BOW_BANDS[1][1], *(z for z, _ in FLOOR_Y if BOW_BANDS[1][1] < z < AFT_BAND[0]), AFT_BAND[0]]
    for k, (a, b) in enumerate(zip(stops, stops[1:], strict=False)):
        corners = [(x, at(z, FLOOR_Y) + dy, z) for z in (a, b) for x in FLOOR_LINE_X for dy in (-0.2, 0.6)]
        out.append(put("magazine", lofts.greeble(cs.convex(f"floor_line_{k + 1}_r", corners, s, BAND, skin=cp.SKIN_FITTING)), cp.RIGHT))
    # Two short lit slots over a dark one on each flank of the deck (02.jpg, (6)).
    for k, (y, role) in enumerate(((55.0, "white_lamp"), (47.4, "white_lamp"), (40.4, "bore"))):
        roles = dataclasses.replace(LAMP, side=role, deck=role, keel=role)
        out.append(put("magazine", lofts.greeble(cs.box(f"deck_slot_{k + 1}_r", (DECK_W - (2.6 if y > 50.0 else 0.8), y - 2.0, 267.5), (DECK_W + 0.25, y + 2.0, 276.5), s, roles, skin=cp.SKIN_NONE)), cp.RIGHT))
    return out


# --- the keel pod and the chin array ---------------------------------------------------------------------------------------------
def _keel_outline(z: float) -> list[tuple[float, float]]:
    bottom = at(z, KEEL_BOTTOM)
    top = at(z, FLOOR_Y) + 6.0
    r = min(9.0, 0.6 * (top - bottom))
    return lofts.rounded(KEEL_W, top, bottom, 0.6, r)


def keel(s: Style) -> list[cp.Module]:
    """The pod under the forward hull: closed from the chin opening's back wall aft; ahead of it two cheeks and a lip round the opening, which
    runs up to the hull's floor."""
    half, y0, back = CHIN
    zs = [back, 190.0, 215.0, 240.0, MAGAZINE_Z, 287.0, 316.0, 345.0, 380.0, 415.0]
    hit = lambda z: lofts.octagon(KEEL_W, at(z, FLOOR_Y) + 6.0, at(z, KEEL_BOTTOM), 0.6, min(9.0, 0.6 * (at(z, FLOOR_Y) + 6.0 - at(z, KEEL_BOTTOM))))  # noqa: E731
    paint = lambda c, n: "bore" if n[2] < -0.9 and abs(c[0]) < half and c[1] > y0 else "hull"  # noqa: E731
    bow, aft = [z for z in zs if z <= MAGAZINE_Z], [z for z in zs if z >= MAGAZINE_Z]
    out = [put("bow", lofts.shell("keel_bow", [lofts.ring(_keel_outline(z), z) for z in bow], s, paint, lofts.between([(z, hit(z)) for z in bow]),
                                  cuts=((0, -half), (0, half), (1, y0)))),
           put("magazine", lofts.shell("keel_aft", [lofts.ring(_keel_outline(z), z) for z in aft], s, "hull", lofts.between([(z, hit(z)) for z in aft])))]

    def corner(z: float) -> np.ndarray:  # a cheek's cross-section: its outer lower edge rounded
        bottom, top, r = at(z, KEEL_BOTTOM), at(z, FLOOR_Y) + 6.0, 9.0
        r = min(r, 0.6 * (top - bottom))
        arc = [(KEEL_W - r + r * np.cos(a), bottom + r + r * np.sin(a)) for a in np.linspace(-0.5 * np.pi, 0.0, 7)]
        return lofts.ring([(half, bottom), *arc, (KEEL_W, top), (half, top)], z)
    front = KEEL_BOTTOM[0][0]
    cheek = [front, 145.0, 149.0, 162.0, 175.0, back + 0.5]
    spans = [np.concatenate([corner(a)[[0, 2, 4, 6, 8, 9]], corner(b)[[0, 1, 2, 4, 6, 7, 8, 9]]]) for a, b in ((front, 149.0), (149.0, 175.0), (175.0, back + 0.5))]
    out.append(put("bow", lofts.shell("keel_cheek_r", [corner(z) for z in cheek], s, "hull", spans), cp.RIGHT))
    z_at = lambda y: at(-y, [(-b, z) for z, b in KEEL_BOTTOM[:3]])  # noqa: E731 - where the pod's sloping front stands at a height
    sunk = 0.15  # off the cheeks' own front, so the two never share a face
    lip = [(z_at(y0) + sunk, y0), (KEEL_BOTTOM[2][0] + sunk, KEEL_BOTTOM[2][1]), (back + 0.5, at(back, KEEL_BOTTOM)), (back + 0.5, y0)]
    out.append(put("bow", cs.convex("keel_lip", [(x, y, z) for x in (-half - 0.5, half + 0.5) for z, y in lip], s, HULL)))
    for k, (x, y, w, h) in enumerate(((-6.0, -42.6, 12.0, 1.4), (6.0, -33.8, 12.0, 1.4), (0.5, -38.4, 1.4, 9.0))):  # ribs on the opening's back wall
        out.append(put("bow", lofts.greeble(cs.box(f"chin_rib_{k + 1}", (x - 0.5 * w, y - 0.5 * h, back - 1.6), (x + 0.5 * w, y + 0.5 * h, back + 0.2), s, DARK, skin=cp.SKIN_FITTING)), cp.LONE))
    out.append(put("bow", _rods("chin_rod", CHIN_RODS, back + 0.3, s), cp.LONE))
    return out


# --- the side wings --------------------------------------------------------------------------------------------------------------
THRUSTER_X, THRUSTER_YS, THRUSTER_R = 90.0, (-18.6, -36.4), 7.4  # the model's heights; 03.jpg shows the arched opening round them
OPENING_W, RIM = 11.6, 1.8


def _wing_outline(z: float) -> tuple[float, float, float, float]:
    nose = at(z, [(426.0, 5.0), (428.0, 2.8), (432.0, 1.2), (437.0, 0.3), (442.0, 0.0)])  # the front edges rounded over
    return at(z, WING_PLAN), WING_Y[0] - nose, WING_Y[1] + nose, 9.0


def side_wings(s: Style) -> list[cp.Module]:
    """The stubby wings: one slab through the hull under the tower's front, its front rounded, two thruster bells in each aft face behind an
    arched opening, a teal panel beside it (03.jpg)."""
    z0, z1 = WING_Z
    zs = [*(z for z, _ in WING_PLAN[:-1]), z1]
    out = [put("magazine", lofts.shell("side_wings", [lofts.ring(lofts.rounded(*_wing_outline(z)), z) for z in zs], s, "hull",
                                       lofts.between([(z, lofts.octagon(*_wing_outline(z))) for z in (z0, 437.0, 458.0, 478.0, z1)])))]
    out.append(put("magazine", cs.box("wing_panel_r", (40.0, WING_Y[1] + 3.0, z1 - 0.5), (74.8, WING_Y[0] - 5.0, z1 + 0.5), s, TEAL, skin=cp.SKIN_FITTING), cp.RIGHT))
    move = lambda ring_, z: np.array([(x + THRUSTER_X, y, z) for x, y in ring_])  # noqa: E731
    top, low = WING_Y[0] - 3.2, WING_Y[1] + 3.2
    inner, rim_out = lofts.rounded(OPENING_W, top, low, 8.0), lofts.rounded(OPENING_W + RIM, top + RIM, low - RIM, 9.6)
    out.append(put("magazine", lofts.shell("wing_opening_r", [move(inner, z) for z in (z1 - 0.5, z1 + 0.35)], s, "bore", [], skin_kind=cp.SKIN_NONE, covered=False), cp.RIGHT))
    rim = [move(inner, z1 - 0.5), move(rim_out, z1 - 0.5), move(rim_out, z1 + 3.0), move(inner, z1 + 3.0), move(inner, z1 - 0.5)]
    out.append(put("magazine", lofts.shell("wing_opening_rim_r", rim, s, "hull", [], closed=(False, False), skin_kind=cp.SKIN_FITTING, covered=False), cp.RIGHT))
    for k, y in enumerate(THRUSTER_YS):
        out.append(put("magazine", _bell(f"wing_thruster_{k + 1}_r", (THRUSTER_X, y, z1 - 0.5), 16.5, 4.4, THRUSTER_R, s), cp.RIGHT))
    return out


def _bell(name: str, root: tuple[float, float, float], length: float, throat: float, mouth: float, s: Style) -> cp.Module:
    """A small thruster bell, open aft and dark inside."""
    dark, metal, bore = s.material("hull_dark"), s.material("bell"), s.material("bore")
    profile = [(0.0, 0.0), (0.0, throat), (0.35 * length, throat * 1.05), (0.6 * length, 0.5 * (throat + mouth) * 1.03), (0.85 * length, 0.95 * mouth), (length, mouth), (length, mouth - 0.7),
               (0.62 * length, 0.62 * mouth), (0.45 * length, 0.0)]
    mats: list[Material] = [dark, metal, metal, metal, metal, metal, bore, bore]
    end = (root[0], root[1], root[2] + length)
    bell = cs.round_body(name, root, end, profile, s, mats, sides=20, creases={1, 5, 6, 7}, skin=cp.SKIN_FITTING, hollow_from=6)
    hits = lofts.bell_hits(name, root, end, (0.5 * length, 1.25 * throat), [(0.5 * length, length, 0.6 * mouth, mouth)], sectors=4)
    return lofts.bored(dataclasses.replace(bell, shapes=hits), root, end, [(0.45 * length, 0.0), (0.62 * length, 0.62 * mouth), (length, mouth - 0.7), (length + 1.0, mouth - 0.7)])


__all__ = ["CHIN_RODS", "NOSE_FLOOR_Z", "NOSE_LAMP", "NOSE_RODS", "PANEL", "aft_face", "deck", "deck_outline", "fore_hull", "front_array", "keel", "nose_panel", "outline", "side_wings"]
