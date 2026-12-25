"""The Skylark's bridge (``ea_bridge.py``): the raised wedge on the capsule's back, glazed all round its front. The pilot looks out over the
capsule's nose through two big panes, the second to starboard."""

from __future__ import annotations

from collections.abc import Sequence

import numpy as np

from ..core.geometry import Mesh
from . import ea_bridge
from .ea_bridge import CABIN_LAMP, SPEC, Windows

EYE = (-0.2, 3.86, 12.75)  # close under the wedge's roof, so the capsule's own back stays low in the view
SCALE = 0.26  # the hull's meters in a cabin meter
WINDOWS = Windows(
    main=((-0.98, -0.215), (0.42, -0.195), (0.525, 0.48), (-0.55, 0.48), (-0.80, 0.31)),
    second=((0.565, -0.195), (1.21, -0.215), (1.14, 0.33), (0.645, 0.33)),
    mullion=(0.422, 0.647),
    grid=(0.80, 0.43, 1.20, 0.67),
)


def interior() -> Mesh:
    """The bridge round the eye, in cabin meters."""
    return ea_bridge.interior(WINDOWS)


def lit(eye: Sequence[float] | np.ndarray) -> tuple[Mesh, np.ndarray]:
    """The bridge where it stands in the hull, with its baked light."""
    return ea_bridge.lit(WINDOWS, eye, SCALE)


def cabin(eye: np.ndarray) -> tuple[Mesh, np.ndarray, dict[str, dict]]:
    """The bridge for the asset's builder: its mesh, its light and its screens."""
    return ea_bridge.cabin(WINDOWS, eye, SCALE)


__all__ = ["CABIN_LAMP", "EYE", "SCALE", "SPEC", "WINDOWS", "cabin", "interior", "lit"]
