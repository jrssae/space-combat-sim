"""The Hyperion's command tower: the tall rounded block with its two blue bands, the fin behind it with its rows of lit windows, the docking
port in its aft face, the crown (drum, saucer and forward dish) and the two gun drums under it. Sizes are in ``ea_hyperion_dims.py``."""

from __future__ import annotations

import dataclasses

import numpy as np

from ..core import collision as col
from ..styles import Style
from . import capital as cp
from . import capital_lofts as lofts
from . import capital_solids as cs
from .ea_hyperion_dims import (
    BLADE, BLADE_W, BLADE_Z, DARK, FORE_END_Z, HULL, LAMP, PANEL, PORT_R, PORT_Y, TOWER_AFT_Z, TOWER_BANDS, TOWER_BOTTOM, TOWER_FRONT, TOWER_TOP, TOWER_W, at, painted, put,
)  # fmt: skip

FRONT_R, AFT_R = 13.0, 8.0  # the tower's rounded upright edges (03.jpg, (4))
CROWN_Z, CROWN_R, CROWN_DRUM_TOP = 542.0, 16.0, 143.0  # the drum the crown's turret stands on: the model's, as tall as (6) shows it
SAUCER = (462.0, 27.0, 142.0, 147.0, 154.0)  # its axis, radius, the yellow rim's foot and top and the crest ((4), (6), 02.jpg)
DISH = (132.0, 434.0, 12.2)  # the forward dish (4): its axis height, where its hub stands and its radius
DRUM_ZS, DRUM_R, DRUM_FOOT = (510.4, 545.5), 15.5, -147.0  # the two gun drums under the tower
BRACKET_Y = 133.5  # the height of the frame that carries the saucer


def plan(y: float, inset: float = 0.0) -> list[tuple[float, float]]:
    """The tower's plan (x, z) at a height, its upright edges rounded."""
    w, z0, z1 = at(y, TOWER_W) - inset, at(y, TOWER_FRONT) + inset, TOWER_AFT_Z - inset
    out = []
    for cx, cz, r, start in ((w - AFT_R, z1 - AFT_R, AFT_R, 0.0), (-w + AFT_R, z1 - AFT_R, AFT_R, 90.0), (-w + FRONT_R, z0 + FRONT_R, FRONT_R, 180.0), (w - FRONT_R, z0 + FRONT_R, FRONT_R, 270.0)):
        out += [(cx + r * np.cos(np.radians(a)), cz + r * np.sin(np.radians(a))) for a in np.linspace(start, start + 90.0, 7)]
    return out


def _level(y: float, points: list[tuple[float, float]]) -> np.ndarray:
    return np.array([(x, y, z) for x, z in points])


def _hit(y: float) -> np.ndarray:
    w, z0, z1 = at(y, TOWER_W), at(y, TOWER_FRONT), TOWER_AFT_Z
    f, a = FRONT_R * (2.0 - np.sqrt(2.0)), AFT_R * (2.0 - np.sqrt(2.0))
    return _level(y, [(w, z1 - a), (w - a, z1), (-w + a, z1), (-w, z1 - a), (-w, z0 + f), (-w + f, z0), (w - f, z0), (w, z0 + f)])


def flank(y: float) -> tuple[float, float]:
    """The tower's flank at a height: its half width and how much that grows a meter up."""
    return at(y, TOWER_W), (at(y + 1.0, TOWER_W) - at(y - 1.0, TOWER_W)) / 2.0


def tower(s: Style) -> list[cp.Module]:
    levels = sorted({y for y, _ in TOWER_FRONT} | {y for y, _ in TOWER_W if TOWER_BOTTOM < y < TOWER_TOP - 3.0})
    levels = [y for y in levels if y < TOWER_TOP - 3.0 and y > TOWER_BOTTOM + 2.0]
    rings = [_level(TOWER_BOTTOM, plan(TOWER_BOTTOM + 1.6, 1.8)), _level(TOWER_BOTTOM + 1.6, plan(TOWER_BOTTOM + 1.6)), *(_level(y, plan(y)) for y in levels),
             _level(TOWER_TOP - 1.6, plan(TOWER_TOP - 1.6)), _level(TOWER_TOP, plan(TOWER_TOP, 1.4)), _level(TOWER_TOP, plan(TOWER_TOP, 3.4)), _level(TOWER_TOP - 1.4, plan(TOWER_TOP, 4.0))]
    stops = sorted({y for y, _ in TOWER_FRONT} | {34.0})
    spans = [np.concatenate([_hit(a), _hit(b)]) for a, b in zip(stops, stops[1:], strict=False)]
    paint = lambda c, n: "stripe" if painted(c[1], TOWER_BANDS) else "hull_panel" if n[1] > 0.9 else "hull"  # noqa: E731
    out = [lofts.shell("tower", rings, s, paint, spans, cuts=[(1, y) for band in TOWER_BANDS for y in band])]
    return [put("bridge", m) for m in [*out, *fin(s), *port(s), *crown(s), *drums(s)]] + [put("bridge", m, cp.RIGHT) for m in windows(s)]


def fin(s: Style) -> list[cp.Module]:
    """The fin behind the tower, tapering aft, its slopes in the bands' blue."""
    (top0, foot0), (top1, foot1) = BLADE
    ends = []
    for z, w, top, foot in ((TOWER_AFT_Z - 2.0, BLADE_W[0], top0 + 2.0, foot0 - 2.0), (BLADE_Z, BLADE_W[1], top1, foot1)):
        ends.append((lofts.ring(lofts.rounded(w, top, foot, 3.0, steps=3), z), lofts.ring(lofts.octagon(w, top, foot, 3.0), z)))
    paint = lambda c, n: "stripe" if c[1] > TOWER_BANDS[0][0] or c[1] < TOWER_BANDS[1][1] else "hull"  # noqa: E731
    return [lofts.shell("tower_fin", [r for r, _ in ends], s, paint, [np.concatenate([h for _, h in ends])], cuts=((1, TOWER_BANDS[0][0]), (1, TOWER_BANDS[1][1])))]


WINDOW_ROWS, WINDOW_TOP_Y, WINDOW_PITCH, WINDOW_PLATE = 9, 53.0, 13.7, (18.5, 8.6)  # (6), 03.jpg


def windows(s: Style) -> list[cp.Module]:
    """Nine rows of lit windows down each flank of the fin, two by five in a dark frame."""
    run, rise = BLADE_Z - TOWER_AFT_Z + 2.0, BLADE_W[0] - BLADE_W[1]
    n = np.array([run, 0.0, rise]) / np.linalg.norm([run, rise])
    turn = np.stack([n, [0.0, 1.0, 0.0], np.cross(n, [0.0, 1.0, 0.0])], axis=1)
    z = 0.5 * (TOWER_AFT_Z + BLADE_Z) - 1.0
    x = BLADE_W[0] - rise * (z - TOWER_AFT_Z + 2.0) / run
    long, tall = WINDOW_PLATE
    out = []
    for k in range(WINDOW_ROWS):
        plate = [cs.box("plate", (-0.4, -0.5 * tall, -0.5 * long), (0.22, 0.5 * tall, 0.5 * long), s, dataclasses.replace(DARK, side="bore", deck="hull_dark", keel="bore"))]
        for i in range(5):
            for j in range(2):
                u, v = (i - 2.0) * 3.45, (j - 0.5) * 3.7
                plate.append(cs.box("pane", (0.0, v - 1.3, u - 1.1), (0.36, v + 1.3, u + 1.1), s, dataclasses.replace(LAMP, side="window", deck="window", keel="window")))
        row = cs.compound(f"tower_windows_{k + 1}_r", plate)
        out.append(dataclasses.replace(row, skin=cp.SKIN_NONE).transformed(turn, (x, WINDOW_TOP_Y - WINDOW_PITCH * k, z)))
    column = cs.compound("tower_windows_r", out)
    corners = np.concatenate([out[k].part.mesh.vertices for k in (0, -1)])
    lo, hi = corners.min(axis=0), corners.max(axis=0)
    hit = cs.convex("tower_windows_r", np.concatenate([c + n * d for d in (-0.6, 0.0) for c in [_outer(corners, n, lo, hi)]]), s, DARK).shapes
    return [dataclasses.replace(column, skin=cp.SKIN_NONE, shapes=hit)]


def _outer(points: np.ndarray, n: np.ndarray, lo: np.ndarray, hi: np.ndarray) -> np.ndarray:
    """The four corners of the window column's face, on its foremost plane along ``n``."""
    reach = float((points @ n).max())
    return np.array([((reach - n[2] * z) / n[0], y, z) for y in (lo[1], hi[1]) for z in (lo[2], hi[2])])


def port(s: Style) -> list[cp.Module]:
    """The docking port: a round collar on the tower's aft face, dark inside, eight small lamps round it. Shuttles berth outside it."""
    y, z, r = PORT_Y, TOWER_AFT_Z, PORT_R
    dark, panel, bore, lamp = (s.material(k) for k in ("hull_dark", "hull_panel", "bore", "white_lamp"))
    profile = [(0.0, 0.0), (0.0, 1.45 * r), (1.0, 1.4 * r), (1.0, 1.12 * r), (3.6, 1.05 * r), (3.6, 0.8 * r), (1.4, 0.76 * r), (1.4, 0.0)]
    collar = cs.round_body("docking_port", (0.0, y, z - 0.5), (0.0, y, z + 3.1), profile, s, [dark, panel, panel, panel, dark, bore, bore], sides=32, creases=set(range(1, 7)), skin=cp.SKIN_FITTING,
                           hollow_from=5)
    point = cp.Hardpoint("docking_port", cp.DOCK, (0.0, y, z + 3.1), (0.0, 0.0, 1.0), (0.0, 1.0, 0.0), {"radius_m": round(1.05 * r, 2)})
    hit = cs.round_body("docking_port", (0.0, y, z - 0.5), (0.0, y, z + 3.1), [(0.0, 1.45 * r), (3.6, 1.05 * r)], s, sides=16).shapes
    out = [dataclasses.replace(collar, hardpoints=(point,), shapes=hit)]
    for k in range(8):
        a = 2.0 * np.pi * (k + 0.5) / 8.0
        out.append(lofts.greeble(cs.round_body(f"docking_port_lamp_{k + 1}", (1.27 * r * np.cos(a), y + 1.27 * r * np.sin(a), z), (1.27 * r * np.cos(a), y + 1.27 * r * np.sin(a), z + 1.0),
                                               [(0.0, 0.0), (0.0, 0.42), (1.0, 0.42), (1.0, 0.0)], s, lamp, sides=8, creases={1, 2}, skin=cp.SKIN_NONE)))
    return out


def _ladder(name: str, radius: float, y0: float, y1: float, half: float, z: float, rungs: int, s: Style) -> list[cp.Module]:
    """The ladder-like frame on a drum's side (6): two rails and their rungs, standing a little proud of it."""
    reach = np.sqrt(radius ** 2 - half ** 2) - 0.6
    out = []
    bars = [((y0, -half), (y1, -half + 1.5), 0.0), ((y0, half - 1.5), (y1, half), 0.0)]
    steps = [y0 + 0.3 + (y1 - y0 - 2.2) * k / (rungs - 1) for k in range(rungs)]
    bars += [((y, -half + 1.3), (y + 1.6, half - 1.3), 0.15) for y in steps]
    for (ya, za), (yb, zb), back in bars:  # the rungs stand a little behind the rails, so no two faces share a plane
        out.append(cs.box("bar", (reach + back, ya, z + za), (radius + 0.7 - back, yb, z + zb), s, PANEL))
    out.append(cs.box("back", (reach + 0.3, y0 + 0.5, z - half + 0.5), (radius + 0.12, y1 - 0.5, z + half - 0.5), s, DARK))
    frame = cs.box("frame", (reach, y0, z - half), (radius + 0.7, y1, z + half), s, PANEL).shapes
    return [dataclasses.replace(cs.compound(f"{name}_r", out), skin=cp.SKIN_FITTING, shapes=frame)]


def crown(s: Style) -> list[cp.Module]:
    """What stands on the tower's roof: the gun's tall drum, the saucer with its yellow rim on its bracket, and the pale dish ahead of it."""
    hull, dark, panel = s.material("hull"), s.material("hull_dark"), s.material("hull_panel")
    drum = cs.round_body("crown_drum", (0.0, TOWER_TOP - 2.0, CROWN_Z), (0.0, CROWN_DRUM_TOP, CROWN_Z),
                         [(0.0, 0.0), (0.0, CROWN_R + 0.8), (3.0, CROWN_R + 0.8), (3.6, CROWN_R), (CROWN_DRUM_TOP - TOWER_TOP + 2.0, CROWN_R), (CROWN_DRUM_TOP - TOWER_TOP + 2.0, 0.0)], s, hull,
                         sides=36, creases={1, 2, 3, 4})
    drum = dataclasses.replace(drum, shapes=cs.round_body("crown_drum", (0.0, TOWER_TOP - 2.0, CROWN_Z), (0.0, CROWN_DRUM_TOP, CROWN_Z), [(0.0, CROWN_R), (CROWN_DRUM_TOP - TOWER_TOP + 2.0, CROWN_R)], s,
                                                          sides=14).shapes)
    out = [drum]
    ladder = _ladder("crown_ladder", CROWN_R, TOWER_TOP + 3.0, CROWN_DRUM_TOP - 2.0, 7.0, CROWN_Z, 3, s)[0]
    out += [ladder.on_side(cp.LONE), ladder.twin().on_side(cp.LONE)]
    z, r, rim0, rim1, crest = SAUCER
    foot = rim0 - 4.5
    profile = [(0.0, 0.0), (0.0, 0.36 * r), (2.6, 0.8 * r), (4.5, r), (5.9, r), (rim1 - foot, r), (rim1 - foot + 0.8, 0.97 * r), (crest - foot - 2.6, 0.66 * r), (crest - foot - 1.0, 0.42 * r), (crest - foot, 0.4 * r),
               (crest - foot, 0.0)]
    blue, edge, yellow = s.material("saucer_blue"), s.material("saucer_edge"), s.material("saucer_yellow")
    saucer = cs.round_body("crown_saucer", (0.0, foot, z), (0.0, crest, z), profile, s, [blue, blue, blue, edge, yellow, panel, panel, panel, panel, panel], sides=48, creases={1, 3, 5, 6, 8, 9}, skin=cp.SKIN_FITTING)
    levels = [(0.0, 0.45 * r), (rim0 - foot, r), (rim1 - foot + 0.5, r)]
    hit = (col.hull("crown_saucer_0", col.prism_points((0.0, foot, z), (0.0, 1.0, 0.0), levels, 10)),
           col.hull("crown_saucer_1", col.prism_points((0.0, foot, z), (0.0, 1.0, 0.0), [levels[-1], (crest - foot, 0.45 * r)], 12)))
    out.append(dataclasses.replace(saucer, shapes=hit))
    ticks = [cs.convex("tick", [(rr * np.cos(a) + w * -np.sin(a), y, z + rr * np.sin(a) + w * np.cos(a)) for rr in (3.0, 9.4) for w in (-0.35, 0.35) for y in (crest - 0.3, crest + 0.25)], s, DARK)
             for a in np.linspace(0.0, 2.0 * np.pi, 13)[:-1]]
    out.append(lofts.greeble(dataclasses.replace(cs.compound("crown_saucer_ribs", ticks), skin=cp.SKIN_NONE)))
    # The bracket: a post a side, a braced arm forward from each, a cross beam and the neck up into the saucer.
    y, fore = BRACKET_Y, SAUCER[0]
    arms, braces = [], []
    for x in (-15.5, 15.5):
        arms += [cs.box("post", (x - 1.3, TOWER_TOP - 2.0, 514.0), (x + 1.3, y + 1.4, 519.5), s, PANEL), cs.box("arm", (x - 1.1, y - 1.2, fore - 6.0), (x + 1.1, y + 1.2, 516.0), s, PANEL)]
        braces.append(cs.convex("brace", [(x + dx, yy + dy, zz) for dx in (-0.8, 0.8) for yy, zz in ((TOWER_TOP + 1.0, 513.0), (y - 1.0, 503.0)) for dy in (-0.9, 0.9)], s, PANEL))
    arms += [cs.box("beam", (-21.0, y - 1.0, fore + 14.0), (21.0, y + 1.0, fore + 18.0), s, PANEL), cs.box("beam_fore", (-16.4, y - 1.0, fore - 4.0), (16.4, y + 1.0, fore), s, PANEL),
             cs.box("yoke", (-3.0, y - 1.4, fore - 2.0), (3.0, y + 1.6, fore + 16.0), s, PANEL)]
    out += [dataclasses.replace(cs.compound("crown_bracket", arms), skin=cp.SKIN_FITTING), lofts.greeble(dataclasses.replace(cs.compound("crown_braces", braces), skin=cp.SKIN_FITTING))]
    out.append(cs.round_body("crown_neck", (0.0, y - 0.5, z), (0.0, foot + 1.0, z), [(0.0, 0.0), (0.0, 6.0), (foot + 1.5 - y, 7.0), (foot + 1.5 - y, 0.0)], s, dark, sides=16, creases={1, 2}, skin=cp.SKIN_FITTING))
    return out + forward_dish(s)


def forward_dish(s: Style) -> list[cp.Module]:
    """The dish ahead of the saucer: pale, facing the bow, a spike from its middle, its stalk bent up and back into the bracket."""
    y, z, r = DISH
    pale, dark, panel = s.material("dish_pale"), s.material("hull_dark"), s.material("hull_panel")
    bowl = [(0.0, 0.0), (0.0, 2.6), (2.2, 0.55 * r), (4.4, 0.84 * r), (7.0, r), (7.5, r), (5.4, 0.82 * r), (3.6, 0.5 * r), (2.8, 0.0)]
    dish = cs.round_body("crown_dish", (0.0, y, z), (0.0, y, z - 7.5), bowl, s, [panel, panel, panel, panel, pale, pale, pale, pale], sides=32, creases={1, 4, 5}, skin=cp.SKIN_FITTING, hollow_from=6)
    dish = dataclasses.replace(dish, shapes=cs.round_body("crown_dish", (0.0, y, z), (0.0, y, z - 7.5), [(0.0, 3.0), (7.5, r)], s, pale, sides=12).shapes)
    end = (0.0, BRACKET_Y, SAUCER[0] - 2.0)
    reach = float(np.linalg.norm(np.subtract(end, (0.0, y + 0.2, z + 8.0))))
    stalk = [cs.round_body("a", (0.0, y, z - 0.5), (0.0, y + 0.6, z + 9.0), [(0.0, 0.0), (0.0, 2.0), (9.5, 1.6), (9.5, 0.0)], s, panel, sides=12, creases={1, 2}),
             cs.round_body("b", (0.0, y + 0.2, z + 8.0), end, [(0.0, 0.0), (0.0, 1.7), (reach, 1.7), (reach, 0.0)], s, panel, sides=12, creases={1, 2})]
    spike = cs.round_body("crown_dish_spike", (0.0, y, z - 2.0), (0.0, y, z - 22.0), [(0.0, 0.0), (0.0, 0.7), (20.0, 0.2), (20.0, 0.0)], s, dark, sides=8, creases={1, 2}, skin=cp.SKIN_NONE)
    return [dish, dataclasses.replace(cs.compound("crown_dish_stalk", stalk), skin=cp.SKIN_FITTING, shapes=(col.capsule_between("crown_dish_stalk", (0.0, y + 0.3, z), end, 1.9),)), dataclasses.replace(spike, fine=0.3)]


def drums(s: Style) -> list[cp.Module]:
    """The two drums under the tower, each for a turret, with its ladder frame a side."""
    hull = s.material("hull")
    out = []
    for k, z in enumerate(DRUM_ZS):
        length = TOWER_BOTTOM + 1.0 - DRUM_FOOT
        out.append(cs.round_body(f"tower_drum_{k + 1}", (0.0, TOWER_BOTTOM + 1.0, z), (0.0, DRUM_FOOT, z), [(0.0, 0.0), (0.0, DRUM_R), (length, DRUM_R), (length, 0.0)], s, hull, sides=28, creases={1, 2}))
        ladder = _ladder(f"tower_drum_ladder_{k + 1}", DRUM_R, DRUM_FOOT + 3.6, TOWER_BOTTOM - 1.4, 6.0, z, 3, s)[0]
        out += [ladder.on_side(cp.LONE), ladder.twin().on_side(cp.LONE)]
    return out


__all__ = ["CROWN_DRUM_TOP", "CROWN_R", "CROWN_Z", "DISH", "DRUM_FOOT", "DRUM_R", "DRUM_ZS", "FORE_END_Z", "HULL", "SAUCER", "WINDOW_ROWS", "crown", "flank", "forward_dish", "plan", "tower", "windows"]
