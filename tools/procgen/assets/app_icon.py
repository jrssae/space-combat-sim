"""``app_icon``: the game's application icon, drawn by code: ``icon.ico`` for Windows and ``icon.png`` for everything else.

Babylon 5 over its planet's lit edge, on a deep-space rounded square: the drum with its row of windows, the docking sphere at the
bow, three pairs of solar panels, the long spine above, the reactor aft. The shapes are simplified by hand from this project's own
``babylon5_station`` seen from the side; nothing is taken from the show's logo, its shield or its lettering.

The ``.ico`` holds seven sizes (16 to 256 px): the small ones as 32-bit bitmaps, which every Windows version reads, the large
ones as PNG. Each size is drawn at its own resolution (four samples a pixel), not shrunk from the biggest, so the small sizes
keep their edges. Below 48 px the stars, windows and seams go and the station grows fatter; below 32 px it also loses its spine,
has two broad pairs of panels for three, and the planet sinks to a thin edge, so the station still reads at 16 px.

Not a mesh or a sound: the manifest has an empty box, and lists the two files. ``scripts/build_release.sh`` exports with both, so
``scripts/gen_assets.sh`` must have built this asset first.
"""

from __future__ import annotations

import math
import struct
from pathlib import Path

import numpy as np

from ..core.context import AssetOutputs, BuildContext
from ..core.image import png_bytes
from ..core.manifest import build_manifest, write_manifest
from ..core.portable_math import hypot

ASSET_ID = "app_icon"
GENERATOR_VERSION = 2
ICO_NAME = "icon.ico"
PNG_NAME = "icon.png"
SIZES = (16, 24, 32, 48, 64, 128, 256)
PNG_MIN_SIZE = 128  # an .ico entry from this size up is PNG data; smaller ones are bitmaps
PNG_SIZE = 256
SAMPLES = 4  # per axis, per output pixel
STARS_MIN_SIZE = 48  # smaller icons would turn the stars into noise

# Colors are sRGB in 0..1; the icon is composited in sRGB, as an icon is meant to be seen.
SPACE_TOP = np.array([0.06, 0.09, 0.19])
SPACE_BOTTOM = np.array([0.015, 0.025, 0.07])
STEEL_LIGHT = np.array([0.90, 0.93, 0.98])
STEEL_DARK = np.array([0.30, 0.36, 0.48])
PANEL = np.array([0.62, 0.72, 0.90])
WINDOWS = np.array([1.0, 0.86, 0.55])
PLANET_LIT = np.array([0.80, 0.42, 0.22])
PLANET_DARK = np.array([0.20, 0.08, 0.10])
AIR = np.array([1.0, 0.72, 0.45])
CORNER_RADIUS = 0.22
TINY_MAX_SIZE = 24  # up to this size only the station's plainest shape is drawn
PLANET_X, PLANET_RADIUS = 0.62, 0.80
STATION_ANGLE = math.radians(28.0)  # the bow points right and this far up


def _grid(size: int) -> tuple[np.ndarray, np.ndarray]:
    """Sample centers in 0..1 (x right, y down) at SAMPLES per pixel."""
    n = size * SAMPLES
    axis = (np.arange(n) + 0.5) / n
    return np.meshgrid(axis, axis)


def _rotate(x: np.ndarray, y: np.ndarray, angle: float) -> tuple[np.ndarray, np.ndarray]:
    c, s = math.cos(angle), math.sin(angle)
    return x * c - y * s, x * s + y * c


def _inside_polygon(x: np.ndarray, y: np.ndarray, points: list[tuple[float, float]]) -> np.ndarray:
    """Inside a polygon of any shape: an odd number of its edges lies to the right."""
    inside = np.zeros(x.shape, bool)
    for (ax, ay), (bx, by) in zip(points, points[1:] + points[:1]):
        if ay != by:
            inside ^= ((ay > y) != (by > y)) & (x < (bx - ax) * (y - ay) / (by - ay) + ax)
    return inside


def _over(canvas: np.ndarray, color: np.ndarray, alpha: np.ndarray) -> None:
    """Composites ``color`` with per-sample ``alpha`` (or a mask) onto a premultiplied RGBA canvas."""
    alpha = alpha.astype(float)
    canvas *= (1.0 - alpha)[..., None]
    canvas[..., :3] += color * alpha[..., None]
    canvas[..., 3] += alpha


def _steel(v: np.ndarray, radius: np.ndarray | float, middle: float) -> np.ndarray:
    """A round body's color ``v`` across from its axis, lit from above."""
    light = np.clip(middle - 0.62 * v / radius, 0.0, 1.0)[..., None]
    return STEEL_DARK + (STEEL_LIGHT - STEEL_DARK) * light


def _draw_sky(canvas: np.ndarray, x: np.ndarray, y: np.ndarray, stars: bool) -> None:
    """A vertical gradient with a faint teal haze in the middle, and the stars."""
    sky = SPACE_TOP * (1.0 - y)[..., None] + SPACE_BOTTOM * y[..., None]
    haze = np.exp(-(((x - 0.5) ** 2 + (y - 0.5) ** 2) / 0.09))
    _over(canvas, sky + haze[..., None] * np.array([0.02, 0.10, 0.16]), np.ones_like(x))
    if not stars:
        return
    rng = np.random.default_rng(7)  # fixed: the icon never depends on the build's seed
    for _ in range(26):
        sx, sy = rng.uniform(0.08, 0.92, 2)
        radius = rng.uniform(0.004, 0.011)
        glint = np.clip(1.0 - hypot(x - sx, y - sy) / radius, 0.0, 1.0)
        _over(canvas, np.array([0.85, 0.9, 1.0]), glint * rng.uniform(0.35, 0.9))


def _draw_planet(canvas: np.ndarray, x: np.ndarray, y: np.ndarray, top: float) -> None:
    """The planet's edge, ``top`` its highest point, with its air glowing above it."""
    depth = PLANET_RADIUS - hypot(x - PLANET_X, y - (top + PLANET_RADIUS))
    _over(canvas, AIR, np.where(depth <= 0.0, np.clip(1.0 + depth / 0.07, 0.0, 1.0) ** 2 * 0.75, 0.0))
    dusk = np.clip(depth / 0.30, 0.0, 1.0)[..., None]
    _over(canvas, PLANET_LIT * (1.0 - dusk) + PLANET_DARK * dusk, depth > 0.0)


def _draw_station(canvas: np.ndarray, x: np.ndarray, y: np.ndarray, size: int) -> None:
    """The station from the side, in its own frame: u from the reactor (-1) to the bow (1), v across it (up is negative). It is
    fatter than the model, and fatter still at small sizes, or the drum would be a hairline."""
    tiny, small = size <= TINY_MAX_SIZE, size < STARS_MIN_SIZE
    half = 0.49 if tiny else 0.46  # its length
    u, v = _rotate(x - 0.5, y - (0.47 if tiny else 0.45), STATION_ANGLE)
    u, v = u / half, v / half
    body = 0.24 if tiny else 0.20 if small else 0.155  # the drum's radius

    def tube(start: float, end: float, radius: float) -> None:
        _over(canvas, _steel(v, radius, 0.5), (u >= start) & (u <= end) & (np.abs(v) <= radius))

    # The solar panels, and the spine that reaches out past the sphere.
    rows, wide, reach = ((-0.42, 0.04), 0.095, 0.72) if tiny else ((-0.42, -0.22, -0.02), 0.058 if small else 0.042, 0.64)
    for at in rows:
        for side in (-1.0, 1.0):
            blade = [(at - wide * 0.55, 0.0), (at - wide, side * reach * 0.45), (at - wide * 0.6, side * reach),
                     (at + wide * 0.6, side * reach), (at + wide, side * reach * 0.45), (at + wide * 0.55, 0.0)]
            _over(canvas, PANEL * (1.0 if side < 0 else 0.72), _inside_polygon(u, v, blade))
    if not tiny:
        spine = [(-0.55, -body), (-0.5, -body * 1.42), (0.45, -body * 1.42), (1.0, -body * 1.12), (1.0, -body * 0.86), (0.5, -body)]
        _over(canvas, STEEL_LIGHT * 0.86, _inside_polygon(u, v, spine))
    # Aft to bow: the reactor, its shaft and collar, the drum, the neck, the docking sphere.
    tube(-1.0, -0.86, body * 0.52)
    tube(-0.87, -0.60, body * (0.34 if small else 0.24))
    if not small:
        tube(-0.80, -0.74, body * 0.72)
    tube(-0.64, 0.36, body)
    tube(0.36, 0.44, body * 0.80)
    tube(0.44, 0.58, body * 0.50)
    if not small:
        for at in (-0.56, 0.28, 0.36):
            _over(canvas, STEEL_DARK * 0.75, (np.abs(u - at) < 0.010) & (np.abs(v) <= body * 0.99))
        _over(canvas, WINDOWS, (np.abs(v - body * 0.10) < 0.016) & (u > -0.50) & (u < 0.22) & (np.mod(u, 0.09) < 0.055))
    ball = body * 0.84
    _over(canvas, _steel(v, ball, 0.62), hypot(u - 0.63, v) <= ball)
    if not small:
        _over(canvas, SPACE_BOTTOM, (np.abs(u - 0.70) < 0.018) & (np.abs(v) < body * 0.34))


def render_icon(size: int) -> np.ndarray:
    """The icon at ``size`` by ``size`` pixels: uint8 RGBA, straight (not premultiplied) alpha."""
    x, y = _grid(size)
    canvas = np.zeros(x.shape + (4,))
    _draw_sky(canvas, x, y, stars=size >= STARS_MIN_SIZE)
    _draw_planet(canvas, x, y, 0.84 if size <= TINY_MAX_SIZE else 0.72)
    _draw_station(canvas, x, y, size)

    # The rounded-square outline, as a signed distance to the box.
    qx, qy = np.abs(x - 0.5) - (0.5 - CORNER_RADIUS), np.abs(y - 0.5) - (0.5 - CORNER_RADIUS)
    outside = hypot(np.maximum(qx, 0.0), np.maximum(qy, 0.0)) + np.minimum(np.maximum(qx, qy), 0.0) - CORNER_RADIUS
    canvas *= (outside <= 0.0).astype(float)[..., None]
    rim = (outside <= 0.0) & (outside > -0.012)
    canvas[rim, :3] = canvas[rim, :3] * 0.6 + np.array([0.28, 0.45, 0.62]) * 0.4

    # Down to the output size, then straight alpha.
    small_canvas = canvas.reshape(size, SAMPLES, size, SAMPLES, 4).mean(axis=(1, 3))
    alpha = small_canvas[..., 3]
    out = np.zeros((size, size, 4))
    covered = alpha > 1e-6
    out[covered, :3] = small_canvas[covered, :3] / alpha[covered, None]
    out[..., 3] = alpha
    # Rounded twice, so that a last bit that differs on another machine cannot tip a value lying just between two bytes.
    return np.clip(np.rint(np.round(out * 255.0, 6)), 0, 255).astype(np.uint8)


def _bitmap_entry(pixels: np.ndarray) -> bytes:
    """An .ico image as a 32-bit DIB: the header (height doubled for the mask), BGRA rows bottom up, an all-clear AND mask."""
    size = pixels.shape[0]
    header = struct.pack("<IiiHHIIiiII", 40, size, size * 2, 1, 32, 0, 0, 0, 0, 0, 0)
    bgra = pixels[::-1, :, [2, 1, 0, 3]]
    mask_row = ((size + 31) // 32) * 4
    return header + np.ascontiguousarray(bgra).tobytes() + bytes(mask_row * size)


def ico_bytes(images: dict[int, np.ndarray]) -> bytes:
    """The .ico file for square RGBA images keyed by their size (at most 256)."""
    entries = []
    for size in sorted(images):
        data = png_bytes(images[size]) if size >= PNG_MIN_SIZE else _bitmap_entry(images[size])
        entries.append((size, data))
    head = struct.pack("<HHH", 0, 1, len(entries))
    offset = len(head) + 16 * len(entries)
    directory, blobs = b"", b""
    for size, data in entries:
        dim = 0 if size >= 256 else size  # the directory byte is 0 for 256
        directory += struct.pack("<BBBBHHII", dim, dim, 0, 0, 1, 32, len(data), offset + len(blobs))
        blobs += data
    return head + directory + blobs


def build(ctx: BuildContext) -> AssetOutputs:
    """Write ``icon.ico``, ``icon.png`` and ``manifest.json`` into ``ctx.out_dir``. The seed does not change the icon."""
    out_dir = ctx.out_dir
    out_dir.mkdir(parents=True, exist_ok=True)
    images = {size: render_icon(size) for size in SIZES}
    ico_path, png_path = out_dir / ICO_NAME, out_dir / PNG_NAME
    ico_path.write_bytes(ico_bytes(images))
    png_path.write_bytes(png_bytes(images[PNG_SIZE]))
    manifest = build_manifest(
        asset_id=ASSET_ID,
        generator_version=GENERATOR_VERSION,
        seed=ctx.seed,
        aabb_min=(0.0, 0.0, 0.0),
        aabb_max=(0.0, 0.0, 0.0),
        centroid_offset=(0.0, 0.0, 0.0),
        files={"ico": ICO_NAME, "png": PNG_NAME},
        extra={"icon": {"sizes": list(SIZES), "png_size": PNG_SIZE}},
    )
    return AssetOutputs(ASSET_ID, out_dir, manifest, (ico_path, png_path, write_manifest(out_dir, manifest)), ())
