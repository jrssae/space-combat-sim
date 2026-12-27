"""Measures the source model of the transfer station at Io for its generator: the ring's section, the middle's hoops, the tube with its cross-shaped
mouth, the spokes, and where the fittings stand. Writes ``tools/procgen/parts/io_transfer_station_data/outline.json``.

    .venv/bin/python -m tools.refview.io_transfer_station_measure

The file's +z is the mouth's side and its y axis the mouth's long side. The generator's frame looks ahead (-z) out of the mouth with the long side
level: a place (x, y, z) of the file lies at (y, x, -z) there, from the ring's middle, at :data:`SCALE`.
"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np

from ..procgen.core import floating

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "assets" / "source" / "io_transfer_station" / "Io_Transfer_Point.stl"
OUT = ROOT / "tools" / "procgen" / "parts" / "io_transfer_station_data" / "outline.json"
ACROSS_M = 400.0  # over the ring
LICENSE = ("CC BY-NC 4.0 (https://creativecommons.org/licenses/by-nc/4.0/): measured from a third-party reference model by JH1984 "
           "(https://www.thingiverse.com/thing:6750609/), not GPL; attribution in docs/third-party.md, 'Reference-derived data'")


def triangles(path: Path = SOURCE) -> np.ndarray:
    """The model's triangles as the file has them."""
    raw = path.read_bytes()
    if raw.startswith(b"version https://git-lfs"):
        raise FileNotFoundError(f"{path} is only a Git LFS pointer: run git lfs pull")
    count = int(np.frombuffer(raw, "<u4", 1, 80)[0])
    kind = np.dtype([("n", "<f4", 3), ("v", "<f4", (3, 3)), ("a", "<u2")])
    return np.frombuffer(raw, kind, count, 84)["v"].astype(float)


def shells(tris: np.ndarray) -> list[np.ndarray]:
    """The model's closed shells, the ones with most faces first."""
    label = floating.parts(tris)
    order = np.unique(label, return_counts=True)
    return [tris[label == k] for _, k in sorted(zip(-order[1], order[0], strict=True))]


def _round(p: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """How far places lie from the axis, and at what angle, degrees from starboard over the top."""
    return np.sqrt(p[:, 0] ** 2 + p[:, 1] ** 2), np.degrees(np.arctan2(p[:, 1], p[:, 0])) % 360.0


def _one(values: np.ndarray | list[float], digits: int = 1) -> list[float]:
    return [round(float(v), digits) + 0.0 for v in np.atleast_1d(values)]


def _middle_angle(p: np.ndarray) -> float:
    lo, hi = p.min(axis=0), p.max(axis=0)
    return float(np.degrees(np.arctan2(lo[1] + hi[1], lo[0] + hi[0])) % 360.0)


def _side(p: np.ndarray, angle: float) -> np.ndarray:
    """Places seen along the way out at ``angle``: how far out, how far to the side, and along the axis."""
    a = np.radians(angle)
    return np.stack([p[:, 0] * np.cos(a) + p[:, 1] * np.sin(a), -p[:, 0] * np.sin(a) + p[:, 1] * np.cos(a), p[:, 2]], axis=1)


def _centered(parts: list[np.ndarray]) -> list[np.ndarray]:
    """Parts moved sideways together until their middle lies on the axis: the file's middle stands a little beside its ring's."""
    points = np.concatenate(parts)
    off = 0.5 * (points.min(axis=0) + points.max(axis=0)) * (1.0, 1.0, 0.0)
    return [p - off for p in parts]


def _tube_outline(p: np.ndarray) -> list[list[float]]:
    """A quarter of the tube's cross: the widest place at each height, and the height of the middle and of the arms."""
    x, y = np.abs(p[:, 0]), np.abs(p[:, 1])
    middle = float(np.quantile(x[y > 0.95 * y.max()], 0.98))
    arm = float(np.quantile(y[(x > 1.15 * middle) & (x < 1.3 * middle)], 0.98))
    tip = float(np.quantile(y[x > 0.985 * x.max()], 0.98))
    bend = float(np.quantile(x[(y > 0.97 * arm) & (y <= 1.001 * arm)], 0.98))
    return [_one([middle, y.max()]), _one([middle, arm]), _one([bend, arm]), _one([x.max(), tip])]


def measure(tris: np.ndarray) -> dict:
    parts = shells(tris)
    ring = np.concatenate(parts[:2]).reshape(-1, 3)
    middle, size = 0.5 * (ring.min(axis=0) + ring.max(axis=0)), np.ptp(ring, axis=0)
    scale = ACROSS_M / float(size[:2].max())
    placed = [((p.reshape(-1, 3) - middle) * scale)[:, [1, 0, 2]] * (1.0, 1.0, -1.0) for p in parts]
    faces = [len(p) for p in parts]
    r, _ = _round(np.concatenate(placed[:2]))
    z = np.concatenate(placed[:2])[:, 2]
    front, inner = z < z.min() + 0.05, r < r.min() + 0.3
    tube = np.concatenate(_centered(placed[3:6]))
    hoops = _centered([p for p, n in zip(placed, faces, strict=True) if n == faces[6]])
    fittings = [p for p, n in zip(placed, faces, strict=True) if n == faces[10]]
    small = [p for p, n in zip(placed, faces, strict=True) if n < faces[10]]
    spokes = [p for p in small if _round(p)[0].min() < 60.0 and _round(p)[0].max() > 150.0]
    houses = [p for p in small if 60.0 < _round(p)[0].min() and _round(p)[0].max() < 100.0 and np.ptp(p[:, 2]) > 15.0]
    level = 0.5 * (np.min([p.min(axis=0) for p in houses], axis=0) + np.max([p.max(axis=0) for p in houses], axis=0))[0]
    houses = [p - (level, 0.0, 0.0) for p in houses]
    seen = [_side(p, _middle_angle(p)) for p in fittings]
    return {
        "_licence": LICENSE,
        "scale": round(scale, 5),
        "size": _one(np.ptp(np.concatenate(placed), axis=0)),
        "faces": int(sum(faces)),
        "shells": len(parts),
        "ring": {"outer_r": _one(r.max())[0], "front_z": _one(z.min())[0], "front_r": _one(r[front].min())[0], "crest": [*_one(r.min()), *_one(np.median(z[inner]))]},
        "hoops": sorted([[*_one([_round(p)[0].min(), np.quantile(_round(p)[0], 0.9)]), *_one([p[:, 2].min(), p[:, 2].max()])] for p in hoops]),
        "tube": {"z": _one([tube[:, 2].min(), tube[:, 2].max()]), "outline": _tube_outline(tube)},
        "spokes_deg": sorted(_one(_middle_angle(p))[0] for p in spokes),
        "fittings": {"deg": sorted(_one(_middle_angle(p))[0] for p in fittings), "out": _one([seen[0][:, 0].min(), seen[0][:, 0].max()]),
                     "wide": _one(np.ptp(seen[0][:, 1]))[0], "z": _one([seen[0][:, 2].min(), seen[0][:, 2].max()])},
        "houses": sorted([_one(_middle_angle(p))[0], *_one([_side(p, round(_middle_angle(p) / 90.0) * 90.0)[:, k].min() for k in (0, 1, 2)]),
                          *_one([_side(p, round(_middle_angle(p) / 90.0) * 90.0)[:, k].max() for k in (0, 1, 2)])] for p in houses),
    }  # fmt: skip


def main() -> None:
    data = measure(triangles())
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(data, indent=1) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps(data))


if __name__ == "__main__":
    main()
