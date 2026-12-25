"""The inside of a hollow hull, taken as solid before a far mesh is cut (``FarCare.hollow``, Babylon 5's drum).

A drum drawn as one thin sheet with open ends lets the grid's outside in through them. Its far skin then has an inner wall a few meters
behind the outer one: half the triangles go to what nobody sees, and wherever the sheet falls between two nodes the skin has a hole into
the dark. Here only what can be seen from beside the hull is outside; a node whose every line of sight ends on the hull is inside."""

from __future__ import annotations

import math

import numpy as np

AROUND = 16  # lines of sight round the hull's length
LEANS = (-1.0, -0.5, 0.0, 0.5, 1.0)  # how far each leans along the length; steeper ones only look in at the open ends
LENGTH_AXIS = 2


def _seen_along(free: np.ndarray, way: np.ndarray) -> np.ndarray:
    """The ``free`` nodes from which the grid's border is reached going ``way``."""
    lead = int(np.argmax(np.abs(way)))
    others = [k for k in range(3) if k != lead]
    planes = np.moveaxis(free, lead, 0)
    out = np.zeros_like(planes)
    count = len(planes)
    order = range(count - 1, -1, -1) if way[lead] > 0.0 else range(count)
    slope = way[others] / abs(way[lead])
    ahead, gone = np.ones(planes.shape[1:], dtype=bool), np.zeros(2, dtype=np.int64)
    for step, k in enumerate(order):
        now = np.rint(slope * step).astype(np.int64)
        out[k] = planes[k] & _moved(ahead, now - gone)
        ahead, gone = out[k], now
    return np.moveaxis(out, 0, lead)


def _moved(plane: np.ndarray, by: np.ndarray) -> np.ndarray:
    """``plane`` read ``by`` nodes further on (each -1, 0 or 1), free past its border."""
    padded = np.pad(plane, 1, constant_values=True)
    a, b = 1 + int(by[0]), 1 + int(by[1])
    return padded[a:a + plane.shape[0], b:b + plane.shape[1]]


def in_sight(blocked: np.ndarray) -> np.ndarray:
    """The nodes of the grid, none of them ``blocked``, that something beside the hull can see."""
    free = ~blocked
    seen = np.zeros_like(blocked)
    for turn in range(AROUND):
        angle = 2.0 * math.pi * turn / AROUND
        for lean in LEANS:
            seen |= _seen_along(free, np.array([math.cos(angle), math.sin(angle), lean]))
    return seen


__all__ = ["in_sight"]
