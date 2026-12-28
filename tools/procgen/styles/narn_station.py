"""What the Narn stations share: one palette, one plating and one kind of light, so the Jadul and the Jastat read as built by the same hands
as the G'Quan (``styles/narn_gquan.py``). A station's own style calls :func:`narn_station` with the fields of color only it wears, and hangs
its lights with :func:`nav_light` and :func:`beacon`; :func:`window_panes` lays rows of windows on any flat or bent face.

The colors are read from the show's stills in the untracked ``references/`` (nothing of them is copied) and given as the paint, not as the
light a still shows.
"""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from dataclasses import dataclass

import numpy as np

from ..core.geometry import Material
from ..core.seams import SeamLayout, _keyed_hash
from ..parts import capital_fittings as fittings
from ..parts.capital import Hardpoint
from . import Style
from .capital import CapitalStyle
from .centauri import _lin
from .ea_omega import EDGE_BAND, MOTTLE
from .patch_skin import Patches, PatchSkin, PatchTile

Vec3 = tuple[float, float, float]

STONE, PALE, STEEL, BLACK = 0x837E7E, 0xB4B8C0, 0x72777F, 0x17171B  # bare plating, its light panels, machinery, trenches
WINDOW, BEACON, NAV_RED, NAV_WHITE = 0xFFE6B0, 0xFF3A22, 0xFF2412, 0xF2F6FF
STAR: Vec3 = (0.93, 1.0, 1.16)  # what the warm key star asks of a paint to read neutral
ROUGHNESS, METALLIC, BLACKENED = 0.90, 0.50, 0.92  # the G'Quan's: half metal, so the reds and blacks stay deep
WEAR = (0.16, 0.12, 0.08)  # edge wear, streaks, grime
BAND_M, BAND_SHADE = 2.0, 0.6  # the dark band along the edges: its width and what it leaves of the paint
COAT = {"share": 0.0, "roughness": 0.8}  # no clear coat: it makes the plates read as plastic

WINDOW_LIGHT, WINDOW_GLOW = 2.2, 0.09  # a window's strength, and the soft light round it as a share of that
NAV_RADIUS_M, BEACON_RADIUS_M, BEACON_CORE_M = 5.0, 16.0, 4.5


@dataclass(frozen=True)
class StationSkin(PatchSkin):
    """The G'Quan's plating with its big plates grown to a hull of kilometers."""

    plate_scale: float = 2.2

    def hull_layout(self, lo, hi, seed: int) -> SeamLayout:  # noqa: ANN001 - the Skin protocol's corners
        return SeamLayout.of(self._layers(self.plate_scale, seed))


SKIN = StationSkin(tone=0.13, patches=(Patches((24.0, 13.0), 0.18, ((0.5, 0.16), (0.3, 0.30))), Patches((9.0, 5.0), 0.14, ((0.6, 0.14), (0.3, 0.26)))), proud=0.10, scratches=0.0, sheen=0.05,
                   tile_m=16.0, tile=PatchTile(plates=((0.28, 0.88), (0.13, 0.76)), plate_m=(0.35, 2.2), chip_dark=0.6, target_mean=0.86))  # fmt: skip


def paint(color: int | Vec3, share: float = 1.0) -> Vec3:
    """A paint (sRGB hex, or linear) as the maps bake it: ``share`` of its light, set against the star's warmth and brightened by what the
    near tile darkens it."""
    rgb = _lin(color) if isinstance(color, int) else color
    return tuple(min(1.0, share * c * s / SKIN.tile.mean()) for c, s in zip(rgb, STAR, strict=True))  # type: ignore[return-value]


def narn_station(name: str, prefix: str, fields: Mapping[str, int | Vec3], extra: Mapping[str, Material] | None = None) -> CapitalStyle:
    """A Narn station's style: the shared plating and lights, and its own painted ``fields`` by role (``extra`` for materials that are no
    plain paint). A field may replace a shared role."""

    def coat(role: str, color: int | Vec3, share: float = 1.0, rough: float = ROUGHNESS, metal: float = METALLIC) -> Material:
        return Material(f"{prefix}_{role}", paint(color, share), paneled=True, metallic=metal, roughness=rough)

    def lamp(role: str, color: int, strength: float) -> Material:
        return Material(f"{prefix}_{role}", tuple(0.3 * c for c in _lin(color)), emissive=_lin(color), emissive_strength=strength, roughness=0.6)

    materials = {
        "hull": coat("hull", STONE), "hull_panel": coat("hull_panel", PALE, 0.8), "hull_dark": coat("hull_dark", STONE, 0.35, metal=BLACKENED), "trench": coat("trench", BLACK, metal=BLACKENED),
        "pale": coat("pale", PALE), "steel": coat("steel", STEEL, 1.6, 0.42, 0.85), "machine": coat("machine", STEEL, 0.35, 0.55, BLACKENED),
        "stripe": coat("stripe", 0x552826), "hazard": coat("hazard", 0x8C7A5C), "hazard_dark": coat("hazard_dark", 0x2C2A24),
        "barrel": coat("barrel", STEEL, rough=0.5, metal=0.6), "rcs": coat("rcs", STEEL, 0.6), "lens": lamp("lens", 0xC03A14, 0.35), "window": lamp("window", WINDOW, WINDOW_LIGHT),
        "canopy_glass": Material(f"{prefix}_canopy", (0.006, 0.007, 0.009)), "canopy_frame": coat("canopy_frame", STONE, 0.2),
        **{role: Material(f"{prefix}_{role}", _lin(0x030303), metallic=0.6, roughness=0.9) for role in ("nozzle", "nozzle_throat", "bore", "interior")},
        **{role: coat(role, color) for role, color in fields.items()}, **(extra or {}),
    }  # fmt: skip
    wear, streaks, grime = WEAR
    banded = tuple(dict.fromkeys(materials[role].name for role in ("hull", "hull_panel", "pale", *fields)))
    style = Style(
        name=name,
        materials=materials,
        panel_size_m=0.5,
        panel_line_width_m=0.035,
        panel_tint_jitter=0.05,
        edge_wear=wear,
        streaks=streaks,
        grime=grime,
        extra={"bare_metal": 0.05, "smudge": 0.08, "smudge_scale_m": 0.6, "speckle": 0.0, "streak_length_m": 0.35, "clean_edges": 1.0, **MOTTLE, "mottle": 0.14,
               "crease_band_m": BAND_M, "crease_band_shade": BAND_SHADE, "crease_band_rough": 0.08, "crease_band_in_shader": True, "crease_band_fill_m": 0.6, "crease_band_face_m": 1.0e6,
               "crease_band_fill_materials": banded},
    )  # fmt: skip
    return CapitalStyle(name, style, SKIN, {"edge_band": {**EDGE_BAND, "shade": BAND_SHADE, "rough": 0.08}, "coat": dict(COAT)})


# --- the lights --------------------------------------------------------------------------------------------------------------------
def nav_light(name: str, at: Sequence[float], along: Sequence[float], red: bool, radius_m: float = NAV_RADIUS_M) -> Hardpoint:
    """A steady red or white navigation light on the hull at ``at``, which faces ``along`` there."""
    return fittings.tip_light(name, at, along, _lin(NAV_RED if red else NAV_WHITE), radius_m, 0.5 * radius_m)


def beacon(name: str, at: Sequence[float], along: Sequence[float]) -> list[Hardpoint]:
    """The red beacon on a station's highest point: a wide light and its hot middle, blinking slowly together."""
    return [fittings.tip_light(name, at, along, tuple(0.8 * c for c in _lin(BEACON)), BEACON_RADIUS_M, 3.0, blink=True),
            fittings.tip_light(f"{name}_core", at, along, _lin(0xFFB0A0), BEACON_CORE_M, 3.0, blink=True)]  # fmt: skip


def window_panes(starts: np.ndarray, rights: np.ndarray, up: Sequence[float], length_m: float, pitch_m: float, size_m: tuple[float, float], rows_m: Sequence[float],
                 grouped: float, burning: float, seed: int, off_m: float = 0.25, group: int = 5) -> np.ndarray:  # fmt: skip
    """Rows of lit windows as thin panes over flat faces, real faces so that they stay sharp where a texel is as big as a window is high.
    Each face begins at a corner of ``starts`` and runs ``length_m`` along its ``rights``, with its rows at ``rows_m`` along ``up``. Of every
    ``group`` windows a share ``grouped`` burns, and in those a share ``burning``: clusters with dark gaps between them. Gives triangles
    ``(k, 3, 6)``, place and normal; a face looks along right x up."""
    up_v = np.asarray(up, dtype=float) / np.linalg.norm(up)
    out = [np.zeros((0, 3, 6))]
    count = int((length_m - size_m[0]) // pitch_m) + 1
    first = 0.5 * (length_m - (count - 1) * pitch_m)
    for face, (start, right) in enumerate(zip(np.atleast_2d(starts), np.atleast_2d(rights), strict=True)):
        right = right / np.linalg.norm(right)
        n = np.cross(right, up_v)
        n /= np.linalg.norm(n)
        for row, height in enumerate(rows_m):
            cell = np.arange(count)
            key = (seed * 1_000_003 + face * 7919 + row * 104729 + cell).astype(np.int64)
            block = (seed * 1_000_003 + face * 7919 + row * 104729 + cell // group).astype(np.int64)
            lit = (_keyed_hash(block, seed + 11) < grouped) & (_keyed_hash(key, seed + 13) < burning)
            middle = start + right * (first + pitch_m * cell[lit])[:, None] + up_v * height + n * off_m
            w, h = 0.5 * size_m[0] * right, 0.5 * size_m[1] * up_v
            quad = np.stack([middle - w - h, middle + w - h, middle + w + h, middle - w + h], axis=1)
            for corners in ((0, 1, 2), (0, 2, 3)):
                tri = quad[:, corners]
                out.append(np.concatenate([tri, np.broadcast_to(n, tri.shape)], axis=2))
    return np.concatenate(out)


__all__ = ["BEACON", "BLACK", "NAV_RED", "NAV_WHITE", "PALE", "SKIN", "STEEL", "STONE", "StationSkin", "WINDOW", "WINDOW_GLOW", "WINDOW_LIGHT", "beacon", "narn_station", "nav_light", "paint", "window_panes"]
