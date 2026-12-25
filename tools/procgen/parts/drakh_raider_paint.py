"""The Drakh raider's paint and its lights, as fields over the hull (``styles/drakh_raider.py`` has the colors).

Read off the show's frames (nothing of them is copied): thin black wavering lines over pale tan and olive skin, across the blades and
round the body, some of them ending half way; an orange-brown hood with soft streaks; black hollows under it with orange patches; rows of
short pale ticks on the scoops' folds and the ridges; orange trailing edges; a dark mouth with a pale lip at each blade's forward point.
The lights are teal: the ribbed nose dome, white-hot toward its tip; the round tube down the front of each blade's root, with a ladder of
dark rungs; the slot behind each scoop's slats; and a dim blue-white in the knobs. Each throws a little of its color on the hull beside it.

A field takes points and normals in the authored frame (x to starboard, y up, z aft from the nose, m) and gives 0 to 1. The five blades,
scoops and ridges share one drawing: :func:`folded` turns every place to its part's own frame. The lines waver by a noise that is not
folded, so no two parts wear quite the same stripes.
"""

from __future__ import annotations

import numpy as np

from ..core.markings import Marking, Vec3
from ..core.plating import value_noise
from ..core.portable_math import hypot
from .drakh_raider_source import AXIS_Y_M, TURNS, table

BLADES = ("blade_top", "blade_high_r", "blade_high_l", "blade_low_r", "blade_low_l")
SCOOPS = ("scoop_top", "scoop_high_r", "scoop_high_l", "scoop_low_r", "scoop_low_l")
RIDGES = ("ridge_top", "ridge_high_r", "ridge_high_l", "ridge_low_r", "ridge_low_l")
KNOBS = ("knob_top", "knob_high_r", "knob_high_l", "knob_low_r", "knob_low_l")
BODY = ("neck", "body")

LINE_M, LINE_SOFT_M = 0.5, 0.14  # half a black line's usual width, and how soft its edge is
BLADE_PITCH_M, BODY_PITCH_M, NECK_PITCH_M = 4.6, 4.2, 2.7  # from one line to the next
BLADE_LINE, BODY_LINE, NECK_LINE = 2.3, 1.95, 1.15  # how wide the lines are there, in usual widths
BLADE_LEAN = (0.36, 0.010)  # how far aft a blade's lines run for each meter outward, and how much more farther out
WAVER = ((9.0, 1.5), (3.6, 0.55))  # the size of the lines' wavering and how far it moves them, m
DOME_M, RIB_M = 27.6, 0.72  # the dome's length, and from one of its ribs to the next
HOOD_CORNERS = (0.0, 0.259, -0.743)  # sines of the hood's side and low corners' height over the axis (the first is not used)
RUNG_M = 1.15  # from one rung of a light tube to the next
TUBE_FROM_M, TUBE_TO_M = 13.5, 36.6  # the light tube's ends, m from the axis


def smooth(x: np.ndarray, low: float, high: float) -> np.ndarray:
    """0 at ``low`` and 1 at ``high`` (either way round), soft between."""
    t = np.clip((x - low) / (high - low), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def fade(x: np.ndarray) -> np.ndarray:
    """e to the power ``x``, the same bits on every machine (``core/portable_math``)."""
    return np.expm1(x) + 1.0


def folded(p: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Where points lie in the frame of the blade nearest them: beside its middle plane, out from the ship's axis, and which it is."""
    x, y = p[:, 0], p[:, 1] - AXIS_Y_M
    out = np.stack([-sin * x + cos * y for cos, sin in TURNS])
    side = np.stack([cos * x + sin * y for cos, sin in TURNS])
    which = np.argmax(out, axis=0)
    at = np.arange(len(p))
    return side[which, at], out[which, at], which


def waver(p: np.ndarray, seed: int = 11) -> np.ndarray:
    """How far the lines are moved here, m."""
    return sum(size * (2.0 * value_noise(p, cell, seed + k) - 1.0) for k, (cell, size) in enumerate(WAVER))


def lines(along: np.ndarray, p: np.ndarray, pitch_m: float, width: float = 1.0) -> tuple[np.ndarray, np.ndarray]:
    """Black lines across ``along`` and the brown shade beside them. Every line has a width of its own that swells and thins along it;
    every second one thins away to nothing in places."""
    t = along / pitch_m
    whole = np.round(t)
    off = np.abs(t - whole) * pitch_m
    swell = value_noise(p + whole[:, None] * np.array([13.7, 5.1, 0.0]), 6.5, 23)
    odd = np.mod(whole, 2.0) > 0.5
    half = LINE_M * width * (0.55 + 0.9 * swell)
    half = np.where(odd, half * smooth(value_noise(p + whole[:, None] * np.array([7.3, 21.9, 0.0]), 10.0, 29), 0.16, 0.36), half)
    black = np.clip((half + LINE_SOFT_M - off) / (2.0 * LINE_SOFT_M), 0.0, 1.0) * (half > 0.06)
    shade = fade(-((off / (0.9 * LINE_M + 1.6 * half)) ** 2))
    return black, shade


def tube_front(r: np.ndarray) -> np.ndarray:
    """The z of the light tube's front line at a distance from the axis."""
    front = np.array(table()["tube"]["front"])
    slope = (front[-1, 1] - front[0, 1]) / (front[-1, 0] - front[0, 0])
    return front[0, 1] + slope * (r - front[0, 0])


# --- the blades ---------------------------------------------------------------------------------------------------------------------
def blade_along(p: np.ndarray) -> np.ndarray:
    """What the blades' lines are even in: aft along the blade, leaning aft the farther out."""
    _, r, which = folded(p)
    lean, more = BLADE_LEAN
    return p[:, 2] - lean * r - more * r * r + waver(p) + 1.7 * which


def blade_lines(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    return lines(blade_along(p), p, BLADE_PITCH_M, BLADE_LINE)[0]


def blade_shade(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    return 0.85 * lines(blade_along(p), p, BLADE_PITCH_M, BLADE_LINE)[1]


def blade_deep(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The brown the pale skin turns to toward the root and the blade's heel, in clouds."""
    _, r, _ = folded(p)
    aft = smooth(p[:, 2] - 0.25 * r, 118.0, 168.0)
    return np.clip(aft * (0.55 + 0.7 * value_noise(p, 7.0, 41)) + 0.35 * smooth(value_noise(p, 11.0, 43), 0.5, 0.8), 0.0, 1.0)


def trailing(p: np.ndarray) -> np.ndarray:
    """How far ahead of its blade's trailing edge a place lies, m."""
    _, r, _ = folded(p)
    edge = np.interp(r, (10.0, 15.0, 25.0, 35.0, 45.0, 53.5), (173.0, 174.0, 177.8, 183.5, 191.0, 200.0))
    return edge - p[:, 2]


def blade_edge(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The orange-brown of the trailing edge and the aft point."""
    far = trailing(p) + 1.2 * (value_noise(p, 3.0, 47) - 0.5)
    _, r, _ = folded(p)
    return np.maximum(0.85 * smooth(far, 1.5, 0.5) * smooth(r, 13.0, 18.0), smooth(p[:, 2], 190.0, 195.0))


def blade_mouth(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The dark mouth painted on each side of a blade's forward point."""
    _, r, _ = folded(p)
    return smooth(_mouth(p, r), 1.0, 0.82)


def blade_lip(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The pale skin round it, bare of lines."""
    _, r, _ = folded(p)
    return smooth(p[:, 2] - 0.4 * r, 81.5, 78.5) * smooth(_mouth(p, r), 0.95, 1.1)


def _mouth(p: np.ndarray, r: np.ndarray) -> np.ndarray:
    """1 on the edge of the mouth, an oval that lies along the blade's lower edge."""
    z, up = p[:, 2] - 83.6, r - (27.6 + 0.20 * (p[:, 2] - 83.6))
    return hypot(z / 3.9, up / 1.75)


def in_tube(p: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Whether a place is on a light tube, how far round from its front line it lies (m), and how far along it."""
    u, r, _ = folded(p)
    deep = p[:, 2] - tube_front(r)
    on = smooth(deep, 2.7, 2.3) * smooth(deep, -1.0, -0.6) * smooth(r, TUBE_FROM_M - 0.6, TUBE_FROM_M) * smooth(r, TUBE_TO_M, TUBE_TO_M - 0.8)
    return on, hypot(u, 0.8 * np.maximum(deep, 0.0)), r


def tube_paint(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    return in_tube(p)[0]


def tube_glow(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """A tube's light: hot along its front, with dark rungs on its flanks that reach farther round toward its outer end."""
    on, off, r = in_tube(p)
    rung = np.abs(np.mod(r / RUNG_M, 1.0) - 0.5) * 2.0
    reach = 1.5 - 1.05 * smooth(r, 17.0, 34.0)
    dark = smooth(rung, 0.62, 0.42) * smooth(off, reach, reach + 0.35)
    body = 0.42 + 0.58 * fade(-((off / 1.05) ** 2))
    return on * body * (1.0 - 0.8 * dark) * (0.75 + 0.25 * smooth(r, 34.0, 20.0))


def blade_spill(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The tube's light on the blade behind it and along its inner edge."""
    u, r, _ = folded(p)
    on, _, _ = in_tube(p)
    behind = p[:, 2] - tube_front(r) - 2.6
    beside = smooth(r, 12.0, 16.0) * smooth(r, 40.0, 35.0) * fade(-np.maximum(behind, 0.0) / 2.6) * (behind > -0.6)
    inner = np.interp(p[:, 2], (78.0, 84.0, 100.0, 120.0, 140.0, 158.0), (28.0, 25.4, 30.0, 34.0, 36.5, 37.0))
    under = fade(-np.maximum(r - inner, 0.0) / 1.5) * smooth(p[:, 2], 92.0, 150.0) * smooth(p[:, 2], 162.0, 157.0) * smooth(r, 28.0, 31.0)
    return np.clip((beside + 0.8 * under) * (1.0 - on), 0.0, 1.0)


# --- the body and its ridges --------------------------------------------------------------------------------------------------------
def body_along(p: np.ndarray) -> np.ndarray:
    return p[:, 2] + 1.15 * waver(p, 61)


def body_lines(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    fore = p[:, 2] < 97.0
    return np.where(fore, lines(body_along(p), p, NECK_PITCH_M, NECK_LINE)[0], lines(body_along(p), p, BODY_PITCH_M, BODY_LINE)[0])


def body_shade(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    fore = p[:, 2] < 97.0
    return 0.95 * np.where(fore, lines(body_along(p), p, NECK_PITCH_M, NECK_LINE)[1], lines(body_along(p), p, BODY_PITCH_M, BODY_LINE)[1])


def neck_brown(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The red-brown of the body ahead of the waist."""
    return smooth(p[:, 2] + 3.0 * value_noise(p, 5.0, 67), 86.0, 76.0)


def body_dark(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The dark of the folds at the body's fore end and round its stern, and clouds between."""
    ends = np.maximum(smooth(p[:, 2], 52.0, 43.0), smooth(p[:, 2], 166.0, 176.0))
    return np.clip(ends + 0.4 * smooth(value_noise(p, 9.0, 71), 0.5, 0.85), 0.0, 1.0)


def _ticks(along: np.ndarray, across: np.ndarray, p: np.ndarray, pitch: tuple[float, float], keep: float) -> np.ndarray:
    """Rows of short strokes: ``pitch`` from one to the next along a row and from one row to the next."""
    a = np.abs(np.mod(along / pitch[0], 1.0) - 0.5) * 2.0
    b = np.abs(np.mod(across / pitch[1], 1.0) - 0.5) * 2.0
    row = np.floor(across / pitch[1])[:, None] * np.array([3.1, 7.7, 0.0])
    return smooth(a, 0.72, 0.30) * smooth(b, 0.9, 0.5) * smooth(value_noise(p + row, 3.0, 73), 0.85 - keep, 1.15 - keep)


def ridge_ticks(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Two rows of pale ticks along each ridge, either side of its crest."""
    u, _, _ = folded(p)
    return _ticks(p[:, 2] + 0.25 * waver(p, 79), np.abs(u) - 0.15, p, (0.85, 1.5), 0.6) * smooth(np.abs(u), 3.2, 2.7) * smooth(p[:, 2], 99.0, 103.0) * smooth(p[:, 2], 176.0, 170.0)


def body_spill(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The tubes' light on the body at their feet."""
    u, r, _ = folded(p)
    foot = hypot(hypot(u, p[:, 2] - 149.5), 1.2 * np.maximum(14.5 - r, 0.0))
    return fade(-((foot / 4.2) ** 2))


# --- the scoops ---------------------------------------------------------------------------------------------------------------------
def scoop_slot(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The floor of the slot behind the slats."""
    u, r, _ = folded(p)
    return smooth(np.abs(u), 1.75, 1.35) * smooth(p[:, 2], 52.0, 55.0) * smooth(p[:, 2], 73.0, 70.0) * (_floor(p, r) < 0.45)


def _floor(p: np.ndarray, r: np.ndarray) -> np.ndarray:
    """How far above the slot's floor a place lies, m."""
    return r - np.interp(p[:, 2], SLOT_FLOOR[0], SLOT_FLOOR[1])


SLOT_FLOOR = ((50.0, 56.0, 60.0, 65.0, 70.0, 74.0), (13.6, 13.4, 12.9, 11.9, 10.6, 9.4))


def scoop_glow(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The slot's light, strongest just behind the slats, and what it throws on the slot's walls."""
    u, r, _ = folded(p)
    along = smooth(p[:, 2], 51.0, 56.0) * smooth(p[:, 2], 73.5, 66.0)
    walls = 0.35 * smooth(np.abs(u), 2.4, 1.6) * fade(-np.maximum(_floor(p, r), 0.0) / 0.9)
    return along * np.maximum(scoop_slot(p, n) * (0.55 + 0.45 * smooth(p[:, 2], 68.0, 57.0)), walls)


def scoop_ticks(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The rows of ticks on the scoop's folds."""
    u, r, _ = folded(p)
    low = smooth(r + 0.12 * (p[:, 2] - 44.0), 15.6, 14.4)
    return _ticks(p[:, 2] + 0.6 * waver(p, 83), r - 0.35 * np.abs(u), p, (1.0, 1.05), 0.52) * low * smooth(np.abs(u), 1.7, 2.1) * smooth(p[:, 2], 72.0, 66.0)


def scoop_fin(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The dark green of the scoop's fin."""
    _, r, _ = folded(p)
    return smooth(r, 14.8, 17.2) * smooth(p[:, 2], 60.0, 56.0)


# --- the hood and the dome ----------------------------------------------------------------------------------------------------------
def hood_streaks(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Soft dark streaks round the hood, across the ship."""
    along = p[:, 2] + 0.35 * (p[:, 1] - AXIS_Y_M) + 0.45 * waver(p, 91)
    fine = value_noise(np.stack([0.06 * p[:, 0], 0.06 * p[:, 1], along], axis=1), 0.9, 93)
    broad = value_noise(np.stack([0.05 * p[:, 0], 0.05 * p[:, 1], along], axis=1), 2.6, 95)
    return smooth(0.45 * fine + 0.55 * broad, 0.42, 0.72)


def hood_hollow(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The black of the hollows between the hood's side and low corners and under it, left orange along the rims and in a few patches."""
    x, y = np.abs(p[:, 0]), p[:, 1] - AXIS_Y_M
    r = np.maximum(hypot(x, y), 1e-6)
    high = y / r  # the sine of the place's height over the axis
    side = smooth(high, HOOD_CORNERS[1] + 0.02, HOOD_CORNERS[1] - 0.07) * smooth(high, HOOD_CORNERS[2] - 0.02, HOOD_CORNERS[2] + 0.07)
    under = smooth(high, HOOD_CORNERS[2] - 0.05, HOOD_CORNERS[2] - 0.14)
    patch = smooth(value_noise(p * np.array([1.0, 1.0, 0.7]), 6.4, 97) + 0.12 * (value_noise(p, 2.0, 98) - 0.5), 0.59, 0.63) * smooth(p[:, 2], 18.0, 24.0)
    return np.maximum(side, 0.9 * under) * (1.0 - 0.95 * patch) * smooth(p[:, 2], 6.0, 11.0)


def hood_inside(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The hood's inner side, which shows round the dome and past the knobs."""
    out = n[:, 0] * p[:, 0] + n[:, 1] * (p[:, 1] - AXIS_Y_M)
    r = np.maximum(hypot(p[:, 0], p[:, 1] - AXIS_Y_M), 1e-6)
    return smooth(out / r, -0.25, -0.5)


def hood_spill(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The dome's light on the hood's rim round it."""
    return _dome_far(p, 0.55)


def _dome_far(p: np.ndarray, reach_m: float) -> np.ndarray:
    """1 on the dome's skin, fading out to nothing a few times ``reach_m`` from it."""
    t = np.clip(p[:, 2] / DOME_M, 0.0, 1.0)
    skin = np.interp(t, (0.0, 0.04, 0.12, 0.25, 0.5, 0.75, 0.9, 1.0), (0.0, 1.9, 3.5, 5.0, 6.2, 5.3, 3.5, 0.0))
    away = np.abs(hypot(p[:, 0], p[:, 1] + 5.96) - skin) + np.maximum(p[:, 2] - DOME_M, 0.0)
    return fade(-away / reach_m)


def dome_glow(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The dome's teal: ribs across it, fainter lines along it, brighter toward its tip."""
    lean = p[:, 2] + 0.14 * (p[:, 1] + 5.96)
    rib = np.abs(np.mod(lean / RIB_M, 1.0) - 0.5) * 2.0
    seam = np.abs(np.mod(p[:, 0] / 0.9, 1.0) - 0.5) * 2.0
    ribs = 0.45 + 0.55 * smooth(rib, 0.72, 0.28)
    return ribs * (0.86 + 0.14 * smooth(seam, 0.85, 0.65)) * (0.34 + 0.66 * fade(-((p[:, 2] / 17.0) ** 2)))


def dome_core(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The white heat behind the dome's tip."""
    lean = p[:, 2] + 0.14 * (p[:, 1] + 5.96)
    rib = np.abs(np.mod(lean / RIB_M, 1.0) - 0.5) * 2.0
    return fade(-((np.maximum(p[:, 2] - 4.0, 0.0) / 3.4) ** 2)) * smooth(p[:, 2], -1.0, 3.5) * (0.45 + 0.55 * smooth(rib, 0.72, 0.28))


def knob_glow(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The knobs' light, on their outer sides."""
    r = np.maximum(hypot(p[:, 0], p[:, 1] - AXIS_Y_M), 1e-6)
    out = (n[:, 0] * p[:, 0] + n[:, 1] * (p[:, 1] - AXIS_Y_M)) / r
    return 0.08 + 0.92 * smooth(out, 0.2, 0.95)


# --- the stern ----------------------------------------------------------------------------------------------------------------------
def stern_rings(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Bronze on the stern's rims; the rest stays dark."""
    r = hypot(p[:, 0], p[:, 1] - AXIS_Y_M)
    return smooth(np.abs(np.mod(r / 2.6, 1.0) - 0.5) * 2.0, 0.55, 0.3) * (0.5 + 0.5 * value_noise(p, 2.0, 101)) * (p[:, 2] < 186.5) * 0.7


def driven(kind: str, p: np.ndarray) -> np.ndarray:
    """Which faces of a part, by their middles, are the drive's own light: the whole dome, a blade's tube, a scoop's slot."""
    n = np.zeros_like(p)
    if kind == "blade":
        return tube_paint(p, n) > 0.3
    return scoop_glow(p, n) > 0.1 if kind == "scoop" else np.full(len(p), kind == "dome")


COATS: tuple[tuple[tuple[str, ...], str, object], ...] = (
    (BLADES, "umber", blade_deep), (BLADES, "shade", blade_shade), (BLADES, "black", blade_lines), (BLADES, "orange", blade_edge),
    (BLADES, "pale", blade_lip), (BLADES, "black", blade_mouth), (BLADES, "lamp", tube_paint),
    (BODY, "red_brown", neck_brown), (BODY, "shade", body_shade), (BODY, "shade", body_dark), (BODY, "black", body_lines),
    (RIDGES, "tick", ridge_ticks),
    (SCOOPS, "fin", scoop_fin), (SCOOPS, "tick_red", scoop_ticks), (SCOOPS, "lamp", scoop_slot),
    (("hood",), "umber", hood_streaks), (("hood",), "black", hood_hollow), (("hood",), "black", hood_inside),
    (("stern",), "bronze", stern_rings),
)  # fmt: skip
GLOWS: tuple[tuple[tuple[str, ...], str, object], ...] = (
    (("dome",), "teal", dome_glow), (("dome",), "white", dome_core), (("hood",), "spill", hood_spill), (KNOBS, "blue", knob_glow),
    (SCOOPS, "slot", scoop_glow), (BLADES, "tube", tube_glow), (BLADES, "spill", blade_spill), (BODY + RIDGES, "spill", body_spill),
)  # fmt: skip


def markings(coats: dict[str, Vec3], lights: dict[str, tuple[Vec3, float]]) -> tuple[tuple[str, Marking], ...]:
    """Every coat of paint in its order, then every light, each for the modules that wear it."""
    out = [(name, Marking.paint(name, coats[role], cover, placed=True)) for names, role, cover in COATS for name in names]
    out += [(name, Marking.glow(name, *lights[role], cover)) for names, role, cover in GLOWS for name in names]
    return tuple(out)


__all__ = ["BLADES", "COATS", "GLOWS", "KNOBS", "RIDGES", "SCOOPS", "driven", "folded", "markings"]
