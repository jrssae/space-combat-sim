"""The openings a small craft's main exhaust leaves by, as its hardpoints give them (``mouths[]``; ``src/ship/nozzle_mouth.gd`` reads them).

Only a craft whose openings are not one round nozzle a pod has them: a slot, an oval, twin bores, a bell two pods share, a nozzle no pod
stands for. They are the plumes' alone; the thrust acts at ``pods[]``. A craft with any lists every opening its main nozzles feed."""

from __future__ import annotations

from collections.abc import Sequence
from typing import Any

import numpy as np

BOTH = ("l", "r")


def _r(v: Any) -> list[float]:
    return [round(float(x), 5) + 0.0 for x in np.asarray(v, dtype=float).reshape(-1)]


def mouth(name: str, position: Any, half_m: Sequence[float], pods: Sequence[str], corner_m: float | None = None, taper: float = 1.0,
          up: Sequence[float] = (0.0, 1.0, 0.0), exhaust: Sequence[float] = (0.0, 0.0, 1.0)) -> dict[str, Any]:
    """One opening at ``position`` (the hardpoints' frame), ``half_m`` half its width and half its height, fed by the main nozzles of ``pods``.
    An oval, or with ``corner_m`` a rectangle with corners of that radius; ``taper``: its right end's height over its left end's, seen from
    astern; ``up``: the way its height runs."""
    out: dict[str, Any] = {"name": name, "position": _r(position), "exhaust": _r(exhaust), "half_m": _r(half_m), "of": [f"{pod}_main" for pod in pods]}
    if corner_m is not None:
        out["corner_m"] = round(float(corner_m), 5)
    if taper != 1.0:
        out["taper"] = round(float(taper), 5)
    if tuple(up) != (0.0, 1.0, 0.0):
        out["up"] = _r(up)
    return out


def outline(entry: dict[str, Any], points: int = 12) -> np.ndarray:
    """The outline of a hardpoints' mouth in the ship's (x, y), seen from astern: the shape ``NozzleMouth.outline`` gives its plume."""
    half = np.asarray(entry["half_m"], dtype=float)
    if "corner_m" not in entry:
        a = 2.0 * np.pi * np.arange(4 * points) / (4 * points)
        flat = np.column_stack([np.cos(a), np.sin(a)]) * half
    else:
        corner = min(float(entry["corner_m"]), float(half.min()))
        rows = []
        for quarter, toward in enumerate(((1.0, 1.0), (-1.0, 1.0), (-1.0, -1.0), (1.0, -1.0))):
            a = 0.5 * np.pi * (quarter + np.arange(points) / (points - 1))
            rows.append(np.array(toward) * (half - corner) + corner * np.column_stack([np.cos(a), np.sin(a)]))
        flat = np.concatenate(rows)
        taper = float(entry.get("taper", 1.0))
        flat[:, 1] *= (2.0 + 2.0 * (taper - 1.0) * 0.5 * (flat[:, 0] / half[0] + 1.0)) / (1.0 + taper)
    up = np.asarray(entry.get("up", (0.0, 1.0, 0.0)), dtype=float)[:2]
    up = up / np.linalg.norm(up)
    return np.asarray(entry["position"], dtype=float)[:2] + flat[:, :1] * np.array([up[1], -up[0]]) + flat[:, 1:] * up
