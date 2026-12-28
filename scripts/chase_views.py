#!/usr/bin/env python3
"""Works out how far back each ship's chase camera stands, so every ship looks about equally large, and writes
``data/camera/chase_places.json`` (read by ``ChasePlaces``; the rule: docs/architecture/rendering.md, section 8).

A ship's look is measured from its drawn meshes as the camera sees them: ``fills`` is the geometric mean of the square root of
its outline's area and of the span that holds 80 % of that outline, both as shares of the view's height. So a thin limb or a mast
counts for the little it covers, not for the box round it. From its own place (the hardpoints' ``chase_anchor``, moved out by
the stern rule for a capital) the camera moves along its line until ``fills`` lies between LEAST and MOST. It comes no nearer
than BEHIND_LENGTHS of the hull behind the stern, and not so near that the hull reaches the crosshair or leaves the picture.

Usage: scripts/chase_views.py [--table] [ship ...]   (build the assets first: scripts/gen_assets.sh)
With ship names it only measures those and writes nothing; ``--table`` prints the numbers as a Markdown table.
"""

from __future__ import annotations

import json
import math
import re
import sys
from concurrent.futures import ProcessPoolExecutor
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
from tools.procgen.core.glb import read_glb  # noqa: E402

ASSETS = ROOT / "assets" / "generated"
OUT = ROOT / "data" / "camera" / "chase_places.json"

LEAST, MOST = 0.24, 0.40
BEHIND_LENGTHS = 0.65
# The hull's top stays this share of the view's height under the crosshair, and its foot this far above the picture's edge.
CLEAR, FOOT = 0.01, 0.03
STERN_FILLS_DEG = 35.0  # CameraPlaces.STERN_FILLS_DEG
LOOK_AHEAD_M, LOOK_AHEAD_PER_OFFSET = 40.0, 40.0 / 9.0  # CameraRig, FlownCapital
FOV_DEG, WIDTH, HEIGHT = 70.0, 960, 540  # the chase camera's upright field of view, and the picture measured
FOCAL = 0.5 * HEIGHT / math.tan(math.radians(0.5 * FOV_DEG))
WORKERS = 6


@dataclass
class View:
    """What the chase camera sees of a hull: shares of the view's height (``wide`` of its width), y down from the top."""

    fills: float
    area: float
    wide: float
    high: float
    top: float
    foot: float
    crosshair: float


def triangles(asset: str) -> np.ndarray:
    """The hull's drawn triangles with its turning pieces in place, ship-local, m."""
    folder = ASSETS / asset
    manifest = json.loads((folder / "manifest.json").read_text())
    hardpoints = json.loads((folder / "hardpoints.json").read_text())
    pivots = {r.get("piece", r["name"]): r["pivot"] for r in hardpoints.get("rotors", [])}
    files = [(manifest["mesh"]["file"], (0.0, 0.0, 0.0))]
    files += [(p["mesh"]["file"], pivots.get(k, (0.0, 0.0, 0.0))) for k, p in manifest.get("pieces", {}).items() if k != "hull"]
    out = [np.asarray(prim.positions, float)[np.asarray(prim.indices).reshape(-1, 3)] + np.asarray(at, float)
           for name, at in files for prim in read_glb(folder / name).primitives]
    return np.concatenate(out)


def look(tris: np.ndarray, at: np.ndarray, ahead_m: float) -> View | None:
    """The hull seen from ``at`` (ship-local) looking at the point ``ahead_m`` ahead of it; None from inside it."""
    ahead = np.array([0.0, 0.0, -ahead_m]) - at
    ahead /= np.linalg.norm(ahead)
    right = np.cross(ahead, [0.0, 1.0, 0.0])
    right /= np.linalg.norm(right)
    up = np.cross(right, ahead)
    seen = tris - at
    depth = seen @ ahead
    if (depth <= 1e-3 * np.linalg.norm(at)).any():
        return None
    # Three pictures wide and high, so what lies outside the picture is measured too.
    x = 1.5 * WIDTH + FOCAL * (seen @ right) / depth
    y = 1.5 * HEIGHT - FOCAL * (seen @ up) / depth
    image = Image.new("1", (3 * WIDTH, 3 * HEIGHT))
    draw = ImageDraw.Draw(image)
    for (x0, x1, x2), (y0, y1, y2) in zip(x.tolist(), y.tolist()):
        draw.polygon([(x0, y0), (x1, y1), (x2, y2)], fill=1, outline=1)
    mask = np.asarray(image)
    pixels = int(mask.sum())
    columns, rows = np.nonzero(mask.any(0))[0], np.nonzero(mask.any(1))[0]

    def middle_80(counts: np.ndarray) -> int:
        so_far = counts.cumsum() / pixels
        return int(np.searchsorted(so_far, 0.9) - np.searchsorted(so_far, 0.1))

    side = math.sqrt(pixels) / HEIGHT
    span = max(middle_80(mask.sum(0)), middle_80(mask.sum(1))) / HEIGHT
    return View(math.sqrt(side * span), pixels / (WIDTH * HEIGHT), (columns[-1] - columns[0]) / WIDTH, (rows[-1] - rows[0]) / HEIGHT,
                (rows[0] - HEIGHT) / HEIGHT, (rows[-1] - HEIGHT) / HEIGHT, 0.5 + FOCAL * math.tan(math.asin(ahead[1])) / HEIGHT)


def stern_share(at: np.ndarray, low: list[float], high: list[float]) -> float:
    """``ChaseCameraMath.stern_share``: how far out along its line the hull's box fills STERN_FILLS_DEG at the stern."""
    def angle(k: float) -> float:
        back = k * at[2] - high[2]
        if back <= 0.0:
            return math.pi
        return max(math.atan((high[i] - k * at[i]) / back) - math.atan((low[i] - k * at[i]) / back) for i in (0, 1))

    if angle(1.0) <= math.radians(STERN_FILLS_DEG):
        return 1.0
    near, far = 1.0, 1024.0
    for _ in range(50):
        middle = 0.5 * (near + far)
        near, far = (middle, far) if angle(middle) > math.radians(STERN_FILLS_DEG) else (near, middle)
    return far


def place(entry: dict[str, Any]) -> tuple[str, dict[str, Any], View, View]:
    """The chase place of a catalogue entry's hull: its asset, what the data file keeps, and the view before and after the rule."""
    asset = entry["asset"]
    manifest = json.loads((ASSETS / asset / "manifest.json").read_text())
    anchor = np.array(json.loads((ASSETS / asset / "hardpoints.json").read_text())["chase_anchor"]["position"], float)
    low, high = manifest["aabb_min"], manifest["aabb_max"]
    capital = entry["role"] == "capital"
    spec = (ROOT / entry["spec"].removeprefix("res://")).read_text()
    wide = re.search(r"^chase_by_outline = true", spec, re.M) is not None
    ahead = anchor[2] * LOOK_AHEAD_PER_OFFSET if capital else LOOK_AHEAD_M
    tris = triangles(asset)

    own = stern_share(anchor, low, high) if capital or wide else 1.0
    before = look(tris, anchor * own, ahead * own)
    assert before is not None, f"{asset}: its own chase place lies in its hull"
    least = (high[2] + BEHIND_LENGTHS * (high[2] - low[2])) / anchor[2]
    share, view, held = own, before, ""
    if before.fills > MOST:
        for step in range(12):  # four steps settle most hulls; one with long thin limbs takes more
            if step >= 4 and view.fills <= 1.01 * MOST:
                break
            share *= view.fills / MOST
            view = look(tris, anchor * share, ahead * share)
    elif before.fills < LEAST:
        held = "length" if own <= least else ""
        near, far = max(least, 0.25 * own), own  # the nearest place that breaks no limit and fills no more than LEAST
        tried = near
        for step in range(9 if not held else 0):
            seen = look(tris, anchor * tried, ahead * tried)
            why = "inside" if seen is None else "crosshair" if seen.top < seen.crosshair + CLEAR else "edge" if seen.foot > 1.0 - FOOT else ""
            if not why and seen.fills <= LEAST:
                far, share, view = tried, tried, seen
                if step == 0:
                    held = "length"
                    break
            else:
                near, held = tried, why
            if far - near < 0.004 * far:
                break
            tried = 0.5 * (near + far)
        if view.fills >= LEAST * 0.985:
            held = ""
    kept: dict[str, Any] = {"distance_m": round(float(np.linalg.norm(anchor)) * share, 1), "fills": round(view.fills, 3)}
    if held:
        kept["held_by"] = held
    kept["hull_m"] = [round(b - a, 1) for a, b in zip(low, high)]
    return asset, kept | {"was_m": round(float(np.linalg.norm(anchor)) * own, 1)}, before, view


def main(argv: list[str]) -> int:
    ships = json.loads((ROOT / "data" / "ships" / "catalogue.json").read_text())["ships"]
    by_asset: dict[str, dict[str, Any]] = {}
    for ship in ships:
        by_asset.setdefault(ship["asset"], ship)
    wanted = [a for a in argv if not a.startswith("-")]
    chosen = [by_asset[a] for a in wanted] if wanted else list(by_asset.values())
    with ProcessPoolExecutor(WORKERS) as pool:
        found = list(pool.map(place, chosen))
    if "--table" in argv:
        print("| Ship | Distance before, m | after, m | Change | Fills before | after | Area before | after | Held by |\n|" + "---|" * 9)
    for asset, kept, before, after in found:
        was = kept.pop("was_m")
        row = (asset, f"{was:.0f}", f"{kept['distance_m']:.0f}", f"x{kept['distance_m'] / was:.2f}", f"{before.fills:.2f}",
               f"{after.fills:.2f}", f"{100 * before.area:.1f} %", f"{100 * after.area:.1f} %", kept.get("held_by", ""))
        print("| " + " | ".join(row) + " |" if "--table" in argv else
              " ".join(row) + f" top {after.top:.2f} crosshair {after.crosshair:.2f} foot {after.foot:.2f}")
    if not wanted:
        lines = [f"    {json.dumps(asset)}: {json.dumps(kept)}" for asset, kept, _before, _after in sorted(found, key=lambda f: f[0])]
        doc = ("Written by scripts/chase_views.py: how far from each hull's middle the chase camera stands, along the line of its hardpoints' "
               "chase_anchor. fills: how large the ship looks (a share of the view's height; the script says how it is measured). held_by: what "
               "keeps the camera from coming nearer though the ship looks small. hull_m: the hull it was measured on. Run the script again "
               "after a hull or its chase_anchor changes, or a ship is added.")
        OUT.write_text("{\n  \"_doc\": " + json.dumps(doc) + ",\n  \"places\": {\n" + ",\n".join(lines) + "\n  }\n}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
