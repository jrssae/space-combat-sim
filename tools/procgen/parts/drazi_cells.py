"""The glowing cells of the Drazi drives and bulbs, in the manner of the show's Sunhawk: uneven patches of light in a darker web. The pattern is
our own: cells round points strewn in space, cut by the skin they are painted on."""

from __future__ import annotations

import dataclasses

import numpy as np

from .centauri_primus_marks import _hash, _noise


@dataclasses.dataclass(frozen=True)
class Cells:
    """How big the cells are, half the web's width, how soft and how ragged its edge is (m), and the share of cells the web has grown over."""

    size_m: float
    web_half_m: float
    soft_m: float
    ragged_m: float
    ragged_size_m: float
    closed: float = 0.12

    def cover(self, p: np.ndarray) -> np.ndarray:
        """How deep each point lies in a cell, 0 in the web to 1."""
        q = p * np.array([1.0, 1.0, 0.8]) / self.size_m
        low = np.floor(q).astype(np.int64)
        first, second = np.full(len(p), 1e9), np.full(len(p), 1e9)
        seed_1, seed_2 = np.zeros((len(p), 3)), np.zeros((len(p), 3))
        closed = np.zeros(len(p))
        for step in np.ndindex(3, 3, 3):
            cell = low + np.array(step) - 1
            seed = cell + np.stack([0.1 + 0.8 * _hash(*cell.T, np.full(len(p), 81 + k)) for k in range(3)], axis=1)
            far = ((q - seed) ** 2).sum(axis=1)
            nearest, next_one = far < first, (far >= first) & (far < second)
            second = np.where(nearest, first, np.where(next_one, far, second))
            seed_2 = np.where(nearest[:, None], seed_1, np.where(next_one[:, None], seed, seed_2))
            first = np.where(nearest, far, first)
            seed_1 = np.where(nearest[:, None], seed, seed_1)
            closed = np.where(nearest, _hash(*cell.T, np.full(len(p), 91)), closed)
        apart = np.sqrt(((seed_2 - seed_1) ** 2).sum(axis=1))
        edge_m = self.size_m * (second - first) / (2.0 * apart)
        ragged = self.ragged_m * (_noise(p, self.ragged_size_m, 7) - 0.5)
        return np.clip((edge_m + ragged - self.web_half_m) / self.soft_m, 0.0, 1.0) * (closed > self.closed)


__all__ = ["Cells"]
