"""The Drakh carrier's paint: what is laid over its bronze-brown skin, as covers (``assets/drakh_carrier.py`` turns them into the
hull's markings; ``styles/drakh_carrier.py`` has the colors; docs/assets-capital/ships/drakh_carrier.md).

Read off the pictures of the ship (the untracked ``references/show/m10/drakh_carrier``; nothing of them is copied):

* **dark wavy bands** across the back and the flanks, every one a little different and broken here and there (Q264);
* **scales**: big six-sided ones, seen as faint seams and a shade a scale; the small ones are the near tile's;
* **the belly**, where the raiders hang: orange-brown and blocky, long plates of slightly different shades in rows, each
  recess dark inside;
* **the arms' inner faces glow teal**: the gravity drive. Rungs cross the light;
* **small white windows** in loose clusters round the fang's root and along its flanks;
* the beam's mouth is dark, with a faint teal light on its floor.

A cover answers, for points on the skin and their normals, how much of its paint or light each takes (0 to 1). All in the
ship's frame at 7 000 m.
"""

from __future__ import annotations

from collections.abc import Callable

import numpy as np

from ..core.seams import Hexes
from ..core.textures import value_noise
from . import drakh_carrier_body as body
from . import drakh_carrier_hull as hull

Cover = Callable[[np.ndarray, np.ndarray], np.ndarray]

BAND_PITCH_M = 340.0  # from one band to the next along the ship
BAND_WANDER_M = 150.0  # how far a band's line strays, in waves ``BAND_WAVE_M`` long
BAND_WAVE_M = 520.0
BAND_SHARE = 0.36  # of the pitch: a band's width, about
BAND_SOFT = 0.16
BAND_BREAK_M = 420.0  # bands thin out and break in patches this size
SCALE_M = 72.0  # a big scale, across its flats
SCALE_SEAM_M = 2.2
SCALE_RIM_M = 7.0  # from a scale's edge inward: how far the skin loses its gloss, so the scales show inside a highlight alone
PLATE_ROW_M, PLATE_RUN_M = 46.0, (70.0, 190.0)  # the belly's plates: a row's width, and a plate's least and greatest length
PLATE_GAP_M = 1.6
BELLY_Z = (1950.0, 4470.0)
BELLY_FADE_M = 160.0
GLOW_Z = (4520.0, 6660.0)  # the arms' lit faces, from the shoulders to short of the hooks
GLOW_FADE_M = 380.0
GLOW_FACING = 0.30  # a face is lit when it looks this much towards the middle line
RUNG_M = 26.0
OLIVE_WASH = 0.45  # the least of the olive anywhere: the show's hull is olive brown, its belly warmer
WINDOW_PITCH_M, WINDOW_M = 22.0, 7.0
WINDOW_Z, WINDOW_HALF_X = (1180.0, 2260.0), 330.0
WINDOW_LIT = 0.22  # the share of a deck's runs that are lit
WINDOW_RUN, WINDOW_ON = 5, 0.8  # panes a run, and the share of a lit run's panes that are on
MOUTH_REACH_M = 60.0


def _step(lo: float, hi: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - lo) / (hi - lo), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _hash(*keys: np.ndarray, seed: int = 0) -> np.ndarray:
    """A number 0 to 1 for every tuple of whole numbers."""
    h = np.full(np.shape(keys[0]), seed * 0x9E3779B1 + 0x7F4A7C15, dtype=np.uint64)
    for k in keys:
        h = (h ^ np.asarray(k).astype(np.int64).astype(np.uint64)) * np.uint64(0x100000001B3)
        h ^= h >> np.uint64(29)
    h = h * np.uint64(0xBF58476D1CE4E5B9)
    h ^= h >> np.uint64(32)
    return (h & np.uint64(0xFFFFFF)).astype(float) / float(0xFFFFFF)


def underside(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """How much a place is the belly: looking down, between the fang and the shoulders."""
    along = _step(BELLY_Z[0], BELLY_Z[0] + BELLY_FADE_M, p[:, 2]) * (1.0 - _step(BELLY_Z[1] - BELLY_FADE_M, BELLY_Z[1], p[:, 2]))
    return along * _step(0.25, 0.7, -n[:, 1]) * (p[:, 1] < hull.RECESS_BELOW_Y)


def bands(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The dark wavy bands: stripes across the ship whose lines wander, swell and break. None on the belly."""
    stray = BAND_WANDER_M * (2.0 * value_noise(p * [1.0, 1.6, 0.45], BAND_WAVE_M, 11) - 1.0) + 0.3 * BAND_WANDER_M * (2.0 * value_noise(p, 0.3 * BAND_WAVE_M, 12) - 1.0)
    wave = 0.5 + 0.5 * np.cos(2.0 * np.pi * (p[:, 2] + stray + 0.22 * np.abs(p[:, 0])) / BAND_PITCH_M)
    swell = 0.55 + 0.9 * value_noise(p, BAND_BREAK_M, 13)
    edge = 1.0 - BAND_SHARE * swell
    line = _step(edge - BAND_SOFT, edge + BAND_SOFT, wave)
    return line * (0.35 + 0.65 * _step(0.3, 0.55, value_noise(p, 1.7 * BAND_BREAK_M, 14))) * (1.0 - underside(p, n))


def band_cores(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The bands' darker middles."""
    return _step(0.72, 0.98, bands(p, n))


def clouds(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The olive over the whole skin, stronger in soft patches that are long along the ship."""
    patches = _step(0.42, 0.82, 0.6 * value_noise(p * [1.0, 1.0, 0.35], 380.0, 21) + 0.4 * value_noise(p * [1.0, 1.0, 0.5], 130.0, 22))
    return OLIVE_WASH + (1.0 - OLIVE_WASH) * patches


def _scales(p: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    return Hexes(cell_m=SCALE_M, seed=5).cells(p[:, 0], p[:, 2])


def scale_seams(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The seams between the big scales, laid from above and below; they fade where the skin stands on edge and on the belly."""
    _, edge = _scales(p)
    return (1.0 - _step(0.3 * SCALE_SEAM_M, SCALE_SEAM_M, edge)) * _step(0.3, 0.6, np.abs(n[:, 1])) * (1.0 - underside(p, n))


def scale_shades(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """A shade for every big scale: a third of them a little darker."""
    key, _ = _scales(p)
    return _step(0.62, 1.0, _hash(key, seed=3)) * _step(0.3, 0.6, np.abs(n[:, 1])) * (1.0 - underside(p, n))


def _scales_all_round(p: np.ndarray, n: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The big scales, and how far each place is from its scale's edge: as painted on the back and below, laid from the side on the flanks."""
    key, edge = _scales(p)
    side_key, side_edge = Hexes(cell_m=SCALE_M, seed=5).cells(p[:, 1], p[:, 2])
    side = np.abs(n[:, 0]) > np.abs(n[:, 1])
    return np.where(side, side_key + 1, key), np.where(side, side_edge, edge)


def scale_rims(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The dull rims between the glossy scales; the belly is dull all over."""
    _, edge = _scales_all_round(p, n)
    return (1.0 - _step(0.35 * SCALE_RIM_M, SCALE_RIM_M, edge)) * (1.0 - underside(p, n))


def scale_wear(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """How worn each scale's gloss is, a little different from its neighbor's."""
    key, _ = _scales_all_round(p, n)
    return _hash(key, seed=7) * (1.0 - underside(p, n))


def matte(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Where the skin has no gloss: the belly's plates, the recesses, the mouth and the drive's lit faces."""
    bow = np.flatnonzero(p[:, 2] < BELLY_Z[0])  # the mouth is there; the body's own field is slow to ask everywhere
    mouth = np.zeros(len(p))
    mouth[bow] = hollows(p[bow], n[bow])
    return np.maximum.reduce([underside(p, n), recess_shade(p, n), mouth, drive_faces(p, n)])


def _plates(p: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The belly's plate at every place (two whole numbers' hash) and how far its edge is, m. Plates lie in rows along the
    ship, each row cut into runs of its own lengths."""
    row = np.floor(p[:, 0] / PLATE_ROW_M)
    span = PLATE_RUN_M[0] + (PLATE_RUN_M[1] - PLATE_RUN_M[0]) * _hash(row, seed=31)
    along = p[:, 2] / span + _hash(row, seed=32)
    run = np.floor(along)
    edge = np.minimum((along - run) * span, (run + 1.0 - along) * span)
    across = p[:, 0] - row * PLATE_ROW_M
    return _hash(row, run, seed=33), np.minimum(edge, np.minimum(across, PLATE_ROW_M - across))


def belly(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The belly's own orange-brown."""
    return underside(p, n)


def plate_shades(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """A shade a plate: most keep the belly's, some are a little darker."""
    shade, _ = _plates(p)
    return _step(0.45, 1.0, shade) * underside(p, n)


def plate_gaps(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    _, edge = _plates(p)
    return (1.0 - _step(0.3 * PLATE_GAP_M, PLATE_GAP_M, edge)) * underside(p, n)


def hollows(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Inside the beam's mouth: where the bow's skin lies deeper than the rounded body's."""
    return _step(1.5, 6.0, -body.body()(p)) * (p[:, 2] < BELLY_Z[0])


def recess_shade(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The shade in a recess, deepest on its floor: the belly's own skin a tone darker, no black pit."""
    return _step(0.1, 0.9, hull.recess_depth(p) / hull.RECESS_DEPTH_M)


def _arm_face(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    inward = -np.sign(p[:, 0]) * n[:, 0]
    along = _step(GLOW_Z[0], GLOW_Z[0] + GLOW_FADE_M, p[:, 2]) * (1.0 - _step(GLOW_Z[1] - GLOW_FADE_M, GLOW_Z[1], p[:, 2]))
    return along * _step(GLOW_FACING, GLOW_FACING + 0.45, inward) * (np.abs(p[:, 0]) > hull.ARM_FROM_X)


def drive_faces(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The arms' inner faces, the paint under the drive's light."""
    return _arm_face(p, n)


def drive_glow(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The drive's light on the arms' inner faces: a soft sheet of light, a little uneven, with faint rungs across it."""
    rung = 0.5 + 0.5 * np.cos(2.0 * np.pi * p[:, 2] / RUNG_M)
    return _arm_face(p, n) * (0.88 + 0.12 * rung) * (0.6 + 0.4 * value_noise(p, 240.0, 41))


def windows(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Small lit windows in loose clusters round the fang's root and on its flanks. On the fang they are laid from the side,
    on the belly round it from below."""
    side = np.abs(n[:, 0]) > np.abs(n[:, 1])
    u = np.where(side, p[:, 1], p[:, 0])
    cell = (np.floor(u / WINDOW_PITCH_M), np.floor(p[:, 2] / WINDOW_PITCH_M))
    du = np.abs(u - (cell[0] + 0.5) * WINDOW_PITCH_M)
    dz = np.abs(p[:, 2] - (cell[1] + 0.5) * WINDOW_PITCH_M)
    pane = (1.0 - _step(0.3 * WINDOW_M, 0.45 * WINDOW_M, du)) * (1.0 - _step(0.16 * WINDOW_PITCH_M, 0.22 * WINDOW_PITCH_M, dz))
    cluster = _step(0.5, 0.75, value_noise(p, 170.0, 51))
    # Decks: every other row carries windows, lit in runs along the ship with a dark pane here and there.
    run = _hash(cell[0], np.floor(cell[1] / WINDOW_RUN), side, seed=53) < WINDOW_LIT * (0.3 + 1.7 * cluster)
    lit = run * (np.mod(cell[0], 2.0) == 0.0) * (_hash(cell[0], cell[1], side, seed=52) < WINDOW_ON)
    near = _step(WINDOW_Z[0], WINDOW_Z[0] + 80.0, p[:, 2]) * (1.0 - _step(WINDOW_Z[1] - 120.0, WINDOW_Z[1], p[:, 2])) * (np.abs(p[:, 0]) < WINDOW_HALF_X)
    below = p[:, 1] < 60.0
    return pane * lit * near * below * (1.0 - hollows(p, n)) * (1.0 - recess_shade(p, n))


def mouth_glow(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The faint light on the floor of the beam's mouth."""
    floor = hull.mouth()[1]
    return hollows(p, n) * (1.0 - _step(0.25 * MOUTH_REACH_M, MOUTH_REACH_M, np.linalg.norm(p - floor, axis=1))) * (p[:, 2] < BELLY_Z[0])


# The coats over the base, in the order they are laid: (the paint's name in the style, its strength, its cover).
COATS: tuple[tuple[str, float, Cover], ...] = (
    ("cloud", 0.6, clouds),
    ("scale", 0.22, scale_shades),
    ("band", 0.62, bands),
    ("band_core", 0.50, band_cores),
    ("seam", 0.16, scale_seams),
    ("belly", 0.35, belly),
    ("plate", 0.30, plate_shades),
    ("seam", 0.45, plate_gaps),
    ("lamp", 0.9, drive_faces),
    ("recess", 0.45, recess_shade),
    ("hollow", 0.94, hollows),
)
# The lights: (the light's name in the style, its cover).
GLOWS: tuple[tuple[str, Cover], ...] = (("drive", drive_glow), ("window", windows), ("mouth", mouth_glow))

# What is added to the skin's roughness, laid in this order: (the amount's name in the style, its cover).
FINISHES: tuple[tuple[str, Cover], ...] = (("rim", scale_rims), ("wear", scale_wear), ("matte", matte))


__all__ = ["COATS", "FINISHES", "GLOWS", "Cover", "bands", "belly", "drive_faces", "drive_glow", "hollows", "matte", "mouth_glow", "plate_shades", "recess_shade",
           "scale_rims", "scale_seams", "scale_wear", "underside", "windows"]
