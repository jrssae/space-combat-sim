"""``narn_jadul``'s far mesh: what ``core/far_mesh.py`` is given to cut it from. The walls that hide the joints between its render sections are
left out, and the lit panes are weighed by their size, so rows of windows do not run together into white patches."""

from __future__ import annotations

import numpy as np

from ..core import far_mesh


def care(planes: tuple[float, ...]) -> far_mesh.FarCare:
    """The far mesh's care for a hull cut at ``planes`` (authored z)."""

    def kept(corners: np.ndarray, samples: far_mesh.Samples, _cell_m: float) -> far_mesh.Samples:
        gone = np.zeros(len(samples.position), dtype=bool)
        for plane in planes:
            gone |= (np.abs(samples.position[:, 2] - plane) < 0.05) & (np.abs(samples.normal[:, 2]) > 0.99)
        return samples.where(~gone)

    return far_mesh.FarCare(prepare=kept, by_area=True)


__all__ = ["care"]
