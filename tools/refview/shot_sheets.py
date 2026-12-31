"""Lays the pictures of `scripts/shot_probe.sh` out for judging by eye: every weapon a numbered row that names the ships that carry it, the
look before beside the look after, every picture a part of the screen in its own pixels (scaled down, a faint shot is gone).

    python -m tools.refview.shot_sheets <dir before> <dir after> <dir for the sheets>

The far sheets show it from the largest ship a player can fly, the near ones from the smallest."""

import argparse
import json
import subprocess
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
GROUND, INK, QUIET = (24, 24, 28), (245, 245, 245), (170, 170, 180)
GAP = 8
# A view's title, the part of the screen it shows in screen pixels, and how many times enlarged.
SETS = {
    "far": {"rows": 10, "views": {"sky": ("open space", (120, 80), 2), "hull": ("on the ship's hull", (120, 80), 2),
                                  "planet": ("against a bright planet", (120, 80), 2)}},
    "near": {"rows": 8, "views": {"sky": ("open space", (150, 100), 2), "planet": ("against a bright planet", (150, 100), 2),
                                  "close": ("close by the ship", (450, 200), 1)}},
}


def font(size: int) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(subprocess.check_output(["fc-match", "-f", "%{file}", "sans"], text=True), size)


def ship_names() -> dict[str, str]:
    ships = json.loads((ROOT / "data/ships/catalogue.json").read_text())["ships"]
    return {ship["id"]: ship.get("name", ship["id"].replace("_", " ")) for ship in ships} | {"babylon5_station": "Babylon 5"}


def weapon_name(weapon: str) -> str:
    words = [word.upper() if word in ("ea", "isa", "ef") else word for word in weapon.split("@")[0].split("_")]
    return " ".join([words[0][0].upper() + words[0][1:], *words[1:]])


def fitted(text: str, face: ImageFont.FreeTypeFont, width: int) -> str:
    while face.getlength(text) > width:
        text = text.rstrip(".")[:-2].rstrip(", ") + "..."
    return text


def crop(folder: Path, shot: dict, size: tuple[int, int], times: int) -> Image.Image:
    picture = Image.open(folder / f"{shot['file']}_on.png").convert("RGB")
    left, top = int(shot["x"]) - size[0] // 2, int(shot["y"]) - size[1] // 2
    left = min(max(left, 0), max(picture.width - size[0], 0))
    return picture.crop((left, top, left + size[0], top + size[1])).resize((size[0] * times, size[1] * times), Image.NEAREST)


def sheets(name: str, before: Path, after: Path, out: Path) -> None:
    layout = SETS[name]
    notes = [json.loads((folder / name / "shots.json").read_text()) for folder in (before, after)]
    shots = [{(shot["weapon"], shot["view"]): shot for shot in note["shots"] if shot["place"] == 0} for note in notes]
    names, carriers = ship_names(), notes[1]["carriers"]
    beams = {shot["weapon"] for shot in notes[1]["shots"] if shot["beam"]}
    weapons = sorted(carriers, key=lambda weapon: weapon in beams)
    big, small = font(20), font(15)
    widths = [size[0] * times for _title, size, times in layout["views"].values()]
    height = max(size[1] * times for _title, size, times in layout["views"].values())
    width = GAP + sum(2 * (w + GAP) + GAP for w in widths)
    count = (len(weapons) + layout["rows"] - 1) // layout["rows"]
    for page in range(count):
        rows = weapons[page * layout["rows"]:(page + 1) * layout["rows"]]
        sheet = Image.new("RGB", (width, 76 + len(rows) * (height + 36)), GROUND)
        draw = ImageDraw.Draw(sheet)
        draw.text((GAP, 6), f"Seen from the {names[notes[1]['ship']]} ({notes[1]['size_m']:.0f} m), camera {notes[1]['camera_m']:.0f} m behind it"
                  f" (farthest). Sheet {page + 1} of {count}.", font=big, fill=INK)
        x = GAP
        for (title, _size, times), w in zip(layout["views"].values(), widths):
            for k, which in enumerate(("before", "after")):
                draw.text((x + k * (w + GAP), 44), fitted(f"{which}, {title}, {times}x", small, w), font=small, fill=QUIET)
            x += 2 * (w + GAP) + GAP
        for row, weapon in enumerate(rows):
            y = 72 + row * (height + 36)
            carried = ", ".join(names.get(ship, ship) for ship in carriers[weapon])
            draw.text((GAP, y), fitted(f"{page * layout['rows'] + row + 1}. {weapon_name(weapon)}: {carried}", big, width - 2 * GAP), font=big, fill=INK)
            x = GAP
            for (view, (_title, size, times)), w in zip(layout["views"].items(), widths):
                for k, folder in enumerate((before, after)):
                    shot = shots[k].get((weapon, view))
                    if shot:
                        sheet.paste(crop(folder / name, shot, size, times), (x + k * (w + GAP), y + 28))
                x += 2 * (w + GAP) + GAP
        out.mkdir(parents=True, exist_ok=True)
        sheet.save(out / f"{name} {page + 1}.png")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    for name in ("before", "after", "out"):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    for name in SETS:
        sheets(name, args.before, args.after, args.out)


if __name__ == "__main__":
    main()
