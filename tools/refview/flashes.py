"""Finds flashes in a film of a flight (`scripts/flash_probe.sh`): places that are much brighter for a few frames than just before and just
after, as an eye sees them. The picture may move meanwhile: a frame is held against the brightest of its neighborhood `GAPS` frames earlier and
later, so only what is bright in neither counts.

    python -m tools.refview.flashes <film.json> [<half width> <half height>]

With the two sizes only the picture that many pixels round the ship is searched: the chase camera keeps the ship in one place, so nothing there
has to have moved, and the default (the whole picture) also finds what passes by.
Beside the film it writes `<film>_flashes.json` (frame, place, size, brightness of each), `<film>_flashes.png` (the worst, each before, during
and after) and `<film>_strip.png` (whole pictures of the flight)."""

import json
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

# Frames before and after a flash the picture is compared with, how far (pixels) something may have moved, and the least step (0 to 255).
# In the whole picture what passes by moves up to 15 pixels a frame.
GAPS = {2: 32, 3: 48}
GAPS_AT_SHIP = {2: 1, 4: 2, 8: 2}
MARGIN = 8
STEP = 50
TILE = 32
WORKERS = 4


def widest(a: np.ndarray, r: int, axis: int) -> np.ndarray:
    """The brightest within r pixels along an axis."""
    out = a
    have = 0
    while have < r:
        step = min(have + 1 if have else 1, r - have)
        grown = out.copy()
        ahead = [slice(None)] * 2
        behind = [slice(None)] * 2
        ahead[axis], behind[axis] = slice(step, None), slice(None, -step)
        np.maximum(grown[tuple(behind)], out[tuple(ahead)], out=grown[tuple(behind)])
        np.maximum(grown[tuple(ahead)], out[tuple(behind)], out=grown[tuple(ahead)])
        out = grown
        have += step
    return out


def blobs(mask: np.ndarray, cell: int = 12) -> list[tuple[int, int, int]]:
    """The marked pixels gathered in cells that touch: (x, y, pixels) of each group's middle."""
    ys, xs = np.nonzero(mask)
    cells: dict[tuple[int, int], list[int]] = {}
    for i, key in enumerate(zip((ys // cell).tolist(), (xs // cell).tolist())):
        cells.setdefault(key, []).append(i)
    out = []
    while cells:
        key, own = cells.popitem()
        rim = [key]
        while rim:
            y, x = rim.pop()
            for near in ((y + b, x + a) for a in (-1, 0, 1) for b in (-1, 0, 1)):
                if near in cells:
                    own += cells.pop(near)
                    rim.append(near)
        out.append((int(xs[own].mean()), int(ys[own].mean()), len(own)))
    return out


def search(part: tuple) -> list[dict]:
    """The flashes in the frames `start` to `stop` of a film."""
    path, shape, start, stop, (left_x, top_y, right_x, low_y), moves = part
    film = np.memmap(path, np.uint8, "r", shape=shape)
    light: dict[int, np.ndarray] = {}

    def grey(k: int) -> np.ndarray:
        if k not in light:
            shot = np.asarray(film[k, top_y:low_y, left_x:right_x])
            light[k] = np.minimum(np.minimum(shot[:, :, 0], shot[:, :, 1]), shot[:, :, 2])  # white: every channel is high
        return light[k]

    finds = []
    for k in range(start, stop):
        now = grey(k)
        bright = now > STEP
        mask = np.zeros(now.shape, bool)
        for gap, r in moves.items():
            rest = np.maximum(grey(k - gap), grey(k + gap))
            # First pixel against pixel, then the few tiles left against their neighborhood.
            left = bright & (now > rest) & (now - rest > STEP)
            ys, xs = np.nonzero(left)
            for ty, tx in set(zip((ys // TILE).tolist(), (xs // TILE).tolist())):
                y0, x0 = max(ty * TILE - r, 0), max(tx * TILE - r, 0)
                grown = widest(widest(rest[y0:(ty + 1) * TILE + r, x0:(tx + 1) * TILE + r], r, 0), r, 1)
                here = (slice(ty * TILE, (ty + 1) * TILE), slice(tx * TILE, (tx + 1) * TILE))
                own = now[here].astype(np.int16)
                around = grown[ty * TILE - y0:, tx * TILE - x0:][:own.shape[0], :own.shape[1]]
                mask[here] |= own - around > STEP
        for x, y, size in blobs(mask) if mask.any() else []:
            box = now[max(y - 10, 0):y + 11, max(x - 10, 0):x + 11]
            finds.append({"frame": k, "x": x + left_x, "y": y + top_y, "pixels": size, "bright": int(box.max())})
        for old in [o for o in light if o < k - MARGIN]:
            del light[old]
    return finds


def main() -> None:
    note_path = Path(sys.argv[1])
    note = json.loads(note_path.read_text())
    wide, high, count = note["width"], note["height"], len(note["frames"])
    film = np.memmap(note_path.with_suffix(".raw"), np.uint8, "r", shape=(count, high, wide, 3))
    window, moves = (0, 0, wide, high), GAPS
    if len(sys.argv) > 3:
        x, y = note["ship_at"]
        window = (max(int(x) - int(sys.argv[2]), 0), max(int(y) - int(sys.argv[3]), 0), int(x) + int(sys.argv[2]), int(y) + int(sys.argv[3]))
        moves = GAPS_AT_SHIP
    with ProcessPoolExecutor(WORKERS) as pool:
        parts = [(str(note_path.with_suffix(".raw")), (count, high, wide, 3), start, min(start + 40, count - MARGIN), window, moves)
                 for start in range(MARGIN, count - MARGIN, 40)]
        finds = [f for part in pool.map(search, parts) for f in part]
    for f in finds:
        f["doing"] = note["frames"][f["frame"]]["doing"]
    note_path.with_name(note_path.stem + "_flashes.json").write_text(json.dumps(finds))
    seconds = count / 60.0
    print(f"{note_path.stem}: {len(finds)} finds in {count} frames ({len(finds) / seconds:.1f} a second), "
          f"{sum(f['pixels'] > 12 for f in finds)} over 12 pixels, largest {max([f['pixels'] for f in finds], default=0)}")

    chosen: list[dict] = []
    for f in sorted(finds, key=lambda f: -f["pixels"]):
        if all(abs(f["frame"] - c["frame"]) > 12 or abs(f["x"] - c["x"]) + abs(f["y"] - c["y"]) > 60 for c in chosen):
            chosen.append(f)
        if len(chosen) == 16:
            break
    if chosen:
        gaps = (-8, -4, -2, -1, 0, 1, 2, 4, 8)
        sheet = Image.new("RGB", (len(gaps) * 164, len(chosen) * 178))
        draw = ImageDraw.Draw(sheet)
        for row, f in enumerate(chosen):
            half = 40
            x, y = min(max(f["x"], half), wide - half), min(max(f["y"], half), high - half)
            for col, gap in enumerate(gaps):
                crop = Image.fromarray(np.asarray(film[f["frame"] + gap][y - half:y + half, x - half:x + half]))
                sheet.paste(crop.resize((160, 160), Image.NEAREST), (col * 164, row * 178 + 16))
            draw.text((2, row * 178 + 2), f"frame {f['frame']} at {f['x']}, {f['y']}: {f['pixels']} px, {f['bright']}, {f['doing']}", fill=(255, 255, 120))
        sheet.save(note_path.with_name(note_path.stem + "_flashes.png"))
    strip = Image.new("RGB", (4 * 480, 4 * 270))
    for i in range(16):
        k = (count - 1) * i // 15
        strip.paste(Image.fromarray(np.asarray(film[k])).resize((480, 270), Image.BOX), (i % 4 * 480, i // 4 * 270))
    strip.save(note_path.with_name(note_path.stem + "_strip.png"))


if __name__ == "__main__":
    main()
