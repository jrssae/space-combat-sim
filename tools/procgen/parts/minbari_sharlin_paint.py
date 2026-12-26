"""What the Minbari Sharlin wears over its base coat (docs/assets-capital/ships/minbari_sharlin.md): the rings of its lobes, the bands and
edges of its fins and vanes, the dark recesses, the soft blotches and the window fields. All of it is drawn here as distances on the hull;
nothing is copied from a picture.

* **Rings** run round each lobe square to its own curved middle line (``parts/minbari_sharlin_data/lobes.json``), close together astern
  and wider apart to the bow; each is a soft line that fades out aft of it.
* **Hollows** are dark by how little sky they see (``parts/minbari_sharlin_openness.py``): the gaps behind the ribs, the ribs' flanks
  towards their roots. The bow plate, the drive's walls and the fins' slots are parts of their own, each in one paint
  (``parts/minbari_sharlin_patches.py``, :func:`slots`), so that the dark ends on the model's edges.
* **Vanes** (the tail and the four small ones) are blue along the middle with soft dark bands across, turning purple to their edges and
  pale to their tips. The **blades** wear soft slanted bands.
* **Fins** carry columns of teeth: the dorsal fin's are pale below. Their dark sides are the slots.
* **Windows** are thin lit panes (:func:`panes`): real faces, sharp from near by, with a faint light round them in the maps.

Frame: the Sharlin's own (1 600 m; x to starboard, y up, z aft). The covers fold port onto starboard.
"""

from __future__ import annotations

import functools
import json
from collections.abc import Callable
from dataclasses import dataclass

import numpy as np

from ..core.portable_math import hypot
from ..core.textures import Marking
from ..styles import _hash01
from . import minbari_sharlin_halls as halls
from . import minbari_sharlin_source as source
from .centauri_primus_marks import _laid
from .minbari_sharlin_openness import openness, recess

Cover = Callable[[np.ndarray, np.ndarray], np.ndarray]


# --- small tools ----------------------------------------------------------------------------------------------------------------------
def _step(x: np.ndarray, lo: float, hi: float) -> np.ndarray:
    """0 below ``lo``, 1 above ``hi``, smooth between (the other way round when ``hi`` is the lower)."""
    t = np.clip((x - lo) / (hi - lo), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _hash(*keys: np.ndarray | int) -> np.ndarray:
    n = max(np.size(k) for k in keys)
    return _hash01(*(np.broadcast_to(np.asarray(k, dtype=np.int64), (n,)).copy() for k in keys))


def noise(p: np.ndarray, cell_m: float, seed: int) -> np.ndarray:
    """Smooth noise in space, 0 to 1, in cells of ``cell_m``."""
    q = p / cell_m
    low = np.floor(q).astype(np.int64)
    t = q - low
    t = t * t * (3.0 - 2.0 * t)
    out = np.zeros(len(p))
    for i in range(8):
        c = np.array([(i >> k) & 1 for k in range(3)])
        out += np.prod(np.where(c == 1, t, 1.0 - t), axis=1) * _hash(*(low + c).T, seed)
    return out


def blotches(size_m: float, share: float, seed: int, stretch: tuple[float, float, float] = (1.0, 1.0, 0.6)) -> Cover:
    """Soft clouds about ``size_m`` across over ``share`` of the paint, drawn out along the ship."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        q = np.column_stack([np.abs(p[:, 0]), p[:, 1], p[:, 2]]) * np.array(stretch)
        field = 0.6 * noise(q, size_m, seed) + 0.4 * noise(q, 0.4 * size_m, seed + 1)
        edge = 0.5 + 0.5 * (0.5 - share)
        return _step(field, edge - 0.16, edge + 0.16)

    return cover


# --- the lobes ------------------------------------------------------------------------------------------------------------------------
LOBES = ("upper", "middle", "lower")
ON_LOBE_M = 5.0  # a face this near a lobe's round is the lobe's
RING_BOW_M, RING_STERN_M = 72.0, 40.0  # the rings' spacing at a lobe's two ends
RING_LINE_M, RING_FADE_M = 3.4, 30.0  # a ring's half width, and how far aft of it its shade reaches
FIRST_RING_M = {"upper": 46.0, "middle": 36.0, "lower": 32.0}  # where the rings start


@functools.lru_cache(maxsize=1)
def _curves() -> dict[str, tuple[np.ndarray, np.ndarray]]:
    """Each lobe's table (z, x, y, radius) and the way along its middle line, from its bow end."""
    out = {}
    for name, rows in json.loads((source.DATA / "lobes.json").read_text(encoding="utf-8"))["lobes"].items():
        t = np.array(rows, dtype=float)
        step = np.diff(t[:, :3], axis=0)
        out[name] = (t, np.concatenate([[0.0], np.cumsum(np.sqrt((step * step).sum(axis=1)))]))
    return out


def _on_curve(p: np.ndarray, name: str) -> tuple[np.ndarray, np.ndarray]:
    """How far along a lobe's middle line each point lies, and how far outside its round (below zero: inside)."""
    t, way = _curves()[name]
    q = np.column_stack([np.abs(p[:, 0]), p[:, 1], p[:, 2]])
    at = lambda z, k: np.interp(z, t[:, 0], t[:, k])  # noqa: E731
    off = hypot(q[:, 0] - at(q[:, 2], 1), q[:, 1] - at(q[:, 2], 2)) - at(q[:, 2], 3)
    z = q[:, 2]
    for _ in range(3):  # the point's foot on the curve: square to it, not to the ship
        ahead = np.column_stack([at(z + 10.0, 1) - at(z - 10.0, 1), at(z + 10.0, 2) - at(z - 10.0, 2), np.full(len(z), 20.0)])
        ahead /= np.sqrt((ahead * ahead).sum(axis=1, keepdims=True))
        gap = q - np.column_stack([at(z, 1), at(z, 2), z])
        z = np.clip(z + 0.8 * (gap * ahead).sum(axis=1) * ahead[:, 2], t[0, 0] - 60.0, t[-1, 0] + 60.0)
    slope = np.sqrt(1.0 + ((at(t[0, 0] + 20.0, 1) - t[0, 1]) ** 2 + (at(t[0, 0] + 20.0, 2) - t[0, 2]) ** 2) / 400.0)
    s = np.interp(z, t[:, 0], way) + np.minimum(z - t[0, 0], 0.0) * slope + np.maximum(z - t[-1, 0], 0.0)
    return s, off


def on_lobe(p: np.ndarray, n: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Which lobe each point of the shell lies on (-1: none), how far along it, and how far inside its round."""
    best, along, inside = np.full(len(p), -1), np.zeros(len(p)), np.zeros(len(p))
    least = np.where(p[:, 2] < 460.0, 2.0 * ON_LOBE_M, ON_LOBE_M)  # the bow ends are less round
    for k, name in enumerate(LOBES):
        s, off = _on_curve(p, name)
        near = np.abs(off) < least
        best[near], along[near], inside[near], least[near] = k, s[near], -off[near], np.abs(off[near])
    return best, along, inside


@functools.lru_cache(maxsize=1)
def _rings() -> dict[str, np.ndarray]:
    """Where each lobe's rings lie along it, each a little off its even place, and how strong each is."""
    out = {}
    for k, name in enumerate(LOBES):
        length = _curves()[name][1][-1] + 40.0
        at, s = [], FIRST_RING_M[name] + 0.4 * RING_BOW_M
        while s < length - 12.0:
            pitch = RING_BOW_M + (RING_STERN_M - RING_BOW_M) * s / length
            at.append(s + 0.18 * pitch * (2.0 * float(_hash(len(at), k, 31)[0]) - 1.0))
            s += pitch
        out[name] = np.column_stack([at, [0.6 + 0.4 * float(_hash(j, k, 37)[0]) for j in range(len(at))]])
    return out


def _by_lobe(p: np.ndarray, n: np.ndarray, draw: Callable[[str, np.ndarray, np.ndarray], np.ndarray]) -> np.ndarray:
    lobe, s, _ = on_lobe(p, n)
    out = np.zeros(len(p))
    for k, name in enumerate(LOBES):
        mine = lobe == k
        if mine.any():
            out[mine] = draw(name, s[mine], p[mine])
    return out


def _uneven(p: np.ndarray) -> np.ndarray:
    """A few meters of wander, so a ring reads as grown and not as turned."""
    return 5.0 * (noise(np.abs(p), 34.0, 91) - 0.5)


def ring_lines(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The rings themselves: soft thin lines."""

    def draw(name: str, s: np.ndarray, q: np.ndarray) -> np.ndarray:
        s = s + _uneven(q)
        out = np.zeros(len(s))
        for at, strong in _rings()[name]:
            out = np.maximum(out, strong * _step(np.abs(s - at), RING_LINE_M, 0.0))
        return out

    return _by_lobe(p, n, draw)


def ring_shades(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The shade aft of each ring, fading to the next."""

    def draw(name: str, s: np.ndarray, q: np.ndarray) -> np.ndarray:
        s = s + _uneven(q)
        out = np.zeros(len(s))
        for at, strong in _rings()[name]:
            d = s - at
            out = np.maximum(out, strong * np.where(d < 0.0, _step(d, -5.0, 0.0), _step(d, RING_FADE_M, 0.0)))
        return out

    return _by_lobe(p, n, draw)


# --- the hollows ----------------------------------------------------------------------------------------------------------------------
def _by_ribs(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """1 on the lower ribs and the walls between them, 0 on the lobes, the belly, the bow and the stern."""
    return off_lobes(p) * _step(p[:, 1], -50.0, -70.0) * _step(p[:, 2], 470.0, 500.0) * _step(p[:, 2], 915.0, 895.0) * _step(-n[:, 1], 0.9, 0.7)


def _behind_ribs(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """1 on what lies behind the upper ribs' backs, down to and round the insides of the two lobes they stand between."""
    curve = lambda name, k: np.interp(p[:, 2], _curves()[name][0][:, 0], _curves()[name][0][:, k])  # noqa: E731
    between = _step(p[:, 1] - curve("middle", 2), 0.0, 12.0) * _step(curve("upper", 2) - p[:, 1], 0.0, 12.0)
    shelf = _step(n[:, 1], 0.3, 0.6) * _step(off_lobes(p), 0.3, 0.8)  # the narrow tops between the ribs' feet
    deep = np.maximum(_step(recess(p, "rib_r", off_lobes), 10.0, 20.0), shelf)
    return between * _step(p[:, 2], 400.0, 430.0) * _step(p[:, 2], 930.0, 905.0) * _step(np.abs(p[:, 0]), 42.0, 52.0) * deep


def hollow(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Dark where little sky is seen, sooner on walls that look aside; behind the ribs by how deep a spot lies. Astern the walls round the
    drive are a part of their own (``parts/minbari_sharlin_patches.py``), and what is left there is pale."""
    ribs, off = _by_ribs(p, n), off_lobes(p)
    seen = openness(p, n)
    sky = _step(seen - 0.14 * _step(np.abs(n[:, 0]), 0.6, 0.8) * off, 0.60, 0.30) * _step(p[:, 2], 332.0, 344.0) * _step(p[:, 2], 880.0, 850.0)
    deep = np.maximum(_step(recess(p, "shell", off_lobes), 9.0, 21.0), _step(seen, 0.24, 0.14))
    return np.maximum(sky * (1.0 - ribs) + ribs * deep, _behind_ribs(p, n))


def rib_hollow(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The upper ribs' flanks, dark but for the narrow backs."""
    return np.maximum(_step(openness(p, n), 0.62, 0.30), _step(recess(p, "rib_r", off_lobes), 3.0, 10.0))


def flanks(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Purple from the ribs' backs on in."""
    return _step(recess(p, "rib_r", off_lobes), 0.0, 5.0)


def off_lobes(p: np.ndarray) -> np.ndarray:
    """0 on a lobe, 1 from a few meters off all of them."""
    gap = np.min([np.abs(_on_curve(p, name)[1]) for name in LOBES], axis=0)
    return _step(gap, 2.0, 12.0)


# --- the shell between the lobes ------------------------------------------------------------------------------------------------------
def nose(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The rounded nose under the dish."""
    return ((np.abs(p[:, 0]) < 40.0) & (p[:, 2] > 316.0) & (p[:, 2] < 580.0) & (p[:, 1] > -120.0) & (p[:, 1] < 75.0)).astype(float)


def nose_streaks(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Pale and dark streaks along the nose."""
    q = np.column_stack([p[:, 0] * 0.12, p[:, 1] * 0.03, p[:, 2] * 0.03])
    return nose(p, n) * _step(0.6 * noise(q, 1.0, 17) + 0.4 * noise(q * 2.3, 1.0, 18), 0.46, 0.66)


def bow_wall(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The first upper rib's front, which the model draws with the bow's blocks: the hull's paint, not the plate's."""
    return ((np.abs(p[:, 0]) > 44.0) & (p[:, 1] > -190.0) & (p[:, 2] > 319.0)).astype(float)


def webs(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The lower ribs, which are one skin with the shell: purple as the upper ones, the flanks most."""
    return _by_ribs(p, n) * (0.4 + 0.6 * _step(recess(p, "shell", off_lobes), 1.0, 10.0))


# --- vanes and blades -----------------------------------------------------------------------------------------------------------------
VANES = ("tail", "side_vane", "aft_vane")
BINS_M = 8.0


@functools.lru_cache(maxsize=4)
def _outline(name: str) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """A vane's outline seen from the side: z, its lower and its upper edge."""
    keys = [name] if name == "tail" else [name + "_r"]
    q = np.concatenate([source.drawn()[k] for k in keys])[..., :3]
    sides = np.concatenate([np.linspace(q[:, a], q[:, b], 9).reshape(-1, 3) for a, b in ((0, 1), (1, 2), (2, 0))])
    cell = np.floor(sides[:, 2] / BINS_M).astype(int)
    first = cell.min()
    low, high = np.full(cell.max() - first + 1, np.inf), np.full(cell.max() - first + 1, -np.inf)
    np.minimum.at(low, cell - first, sides[:, 1])
    np.maximum.at(high, cell - first, sides[:, 1])
    return (np.arange(len(low)) + first + 0.5) * BINS_M, low, high


def _in_vane(name: str, p: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """How far out from the middle line to the edge (0..1) and how far aft along the vane (0..1) each point lies."""
    z, low, high = _outline(name)
    lo, hi = np.interp(p[:, 2], z, low), np.interp(p[:, 2], z, high)
    half = np.maximum(0.5 * (hi - lo), 3.0)
    return np.clip(np.abs(p[:, 1] - 0.5 * (lo + hi)) / half, 0.0, 1.0), np.clip((p[:, 2] - z[0]) / (z[-1] - z[0]), 0.0, 1.0)


def _tapers_aft(name: str) -> bool:
    return name != "side_vane"


def vane_edge(name: str) -> Cover:
    """Purple towards the vane's edges."""
    return lambda p, n: _step(_in_vane(name, p)[0] + 0.16 * (noise(p, 46.0, 53) - 0.5), 0.45, 0.98)


def vane_tip(name: str) -> Cover:
    """Pale towards the long tip."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        out, along = _in_vane(name, p)
        along = along if _tapers_aft(name) else 1.0 - along
        return _step(along, 0.5, 0.95) * (1.0 - 0.5 * out)

    return cover


def vane_bands(name: str) -> Cover:
    """Soft dark bands across, bent aft towards the edges, strongest near the middle line's root."""
    z = _outline(name)[0]
    pitch = 34.0 if name == "tail" else 22.0

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        out, along = _in_vane(name, p)
        way = 1.0 if _tapers_aft(name) else -1.0
        s = way * (p[:, 2] - z[0]) - 1.1 * pitch * out * out + 0.5 * pitch * (noise(p, 60.0, 61) - 0.5)
        cell = np.floor(s / pitch)
        d = np.abs(s - (cell + 0.5) * pitch) / pitch
        along = along if _tapers_aft(name) else 1.0 - along
        return (0.35 + 0.65 * _hash(cell.astype(np.int64), 71)) * _step(d, 0.36, 0.04) * _step(out, 0.0, 0.15) * _step(along, 1.0, 0.55) * _step(out, 1.0, 0.7)

    return cover


BLADE_BAND_M, BLADE_SLANT = 74.0, 0.22  # from stroke to stroke up the blade, and how far a stroke climbs on its way aft


@functools.lru_cache(maxsize=2)
def _blade_edges(name: str) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """A blade seen from the side: heights off the middle of the ship, and where its front and rear edges lie at each."""
    drawn = source.drawn()
    q = drawn[name if name in drawn else name + "_r"][..., :3]
    sides = np.concatenate([np.linspace(q[:, a], q[:, b], 33).reshape(-1, 3) for a, b in ((0, 1), (1, 2), (2, 0))])
    cell = np.floor(np.abs(sides[:, 1]) / BINS_M).astype(int)
    first = cell.min()
    front, rear = np.full(cell.max() - first + 1, np.inf), np.full(cell.max() - first + 1, -np.inf)
    np.minimum.at(front, cell - first, sides[:, 2])
    np.maximum.at(rear, cell - first, sides[:, 2])
    return (np.arange(len(front)) + first + 0.5) * BINS_M, front, rear


def blade_bands(name: str) -> Cover:
    """A dark front edge, and dark strokes that leave it all slanted one way, up and aft, broad at the edge and gone before the rear."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        high = np.abs(p[:, 1])
        at, front, rear = _blade_edges(name)
        lo, hi = np.interp(high, at, front), np.interp(high, at, rear)
        across = np.clip((p[:, 2] - lo) / np.maximum(hi - lo, 20.0), 0.0, 1.0)
        s = (high - BLADE_SLANT * (p[:, 2] - lo)) / BLADE_BAND_M + 0.35 * (noise(np.abs(p), 90.0, 77) - 0.5)
        cell = np.floor(s)
        chance = _hash(cell.astype(np.int64), 83)
        reach = 0.6 + 0.35 * chance
        width = 0.34 * np.clip(1.0 - across / reach, 0.0, 1.0) + 0.04
        strokes = (0.75 + 0.25 * chance) * _step(np.abs(s - cell - 0.5), width + 0.09, width - 0.09) * _step(across, reach, 0.35 * reach)
        return np.maximum(strokes, _step(across + 0.12 * (noise(np.abs(p), 50.0, 79) - 0.5), 0.26, 0.06))

    return cover


# --- the fins -------------------------------------------------------------------------------------------------------------------------
def _on_teeth(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Whether a point lies on the fins' columns of teeth: faces no smooth flank has."""
    dorsal = (p[:, 1] > 120.0) & (p[:, 1] < 540.0) & (p[:, 2] > 660.0 + 0.55 * (p[:, 1] - 120.0))
    ventral = (p[:, 1] < -365.0) & (p[:, 1] > -690.0) & (p[:, 2] > 745.0 + 0.25 * (p[:, 1] + 400.0))
    return (dorsal & (np.abs(n[:, 1]) > 0.38)) | (ventral & (np.abs(n[:, 1]) > 0.6))  # the ventral fins lean, so their flanks look up or down too


def fin_roots(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The fins' roots inside the hull, dark where they show through a gap."""
    return _step(np.abs(p[:, 1] + 160.0), 175.0, 155.0) * _step(openness(p, n), 0.5, 0.25)


def slots(faces: np.ndarray) -> np.ndarray:
    """Which of a fin's faces, (n, 3, 3), are the dark sides of its teeth: on the dorsal fin those that look up, on the ventral fins both.
    They are a part of their own, so that the dark ends on the model's edges."""
    cross = np.cross(faces[:, 1] - faces[:, 0], faces[:, 2] - faces[:, 0])
    n = cross / np.maximum(np.sqrt((cross * cross).sum(axis=1, keepdims=True)), 1e-9)
    p = faces.mean(axis=1)
    return _on_teeth(p, n) & ((n[:, 1] > 0.0) | (p[:, 1] < 0.0))


def teeth(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The pale sides of the dorsal fin's."""
    return (_on_teeth(p, n) & (n[:, 1] < 0.0) & (p[:, 1] > 0.0)).astype(float)


DISH_Y = 195.0  # the height of the dish's axis


def dish_rim(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Purple round the dish's mouth, fading out over its cone."""
    return _step(p[:, 1], 95.0, 135.0) * _step(p[:, 2] - 0.3 * (p[:, 1] - 130.0), 500.0, 440.0) * _step(p[:, 2], 520.0, 455.0)


def dish_inside(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The dish's hollow, behind its rim."""
    away = (p[:, 0] * n[:, 0] + (p[:, 1] - DISH_Y) * n[:, 1]) / np.maximum(hypot(p[:, 0], p[:, 1] - DISH_Y), 1.0)  # below 0: it faces the dish's axis
    return _step(openness(p, n), 0.72, 0.5) * _step(p[:, 2], 600.0, 570.0) * _step(p[:, 1], 75.0, 95.0) * _step(away, 0.25, -0.05)


def fin_foot(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The dorsal fin's foot between the upper lobes, dark."""
    return _step(p[:, 1], 40.0, 0.0)


# --- the windows ----------------------------------------------------------------------------------------------------------------------
@dataclass(frozen=True)
class Field:
    """A field of lit windows on one part: rows about ``row_m`` apart in height, looked for from outside along ``way``; ``edge`` gives the
    ends of a row at a height (its place along the ship, or across it on the bow). The windows are thin dashes of mixed length."""

    part: str
    way: tuple[float, float, float]
    y: tuple[float, float]
    edge: Callable[[float], tuple[float, float]]
    lit: float
    row_m: float = 8.5
    long_m: tuple[float, float] = (3.0, 7.0)  # the shortest and the longest dash
    gap_m: tuple[float, float] = (1.5, 4.0)
    high_m: float = 1.5


# How bright a window is: the role its panes wear, and how many of them do.
SHINES = (("window", 0.45), ("window_dim", 0.35), ("window_faint", 0.20))

WINDOW_OFF_MOUTH_M = 0.8  # from the edge of the docking bay's rim


def _dorsal(y: float) -> tuple[float, float]:
    """The dorsal field: a triangle, wide at the lobes and run out to a point up the fin."""
    share = (y - 168.0) / 125.0
    return 640.0 + 0.5 * (y - 168.0) + 20.0 * share, 768.0 + 0.32 * (y - 168.0) - 70.0 * share


def _ventral(y: float) -> tuple[float, float]:
    share = (-392.0 - y) / 108.0
    return 566.0 + 60.0 * share, 762.0 - 40.0 * share


def _bow(y: float) -> tuple[float, float]:
    """The bow plate's: a column widest a little under its middle, and a thin line of single windows below."""
    half = 31.0 if -236.0 < y < -206.0 else 19.0 if y > -242.0 else 4.0
    return -half, half


FIELDS = (
    Field("dorsal_fin", (1.0, 0.0, 0.0), (168.0, 293.0), _dorsal, 0.62), Field("dorsal_fin", (-1.0, 0.0, 0.0), (168.0, 293.0), _dorsal, 0.62),
    Field("ventral_fin_r", (1.0, 0.0, 0.0), (-500.0, -392.0), _ventral, 0.66), Field("ventral_fin_r", (-1.0, 0.0, 0.0), (-500.0, -392.0), _ventral, 0.66),
    Field("ventral_fin_l", (-1.0, 0.0, 0.0), (-500.0, -392.0), _ventral, 0.66), Field("ventral_fin_l", (1.0, 0.0, 0.0), (-500.0, -392.0), _ventral, 0.66),
    Field("bow", (0.0, 0.0, -1.0), (-292.0, -148.0), _bow, 0.62, 4.3, (1.6, 7.5), (1.6, 6.5), 0.85),
)  # fmt: skip


def _window_rows(f: Field, tag: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """The lit windows of a field, (n, 4, 3) round each, not yet laid on the hull; the way each looks; and how bright each is."""
    ahead = f.way[2] != 0.0
    out, shine = [], []
    edges = np.cumsum([share for _, share in SHINES])
    for row in range(int((f.y[1] - f.y[0]) / f.row_m) + 1):
        y = f.y[0] + (row + 0.35 * (float(_hash(row, tag, 5)[0]) - 0.5)) * f.row_m
        lo, hi = f.edge(y)
        at, k = lo + 3.0 * float(_hash(row, tag, 9)[0]), 0
        while at < hi - 0.5 * f.long_m[0]:
            size, gap, lit, bright = (float(_hash(k, row, tag + j)[0]) for j in (11, 13, 17, 19))
            long = min(f.long_m[0] + (f.long_m[1] - f.long_m[0]) * size * size, hi - at)
            if lit < f.lit and long >= 0.7 * f.long_m[0]:
                u, v = np.array([at, at + long, at + long, at]), np.array([y, y, y + f.high_m, y + f.high_m])
                out.append(np.column_stack([u, v, np.zeros(4)] if ahead else [np.zeros(4), v, u]))
                shine.append(int(np.searchsorted(edges, bright, side="right")))
            at += long + f.gap_m[0] + (f.gap_m[1] - f.gap_m[0]) * gap
            k += 1
    quads, shine = np.array(out), np.array(shine)
    if ahead:  # none on the docking bay's mouth or rim, nor cut by it
        free = halls.clear_of_mouth(quads[..., :2], WINDOW_OFF_MOUTH_M)
        quads, shine = quads[free], shine[free]
    return quads, np.broadcast_to(np.asarray(f.way), (len(quads), 3)).copy(), np.minimum(shine, len(SHINES) - 1)


@functools.lru_cache(maxsize=1)
def _panes() -> dict[str, tuple[np.ndarray, np.ndarray]]:
    """The lit windows as thin panes on the hull, (n, 3, 6), by part, with the place in :data:`SHINES` of each face. A window that would
    bend over an edge is left out."""
    found: dict[str, list[tuple[np.ndarray, np.ndarray]]] = {}
    for k, f in enumerate(FIELDS):
        tris = source.drawn()[f.part][..., :3]
        if f.part == "bow":  # its blocks, and the plate they stand on
            shell = source.drawn()["shell"][..., :3]
            tris = np.concatenate([tris, shell[(np.abs(shell[..., 0]).min(axis=1) < 60.0) & (shell[..., 2].max(axis=1) < 340.0)]])
        quads, way, shine = _window_rows(f, 100 + 7 * (k // 2))
        axis = 2 if f.way[2] != 0.0 else 0
        middle = 0.5 * (tris[..., axis].min() + tris[..., axis].max())
        quads[..., axis] = middle + f.way[axis] * (0.5 * float(np.ptp(tris[..., axis])) - 24.0)
        for level in range(len(SHINES)):
            if (mine := shine == level).any() and len(laid := _laid(tris, quads[mine], way[mine])):
                found.setdefault(f.part, []).append((laid, np.full(len(laid), level)))
    return {k: (np.concatenate([a for a, _ in v]), np.concatenate([b for _, b in v])) for k, v in found.items()}


def panes() -> dict[str, np.ndarray]:
    """The windows' faces by part."""
    return {k: faces for k, (faces, _) in _panes().items()}


def pane_roles(part: str) -> np.ndarray:
    """The paint each of a part's window faces wears, in :func:`panes`' order."""
    return np.array([name for name, _ in SHINES], dtype=object)[_panes()[part][1]]


GLOW_M, GLOW_OFF_M = 1.7, 0.6  # how far a pane's light reaches along its own face, and how far off that face it may still show


def window_glow(part: str) -> Cover:
    """A faint light close round the brighter panes, on the face each stands on and nowhere else: not on a step beside it, nor through a
    thin fin on its other side."""
    faces, level = _panes()[part]
    faces = faces[level < len(SHINES) - 1]
    corners, facing = faces[..., :3], faces[:, 0, 3:]
    # Each pane is a box: its middle, and half its sizes along the row and up. Both halves of a pane give much the same one.
    along = 0 if part == "bow" else 2
    lo, hi = corners.min(axis=1), corners.max(axis=1)
    middle, half = 0.5 * (lo + hi), 0.5 * (hi - lo)

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        out = np.zeros(len(p))
        near = np.flatnonzero(((p > lo.min(axis=0) - 4.0) & (p < hi.max(axis=0) + 4.0)).all(axis=1))
        for some in np.array_split(near, len(near) // 10_000 + 1):
            if not len(some):
                continue
            off = p[some, None] - middle
            over = np.abs((off * facing).sum(axis=2))
            aside = np.maximum(np.abs(off[..., along]) - half[:, along], 0.0)
            up = np.maximum(np.abs(off[..., 1]) - half[:, 1], 0.0)
            light = _step(np.sqrt(aside * aside + up * up), GLOW_M, 0.0) * _step(over, GLOW_OFF_M, 0.5 * GLOW_OFF_M) * ((n[some] @ facing.T) > 0.9)
            out[some] = light.max(axis=1)
        return out

    return cover


# --- what each part wears -------------------------------------------------------------------------------------------------------------
@dataclass(frozen=True)
class Layer:
    """One coat: a paint by its key in the style's table, how strongly it lies, and where."""

    paint: str
    strength: float
    cover: Cover


def layers(part: str) -> list[Layer]:
    """The coats of a part (its name without its side), the first laid first."""
    name = part.removesuffix("_r").removesuffix("_l")
    clouds = blotches(70.0, 0.42, 5)
    if name == "shell":
        on = lambda c: lambda p, n: c(p, n) * (on_lobe(p, n)[0] >= 0)  # noqa: E731
        return [Layer("purple", 0.3, on(blotches(120.0, 0.4, 7))), Layer("shade", 0.35, on(clouds)), Layer("shade", 0.8, ring_shades), Layer("line", 0.8, ring_lines), Layer("purple", 0.6, webs),
                Layer("azure", 1.0, nose), Layer("navy", 0.55, nose_streaks), Layer("dark", 1.0, hollow)]
    if name == "rib":
        return [Layer("purple", 0.6, flanks), Layer("dark", 1.0, rib_hollow)]
    if name in VANES:
        return [Layer("tip", 0.8, vane_tip(name)), Layer("purple", 0.72, vane_edge(name)), Layer("navy", 0.62, vane_bands(name))]
    if name in ("dorsal_blade", "ventral_blade"):
        out = [Layer("shade", 0.35, clouds), Layer("line", 0.95, blade_bands(name))]
        return out
    if name in ("dorsal_fin", "ventral_fin"):
        out = [Layer("purple", 0.65, blotches(85.0, 0.45, 11, (1.0, 0.7, 1.0))), Layer("line", 0.4, blotches(46.0, 0.35, 23)), Layer("tip", 0.75, teeth), Layer("dark", 1.0, fin_roots)]
        return [*out, Layer("purple", 0.9, dish_rim), Layer("dark", 0.95, dish_inside), Layer("collar", 0.8, fin_foot)] if name == "dorsal_fin" else out
    if name == "bow":
        return [Layer("hull", 1.0, bow_wall)]
    if name == "pod":
        return [Layer("line", 0.5, blotches(40.0, 0.5, 41))]
    return []


def on_part(part: str, paints: dict[str, tuple[float, float, float]], module: str | None = None) -> list[tuple[str, Marking]]:
    """A part's coats as markings of the module it is drawn in."""

    def laid(layer: Layer) -> Cover:
        return lambda p, n: layer.strength * layer.cover(p, n)

    key = module or part
    return [(key, Marking.paint(key, paints[layer.paint], laid(layer), placed=True)) for layer in layers(part)]


__all__ = ["LOBES", "VANES", "Layer", "blotches", "layers", "noise", "on_lobe", "on_part", "pane_roles", "panes", "slots", "window_glow"]
