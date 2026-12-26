"""The Panama's bridge (``ea_bridge.py``): in the bow spine, behind the upright face that stands recessed over the tapered nose. The pilot looks
out over the nose. Two ribs slant down from that face to the nose's tip: they are the window's own bars, which the bridge's mullion stands for inside.

From outside nothing changes: the face and the ribs wear their own paint under names the cockpit view leaves out (``named``).
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import replace

import numpy as np

from ..core.geometry import Mesh
from . import ea_bridge
from .ea_bridge import CABIN_LAMP, SPEC, Windows

EYE = (-10.08, 2.27, 5.73)  # in the spine's middle, close under its roof, so the nose stays low in the view
SCALE = 0.27  # the hull's meters in a cabin meter
WINDOWS = Windows(
    main=((-0.98, -0.215), (0.42, -0.195), (0.525, 0.46), (-0.55, 0.46), (-0.80, 0.31)),
    second=((0.565, -0.195), (1.21, -0.215), (1.14, 0.33), (0.645, 0.33)),
    mullion=(0.422, 0.647),
    grid=(0.80, 0.43, 1.20, 0.67),
)
FACE_Z = (5.38, 5.44)  # the recessed face lies between these
RIBS = (((-10.89, 0.08, 0.03), (-10.66, 2.57, 5.49)), ((-9.51, 0.08, 0.03), (-9.28, 2.57, 5.49)))  # and each rib between these corners


def named(mesh: Mesh) -> Mesh:
    """The bow spine with its recessed face and its ribs under ``canopy`` names, the paint as it was."""
    tris = mesh.vertices[mesh.faces]
    window = (tris[..., 2].min(axis=1) > FACE_Z[0]) & (tris[..., 2].max(axis=1) < FACE_Z[1])
    for low, high in RIBS:
        window |= ((tris > low) & (tris < high)).all(axis=(1, 2))
    materials, index = list(mesh.materials), mesh.face_material.copy()
    for k in np.unique(mesh.face_material[window]):
        paint = mesh.materials[k]
        index[window & (mesh.face_material == k)] = len(materials)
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
