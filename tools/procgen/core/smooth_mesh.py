"""Rounds a coarse closed shell for good: Loop subdivision, with the thickness its corners lose put back (the Shadow craft).

A light print model of an organic hull has six-sided limbs and facets metres long. ``core/curved_refine`` keeps every corner of such
a model, which leaves the corners; :func:`rounded` melts them. Plain Loop subdivision draws the skin in (a six-sided limb loses a
sixth of its section), so the corners are first pushed out by ``fill`` of what they would lose: 0 is plain Loop, 1 passes the
round skin through the model's own corners. Vertices in ``held`` stay where they are at every step (a spine's point, a mouth's
rim). A closed mesh stays closed, and a mirrored one stays mirrored.
"""

from __future__ import annotations

from collections.abc import Sequence

import numpy as np

FILL_ROUNDS = 12  # corrections toward the filled shape; each closes most of what is left


def edges_of(faces: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """The closed mesh's edges (low index first), the vertex across each edge on its two sides, and for every face the edge that
    runs from its corner ``k`` to the next."""
    f = np.asarray(faces, dtype=np.int64)
    a, b, across = f.T.reshape(-1), np.roll(f, -1, axis=1).T.reshape(-1), np.roll(f, -2, axis=1).T.reshape(-1)
    count = int(f.max()) + 1
    keys, inverse, uses = np.unique(np.minimum(a, b) * count + np.maximum(a, b), return_inverse=True, return_counts=True)
    if np.any(uses != 2):
        raise ValueError(f"the mesh is not closed: {int((uses != 2).sum())} edges are not shared by two faces")
    sides = across[np.argsort(inverse, kind="stable")].reshape(-1, 2)
    return np.stack([keys // count, keys % count], axis=1), sides, inverse.reshape(3, -1).T


def _rings(points: np.ndarray, edges: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Each vertex's neighbors summed, how many it has, and Loop's weight for one of them."""
    total = np.zeros_like(points)
    np.add.at(total, edges[:, 0], points[edges[:, 1]])
    np.add.at(total, edges[:, 1], points[edges[:, 0]])
    n = np.bincount(edges.reshape(-1), minlength=len(points)).astype(float)
    return total, n, (0.625 - (0.375 + 0.25 * np.cos(2.0 * np.pi / n)) ** 2) / n


def limit(points: np.ndarray, edges: np.ndarray) -> np.ndarray:
    """Where endless Loop steps would take each vertex."""
    total, n, beta = _rings(points, edges)
    w = 1.0 / (0.375 / beta + n)
    return points * (1.0 - n * w)[:, None] + total * w[:, None]


def loop_step(points: np.ndarray, faces: np.ndarray, held: Sequence[int] = ()) -> tuple[np.ndarray, np.ndarray]:
    """One Loop step: every face in four, every vertex (but the held ones) eased into its neighbors."""
    edges, sides, of_face = edges_of(faces)
    total, n, beta = _rings(points, edges)
    eased = points * (1.0 - n * beta)[:, None] + total * beta[:, None]
    still = np.asarray(held, dtype=np.int64)
    eased[still] = points[still]
    middle = 0.375 * points[edges].sum(axis=1) + 0.125 * points[sides].sum(axis=1)
    e = of_face + len(points)
    f = np.asarray(faces, dtype=np.int64)
    split = [np.stack([f[:, k], e[:, k], e[:, (k + 2) % 3]], axis=1) for k in range(3)]
    return np.concatenate([eased, middle]), np.concatenate([*split, e])


def filled(points: np.ndarray, faces: np.ndarray, fill: float | np.ndarray) -> np.ndarray:
    """The corners pushed out so that the round skin passes ``fill`` of the way from plain Loop's to the corners themselves (a
    number, or one for each vertex)."""
    edges, _, _ = edges_of(faces)
    start = np.asarray(points, dtype=float)
    share = np.broadcast_to(np.asarray(fill, dtype=float), (len(start),))[:, None]
    plain = limit(start, edges)
    goal = plain + share * (start - plain)
    moved = start.copy()
    for _ in range(FILL_ROUNDS):
        moved += 0.8 * (goal - limit(moved, edges))
    return moved


def rounded(points: np.ndarray, faces: np.ndarray, steps: int = 2, fill: float | np.ndarray = 0.5, held: Sequence[int] = ()) -> tuple[np.ndarray, np.ndarray]:
    """The closed shell rounded in ``steps`` Loop steps; see the module's text for ``fill`` and ``held``."""
    out = filled(points, faces, fill) if np.any(np.asarray(fill) > 0.0) else np.array(points, dtype=float)
    still = np.asarray(held, dtype=np.int64)
    out[still] = np.asarray(points, dtype=float)[still]
    for _ in range(steps):
        out, faces = loop_step(out, faces, still)
    return out, faces


def eased(points: np.ndarray, where: np.ndarray, round_it: np.ndarray, give: float = 0.02) -> np.ndarray:
    """The vertices ``where`` is true for laid in height (y) on the sheet that a bent plate through the vertices ``round_it`` would be
    (a pit filled): it takes up their slope, so no edge shows where it starts. ``give`` lets the plate pass a little off them."""
    held = points[round_it]
    size = float(np.ptp(held[:, [0, 2]], axis=0).max())
    flat = held[:, [0, 2]] / size

    def pull(at: np.ndarray) -> np.ndarray:
        far = ((at[:, None] - flat[None]) ** 2).sum(axis=2)
        return 0.5 * far * np.log(np.maximum(far, 1e-12))

    def plane(at: np.ndarray) -> np.ndarray:
        return np.column_stack([np.ones(len(at)), at])

    n = len(held)
    system = np.zeros((n + 3, n + 3))
    system[:n, :n] = pull(flat) + give * np.eye(n)
    system[:n, n:], system[n:, :n] = plane(flat), plane(flat).T
    weights = np.linalg.solve(system, np.concatenate([held[:, 1], np.zeros(3)]))
    at = points[where][:, [0, 2]] / size
    out = np.array(points, dtype=float)
    out[where, 1] = pull(at) @ weights[:n] + plane(at) @ weights[n:]
    return out


__all__ = ["eased", "edges_of", "filled", "limit", "loop_step", "rounded"]
