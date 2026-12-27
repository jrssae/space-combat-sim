"""Measures the outline of the Jadul station's source model for its generator: how deep its blocks hang by their distance from the middle, and
the size of its deck and dome. Writes ``tools/procgen/parts/narn_jadul_data/outline.json``.

    .venv/bin/python -m tools.refview.narn_jadul_measure

The model stands on its dome's side of the file (z up), its middle axis at :data:`MIDDLE`; :data:`SCALE` brings the three arms' tips 3,100 m
apart.
"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "assets" / "source" / "narn_jadul" / "Narn_Jadul_station.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "narn_jadul_data" / "outline.json"
MIDDLE = np.array([59.75, -0.19, 253.4])  # the station's upright axis, and the deck's lower edge, in the file
SCALE = 5.564  # meters a unit
STEP_M, RODS_M = 83.46, 95.0  # how often the depth is read, and how near the axis the thin rods hang
LICENSE = ("CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/): measured from a third-party reference model by Badhaircut55 "
           "(https://www.thingiverse.com/thing:4333199), not GPL; attribution in docs/third-party.md, 'Reference-derived data'")


def triangles(path: Path = SOURCE) -> np.ndarray:
    """The model's triangles in meters: x along the first arm's far side, y across, z up from the deck's lower edge."""
    raw = path.read_bytes()
    if raw.startswith(b"version https://git-lfs"):
        raise FileNotFoundError(f"{path} is only a Git LFS pointer: run git lfs pull")
    count = int(np.frombuffer(raw, "<u4", 1, 80)[0])
    kind = np.dtype([("n", "<f4", 3), ("v", "<f4", (3, 3)), ("a", "<u2")])
    return (np.frombuffer(raw, kind, count, 84)["v"].astype(float) - MIDDLE) * SCALE


def depth(tris: np.ndarray) -> list[list[float]]:
    """The lowest point over all three arms by the distance along an arm, the rods under the middle left out."""
    shares = [(a, b) for a in np.linspace(0, 1, 9) for b in np.linspace(0, 1, 9) if a + b <= 1.0001]
    points = np.concatenate([(1 - a - b) * tris[:, 0] + a * tris[:, 1] + b * tris[:, 2] for a, b in shares])
    points = points[np.hypot(points[:, 0], points[:, 1]) > RODS_M]
    along = np.max([points[:, :2] @ (np.cos(np.radians(a)), np.sin(np.radians(a))) for a in (60.0, 180.0, 300.0)], axis=0)
    out = []
    for s in np.arange(STEP_M, 1671.0, STEP_M):
        near = np.abs(along - s) < 0.5 * STEP_M
        out.append([round(float(s), 1), round(float(points[near, 2].min()), 1)])
    return [*out, [1671.0, -30.0]]


def main() -> None:
    tris = triangles()
    tips = [float((tris.reshape(-1, 3)[:, :2] @ (np.cos(np.radians(a)), np.sin(np.radians(a)))).max()) for a in (60.0, 180.0, 300.0)]
    data = {"_licence": LICENSE, "arm_m": [round(t, 1) for t in tips], "top_m": round(float(tris[..., 2].max()), 1), "depth": depth(tris)}
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(data, indent=1) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps(data))


if __name__ == "__main__":
    main()
