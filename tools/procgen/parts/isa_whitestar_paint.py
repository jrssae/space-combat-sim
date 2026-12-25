"""The White Star's paint: pale lavender gray veined over purple, as the show's hull is.

Where the veins, the purple fields and their streaks lie comes from the source model's own ``Classic`` texture sheet (CC0, beside the model
in ``assets/source/isa_whitestar``), drawn after the show's early hull. Only its layout is used; the colors laid down are the style's own,
measured off the stills with the light taken out (``styles/isa_whitestar.py``).

The layout is softened and kept in cells of space (``Layout``): the show's fields fade into the gray, and fine strokes run through them.
"""

from __future__ import annotations

import functools
from collections.abc import Callable

import numpy as np

from ..core.textures import Marking
from . import isa_whitestar_source as source

SHEET = source.FOLDER / "White_Star_Classic_Texture.jpg"
# The sheet's own inks (sRGB): the gray of the veins, the deep purple, the pink and the blue streaks.
INKS = np.array([(186, 186, 184), (92, 50, 200), (182, 146, 214), (112, 116, 214)], dtype=np.float32)
CELL_M, STEP_M, SOFT_M = 0.5, 0.25, 0.5  # the cells the layout is kept in, the samples taken of it, and how soft it is made
GRID = np.array([272, 104, 552])
ORIGIN = np.array([-68.0, -26.0, -4.0])
AXES = np.array([(1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)], dtype=np.float32)
Cover = Callable[[np.ndarray, np.ndarray], np.ndarray]
Vec3 = tuple[float, float, float]


@functools.lru_cache(maxsize=1)
def _sheet() -> np.ndarray:
    from PIL import Image  # noqa: PLC0415 - only the bake reads the sheet; a machine without Pillow still loads the catalog

    Image.MAX_IMAGE_PIXELS = None
    return np.asarray(Image.open(SHEET).convert("RGB"))


def _samples() -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """Points all over the model's hull: where they lie, their way out, their place on the sheet and the area each stands for."""
    m = source.model()
    mine = m.mesh == source.HULL
    t, uv = m.tris[mine], m.uv[mine]
    normal = np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0])
    size = np.linalg.norm(normal, axis=1)
    normal /= np.maximum(size, 1e-12)[:, None]
    steps = np.maximum(np.ceil(np.linalg.norm(t - np.roll(t, 1, axis=1), axis=2).max(axis=1) / STEP_M), 1).astype(int)
    out: list[tuple[np.ndarray, ...]] = []
    for k in np.unique(steps):
        which = np.flatnonzero(steps == k)
        i, j = np.meshgrid(np.arange(k), np.arange(k), indexing="ij")
        i, j = i[i + j < k], j[i + j < k]
        share = np.column_stack([1.0 - (i + j + 2.0 / 3.0) / k, (i + 1.0 / 3.0) / k, (j + 1.0 / 3.0) / k])
        out.append((np.einsum("pc,fca->fpa", share, t[which]).reshape(-1, 3), np.repeat(normal[which], len(share), axis=0),
                    np.einsum("pc,fca->fpa", share, uv[which]).reshape(-1, 2), np.repeat(0.5 * size[which] / len(share), len(share))))  # fmt: skip
    return tuple(np.concatenate([o[k] for o in out]) for k in range(4))  # type: ignore[return-value]


def _blurred(a: np.ndarray, sigma: float) -> np.ndarray:
    """A soft copy of a box of cells."""
    reach = int(np.ceil(2.5 * sigma))
    share = np.exp(-0.5 * (np.arange(-reach, reach + 1) / sigma) ** 2)
    share /= share.sum()
    for axis in range(3):
        out = share[reach] * a
        for k in range(1, reach + 1):
            lo, hi = [slice(None)] * 3, [slice(None)] * 3
            lo[axis], hi[axis] = slice(k, None), slice(None, -k)
            out[tuple(lo)] += share[reach + k] * a[tuple(hi)]
            out[tuple(hi)] += share[reach - k] * a[tuple(lo)]
        a = out
    return a


class Layout:
    """Where the sheet's inks lie on the ship, softened: kept in cells of space, one set for each of the six ways a face can look, so that
    the two sides of a thin wing stay apart. A point takes a mix of the cells round it and of the ways it looks, and so nothing jumps."""

    def __init__(self) -> None:
        points, normals, uv, area = _samples()
        picture = _sheet()
        h, w = picture.shape[:2]
        c = picture[np.clip(((1.0 - uv[:, 1]) * h).astype(int), 0, h - 1), np.clip((uv[:, 0] * w).astype(int), 0, w - 1)].astype(np.float32)
        c[c.max(axis=1) < 60.0] = INKS[0]  # where the sheet is empty
        inks = np.column_stack([np.ones(len(c)), *_inks(c)]).astype(np.float32)
        cell = np.clip(((points - ORIGIN) / CELL_M).astype(np.int64), 0, GRID - 1)
        flat = (cell[:, 0] * GRID[1] + cell[:, 1]) * GRID[2] + cell[:, 2]
        self.rows, self.values = [], []
        for way in AXES:
            share = np.maximum(normals @ way, 0.0) ** 2 * area
            on = np.flatnonzero(share > 0.0)
            boxes = [_blurred(np.bincount(flat[on], share[on] * inks[on, k], int(np.prod(GRID))).reshape(GRID).astype(np.float32), SOFT_M / CELL_M) for k in range(inks.shape[1])]
            filled = np.flatnonzero(boxes[0].reshape(-1) > 1e-6)
            row = np.zeros(int(np.prod(GRID)), dtype=np.int32)
            row[filled] = np.arange(1, len(filled) + 1)
            self.rows.append(row)
            self.values.append(np.concatenate([np.zeros((1, len(boxes)), dtype=np.float32), np.column_stack([b.reshape(-1)[filled] for b in boxes])]))

    def __call__(self, points: np.ndarray, normals: np.ndarray) -> np.ndarray:
        """How much of the purple, the pink and the blue lies at each point."""
        out = np.zeros((len(points), 3), dtype=np.float32)
        for a in range(0, len(points), 500_000):
            q = np.clip((points[a : a + 500_000] - ORIGIN) / CELL_M - 0.5, 0.0, GRID - 1.001)
            i = q.astype(np.int64)
            f = (q - i).astype(np.float32)
            n = normals[a : a + 500_000]
            total = np.zeros((len(q), 4), dtype=np.float32)
            for way, rows, values in zip(AXES, self.rows, self.values, strict=True):
                on = np.flatnonzero(n @ way > 0.05)
                turned = np.maximum(n[on] @ way, 0.0) ** 2
                for corner in range(8):
                    d = np.array([corner & 1, corner >> 1 & 1, corner >> 2 & 1])
                    c = i[on] + d
                    near = np.prod(np.where(d, f[on], 1.0 - f[on]), axis=1) * turned
                    total[on] += near[:, None].astype(np.float32) * values[rows[(c[:, 0] * GRID[1] + c[:, 1]) * GRID[2] + c[:, 2]]]
            out[a : a + 500_000] = total[:, 1:] / np.maximum(total[:, :1], 1e-9)
        return out


@functools.lru_cache(maxsize=1)
def layout() -> Layout:
    return Layout()


def _smooth(lo: float, hi: float, x: np.ndarray) -> np.ndarray:
    """0 at ``lo`` and 1 at ``hi`` (which may be the smaller), eased."""
    t = np.clip((x - lo) / (hi - lo), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _noise(points: np.ndarray, size_m: float, seed: int) -> np.ndarray:
    """Soft clouds about ``size_m`` across, 0..1, the same on both sides of the ship."""
    q = np.column_stack([np.abs(points[:, 0]), points[:, 1], points[:, 2]]) / size_m
    i = np.floor(q).astype(np.int64)
    f = (q - i).astype(np.float32)
    f = f * f * (3.0 - 2.0 * f)
    out = np.zeros(len(points), dtype=np.float32)
    for corner in range(8):
        d = np.array([corner & 1, corner >> 1 & 1, corner >> 2 & 1])
        c = i + d
        h = (c[:, 0] * 73856093 ^ c[:, 1] * 19349663 ^ c[:, 2] * 83492791 ^ seed * 2654435761) & 0xFFFFFFFF
        h = (h ^ (h >> 13)) * 1274126177 & 0xFFFFFFFF
        w = np.prod(np.where(d, f, 1.0 - f), axis=1)
        out += w * ((h ^ (h >> 16)) & 0xFFFF).astype(np.float32) / 65535.0
    return out


class Masks:
    """How much of each ink lies on each point; the last few askings are kept, for every coat asks for the same points."""

    def __init__(self) -> None:
        self.kept: list[tuple[tuple[int, bytes], dict[str, np.ndarray]]] = []

    def __call__(self, points: np.ndarray, normals: np.ndarray) -> dict[str, np.ndarray]:
        tag = (len(points), points[:: max(1, len(points) // 64)].tobytes())
        for known, masks in self.kept:
            if known == tag:
                return masks
        masks = dict(zip(("purple", "pink", "blue"), layout()(points, normals).T, strict=True))
        self.kept = [(tag, masks), *self.kept][:3]
        return masks


def _inks(c: np.ndarray) -> tuple[np.ndarray, ...]:
    """How much purple, pink and blue there is in each color of the sheet: a mix of its four inks."""
    m = np.vstack([INKS.T, np.ones(4) * 200.0])
    w = np.clip(np.column_stack([c, np.full(len(c), 200.0)]) @ np.linalg.inv(m).T, 0.0, None)
    w /= w.sum(axis=1)[:, None]
    much, rest = 1.0 - w[:, 0], np.maximum(1.0 - w[:, 0], 1e-3)
    return _smooth(0.10, 0.75, much), _smooth(0.25, 0.9, w[:, 2] / rest) * much, _smooth(0.25, 0.9, w[:, 3] / rest) * much


CLOUD_M, FINE_M = 9.0, 1.3
# How the brush ran over each part: along the strokes and across them, each a mix of the ship's (outboard, up, aft).
STROKES: dict[str, tuple[Vec3, Vec3]] = {
    "bow": ((0.62, -0.62, 0.48), (0.34, -0.34, -0.88)),
    "jaw": ((0.62, 0.62, 0.48), (0.34, 0.34, -0.88)),
    "spine": ((0.55, -0.62, 0.56), (0.45, -0.40, -0.80)),
    "canopy": ((0.55, -0.62, 0.56), (0.45, -0.40, -0.80)),
    "tail": ((0.40, -0.45, 0.80), (0.60, -0.55, -0.58)),
    "wing_upper": ((0.66, -0.30, 0.69), (0.72, 0.0, -0.69)),
    "wing_lower": ((0.88, 0.20, 0.42), (0.42, 0.0, -0.90)),
    "belly": ((0.45, -0.30, 0.84), (0.75, 0.50, -0.43)),
    "pod": ((0.80, -0.25, 0.55), (0.45, 0.55, -0.70)),
    "fin": ((0.10, 0.90, 0.42), (0.10, -0.42, 0.90)),
}
# How much more (or less) purple a part is than the sheet has it, and how strong the pale net through it is.
COVER = {"wing_lower": (0.2, 0.7), "belly": (0.65, 0.4), "tail": (0.2, 0.5), "pod": (0.45, 0.4), "spine": (0.08, 0.5), "fin": (-0.32, 0.4), "canopy": (0.1, 0.4)}
FINER = {"belly": 0.65, "wing_lower": 0.8}  # the parts whose strokes are narrower
STROKE_M, STROKE_WIDTH_M, WANDER_M = 7.0, 0.85, 3.0
BOW_COVER, BOW_WIDE = (0.12, 0.42), 0.65  # how purple the bow is at its tip and at its root, and how wide its strokes are


def strokes(part: str, points: np.ndarray, seed: int, wide: float = 1.0) -> np.ndarray:
    """Long, thin, wandering brush strokes, 0..1: each a few meters long and about ``STROKE_WIDTH_M * wide`` across, on every face that
    runs their way."""
    along, across = (np.array(v) / np.linalg.norm(v) for v in STROKES[part])
    third = np.cross(along, across)
    q = np.column_stack([np.abs(points[:, 0]), points[:, 1], points[:, 2]])
    wander = [WANDER_M * (_noise(q, 5.0, seed + 40 + k) - 0.5) + 0.7 * (_noise(q, 1.8, seed + 42 + k) - 0.5) for k in range(2)]
    a, b, c = q @ along, q @ across + wander[0], q @ third + wander[1]
    out = np.zeros(len(q), dtype=np.float32)
    for size, share in ((1.0, 0.62), (0.52, 0.38)):
        width = STROKE_WIDTH_M * wide * size
        out += share * _noise(np.column_stack([a / (STROKE_M * size) + 90.0, b / width, c / (3.2 * width)]), 1.0, seed)
    return _smooth(0.18, 0.82, out)


# --- the net on the wings ----------------------------------------------------------------------------------------------------------------
# The show's lower wing, and the outer half of its upper one, are purple all over with thin pale lines branching through, and bare gray along
# the edges: how long and how wide the purple between two lines is, and how wide the gray border.
NETS: dict[str, tuple[float, float, float]] = {"wing_lower": (5.5, 2.1, 1.7), "wing_upper": (5.0, 2.0, 1.1)}
NET_ALONG = {"wing_lower": (0.93, 0.10, 0.36), "wing_upper": (0.80, -0.50, 0.34)}  # the way the lines run (outboard, up, aft)
LINE_M, NET_STRENGTH = 0.085, 0.85


def _hash(c: np.ndarray, seed: int) -> np.ndarray:
    h = (c[:, 0] * 73856093 ^ c[:, 1] * 19349663 ^ c[:, 2] * 83492791 ^ seed * 2654435761) & 0xFFFFFFFF
    h = (h ^ (h >> 13)) * 1274126177 & 0xFFFFFFFF
    return ((h ^ (h >> 16)) & 0xFFFF).astype(np.float32) / 65535.0


def _between_cells(q: np.ndarray, seed: int) -> np.ndarray:
    """How far each point is from the line between the two nearest of a scatter of seeds, one to a unit cell (in units)."""
    out = np.empty(len(q), dtype=np.float32)
    steps = [np.array([x, y, z]) for x in (-1, 0, 1) for y in (-1, 0, 1) for z in (-1, 0, 1)]
    for a in range(0, len(q), 200_000):
        p = q[a : a + 200_000]
        cell = np.floor(p).astype(np.int64)
        first, second = np.full(len(p), 9.0, dtype=np.float32), np.full(len(p), 9.0, dtype=np.float32)
        for step in steps:
            c = cell + step
            seeds = c + np.column_stack([_hash(c, seed + k) for k in range(3)])
            d = np.sqrt(((p - seeds) ** 2).sum(axis=1)).astype(np.float32)
            second = np.where(d < first, first, np.minimum(second, d))
            first = np.minimum(first, d)
        out[a : a + 200_000] = 0.5 * (second - first)
    return out


def net(part: str, points: np.ndarray) -> np.ndarray:
    """The pale lines, 0..1: big branches, and a finer net between them that comes and goes."""
    long_, wide, _ = NETS[part]
    along = np.array(NET_ALONG[part]) / np.linalg.norm(NET_ALONG[part])
    across = np.cross(along, (0.0, 1.0, 0.0))
    across /= np.linalg.norm(across)
    q = np.column_stack([np.abs(points[:, 0]), points[:, 1], points[:, 2]])
    bend = [3.0 * (_noise(q, 3.6, 60 + k) - 0.5) + 0.8 * (_noise(q, 1.4, 63 + k) - 0.5) for k in range(3)]
    a, b, c = q @ along + bend[0], q @ across + bend[1], q @ np.cross(along, across) + bend[2]
    out = np.zeros(len(q), dtype=np.float32)
    for size, line, seed, much in ((1.0, 1.1, 71, _smooth(0.2, 0.45, _noise(q, 2.6, 66))), (0.48, 0.5, 75, 0.6 * _smooth(0.42, 0.62, _noise(q, 2.0, 67)))):
        off = _between_cells(np.column_stack([a / (long_ * size), b / (wide * size), c / (2.5 * wide * size)]), seed) * wide * size
        width = LINE_M * line * (0.3 + 1.5 * _noise(q, 2.2, seed + 9))
        out = np.maximum(out, much * _smooth(2.1 * width, 0.5 * width, off))
    return out


@functools.lru_cache(maxsize=2)
def _edges(part: str) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Where a wing begins and ends fore and aft, by how far outboard: (outboard, ahead, astern)."""
    shell = source.soups()[5 if part == "wing_lower" else 0][..., :3]
    xs, rows = np.arange(17.0, 57.0, 1.0), []
    for x in xs:
        d = shell[..., 0] - x
        cut, d = shell[(d.min(axis=1) < 0.0) & (d.max(axis=1) > 0.0)], d[(d.min(axis=1) < 0.0) & (d.max(axis=1) > 0.0)]
        z = []
        for i, j in ((0, 1), (1, 2), (2, 0)):
            on = d[:, i] * d[:, j] < 0.0
            z.append(cut[on, i, 2] + d[on, i] / (d[on, i] - d[on, j]) * (cut[on, j, 2] - cut[on, i, 2]))
        z = np.concatenate(z)
        z = z[z < 175.0]
        rows.append((z.min(), z.max()) if len(z) else rows[-1])
    ahead, astern = np.array(rows).T
    return xs, ahead, astern


def border(part: str, points: np.ndarray) -> np.ndarray:
    """1 on the bare gray along a wing's edges, 0 on the purple inside, with an uneven line between."""
    xs, ahead, astern = _edges(part)
    x, z = np.abs(points[:, 0]), points[:, 2]
    slant = [1.0 / np.sqrt(1.0 + np.gradient(e, xs) ** 2) for e in (ahead, astern)]
    wide = NETS[part][2] * (0.65 + 0.7 * _noise(points, 3.0, 81)) + 0.5 * (_noise(points, 0.9, 82) - 0.5)
    front = (z - np.interp(x, xs, ahead)) * np.interp(x, xs, slant[0])
    back = (np.interp(x, xs, astern) - z) * np.interp(x, xs, slant[1])
    if part == "wing_lower":  # the rear rim holds the light, and the purple runs up to it
        back = back + 1.2
    return _smooth(wide + 0.35, wide - 0.35, np.minimum(front, back))


def _netted(kind: str, points: np.ndarray) -> dict[str, np.ndarray]:
    """How far a point of the skin wears each wing's net."""
    out = {part: share for part, share in _blend(kind, points) if part in NETS}
    x = np.abs(points[:, 0])
    if "wing_upper" in out:  # only the outer half: farther in the fields of the back run out over it
        out["wing_upper"] = out["wing_upper"] * _smooth(24.0, 33.0, x + 5.0 * (_noise(points, 5.0, 83) - 0.5))
    if "wing_lower" in out:
        out["wing_lower"] = out["wing_lower"] * _smooth(15.5, 18.5, x)
    return out


def _root(kind: str, points: np.ndarray) -> np.ndarray:
    """How far a point lies on the lower wing's root, the ship's most purple part."""
    if kind != "belly":
        return np.zeros(len(points), dtype=np.float32)
    return _smooth(3.0, -3.0, points[:, 1]) * _smooth(134.0, 126.0, points[:, 2])


def _blend(kind: str, points: np.ndarray) -> list[tuple[str, np.ndarray]]:
    """Which parts' brushwork a point of the skin wears, and how much of each: next to where two parts meet it is a mix of both."""
    x, y, z = np.abs(points[:, 0]), points[:, 1], points[:, 2]
    if kind in ("bow", "spine", "wing_upper"):
        wing, bow = _smooth(14.0, 22.0, x) * _smooth(68.0, 76.0, z), 1.0 - _smooth(66.0, 78.0, z)
        mix = [("wing_upper", wing), ("bow", (1.0 - wing) * bow), ("spine", (1.0 - wing) * (1.0 - bow))]
    elif kind in ("belly", "wing_lower", "tail", "pod"):
        wing, tail = _smooth(14.0, 22.0, x), _smooth(129.0, 139.0, z)
        mix = [("wing_lower", wing), ("tail", (1.0 - wing) * tail), ("belly", (1.0 - wing) * (1.0 - tail))]
    else:
        return [(kind, np.ones(len(points)))]
    if kind in ("wing_upper", "pod", "wing_lower"):
        pod = _smooth(48.0, 53.0, x) * _smooth(85.0, 91.0, z) * _smooth(2.0, -2.5, y)
        mix = [(k, w * (1.0 - pod)) for k, w in mix] + [("pod", pod)]
    return mix


def _bowed(kind: str, points: np.ndarray) -> np.ndarray:
    """How far a point lies on the bow, where fine strokes stand in for the sheet's round spots."""
    return sum((share for part, share in _blend(kind, points) if part in ("bow", "jaw")), np.zeros(len(points), dtype=np.float32))


def _brush(kind: str, points: np.ndarray, seed: int, wide: float) -> np.ndarray:
    out = np.zeros(len(points), dtype=np.float32)
    for part, share in _blend(kind, points):
        on = np.flatnonzero(share > 0.0)
        out[on] += share[on] * strokes(part, points[on], seed, wide * FINER.get(part, 1.0))
    return out


def _stern(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """More purple on the faces round the bay that look aft, so that the shut door's own end is not paler than the hull beside it."""
    return 0.4 * _smooth(0.5, 0.9, normals[:, 2]) * _smooth(180.0, 186.0, points[:, 2]) * _smooth(16.0, 12.0, np.abs(points[:, 0]))


def _tone(kind: str, points: np.ndarray, which: int) -> np.ndarray:
    """A figure of :data:`COVER` at each point: 0 the lift, 1 the net."""
    return sum(share * COVER.get(part, (0.0, 0.5))[which] for part, share in _blend(kind, points))


def coats(part: str, masks: Masks, paints: dict[str, Vec3], strength: dict[str, float], machine: bool = False) -> list[Marking]:
    """The coats of one module, in the order they are laid: the purple fields broken into strokes, the deep, violet and blue strokes in them,
    the fine dark seams, and soft clouds. The wings wear their pale net."""
    kind = part.removesuffix("_r").removesuffix("_l")

    def clouds(size: float, seed: int, much: float) -> Cover:
        return lambda p, n: much * _smooth(0.45, 0.95, _noise(p, size, seed))

    if kind.startswith("gun"):
        return [Marking.paint(part, paints["gun_dark"], clouds(2.2, 5, 0.6), placed=True), Marking.paint(part, paints["gun_light"], clouds(0.9, 6, 0.5), placed=True)]
    if machine:
        return [Marking.paint(part, paints["mech_dark"], clouds(2.2, 5, 0.75), placed=True), Marking.paint(part, paints["mech_light"], clouds(0.9, 6, 0.55), placed=True),
                Marking.paint(part, paints["mech_black"], hollow, placed=True)]  # fmt: skip

    kept: dict[tuple[int, float], tuple[bytes, np.ndarray]] = {}
    wings: list[tuple[bytes, np.ndarray, np.ndarray, np.ndarray]] = []

    def webbed(p: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
        """How far each point wears a net, how purple it is there, and the net's lines; kept from the last asking."""
        tag = p[:: max(1, len(p) // 64)].tobytes() + len(p).to_bytes(8, "little")
        if not wings or wings[0][0] != tag:
            share, full, lines = (np.zeros(len(p), dtype=np.float32) for _ in range(3))
            for wing, much in _netted(kind, p).items():
                on = np.flatnonzero(much > 0.0)
                share[on] += much[on]
                full[on] += much[on] * (1.0 - border(wing, p[on]))
                lines[on] += much[on] * net(wing, p[on])
            wings[:] = [(tag, share, full, lines)]
        return wings[0][1:]

    def brushed(p: np.ndarray, seed: int, wide: float = 1.0) -> np.ndarray:
        """The strokes, kept from the last asking: every coat asks for the same points."""
        tag = p[:: max(1, len(p) // 64)].tobytes() + len(p).to_bytes(8, "little")
        if kept.get((seed, wide), (b"", None))[0] != tag:
            kept[(seed, wide)] = (tag, _brush(kind, p, seed, wide))
        return kept[(seed, wide)][1]

    def laid(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        """How purple the sheet has a point; on the bow fine strokes, fewer toward its tip, with a hint of the sheet's fields in them."""
        much, on_bow = masks(p, n)["purple"], _bowed(kind, p)
        if not on_bow.any():
            return much
        few = BOW_COVER[0] + (BOW_COVER[1] - BOW_COVER[0]) * _smooth(4.0, 60.0, p[:, 2])
        lines = few + 1.5 * (brushed(p, 14, BOW_WIDE) - 0.5) + 1.0 * (_noise(p, 7.0, 15) - 0.5) + 0.2 * (much - 0.4)
        return much * (1.0 - on_bow) + lines * on_bow

    def field(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        """Where the purple lies: the sheet's fields, fading out softly, their edges drawn out along the strokes."""
        fields = _smooth(0.18, 0.82, laid(p, n) + _tone(kind, p, 0) + _stern(p, n) + strength["fray"] * (brushed(p, 11, 1.25) - 0.5) + 0.25 * (_noise(p, CLOUD_M, 4) - 0.5) + 0.5 * _root(kind, p))
        share, full, _ = webbed(p)
        return fields * (1.0 - share) + full

    def ground(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        """Where the violet lies under the fields."""
        share, full, _ = webbed(p)
        return _smooth(0.0, 0.8, laid(p, n) + _tone(kind, p, 0) + _stern(p, n)) * (1.0 - share) + full

    def quiet(p: np.ndarray) -> np.ndarray:
        """What is left of the pale clouds: none on the root, few on the nets."""
        return (1.0 - 0.9 * _root(kind, p)) * (1.0 - 0.7 * webbed(p)[0])

    def veins(p: np.ndarray, n: np.ndarray) -> np.ndarray:
        """The thin pale lines through the purple: along the strokes, and on the wings the net."""
        share, _, lines = webbed(p)
        return np.maximum((1.0 - share) * (1.0 - 0.5 * _root(kind, p)) * _tone(kind, p, 1) * _smooth(0.52, 0.92, brushed(p, 31, 0.5)), NET_STRENGTH * lines) * field(p, n)

    def inside(key: str, seed: int, wide: float, lo: float, hi: float) -> Cover:
        return lambda p, n: strength[key] * field(p, n) * _smooth(lo, hi, brushed(p, seed, wide) + 0.25 * masks(p, n).get(key, 0.0))

    out = [Marking.paint(part, paints["violet"], lambda p, n: strength["violet"] * ground(p, n), placed=True),
           Marking.paint(part, paints["purple"], lambda p, n: strength["purple"] * field(p, n), placed=True)]  # fmt: skip
    out += [Marking.paint(part, paints["pink"], inside("pink", 21, 0.9, 0.45, 1.05), placed=True), Marking.paint(part, paints["blue"], inside("blue", 22, 1.3, 0.55, 1.05), placed=True),
            Marking.paint(part, paints["deep"], inside("deep", 23, 0.8, 0.3, 0.9), placed=True)]  # fmt: skip
    lit = clouds(CLOUD_M * 0.7, 2, strength["light"])
    # Thin pale lines run through the purple, and faint violet ones through the gray.
    out += [Marking.paint(part, paints["vein"], veins, placed=True),
            Marking.paint(part, paints["violet"], lambda p, n: strength["seam"] * (1.0 - field(p, n)) * _smooth(0.55, 0.95, brushed(p, 32, 0.6)), placed=True),
            Marking.paint(part, paints["shade"], clouds(CLOUD_M, 1, strength["shade"]), placed=True), Marking.paint(part, paints["light"], lambda p, n: lit(p, n) * (1.0 - 2.4 * _stern(p, n)) * quiet(p), placed=True)]  # fmt: skip
    return out


def spill(part: str, line: np.ndarray, color: Vec3, strength: float) -> Marking:
    """The light a lit strip along ``line`` (starboard; it has a twin to port) throws on the skin beside it."""
    lo, hi = line.min(axis=0) - SPILL_M, line.max(axis=0) + SPILL_M
    a, along = line[:-1], np.diff(line, axis=0)

    def cover(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
        p = np.column_stack([np.abs(points[:, 0]), points[:, 1], points[:, 2]])
        out = np.zeros(len(p))
        near = np.flatnonzero(((p > lo) & (p < hi)).all(axis=1))
        for k in range(0, len(near), 100_000):
            d = p[near[k : k + 100_000], None] - a[None]
            t = np.clip((d * along).sum(axis=2) / (along * along).sum(axis=1), 0.0, 1.0)
            off = np.sqrt(((d - t[..., None] * along) ** 2).sum(axis=2).min(axis=1))
            out[near[k : k + 100_000]] = np.exp(-np.maximum(off - 0.5, 0.0) / 0.45) * _smooth(SPILL_M, 0.6 * SPILL_M, off)
        return out

    return Marking.glow(part, color, strength, cover)


SPILL_M = 2.4


def hollow(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
    """How deep in the ship a point of the machinery lies: the depth of the mouth and of the bow's recesses is black."""
    x, y, z = np.abs(points[:, 0]), points[:, 1], points[:, 2]
    edge = np.interp(z, (0.0, 10.0, 30.0, 50.0, 70.0), (1.0, 4.5, 10.5, 13.0, 13.0))
    mouth = _smooth(0.3, 3.0, edge - x) * (z < 76.0) * (y < 9.0)
    recess = _smooth(11.6, 9.2, y) * (z < 60.0) * (y >= 9.0)
    return 0.9 * np.clip(mouth + recess, 0.0, 1.0) * _smooth(9.0, 14.0, z)


__all__ = ["Cover", "Layout", "Masks", "coats", "hollow", "layout", "spill", "strokes"]
