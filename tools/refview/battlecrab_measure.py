"""Measures the Shadow battlecrab's reference model into its spec (docs/howto-capital-ship.md, section 4): the 20 limbs'
center lines and radii, tip to shoulder, and the body's box.

The model ("VGer", CC BY-SA, ``assets/source/shadow_battlecrab``) is two closed shells of faceted tubes. Each limb is walked
from its tip inward: the mesh is cut by a plane square to the limb, the loop round the walker is the limb's section there
(its middle, its two half sizes and the way its wider one lies), and the walk stops where the limb runs into another tube
(the loop's area jumps) or the loop no longer closes. What lies inboard of the stops is the body, which the generator takes
from the model itself.

Writes ``tools/procgen/parts/shadow_battlecrab_data/limbs.json`` at 1 000 m across, in the ship's frame (x starboard, y up
from the middle of the model's box, z aft from the foremost tip). Only the starboard limbs are written; port mirrors x.

    python3 -m tools.refview.battlecrab_measure [--stl PATH]
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

import numpy as np

from . import hull_measure, refview

ROOT = Path(__file__).resolve().parents[2]
STL = ROOT / "assets" / "source" / "shadow_battlecrab" / "Shadow_Battlecrab_3_sizes.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "shadow_battlecrab_data" / "limbs.json"
LICENCE = "CC BY-SA: measured from 'Shadow Battlecrab' by VGer, https://www.thingiverse.com/thing:40536 (docs/third-party.md)"
SPAN_M = 1000.0
AXES = ("+x", "+z", "-y")  # the file's right, up and aft
STEP_M = 4.0
REACH = 3.2  # of the last section's size: how far round the walker the mesh is cut
DEBUG = False
JUMP = 1.45  # a section this many times its predecessor's area has run into another tube
NAMES = ("crossbar arm", "long forward spine", "forward spine", "short side spine", "long curved arm", "forward spine", "forward spine",
         "leg", "leg", "lowest leg")
# The starboard tips, in stage 0's order (reports/M10-T35/measurements.md).
TIPS = ((461.8, 90.6, 403.6), (317.8, 77.5, 0.6), (166.0, 86.8, 21.0), (266.2, 79.0, 252.8), (500.0, -86.8, 316.8), (188.4, 12.8, 73.1),
        (114.6, 18.3, 72.6), (241.7, -9.1, 242.3), (147.9, -26.6, 210.9), (218.7, -99.6, 228.6))


def load(path: Path = STL) -> tuple[np.ndarray, float]:
    """The model's triangles in the ship's frame at 1 000 m across, and its bow-to-stern length."""
    raw, _ = refview.read_stl(path)
    ext = np.ptp(raw.reshape(-1, 3), axis=0)
    length = SPAN_M * float(ext[1] / ext[0])
    tris, _ = refview.to_ship_frame(raw, refview.file_rotation(*AXES), length)
    return tris, length


def cut(tris: np.ndarray, at: np.ndarray, way: np.ndarray) -> np.ndarray:
    """The segments, ``(n, 2, 3)``, where the plane through ``at`` square to ``way`` cuts the triangles."""
    d = (tris - at) @ way
    out = []
    for a, b, c in ((0, 1, 2), (1, 2, 0), (2, 0, 1)):
        # The corner ``a`` alone on its side of the plane: the plane leaves by the two edges from it.
        lone = (d[:, a] > 0.0) != (d[:, b] > 0.0)
        lone &= (d[:, a] > 0.0) != (d[:, c] > 0.0)
        t = tris[lone]
        da, db, dc = d[lone, a], d[lone, b], d[lone, c]
        p = t[:, a] + (da / (da - db))[:, None] * (t[:, b] - t[:, a])
        q = t[:, a] + (da / (da - dc))[:, None] * (t[:, c] - t[:, a])
        out.append(np.stack([p, q], axis=1))
    return np.concatenate(out)


def loop_at(segments: np.ndarray, at: np.ndarray) -> tuple[np.ndarray, bool]:
    """The segments of the loop nearest ``at``, and whether it closes (every end met twice)."""
    if len(segments) == 0:
        return segments, False
    ends, ids = np.unique(segments.reshape(-1, 3).round(3), axis=0, return_inverse=True)
    ids = ids.reshape(-1, 2)
    real = ids[:, 0] != ids[:, 1]  # a sliver's cut is a segment of no length
    segments, ids = segments[real], ids[real]
    label = np.arange(len(ends))
    while True:  # the least end number of each loop spreads along it
        low = np.minimum(label[ids[:, 0]], label[ids[:, 1]])
        nxt = label.copy()
        np.minimum.at(nxt, ids[:, 0], low)
        np.minimum.at(nxt, ids[:, 1], low)
        if np.array_equal(nxt, label):
            break
        label = nxt
    middle = segments.mean(axis=1)
    mine = label[ids[int(np.argmin(np.linalg.norm(middle - at, axis=1))), 0]]
    keep = label[ids[:, 0]] == mine
    closed = bool(np.all(np.bincount(ids[keep].reshape(-1), minlength=len(ends))[np.unique(ids[keep])] == 2))
    return segments[keep], closed


def section(loop: np.ndarray, way: np.ndarray) -> dict:
    """A closed loop's middle, area and the ellipse of the same second moments: its half sizes and its wider one's way."""
    ref = np.array([0.0, 1.0, 0.0]) if abs(way[1]) < 0.9 else np.array([1.0, 0.0, 0.0])
    u = np.cross(ref, way)
    u /= np.linalg.norm(u)
    v = np.cross(way, u)
    origin = loop.reshape(-1, 3).mean(axis=0)
    a = np.stack([(loop[:, 0] - origin) @ u, (loop[:, 0] - origin) @ v], axis=1)
    b = np.stack([(loop[:, 1] - origin) @ u, (loop[:, 1] - origin) @ v], axis=1)
    cross = a[:, 0] * b[:, 1] - a[:, 1] * b[:, 0]
    cross = np.abs(cross)  # the segments are in no order; a tube's section is star-shaped about its middle, so every fan triangle counts
    area = 0.5 * float(cross.sum())
    centre = ((a + b) * cross[:, None]).sum(axis=0) / (6.0 * area)
    a, b = a - centre, b - centre
    ixx = float((cross * (a[:, 0] ** 2 + a[:, 0] * b[:, 0] + b[:, 0] ** 2)).sum()) / 12.0
    iyy = float((cross * (a[:, 1] ** 2 + a[:, 1] * b[:, 1] + b[:, 1] ** 2)).sum()) / 12.0
    ixy = float((cross * (a[:, 0] * b[:, 1] + 2.0 * a[:, 0] * a[:, 1] + 2.0 * b[:, 0] * b[:, 1] + b[:, 0] * a[:, 1])).sum()) / 24.0
    values, vectors = np.linalg.eigh(np.array([[ixx, ixy], [ixy, iyy]]) / area)
    wide = vectors[:, 1]
    return {"at": origin + centre[0] * u + centre[1] * v, "area": area, "half": (2.0 * float(np.sqrt(values[1])), 2.0 * float(np.sqrt(values[0]))),
            "wide": wide[0] * u + wide[1] * v}


def walk(tris: np.ndarray, tip: np.ndarray) -> list[dict]:
    """A limb's sections from its tip inward, ``STEP_M`` apart."""
    points = tris.reshape(-1, 3)
    touching = tris[(np.linalg.norm(tris - tip, axis=2) < 1.5).any(axis=1)].reshape(-1, 3)
    # The limb sets off from its tip along its end faces' longest reach; a limb cut square has no such face, and sets off
    # towards the middle of the mesh round its tip.
    end = np.unique(touching[np.linalg.norm(touching - tip, axis=1) < 12.0].round(3), axis=0)
    tip = end[np.linalg.norm(end - tip, axis=1) < 2.0 * np.linalg.norm(end - tip, axis=1).mean() + 1e-9].mean(axis=0) if len(end) > 2 else tip
    starts = [touching[np.argmax(np.linalg.norm(touching - tip, axis=1))] - tip, points[np.linalg.norm(points - tip, axis=1) < 25.0].mean(axis=0) - tip]

    def cut_at(at: np.ndarray, way: np.ndarray, reach: float) -> dict | None:
        segments = cut(tris, at, way)  # every triangle: a limb's facets are far longer than it is wide
        loop, closed = loop_at(segments[np.linalg.norm(segments.mean(axis=1) - at, axis=1) < 3.0 * reach], at)
        if not closed or len(loop) < 3 or np.linalg.norm(loop.reshape(-1, 3) - at, axis=1).max() > reach:
            return None
        return section(loop, way)

    way = next((w for w in (v / np.linalg.norm(v) for v in starts) if cut_at(tip + 2.0 * w, w, 12.0) is not None), None)
    if way is None:
        raise ValueError(f"no limb found at the tip {tip}")
    end, at, size, out = tip, tip + 2.0 * way, 6.0, []
    for _ in range(400):
        reach = max(REACH * size, 12.0)
        found = None
        for _ in range(3):  # settle the plane on the limb: its middle and its way
            found = cut_at(at, way, reach)
            if found is None:
                break
            ahead = cut_at(found["at"] + 2.0 * way, way, reach) if not out else None
            fresh = found["at"] - out[-1]["at"] if out else (ahead["at"] - found["at"] if ahead else way)
            way = fresh / np.linalg.norm(fresh)
            at = found["at"]
        if found is None:
            if DEBUG: print('  stop: no closed loop at', at.round(1))
            break
        if out and found["area"] > JUMP * out[-1]["area"] * max(1.0, (1.0 + STEP_M / (8.0 * size)) ** 2):
            if DEBUG: print('  stop: area jump', round(found['area'], 1), 'after', round(out[-1]['area'], 1), 'at', at.round(1))
            break
        found["way"] = way.copy()
        out.append(found)
        size = max(found["half"])
        at = at + STEP_M * way
    if out:  # the limb's own end, with the size of the first section inside it
        out.insert(0, {**out[0], "at": end + ((out[0]["at"] - end) @ out[0]["way"] - 2.0) * out[0]["way"] + 0.0 * end})
    return out


def measure(path: Path = STL) -> dict:
    tris, length = load(path)
    points = tris.reshape(-1, 3)
    limbs = []
    for number, (name, tip) in enumerate(zip(NAMES, TIPS, strict=True), start=1):
        sections = walk(tris, np.asarray(tip))
        arc = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff([s["at"] for s in sections], axis=0), axis=1))])
        limbs.append({"limb": number, "what": name, "length_m": round(float(arc[-1]), 1), "stations": [
            {"s": round(float(a), 2), "at": [round(float(c), 2) for c in s["at"]], "half": [round(h, 2) for h in s["half"]],
             "wide": [round(float(c), 3) for c in s["wide"]]} for a, s in zip(arc, sections, strict=True)]})
    return {"frame": "x starboard, y up from the middle of the model's box, z aft from the foremost tip; metres at 1 000 m across",
            "span_m": SPAN_M, "length_m": round(length, 2), "height_m": round(float(np.ptp(points[:, 1])), 2),
            "box": [[round(float(c), 2) for c in points.min(axis=0)], [round(float(c), 2) for c in points.max(axis=0)]],
            "step_m": STEP_M, "limbs": limbs}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--stl", type=Path, default=STL)
    args = parser.parse_args(argv)
    table = measure(args.stl)
    hull_measure.write_table(OUT, table, LICENCE)
    for limb in table["limbs"]:
        st = limb["stations"]
        print(f"limb {limb['limb']:2d} {limb['what']:20s} {limb['length_m']:6.1f} m, {len(st)} stations, tip half {st[0]['half']}, "
              f"shoulder half {st[-1]['half']} at {st[-1]['at']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
