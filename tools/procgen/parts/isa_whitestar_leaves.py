"""The moving pieces of the White Star's bay door (Q329): the tail's tip parts along one level seam, and the skin over the mouth, one stiff
piece, slides up and forward over the cabin's roof.

Three pieces share one eased motion from the first moment to the last: the skin; the tail's lower lip, which dips like a ramp so that a
fighter clears the tip; and the cabin's rear wall, which tips up against the ceiling behind it as the skin's front edge goes by. Beside
them stands what never moves and is drawn with them alone, for the shut door is the hull's own skin in one piece: the underside ahead of
the lip and the deck's two narrow strips beside the cabin.

Every piece is the ship's skin outside and has an inner face and edges of its own, so that it reads as a solid plate.
"""

from __future__ import annotations

from typing import NamedTuple

import numpy as np

from ..core.portable_math import hypot
from . import isa_whitestar_bay as bay

# The cabin's foot on the deck, from the middle out to starboard (x, z): the skin's front edge follows it.
FOOT = ((3.6, 178.97), (4.37, 178.76), (4.83, 178.4), (5.13, 177.9), (5.3, 177.2))
HINGE_Z, LIP_M, RAMP_M = 184.0, 0.12, 0.45  # where the lower lip turns, how thick it is there, and how much its inner face bows up over the lamps
DIP_DEG = 15.0
# The way of the skin's front edge, as the control points of a smooth curve: (z, y, how far its aft end has tipped up, degrees).
WAY = ((179.0, 4.76, 0.0), (179.05, 4.8, 1.2), (179.25, 5.1, 2.5), (179.3, 6.6, 3.4), (179.0, 8.4, 3.5), (176.6, 9.4, 3.5), (171.0, 9.6, 3.3), (165.0, 9.98, 3.1),
       (160.0, 10.32, 3.0), (157.6, 10.48, 3.0))  # fmt: skip
WALL_END = (177.3, 7.27)  # where the wall's foot ends, (z, y), its head as high and further in
WALL_THICK_M = 0.06
SKIM_M = 0.01  # a face this little through the inner one is still outside it
STEPS = 48  # a way's steps, even in time
COLUMNS_X = (0.0, 1.2, 2.4, 3.6, 4.37, 4.83, 5.13, 5.3, 5.5)


class Door(NamedTuple):
    """The door as it is drawn while it is not shut: the pieces that move, the skin that stays, and the walls and inner faces round them."""

    plates: tuple[bay.Plate, ...]
    stays: np.ndarray
    lining: np.ndarray


# --- the motion -----------------------------------------------------------------------------------------------------------------------
def _curve(points: np.ndarray, count: int = 400) -> np.ndarray:
    """A smooth curve (a clamped cubic B-spline) by its control points."""
    n = len(points)
    knots = np.concatenate([np.zeros(3), np.linspace(0.0, 1.0, n - 2), np.ones(3)])
    at = np.linspace(0.0, 1.0 - 1e-9, count)
    held = ((at[:, None] >= knots[:-1]) & (at[:, None] < knots[1:])).astype(float)
    for d in range(1, 4):
        low, high = knots[d:-1] - knots[: -d - 1], knots[d + 1 :] - knots[1:-d]
        a = np.divide(at[:, None] - knots[: -d - 1], low, out=np.zeros((count, len(low))), where=low > 0.0)
        b = np.divide(knots[d + 1 :] - at[:, None], high, out=np.zeros((count, len(high))), where=high > 0.0)
        held = a * held[:, :-1] + b * held[:, 1:]
    return held @ points


def eased(share: np.ndarray) -> np.ndarray:
    """How far along its way the door is at a share of its time: slow at both ends."""
    return share * share * (3.0 - 2.0 * share)


def _skin_way(aft_m: float) -> tuple[tuple, ...]:
    """The skin's steps. Its speed is that of its front and aft edges together, so that the aft edge, which moves first, starts gently."""
    z, y, tip = _curve(np.array(WAY)).T
    aft = np.column_stack([z + aft_m * np.cos(np.radians(tip)), y + aft_m * np.sin(np.radians(tip))])
    gone = 0.5 * (np.linalg.norm(np.diff(np.column_stack([z, y]), axis=0), axis=1) + np.linalg.norm(np.diff(aft, axis=0), axis=1))
    gone = np.concatenate([[0.0], np.cumsum(gone)])
    share = np.linspace(0.0, 1.0, STEPS + 1)
    at = np.interp(eased(share) * gone[-1], gone, np.arange(len(gone)))
    z, y, tip = (np.interp(at, np.arange(len(gone)), v) for v in (z, y, tip))
    return tuple((float(t), (0.0, float(b - WAY[0][1]), float(a - WAY[0][0])), -float(c)) for t, a, b, c in zip(share, z, y, tip, strict=True))


def _wall_way(foot: tuple[float, float], head: tuple[float, float]) -> tuple[tuple, ...]:
    """The wall's steps: its foot goes up along the wall's own line while its head runs in along the ceiling."""
    long = float(hypot(foot[0] - head[0], foot[1] - head[1]))
    lean = np.degrees(np.arctan2(foot[0] - head[0], head[1] - foot[1]))
    out = []
    for t in np.linspace(0.0, 1.0, STEPS + 1):
        k = float(eased(t))
        z, y = foot[0] + k * (WALL_END[0] - foot[0]), foot[1] + k * (WALL_END[1] - foot[1])
        up = head[1] + min(1.0, 4.0 * k) * (WALL_END[1] - head[1]) - y
        out.append((float(t), (0.0, y - foot[1], z - foot[0]), -float(np.degrees(np.arccos(np.clip(up / long, 0.0, 1.0))) - lean) if t > 0.0 else 0.0))
    return tuple(out)


# --- the shapes -----------------------------------------------------------------------------------------------------------------------
def _heights(soup: np.ndarray, x: np.ndarray, z: np.ndarray, turn: float) -> np.ndarray:
    """How high a skin's outer face lies at each place: the highest one (``turn`` 1) or the lowest (-1); where there is none, that of the nearest place."""
    p = soup[..., :3]
    a, e, f = p[:, 0], p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]
    d = e[:, 0] * f[:, 2] - e[:, 2] * f[:, 0]
    keep = np.abs(d) > 1e-9
    a, e, f, d = a[keep], e[keep], f[keep], d[keep]
    qx, qz = np.ravel(x)[:, None] - a[:, 0], np.ravel(z)[:, None] - a[:, 2]
    u, v = (qx * f[:, 2] - qz * f[:, 0]) / d, (e[:, 0] * qz - e[:, 2] * qx) / d
    y = np.where((u > -1e-4) & (v > -1e-4) & (u + v < 1.0001), turn * (a[:, 1] + u * e[:, 1] + v * f[:, 1]), -np.inf).max(axis=1)
    lost = np.flatnonzero(~np.isfinite(y))
    found = np.flatnonzero(np.isfinite(y))
    if len(lost):
        far = (np.ravel(x)[lost, None] - np.ravel(x)[found]) ** 2 + (np.ravel(z)[lost, None] - np.ravel(z)[found]) ** 2
        y[lost] = y[found[far.argmin(axis=1)]]
    return turn * y.reshape(np.shape(x))


def _cut_off(soup: np.ndarray, p: tuple[float, float], q: tuple[float, float]) -> tuple[np.ndarray, np.ndarray]:
    """A soup cut by the upright plane through two places (x, z): the side toward the bow, and the side toward the stern."""
    n = np.array([p[1] - q[1], q[0] - p[0]])
    n *= np.sign(n[1]) / np.linalg.norm(n)
    s = soup[..., [0, 2]] @ n - np.dot(n, p)
    low, high = bay.split(np.concatenate([soup, s[..., None]], axis=2), 6, 0.0)
    return low[..., :6], high[..., :6]


def _round_the_foot(deck: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """The deck aft of the cabin's foot, and the two strips that stay beside it; what lies under the cabin is left out."""
    beside, deck = bay.split(deck, 2, FOOT[-1][1])
    stays = [bay.split(beside, 0, -FOOT[-1][0])[0], bay.split(beside, 0, FOOT[-1][0])[1]]
    aft = []
    line = [(-x, z) for x, z in FOOT[::-1]] + list(FOOT)
    for p, q in zip(line[:-1], line[1:], strict=True):
        deck, off = _cut_off(deck, p, q)
        aft.append(off)
    # What is ahead of every edge but outside the foot's corners has gone with the first edges.
    return np.concatenate(aft), np.concatenate(stays)


class _Leaf(NamedTuple):
    """An outer skin with the places of its inner face: columns across the ship, each from ``front`` to the tip's line (z, y)."""

    outer: np.ndarray
    turn: float  # 1 for the skin above, -1 for the lip below
    x: np.ndarray
    front: np.ndarray
    tip: np.ndarray

    def inner(self, x: np.ndarray, z: np.ndarray) -> np.ndarray:
        outer = _heights(self.outer, x * 0.9995, z, self.turn)
        seam = np.interp(x, self.x, self.tip[:, 1])
        if self.turn > 0.0:
            return np.maximum(outer - bay.THICK_M, seam)
        # The lip's is one ramp from the hinge up to the tip.
        start = np.interp(x, self.x, _heights(self.outer, self.x * 0.9995, self.front + 0.01, -1.0)) + LIP_M
        share = np.clip((z - np.interp(x, self.x, self.front)) / np.interp(x, self.x, self.tip[:, 0] - self.front), 0.0, 1.0)
        return np.minimum(np.maximum(start + share * (seam - start), outer + 0.05) + RAMP_M * 4.0 * share * (1.0 - share), seam)

    def _seen(self, soup: np.ndarray, times: int = 5) -> np.ndarray:
        """The faces outside the inner face. One that runs through it, where the bar and the deck meet, is quartered and only its inner parts go."""
        p = soup[..., :3]
        off = self.turn * (p[..., 1] - self.inner(p[..., 0], p[..., 2]))
        out, cut = (off > -SKIM_M).all(axis=1), (off <= -SKIM_M).any(axis=1) & (off > -SKIM_M).any(axis=1)
        if not times or not cut.any():
            return soup[out]
        a, b, c = (soup[cut][:, k] for k in range(3))
        ab, bc, ca = 0.5 * (a + b), 0.5 * (b + c), 0.5 * (c + a)
        quarters = np.concatenate([np.stack(t, axis=1) for t in ((a, ab, ca), (ab, b, bc), (ca, bc, c), (ab, bc, ca))])
        return np.concatenate([soup[out], self._seen(quarters, times - 1)])

    def solid(self) -> tuple[np.ndarray, np.ndarray]:
        """The outer skin without the faces another hides, and the piece's edges and inner face."""
        skin = self._seen(self.outer)
        share = np.linspace(0.0, 1.0, 49)[:, None]
        z = self.front + share * (self.tip[:, 0] - self.front)
        x = np.broadcast_to(self.x, z.shape)
        y = self.inner(x, np.minimum(z, self.tip[:, 0] - 0.01))
        y[-1] = self.tip[:, 1]
        faces = [bay.turned_to(_sheet(np.stack([x, y, z], axis=2)), 1, -self.turn)]
        for k, side in ((0, -1.0), (-1, 1.0)):
            out = _heights(self.outer, x[:, k] * 0.9995, np.minimum(z[:, k], self.tip[k, 0] - 0.01), self.turn)
            out[-1] = y[-1, k]
            faces.append(bay.turned_to(_band(np.column_stack([x[:, k], out, z[:, k]]), np.column_stack([x[:, k], y[:, k], z[:, k]])), 0, side))
        across = np.linspace(0, len(self.x) - 1, 8 * (len(self.x) - 1) + 1)
        fx, fz = (np.interp(across, np.arange(len(self.x)), v) for v in (self.x, self.front))
        out = _heights(self.outer, fx * 0.9995, fz + 0.01, self.turn)
        faces.append(bay.turned_to(_band(np.column_stack([fx, out, fz]), np.column_stack([fx, self.inner(fx, fz + 0.01), fz])), 2, -1.0))
        return skin, bay._whole(np.concatenate(faces))


def _sheet(grid: np.ndarray) -> np.ndarray:
    a, b, c, d = grid[:-1, :-1], grid[1:, :-1], grid[1:, 1:], grid[:-1, 1:]
    return np.concatenate([np.stack([a, b, c], axis=2).reshape(-1, 3, 3), np.stack([a, c, d], axis=2).reshape(-1, 3, 3)])


def _band(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    return _sheet(np.stack([a, b], axis=1))


def _wall(cut: bay.Cut) -> bay.Plate:
    """The cabin's rear wall with its window, one flat piece."""
    lean = np.tan(np.radians(bay.WALL_LEAN_DEG))
    skin = bay.split(cut.wall, 1, bay.WALL_FOOT)[1]  # its foot stands under the deck
    panes = cut.panes.copy()
    for soup, off in ((skin, 0.0), (panes, 0.02)):
        soup[..., 2] = np.maximum(soup[..., 2], bay.WALL_Z - lean * (soup[..., 1] - bay.WALL_Y) - bay.WALL_DEEP_M + off)
    skin = skin[bay.flat(skin[..., :3])[:, 0, 5] > -0.3]  # the inner sheet of the model's wall would stand before the window
    foot, head = ((bay.WALL_Z - lean * (y - bay.WALL_Y), y) for y in (bay.WALL_FOOT, bay.WALL_TOP))
    back = np.array([[side * bay.WALL_X, y, z - bay.WALL_DEEP_M - WALL_THICK_M] for z, y in (foot, head) for side in (-1.0, 1.0)])
    front = back + [0.0, 0.0, bay.WALL_DEEP_M + WALL_THICK_M]
    edges = [bay.turned_to(_sheet(back.reshape(2, 2, 3)), 2, -1.0)]
    for i, j, axis, side in ((0, 1, 1, -1.0), (2, 3, 1, 1.0), (0, 2, 0, -1.0), (1, 3, 0, 1.0)):
        edges.append(bay.turned_to(_band(back[[i, j]], front[[i, j]]), axis, side))
    return bay.Plate("wall", np.concatenate([skin, *edges, panes]), (0.0, foot[1], foot[0]), _wall_way(foot, head), len(skin), len(panes))


def door(cut: bay.Cut) -> Door:
    """The door's pieces from the cut tail."""
    bar = np.concatenate([cut.skin[k] for k in bay.BAR])
    up = bay.flat(bar[..., :3])[:, 0, 4] > 0.0
    deck = cut.skin[5][..., 1].mean(axis=1) > 1.0
    above, stays = _round_the_foot(np.concatenate([cut.skin[5][deck], cut.skin[15]]))
    under, below = bay.split(cut.skin[5][~deck], 2, HINGE_Z)
    # The tip's line: the bar's aft edge, where its upper and its lower faces meet.
    ends, lower = (np.unique(np.round(half[..., :3].reshape(-1, 3), 3), axis=0) for half in (bar[up], bar[~up]))
    ends = ends[(ends[:, None] == lower[None]).all(axis=2).any(axis=1) & (ends[:, 2] > 200.0)]
    ends = ends[np.argsort(ends[:, 0])]
    x = np.unique(np.concatenate([np.abs(COLUMNS_X), -np.abs(COLUMNS_X), ends[:, 0]]))
    x = x[np.concatenate([[True], np.diff(x) > 1e-3])]
    tip = np.column_stack([np.interp(x, ends[:, 0], ends[:, 2]), np.interp(x, ends[:, 0], ends[:, 1])])
    foot = np.interp(np.abs(x), [p[0] for p in FOOT], [p[1] for p in FOOT])
    skin, inside = _Leaf(np.concatenate([above, bar[up]]), 1.0, x, foot, tip).solid()
    lip, ramp = _Leaf(np.concatenate([below, bar[~up]]), -1.0, x, np.full(len(x), HINGE_Z), tip).solid()
    joint, hinge = (0.0, WAY[0][1], WAY[0][0]), (0.0, float(_heights(below, np.zeros(1), np.array([HINGE_Z + 0.01]), -1.0)[0]), HINGE_Z)
    dips = tuple((float(t), (0.0, 0.0, 0.0), DIP_DEG * float(eased(t))) for t in np.linspace(0.0, 1.0, STEPS + 1))
    plates = (bay.Plate("skin", np.concatenate([skin, inside]), joint, _skin_way(float(tip[:, 0].min()) - joint[2]), len(skin)),
              bay.Plate("lip", np.concatenate([lip, ramp, cut.lamps]), hinge, dips, len(lip), len(cut.lamps)), _wall(cut))
    # The floor between the hall's sill and the lip: the inside of the underside that stays.
    z = np.linspace(bay.MOUTH_Z, HINGE_Z, 9)[:, None] * np.ones(len(x))
    across = np.broadcast_to(x, z.shape)
    y = _heights(under, across * 0.9995, np.clip(z, bay.MOUTH_Z + 0.01, HINGE_Z - 0.01), -1.0)
    grid = np.stack([across, y + LIP_M, z], axis=2)
    end = np.column_stack([x, y[-1], np.full(len(x), HINGE_Z)])
    floor = np.concatenate([bay.turned_to(_sheet(grid), 1, 1.0), bay.turned_to(_band(end, grid[-1]), 2, 1.0)])
    return Door(plates, np.concatenate([stays, under]), np.concatenate([cut.lining, floor]))


__all__ = ["DIP_DEG", "HINGE_Z", "Door", "door", "eased"]
