"""What the exile ship wears, on the modules of ``parts/varn_exile_hull.py``: each shell's material by what it is, and the lights and
soot laid over the plating, in the manner of the show's ship (nothing of its stills is copied; every pattern is drawn here):

* a long row of small mint windows along each flank of the long hulls, and the same light in the slots of the bridge heads;
* a dim mint light in the eight drive cages, strongest on the ball in the middle of each;
* soft soot over the hulls and tanks.

Every place is read off the shells' boxes and mirrored, so port wears what starboard does.
"""

from __future__ import annotations

import functools
from collections.abc import Callable, Sequence
from dataclasses import dataclass

import numpy as np

from ..core.markings import Marking, Vec3
from . import varn_exile_source as source
from .centauri_primus_marks import _noise

Cover = Callable[[np.ndarray, np.ndarray], np.ndarray]
ROLE_OF = {
    "hull": "hull", "tank": "tank", "small_tank": "small_tank", "blister": "pale", "bridge_head": "pale", "fitting": "steel",
    "hood": "hood", "barrel": "barrel", "gun_housing": "barrel", "light_barrel": "barrel", "drive_cage": "nozzle_rim", "drive_rod": "nozzle",
    "drive_ball": "nozzle_throat",
}  # fmt: skip
NEAR_M = 0.6  # a point this near a shell's box is on it
# A window: how long and how high it is, from one to the next, and how far the row stays from the ends of the flat flank (m).
DASH_M, DASH_PITCH_M, ROW_END_M = (11.0, 4.2), 18.0, 14.0
SOFT_M = 0.35
DARK_WINDOWS = 0.06  # the share of the windows with no light
SLOT_DEEP_M, SLOT_HALF_M = 13.0, 4.2  # the lit slot in a bridge head's front: how deep it runs, half its height


def role(entry: dict, soup: np.ndarray) -> np.ndarray:
    """Every face of a shell wears one material."""
    return np.full(len(soup), ROLE_OF[entry["kind"]], dtype=object)


@functools.lru_cache(maxsize=64)
def _boxes(module: str, kind: str) -> np.ndarray:
    """The boxes of a module's starboard shells of one kind, (n, 2, 3)."""
    own = [soup[..., :3].reshape(-1, 3) for e, soup in source.shells() if (e["module"], e["kind"]) == (module, kind)]
    return np.array([[p.min(axis=0), p.max(axis=0)] for p in own]).reshape(-1, 2, 3)


def _starboard(p: np.ndarray, n: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Points and normals turned to the starboard side."""
    side = np.where(p[:, :1] < 0.0, -1.0, 1.0)
    return np.column_stack([p[:, :1] * side, p[:, 1:]]), np.column_stack([n[:, :1] * side, n[:, 1:]])


def _inside(p: np.ndarray, box: np.ndarray, more: float = NEAR_M) -> np.ndarray:
    return np.all((p > box[0] - more) & (p < box[1] + more), axis=1)


def _soft(depth_m: np.ndarray) -> np.ndarray:
    return np.clip(0.5 + depth_m / (2.0 * SOFT_M), 0.0, 1.0)


def _fade(x: np.ndarray) -> np.ndarray:
    """e to the power ``x``, the same bits on every machine (``core/portable_math``)."""
    return np.expm1(x) + 1.0


def _hash(k: int) -> float:
    return float(_noise(np.array([[k * 7.0, 3.0, 11.0]]), 1.0, 5)[0])


@functools.lru_cache(maxsize=8)
def flank(module: str) -> tuple[np.ndarray, np.ndarray]:
    """The box of the module's long hull, and where along the ship the flat of its flanks begins and ends."""
    ((_, soup),) = [(e, soup) for e, soup in source.shells() if (e["module"], e["kind"]) == (module, "hull")]
    at = soup[..., :3]
    cross = np.cross(at[:, 1] - at[:, 0], at[:, 2] - at[:, 0])
    area = np.sqrt((cross * cross).sum(axis=1))
    flat = at[(np.abs(cross[:, 0]) > 0.99 * area) & (area > 0.5 * area.max())]
    return _boxes(module, "hull")[0], np.array([flat[..., 2].min(), flat[..., 2].max()])


def window_row(module: str) -> tuple[np.ndarray, float]:
    """Where along the ship the windows of the module's row have their middles, and how high the row lies."""
    box, ends = flank(module)
    count = int((ends[1] - ends[0] - 2.0 * ROW_END_M - DASH_M[0]) / DASH_PITCH_M) + 1
    return 0.5 * (ends[0] + ends[1]) + DASH_PITCH_M * (np.arange(count) - 0.5 * (count - 1)), 0.5 * float(box[0, 1] + box[1, 1])


def window_light(module: str) -> Cover:
    """The window row on both flanks of the module's long hull."""
    box, _ = flank(module)
    along, high = window_row(module)
    lit = np.array([_hash(k + int(along[0])) >= DARK_WINDOWS for k in range(len(along))])

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        p, n = _starboard(p, n)
        k = np.clip(np.rint((p[:, 2] - along[0]) / DASH_PITCH_M), 0, len(along) - 1).astype(int)
        deep = np.minimum(0.5 * DASH_M[0] - np.abs(p[:, 2] - along[k]), 0.5 * DASH_M[1] - np.abs(p[:, 1] - high))
        return _soft(deep) * (_inside(p, box) & (np.abs(n[:, 0]) > 0.9) & lit[k])

    return cover


def slot_light(module: str) -> Cover:
    """The light in the slots of the module's bridge heads: on the slot's back wall and its floor and roof, near the front."""
    heads = _boxes(module, "bridge_head")

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        p, n = _starboard(p, n)
        out = np.zeros(len(p))
        for box in heads:
            middle = 0.5 * (box[0] + box[1])
            deep = p[:, 2] - box[0, 2]
            within = _inside(p, box, 0.1) & (np.abs(p[:, 1] - middle[1]) < SLOT_HALF_M) & (np.abs(p[:, 0] - middle[0]) < 17.5) & (deep < SLOT_DEEP_M)
            back = (n[:, 2] < -0.9) & (deep > 3.2)
            walls = (np.abs(n[:, 2]) < 0.6) & (np.abs(p[:, 0] - middle[0]) < 16.4) & (deep < 9.0) & (np.abs(n[:, 1]) < 0.7)
            out = np.maximum(out, (within & (back | walls)).astype(float))
        return out

    return cover


def _drive(module: str) -> tuple[np.ndarray, float]:
    """The middle of the module's drive ball and its radius."""
    (box,) = _boxes(module, "drive_ball")
    return 0.5 * (box[0] + box[1]), 0.5 * float(box[1, 0] - box[0, 0])


def ball_light(module: str) -> Cover:
    """The ball in the drive's cage, hottest at its after end."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        middle, radius = _drive(module)
        q = _starboard(p, n)[0] - middle
        return ((q * q).sum(axis=1) < (radius + NEAR_M) ** 2) * (0.35 + 0.65 * np.clip(0.5 + 0.6 * q[:, 2] / radius, 0.0, 1.0))

    return cover


def cage_light(module: str) -> Cover:
    """The ball's shine on the cage round it and on the end of the hull behind it, gone within two of its widths."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        middle, radius = _drive(module)
        p, n = _starboard(p, n)
        q = p - middle
        far = np.sqrt((q * q).sum(axis=1))
        facing = np.clip(-(q * n).sum(axis=1) / np.maximum(far, 1e-6), 0.0, 1.0)
        return (far > radius + NEAR_M) * facing * _fade(-np.maximum(far - radius, 0.0) / (1.4 * radius)) * (q[:, 2] > -5.0 * radius)

    return cover


def soot(share: float, seed: int = 3) -> Cover:
    """Soft dark blotches, longer along the ship than across it."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        q = _starboard(p, n)[0] * np.array([1.0, 1.0, 0.45])
        field = 0.55 * _noise(q, 34.0, seed) + 0.3 * _noise(q, 12.0, seed + 1) + 0.15 * _noise(q, 4.5, seed + 2)
        return share * np.clip((field - 0.46) / 0.3, 0.0, 1.0)

    return cover


@dataclass(frozen=True)
class Lights:
    """The drives' and the windows' color (linear) and how strong each light is, and the soot's color and share."""

    mint: Vec3
    window_mint: Vec3
    window: float
    slot: float
    ball: float
    cage: float
    soot: Vec3
    soot_share: float


def markings(modules: Sequence[str], lights: Lights) -> tuple[tuple[str, Marking], ...]:
    """Everything laid over the paint, by module and for both sides."""
    out: list[tuple[str, Marking]] = []
    for module in modules:
        own = [(None, 0.0, soot(lights.soot_share))]
        if module.endswith("_r"):
            own += [(lights.window_mint, lights.window, window_light(module)), (lights.mint, lights.ball, ball_light(module)), (lights.mint, lights.cage, cage_light(module))]
        if module.endswith("bridge"):
            own.append((lights.window_mint, lights.slot, slot_light(module)))
        for name in (module, module[:-1] + "l") if module.endswith("_r") else (module,):
            for colour, strength, cover in own:
                out.append((name, Marking.paint(name, lights.soot, cover, placed=True) if colour is None else Marking.glow(name, colour, strength, cover)))
    return tuple(out)


__all__ = ["ROLE_OF", "Lights", "ball_light", "cage_light", "flank", "markings", "role", "slot_light", "soot", "window_light", "window_row"]
