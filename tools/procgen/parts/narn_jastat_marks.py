"""The Narn Jastat station's paint and lights: fields of blue with teal and violet in them between bands of bare stone, dark tubes with light
hoops, the baked light of the machinery (``parts/narn_jastat_light.py``), and the navigation lights with the beacon.

Every cover works in the frame of the blade ahead: a place on another blade is turned back first, so all five wear the same paint, but the
fields' soft patches and the dirt are laid in the station's own frame and differ from blade to blade.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass

import numpy as np

from ..core.markings import Marking
from . import capital as cp
from . import narn_jastat_blade as blade
from . import narn_jastat_guns as guns
from . import narn_jastat_hub as hub
from . import narn_jastat_light as light
from . import narn_jastat_source as source
from .centauri_primus_marks import _hash, _noise
from .narn_jastat_hull import BLADES

Vec3 = tuple[float, float, float]
Cover = Callable[[np.ndarray, np.ndarray], np.ndarray]


@dataclass(frozen=True)
class Trims:
    """What is painted over the stone: the fields' three colors, the pale and the dark, and the dirt."""

    blue: Vec3
    teal: Vec3
    violet: Vec3
    pale: Vec3
    dark: Vec3
    dirt: Vec3


@dataclass(frozen=True)
class Lights:
    """The machinery's red light, the dim light in the necks' mouths and round the windows: color and strength."""

    red: tuple[Vec3, float]
    neck: tuple[Vec3, float]


SIDE = tuple(name.removeprefix("blade_") for name in BLADES)
SOFT_M = 1.2
FIELDS = ((289.0, 398.0), (430.0, 508.0), (549.0, 868.0))  # each field's stretch out along the blade
RIDGE_M, RIM_M, WELL_M = 14.5, 9.5, 9.0  # the stone strips beside the ridge, the rim and the well


def _back(k: int, cover: Cover) -> Cover:
    """A cover of the blade ahead on blade ``k``."""
    turn = source.turn(k)
    return lambda p, n: cover(p @ turn, n @ turn)


def _soft(depth_m: np.ndarray, soft_m: float = SOFT_M) -> np.ndarray:
    return np.clip(depth_m / soft_m + 0.5, 0.0, 1.0)


def _well_depth(x: np.ndarray, out: np.ndarray) -> np.ndarray:
    """How far outside the machinery's outline a place lies, m; below 0 in it."""
    line = np.array(blade.WELL[1:6])
    far = np.full(len(x), np.inf)
    p = np.stack([x, out], axis=1)
    for a, b in zip([np.array([0.0, blade.WELL[0][1]]), *line], [*line, np.array([line[-1][0], 1000.0])], strict=True):
        ab = b - a
        t = np.clip(((p - a) @ ab) / float(ab @ ab), 0.0, 1.0)
        far = np.minimum(far, np.sqrt(((a + t[:, None] * ab - p) ** 2).sum(axis=1)))
    return np.where(blade.in_plan(x, out, blade.WELL), -far, far)


def field(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The painted fields on the blade's two faces."""
    x, out = np.abs(p[:, 0]), -p[:, 2]
    rim = (blade.edge_x(out) - x) * 0.95 - RIM_M
    along = np.max([np.minimum(out - a, b - out) for a, b in FIELDS], axis=0)
    tip = (985.0 - out) * 0.6 + (137.0 - x) * 0.6  # toward the horns the field ends with a slanting edge
    inner = np.minimum(x - RIDGE_M, _well_depth(x, out) - WELL_M)
    return _soft(np.min([rim, along, inner, np.maximum(tip, along)], axis=0)) * (np.abs(n[:, 1]) > 0.45)


def _plates(p: np.ndarray, size: tuple[float, float], seed: int) -> np.ndarray:
    """An even number for each of the big plates a face is laid out in, every other row shifted."""
    row = np.floor(p[:, 2] / size[1])
    return _hash(np.floor(p[:, 0] / size[0] + 0.5 * (row % 2)).astype(np.int64), row.astype(np.int64), (p[:, 1] > 0.0).astype(np.int64), np.full(len(p), seed))


def _patches(p: np.ndarray, seed: int, size: float, share: float) -> np.ndarray:
    """Soft patches of a second color, over about a share of the field."""
    v = 0.6 * _noise(p, size, seed) + 0.4 * _noise(p, 0.41 * size, seed + 7)
    return np.clip((v - (0.72 - 0.44 * share)) / 0.16, 0.0, 1.0)


def dashes(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Pale lines: double ones along the fields' ends, and the marks round the dark square in the second field."""
    x, out = np.abs(p[:, 0]), -p[:, 2]
    on = (np.abs(n[:, 1]) > 0.45) & (x > RIDGE_M + 6.0) & (x < blade.edge_x(out) - RIM_M - 6.0)
    lines = np.max([_soft(1.1 - np.abs(out - at), 0.8) for at in (391.0, 438.0, 500.0, 558.0)], axis=0)
    broken = (np.floor(x / 9.0).astype(int) % 5) != 3
    return lines * on * broken * (_well_depth(x, out) > WELL_M)


def square(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The dark square round the second field's vent."""
    x, out = np.abs(p[:, 0]), -p[:, 2]
    at = 0.5 * float(blade.edge_x(466.0)) + 4.0
    return _soft(np.minimum(17.0 - np.abs(x - at), 15.0 - np.abs(out - 466.0))) * (np.abs(n[:, 1]) > 0.45)


def hoops(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The tubes' light rings: on each hoop and in a narrow band between."""
    out, off = -p[:, 2], np.sqrt((np.abs(p[:, 0]) - blade.TUBE_X) ** 2 + p[:, 1] ** 2)
    on = (np.abs(n[:, 2]) < 0.6) & (out > 720.0) & (off < 58.5) & (off > np.interp(out, *np.array(blade.TUBE_WAIST).T) - 1.0)
    return np.max([_soft(0.5 * long - np.abs(out - at), 0.8) for at, long, _ in blade.HOOPS], axis=0) * on * (0.55 + 0.45 * (_hash(np.floor(np.arctan2(p[:, 1], np.abs(p[:, 0]) - blade.TUBE_X) * 4.0).astype(np.int64), np.floor(out / 20.0).astype(np.int64)) > 0.25))


def grime(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Dirt over the stone and the fields: broad stains and whole plates a shade darker."""
    stain = np.clip((0.6 * _noise(p, 55.0, 91) + 0.4 * _noise(p, 17.0, 92) - 0.50) / 0.25, 0.0, 1.0)
    plate = _plates(p, (31.0, 23.0), 93)
    small = _plates(p + 7.0, (13.0, 9.0), 94)
    return np.clip(0.26 * stain + 0.22 * (plate < 0.30) + 0.16 * (small < 0.22), 0.0, 0.6)


def machinery_dark(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    return light.shade(p, n)


def lit_plates(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """How much of the red light the machinery's bare faces throw back: they are dark metal in plates of several shades with joints
    between, and the tubes' pale hoops shine."""
    wall = np.argmax(np.abs(n), axis=1)
    u, v = np.where(wall == 0, p[:, 1], p[:, 0]), np.where(wall == 2, p[:, 1], p[:, 2])
    out = np.full(len(p), 0.62)
    for size, seed, share in ((17.0, 131, 0.30), (6.5, 132, 0.16)):
        row = np.floor(v / size)
        at = u / (1.5 * size) + 0.5 * (row % 2)
        shade = _hash(np.floor(at).astype(np.int64), row.astype(np.int64), wall.astype(np.int64), np.full(len(p), seed))
        joint = np.minimum(np.abs((at + 0.5) % 1.0 - 0.5) * 1.5, np.abs((v / size + 0.5) % 1.0 - 0.5)) * size
        out = (out + share * (2.0 * shade - 1.0)) * (0.45 + 0.55 * np.clip(joint / 0.9, 0.0, 1.0) if size > 10.0 else 1.0)
    return np.maximum(np.clip(out * (0.7 + 0.5 * _noise(p, 14.0, 133)), 0.08, 1.0), 0.9 * hoops(p, n))


def neck(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """A dim light in the mouth under the neck, that opens to the hub: a bay or a lock. Strongest at the back wall."""
    x, out = np.abs(p[:, 0]), -p[:, 2]
    inside = (x < 14.6) & (np.abs(p[:, 1]) < 33.5) & (out > 283.0) & (out < 398.0)
    ribs = 0.35 + 0.65 * (np.abs((out / 14.0) % 1.0 - 0.5) < 0.36)
    return inside * ribs * np.interp(out, (285.0, 330.0, 397.0), (0.05, 0.35, 1.0)) * (0.75 + 0.25 * (n[:, 1] > 0.5))


def ring_plates(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The big ring's plates round the hub, some darker."""
    turn = np.arctan2(p[:, 0], p[:, 2]) / (2.0 * np.pi) + 0.5
    r = np.sqrt(p[:, 0] ** 2 + p[:, 2] ** 2)
    sector = np.floor(turn * 60.0).astype(np.int64)
    plate = _hash(sector, np.floor(r / 11.0).astype(np.int64), (n[:, 1] > 0.0).astype(np.int64), np.full(len(p), 5))
    joint = np.abs((turn * 60.0) % 1.0 - 0.5) > 0.485
    return np.clip(0.30 * (plate < 0.35) + 0.45 * joint + 0.15 * (plate > 0.8), 0.0, 0.6)


def markings(trims: Trims, lights: Lights) -> tuple[tuple[str, Marking], ...]:
    """What the station's maps bake."""
    out: list[tuple[str, Marking]] = []

    def paint(key: str, color: Vec3, cover: Cover) -> None:
        out.append((key, Marking.paint(key, color, cover, placed=True)))

    for k, side in enumerate(SIDE):
        slab, fit = f"slab_{side}", f"fit_{side}"
        on_field = _back(k, field)
        for key in (slab, fit):
            paint(key, trims.blue, on_field)
            paint(key, trims.teal, lambda p, n, f=on_field: f(p, n) * _patches(p, 21, 95.0, 0.42))
            paint(key, trims.violet, lambda p, n, f=on_field: 0.9 * f(p, n) * _patches(p, 57, 80.0, 0.36))
            paint(key, trims.dark, lambda p, n, f=on_field, k=k: 0.42 * f(p, n) * (_plates(p @ source.turn(k), (24.0, 34.0), 71) < 0.22))
        paint(slab, trims.dark, _back(k, square))
        paint(slab, trims.pale, _back(k, dashes))
        paint(slab, trims.pale, _back(k, hoops))
        for key in (slab, fit):
            paint(key, trims.dirt, grime)
            paint(key, trims.dark, _back(k, machinery_dark))
        out.append((slab, Marking.glow(slab, *lights.red, _back(k, lambda p, n: light.red(p, n) * lit_plates(p, n)))))
        out.append((fit, Marking.glow(fit, *lights.red, _back(k, light.red))))
        out.append((slab, Marking.glow(slab, *lights.neck, _back(k, neck))))
        paint(f"link_{side}", trims.dirt, grime)
    for key in ("ring", "crown", "core", "mast"):
        paint(key, trims.dirt, ring_plates)
        paint(key, trims.dirt, lambda p, n: 0.7 * grime(p, n))
    return tuple(out)


# --- the lights a pilot steers by --------------------------------------------------------------------------------------------------
def points_on(nav_light: Callable[..., cp.Hardpoint], beacon: Callable[..., list[cp.Hardpoint]]) -> Callable[[str], list[cp.Hardpoint]]:
    """The navigation lights a module carries: red at a blade's tips, white on its corners, studs and masts, red on the docking ports and under
    the aerial, and the beacon over the mast."""

    def points(key: str) -> list[cp.Hardpoint]:
        if key.startswith("slab_"):
            side = key.removeprefix("slab_")
            turn = source.turn(SIDE.index(side))
            at = [("corner", (250.5, 0.0, -792.8), (1.0, 0.0, -0.1), False), ("shoulder", (214.5, 0.0, -888.6), (0.75, 0.0, -0.66), False), ("tip", (137.4, 0.0, -995.0), (0.0, 0.0, -1.0), True),
                  *((f"stud{i}", (x + 5.5, 0.0, -o - 1.6), (0.97, 0.0, 0.26), bool(i)) for i, (x, o) in enumerate(blade.STUDS))]
            out = [nav_light(f"{side}_{name}_{'p' if s < 0.0 else 's'}", turn @ (np.array(p) * (s, 1.0, 1.0)), turn @ (np.array(w) * (s, 1.0, 1.0)), is_red, 7.0 if name == "tip" else 5.0)
                   for name, p, w, is_red in at for s in (-1.0, 1.0)]
            masts = [((s * x, blade.MAST_TOP_Y, -o), i) for i, (x, o) in enumerate(blade.MASTS) for s in (-1.0, 1.0)]
            return [*out, *guns.points(SIDE.index(side), side), *(nav_light(f"{side}_mast{i}_{'p' if p[0] < 0.0 else 's'}", turn @ np.array(p), (0.0, 1.0, 0.0), i == 0, 3.5) for p, i in masts)]
        if key == "ring":
            way = np.array([0.0, 0.0, -1.0])
            return [nav_light(f"port{i}_{'low' if y < 0.0 else 'top'}", source.turn(k) @ np.array([0.0, y, -hub.PORT_OUT[1] + 2.0]), source.turn(k) @ way * 0.4 + np.array([0.0, np.sign(y), 0.0]), y < 0.0, 3.5) for i, k in enumerate(hub.HALF) for y in (-11.0, 11.0)]
        if key == "mast":
            return beacon("beacon", (0.0, 132.7, 0.0), (0.0, 1.0, 0.0))
        if key == "aerial":
            return [nav_light("aerial", (0.0, -152.1, 0.0), (0.0, -1.0, 0.0), True)]
        return []

    return points


__all__ = ["FIELDS", "Lights", "Trims", "field", "markings", "points_on"]
