"""The Victory's forward pod as a closed body for its far mesh.

The pod is four thin shells round its guns with slits between them, narrower than the far mesh's grid can follow: cut as it is, it comes
out in lumps. Before the skin is cut, the pod becomes one smooth body: how far out its shells stand is measured round it and along it, the
slits are bridged from the shells beside them, the shells' samples are moved onto that surface with their paint, and bare samples without
paint close the rest. From where the far mesh is drawn the slits are finer than a pixel.
"""

from __future__ import annotations

import numpy as np

from ..core.far_backing import with_backs
from ..core.far_mesh import NO_SURFACE, Samples
from ..core.portable_math import hypot

POD_AXIS_Y, POD_Z = -259.0, (6.0, 690.0)  # the pod's middle line in the ship's frame, and what is closed of its length
NEAR_M = 125.0  # what is this near the middle line is the pod's
SHELL = 0.72  # what lies deeper than this share of the pod's size there is works, not shell
ROUND = 48  # how finely the shells are measured round the pod
SMOOTH = 5  # passes that even the measured body out
STEP_CELLS = 0.4


def _body(turn: np.ndarray, along: np.ndarray, out: np.ndarray, slices: int) -> np.ndarray:
    """How far out the shells stand (slice along the pod x place round it), from the samples' places; the slits bridged, evened out."""
    size = np.array([np.percentile(some, 90) if len(some := out[along == k]) else np.nan for k in range(slices)])
    size = np.interp(np.arange(slices), np.flatnonzero(~np.isnan(size)), size[~np.isnan(size)])
    shell = out > SHELL * size[along]
    body = np.full((slices, ROUND), np.nan)
    for k in range(slices):
        for t in range(ROUND):
            some = out[shell & (along == k) & (turn == t)]
            if len(some):
                body[k, t] = np.percentile(some, 80)
        known = np.flatnonzero(~np.isnan(body[k]))
        body[k] = np.interp(np.arange(ROUND), known, body[k, known], period=ROUND) if len(known) else size[k]
    for _ in range(SMOOTH):
        body = (np.roll(body, 1, axis=1) + 2.0 * body + np.roll(body, -1, axis=1)) / 4.0
        body[1:-1] = (body[:-2] + 2.0 * body[1:-1] + body[2:]) / 4.0
    return body


def with_closed_pod(corners: np.ndarray, samples: Samples, cell_m: float) -> Samples:
    """``samples`` with the forward pod one smooth body, and a back behind the rest's bare skin (``with_backs``)."""
    lo, hi = corners.reshape(-1, 3).min(axis=0), corners.reshape(-1, 3).max(axis=0)
    nose = np.array([0.5 * (lo[0] + hi[0]), 0.5 * (lo[1] + hi[1]) + POD_AXIS_Y, lo[2]])
    p = samples.position - nose
    out, angle = hypot(p[:, 0], p[:, 1]), np.arctan2(p[:, 1], p[:, 0]) % (2.0 * np.pi)
    slices = int(np.ceil((POD_Z[1] - POD_Z[0]) / cell_m))
    mids = POD_Z[0] + (np.arange(slices) + 0.5) * (POD_Z[1] - POD_Z[0]) / slices
    pod = (out < NEAR_M) & (p[:, 2] < POD_Z[1])
    along = np.clip(((p[:, 2] - POD_Z[0]) / (POD_Z[1] - POD_Z[0]) * slices).astype(int), 0, slices - 1)
    body = _body((angle[pod] / (2.0 * np.pi) * ROUND).astype(int) % ROUND, along[pod], out[pod], slices)

    def reach(z: np.ndarray, turn: np.ndarray) -> np.ndarray:
        """How far out the body stands at places along and round it."""
        k = np.clip(np.interp(z, mids, np.arange(slices)), 0, slices - 1.001)
        t = (turn / (2.0 * np.pi) * ROUND - 0.5) % ROUND
        a, b, fa, fb = k.astype(int), t.astype(int), k % 1.0, t % 1.0
        near, far = (body[x, b % ROUND] * (1.0 - fb) + body[x, (b + 1) % ROUND] * fb for x in (a, a + 1))
        return near * (1.0 - fa) + far * fa

    def on_body(z: np.ndarray, turn: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        """The points of the body there, and the way out of it."""
        r = reach(z, turn)
        d_turn, d_z = (reach(z, turn + 0.05) - reach(z, turn - 0.05)) / 0.1, (reach(z + 4.0, turn) - reach(z - 4.0, turn)) / 8.0
        radial, round_ = np.column_stack([np.cos(turn), np.sin(turn)]), np.column_stack([-np.sin(turn), np.cos(turn)])
        way = np.column_stack([radial - round_ * (d_turn / np.maximum(r, 1.0))[:, None], -d_z])
        return np.column_stack([radial * r[:, None], z]) + nose, way / np.linalg.norm(way, axis=1, keepdims=True)

    outward = np.einsum("ij,ij->i", samples.normal[:, :2], p[:, :2]) > 0.0
    skin = pod & outward & (out > SHELL * reach(p[:, 2], angle))
    kept = with_backs(corners, samples.where(~pod), cell_m)
    shells = samples.where(skin)
    moved, moved_way = on_body(np.maximum(p[skin, 2], POD_Z[0]), angle[skin])

    step, laid = STEP_CELLS * cell_m, []
    for z in np.arange(POD_Z[0], POD_Z[1], step):
        turn = np.linspace(0.0, 2.0 * np.pi, max(int(2.0 * np.pi * body.max() / step), 8), endpoint=False)
        laid.append(on_body(np.full(len(turn), z), turn))
    for z, facing in ((POD_Z[0], -1.0), (POD_Z[1], 1.0)):  # its two ends
        x, y = (v.reshape(-1) for v in np.meshgrid(*[np.arange(-NEAR_M, NEAR_M, step)] * 2))
        disc = hypot(x, y) < reach(np.full(len(x), z), np.arctan2(y, x) % (2.0 * np.pi))
        laid.append((np.column_stack([x[disc], y[disc], np.full(disc.sum(), z)]) + nose, np.tile([0.0, 0.0, facing], (disc.sum(), 1))))
    at, way = np.concatenate([a for a, _ in laid]), np.concatenate([w for _, w in laid])
    n, dtype = len(at), kept.position.dtype
    return Samples(np.concatenate([kept.position, moved.astype(dtype), at.astype(dtype)]), np.concatenate([kept.normal, moved_way.astype(dtype), way.astype(dtype)]),
                   np.concatenate([kept.uv, shells.uv, np.zeros((n, 2), dtype=kept.uv.dtype)]),
                   np.concatenate([kept.surface, shells.surface, np.full(n, NO_SURFACE, dtype=kept.surface.dtype)]),
                   None if kept.area is None else np.concatenate([kept.area, shells.area, np.full(n, step * step, dtype=kept.area.dtype)]))  # fmt: skip


__all__ = ["with_closed_pod"]
