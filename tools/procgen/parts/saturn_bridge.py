"""The Saturns' bridge (``ea_bridge.py``), the same on all five hulls: in the command disc's rim, behind the port one of its two front windows. The pilot
looks out through that window's own opening; the second of the bridge's panes lies to port, along the same window.

From outside nothing changes: the panes and the disc's inner faces that would stand in the cabin wear their own paints under names the
cockpit view leaves out (``named``).
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import replace

import numpy as np

from ..core.geometry import Mesh
from . import ea_bridge
from .ea_bridge import CABIN_LAMP, SPEC, Windows

EYE = (-1.35, -0.06, 6.95)
SCALE = 0.32  # the hull's meters in a cabin meter
WINDOWS = Windows(
    main=((-0.50, -0.215), (0.42, -0.205), (0.515, 0.41), (-0.36, 0.355), (-0.50, 0.24)),
    second=((0.565, -0.205), (1.22, -0.235), (1.16, 0.45), (0.660, 0.41)),
    mullion=(0.422, 0.647),
    grid=(-1.20, 0.36, -0.72, 0.64),
    mirrored=True,
)
PANE_X, PANE_Z = (0.8, 2.6), 6.4  # the two front windows: between these widths, ahead of this
CABIN = ((0.75, 1.95), (-0.40, 0.31), (6.5, 7.6))  # the space the cabin takes, on either side: width, height, length
SAMPLES = 24


def named(mesh: Mesh) -> Mesh:
    """The disc with its bridge windows and the faces standing in the cabin under ``canopy`` names, their paints as they were."""
    tris = mesh.vertices[mesh.faces]
    a, b = (g.reshape(-1) for g in np.meshgrid(np.linspace(0.0, 1.0, SAMPLES), np.linspace(0.0, 1.0, SAMPLES)))
    a, b = a[a + b <= 1.0], b[a + b <= 1.0]
    points = np.einsum("kc,tcx->tkx", np.column_stack([1.0 - a - b, a, b]), tris)
    points[..., 0] = np.abs(points[..., 0])
    inside = np.logical_and.reduce([(points[..., k] > lo) & (points[..., k] < hi) for k, (lo, hi) in enumerate(CABIN)]).any(axis=1)
    lit = np.array([m.emissive_strength > 0.0 for m in mesh.materials])[mesh.face_material]
    x, z = np.abs(tris[..., 0]), tris[..., 2]
    panes = lit & (x.min(axis=1) > PANE_X[0]) & (x.max(axis=1) < PANE_X[1]) & (z.max(axis=1) < PANE_Z)
    renamed, materials, index = panes | inside, list(mesh.materials), mesh.face_material.copy()
    for k in np.unique(mesh.face_material[renamed]):
        paint = mesh.materials[k]
        index[renamed & (mesh.face_material == k)] = len(materials)
        materials.append(replace(paint, name=paint.name.replace("_", "_canopy_", 1)))
    return replace(mesh, face_material=index, materials=tuple(materials))


def interior() -> Mesh:
    """The bridge round the eye, in cabin meters."""
    return ea_bridge.interior(WINDOWS)


def lit(eye: Sequence[float] | np.ndarray) -> tuple[Mesh, np.ndarray]:
    """The bridge where it stands in the hull, with its baked light."""
    return ea_bridge.lit(WINDOWS, eye, SCALE)


def cabin(eye: np.ndarray) -> tuple[Mesh, np.ndarray, dict[str, dict]]:
    """The bridge for the asset's builder: its mesh, its light and its screens."""
    return ea_bridge.cabin(WINDOWS, eye, SCALE)


__all__ = ["CABIN_LAMP", "EYE", "SCALE", "SPEC", "WINDOWS", "cabin", "interior", "lit", "named"]
