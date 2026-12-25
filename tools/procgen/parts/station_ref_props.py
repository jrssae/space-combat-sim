"""The atlas and mesh helpers the reference station's near-only props share (``station_ref_cobra``, ``station_ref_docking``): flat
paints side by side on a swatch cell, the atlas's maps from its cells stacked down it, a box's faces, and the names the game finds
the doors' leaves by.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from ..core.color import linear_to_srgb
from ..styles import _hash01
from ..styles.earth_alliance_station import BAY_STRENGTH

ATLAS_W = 1024  # the props' atlas is this wide
PX_PER_M = 32.0  # 3.1 cm a texel, which the normal map's slopes are taken at
SWATCH_COLUMNS = 16  # the swatch cell: flat paints side by side, 64 texels each
EMISSIVE_STRENGTH = BAY_STRENGTH


@dataclass(frozen=True)
class Swatch:
    """One flat paint on the swatch cell: linear albedo, roughness, metal, and its glow as a share of the atlas's strength."""

    albedo: tuple[float, float, float]
    rough: float
    metal: float
    glow: tuple[float, float, float] = (0.0, 0.0, 0.0)


def swatch_cell(paints: list[Swatch], rows: int) -> dict[str, np.ndarray]:
    """Flat paints side by side, each a column with a faint plate pattern."""
    cols, rws = np.meshgrid(np.arange(ATLAS_W), np.arange(rows))
    width = ATLAS_W // SWATCH_COLUMNS
    k = np.minimum(cols // width, len(paints) - 1)
    plate = _hash01(cols // 16, rws // 16, np.full(cols.shape, 31, dtype=np.int64))
    albedo = np.array([p.albedo for p in paints])[k] * (1.0 - 0.06 * plate)[..., None]
    rough = np.array([p.rough for p in paints])[k] + 0.05 * (plate - 0.5)
    metal = np.array([p.metal for p in paints])[k]
    glow = np.array([p.glow for p in paints])[k]
    seam = (np.mod(cols, 16) < 1) | (np.mod(rws, 16) < 1)
    return {"albedo": albedo, "height": np.where(seam, -0.05, 0.0), "rough": rough, "metal": metal, "ao": np.where(seam, 0.7, 1.0),
            "glow": glow}


def atlas_maps(cells: list[dict[str, np.ndarray]]) -> dict[str, np.ndarray]:
    """The atlas's four maps as 8-bit arrays from its cells stacked down it (albedo and emissive sRGB, ORM and the normal map
    linear). A cell's glow is a colour, as a share of the atlas's strength."""
    stack = {key: np.concatenate([c[key] for c in cells], axis=0) for key in ("albedo", "height", "rough", "metal", "ao", "glow")}
    texel = 1.0 / PX_PER_M
    h = stack["height"]
    dhdu = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) / (2.0 * texel)
    dhdv = (np.roll(h, -1, axis=0) - np.roll(h, 1, axis=0)) / (2.0 * texel)
    n = np.stack([-dhdu, dhdv, np.ones_like(h)], axis=-1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    orm = np.stack([stack["ao"], np.clip(stack["rough"], 0.0, 1.0), np.clip(stack["metal"], 0.0, 1.0)], axis=-1)
    return {"albedo": _srgb8(stack["albedo"]), "normal": _to8(n * 0.5 + 0.5), "orm": _to8(orm), "emissive": _srgb8(stack["glow"])}


def _to8(a: np.ndarray) -> np.ndarray:
    return np.clip(np.rint(a * 255.0), 0, 255).astype(np.uint8)


def _srgb8(linear: np.ndarray) -> np.ndarray:
    return _to8(np.clip(linear_to_srgb(np.clip(linear, 0.0, 1.0)), 0.0, 1.0))


def add_box(lo: np.ndarray, hi: np.ndarray, uv_of, verts: list, faces: list, uvs: list) -> None:
    """A box's six faces, outward, each corner's UV from ``uv_of(axis, side, corner)``."""
    for axis in range(3):
        a, b = [i for i in range(3) if i != axis]
        for side in (0, 1):
            w = hi[axis] if side else lo[axis]
            quad = []
            for ca, cb in ((0, 0), (1, 0), (1, 1), (0, 1)):
                p = np.zeros(3)
                p[axis], p[a], p[b] = w, (hi[a] if ca else lo[a]), (hi[b] if cb else lo[b])
                quad.append(p)
            normal = np.zeros(3)
            normal[axis] = 1.0 if side else -1.0
            uq = [uv_of(axis, side, q) for q in quad]
            if np.dot(np.cross(quad[1] - quad[0], quad[2] - quad[0]), normal) < 0.0:
                quad, uq = quad[::-1], uq[::-1]
            base = len(verts)
            verts += list(quad)
            faces += [[base, base + 1, base + 2], [base, base + 2, base + 3]]
            uvs += [[uq[0], uq[1], uq[2]], [uq[0], uq[2], uq[3]]]


def door_leaf_kind(number: int, side: float) -> str:
    """The prop kind of a Cobra door's leaf: door ``number`` from the bow, ``side`` +1 or -1 across its arm."""
    return f"door_leaf_{number}_{'r' if side > 0 else 'l'}"


def airlock_leaf_kind(upper: bool) -> str:
    """The prop kind of the main docking bay's inner doors' leaf, which the game's ``AirlockLeaves`` finds it by."""
    return f"airlock_leaf_{'upper' if upper else 'lower'}"


__all__ = ["ATLAS_W", "EMISSIVE_STRENGTH", "SWATCH_COLUMNS", "Swatch", "add_box", "airlock_leaf_kind", "atlas_maps", "door_leaf_kind",
           "swatch_cell"]
