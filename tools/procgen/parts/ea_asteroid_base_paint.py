"""What the asteroid base's two paint sets lay over its parts: windows and lights, stripes and panels, wear.

* **The rock** is stained the same in both: paler dust where it lies level, darker where it is broken.
* **Military:** rows of warm windows, dark red in small doses (one ring round each tower, the doors' edges, a few panels, the bays'
  numbers), thin streaks and a little dust, no bare steel.
* **Colony:** the mining transport's ``HEAVY`` wear (``ea_mining_transport_wear.py``): paint gone to primer and bare steel in ragged
  bites, gouges, dark streaks, rock dust thickest by the rock, plates mended in other paint, warning stripes worn half through.

Frame as ``ea_asteroid_base_source.py``'s. "Along" a tower is away from the rock.
"""

from __future__ import annotations

from collections.abc import Callable

import numpy as np

from ..core.markings import Marking
from ..core.plating import value_noise
from ..styles import ea_asteroid_base as looks
from ..styles.ea_civilian import lin
from . import ea_asteroid_base_source as source
from .ea_mining_transport_wear import DUST, GRIME, HEAVY, MENDED, PRIMER, STEEL, STEEL_METAL, STEEL_ROUGH, Layer
from .ea_mining_transport_wear import DUST_ROUGH, _rough_noise, _step

Cover = Callable[[np.ndarray, np.ndarray], np.ndarray]
TOWERS = {"tower_top": (1, 1.0, 60.0), "tower_fore": (2, -1.0, 52.0), "tower_aft": (2, 1.0, 34.0)}  # its axis, which way is out, and where the rock ends along it
MIDDLES = {"tower_top": (10.0, -18.0), "tower_fore": (10.0, 19.1), "tower_aft": (10.0, 19.1)}  # the other two numbers of its axis
WINDOW_ROW_M, WINDOW_PITCH_M = 2.9, 1.0
RED_RING = {"tower_top": (69.2, 70.5), "tower_fore": (58.0, 59.3), "tower_aft": (58.5, 59.8)}  # one ring round each tower, m along it
PANEL_M = (4.1, 3.3)


def _hash(*numbers: np.ndarray) -> np.ndarray:
    """An even number, 0..1, for each row of whole numbers."""
    h = np.zeros(len(numbers[0]), dtype=np.int64)
    for number, prime in zip(numbers, (73856093, 19349663, 83492791), strict=False):
        h ^= np.floor(number).astype(np.int64) * prime
    h = (h ^ (h >> 13)) * 1274126177
    return ((h ^ (h >> 16)) & 0xFFFF) / 65535.0


def _along(name: str, p: np.ndarray) -> np.ndarray:
    axis, out, _ = TOWERS[name]
    return p[:, axis] * out


def _around(name: str, p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """A place's number round the tower: along whichever of the two cross axes its face runs."""
    a, b = [k for k in range(3) if k != TOWERS[name][0]]
    return np.where(np.abs(n[:, a]) > np.abs(n[:, b]), p[:, b], p[:, a])


def _side(name: str, n: np.ndarray) -> np.ndarray:
    return np.abs(n[:, TOWERS[name][0]]) < 0.35


def _windows(name: str, lit: float) -> tuple[Cover, Cover]:
    """A tower's rows of windows, in runs: where there is glass, and where it is lit."""
    def cells(p: np.ndarray, n: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        along, around = _along(name, p) / WINDOW_ROW_M, _around(name, p, n) / WINDOW_PITCH_M
        row, col = np.floor(along), np.floor(around)
        run = _hash(np.floor(col / 6.0), row, np.full(len(p), 5))
        pane = (np.abs(along - row - 0.5) < 0.135) & (np.abs(around - col - 0.5) < 0.31)
        glass = pane & _side(name, n) & (run > 0.42) & (_along(name, p) > TOWERS[name][2] - 6.0)
        return glass, _hash(col, row, np.full(len(p), 3)) < lit
    return (lambda p, n: cells(p, n)[0].astype(float)), (lambda p, n: np.logical_and(*cells(p, n)).astype(float))


def _panels(share: float, seed: int, size: tuple[float, float] = PANEL_M) -> Cover:
    """A few whole panels, picked out of a grid laid on whichever two axes a face shows."""
    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        face = np.abs(n).argmax(axis=1)
        u = np.where(face == 0, p[:, 2], p[:, 0]) / size[0]
        v = np.where(face == 1, p[:, 2], p[:, 1]) / size[1]
        inside = (np.abs(u % 1.0 - 0.5) < 0.46) & (np.abs(v % 1.0 - 0.5) < 0.45)
        return ((_hash(u, v, face.astype(float) + 7.0 * seed) < share) & inside).astype(float)
    return cover


def _streaks(name: str, amount: float) -> Cover:
    """Dark runs down a tower toward the rock."""
    axis = TOWERS[name][0] if name in TOWERS else 1

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        q = p / 1.4
        q[:, axis] = p[:, axis] / 13.0
        return amount * _step(_rough_noise(q, 1.0, 71), 0.5, 0.72) * (np.abs(n[:, axis]) < 0.6)
    return cover


def _dust(amount: float, rock_at: Cover) -> Cover:
    """Pale rock dust on what faces up, and thickest where a part meets the rock (``rock_at``: 1 there)."""
    return lambda p, n: np.clip(amount * np.clip(0.9 * np.maximum(n[:, 1], 0.0) + 0.8 * rock_at(p, n), 0.0, 1.0) * (0.3 + 1.0 * _rough_noise(p, 7.0, 51)), 0.0, 0.88)


def _bites(low: float, reach: float = 0.03) -> Cover:
    return lambda p, _n: _step(0.6 * _rough_noise(p, 9.0, 31) + 0.4 * _rough_noise(p, 3.4, 37), low, low + reach)


def _gouges(p: np.ndarray, _n: np.ndarray) -> np.ndarray:
    line = np.abs(np.sin((0.8 * p[:, 1] - 0.5 * p[:, 0] + 0.35 * p[:, 2]) * 1.1 + 6.0 * value_noise(p, 5.0, 91)))
    return 0.8 * (line < 0.06) * (value_noise(p, 8.0, 95) > 0.6)


def _steel(cover: Cover) -> Layer:
    return Layer(STEEL, cover, STEEL_ROUGH, STEEL_METAL)


def _by_rock(name: str) -> Cover:
    if name not in TOWERS:
        return lambda p, _n: np.zeros(len(p))
    return lambda p, _n: np.clip(1.0 - (_along(name, p) - TOWERS[name][2]) / 9.0, 0.0, 1.0)


def _worn(name: str, bitten: float = 0.6) -> list[Layer]:
    """The heavy wear, the lowest coat first."""
    mended = [Layer(color, _panels(0.02, 11 + k)) for k, color in enumerate(MENDED)]
    return [*mended, Layer(GRIME, _streaks(name, HEAVY.streaks)), Layer(PRIMER, lambda p, n: 0.6 * _bites(bitten - 0.008)(p, n)), _steel(_bites(bitten)), _steel(_gouges),
            Layer(DUST, _dust(HEAVY.dust, _by_rock(name)), DUST_ROUGH)]


def _kept(name: str) -> list[Layer]:
    """The light wear of a base that is looked after."""
    return [Layer(GRIME, _streaks(name, 0.2)), Layer(DUST, _dust(0.22, _by_rock(name)), 0.05)]


def rock_layers() -> list[Layer]:
    """The rock's stains, the same in both forms."""
    broken = lambda p, n: 0.6 * _step(_rough_noise(p, 26.0, 211), 0.5, 0.72) + 0.0 * n[:, 0]  # noqa: E731
    rust = lambda p, _n: 0.42 * _step(_rough_noise(p, 41.0, 223), 0.55, 0.75)  # noqa: E731
    level = lambda p, n: 0.5 * np.clip(n[:, 1] - 0.35, 0.0, 1.0) * (0.4 + _rough_noise(p, 9.0, 227))  # noqa: E731
    veins = lambda p, _n: 0.45 * _step(1.0 - np.abs(2.0 * value_noise(p, 13.0, 229) - 1.0), 0.93, 0.99) * _step(value_noise(p, 30.0, 233), 0.5, 0.7)  # noqa: E731
    return [Layer(0x57534E, broken), Layer(0x6E6052, rust), Layer(0x87827A, level), Layer(0x45413D, veins)]


def _stripes(p: np.ndarray, width: float) -> np.ndarray:
    return np.floor((p[:, 0] + p[:, 1]) / width) % 2 == 0


def _edge_of_door(p: np.ndarray, reach: float) -> np.ndarray:
    far = (48.6 - source.MIDDLE[1]) * source.SCALE  # the lower door's far edge; the upper one stands a little farther out
    return p[:, 2] > far - reach


def _ring(name: str) -> Cover:
    low, high = RED_RING[name]
    return lambda p, n: ((_along(name, p) > low) & (_along(name, p) < high) & _side(name, n)).astype(float)


def _lit_windows(name: str, lit: float, strength: float) -> list[tuple[str, Marking]]:
    glass, glow = _windows(name, lit)
    return [*Layer(0x1A1C20, glass, -0.25).markings(name, 1.0), (name, Marking.glow(name, tuple(float(c) for c in lin(looks.WINDOW)), strength, glow))]


def _numbers(color: int) -> list[tuple[str, Marking]]:
    """Each fighter bay's number on its deck, read by a pilot coming in from the front."""
    out = []
    for k, bay in enumerate(source.FIGHTER_BAYS):
        at = (bay.x, bay.y - bay.half_h, -30.0)
        out.append((bay.name, Marking.text(bay.name, str(k + 1), at, (1.0, 0.0, 0.0), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0), 5.0, tuple(float(c) for c in lin(color)))))
    return out


def _deck_lines(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """A dashed line down the middle of a fighter bay's deck."""
    x = np.min([np.abs(p[:, 0] - bay.x) + 1e3 * (np.abs(p[:, 1] - (bay.y - bay.half_h)) > 0.5) for bay in source.FIGHTER_BAYS], axis=0)
    return ((x < 0.22) & (n[:, 1] > 0.9) & (np.abs(p[:, 2] / 5.0 % 1.0 - 0.5) < 0.3) & (np.abs(p[:, 2] + 30.0) > 4.0)).astype(float)


def _bay_edges(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The first meter and a half of a fighter bay's walls inside each mouth."""
    return np.zeros(len(p)) + ((np.abs(p[:, 2] + 41.0) < 0.7) | (np.abs(p[:, 2] - 19.0) < 0.7)) * (np.abs(n[:, 2]) < 0.3)


def markings(form: str, modules: list[str], lift: float) -> tuple[tuple[str, Marking], ...]:
    """Every coat, light and number of a form, by module."""
    military = form == looks.MILITARY
    red, orange = looks.DARK_RED, 0xC4601E
    coats: dict[str, list[Layer]] = {}
    lights: list[tuple[str, Marking]] = []
    door_edge = lambda p, n: (_edge_of_door(p, 0.9) & (np.abs(n[:, 1]) > 0.9)).astype(float)  # noqa: E731
    warning = lambda dark: lambda p, n: (_edge_of_door(p, 1.8) & (_stripes(p, 2.7) == dark)).astype(float)  # noqa: E731
    for name in modules:
        if name.startswith(("rock_", "plug_")):
            coats[name] = rock_layers()
        elif name in TOWERS:
            coats[name] = [Layer(red, _ring(name)), Layer(red, _panels(0.022, 3)), *_kept(name)] if military else [Layer(orange, _ring(name)), *_worn(name)]
            lights += _lit_windows(name, 0.8 if military else 0.62, 1.5)
        elif name.startswith("door_"):
            coats[name] = [Layer(red, door_edge), *_kept(name)] if military else [Layer(0xD6A51C, warning(False)), Layer(0x26262A, warning(True)), *_worn(name, 0.56)]
        elif name.startswith("bay_"):
            coats[name] = [Layer(red, _bay_edges), Layer(0xB9BBC0, _deck_lines), Layer(GRIME, lambda p, n: 0.35 * _step(_rough_noise(p, 5.0, 61), 0.5, 0.7))]
        elif name == "shuttle_bay":
            coats[name] = [Layer(GRIME, lambda p, n: 0.3 * _step(_rough_noise(p, 6.0, 61), 0.5, 0.7))] if military else _worn(name, 0.59)
        elif name.startswith(("dish_", "hinge_")):
            coats[name] = _kept(name) if military else _worn(name, 0.6)
    if military:
        lights += _numbers(0xD8DADF)
    return tuple([m for name, layers in coats.items() for layer in layers for m in layer.markings(name, 1.0 if name.startswith(("rock_", "plug_")) else lift)] + lights)


__all__ = ["markings", "rock_layers"]
