"""Measures how well each weapon's shot is seen, from the pictures of `scripts/shot_probe.sh`: every shot is there twice, in the same frozen
frame with and without it, so what differs is the shot and its bloom.

    python -m tools.refview.shots <dir of scripts/shot_probe.sh> [--json <file>]

Per weapon and view, the median of its pictures and the worst of them:
  pixels    how many pixels it changes by `SEEN` or more of the 255 steps in any color, within `REACH` of its middle
  contrast  how far the strongest of them stands off from what lies behind it, 0 to 1
  burnt     (the `close` view) the share of the whole picture that it burns out to white, and that was not before
A shot is seen when the worst of its pictures has at least the pixels and the contrast of the raider's bolt as it was approved, before the dark
sky from a Primus (`APPROVED`; the `reference` set shows what that bolt has now). Before the planet or a hull, which are bright themselves,
`BRIGHT_CONTRAST` is enough."""

import argparse
import json
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image

SEEN = 24
WHITE = 250
REACH = 60
APPROVED = {"pixels": 8, "contrast": 0.78}
BRIGHT_CONTRAST = 0.2
WORKERS = 4


def difference(on: np.ndarray, off: np.ndarray) -> np.ndarray:
    """The strongest change in any color, pixel by pixel, 0 to 255."""
    return np.abs(on.astype(np.int16) - off.astype(np.int16)).max(axis=2)


def measure(on: np.ndarray, off: np.ndarray, x: float, y: float, reach: int = REACH) -> tuple[int, float]:
    """(pixels, contrast) of the shot whose middle is at x, y."""
    left, top = max(int(x) - reach, 0), max(int(y) - reach, 0)
    part = np.s_[top : int(y) + reach, left : int(x) + reach]
    change = difference(on[part], off[part])
    return int((change >= SEEN).sum()), float(change.max(initial=0)) / 255.0


def burnt(on: np.ndarray, off: np.ndarray) -> float:
    """The share of the picture that is white with the shot and was not without it."""
    return float(((on.min(axis=2) >= WHITE) & (off.min(axis=2) < WHITE)).mean())


def picture(path: Path) -> np.ndarray:
    return np.asarray(Image.open(path).convert("RGB"))


def one(job: tuple[Path, dict]) -> tuple[int, float, float]:
    """(pixels, contrast, burnt) of one pair of pictures."""
    folder, shot = job
    on, off = (picture(folder / f"{shot['file']}_{which}.png") for which in ("on", "off"))
    return *measure(on, off, shot["x"], shot["y"]), burnt(on, off) if shot["view"] == "close" else 0.0


def table(folder: Path) -> dict:
    """{view: {weapon: numbers}} of one set of pictures."""
    shots = json.loads((folder / "shots.json").read_text())["shots"]
    with ProcessPoolExecutor(WORKERS) as pool:
        found = list(pool.map(one, [(folder, shot) for shot in shots], chunksize=16))
    out: dict = {}
    for shot, numbers in zip(shots, found):
        row = out.setdefault(shot["view"], {}).setdefault(shot["weapon"], {"all": [], "camera_m": shot["camera_m"]})
        row["all"].append(numbers)
    for rows in out.values():
        for row in rows.values():
            pixels, contrast, white = zip(*row.pop("all"))
            row.update(pixels=float(np.median(pixels)), worst_pixels=min(pixels), contrast=float(np.median(contrast)),
                       worst_contrast=min(contrast), burnt=max(white))
    return out


def is_seen(row: dict, view: str) -> bool:
    contrast = APPROVED["contrast"] if view in ("sky", "close") else BRIGHT_CONTRAST
    return row["worst_pixels"] >= APPROVED["pixels"] and row["worst_contrast"] >= contrast


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--json", type=Path)
    args = parser.parse_args()
    tables = {path.parent.name: table(path.parent) for path in sorted(args.folder.glob("*/shots.json"))}
    bolt = tables.get("reference", {}).get("sky", {}).get("raider_plasma")
    print(f"the raider's bolt from a Primus: approved {APPROVED}" + (f", now {bolt}" if bolt else ""))
    columns = [(name, view) for name in ("far", "near") for view in tables.get(name, {})]
    print("each: pixels / contrast in the worst picture, * not seen; burnt: % of the picture, close by the ship")
    print(f"{'':28s}" + "".join(f"{name + ' ' + view:>14s}" for name, view in columns) + "   burnt")
    for weapon in dict.fromkeys(weapon for name, view in columns for weapon in tables[name][view]):
        line, white = f"{weapon:28s}", 0.0
        for name, view in columns:
            row = tables[name][view].get(weapon)
            white = max(white, row["burnt"]) if row else white
            line += f"{'none':>14s}" if row is None else f"{row['worst_pixels']:7d}/{row['worst_contrast']:4.2f}{' ' if is_seen(row, view) else '*'} "
        print(line + f"{100 * white:7.3f}")
    if args.json:
        args.json.write_text(json.dumps(tables, indent=1))


if __name__ == "__main__":
    main()
