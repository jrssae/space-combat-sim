"""The far mesh of the transfer station at Io: what ``core/far_mesh.py`` is given to cut it from. The masts, a fifth of a pixel wide where it takes over,
are left out, and the lit panes are weighed by their size, so rows of windows do not run together into white patches."""

from __future__ import annotations

import numpy as np

from ..core import far_mesh
from .io_station_back import REACTOR_Z
from .io_station_hub import OUTER
from .io_station_ring import CREST_R

MAST_R, HOUSE_HIGH_M = 7.0, 10.5  # how wide the aft mast's yards are, and how far a house stands over the outer hoop


def _without_masts(_corners: np.ndarray, samples: far_mesh.Samples, _cell_m: float) -> far_mesh.Samples:
    p = samples.position
    r = np.sqrt(p[:, 0] ** 2 + p[:, 1] ** 2)
    aft = (p[:, 2] > REACTOR_Z[1] + 1.5) & (r < MAST_R)
    house = (r > OUTER[1] + HOUSE_HIGH_M) & (r < CREST_R - 20.0) & (np.abs(p[:, 2]) < 25.0)
    return samples.where(~(aft | (house & (np.abs(p[:, 2]) > 3.0))))


CARE = far_mesh.FarCare(prepare=_without_masts, by_area=True)

__all__ = ["CARE"]
