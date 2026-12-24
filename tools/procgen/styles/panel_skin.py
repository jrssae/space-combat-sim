"""Plating as the show's Hyperion wears it: sheet metal panels of mixed sizes cut from a regular field, so their long joints line up over the whole hull.
Whole panels differ a little in tone and gloss, a few are clearly darker or lighter, and fine streaks run the length of them. Rows of staggered plates
read as brick and dirt drawn along every joint reads as timber, so there are neither."""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass, replace

import numpy as np

from ..core.plating import value_noise
from ..core.seams import Feature, Plates, Relief, SeamLayout, _cell_hash, _keyed_hash, _smooth
from .patch_skin import PatchTile

Vec3 = Sequence[float]


@dataclass(frozen=True)
class Panels(Feature):
    """Fields of ``cell`` meters (along ``long_axis`` first), each cut up to ``splits`` times into panels no narrower than ``min_m``, about ``aspect`` times
    as long as wide. ``tone`` is the
    +- share of the paint's value a panel wanders by, ``field_tone`` a whole field; ``tiers`` are the shares of the panels that stand out and the factor their paint takes.
    ``sheen`` is the +- roughness and
    ``metal`` the +- metal of a panel. ``inlay`` is the share of panels with a smaller panel let in. ``streak`` is how much the streaks take off, ``streak_m`` their length and
    width; ``mottle`` how much the paint wanders over many panels at once.
    ``flank`` (from, to off the middle and the last station aft, m) is a broad side wall whose cuts all line up, every row at the same stations, its
    panels ``flank_tone`` as far apart in tone and ``flank_sheen`` in roughness and metal, so that a long highlight runs on over the joints;
    the wall may run over several parts."""

    cell: tuple[float, float] = (44.0, 15.0)
    splits: int = 3
    min_m: float = 3.2
    keep: float = 0.3
    aspect: float = 2.4
    tone: float = 0.14
    field_tone: float = 0.14
    tiers: tuple[tuple[float, float], ...] = ((0.07, 0.72), (0.14, 0.84), (0.14, 1.16))
    sheen: float = 0.12
    metal: float = 0.09
    inlay: float = 0.1
    streak: float = 0.22
    streak_m: tuple[float, float] = (26.0, 0.5)
    mottle: float = 0.1
    long_axis: int = 2
    flank: tuple[float, float, float] | None = None
    flank_tone: float = 0.6
    flank_sheen: float = 0.2
    seed: int = 0

    def _paint_all(self, p: np.ndarray, n: np.ndarray, line_m: float, depth_m: float, out: Relief, ok: np.ndarray) -> None:
        cu, cv = self.cell[0] / self.aspect, self.cell[1]  # the grid is laid out with the long axis pressed together, so that its even cuts come out long
        grid = Plates(wrap="sides", cell=(cu, cv), splits=self.splits, min_m=self.min_m, keep=self.keep, long_axis=self.long_axis, seed=self.seed)
        key, u0, u1, v0, v1, u, v = grid.cells(self._uneven(p), n)
        calm = self._on_flank(p, n)
        if calm.any():
            key, u0, u1, v0, v1 = (np.where(calm, new, old) for new, old in zip(self._lattice(u, v, cu, cv), (key, u0, u1, v0, v1), strict=True))
        chart = np.argmax(np.abs(n), axis=1)
        edge = np.minimum(self.aspect * np.minimum(u - u0, u1 - u), np.minimum(v - v0, v1 - v))
        half = 0.5 * line_m * self.width
        # The field's own joints run on over the hull; the cuts inside a field are tighter.
        frame = np.minimum(self.aspect * np.abs(u - cu * np.round(u / cu)), np.abs(v - cv * np.round(v / cv)))
        seam = np.maximum(_smooth(1.0 - frame / half), (0.35 + 0.4 * _keyed_hash(key, self.seed + 23)) * _smooth(1.0 - edge / half))
        inner = edge - (0.7 + 0.9 * _keyed_hash(key, self.seed + 59))
        inlaid = _keyed_hash(key, self.seed + 61) < self.inlay
        seam = np.maximum(seam, 0.4 * inlaid * _smooth(1.0 - np.abs(inner) / half)) * ok
        out.line[:] = np.maximum(out.line, self.dark * seam)
        out.height -= depth_m * self.depth * seam

        shade = 1.0 + self.tone * (_keyed_hash(key, self.seed + 29) + _keyed_hash(key, self.seed + 31) - 1.0)
        field = _cell_hash(np.floor(u / cu).astype(np.int64), np.floor(v / cv).astype(np.int64), chart, self.seed + 83)
        shade *= 1.0 + self.field_tone * (2.0 * field - 1.0)
        u = self.aspect * u
        shade = np.where(calm, 1.0, shade)  # its panels take their tone below, whole
        pick, low = _keyed_hash(key, self.seed + 41), 0.0
        for share, factor in self.tiers:
            shade = np.where((pick >= low) & (pick < low + share), shade * factor, shade)
            low += share
        plain = 1.0 + self.tone * (_keyed_hash(key, self.seed + 29) + _keyed_hash(key, self.seed + 31) - 1.0)
        shade = np.where(calm, 1.0 + self.flank_tone * (shade * plain - 1.0), shade)
        broad = value_noise(np.column_stack([u / 40.0, v / 24.0, 7.0 * chart]), 1.0, self.seed + 73)
        shade *= 1.0 + self.mottle * (2.0 * broad - 1.0)
        fine = value_noise(np.column_stack([u / self.streak_m[0], v / self.streak_m[1], 7.0 * chart]), 1.0, self.seed + 47)
        place = value_noise(np.column_stack([u / 45.0, v / 14.0, 7.0 * chart]), 1.0, self.seed + 48)
        shade *= 1.0 - self.streak * np.clip((fine - 0.5) / 0.4, 0.0, 1.0) * np.clip((place - 0.35) / 0.4, 0.0, 1.0)
        out.tint *= np.where(ok, shade, 1.0)
        apart = np.where(calm, self.flank_sheen, 1.0) * ok
        out.rough += self.sheen * (2.0 * _keyed_hash(key, self.seed + 43) - 1.0) * apart
        out.metal += self.metal * (2.0 * _keyed_hash(key, self.seed + 89) - 1.0) * apart

    def _on_flank(self, p: np.ndarray, n: np.ndarray) -> np.ndarray:
        if self.flank is None:
            return np.zeros(len(p), dtype=bool)
        near, far, aft = self.flank
        return (np.argmax(np.abs(n), axis=1) == 0) & (np.abs(p[:, 0]) > near) & (np.abs(p[:, 0]) < far) & (p[:, 2] < aft)

    def _lattice(self, u: np.ndarray, v: np.ndarray, cu: float, cv: float) -> tuple[np.ndarray, ...]:
        """The flank's panels: every field cut in two rows and two or three columns at places the whole row and the whole column share; some panels
        are both rows tall. The same on every part, so the joints run on from one to the next."""
        iu, iv, one = np.floor(u / cu).astype(np.int64), np.floor(v / cv).astype(np.int64), np.zeros(len(u), dtype=np.int64)
        u0, v0 = iu * cu, iv * cv
        first = cu * (0.24 + 0.16 * _cell_hash(iu, one, one, 5))
        second = np.where(_cell_hash(iu, one, one, 7) < 0.5, cu, cu * (0.62 + 0.14 * _cell_hash(iu, one, one, 11)))
        middle = cv * (0.36 + 0.28 * _cell_hash(iv, one, one, 13))
        part = (u - u0 >= first).astype(np.int64) + (u - u0 >= second)
        whole = _cell_hash(iu, iv, part, 17) < 0.3
        upper = (v - v0 >= middle) & ~whole
        lo, hi = np.choose(part, [one, first, second]), np.choose(part, [first, second, np.full_like(first, cu)])
        key = (_cell_hash(3 * iu + part, 2 * iv + upper, one, 19) * 0xFFFFFF).astype(np.int64)
        return key, u0 + lo, u0 + hi, v0 + np.where(upper, middle, 0.0), v0 + np.where(whole | upper, cv, middle)

    def _uneven(self, p: np.ndarray) -> np.ndarray:
        """The points pushed a little along each axis, so the field's rows and columns are not all one size."""
        out = np.empty_like(p)
        for axis in range(3):
            pitch = self.cell[0] if axis == self.long_axis else self.cell[1]
            wave = 2.0 * np.pi / (3.4 * pitch)
            out[:, axis] = p[:, axis] + 0.28 / wave * np.sin(wave * p[:, axis])
            if axis == self.long_axis:
                out[:, axis] /= self.aspect
        return out


@dataclass(frozen=True)
class PanelSkin:
    """A hull in :class:`Panels` with a few low hatches standing proud, over a near tile ``tile_m`` across. A part taller than it is long wears its
    panels and streaks upright. Fittings are a few large sheets. The panels are drawn in the low texture set too: without them the hull is bare."""

    panels: Panels = Panels()
    tile: PatchTile = PatchTile()
    tile_m: float = 16.0
    hatches: float = 0.025
    name: str = "sheet_panels"

    def hull_layout(self, lo: Vec3, hi: Vec3, seed: int) -> SeamLayout:
        size = [b - a for a, b in zip(lo, hi, strict=True)]
        flank = self.panels.flank
        if flank is not None and hi[0] > flank[0] and hi[2] < flank[2]:
            seed = 0  # the wall's parts wear one plating between them
        axis = 1 if size[1] > 1.2 * max(size[0], size[2]) else 2
        proud = Plates(level=3, wrap="sides", long_axis=axis, cell=(8.5, 3.75), splits=1, min_m=0.8, scatter=self.hatches, inset_m=0.5, tone=0.1, dark=0.6, depth=0.6, seed=seed + 97)
        return SeamLayout.of([replace(self.panels, level=1, long_axis=axis, seed=seed), proud])

    def fitting_layout(self, lo: Vec3, hi: Vec3, seed: int) -> SeamLayout:
        plain = replace(self.panels, level=1, splits=1, tiers=(), inlay=0.0, streak=0.0, seed=seed)
        return SeamLayout.of([plain])

    def detail_tile(self, px: int, seed: int) -> dict[str, np.ndarray] | None:
        return self.tile.maps(px, self.tile_m, seed)


__all__ = ["PanelSkin", "Panels"]
