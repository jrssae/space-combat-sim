#!/usr/bin/env python3
"""Puts the runs of scripts/station_ab.sh side by side: station_ab.json, station_ab.md and, with Pillow, a sheet a view.

Usage: scripts/station_ab_report.py <dir with a <model>.json each> <model,model,...>
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

COLUMNS = (("hull m", "hull_m", "{:.0f}"), ("frame ms", "frame_ms", "{:.2f}"), ("worst ms", "worst_ms", "{:.2f}"),
           ("GPU ms", "gpu_ms", "{:.2f}"), ("draw calls", "draw_calls", "{:.0f}"), ("triangles", "triangles", "{:,.0f}"),
           ("video MB", "video_mb", "{:.0f}"))
TILE_W = 960


def describe(run: dict) -> str:
    text = f"- **{run['model']}** (`{run['asset_id']}`): "
    if not run["samples"]:
        return text + f"not measured: {run['problem']}"
    text += f"{run['length_m']:.0f} m, {run['resolution']} on {run['gpu']} ({run['renderer']}), aim points from {run['aim_from']}"
    if run["visuals_only"]:
        text += f"; **visuals only** ({run['problem']}): no grid, lights or bodies, so it is cheaper than it will be"
    return text


def table(runs: list[dict]) -> list[str]:
    """A row a view; each cell holds the models' values in the runs' order."""
    by_name = [{s["name"]: s for s in run["samples"]} for run in runs]
    names = list(dict.fromkeys(name for samples in by_name for name in samples))
    lines = ["| view | " + " | ".join(title for title, _, _ in COLUMNS) + " |", "|" + "---|" * (len(COLUMNS) + 1)]
    for name in names:
        cells = [" / ".join(form.format(samples[name][key]) for samples in by_name) for _, key, form in COLUMNS]
        lines.append(f"| {name} | " + " | ".join(cells) + " |")
    return lines


def sheets(folder: Path, runs: list[dict]) -> int:
    """One picture a view, the models side by side."""
    try:
        from PIL import Image, ImageDraw
    except ImportError:
        print("station_ab_report.py: no Pillow, no sheets")
        return 0
    views: dict[str, list[tuple[str, Path]]] = {}
    for run in runs:
        for s in run["samples"]:
            if s.get("shot"):
                views.setdefault(s["name"], []).append((f"{run['model']}, {s['hull_m']:.0f} m off the hull", folder / s["shot"]))
    for name, tiles in views.items():
        images = []
        for title, path in tiles:
            image = Image.open(path).convert("RGB")
            image = image.resize((TILE_W, round(image.height * TILE_W / image.width)))
            ImageDraw.Draw(image).text((12, 10), title, fill=(255, 255, 255), font_size=24)
            images.append(image)
        sheet = Image.new("RGB", (TILE_W * len(images), max(i.height for i in images)))
        for k, image in enumerate(images):
            sheet.paste(image, (TILE_W * k, 0))
        sheet.save(folder / f"sheet_{name}.jpg", quality=90)
    return len(views)


def main() -> int:
    folder = Path(sys.argv[1])
    runs = [json.loads((folder / f"{model}.json").read_text(encoding="utf-8")) for model in sys.argv[2].split(",") if model]
    (folder / "station_ab.json").write_text(json.dumps(runs, indent=1), encoding="utf-8")
    measured = [run for run in runs if run["samples"]]
    lines = ["# Babylon 5 models", "", *(describe(run) for run in runs), "",
             f"Each cell: {' / '.join(run['model'] for run in measured)}. `hull_*`: metres from the nearest hull point; `docking_*`: metres "
             "out from the docking mouth on its axis; the rest are the pictured views. `no_station` is the same scene without it.",
             "", *table(measured)]
    (folder / "station_ab.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"station_ab_report.py: {folder}/station_ab.md, {sheets(folder, measured)} sheets")
    return 0


if __name__ == "__main__":
    sys.exit(main())
