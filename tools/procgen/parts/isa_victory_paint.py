"""What the Victory wears over its bare metal (docs/assets-capital/ships/isa_victory.md): soft clouds, faint joints
round the hulls and on the wings, a few rust smudges round the forward pod and the neck, the lit windows and the dim light in the wings'
leading edges. All of it is drawn here as distances on the hull; nothing is copied from a picture. The contrast is low throughout.

The windows are the source model's own, place and size (``source.drawn``): thin panes laid on the skin, with a faint light round them.
"""

from __future__ import annotations

import functools
from collections.abc import Callable
from dataclasses import dataclass

import numpy as np

from ..core.portable_math import hypot
from ..core.textures import Marking
from ..styles import _hash01
from . import isa_victory_bay as bay
from . import isa_victory_source as source
from .centauri_primus_marks import _hit
from .minbari_sharlin_paint import _step, blotches, noise

Cover = Callable[[np.ndarray, np.ndarray], np.ndarray]

# --- the base paint by part ---------------------------------------------------------------------------------------------------------
BASE = {"wing": "wing", "pod_outer": "wing", "pod_core": "steel", "neck_rail": "steel", "band": "steel", "barrel": "gun", "tube": "steel", "rod": "steel", "plate": "steel", "trough": "steel", "stern_plate": "steel", "bridge": "panel",
        "small": "panel", "tip_part": "panel", "pod_inner": "panel", "pod_fin": "panel", "dome": "panel", "housing": "panel", "belly": "panel"}  # fmt: skip
ENGINE_Z = {"top": 2491.6, "low": 2364.6}
BRIDGE_LAMP_M, BRIDGE_LAMP_FACES = 6.0, 40  # the bridge ring's lights are its shells smaller than this, with fewer faces: plain blocks


def roles_of(name: str, soup: np.ndarray) -> np.ndarray:
    """The paint role of each face of a shell: its part's, the hangar, the drives' flat faces, the barrels' bores
    and the bridge's ring of lights apart."""
    out = np.full(len(soup), BASE.get(name, "hull"), dtype=object)
    if name in ("blade", "neck", "door", "door_frame"):
        hangar = bay.roles_of(name, soup)
        out[hangar != None] = hangar[hangar != None]  # noqa: E711
    p = soup[..., :3]
    c, n = p.mean(axis=1), soup[..., 3:].mean(axis=1)
    if name in ("pod_outer", "tip_part"):
        aft = np.where(c[:, 1] > 0.0, ENGINE_Z["top"], ENGINE_Z["low"])
        out[(n[:, 2] > 0.95) & (np.abs(c[:, 2] - aft) < 4.0)] = "nozzle_throat"
    elif name in ("barrel", "tube"):
        lo, hi = p.min(axis=(0, 1)), p.max(axis=(0, 1))
        off = c - 0.5 * (lo + hi)
        inward = off[:, 0] * n[:, 0] + off[:, 1] * n[:, 1] < 0.0
        out[(inward & (c[:, 2] < lo[2] + 0.35 * (hi[2] - lo[2])) & (np.abs(n[:, 2]) < 0.5)) | ((n[:, 2] < -0.9) & (c[:, 2] > lo[2] + 4.0) & (hypot(off[:, 0], off[:, 1]) < 5.0))] = "bore"
    elif name == "bridge" and len(soup) < BRIDGE_LAMP_FACES and np.ptp(p.reshape(-1, 3), axis=0).max() < BRIDGE_LAMP_M and c[:, 1].max() < 0.0:
        out[:] = "window_dim"
    return out


# --- the windows ----------------------------------------------------------------------------------------------------------------------
SHINES = (("window", 0.45), ("window_dim", 0.35), ("window_faint", 0.20))  # the role a window's pane wears, and how many of them do
PANE_OFF_M, PANE_FROM_M, PANE_NEAR_M = 0.12, 4.0, 14.0
PANE_BEND_M = 0.9  # a pane whose place on the skin is less flat than this is left out
TWIN_M = 4.0  # a window has a twin on the other side when one stands this near its mirrored place


def _mirrored(panes: np.ndarray, ways: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The windows with a twin for each that one side of the model lacks (35 on the upper wing)."""
    turn = np.array([-1.0, 1.0, 1.0])
    middle = panes.mean(axis=1)
    alone = np.array([(((middle - m * turn) ** 2).sum(axis=1).min() > TWIN_M**2) and abs(m[0]) > 2.0 for m in middle])
    return np.concatenate([panes, panes[alone][:, ::-1] * turn]), np.concatenate([ways, ways[alone] * turn])


@functools.lru_cache(maxsize=1)
def _laid() -> dict[str, tuple[np.ndarray, np.ndarray]]:
    """The windows' faces by module, (n, 3, 6), and each face's place in :data:`SHINES`. A pane lies flat just over the highest place of the
    thinned skin under it."""
    from . import isa_victory_hull as hull  # noqa: PLC0415

    panes, ways = _mirrored(*source.drawn()[1:])
    keys = [k for k in hull.regions()]
    tris = [np.concatenate([s for _, s in r.shells])[..., :3] for r in hull.regions().values()]
    owner = np.repeat(np.arange(len(keys)), [len(t) for t in tris])
    skin = np.concatenate(tris)
    lo, hi = skin.min(axis=1), skin.max(axis=1)
    edges = np.cumsum([share for _, share in SHINES])
    out: dict[str, list[tuple[np.ndarray, int]]] = {}
    for k, (pane, way) in enumerate(zip(panes, ways, strict=True)):
        middle = pane.mean(axis=0)
        near = np.flatnonzero(((lo < middle + PANE_NEAR_M) & (hi > middle - PANE_NEAR_M)).all(axis=1))
        spots = np.concatenate([pane, 0.5 * (pane + np.roll(pane, 1, axis=0)), middle[None]])
        far = _hit(skin[near], spots + PANE_FROM_M * way, np.tile(-way, (len(spots), 1)))
        if not np.isfinite(far).all() or np.ptp(far) > PANE_BEND_M or far.min() > 2.0 * PANE_FROM_M:
            continue
        at = pane + (PANE_FROM_M - far.min() + PANE_OFF_M) * way
        faces = np.stack([at[[0, 1, 2]], at[[0, 2, 3]]])
        if np.cross(faces[0, 1] - faces[0, 0], faces[0, 2] - faces[0, 0]) @ way < 0.0:
            faces = faces[:, ::-1]
        under = near[np.argmin(np.abs(((skin[near].mean(axis=1) - middle) * way).sum(axis=1)) + np.linalg.norm(np.maximum(np.maximum(lo[near] - middle, middle - hi[near]), 0.0), axis=1))]
        bright = float(_hash01(np.array([k]), np.array([19]))[0])
        out.setdefault(keys[owner[under]].replace(hull.FITTINGS, ""), []).append((np.concatenate([faces, np.broadcast_to(way, faces.shape)], axis=2), min(int(np.searchsorted(edges, bright, side="right")), len(SHINES) - 1)))
    return {k: (np.concatenate([f for f, _ in v]), np.repeat([s for _, s in v], 2)) for k, v in out.items()}


def panes() -> dict[str, tuple[np.ndarray, np.ndarray]]:
    """The windows' faces by module, and the paint each wears."""
    names = np.array([name for name, _ in SHINES], dtype=object)
    return {k: (faces, names[shine]) for k, (faces, shine) in _laid().items()}


GLOW_M, GLOW_OFF_M = 3.4, 1.0  # how far a pane's light reaches along its own face, and how far off that face it may still show


def window_glow(key: str) -> Cover:
    """A faint light close round the brighter panes, on the face each stands on."""
    faces, level = _laid()[key]
    corners = np.concatenate([faces[0::2, :, :3], faces[1::2, :, :3]], axis=1)[level[0::2] < len(SHINES) - 1]
    facing = faces[0::2, 0, 3:][level[0::2] < len(SHINES) - 1]
    lo, hi = corners.min(axis=1) - GLOW_M, corners.max(axis=1) + GLOW_M

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        out = np.zeros(len(p))
        order = np.argsort(p[:, 2], kind="stable")
        z = p[order, 2]
        for k, way in enumerate(facing):
            some = order[np.searchsorted(z, lo[k, 2]) : np.searchsorted(z, hi[k, 2])]
            some = some[((p[some] > lo[k]) & (p[some] < hi[k])).all(axis=1)]
            if not len(some):
                continue
            c = corners[k]
            side, up = c[1] - c[0], c[2] - c[1]
            long, high = float(np.linalg.norm(side)), float(np.linalg.norm(up))
            off = p[some] - c[:6].mean(axis=0)
            aside = hypot(np.maximum(np.abs(off @ side) / long - 0.5 * long, 0.0), np.maximum(np.abs(off @ up) / high - 0.5 * high, 0.0))
            light = _step(aside, GLOW_M, 0.0) * _step(np.abs(off @ way), GLOW_OFF_M, 0.5 * GLOW_OFF_M) * ((n[some] @ way) > 0.85)
            out[some] = np.maximum(out[some], light)
        return out

    return cover


# --- the covers -----------------------------------------------------------------------------------------------------------------------
POD_AXIS_Y = -259.0
LOW_WING_DEG, LOW_WING_OFF_M = 32.6, -149.4  # how far a lower wing hangs below level, and where its middle plane lies along its own upward way
OUT_LOW = np.array([np.cos(np.radians(LOW_WING_DEG)), -np.sin(np.radians(LOW_WING_DEG)), 0.0])  # out along the starboard lower wing
OFF_LOW = np.array([np.sin(np.radians(LOW_WING_DEG)), np.cos(np.radians(LOW_WING_DEG)), 0.0])  # and off its upper face


def _folded(p: np.ndarray) -> np.ndarray:
    return np.column_stack([np.abs(p[:, 0]), p[:, 1], p[:, 2]])


def _lines(x: np.ndarray, pitch_m: float, half_m: float) -> np.ndarray:
    """Thin soft lines every ``pitch_m``."""
    return _step(np.abs(x / pitch_m - np.round(x / pitch_m)) * pitch_m, half_m, 0.0)


def rings(pitch_m: float, half_m: float = 1.6) -> Cover:
    """Lines round the hull across the ship, some of them fainter."""

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        cell = np.round(p[:, 2] / pitch_m).astype(np.int64)
        return _lines(p[:, 2], pitch_m, half_m) * (0.35 + 0.65 * _hash01(cell, np.full(len(cell), 41))) * _step(np.abs(n[:, 2]), 0.9, 0.6)

    return cover


def smudges(seed: int) -> Cover:
    """A few streaks round the hull, the way the metal is brushed, gathered in patches."""
    where = blotches(130.0, 0.40, seed + 1)

    def cover(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        turn = np.arctan2(p[:, 1] - POD_AXIS_Y, p[:, 0])
        streak = lambda long, thin, k: noise(np.column_stack([np.cos(turn) * long, np.sin(turn) * long, p[:, 2] / thin]), 1.0, seed + k)  # noqa: E731
        return _step(0.6 * streak(3.2, 7.0, 2) + 0.4 * streak(6.0, 2.4, 3), 0.48, 0.66) * where(p, n)

    return cover


def wing_plates(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """Thin panel lines on a wing: across its span and along it, wide apart."""
    q = _folded(p)
    span = np.where(p[:, 1] > 0.0, p[:, 1], q @ OUT_LOW)
    chord = p[:, 2] - 0.18 * span
    course = np.round(span / 78.0).astype(np.int64)
    return np.maximum(_lines(span, 78.0, 1.3), 0.7 * _lines(chord + 40.0 * (course % 2), 132.0, 1.3)) * _step(np.abs(n[:, 2]), 0.8, 0.5)


@functools.lru_cache(maxsize=1)
def _domes() -> tuple[np.ndarray, np.ndarray]:
    """The boxes round the wings' gun domes, which stand across the channels."""
    shells = [soup[..., :3].reshape(-1, 3) for soup in source.drawn()[0]["dome"]]
    return np.array([s.min(axis=0) for s in shells]), np.array([s.max(axis=0) for s in shells])


def leading_edge(p: np.ndarray, n: np.ndarray) -> np.ndarray:
    """The floor of the channel in a wing's leading edge, dark on the domes."""
    lo, hi = _domes()
    on_dome = ((p[:, None] > lo - 0.5) & (p[:, None] < hi + 0.5)).all(axis=2).any(axis=1)
    q = _folded(p)
    top = p[:, 1] > -40.0
    off = np.where(top, q[:, 0], np.abs(q @ OFF_LOW - LOW_WING_OFF_M))
    return _step(off, 3.4, 2.6) * _step(-n[:, 2], 0.55, 0.8) * (p[:, 2] < 2110.0) * ~on_dome


@dataclass(frozen=True)
class Layer:
    """One coat: a paint by its key in the style's table, how strongly it lies, and where."""

    paint: str
    strength: float
    cover: Cover


def layers(key: str) -> list[Layer]:
    """The coats of a module, the first laid first."""
    name = key.replace("_fittings", "").removesuffix("_r").removesuffix("_l").removesuffix("_top")
    if "_fittings" in key or "_hall" in key:
        return []
    out = [Layer("shade", 0.45, blotches(120.0, 0.42, 5)), Layer("light", 0.25, blotches(75.0, 0.30, 9))]
    if name == "bow":
        return [*out, Layer("rust", 0.75, smudges(8)), Layer("line", 0.45, rings(58.0, 1.1))]
    if name == "neck":
        return [*out, Layer("rust", 0.55, smudges(21)), Layer("line", 0.45, rings(61.0, 1.1))]
    if name == "wing":
        return [*out, Layer("line", 0.5, wing_plates)]
    return [*out, Layer("line", 0.45, rings(66.0, 1.4))]


def on_module(key: str, paints: dict[str, tuple[float, float, float]]) -> list[tuple[str, Marking]]:
    """A module's coats as markings."""

    def laid(layer: Layer) -> Cover:
        return lambda p, n: layer.strength * layer.cover(p, n)

    return [(key, Marking.paint(key, paints[layer.paint], laid(layer), placed=True)) for layer in layers(key)]


__all__ = ["BASE", "SHINES", "Layer", "layers", "leading_edge", "on_module", "panes", "roles_of", "window_glow"]
