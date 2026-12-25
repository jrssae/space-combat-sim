"""How the Drazi Stormfalcon's hull is unwrapped. Its body, wings and pods are long curved shells whose charts would leave most of their boxes
in the atlas empty. So the packer's charts are parted into cells along the ship and across it, and each is turned to lie snug in its box:
the same atlas then holds a finer texel."""

from __future__ import annotations

import dataclasses

import numpy as np

from ..core.geometry import Mesh
from ..core.uv_atlas import charts_of

CELL_M = (70.0, 90.0)  # a cell's size across the ship and along it
LARGE_M = 60.0  # charts shorter than this stay whole
CHART_TURNS = 24  # how many ways round a chart is tried in its box
_TURN = 0.5 * np.pi * np.arange(CHART_TURNS) / CHART_TURNS
_COS, _SIN = np.cos(_TURN), np.sin(_TURN)


def _snug(uv: np.ndarray) -> np.ndarray:
    """A chart's corners turned to fill their box best, its long side across."""
    flat = uv.reshape(-1, 2)
    across, along = np.outer(_COS, flat[:, 0]) - np.outer(_SIN, flat[:, 1]), np.outer(_SIN, flat[:, 0]) + np.outer(_COS, flat[:, 1])
    w, h = np.ptp(across, axis=1), np.ptp(along, axis=1)
    k = int(np.argmin(w * h))
    turned = np.stack([across[k], along[k]], axis=1) if w[k] >= h[k] else np.stack([-along[k], across[k]], axis=1)
    return turned.reshape(uv.shape)


def charted(mesh: Mesh) -> Mesh:
    """The mesh with charts of its own."""
    middle = mesh.vertices[mesh.faces].mean(axis=1)[:, [0, 2]]
    cells = np.floor(middle / np.array(CELL_M) + 0.5).astype(np.int64)
    face_uv, face_chart, count = np.zeros((len(mesh.faces), 3, 2)), np.zeros(len(mesh.faces), dtype=np.int64), 0
    for chart in charts_of(mesh):
        group = np.zeros(len(chart.faces), dtype=np.int64)
        if max(chart.size_m) > LARGE_M:
            _, group = np.unique(cells[chart.faces], axis=0, return_inverse=True)
            group = group.reshape(-1)
        for g in range(int(group.max()) + 1):
            mine = group == g
            face_uv[chart.faces[mine]] = _snug(chart.uv_m[mine])
            face_chart[chart.faces[mine]] = count
            count += 1
    return dataclasses.replace(mesh, face_uv=face_uv, face_chart=face_chart)


__all__ = ["CELL_M", "charted"]
