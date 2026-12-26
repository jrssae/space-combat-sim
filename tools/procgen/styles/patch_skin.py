"""The Agamemnon pattern as a capital skin (Q83, Q87; shared since M10-T68, Q98): no panel mosaic and no seam lines, but the paint
wandering in tone over big plates, small darker patches at two or three sizes overlapping on it, a few low plates standing proud and
fine scratches over everything, made in code in the manner of the Agamemnon model's textures (Chris Kuhn's; a style reference only,
nothing taken from them). The Asimov liner (``styles/ea_asimov.py``) and the Omega (``styles/ea_omega.py``) wear it in their own
colours; it is the default skin for every new hull (Q98).
"""

from __future__ import annotations

import math
from dataclasses import dataclass

import numpy as np

from ..core.color import linear_to_srgb
from ..core.portable_math import hypot
from ..core.seams import Feature, PatchPlates, Plates, Relief, SeamLayout, _keyed_hash, _smooth


@dataclass(frozen=True)
class Patches:
    """One size of darker patch: the field its plates are cut from (m), the share painted, and the shades ``(share, darker)``."""

    cell: tuple[float, float]
    scatter: float
    tiers: tuple[tuple[float, float], ...]


@dataclass(frozen=True)
class Scratches(Feature):
    """Fine scratches over the paint: in some of the ``cell_m`` squares one short straight stroke at its own angle, a little lighter
    or darker than the paint (``tone``), ``width_m`` wide."""

    cell_m: float = 2.5
    share: float = 0.25
    tone: float = 0.08
    width_m: float = 0.05
    seed: int = 0

    def _paint_all(self, p: np.ndarray, n: np.ndarray, line_m: float, depth_m: float, out: Relief, ok: np.ndarray) -> None:
        grid = Plates(cell=(self.cell_m, self.cell_m), splits=0, seed=self.seed, symmetric=False)
        key, u0, _, v0, _, u, v = grid.cells(p, n)
        chosen = _keyed_hash(key, self.seed + 11) < self.share
        a = math.pi * _keyed_hash(key, self.seed + 13)
        cu = u0 + self.cell_m * (0.25 + 0.5 * _keyed_hash(key, self.seed + 17))
        cv = v0 + self.cell_m * (0.25 + 0.5 * _keyed_hash(key, self.seed + 19))
        half = 0.5 * self.cell_m * (0.3 + 0.5 * _keyed_hash(key, self.seed + 23))
        du, dv = u - cu, v - cv
        along = du * np.cos(a) + dv * np.sin(a)
        across = np.abs(-du * np.sin(a) + dv * np.cos(a))
        stroke = _smooth(1.0 - across / self.width_m) * (np.abs(along) < half) * chosen * ok
        sign = np.where(_keyed_hash(key, self.seed + 29) < 0.6, 1.0, -1.0)
        out.tint *= 1.0 + self.tone * sign * stroke


@dataclass(frozen=True)
class PatchTile:
    """The Agamemnon manner up close (M10-T68, Q109's v5), in the manner of its Grey_Base texture (a style reference: nothing
    sampled): a fine grain, mottling under a metre, ragged dark chips, short cracks and hairlines at ``alpha`` strength, over
    plates a quarter metre to a few metres across in two fixed darker shades with crisp edges (the maintainer, 2026-12-02: "more
    visible plate patches"; Q109's v5.2: Grey_Base's plates span about 0.8 to 1.2 of its median). The game multiplies the hull's
    paint by it in the hull's own space, each 16 m cell turned and mirrored its own way (``hull_edge_band.gdshader``) so its period
    does not weave; for that, nothing crosses the tile's border and its noise meets every border alike (:meth:`maps`). Every
    seed's tile darkens by :meth:`mean` and a hull's paint is lifted by as much."""

    alpha: float = 0.5  # the fine features' strength: half their depth, so the plates and the atlas's tones show through them
    grain: float = 1.0
    mottle: float = 0.6
    mottle_m: tuple[float, float] = (0.25, 0.8)
    chip_cell_m: float = 0.22
    chip_share: float = 0.26
    chip_r_m: tuple[float, float] = (0.012, 0.07)  # the larger read at 50 m, as Grey_Base's do (the maintainer, v5.1)
    chip_dark: float = 0.7
    crack_share: float = 0.06
    crack_w_m: float = 0.008
    hairlines: int = 40
    hair_m: tuple[float, float] = (0.3, 1.5)
    hair_w_m: float = 0.006
    hair_dark: float = 0.08
    # The plates' two shades: the share of the tile each covers and its multiply factor (linear), the darker over the lighter.
    plates: tuple[tuple[float, float], ...] = ((0.25, 0.80), (0.12, 0.62))
    plate_m: tuple[float, float] = (0.25, 3.0)  # their sides' range
    # Instead of the loose plates: a weave of whole long rectangles laid edge to edge, some along and some across, as the show's plating, each in
    # a tone of its own between these two multiply factors; and the weave's step (m), which every side is a whole number of.
    weave: tuple[float, float] | None = None
    weave_step_m: float = 1.6
    turnable: bool = True  # made to tile turned and mirrored: the game turns each cell its own way
    spread: float = 0.14  # the grain and mottle's spread (linear), before ``alpha``
    target_mean: float = 0.84  # what the tile darkens the paint by on the whole, whatever the seed: room for the specks
    relief: float = 0.0015  # the grain's height (m): a matte metal grain under a grazing light, never a bump

    def mean(self) -> float:
        """The tile's mean multiply factor after its blend (linear), whatever the seed: what it darkens the paint by on the whole."""
        return self.target_mean

    def maps(self, px: int, tile_m: float, seed: int) -> dict[str, np.ndarray]:
        """The tile's ``albedo`` (RGBA: the multiply factor in sRGB, alpha 1, so the factor filters true) and ``normal`` (tangent
        space, +Y up). It
        tiles turned and mirrored any of eight ways against any other: its noise is the same along all four borders and reads the
        same both ways, and no plate, chip or hairline crosses a border."""
        rng = np.random.default_rng(seed)
        texel = tile_m / px
        centres = (np.arange(px) + 0.5) * texel
        u, v = np.meshgrid(centres, centres)
        grain = rng.standard_normal(u.shape) + 0.5 * _wrapped_noise(px, px // 2, rng)
        fine = _wrapped_noise(px, round(tile_m / self.mottle_m[0]), rng) + 0.6 * _wrapped_noise(px, round(tile_m / self.mottle_m[1]), rng)
        tone = self.grain * grain / grain.std() + self.mottle * fine / fine.std()
        for _ in range(self.hairlines):  # short hairlines along the tile's axes, inside it
            length = rng.uniform(*self.hair_m)
            at, start = rng.uniform(0.1, tile_m - 0.1), rng.uniform(0.1, tile_m - 0.1 - length)
            a, b = (v, u) if rng.random() < 0.5 else (u, v)
            line = np.clip(1.0 - np.abs(a - at) / self.hair_w_m, 0.0, 1.0)
            tone -= (self.hair_dark / self.spread) * tone.std() * line * ((b >= start) & (b < start + length))
        factor = 1.0 + (tone - tone.mean()) * self.spread / max(1e-9, float(tone.std()))
        # Chips and cracks on cells that divide the tile evenly, none in the border's cells.
        n = max(1, round(tile_m / self.chip_cell_m))
        cell = tile_m / n
        cu, cv = np.floor(u / cell), np.floor(v / cell)
        ckey = (cu * 7919 + cv * 104729 + 13).astype(np.int64)
        inside = (cu > 0) & (cu < n - 1) & (cv > 0) & (cv < n - 1)
        chip = np.zeros(u.shape)
        r0 = self.chip_r_m[0] + (self.chip_r_m[1] - self.chip_r_m[0]) * _keyed_hash(ckey, seed + 611) ** 3
        pu = (cu + 0.3 + 0.4 * _keyed_hash(ckey, seed + 601)) * cell
        pv = (cv + 0.3 + 0.4 * _keyed_hash(ckey, seed + 607)) * cell
        for k in range(3):  # a ragged chip: three discs clustered round one place
            r = r0 * (0.5 + 0.5 * _keyed_hash(ckey, seed + 631 + k))
            ou = r0 * (2.0 * _keyed_hash(ckey, seed + 641 + k) - 1.0)
            ov = r0 * (2.0 * _keyed_hash(ckey, seed + 651 + k) - 1.0)
            chip = np.maximum(chip, np.clip((r - hypot(u - pu - ou, v - pv - ov)) / texel + 0.5, 0.0, 1.0))
        chip *= (_keyed_hash(ckey, seed + 619) < self.chip_share) & inside
        a = np.pi * _keyed_hash(ckey, seed + 661)
        along = (u - pu) * np.cos(a) + (v - pv) * np.sin(a)
        across = np.abs(-(u - pu) * np.sin(a) + (v - pv) * np.cos(a))
        crack = np.clip(1.0 - across / self.crack_w_m, 0.0, 1.0) * (np.abs(along) < 0.4 * cell) * (_keyed_hash(ckey, seed + 667) < self.crack_share)
        chip = np.maximum(chip, 0.6 * crack * inside)
        factor *= 1.0 - self.chip_dark * chip
        # A multiply factor stays at or under one: shift the whole down so the brightest grain is one, lay the fine features at
        # ``alpha`` over the plates, then scale their darkening so the tile darkens by ``target_mean`` whatever the seed.
        factor = np.clip(factor / max(1.0, float(np.percentile(factor, 99.5))), 0.0, 1.0)
        plates = self._plates(u, v, texel, tile_m, rng) if self.weave is None else self._weave(u, v, texel, tile_m, rng)
        dark = self.alpha * (1.0 - factor) * plates
        scale = max(0.0, float(plates.mean()) - self.target_mean) / max(1e-6, float(dark.mean()))
        factor = np.clip(plates - scale * dark, 0.0, 1.0)
        rgb = np.clip(linear_to_srgb(factor), 0.0, 1.0)
        albedo = np.concatenate([np.repeat(rgb[..., None], 3, axis=-1), np.ones(u.shape + (1,))], axis=-1)
        height = self.alpha * (self.relief * grain / grain.std() - 0.004 * chip)
        dhdu = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) / (2.0 * texel)
        dhdv = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) / (2.0 * texel)
        n3 = np.stack([-dhdu, dhdv, np.ones_like(height)], axis=-1)
        n3 /= np.linalg.norm(n3, axis=-1, keepdims=True)
        to8 = lambda x: np.clip(np.rint(x * 255.0), 0, 255).astype(np.uint8)  # noqa: E731
        return {"albedo": to8(albedo), "normal": to8(n3 * 0.5 + 0.5)}

    def _plates(self, u: np.ndarray, v: np.ndarray, texel: float, tile_m: float, rng: np.random.Generator) -> np.ndarray:
        """The plates as a multiply factor: rectangles in each shade, the darkest first, added until each shade shows over its
        share of the tile; each edge a crisp step one texel wide, every plate inside the tile."""
        out = np.ones(u.shape)
        taken = np.zeros(u.shape)
        margin = 2.0 * texel
        lo, hi = np.log(self.plate_m[0]), np.log(min(self.plate_m[1], 0.5 * tile_m))
        for share, shade in sorted(self.plates, key=lambda p: p[1]):
            mine = np.zeros(u.shape)
            while float((mine * (1.0 - taken)).mean()) < share:
                w, h = np.exp(rng.uniform(lo, hi, 2))
                x0, y0 = rng.uniform(margin, tile_m - margin - w), rng.uniform(margin, tile_m - margin - h)
                d = np.minimum(np.minimum(u - x0, x0 + w - u), np.minimum(v - y0, y0 + h - v))
                mine = np.maximum(mine, np.clip(d / texel + 0.5, 0.0, 1.0))
            mine *= 1.0 - taken
            out -= (1.0 - shade) * mine
            taken += mine
        return out

    def _weave(self, u: np.ndarray, v: np.ndarray, texel: float, tile_m: float, rng: np.random.Generator) -> np.ndarray:
        """The weave as a multiply factor: from each free step on, a rectangle three to six steps long and one or two wide, as much of
        it as is still free; neighbors a little apart. Its mean is a little over the tile's, which leaves the fine features room."""
        n = max(4, round(tile_m / self.weave_step_m))
        plate = np.full((n, n), -1)
        low, high = self.weave
        tones: list[float] = []
        for row in range(n):
            for col in range(n):
                if plate[row, col] >= 0:
                    continue
                long, wide = int(rng.integers(3, 7)), int(rng.integers(1, 3))
                h, w = (long, wide) if rng.random() < 0.5 else (wide, long)
                w = next((k for k in range(1, w) if col + k >= n or plate[row, col + k] >= 0), w)
                h = min(h, n - row)
                around = [tones[plate[r, c]] for r, c in ((row - 1, col), (row, col - 1)) if r >= 0 and c >= 0]
                tone = max(rng.uniform(low, high, 2), key=lambda x: min([abs(x - a) for a in around], default=0.0))
                plate[row : row + h, col : col + w] = len(tones)
                tones.append(float(tone))
        step = tile_m / n
        out = np.array(tones)[plate[np.minimum((v / step).astype(int), n - 1), np.minimum((u / step).astype(int), n - 1)]]
        return np.clip(out + self.target_mean + 0.03 - float(out.mean()), 0.0, 1.0)


def _wrapped_noise(px: int, cells: int, rng: np.random.Generator) -> np.ndarray:
    """Smooth value noise of ``cells`` across, seamless round a ``px`` square, about unit spread. Its border (the lattice's first
    row and column) holds one run of values that reads the same both ways, so the square tiles turned or mirrored any way."""
    cells = max(2, int(cells))
    grid = rng.standard_normal((cells, cells))
    edge = grid[0].copy()
    edge[1:] = 0.5 * (edge[1:] + edge[1:][::-1])
    grid[0], grid[:, 0] = edge, edge
    t = (np.arange(px) + 0.5) * cells / px
    i0 = np.floor(t).astype(int) % cells
    i1 = (i0 + 1) % cells
    f = t - np.floor(t)
    f = f * f * (3.0 - 2.0 * f)
    rows = grid[i0][:, i0] * (1 - f)[None, :] + grid[i0][:, i1] * f[None, :]
    rows2 = grid[i1][:, i0] * (1 - f)[None, :] + grid[i1][:, i1] * f[None, :]
    return rows * (1 - f)[:, None] + rows2 * f[:, None]


@dataclass(frozen=True)
class PatchSkin:
    """The Agamemnon manner (Q87): big plates wandering in tone (``tone``), darker patches at several sizes (``patches``), a few low
    plates standing proud (``proud``: share of the ``proud_cell`` plates) and scratches; no seam lines and no near tile."""

    name: str = "patch_plates"
    tile_m: float = 0.0
    tone: float = 0.05
    patches: tuple[Patches, ...] = ()
    proud: float = 0.12
    proud_cell: tuple[float, float] = (7.0, 4.5)
    scratches: float = 0.25
    sheen: float = 0.03  # how far the big plates' roughness wanders from plate to plate
    tile: PatchTile | None = None  # the near-range tile the game lays in world space (``tile_m`` across), or none

    def _layers(self, scale: float, seed: int) -> list[Feature]:
        base = dict(level=3, wrap="sides", long_axis=2, keep=0.3, dark=0.0, depth=0.0)
        out: list[Feature] = [Plates(cell=(26.0 * scale, 16.0 * scale), splits=2, min_m=3.0 * scale, tone=self.tone, sheen=self.sheen, seed=seed, **base)]
        for k, layer in enumerate(self.patches):
            cell = (layer.cell[0] * scale, layer.cell[1] * scale)
            out.append(PatchPlates(cell=cell, splits=2, min_m=0.25 * min(cell), scatter=layer.scatter, inset_m=0.0, tiers=layer.tiers,
                                   seed=seed + 31 * (k + 1), **base))
        if self.proud > 0.0:
            out.append(Plates(level=3, wrap="sides", long_axis=2, cell=(self.proud_cell[0] * scale, self.proud_cell[1] * scale), splits=1,
                              min_m=1.0 * scale, scatter=self.proud, inset_m=0.3 * scale, tone=0.03, dark=0.0, depth=-0.35, seed=seed + 97))
        if self.scratches > 0.0:
            out.append(Scratches(level=3, dark=0.0, depth=0.0, cell_m=2.5 * scale, share=self.scratches, seed=seed + 131))
        return out

    def hull_layout(self, lo, hi, seed: int) -> SeamLayout:  # noqa: ANN001 - the Skin protocol's corners
        return SeamLayout.of(self._layers(1.0, seed))

    def fitting_layout(self, lo, hi, seed: int) -> SeamLayout:  # noqa: ANN001
        size = min(b - a for a, b in zip(lo, hi, strict=True))
        return SeamLayout.of(self._layers(max(0.08, min(0.4, size / 30.0)), seed))

    def detail_tile(self, px: int, seed: int) -> dict[str, np.ndarray] | None:
        return None if self.tile is None or self.tile_m <= 0.0 else self.tile.maps(px, self.tile_m, seed)


__all__ = ["PatchSkin", "PatchTile", "Patches", "Scratches"]
