"""The Earth asteroid base's source model in the base's own frame, and the rock cut open where its bays are.

The model is JH1984's print model (Thingiverse thing:6528463, CC BY-SA; docs/third-party.md, "Reference-derived data"), cleaned by
``tools/refview/ea_asteroid_base_prepare.py`` into two files under Git LFS in ``assets/source/ea_asteroid_base/``: the rock as one closed
skin, and the towers with their dishes. Where a file there is still an LFS pointer, the asset cannot be built.

Frame: x starboard, y up, z aft, meters, the middle of the base at the origin. The gun tower and the fighter bays' front mouths face
forward (-z), the shuttle bay opens aft.

The rock is thinned once and then cut by the bays' hexagons. What is left outside them, :func:`rock`, is the same mesh in both forms of
the base; what lies in the fighter bays' mouths, :func:`plugs`, closes them in the mining colony. Both carry the closed skin's own
normals, so no edge shows where they meet.
"""

from __future__ import annotations

import functools
from dataclasses import dataclass

import numpy as np

from ..core.context import REPO_ROOT
from ..core.decimate import decimate
from ..core.geometry import unit
from ..core.portable_math import hypot
from ..core.stl_clean import shell_labels, welded
from .ea_nova_source import missing as _missing

FOLDER = REPO_ROOT / "assets" / "source" / "ea_asteroid_base"
ROCK_FILE, BUILDINGS_FILE = FOLDER / "rock.stl", FOLDER / "buildings.stl"
SCALE = 185.0 / 164.85  # meters a unit: 185 m across
MIDDLE = np.array([0.6, 13.0, 75.0])  # the frame's origin, in the file's units
ROCK_TRIANGLES = 27_000
TOWER_BOTTOM = {"tower_fore": (2, -17.0), "tower_aft": (2, 22.0), "tower_top": (1, 47.0)}  # below these (m along the tower) it is inside the rock


@dataclass(frozen=True)
class Bay:
    """A hexagonal way through the rock along z: its middle, half its width at mid height, half that of its flat floor and half its height."""

    name: str
    x: float
    y: float
    half_w: float
    half_flat: float
    half_h: float

    def outline(self, grow: float = 0.0) -> np.ndarray:
        """Its six corners (x, y) counter-clockwise seen from aft, every side moved out by ``grow``."""
        slope = np.array([self.half_h, self.half_w - self.half_flat]) / hypot(self.half_h, self.half_w - self.half_flat)
        tip = self.half_w + grow / slope[0]
        flat = tip - (self.half_h + grow) * slope[1] / slope[0]
        h = self.half_h + grow
        return np.array([[tip, 0.0], [flat, h], [-flat, h], [-tip, 0.0], [-flat, -h], [flat, -h]]) + [self.x, self.y]

    def planes(self, grow: float = 0.0) -> list[tuple[np.ndarray, float]]:
        """Its sides as (outward normal, distance) in (x, y, z)."""
        corners = self.outline(grow)
        out = []
        for a, b in zip(corners, np.roll(corners, -1, axis=0), strict=True):
            normal = unit(np.array([[b[1] - a[1], a[0] - b[0], 0.0]]))[0]
            out.append((normal, float(normal[:2] @ a)))
        return out

    def holds(self, points: np.ndarray, grow: float = 0.0) -> np.ndarray:
        return np.all([points @ n <= d for n, d in self.planes(grow)], axis=0)


def _bay(name: str, x: float, z: float, half_w: float, half_flat: float, half_h: float) -> Bay:
    return Bay(name, -(x - MIDDLE[0]) * SCALE, (z - MIDDLE[2]) * SCALE, half_w * SCALE, half_flat * SCALE, half_h * SCALE)


FIGHTER_BAYS = tuple(_bay(f"bay_{k + 1}", x, z, 14.1, 7.0, 5.6) for k, (x, z) in enumerate(((31.5, 47.5), (-2.1, 47.5), (-35.9, 47.5), (16.2, 62.3), (-16.7, 62.3))))
SHUTTLE_BAY = _bay("shuttle_bay", 2.0, 28.15, 28.8, 14.5, 11.45)
SHUTTLE_BACK_Z = (-16.8 - MIDDLE[1]) * SCALE  # where the shuttle bay ends in the rock


def missing() -> str:
    """Why the model cannot be read here, or an empty string."""
    return _missing(ROCK_FILE) or _missing(BUILDINGS_FILE)


def _read(path) -> np.ndarray:
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import refview  # noqa: PLC0415

    raw = np.asarray(refview.read_stl(path)[0], dtype=float).reshape(-1, 3, 3) - MIDDLE
    return np.stack([-raw[..., 0], raw[..., 2], raw[..., 1]], axis=-1) * SCALE


@functools.cache
def fine_rock() -> tuple[np.ndarray, np.ndarray]:
    """The closed rock as the file has it: what the normal map carries."""
    return welded(_read(ROCK_FILE))


@functools.cache
def closed_rock() -> np.ndarray:
    """The rock thinned for drawing, still closed: (n, 3, 6), each corner's place and the fine skin's normal there."""
    points, faces = decimate(*fine_rock(), ROCK_TRIANGLES)
    tris = points[faces]
    flat = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    normals = np.zeros_like(points)
    for k in range(3):
        np.add.at(normals, faces[:, k], flat)
    return np.concatenate([tris, unit(normals)[faces]], axis=2)


def split(soup: np.ndarray, normal: np.ndarray, at: float) -> tuple[np.ndarray, np.ndarray]:
    """The triangles behind and ahead of a plane. A corner's numbers past its place are blended along the cut, and both sides of a cut get
    the same corners on it, whichever triangle they come from."""
    side = soup[..., :3] @ normal - at
    side[np.abs(side) < 1e-7] = 0.0
    out = []
    for sign in (-1.0, 1.0):
        d = side * sign
        whole = np.all(d >= 0.0, axis=1) & np.any(d > 0.0, axis=1)
        across = np.any(d > 0.0, axis=1) & np.any(d < 0.0, axis=1)
        made = [soup[whole]]
        for tri, far in zip(soup[across], d[across], strict=True):
            ring = []
            for k in range(3):
                a, b, da, db = tri[k], tri[(k + 1) % 3], far[k], far[(k + 1) % 3]
                if da >= 0.0:
                    ring.append(a)
                if da * db < 0.0:
                    low, high, dl, dh = (a, b, da, db) if tuple(a) < tuple(b) else (b, a, db, da)
                    ring.append(low + (high - low) * (dl / (dl - dh)))
            made += [np.stack([ring[0], ring[k], ring[k + 1]])[None] for k in range(1, len(ring) - 1)]
        out.append(np.concatenate(made))
    return out[0], out[1]


def cut_open(soup: np.ndarray, bay: Bay) -> tuple[np.ndarray, np.ndarray]:
    """The skin outside a bay's hexagon, and the part of it that lies in the hexagon."""
    lo, hi = bay.outline().min(axis=0), bay.outline().max(axis=0)
    near = np.all((soup[..., :2].max(axis=1) >= lo) & (soup[..., :2].min(axis=1) <= hi), axis=1)
    outside, inside = [soup[~near]], soup[near]
    for normal, at in bay.planes():
        inside, beyond = split(inside, normal, at)
        outside.append(beyond)
    return np.concatenate(outside), inside


@functools.cache
def _cut() -> tuple[np.ndarray, dict[str, np.ndarray]]:
    skin, taken = closed_rock(), {}
    for bay in (*FIGHTER_BAYS, SHUTTLE_BAY):
        skin, taken[bay.name] = cut_open(skin, bay)
    # Of the shuttle bay's hexagon only the aft side is open: the rock's front stays whole there.
    ahead = taken["shuttle_bay"][:, :, 2].mean(axis=1) < SHUTTLE_BACK_Z
    return np.concatenate([skin, taken["shuttle_bay"][ahead]]), {**taken, "shuttle_bay": taken["shuttle_bay"][~ahead]}


def rock() -> np.ndarray:
    """The rock's skin with every bay cut open, the same in both forms."""
    return _cut()[0]


def plugs(bay: Bay) -> np.ndarray:
    """The skin that lies in a bay's mouths: what closes them."""
    return _cut()[1][bay.name]


def rims(bay: Bay) -> list[np.ndarray]:
    """The closed lines along which a bay's hexagon meets the rock, front first, each running round the hexagon counter-clockwise seen from aft."""
    points, faces = welded(plugs(bay)[..., :3], 1e-5)
    edges = np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]])
    known = {(int(a), int(b)) for a, b in edges}
    after = {a: b for a, b in known if (b, a) not in known}
    loops = []
    while after:
        loop = [next(iter(after))]
        while loop[-1] in after:
            loop.append(after.pop(loop[-1]))
        line = points[loop[:-1]] if loop[0] == loop[-1] else points[loop]
        if len(line) < 6:
            continue
        around = np.sum(line[:, 0] * np.roll(line[:, 1], -1) - np.roll(line[:, 0], -1) * line[:, 1])
        loops.append(line if around > 0.0 else line[::-1])
    return sorted(loops, key=lambda line: float(line[:, 2].mean()))


@functools.cache
def buildings() -> dict[str, np.ndarray]:
    """The towers down to where the rock hides them, and their dishes, by name."""
    points, faces = welded(_read(BUILDINGS_FILE))
    labels = shell_labels(faces, len(points))
    out: dict[str, np.ndarray] = {}
    for label in np.unique(labels):
        shell = points[faces[labels == label]]
        middle = 0.5 * (shell.reshape(-1, 3).min(axis=0) + shell.reshape(-1, 3).max(axis=0))
        kind = "tower" if len(shell) == 1110 else "dish"
        # The aft tower's shaft runs through the rock, so its middle says little: its far end does.
        place = "top" if middle[1] > 50.0 else "aft" if shell[..., 2].max() > 40.0 else "fore"
        name = f"{kind}_{place}"
        if kind == "tower":
            axis, at = TOWER_BOTTOM[name]
            normal = np.zeros(3)
            normal[axis] = 1.0
            behind, ahead = split(shell, normal, at)
            shell = behind if place == "fore" else ahead
        out[name] = shell
    if sorted(out) != ["dish_aft", "dish_fore", "dish_top", "tower_aft", "tower_fore", "tower_top"]:
        raise ValueError(f"the buildings' file holds {sorted(out)}")
    return out


__all__ = ["FIGHTER_BAYS", "SCALE", "SHUTTLE_BACK_Z", "SHUTTLE_BAY", "Bay", "buildings", "closed_rock", "cut_open", "fine_rock", "missing", "plugs", "rims", "rock", "split"]
