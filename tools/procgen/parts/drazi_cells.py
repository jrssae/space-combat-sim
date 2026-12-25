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
    along: float = 0.8  # how much shorter the pattern is drawn along the ship: 0.5 makes the cells twice as long as wide
    strewn: float = 0.8  # how far a cell's point may stray, as a share of a cell: less makes the cells more alike in size
    round_m: float = 0.0  # how much a cell's corners are rounded off

    def cover(self, p: np.ndarray) -> np.ndarray:
        """How deep each point lies in a cell, 0 in the web to 1."""
        q = p * np.array([1.0, 1.0, self.along]) / self.size_m
        low = np.floor(q).astype(np.int64)
        first, second = np.full(len(p), 1e9), np.full(len(p), 1e9)
        seed_1, seed_2 = np.zeros((len(p), 3)), np.zeros((len(p), 3))
        closed = np.zeros(len(p))
        for step in np.ndindex(3, 3, 3):
            cell = low + np.array(step) - 1
            seed = self._seed(cell)
            far = ((q - seed) ** 2).sum(axis=1)
            nearest, next_one = far < first, (far >= first) & (far < second)
            second = np.where(nearest, first, np.where(next_one, far, second))
            seed_2 = np.where(nearest[:, None], seed_1, np.where(next_one[:, None], seed, seed_2))
            first = np.where(nearest, far, first)
            seed_1 = np.where(nearest[:, None], seed, seed_1)
            closed = np.where(nearest, _hash(*cell.T, np.full(len(p), 91)), closed)
        apart = np.sqrt(((seed_2 - seed_1) ** 2).sum(axis=1))
        edge_m = self.size_m * (second - first) / (2.0 * apart)
        if self.round_m > 0.0:
            edge_m = self._rounded(q, low, seed_1, first)
        ragged = self.ragged_m * (_noise(p, self.ragged_size_m, 7) - 0.5)
        return np.clip((edge_m + ragged - self.web_half_m) / self.soft_m, 0.0, 1.0) * (closed > self.closed)

    def _seed(self, cell: np.ndarray) -> np.ndarray:
        """The point one cell of the grid grows round."""
        return cell + np.stack([0.5 + self.strewn * (_hash(*cell.T, np.full(len(cell), 81 + k)) - 0.5) for k in range(3)], axis=1)

    def _rounded(self, q: np.ndarray, low: np.ndarray, own: np.ndarray, first: np.ndarray) -> np.ndarray:
        """How far (m) each point lies inside its cell, all its sides taken together so that its corners are round."""
        near = np.zeros(len(q))
        for step in np.ndindex(3, 3, 3):
            seed = self._seed(low + np.array(step) - 1)
            apart = np.sqrt(((seed - own) ** 2).sum(axis=1))
            other = apart > 1e-9
            side = self.size_m * (((q - seed) ** 2).sum(axis=1) - first) / (2.0 * np.where(other, apart, 1.0))
            near += np.where(other, np.exp(-side / self.round_m), 0.0)
        return -self.round_m * np.log(near)


__all__ = ["Cells"]
