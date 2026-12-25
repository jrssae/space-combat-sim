"""The Drakh carrier's gun sheet: where the snout's beam and the six pods' pulse guns may point before the ship's own hull
stands in the way.

    .venv/bin/python -m tools.refview.drakh_carrier_guns --out <folder> [--root assets/generated]

The beam: a ray every two degrees off its rest direction, all the way round, from the floor of its mouth; its clear cone is
the widest with nothing in it. A pod: its pair of guns turned about the pod's pivot, a ray from between the muzzles for
every bearing and tilt its arc allows. All against the hull as built (read back from the asset's folder) with the other pods
at rest on their mounts. The sheet shows each weapon's map of free and blocked directions and marks seats and arcs on plain views of the
hull; ``gun_arcs.json`` holds the numbers. A diagram from the model's geometry; nothing on it is from the game's renderer.
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

from tools.refview import compare

REACH_M = 9000.0
BEAM_STEP_DEG = 2.0
BEAM_MOST_DEG = 90.0
TURN_STEP_DEG, TILT_STEP_DEG = 3.0, 5.0
FREE, BLOCKED, OUTSIDE, PAPER, INK = (70, 190, 170), (190, 80, 60), (38, 40, 46), (24, 24, 28), (225, 225, 225)
POD_COLOR, BEAM_COLOR = (240, 200, 70), (80, 235, 210)
VIEW_PX_M = 0.16  # the plain views: pixels a meter
MOUTH_CLEAR_M = 12.0  # the beam's rays start this far ahead of its place on the mouth's floor
ARC_M = 900.0  # how long an arc is drawn on the plain views


def first_hit(tris: np.ndarray, origins: np.ndarray, ways: np.ndarray, chunk: int = 32) -> np.ndarray:
    """Whether each ray (its own origin and way) meets a triangle within reach."""
    a, e1, e2 = tris[:, 0], tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    out = np.zeros(len(ways), dtype=bool)
    for start in range(0, len(ways), chunk):
        d, o = ways[start:start + chunk], origins[start:start + chunk]
        p = np.cross(d[:, None, :], e2[None, :, :])
        det = np.einsum("rtk,tk->rt", p, e1)
        ok = np.abs(det) > 1e-12
        inv = np.where(ok, 1.0 / np.where(ok, det, 1.0), 0.0)
        s = o[:, None, :] - a[None, :, :]
        u = np.einsum("rtk,rtk->rt", p, s) * inv
        q = np.cross(s, e1[None, :, :])
        v = np.einsum("rk,rtk->rt", d, q) * inv
        t = np.einsum("tk,rtk->rt", e2, q) * inv
        out[start:start + chunk] = (ok & (u >= 0.0) & (v >= 0.0) & (u + v <= 1.0) & (t > 1e-3) & (t < REACH_M)).any(axis=1)
    return out


def frame(forward: np.ndarray, up: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    f = forward / np.linalg.norm(forward)
    r = np.cross(f, up)
    r /= np.linalg.norm(r)
    return f, np.cross(r, f), r


def beam_sweep(tris: np.ndarray, point: dict) -> dict:
    """The beam's free directions by angle off its rest direction and round it, and its clear cone."""
    f, u, r = frame(np.asarray(point["forward"], float), np.asarray(point["up"], float))
    off = np.radians(np.arange(0.0, BEAM_MOST_DEG + 1e-9, BEAM_STEP_DEG))
    around = np.radians(np.arange(0.0, 360.0, 2.0 * BEAM_STEP_DEG))
    oo, aa = np.meshgrid(off, around, indexing="ij")
    ways = (np.cos(oo)[..., None] * f + np.sin(oo)[..., None] * (np.cos(aa)[..., None] * u + np.sin(aa)[..., None] * r)).reshape(-1, 3)
    start = point["at"] + MOUTH_CLEAR_M * f  # the mesh's dish is a little shallower than the place the beam is given
    free = ~first_hit(tris, np.broadcast_to(start, ways.shape), ways).reshape(oo.shape)
    rings = free.all(axis=1)
    clear = float(np.degrees(off[np.argmin(rings)]) - BEAM_STEP_DEG) if not rings.all() else BEAM_MOST_DEG
    return {"off": off, "around": around, "free": free, "clear_cone_deg": round(clear, 1), "swing_deg": float(point["arc_deg"])}


def pod_axes(point: dict) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """A pod's arc frame as the game reads it: dead ahead and the side away from the ship, both square to its turning axis, and the axis."""
    up = np.asarray(point["rig_up"], float)
    ahead = np.array([0.0, 0.0, -1.0])
    ahead = (ahead - (ahead @ up) * up) / np.linalg.norm(ahead - (ahead @ up) * up)
    at = np.asarray(point["position"], float)
    at = at - (at @ up) * up
    at = at - (at @ ahead) * ahead
    return ahead, (at / np.linalg.norm(at) if np.linalg.norm(at) > 1e-3 else np.cross(ahead, up)), up


def pod_sweep(tris: np.ndarray, point: dict) -> dict:
    """A pod's free directions by bearing (from dead ahead round to the side away from the ship, over its arc) and tilt (toward its
    turning axis), each a ray from where its muzzles are at that pose."""
    ahead, out, up = pod_axes(point)
    arc = point["arc"]
    turn = np.radians(np.arange(arc["from_deg"], arc["to_deg"] + 1e-9, TURN_STEP_DEG))
    tilt = np.radians(np.arange(arc["tilt_deg"][0], arc["tilt_deg"][1] + 1e-9, TILT_STEP_DEG))
    tt, ee = np.meshgrid(turn, tilt, indexing="ij")
    ways = (np.cos(ee)[..., None] * (np.cos(tt)[..., None] * ahead + np.sin(tt)[..., None] * out) + np.sin(ee)[..., None] * up).reshape(-1, 3)
    free = ~first_hit(tris, point["at"] + point["barrel_m"] * ways, ways).reshape(tt.shape)
    return {"turn": turn, "tilt": tilt, "free": free, "free_share": round(float(free.mean()), 3),
            "free_at_level": round(float(free[:, np.argmin(np.abs(tilt))].mean()), 3)}


def weapons(folder: Path) -> list[dict]:
    """The asset's weapon points, in the authored frame."""
    manifest = json.loads((folder / "manifest.json").read_text(encoding="utf-8"))
    offset = np.asarray(manifest["centroid_offset"], float)
    out = []
    for w in json.loads((folder / "hardpoints.json").read_text(encoding="utf-8"))["weapons"]:
        out.append({**w, "at": np.asarray(w["position"], float) + offset})
    return out


class View:
    """A flat view of the ship along one axis: which two axes lie across and down the picture."""

    def __init__(self, tris: np.ndarray, across: int, down: int, depth: int, sign: float, flip_down: bool) -> None:
        self.axes, self.depth, self.sign = [across, down], depth, sign
        lo = tris.reshape(-1, 3).min(axis=0) - 700.0
        hi = tris.reshape(-1, 3).max(axis=0) + 700.0
        self.lo, self.hi, self.flip = lo, hi, flip_down
        self.size = (int((hi[across] - lo[across]) * VIEW_PX_M), int((hi[down] - lo[down]) * VIEW_PX_M))

    def px(self, points: np.ndarray) -> np.ndarray:
        """Places of the ship on the picture."""
        out = (np.asarray(points, float)[..., self.axes] - self.lo[self.axes]) * VIEW_PX_M
        if self.flip:
            out[..., 1] = self.size[1] - out[..., 1]
        return out

    def draw(self, tris: np.ndarray) -> Image.Image:
        """The hull drawn flat, shaded by its facing."""
        image = Image.new("RGB", self.size, PAPER)
        draw = ImageDraw.Draw(image)
        normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
        normal /= np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-9)
        light = np.zeros(3)
        light[self.depth] = self.sign
        light[self.axes[1]] += -0.5 if self.flip else 0.5
        shade = 60 + 110 * np.clip(normal @ (light / np.linalg.norm(light)), 0.0, 1.0)
        facing = normal[:, self.depth] * self.sign > 0.0
        order = np.argsort(tris[:, :, self.depth].mean(axis=1) * self.sign)
        flat = self.px(tris)
        for k in order[facing[order]]:
            g = int(shade[k])
            draw.polygon([tuple(c) for c in flat[k]], fill=(g, g, int(g * 1.06)))
        return image


def mark_view(image: Image.Image, view: View, points: list[dict], from_above: bool) -> None:
    """Seats, numbers and arcs on a plain view: each pod's traverse (seen from above) or tilt (from the side), the beam's swing."""
    draw = ImageDraw.Draw(image, "RGBA")
    for number, w in enumerate(points, start=1):
        if not from_above and w["at"][0] < 0.0:
            continue  # from starboard the port pods hide behind their twins
        color = BEAM_COLOR if w["kind"] == "beam" else POD_COLOR
        if w["kind"] == "beam":
            f, u, r = frame(np.asarray(w["forward"], float), np.asarray(w["up"], float))
            span, across = (-w["arc_deg"], w["arc_deg"]), (r if from_above else u)
        else:
            # The turn is drawn in the view that looks along the pod's turning axis, the tilt in the other.
            ahead, out, up = pod_axes(w)
            arc = w["arc"]
            if abs(up[1 if from_above else 0]) > 0.5:
                f, span, across = ahead, (arc["from_deg"], arc["to_deg"]), out
            else:
                rest = math.radians(arc["rest_deg"])
                f, span, across = math.cos(rest) * ahead + math.sin(rest) * out, tuple(arc["tilt_deg"]), up
        fan = [w["at"]] + [w["at"] + ARC_M * (math.cos(a) * f + math.sin(a) * across) for a in np.radians(np.linspace(span[0], span[1], 40))]
        draw.polygon([tuple(c) for c in view.px(np.array(fan))], fill=(*color, 46), outline=(*color, 200))
        at = view.px(w["at"])
        draw.ellipse([at[0] - 5, at[1] - 5, at[0] + 5, at[1] + 5], fill=color)
        draw.text((at[0] + 8, at[1] - 16), str(number), fill=INK)


def pod_map(sweep: dict, cell: int = 6) -> Image.Image:
    free = sweep["free"]
    image = Image.new("RGB", (free.shape[0] * cell, free.shape[1] * cell), OUTSIDE)
    draw = ImageDraw.Draw(image)
    for i in range(free.shape[0]):
        for j in range(free.shape[1]):
            y = (free.shape[1] - 1 - j) * cell
            draw.rectangle([i * cell, y, i * cell + cell - 1, y + cell - 1], fill=FREE if free[i, j] else BLOCKED)
    return image


def beam_map(sweep: dict, px: int = 220) -> Image.Image:
    yy, xx = np.mgrid[0:px, 0:px]
    x, y = (xx - px / 2 + 0.5) / (px / 2), (px / 2 - yy - 0.5) / (px / 2)
    off = np.hypot(x, y) * BEAM_MOST_DEG
    around = np.degrees(np.arctan2(x, y)) % 360.0
    i = np.clip(np.round(off / BEAM_STEP_DEG).astype(int), 0, len(sweep["off"]) - 1)
    j = np.round(around / (2.0 * BEAM_STEP_DEG)).astype(int) % len(sweep["around"])
    out = np.zeros((px, px, 3), dtype=np.uint8)
    out[:] = PAPER
    disk = off <= BEAM_MOST_DEG
    out[disk] = np.where(sweep["free"][i, j][disk][:, None], FREE, BLOCKED)
    out[disk & (off > sweep["swing_deg"]) & sweep["free"][i, j]] = (50, 110, 104)
    out[disk & (np.abs(off - sweep["swing_deg"]) < 0.5)] = INK
    return Image.fromarray(out)


def pods_at_rest(root: Path, points: list[dict]) -> dict[str, np.ndarray]:
    """Every gun pod's triangles at rest on its mount, by the mount's name: the pods are models of their own, which the mounts name."""
    from tools.procgen.parts import capital as cp  # noqa: PLC0415

    out, models = {}, {}
    for w in points:
        if "rig" in w:
            if w["rig"] not in models:
                models[w["rig"]] = compare.load_asset_mesh(root / w["rig"])
            out[w["name"]] = models[w["rig"]] @ cp.mount_basis(w["rig_up"], w["forward"]).T + w["at"]
    return out


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--asset", default="drakh_carrier")
    parser.add_argument("--root", type=Path, default=Path("assets/generated"))
    args = parser.parse_args()
    folder = args.root / args.asset
    points = weapons(folder)
    hull, pods = compare.load_asset_mesh(folder), pods_at_rest(args.root, weapons(folder))
    tris = np.concatenate([hull, *pods.values()])
    sweeps, numbers = {}, {}
    for w in points:
        if w["kind"] == "beam":
            sweeps[w["name"]] = beam_sweep(tris, w)
            numbers[w["name"]] = {"clear_cone_deg": sweeps[w["name"]]["clear_cone_deg"], "swing_deg": w["arc_deg"]}
        else:
            twin = w["name"].removesuffix("_l") + "_r"  # the hull is even about its middle line: a port pod's map is its twin's
            sweeps[w["name"]] = sweeps[twin] if w["name"].endswith("_l") and twin in sweeps else pod_sweep(
                np.concatenate([hull, *(mesh for name, mesh in pods.items() if name != w["name"])]), w)  # the hull and the other pods at rest
            numbers[w["name"]] = {"arc_deg": [w["arc"]["from_deg"], w["arc"]["to_deg"]], "tilt_deg": w["arc"]["tilt_deg"],
                                  "free_share": sweeps[w["name"]]["free_share"], "free_at_level": sweeps[w["name"]]["free_at_level"]}
        print(w["name"], numbers[w["name"]], flush=True)
    args.out.mkdir(parents=True, exist_ok=True)
    (args.out / "gun_arcs.json").write_text(json.dumps(numbers, indent=1) + "\n", encoding="utf-8")

    above = View(tris, 0, 2, 1, 1.0, flip_down=False)
    top = above.draw(tris)
    mark_view(top, above, points, from_above=True)
    beside = View(tris, 2, 1, 0, 1.0, flip_down=True)
    side = beside.draw(tris)
    mark_view(side, beside, points, from_above=False)

    maps = []
    for number, w in enumerate(points, start=1):
        if w["name"].endswith("_l"):
            continue  # as its starboard twin's, mirrored
        s = sweeps[w["name"]]
        tile = beam_map(s) if w["kind"] == "beam" else pod_map(s)
        text = (f"{number}  {w['name']}: clear cone {s['clear_cone_deg']:.0f} deg, swing {s['swing_deg']:.0f} deg (ring)" if w["kind"] == "beam" else
                f"{number}  {w['name']}: turn +-{w['traverse_deg']:.0f} (right: outboard), tilt {w['elevation_deg'][0]:.0f}..{w['elevation_deg'][1]:.0f}, free {100 * s['free_share']:.0f} %")
        maps.append((text, tile))
    width = top.size[0] + side.size[0] + 40
    height = max(top.size[1], side.size[1] + 60 + sum(t.size[1] + 34 for _, t in maps))
    sheet = Image.new("RGB", (width, height + 40), PAPER)
    draw = ImageDraw.Draw(sheet)
    draw.text((12, 10), "Drakh carrier: gun seats and arcs (green free, red the ship's own hull in the way). Each pod's turn is drawn in the view along its turning "
              "axis, its tilt in the other; the beam's swing in both. A port pod's map is its twin's.", fill=INK)
    sheet.paste(top, (0, 40))
    sheet.paste(side, (top.size[0] + 40, 40))
    y = 40 + side.size[1] + 20
    for text, tile in maps:
        draw.text((top.size[0] + 40, y), text, fill=INK)
        sheet.paste(tile, (top.size[0] + 40, y + 16))
        y += tile.size[1] + 34
    sheet.save(args.out / "gun_sheet.png")
    print(args.out / "gun_sheet.png")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
