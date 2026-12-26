"""The Vorlon heavy cruiser's painted bands, ribs and mark, and its lights, as covers (``assets/vorlon_heavy_cruiser.py`` turns them into the
hull's markings; ``styles/vorlon_heavy_cruiser.py`` has the colors).

A cover answers, for points on the skin and their normals, how much of its paint or light each takes (0 to 1), in the ship's frame. All of
them read the starboard side: a point to port counts as its mirror image.

The mark is our own drawing: a crescent that opens aft round a long seed, with two short strokes trailing from it and a dot.
"""

from __future__ import annotations

import functools
import math
from collections.abc import Callable

import numpy as np

from ..core.portable_math import hypot
from ..core.textures import Marking, value_noise
from ..styles import vorlon_heavy_cruiser as look
from ..styles import vorlon_ship as ship
from . import vorlon_heavy_cruiser_hull as hull
from . import vorlon_heavy_cruiser_source as source

Cover = Callable[[np.ndarray, np.ndarray], np.ndarray]

BAND_Z = (976.0, 1080.0)  # over the flat of the roots
BAND_EDGE_M, SOFT_M = 7.0, 1.1
BAND_SHADE_M = 26.0  # its gray wanders in soft patches this size
MARK_AT, MARK_M = (84.0, 1028.0), 62.0  # its middle (to starboard, aft) and its height
MARK_RIM_M = 1.6
SCOOP_FADE_M, SCOOP_RIB_M = 34.0, 15.0  # how fast the drive's light fades up a scoop's walls, and its ribs
HALL_RING_M = 9.0  # from ring to ring of the hall's light
HALL_DARK_X, HALL_LIT_X = 136.0, 164.0  # it fades out from the rim to here
ROOT_FADE_M = 40.0
# The dark bands, from here to here: round the spine ahead of the gray band's end, round the small body on top, and round the head.
SPINE_Z, CREST_Z, HEAD_Z = (840.0, 920.0), (1113.0, 1131.0), (645.0, 660.0)
LINE_Z, LINE_X, LINE_M = (1125.0, 1325.0), 10.0, 5.0  # the thin dark lines along the small body: how far from its middle, and how wide
PATCH_X, PATCH_Z = (78.0, 131.0), (1241.0, 1300.0)  # the dark patch on each aft lobe
# The ribs, from here to here along a claw, and fainter on its tail; as far across it from its inner edge as this share, more or less.
RIB_Z, RIB_TAIL_Z, RIB_ACROSS = (20.0, 850.0), (1125.0, 1310.0), 0.5
RIB_M, RIB_TAIL = 11.0, 0.45  # how wide one is with its gap, about, and how strong the tail's are beside the others


def _step(lo: float, hi: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - lo) / (hi - lo), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def band(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The band round a root, over its outward faces."""
    within = _step(BAND_Z[0] - SOFT_M, BAND_Z[0] + SOFT_M, p[:, 2]) * (1.0 - _step(BAND_Z[1] - SOFT_M, BAND_Z[1] + SOFT_M, p[:, 2]))
    return within * (np.sign(p[:, 0]) * n[:, 0] > -0.6)


def band_shade(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    return band(p, n) * _step(0.35, 0.75, value_noise(np.abs(p) * [1.0, 1.0, 1.0], BAND_SHADE_M, 5))


def band_edges(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The pale lines along both its edges."""
    off = np.minimum(np.abs(p[:, 2] - BAND_Z[0]), np.abs(p[:, 2] - BAND_Z[1]))
    return band(p, n) * (1.0 - _step(BAND_EDGE_M - SOFT_M, BAND_EDGE_M + SOFT_M, off))


def mark_distance(u: np.ndarray, v: np.ndarray) -> np.ndarray:
    """How far a place is outside the mark, less than zero inside it: ``u`` to starboard and ``v`` forward of its middle, the mark one unit high."""
    def disc(cu: float, cv: float, r: float) -> np.ndarray:
        return hypot(u - cu, v - cv) - r

    def stroke(a: tuple[float, float], b: tuple[float, float], ra: float, rb: float) -> np.ndarray:
        wu, wv = b[0] - a[0], b[1] - a[1]
        t = np.clip(((u - a[0]) * wu + (v - a[1]) * wv) / (wu * wu + wv * wv), 0.0, 1.0)
        return hypot(u - a[0] - t * wu, v - a[1] - t * wv) - (ra + (rb - ra) * t)

    crescent = np.maximum(disc(0.0, 0.12, 0.38), -disc(0.02, -0.03, 0.34))
    seed = np.maximum(disc(-0.16, -0.05, 0.25), disc(0.18, -0.05, 0.25))
    strokes = np.minimum(stroke((-0.20, -0.28), (-0.27, -0.50), 0.035, 0.012), stroke((0.02, -0.33), (0.0, -0.50), 0.040, 0.012))
    return np.minimum.reduce([crescent, seed, strokes, disc(0.25, -0.38, 0.055)])


def _mark(p: np.ndarray) -> np.ndarray:
    return MARK_M * mark_distance((np.abs(p[:, 0]) - MARK_AT[0]) / MARK_M, (MARK_AT[1] - p[:, 2]) / MARK_M)


def _facing(n: np.ndarray) -> np.ndarray:
    return _step(0.2, 0.4, np.abs(n[:, 1]))


def mark(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    return (1.0 - _step(-0.5 * SOFT_M, 0.5 * SOFT_M, _mark(p))) * _facing(n)


def mark_rim(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """A thin pale line round the mark."""
    return (1.0 - _step(MARK_RIM_M - SOFT_M, MARK_RIM_M + SOFT_M, _mark(p))) * _facing(n)


def _between(span: tuple[float, float], x: np.ndarray, soft: float = SOFT_M) -> np.ndarray:
    return _step(span[0] - soft, span[0] + soft, x) * (1.0 - _step(span[1] - soft, span[1] + soft, x))


def _ring(span: tuple[float, float]) -> Cover:
    """A dark band round whatever carries it."""
    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        del n
        return _between(span, p[:, 2])

    return cover


spine_band, head_band = _ring(SPINE_Z), _ring(HEAD_Z)


def crest_band(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The band round the small body on top, and the two thin lines that run aft from it."""
    lines = _between(LINE_Z, p[:, 2]) * (1.0 - _step(0.5 * LINE_M - 0.6, 0.5 * LINE_M + 0.6, np.abs(np.abs(p[:, 0]) - LINE_X))) * _step(0.15, 0.35, n[:, 1])
    # The notch between its prongs ends in faces that look ahead: dark and in shadow they would look like a hole.
    return np.maximum(_between(CREST_Z, p[:, 2]) * (1.0 - _step(0.5, 0.7, np.abs(n[:, 2]))), lines)


def patch(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The dark patches on the aft lobes, above and below; their inner edges lean outward going aft."""
    lean = 0.25 * (p[:, 2] - PATCH_Z[0])
    return _between(PATCH_Z, p[:, 2]) * _between(PATCH_X, np.abs(p[:, 0]) - np.clip(lean, 0.0, 12.0) * (np.abs(p[:, 0]) < 110.0)) * _step(0.1, 0.25, np.abs(n[:, 1]))


@functools.lru_cache(maxsize=1)
def _claw_table() -> np.ndarray:
    """The outer skin of the upper claw seen from above, at places along it: z, its inner edge and how high it stands there, its outer edge and how
    high that lies."""
    from tools.refview.sections import cut_segments  # noqa: PLC0415

    soup = source.shells()["claw_upper"]
    skin = soup[hull.claw_roles(soup) == "claw"][..., :3]
    rows = []
    for z in np.arange(8.0, 1400.0, 12.0) + 0.013:
        cut = cut_segments(skin, 2, z).reshape(-1, 2)
        if len(cut):
            inner, outer = float(cut[:, 0].min()), cut[int(cut[:, 0].argmax())]
            rows.append((z, inner, float(cut[cut[:, 0] < inner + 6.0, 1].max()), float(outer[0]), float(outer[1])))
    return np.array(rows).T


def claw_edges(z: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """An upper starboard claw at each place along it, seen from above: its inner edge and the height there, its outer edge and the height there."""
    at, *values = _claw_table()
    return tuple(np.interp(z, at, v) for v in values)


def ribs(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Pale stripes across the claws' outer skin from the inner edge about to the middle, each its own width, length and strength."""
    z = p[:, 2]
    inner, top, outer, low = claw_edges(z)
    across = (np.abs(p[:, 0]) - inner) / np.maximum(outer - inner, 1.0)
    along = np.column_stack([z, np.zeros_like(z), np.zeros_like(z)])
    stripe = _step(0.41, 0.49, 0.62 * value_noise(along, 0.5 * RIB_M, 11) + 0.38 * value_noise(along, 2.2 * RIB_M, 12))
    reach = RIB_ACROSS * (0.7 + 0.6 * value_noise(along, 0.8 * RIB_M, 13))
    strong = 0.7 + 0.3 * value_noise(along, 1.7 * RIB_M, 14)
    # The teeth and their plates lie inside the claw's edge, or well under its skin.
    skin = _step(0.0, 0.02, across) * (np.abs(p[:, 1]) > top + np.clip(across, 0.0, 1.0) * (low - top) - 5.0) * _step(0.1, 0.3, np.sign(p[:, 1]) * n[:, 1])
    place = np.maximum(_between(RIB_Z, z, 12.0), RIB_TAIL * _between(RIB_TAIL_Z, z, 12.0))
    return stripe * strong * (1.0 - _step(0.75, 1.0, across / reach)) * skin * place


def ends(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The flat cut ends of the roots' tails: one gloss all over, they would flash white whole."""
    return _step(1470.0, 1476.0, p[:, 2]) * _step(0.5, 0.8, n[:, 2])


def drive_glow(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """The drive's light in the scoops: on their floors, brightest round the rim, and up the walls in soft ribs that fade toward the mouth. None on
    the skin outside, which looks away from a scoop's middle line."""
    p, n = np.asarray(points, dtype=float), np.asarray(normals, dtype=float)
    up = np.maximum(p[:, 2] - hull.SCOOP_FLOOR_Z, 0.0)
    across, over = (np.abs(p[:, 0]) - hull.SCOOP_AT[0]) / 31.5, (np.abs(p[:, 1]) - hull.SCOOP_AT[1]) / 22.0
    off = hypot(across, over)
    inward = -(np.sign(p[:, 0]) * n[:, 0] * across + np.sign(p[:, 1]) * n[:, 1] * over) / np.maximum(off, 1e-6)
    ribs = 0.62 + 0.38 * np.cos(2.0 * math.pi * up / SCOOP_RIB_M)
    wall = np.where((inward > 0.2) & (np.abs(n[:, 2]) < 0.5), ribs * np.exp(-up / SCOOP_FADE_M), 0.0)
    return np.where(off > 1.12, 0.0, np.where(up < 0.5, 0.45 + 0.55 * _step(0.2, 0.95, off), wall))


def pod_glow(points: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The small light at the bottom of a round pod's bore, with a little of it up the wall."""
    del n
    p = np.asarray(points, dtype=float)
    off = hypot(np.abs(p[:, 0]) - 65.5, np.abs(p[:, 1]) - 83.0)
    return np.where((p[:, 2] > 1183.0) & (p[:, 2] < 1194.0) & (off < 9.0), np.exp(-((off / 4.5) ** 2)), 0.0)


def root_glow(points: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The blue skin between the roots is alight of itself, fading out aft."""
    p, n = np.asarray(points, dtype=float), np.asarray(n, dtype=float)
    lit = _step(0.4, 0.6, -np.sign(p[:, 0]) * n[:, 0])
    return lit * _step(hull.ROOT_BLUE_Z[0] - 1.0, hull.ROOT_BLUE_Z[0] + 8.0, p[:, 2]) * (1.0 - _step(hull.ROOT_BLUE_Z[1] - ROOT_FADE_M, hull.ROOT_BLUE_Z[1], p[:, 2]))


def hall_glow(points: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The hall's walls: a little light by the rim, in soft rings, and none at the back."""
    del n
    x = np.abs(np.asarray(points, dtype=float)[:, 0])
    return (0.7 + 0.3 * np.cos(2.0 * math.pi * x / HALL_RING_M)) * _step(HALL_DARK_X, HALL_LIT_X, x)


COATS: tuple[tuple[tuple[float, float, float], Cover], ...] = (
    (look.BAND, band), (look.BAND_DARK, band_shade), (look.BAND_EDGE, band_edges), (look.MARK_EDGE, mark_rim), (look.MARK, mark))


def markings() -> tuple[tuple[str, Marking], ...]:
    """Every coat of paint, the band and the mark on every root over the ribs, and every light of the ship's own, by the module that carries it."""
    out: list[tuple[str, Marking]] = []
    dark = [("lobe_top", spine_band), ("lobe_bottom", spine_band), ("crest", crest_band), ("pylon", crest_band), ("body", head_band), ("bulb", patch)]
    dark += [(f"inner_lobe_{across}_{where}_{side}", head_band) for across in ("out", "in") for where in ("upper", "lower") for side in "rl"]
    for part, cover in dark:
        out += [(part, Marking.paint(part, look.DARK, cover, placed=True)), (part, Marking.finish(part, look.BAND_DULL, cover, -ship.METALLIC, placed=True))]
    for side in "rl":
        for where in ("upper", "lower"):
            out += [(part, Marking.paint(part, look.RIB, ribs, placed=True)) for part in (f"claw_{where}_{side}", f"root_{where}_{side}")]
            root = f"root_{where}_{side}"
            out += [(root, Marking.paint(root, color, cover, placed=True)) for color, cover in COATS]
            out += [(root, Marking.finish(root, look.BAND_DULL, band, -ship.METALLIC, placed=True)), (root, Marking.finish(root, look.END_DULL, ends, placed=True)),
                    (root, Marking.glow(root, *look.ROOT_GLOW, root_glow))]
            pod = f"pod_{where}_{side}"
            out.append((pod, Marking.glow(pod, *look.TUBE_GLOW, pod_glow)))
        out.append((f"hall_{side}", Marking.glow(f"hall_{side}", *look.HALL_GLOW, hall_glow)))
    out.append(("stern", Marking.glow("stern", *look.SCOOP_GLOW, drive_glow)))
    return tuple(out)


__all__ = ["BAND_Z", "COATS", "MARK_AT", "MARK_M", "band", "claw_edges", "crest_band", "drive_glow", "hall_glow", "mark", "mark_distance", "markings", "patch", "pod_glow", "ribs", "root_glow"]
