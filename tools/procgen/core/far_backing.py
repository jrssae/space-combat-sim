"""A back for bare skin, before a far mesh is cut (what a hull hands to ``far_mesh.FarCare.prepare``).

A model may draw a shell on its outer side alone, with nothing behind it. The far mesh's grid then finds no inside there: the skin comes
out as a sieve whose dark back layers show through as dots, and whose holes the thinning cannot take away. Here every sample of such a
shell gets a twin a little behind it that faces the other way, so the shell is a plate and closes on itself. A twin has no surface
(``NO_SURFACE``): it shapes the skin and gives it no paint."""

from __future__ import annotations

import numpy as np

from .far_mesh import NO_SURFACE, VISIBLE_REACH, Samples, _nearest, grid_for, outside

BARE_DEPTHS = (2.0, 3.0)  # cells behind a sample that lie open when its skin has nothing behind it
PLATE_CELLS = 1.5  # the plate's thickness: room for grid nodes inside it, and none of them open


def with_backs(corners: np.ndarray, samples: Samples, cell_m: float) -> Samples:
    """``samples`` of the triangles ``corners`` on a grid of ``cell_m``, and a twin behind each one whose skin is bare."""
    lo, hi = corners.reshape(-1, 3).min(axis=0), corners.reshape(-1, 3).max(axis=0)
    grid = grid_for(lo, hi, cell_m)
    blocked = np.zeros(grid.dims, dtype=bool)
    blocked.reshape(-1)[grid.flat(grid.index(samples.position))] = True
    open_ = outside(blocked).reshape(-1)

    def node(cells: float) -> np.ndarray:
        """The grid node so far behind each sample."""
        return grid.flat(grid.index(samples.position - samples.normal * cells * grid.cell))

    bare = open_[node(BARE_DEPTHS[0])] & open_[node(BARE_DEPTHS[1])]
    # Where another sheet lies close behind, the twin would stand before that one and hide it: none there.
    seen = open_[node(-VISIBLE_REACH[0])] | open_[node(-VISIBLE_REACH[1])]
    sheets = samples.where(seen)
    at = np.flatnonzero(bare)
    twin = np.clip(samples.position[at] - samples.normal[at] * PLATE_CELLS * grid.cell, lo, hi)  # no tip grows past the model's own
    sheet = _nearest(grid, sheets)[1][grid.flat(grid.index(twin))]
    before = np.einsum("ij,ij->i", twin - sheets.position[sheet], sheets.normal[sheet]) > 0.0
    keep = (sheet < 0) | ~before
    bare[at[~keep]] = False
    back = samples.where(bare)
    return Samples(np.concatenate([samples.position, twin[keep]]), np.concatenate([samples.normal, -back.normal]),
                   np.concatenate([samples.uv, back.uv]), np.concatenate([samples.surface, np.full_like(back.surface, NO_SURFACE)]),
                   None if back.area is None else np.concatenate([samples.area, back.area]))


__all__ = ["with_backs"]
