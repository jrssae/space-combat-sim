"""Finds the sparkles in the films of ``scripts/sparkle_probe.sh``: pixels of a hull much brighter than the true picture of the same view
(the hull drawn four times finer and averaged), with where on the hull they are and what makes them.

    python -m tools.refview.sparkle <out>/<asset>.json      one line a hull, and <asset>_finds.json and <asset>_finds.png beside the film

What makes a sparkle is read from the other passes at the same pixel:

* ``glint``: gone when the sun has no highlight. ``glint, maps``: also gone with sharper mipmaps, so the small ones hold something smoother or
  more metallic than the skin there.
* ``paint``: the paint alone is too bright there already: a light bar or line thinner than a pixel. ``paint, maps``: not with sharper
  mipmaps, so a small one mixes in the color beside a chart.
* ``lit face``: the sun's plain light on a thin face, which the pixel's middle hits or misses.

Light through the hull is counted apart (``cracks``): a pixel of a black hull that shows
more of the white sky behind it than the true picture does.
"""

from __future__ import annotations

import json
import random
import sys
from collections import Counter
from pathlib import Path
from typing import Any

import numpy as np

TOO_BRIGHT = 0.14  # of the display's range, over the brightest true pixel next to it: 36 of 255
QUARTERS = 4


_LINEAR = np.power(np.arange(256, dtype=np.float32) / 255.0, 2.2)
_LIGHT = [share * _LINEAR for share in (0.2126, 0.7152, 0.0722)]


def _light(image: np.ndarray) -> np.ndarray:
    """The light each pixel gives, 0 to 1."""
    return _LIGHT[0][image[..., 0]] + _LIGHT[1][image[..., 1]] + _LIGHT[2][image[..., 2]]


def _shown(light: np.ndarray) -> np.ndarray:
    """The brightness as the eye takes it from the display, 0 to 1."""
    return np.power(light, 1.0 / 2.2)


def _true(fine: np.ndarray, step: tuple[int, int]) -> np.ndarray:
    """The fine picture (its light, or its colors) averaged over the pixels of the picture taken at ``step``."""
    out = fine
    for axis, by in ((0, step[1]), (1, step[0])):  # each pixel's four parts, the first of them from the pixel before
        parts = [np.roll(out, by - k, axis) if by != k else out for k in range(QUARTERS)]
        out = sum(part[::QUARTERS] if axis == 0 else part[:, ::QUARTERS] for part in parts) / QUARTERS
    return out


def _spread(image: np.ndarray, most: bool = True) -> np.ndarray:
    """Each pixel's brightest (or darkest) neighbor, itself among them."""
    out = image
    for axis in (0, 1):
        near = (np.roll(out, 1, axis), out, np.roll(out, -1, axis))
        out = np.maximum.reduce(near) if most else np.minimum.reduce(near)
    return out


class Film:
    def __init__(self, note: Path) -> None:
        self.note: dict[str, Any] = json.loads(note.read_text(encoding="utf-8"))
        self.raw = np.memmap(note.with_suffix(".raw"), dtype=np.uint8, mode="r")
        self.shots: dict[tuple, dict[str, Any]] = {}
        for shot in self.note["shots"]:
            key = (shot["distance_m"], shot["view"], shot["pass"], shot["sun"], shot["fine"], tuple(shot["step"]))
            self.shots[key] = shot
        self.steps = list(dict.fromkeys(tuple(s["step"]) for s in self.note["shots"] if s["fine"] == 1))
        self.views = list(dict.fromkeys((s["distance_m"], s["view"]) for s in self.note["shots"]))
        self.suns = sorted({s["sun"] for s in self.note["shots"] if s["pass"] == "lit"})
        self.passes = {s["pass"] for s in self.note["shots"]}

    def picture(self, distance: float, view: int, name: str, sun: int, step: tuple[int, int], fine: int = 1) -> np.ndarray:
        shot = self.shots[(distance, view, name, sun, fine, step)]
        n = int(shot["px"])
        return np.asarray(self.raw[int(shot["at"]):int(shot["at"]) + n * n * 3]).reshape(n, n, 3)


def finds(film: Film) -> tuple[list[dict[str, Any]], list[dict[str, Any]], int]:
    """The sparkles, the cracks, and how many lit pictures were looked at."""
    sparkles: list[dict[str, Any]] = []
    cracks: list[dict[str, Any]] = []
    pictures = 0
    for distance, view in film.views:
        paint = {}
        if "paint" in film.passes:
            fine = _light(film.picture(distance, view, "paint", 0, (0, 0), QUARTERS))
            paint = {s: _shown(_light(film.picture(distance, view, "paint", 0, s))) - _spread(_shown(_true(fine, s))) for s in film.steps}
            sharp = {s: _shown(_light(film.picture(distance, view, "sharp_paint", 0, s))) - _spread(_shown(_true(fine, s))) for s in film.steps} \
                if "sharp_paint" in film.passes else {}
        if "crack" in film.passes:
            fine = _light(film.picture(distance, view, "crack", 0, (0, 0), QUARTERS))
            for step in film.steps:
                over = _shown(_light(film.picture(distance, view, "crack", 0, step))) - _spread(_shown(_true(fine, step)))
                for r, c in np.argwhere(over > TOO_BRIGHT):
                    cracks.append({"distance_m": distance, "view": view, "step": step, "at": (int(r), int(c)), "over": round(float(over[r, c]), 2)})
        for sun in film.suns:
            fine = _light(film.picture(distance, view, "lit", sun, (0, 0), QUARTERS))
            trues = {step: _spread(_shown(_true(fine, step))) for step in film.steps}
            overs = {step: _shown(_light(film.picture(distance, view, "lit", sun, step))) - trues[step] for step in film.steps}
            calmest = _spread(np.minimum.reduce([_spread(o) for o in overs.values()]), most=False)  # it is there in every step, or comes and goes
            for step, over in overs.items():
                pictures += 1
                hits = np.argwhere(over > TOO_BRIGHT)
                if not len(hits):
                    continue
                other = {n: _shown(_light(film.picture(distance, view, n, sun, step))) - trues[step] for n in ("matte", "sharp") if n in film.passes}
                for r, c in hits:
                    calm = {n: bool(o[r, c] < 0.5 * over[r, c]) for n, o in other.items()}
                    if paint and paint[step][r, c] > 0.5 * TOO_BRIGHT:
                        cause = "paint, maps" if sharp and sharp[step][r, c] < 0.5 * paint[step][r, c] else "paint"
                    elif calm.get("matte"):
                        cause = "glint, maps" if calm.get("sharp") else "glint"
                    else:
                        cause = "lit face, maps" if calm.get("sharp") else "lit face"
                    sparkles.append({"distance_m": distance, "view": view, "sun": sun, "step": step, "at": (int(r), int(c)),
                                     "over": round(float(over[r, c]), 3), "cause": cause, "blinks": bool(calmest[r, c] < 0.5 * over[r, c])})
    return sparkles, cracks, pictures


def places(film: Film, marks: list[dict[str, Any]]) -> None:
    """Adds to each mark the point of the hull behind its pixel (the hull's frame, m), the way it faces and how wide the face is there,
    in pixels."""
    from tools.procgen.core import open_skin

    note = film.note
    folder = Path(str(note.get("asset_root", "res://assets/generated")).replace("res://", "")) / note["asset"]
    levels = open_skin.as_drawn(folder)
    center, focal = np.array(note["center"]), note["focal_px"]
    swap = min(note["swaps_m"], default=np.inf)
    for distance, view in dict.fromkeys((m["distance_m"], m["view"]) for m in marks):
        tris = levels["far" if distance > swap and "far" in levels else "near"][0]
        yaw, pitch = np.radians(note["views"][view])
        turn = np.array([[np.cos(yaw), 0, np.sin(yaw)], [0, 1, 0], [-np.sin(yaw), 0, np.cos(yaw)]]) @ \
            np.array([[1, 0, 0], [0, np.cos(pitch), -np.sin(pitch)], [0, np.sin(pitch), np.cos(pitch)]])
        seen = (tris - center) @ turn.T
        depth = distance - seen[..., 2]
        flat = np.stack([seen[..., 0], -seen[..., 1]], axis=-1) * (focal / depth[..., None])  # pixels from the picture's middle
        lo, hi = flat.min(axis=1), flat.max(axis=1)
        for mark in (m for m in marks if (m["distance_m"], m["view"]) == (distance, view)):
            n = film.shots[(distance, view, "lit", mark.get("sun", 0), 1, tuple(mark["step"]))]["px"]
            at = np.array([mark["at"][1], mark["at"][0]]) + 0.5 - n / 2 - np.array(mark["step"]) * 0.25
            near = np.flatnonzero(((lo <= at) & (hi >= at)).all(axis=1))
            a, b, c = (flat[near, k] - at for k in range(3))
            weight = np.stack([b[:, 0] * c[:, 1] - b[:, 1] * c[:, 0], c[:, 0] * a[:, 1] - c[:, 1] * a[:, 0], a[:, 0] * b[:, 1] - a[:, 1] * b[:, 0]], axis=1)
            area = weight.sum(axis=1)
            hit = (np.abs(area) > 1e-9) & ((weight * np.sign(area)[:, None]) >= 0.0).all(axis=1)
            if not hit.any():
                continue
            near, share = near[hit], weight[hit] / area[hit][:, None]
            far = (share * depth[near]).sum(axis=1)
            k = int(near[np.argmin(far)])
            edges = np.linalg.norm(flat[k] - np.roll(flat[k], 1, axis=0), axis=1)
            normal = np.cross(tris[k, 1] - tris[k, 0], tris[k, 2] - tris[k, 0])
            mark["point"] = [round(float(x), 2) for x in share[np.argmin(far)] @ tris[k]]
            mark["face"] = k
            mark["facing"] = [round(float(x), 2) for x in normal / max(np.linalg.norm(normal), 1e-30)]
            mark["width_px"] = round(float(abs(area[hit][np.argmin(far)]) / edges.max()), 2)


def _sheet(film: Film, sparkles: list[dict[str, Any]], out: Path, rows: int = 6) -> None:
    """The worst finds: the picture, the true one and the sparkle pass by pass, eight times enlarged."""
    from PIL import Image

    side, zoom = 40, 8
    best, seen = [], set()
    for s in sorted(sparkles, key=lambda s: -s["over"]):
        key = (s["distance_m"], s["view"], s["at"][0] // 12, s["at"][1] // 12)
        if key not in seen:
            seen.add(key)
            best.append(s)
        if len(best) == rows:
            break
    strips = []
    for s in best:
        cells = []
        fine = _LINEAR[film.picture(s["distance_m"], s["view"], "lit", s["sun"], (0, 0), QUARTERS)]
        shown = [film.picture(s["distance_m"], s["view"], "lit", s["sun"], tuple(s["step"])),
                 (np.power(_true(fine, tuple(s["step"])), 1 / 2.2) * 255).astype(np.uint8)]
        shown += [film.picture(s["distance_m"], s["view"], n, 0 if n == "paint" else s["sun"], tuple(s["step"])) for n in ("matte", "sharp", "paint") if n in film.passes]
        for image in shown:
            r, c = (int(np.clip(x - side // 2, 0, max(len(image) - side, 0))) for x in s["at"])
            cell = np.zeros((side, side, 3), dtype=np.uint8)
            part = image[r:r + side, c:c + side]
            cell[:part.shape[0], :part.shape[1]] = part
            cells.append(np.pad(np.repeat(np.repeat(cell, zoom, 0), zoom, 1), ((2, 2), (2, 2), (0, 0)), constant_values=90))
        strips.append(np.concatenate(cells, axis=1))
    if strips:
        Image.fromarray(np.concatenate(strips)).save(out)


def main(argv: list[str]) -> int:
    for name in argv:
        note = Path(name)
        film = Film(note)
        sparkles, cracks, pictures = finds(film)
        worst = sorted(sparkles, key=lambda s: -s["over"])[:30]
        some = random.Random(1).sample(sparkles, min(len(sparkles), 200))
        cracked = random.Random(1).sample(cracks, min(len(cracks), 60))
        places(film, worst + [s for s in some if not any(s is w for w in worst)] + cracked)
        widths = [s["width_px"] for s in some if "width_px" in s]
        sizes = Counter(round(film.note["length_m"] * film.note["focal_px"] / s["distance_m"]) for s in sparkles)
        out = {"asset": film.note["asset"], "pictures": pictures, "sparkles": len(sparkles), "a_picture": round(len(sparkles) / max(pictures, 1), 2),
               "blink": round(float(np.mean([s["blinks"] for s in sparkles])), 2) if sparkles else 0.0,
               "worst": max((s["over"] for s in sparkles), default=0.0), "causes": dict(Counter(s["cause"] for s in sparkles).most_common()),
               "under_a_pixel": round(float(np.mean(np.array(widths) < 1.0)), 2) if widths else None,
               "by_size_px": {str(k): v for k, v in sorted(sizes.items())}, "cracks": len(cracks),
               "cracks_a_picture": round(len(cracks) / max(len(film.steps) * len(film.views), 1), 2), "places": worst, "some": some, "crack_places": cracked}
        note.with_name(f"{note.stem}_finds.json").write_text(json.dumps(out, indent=1), encoding="utf-8")
        _sheet(film, sparkles, note.with_name(f"{note.stem}_finds.png"))
        print(f"{out['asset']}: {out['a_picture']} sparkles a picture ({len(sparkles)} in {pictures}), worst {out['worst']}, {out['blink']:.0%} blink, {out['under_a_pixel']} on faces under a pixel, {out['causes']}, "
              f"by size {out['by_size_px']}; cracks {out['cracks_a_picture']} a picture", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
