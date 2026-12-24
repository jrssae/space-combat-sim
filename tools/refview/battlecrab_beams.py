"""The Shadow battlecrab's gun sheet: where each beam mouth's beam is free and where the hull itself stands in its way.

    .venv/bin/python -m tools.refview.battlecrab_beams --out <folder>

For each mouth a ray is cast every degree off its rest direction, round it every two degrees, from just off the skin, against
the drawn hull (both sides' limbs and the body). The sheet shows the result as a round map (the rest direction in its
middle, straight behind it at its rim), names what blocks each direction, and marks on plain views of the hull where the
mouths, the jump point weapon's ball and the fighters' exits are. ``beam_arcs.json`` holds the numbers.
A diagram from the model's geometry; nothing on it is from the game's renderer.
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path

import numpy as np

from tools.procgen.assets import shadow_battlecrab as asset
from tools.procgen.parts import capital as cp
from tools.refview import soft_render as sr

BEFORE = {"beam_a": 21.8, "beam_b": 51.1}  # the free share when the beams started at the skin, percent
REACH_M = 1500.0
STEP_OFF_DEG, STEP_ROUND_DEG = 1.0, 2.0
SWING_DEG = 175.0
BODY_COLOUR = (150, 150, 160)
SECTION_COLOUR = {"spines": (230, 120, 60), "arm": (235, 200, 60), "claws": (110, 200, 110), "legs": (90, 160, 240)}
FREE, OUT_OF_SWING = (16, 34, 44), (60, 30, 40)


def hull_parts() -> tuple[np.ndarray, np.ndarray, list[str], list[cp.Hardpoint]]:
    """The drawn hull's triangles, each one's part number, the parts' names, and every hardpoint."""
    modules = cp.with_twins(asset.modules())
    tris, owner, names, points = [], [], [], []
    for k, m in enumerate(modules):
        mesh = m.part.mesh
        tris.append(mesh.vertices[mesh.faces])
        owner.append(np.full(len(mesh.faces), k))
        names.append(m.name)
        points += list(m.hardpoints)
    return np.concatenate(tris), np.concatenate(owner), names, points


def first_hit(tris: np.ndarray, origin: np.ndarray, ways: np.ndarray, chunk: int = 48) -> tuple[np.ndarray, np.ndarray]:
    """The first triangle each ray from ``origin`` meets (its index, -1 for none) and how far along."""
    a, e1, e2 = tris[:, 0], tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    s = origin - a
    q = np.cross(s, e1)
    best_t, best_i = np.full(len(ways), np.inf), np.full(len(ways), -1)
    for start in range(0, len(ways), chunk):
        d = ways[start:start + chunk]
        p = np.cross(d[:, None, :], e2[None, :, :])
        det = np.einsum("rtk,tk->rt", p, e1)
        ok = np.abs(det) > 1e-12
        inv = np.where(ok, 1.0 / np.where(ok, det, 1.0), 0.0)
        u = np.einsum("rtk,tk->rt", p, s) * inv
        v = (d @ q.T) * inv
        t = (e2 * q).sum(axis=1)[None, :] * inv
        hit = ok & (u >= 0.0) & (v >= 0.0) & (u + v <= 1.0) & (t > 1e-6) & (t < REACH_M)
        t = np.where(hit, t, np.inf)
        k = np.argmin(t, axis=1)
        tk = t[np.arange(len(d)), k]
        best_t[start:start + chunk] = tk
        best_i[start:start + chunk] = np.where(np.isfinite(tk), k, -1)
    return best_i, best_t


def frame(forward: np.ndarray, up: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    f = forward / np.linalg.norm(forward)
    r = np.cross(f, up)
    r /= np.linalg.norm(r)
    return f, np.cross(r, f), r


def sweep(tris: np.ndarray, owner: np.ndarray, point: cp.Hardpoint) -> dict:
    """Every direction off the mouth's rest direction: what it meets first (a part's number, -1 for open space)."""
    f, u, r = frame(np.asarray(point.forward, float), np.asarray(point.up, float))
    off = np.radians(np.arange(0.0, 180.0 + 1e-9, STEP_OFF_DEG))
    around = np.radians(np.arange(0.0, 360.0, STEP_ROUND_DEG))
    oo, aa = np.meshgrid(off, around, indexing="ij")
    ways = (np.cos(oo)[..., None] * f + np.sin(oo)[..., None] * (np.cos(aa)[..., None] * u + np.sin(aa)[..., None] * r)).reshape(-1, 3)
    origin = np.asarray(point.position, float)  # where the beam starts: off the skin already
    index, _ = first_hit(tris, origin, ways)
    met = np.where(index >= 0, owner[np.maximum(index, 0)], -1).reshape(oo.shape)
    return {"off": off, "around": around, "met": met, "frame": (f, u, r), "origin": origin}


def shares(result: dict, names: list[str]) -> dict:
    """The share of the sphere (by solid angle) that is free, inside the swing and in all, and what blocks the rest."""
    weight = np.sin(result["off"])[:, None] * np.ones_like(result["met"], dtype=float)
    weight[0] = weight[1] * 0.25
    inside = (np.degrees(result["off"]) <= SWING_DEG)[:, None] & np.ones_like(result["met"], dtype=bool)
    free = result["met"] < 0
    blockers: dict[str, float] = {}
    for k in np.unique(result["met"][result["met"] >= 0]):
        name = names[int(k)]
        kind = "body" if not name.startswith("limb") else name
        blockers[kind] = blockers.get(kind, 0.0) + float(weight[result["met"] == k].sum() / weight.sum())
    rings = free.all(axis=1)
    clear = float(np.degrees(result["off"][np.argmin(rings)])) if not rings.all() else 180.0
    by_off = [round(float(free[i].mean()), 3) for i in range(0, len(result["off"]), 15)]
    return {"free_share_of_swing": round(float(weight[free & inside].sum() / weight[inside].sum()), 4),
            "free_share_of_sphere": round(float(weight[free].sum() / weight.sum()), 4),
            "clear_cone_half_angle_deg": round(clear, 1),
            "free_share_every_15_deg_off_rest": by_off,
            "blocked_by": {k: round(v, 4) for k, v in sorted(blockers.items(), key=lambda kv: -kv[1])}}


def colour_of(name: str) -> tuple[int, int, int]:
    from tools.procgen.parts import shadow_battlecrab_hull as hull  # noqa: PLC0415

    if not name.startswith("limb"):
        return BODY_COLOUR
    return SECTION_COLOUR[hull.SECTION_OF[int(name.split("_")[1])].removesuffix("_r")]


def round_map(result: dict, names: list[str], px: int) -> np.ndarray:
    """The directions as a disk: the rest direction in the middle, each ring 1 degree further off it, straight behind at the rim;
    the mouth's ``up`` up the picture and its right to the right."""
    yy, xx = np.mgrid[0:px, 0:px]
    x, y = (xx - px / 2 + 0.5) / (px / 2), (px / 2 - yy - 0.5) / (px / 2)
    off = np.hypot(x, y) * 180.0
    around = np.degrees(np.arctan2(x, y)) % 360.0
    i = np.clip(np.round(off / STEP_OFF_DEG).astype(int), 0, len(result["off"]) - 1)
    j = np.round(around / STEP_ROUND_DEG).astype(int) % len(result["around"])
    met = result["met"][i, j]
    img = np.zeros((px, px, 3), dtype=np.uint8)
    img[:] = (24, 24, 28)
    table = np.array([colour_of(n) for n in names], dtype=np.uint8)
    disk = off <= 180.0
    img[disk & (met < 0)] = FREE
    img[disk & (met < 0) & (off > SWING_DEG)] = OUT_OF_SWING
    hit = disk & (met >= 0)
    img[hit] = table[met[hit]]
    for ring in (45.0, 90.0, 135.0):  # guide rings
        img[disk & (np.abs(off - ring) < 0.35) & (met < 0)] = (70, 90, 100)
    return img


def view(tris_v: np.ndarray, faces: np.ndarray, normals: np.ndarray, shade: np.ndarray, camera: sr.Camera, w: int, h: int) -> tuple[np.ndarray, sr.Camera]:
    buf = sr.draw(tris_v, faces, camera, w, h)
    hit, _, normal = sr.surface(buf, tris_v, faces, normals)
    right, up, fwd = camera.basis()
    light = -fwd + 0.5 * up + 0.4 * right
    light /= np.linalg.norm(light)
    img = np.full((h, w, 3), 0.11)
    tint = shade[buf.face[hit]] / 255.0
    img[hit] = (0.25 + 0.75 * np.clip(normal @ light, 0.0, 1.0))[:, None] * tint
    return (np.clip(img, 0.0, 1.0) * 255).astype(np.uint8), camera


def main() -> int:
    from PIL import Image, ImageDraw, ImageFont  # noqa: PLC0415

    parser = argparse.ArgumentParser()
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    tris, owner, names, points = hull_parts()
    by_name = {p.name: p for p in points}
    font, small = ImageFont.load_default(size=22), ImageFont.load_default(size=17)
    report, maps = {}, {}
    for mouth in ("beam_a", "beam_b"):
        result = sweep(tris, owner, by_name[mouth])
        report[mouth] = {"position": [round(float(c), 2) for c in by_name[mouth].position], "rest": list(by_name[mouth].forward),
                         "swing_deg": SWING_DEG, **shares(result, names)}
        maps[mouth] = (result, round_map(result, names, 760))
        print(mouth, json.dumps(report[mouth]), flush=True)
    report["collapse_ball"] = {"position": [round(float(c), 2) for c in by_name["collapse_ball"].position],
                               "from_beam_a_m": round(float(np.linalg.norm(np.asarray(by_name["collapse_ball"].position) - np.asarray(by_name["beam_a"].position))), 1)}
    report["fighter_exits"] = {p.name: [round(float(c), 2) for c in p.position] for p in points if p.name.startswith("fighter")}
    (args.out / "beam_arcs.json").write_text(json.dumps(report, indent=1))

    # The plain views with the marks.
    vertices = tris.reshape(-1, 3)
    faces = np.arange(len(vertices)).reshape(-1, 3)
    flat = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    flat /= np.maximum(np.linalg.norm(flat, axis=1, keepdims=True), 1e-12)
    normals = np.repeat(flat, 3, axis=0)
    shade = np.array([colour_of(names[k]) for k in owner], dtype=float)
    views = {
        "from above (bow up)": sr.Camera(np.array([0.0, 2000.0, 215.0]), np.array([0.0, 0.0, 215.0]), np.array([0.0, 0.0, -1.0]), 35.0, 520.0),
        "from below (bow up)": sr.Camera(np.array([0.0, -2000.0, 215.0]), np.array([0.0, 0.0, 215.0]), np.array([0.0, 0.0, -1.0]), 35.0, 520.0),
        "port side (bow left)": sr.Camera(np.array([-2000.0, 0.0, 215.0]), np.array([0.0, 0.0, 215.0]), np.array([0.0, 1.0, 0.0]), 35.0, 520.0),
        "the body from below, close": sr.Camera(np.array([0.0, -2000.0, 330.0]), np.array([0.0, 0.0, 330.0]), np.array([0.0, 0.0, -1.0]), 35.0, 210.0),
    }
    marks = [("beam_a", "A", (255, 80, 200)), ("beam_b", "B", (255, 80, 200)), ("collapse_ball", "ball", (120, 200, 255)),
             *[(p.name, "", (255, 230, 90)) for p in points if p.name.startswith("fighter")]]
    tiles = []
    for title, camera in views.items():
        w, h = 1010, 520
        img, _ = view(vertices, faces, normals, shade, camera, w, h)
        tile = Image.fromarray(img)
        draw = ImageDraw.Draw(tile)
        for name, label, colour in marks:
            at = camera.project(np.asarray(by_name[name].position, float)[None, :], w, h)[0]
            x, y = float(at[0]), float(at[1])
            draw.ellipse([x - 6, y - 6, x + 6, y + 6], outline=colour, width=3)
            if label:
                draw.text((x + 9, y - 12), label, fill=colour, font=small)
        draw.text((10, 8), title, fill=(230, 230, 230), font=small)
        tiles.append(tile)

    sheet = Image.new("RGB", (2040, 2090), (18, 18, 22))
    draw = ImageDraw.Draw(sheet)
    draw.text((20, 14), "Shadow battlecrab (1 000 m): the two beam mouths' arcs against the hull, the ball's muzzle and the fighters' exits", fill=(240, 240, 240), font=font)
    draw.text((20, 44), "A diagram from the built hull's geometry (rays cast against the drawn mesh). Not from the game's renderer.", fill=(170, 170, 170), font=small)
    for col, mouth in enumerate(("beam_a", "beam_b")):
        x0 = 20 + col * 1010
        sheet.paste(Image.fromarray(maps[mouth][1]), (x0 + 120, 120))
        r = report[mouth]
        what = ("mouth A, the body's front, starting 15 m ahead of the skin; rest: straight ahead" if mouth == "beam_a" else
                "mouth B, the middle of the underside, starting 6 m below the skin; rest: straight down")
        draw.text((x0, 84), what, fill=(255, 150, 220), font=font)
        up_word = "up" if mouth == "beam_a" else "ahead"
        draw.text((x0 + 440, 122), f"{up_word}", fill=(200, 200, 200), font=small)
        draw.text((x0 + 885, 480), "starboard" if mouth == "beam_a" else "port", fill=(200, 200, 200), font=small)
        lines = [f"free inside the {SWING_DEG:.0f} degree swing: {100 * r['free_share_of_swing']:.1f} % of its directions (starting at the skin: {BEFORE[mouth]} %)",
                 f"clear all round up to {r['clear_cone_half_angle_deg']:.0f} degrees off rest; rings at 45, 90, 135 degrees; the rim is straight behind",
                 "blocked by: " + ", ".join(f"{k} {100 * v:.1f} %" for k, v in list(r["blocked_by"].items())[:7])]
        for k, line in enumerate(lines):
            draw.text((x0, 890 + 26 * k), line, fill=(220, 220, 220), font=small)
    legend = [("free", FREE), ("past the swing", OUT_OF_SWING), ("body", BODY_COLOUR), *[(k, v) for k, v in SECTION_COLOUR.items()]]
    for k, (name, colour) in enumerate(legend):
        draw.rectangle([20 + 200 * k, 980, 44 + 200 * k, 1004], fill=colour, outline=(200, 200, 200))
        draw.text((52 + 200 * k, 981), name, fill=(220, 220, 220), font=small)
    for k, tile in enumerate(tiles):
        sheet.paste(tile, (5 + (k % 2) * 1015, 1030 + (k // 2) * 525))
    draw.text((20, 2084 - 4), "", fill=(0, 0, 0))
    sheet.save(args.out / "beam_sheet.png")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
