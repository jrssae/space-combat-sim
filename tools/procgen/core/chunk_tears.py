"""How a forward hull tears whose outer hull stands around an inner one (docs/architecture/capital-ships/framework-hulls-damage.md, "What
holds together"). Its damage sections are those two and the tanks below, so cut by section the inner hull slid out through the outer one.

It comes apart in three instead, each leaving with the section it is named by: the **bottom** drops away along the ragged ``seam``, and what is
above tears **across** into a front and a rear half. The inner hull stays whole, with the rear half. A hull with no such bottom only
tears across.

Only + - * / and sqrt on arrays, and an integer hash: the same bits on every machine.
"""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from typing import Any

import numpy as np

from .chunk_groups import SMALL_PART_M, halved, picked, solids, wander
from .chunk_openings import dot
from .glb import GlbPrimitive

RAGGED_M, TURN_M = 6.0, 15.0  # how far a tear wanders to each side of its line, and the length over which it turns
SHAPE_CUT_M = 10.0  # a collision shape that reaches at least this far to both sides of the tear is cut there
NO_SEAM_Y = -1.0e6  # the seam of a hull with no bottom that drops away


Box = tuple[tuple[float, float], tuple[float, float]]  # x from and to, y from and to


def _within(lo: np.ndarray, hi: np.ndarray, box: Box) -> np.ndarray:
    (x0, x1), (y0, y1) = box
    return (lo[..., 0] >= x0) & (hi[..., 0] <= x1) & (lo[..., 1] >= y0) & (hi[..., 1] <= y1)


@dataclass(frozen=True)
class Stumps:
    """Struts whose ends are sunk in the hull behind: they break off there, and the ends stay in it."""

    section: str
    box: Box  # a solid that lies in here is one of the struts
    z: float


@dataclass(frozen=True)
class Tear:
    """Where one hull tears, in its body frame (y up, the bow toward -z)."""

    front: str  # the section the front half leaves with, and those of the rear half and the bottom
    rear: str
    bottom: str  # none ("") for a hull that only tears across
    outer: tuple[str, ...]  # the sections that tear; the others of the three go whole, with the part of their name
    seam_y: float
    across_z: float
    inner: Box  # x and y from and to: what of the outer sections lies in here is the inner hull's
    stumps: Stumps | None = None

    @property
    def sections(self) -> tuple[str, ...]:
        """The sections that come out of it: the front half's, the rear half's, the bottom's, and the one that keeps the stumps."""
        return (self.front, self.rear, *((self.bottom,) if self.bottom else ()), *((self.stumps.section,) if self.stumps else ()))

    def _past(self, at: np.ndarray, strut: bool = False) -> list[np.ndarray]:
        """How far each point lies above the seam and behind the tear across; of a ``strut``, behind the tear and behind where it breaks off."""
        behind = at[:, 2] - RAGGED_M * wander(at[:, 1] + at[:, 0], 2, TURN_M)
        if strut and self.stumps:
            return [behind - self.across_z, behind - self.stumps.z]
        return [at[:, 1] - self.seam_y - RAGGED_M * wander(at[:, 2] + 0.5 * at[:, 0], 1, TURN_M), behind - self.across_z]

    def _part(self, at: np.ndarray, strut: bool = False) -> np.ndarray:
        """The number of the part (as in ``sections``) each point lies in."""
        one, two = self._past(at, strut)
        if strut:
            return np.where(two > 0.0, 3, np.where(one < 0.0, 0, 1))
        return np.where(one < 0.0, 2, np.where(two < 0.0, 0, 1))

    def apart(self, name: str, surfaces: Sequence[GlbPrimitive], origin: np.ndarray) -> tuple[list[GlbPrimitive], np.ndarray]:
        """The surfaces of section ``name``, whose frame's origin lies at ``origin``, cut finer along the tears, and per triangle the number
        of the part it goes to. A small solid is not torn: it goes to one part whole."""
        count = [len(p.indices) // 3 for p in surfaces]
        if name not in self.outer:
            return list(surfaces), np.full(sum(count), self.sections.index(name))
        tris = np.concatenate([p.positions[p.indices].reshape(-1, 3, 3) for p in surfaces]).astype(float) + origin
        solid = solids(tris, np.zeros(len(tris), dtype=np.int64))
        lo, hi = np.full((int(solid.max()) + 1, 3), np.inf), np.full((int(solid.max()) + 1, 3), -np.inf)
        np.minimum.at(lo, solid, tris.min(axis=1))
        np.maximum.at(hi, solid, tris.max(axis=1))
        inner = _within(lo, hi, self.inner)
        home = np.where(inner, 1, self._part(0.5 * (lo + hi)))
        large = ~inner & (np.sqrt(dot(hi - lo, hi - lo)) > SMALL_PART_M)
        struts = large & _within(lo, hi, self.stumps.box) if self.stumps else np.zeros(len(lo), dtype=bool)
        out, goes, first = [], [], 0
        for p, n in zip(surfaces, count, strict=True):
            mine = solid[first:first + n]
            first += n
            for some, strut in ((~struts, False), (struts, True)):
                if not some[mine].any():
                    continue
                torn, part = large[mine[some[mine]]], home[mine[some[mine]]]
                made, cut = halved(picked(p, some[mine]), torn, lambda at, strut=strut: [
                    (past, np.full(len(at), np.inf)) for past in self._past(at + origin, strut)])  # fmt: skip
                part = np.concatenate([part[~torn], np.zeros(int(cut.sum()), dtype=np.int64)])  # what is not cut comes first, in its order
                part[cut] = self._part(made.positions[made.indices].reshape(-1, 3, 3)[cut].astype(float).mean(axis=1) + origin, strut)
                out.append(made)
                goes.append(part)
        return out, np.concatenate(goes)

    def halves(self, shape: Mapping[str, Any]) -> tuple[list[list[float]], list[list[float]]] | None:
        """The corners of the two halves of a collision shape (a convex hull, in the body frame) that the tear across parts; None for one that
        goes to one part whole."""
        if shape["type"] != "hull":
            return None
        points = np.asarray(shape["points"], dtype=float)
        lo, hi, behind = points.min(axis=0), points.max(axis=0), points[:, 2] - self.across_z
        if hi[1] <= self.seam_y or bool(_within(lo, hi, self.inner)) or min(-behind.min(), behind.max()) < SHAPE_CUT_M:
            return None
        one, two = np.nonzero((behind[:, None] < 0.0) & (behind[None, :] > 0.0))
        share = behind[one] / (behind[one] - behind[two])
        on = points[one] + (points[two] - points[one]) * share[:, None]
        front, rear = (np.unique(np.round(np.concatenate([points[side], on]), 3) + 0.0, axis=0).tolist() for side in (behind < 0.0, behind > 0.0))
        return front, rear


TEARS: Mapping[str, Tear] = {
    # The launch bay's tube and the command block round it are the inner hull; the shields, which the bow's cross wall joins, the outer one.
    "ea_omega": Tear("bow", "bridge", "fuel", ("bow",), -66.0, -532.0, ((-40.0, 40.0), (-20.5, 26.0))),
    # The launch bay's tube is the inner hull; the armor, the decks between its sides, and the struts that hold it to the tube the outer one.
    "ea_nova": Tear("bow", "bridge", "fuel", ("bow", "bridge"), -24.0, -359.0, ((-37.0, 37.0), (-17.0, 22.0)),
                    Stumps("spine_fore", ((-63.0, 63.0), (-15.0, 17.0)), -331.0)),
    # The bridge's two horns grip the bay's sides and break off ahead of the block that joins them round the bay, which stays with it.
    "centauri_primus": Tear("bridge", "bay", "", ("bridge",), NO_SEAM_Y, -232.0, ((0.0, 0.0), (0.0, 0.0))),
}

__all__ = ["TEARS", "Stumps", "Tear"]
