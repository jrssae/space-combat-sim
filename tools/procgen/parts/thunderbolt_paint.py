"""The Thunderbolt's paint: where the red, the gray plates, the streaks and the soot go, and what a wing's livery makes of it. The
colors are the style's (``styles/ea_thunderbolt.py``); these two files are the whole look, the hull and the game read nothing else."""

from __future__ import annotations

from collections.abc import Callable, Sequence
from typing import Any

import numpy as np

from ..core import livery as lv
from ..core.color import capture_albedo, linear_to_srgb
from ..core.plating import value_noise
from ..core.portable_math import hypot
from ..core.textures import Marking
from ..styles.ea_thunderbolt import STENCIL
from ..styles.ea_thunderbolt import THUNDERBOLT as STYLE
from . import thunderbolt_hull as hull

# Where the red goes (authored frame, (x, z) out from the middle line): the pods' noses, the nose's top, the engines' collars, a
# stripe along each wing set back from its leading edge, from the deck round the bend to the pod, a block on the deck either side of
# the hatch with a small gray plate in it, and a stripe along each fin to a red tip.
POD_NOSE_Z = 7.50
NOSE_TOP_Z = (0.30, 1.90)
NOSE_TOP_X = 0.21  # the beak's own top, not the shoulders beside it
WING_STRIPE = (((0.20, 7.78), (1.00, 7.64), (3.10, 10.92)), ((3.70, 11.10), (4.70, 8.74)))  # inboard of the bend's block, and outboard
WING_BEND_X = (3.07, 3.79)  # the block itself stays white
WING_STRIPE_X = (0.42, 4.48)  # square ends: on the deck, and at the pod's flank
DECK_BLOCK = ((0.76, 1.16), (9.40, 10.62))
DECK_BLOCK_PLATE = ((0.88, 1.04), (9.86, 10.12))
FIN_STRIPE = ((4.15, 13.16), (3.25, 13.88), (2.35, 14.42), (1.60, 14.80))
FIN_TIP_X = 2.02
STRIPE_HALF_M = {"wing": 0.19, "fin": 0.13}
STRIPE_SOFT_M = 0.018  # an edge's blend: a texel
# The grayer plates by part: boxes (x from the middle line, z), and how gray (0 to 1); and the streaks, long along the hull.
GRAY_PLATES = {
    "wing": (((1.40, 2.18), (8.95, 10.88), 0.30), ((2.24, 2.62), (10.50, 11.40), 0.50), ((3.90, 4.40), (9.95, 10.60), 0.40)),
    "deck": (((0.0, 0.34), (8.96, 9.70), 0.45), ((0.76, 1.34), (6.70, 7.30), 0.35), ((1.20, 1.36), (8.95, 10.80), 0.30)),
    "pod": (((4.0, 6.0), (9.62, 10.44), 0.22),),
    "fuselage": (((0.0, 1.0), (3.72, 4.63), 0.28), ((0.0, 1.0), (7.62, 8.48), 0.35)),
    "chin": (((0.0, 1.0), (2.12, 2.98), 0.28),),
    "tail": (((3.02, 3.88), (12.0, 15.0), 0.30),),
}  # fmt: skip
STREAK_M, STREAK_LONG, STREAK_PATCH_M, STREAK_MOST = 0.045, 0.05, 0.55, 0.55


def _band(lo: float, hi: float, soft: float = STRIPE_SOFT_M) -> Callable[[np.ndarray], np.ndarray]:
    def cover(values: np.ndarray) -> np.ndarray:
        return np.clip((np.minimum(values - lo, hi - values)) / soft + 0.5, 0.0, 1.0)

    return cover


def _along(line: tuple[tuple[float, float], ...], half: float, soft: float = STRIPE_SOFT_M) -> Callable[[np.ndarray, np.ndarray], np.ndarray]:
    """How far a stripe ``half`` wide either side of a bent line covers a point seen from above, corners mitered by distance."""
    pts = np.array(line)

    def cover(x: np.ndarray, z: np.ndarray) -> np.ndarray:
        p = np.stack([np.abs(x), z], axis=-1)
        away = np.full(p.shape[:-1], np.inf)
        for a, b in zip(pts, pts[1:]):
            d = b - a
            t = np.clip(((p - a) @ d) / float(d @ d), 0.0, 1.0)
            away = np.minimum(away, np.linalg.norm(p - a - t[..., None] * d, axis=-1))
        return np.clip((half - away) / soft + 0.5, 0.0, 1.0)

    return cover


def _boxed(box: tuple[tuple[float, float], tuple[float, float]], soft: float = STRIPE_SOFT_M) -> Callable[[np.ndarray, np.ndarray], np.ndarray]:
    """How far a rectangle over (x from the middle line, z) covers a point."""
    across, along = _band(*box[0], soft), _band(*box[1], soft)
    return lambda x, z: across(np.abs(x)) * along(z)


def _streaks(q: np.ndarray, _: np.ndarray) -> np.ndarray:
    """Fine gray streaks running fore and aft, gathered in patches."""
    fine = value_noise(q * np.array([1.0, 1.0, STREAK_LONG]), STREAK_M, 71)
    patch = value_noise(q * np.array([1.0, 1.0, 0.6]), STREAK_PATCH_M, 73)
    return STREAK_MOST * np.clip((fine - 0.52) / 0.3, 0.0, 1.0) * np.clip((patch - 0.38) / 0.35, 0.0, 1.0)


def markings_for(placed: Sequence[Any], offset: np.ndarray) -> dict[str, tuple[Marking, ...]]:
    """What the maps paint on each part beyond its plating (centered frame): the gray plates and streaks, over them the coats a
    wing's livery recolors (red as built), and soot at every bell."""
    off = np.asarray(offset, dtype=float)
    red, gray = STYLE.material("stripe").albedo, STYLE.material("hull_panel").albedo
    out: dict[str, list[Marking]] = {}
    inner, outer = (_along(line, STRIPE_HALF_M["wing"]) for line in WING_STRIPE)
    fin, block, plate = _along(FIN_STRIPE, STRIPE_HALF_M["fin"]), _boxed(DECK_BLOCK), _boxed(DECK_BLOCK_PLATE)
    inside, outside = _band(WING_STRIPE_X[0], WING_BEND_X[0]), _band(WING_BEND_X[1], WING_STRIPE_X[1])

    def paint(name: str, cover: Any) -> None:
        out.setdefault(name, []).append(Marking.paint(name, red, cover, livery=True))

    def wing(x: np.ndarray, z: np.ndarray) -> np.ndarray:
        x = np.abs(x)
        return np.maximum(inner(x, z) * inside(x), outer(x, z) * outside(x))

    def collar(out_from: np.ndarray, z: np.ndarray, n: np.ndarray) -> np.ndarray:
        r = hypot(*out_from.T)  # the drum's own outside, not the plates and prongs round it
        return _band(*hull.COLLAR_Z, 0.01)(z) * (r < hull.COLLAR_R) * ((n[:, :2] * out_from).sum(axis=1) > 0.5 * r)

    def on_plate(q: np.ndarray, n: np.ndarray) -> np.ndarray:
        return wing(q[:, 0], q[:, 2] + off[2]) * (np.abs(n[:, 1]) > 0.3)

    for p in placed:
        name, kind = p.part.name, p.part.name.split("_")[0]
        if kind in GRAY_PLATES or kind in ("canopy", "trunk"):
            for x, z, share in GRAY_PLATES.get(kind, ()):
                out.setdefault(name, []).append(Marking.paint(name, gray, lambda q, n, at=_boxed((x, z)), share=share: share * at(q[:, 0], q[:, 2] + off[2])))
            out.setdefault(name, []).append(Marking.paint(name, gray, _streaks))
        if kind == "pod":
            a = p.part.anchor("retro")
            at = a.position[:2]
            paint(name, lambda q, n, at=at: _band(-99.0, POD_NOSE_Z)(q[:, 2] + off[2]) * (hypot(*(q[:, :2] - at).T) > hull.RETRO_R + 0.01))
            out[name].append(Marking.soot(name, a.position, a.direction, 0.30, 0.25, 0.45))
        elif kind == "tail":
            a = p.part.anchor("main")
            paint(name, lambda q, n: np.maximum(fin(q[:, 0], q[:, 2] + off[2]) * (np.abs(n[:, 1]) > 0.35), 1.0 * (np.abs(q[:, 0]) < FIN_TIP_X)))
            paint(name, lambda q, n, at=a.position[:2]: collar(q[:, :2] - at, q[:, 2] + off[2], n))
            out[name].append(Marking.soot(name, a.position, a.direction, 0.5, 0.45, 0.8))
        elif kind == "wing":  # every face under the stripe, the small steps in the plate too
            paint(name, lambda q, n: wing(q[:, 0], q[:, 2] + off[2]))
        elif kind == "deck":
            paint(name, on_plate)
            if name == "deck_upper":
                paint(name, lambda q, n: (block(q[:, 0], q[:, 2] + off[2]) - plate(q[:, 0], q[:, 2] + off[2])) * (n[:, 1] > 0.6))
        if name in ("fuselage", "canopy"):
            paint(name, lambda q, n: _band(*NOSE_TOP_Z)(q[:, 2] + off[2]) * _band(-NOSE_TOP_X, NOSE_TOP_X)(q[:, 0]) * (n[:, 1] > 0.2))
    return {name: tuple(marks) for name, marks in out.items()}


# --- the wings' colors ------------------------------------------------------------------------------------------------------
STRIPE_PATTERN = "stripe"  # the shader paints nothing for it: any pattern but the plain one puts the wing's color on the stripes
PALE_LEVEL, PALE_SPREAD = 150.0, 40.0  # a color this light and this near gray (sRGB 0 to 255) would be lost on the white hull


def stripe_color(first: lv.Vec3, second: lv.Vec3) -> lv.Vec3:
    """The color of a wing's stripes from its Starfury livery's two: the first, or the second where the first is a white or a gray."""
    return second if min(first) > PALE_LEVEL and max(first) - min(first) < PALE_SPREAD else first


def _paint_of(shown: lv.Vec3) -> lv.Vec3:
    """The paint (sRGB 0 to 255) that shows a color in the game's light."""
    r, g, b = (int(round(c)) for c in shown)
    return tuple(float(c) * 255.0 for c in linear_to_srgb(np.asarray(capture_albedo(r << 16 | g << 8 | b, 1.0))))


def livery_scheme(offset: np.ndarray) -> lv.Scheme:
    """The Thunderbolt's wings: each recolors the ship's own stripes in the color it is known by from its Starfuries, and none of their
    patterns is used. The number stands on the back and small on the upper port wing, dark on the white. No wing, and the
    player until one is chosen, is the show's red."""
    _, y, z = np.asarray(offset, dtype=float)
    dark = tuple(float(c) * 255.0 for c in linear_to_srgb(np.array(STENCIL)))
    numbers = ("dorsal", "wing")

    def livery(name: str, first: lv.Vec3, second: lv.Vec3) -> lv.Livery:
        color = _paint_of(stripe_color(first, second))
        return lv.Livery(name, color, color, STRIPE_PATTERN, dark, numbers)

    red = tuple(float(c) * 255.0 for c in linear_to_srgb(np.array(STYLE.material("stripe").albedo)))
    top, back, fore = lv._zones("fuselage", "fittings", "strut_upper"), (1.0, 0.0, 0.0), (0.0, 0.0, -1.0)
    wing = lv._zones("strut_upper")
    fields = {"dorsal": lv.NumberField(top, (0.0, 1.5, 8.62 - z), back, fore, lv.UP, 0.62, 1.15),
              "wing": lv.NumberField(wing, (-2.35, 1.5, 10.86 - z), back, fore, lv.UP, 0.36, 0.95)}
    markers = {"renegades": lv.Marker("renegades", lv.MARK_RED, (
        lv.Mark("cross", wing, (1.72, 1.5, 10.62 - z), (0.2, 0.2)), lv.Mark("cross", top, (0.0, 1.5, 9.32 - z), (0.16, 0.16), mirror=False)))}
    return lv.Scheme(
        lv.ZONES, {lv.PLAIN_PATTERN: (), STRIPE_PATTERN: ()}, fields, markers,
        {name: livery(name, wing.primary, wing.secondary) for name, wing in lv.LIVERIES.items()},
        lv.Livery("plain", red, red, lv.PLAIN_PATTERN, dark, numbers),
        tuple((color, color, dark) for color in (_paint_of(stripe_color(first, second)) for first, second, _ in lv.FALLBACK_PALETTES)),
        (STRIPE_PATTERN,), numbers, {"player": {"wing": "", "number": 1}},
    )  # fmt: skip
