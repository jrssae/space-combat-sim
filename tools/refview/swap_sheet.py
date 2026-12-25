"""Lays ships' near and far shots out as one sheet (M10-T135).

``scripts/swap_sheet.sh`` photographs each ship at its far mesh's swap distance, once drawing its hull (with the importer's levels
of detail) and once its far mesh alone (``<shots>/<asset>_full.png``, ``<asset>_far.png``) and calls this to crop the ship from
each shot, enlarge it and put the pair on a row with its numbers. Development only; the sheet goes under the gitignored
``reports/`` or ``references/screenshots/``. Needs Pillow, as ``refview.py`` does.

Usage::

    .venv/bin/python3 tools/refview/swap_sheet.py <assets_dir> <shots_dir> <out.jpg> <asset_id> [...]
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

CROP = (480, 270)  # the part of the shot around the ship, as the camera centres it
SCALE = 2
LABEL_H = 56
BACKGROUND = (20, 20, 23)
INK = (232, 232, 226)


def font(size: int) -> ImageFont.ImageFont:
    try:
        return ImageFont.load_default(size=size)
    except TypeError:  # Pillow without FreeType sizing
        return ImageFont.load_default()


def tile(path: Path) -> Image.Image:
    """The shot's centre, enlarged; a grey square when the shot is missing."""
    size = (CROP[0] * SCALE, CROP[1] * SCALE)
    if not path.is_file():
        return Image.new("RGB", size, (60, 20, 20))
    shot = Image.open(path).convert("RGB")
    w, h = shot.size
    box = (w // 2 - CROP[0] // 2, h // 2 - CROP[1] // 2, w // 2 + CROP[0] // 2, h // 2 + CROP[1] // 2)
    return shot.crop(box).resize(size, Image.LANCZOS)


def main(assets: Path, shots: Path, out: Path, ids: list[str]) -> None:
    size = (CROP[0] * SCALE, CROP[1] * SCALE)
    image = Image.new("RGB", (2 * size[0], len(ids) * (size[1] + LABEL_H)), BACKGROUND)
    draw = ImageDraw.Draw(image)
    for row, asset in enumerate(ids):
        mesh = json.loads((assets / asset / "manifest.json").read_text(encoding="utf-8"))["mesh"]
        far = mesh["lods"][-1]
        y = row * (size[1] + LABEL_H)
        draw.text((10, y + 6), f"{asset} at {far['from_m']:.0f} m, its far mesh's swap distance", fill=INK, font=font(22))
        draw.text((10, y + 32), f"left: the hull and its importer levels ({mesh['triangles']} triangles whole)", fill=INK, font=font(18))
        draw.text((size[0] + 10, y + 32), f"right: the far mesh alone ({far['triangles']} triangles, outline {min(far['outline_iou'].values()):.3f})",
                  fill=INK, font=font(18))
        for col, mode in enumerate(("full", "far")):
            image.paste(tile(shots / f"{asset}_{mode}.png"), (col * size[0], y + LABEL_H))
    out.parent.mkdir(parents=True, exist_ok=True)
    image.save(out, quality=92)
    print(f"swap sheet: {out}")


if __name__ == "__main__":
    if len(sys.argv) < 5:
        sys.exit(__doc__)
    main(Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3]), sys.argv[4:])
