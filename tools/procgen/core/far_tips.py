"""The points a far mesh's thinning leaves in place on a hull with long blades and stalks (``far_mesh.FarCare.hold_tips``)."""
from __future__ import annotations

import math

import numpy as np

TIP_DIRECTIONS = 300  # ways out a hull's outermost points are looked for: about 12 degrees apart
TIP_REACH, TIP_SPACING = 1.0 / 13.0, 1.0 / 50.0  # round each tip a point in every cell of this size is held too, in shares of the hull's longest side


def outermost(vertices: np.ndarray) -> np.ndarray:
    """The vertices that stand furthest out in ``TIP_DIRECTIONS`` directions spread evenly over the sphere: a hull's tips."""
    k = np.arange(TIP_DIRECTIONS) + 0.5
    up = 1.0 - 2.0 * k / TIP_DIRECTIONS
    round_, turn = np.sqrt(1.0 - up * up), math.pi * (1.0 + math.sqrt(5.0)) * k
    directions = np.stack([round_ * np.cos(turn), up, round_ * np.sin(turn)], axis=1)
    return np.unique([int(np.argmax(vertices @ d)) for d in directions])


def held_points(vertices: np.ndarray) -> np.ndarray:
    """What the thinning leaves in place on a hull with long blades: its tips, and near each a point in every ``TIP_SPACING`` cell, else a
    blade keeps its tip and loses its edge just below it."""
    tips = outermost(vertices)
    size = float(np.ptp(vertices, axis=0).max())
    near = np.zeros(len(vertices), dtype=bool)
    for tip in vertices[tips]:
        near |= np.linalg.norm(vertices - tip, axis=1) < TIP_REACH * size
    near_ids = np.flatnonzero(near)
    _, first = np.unique(np.floor(vertices[near_ids] / (TIP_SPACING * size)).astype(int), axis=0, return_index=True)
    return np.union1d(tips, near_ids[first])
