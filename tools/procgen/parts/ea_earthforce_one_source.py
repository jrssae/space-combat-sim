"""Earthforce One's source model, the machinery her hull draws from it (``parts/ea_earthforce_one.py`` builds the hull).

The model is "Badhaircut55"'s print model of the ship (Thingiverse thing:4341517, CC BY-NC-SA), committed as downloaded in
``assets/source/ea_earthforce_one/`` under Git LFS (docs/third-party.md, "Reference-derived data"). Where the file there is still an LFS
pointer (a clone without ``git lfs``), the asset cannot be built.

Frame: x to starboard, y up from the ship's axis, and ``u``, the file's own length, aft; all in the file's units. :func:`placed` brings a part
to the ship's meters in the proportions of the television ship, whose columns stand farther aft and whose forward body is larger and
farther ahead than the model's (:func:`stretched`). The model is the same four times round its axis from the saucer aft, so the machinery there is
drawn from its top quarter, turned. Each shell is thinned on its own (``core/decimate.py``), so none is merged into its neighbor.
"""

from __future__ import annotations

import functools
from collections.abc import Callable, Sequence
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from ..core import stl_clean
from ..core.context import REPO_ROOT
from ..core.decimate import decimate
from ..core.portable_math import hypot
from .brakiri_avioki_source import missing as _missing

MODEL_FILE = REPO_ROOT / "assets" / "source" / "ea_earthforce_one" / "EA_Earth_force_one.stl"
AXIS_Z_U = 334.25  # the height of the ship's axis in the file
LENGTH_M = 410.0
BOW_U, STERN_U = -320.6, 301.4  # the ship's ends once stretched
M_PER_U = LENGTH_M / (STERN_U - BOW_U)
WELD_U = 1e-3
# How far the model's parts stand from the television ship's, u: its columns and wings, its boom and forward disc, and how much larger that disc and the dish are.
AFT_U, FORE_U, DISC_SCALE, DISH_SCALE = 27.0, 35.0, 1.2, 1.75
DISC_AT, DISH_AT = -223.5, -259.5  # the forward disc's middle and the dish's joint
Drawn = int | tuple[str, int]  # how a shell is drawn: thinned to so many faces (0: all of its own), or made anew as a ``bar`` or a ``plate`` of so many sides
TURNS = ((1.0, 0.0), (0.0, 1.0), (-1.0, 0.0), (0.0, -1.0))  # cosine and sine of the four quarters, counterclockwise from astern


def missing(path: Path = MODEL_FILE) -> str:
    """Why the model cannot be read here, or an empty string."""
    return _missing(path)


@dataclass(frozen=True)
class Shell:
    """One connected shell of the model: its faces, its box, and where its middle stands round the axis."""

    tris: np.ndarray
    lo: np.ndarray
    hi: np.ndarray

    @property
    def count(self) -> int:
        return len(self.tris)

    @property
    def middle(self) -> np.ndarray:
        return 0.5 * (self.lo + self.hi)

    @property
    def radius(self) -> float:
        return float(hypot(self.middle[0], self.middle[1]))


@functools.lru_cache(maxsize=1)
def shells() -> tuple[Shell, ...]:
    """Every shell of the model, in the ship's axes and the file's units."""
    if reason := missing():
        raise FileNotFoundError(reason)
    from tools.refview import refview  # noqa: PLC0415

    raw, _ = refview.read_stl(MODEL_FILE)
    tris = np.stack([-raw[..., 0], raw[..., 2] - AXIS_Z_U, raw[..., 1]], axis=-1)
    points, faces = stl_clean.welded(tris, WELD_U)
    labels = stl_clean.shell_labels(faces, len(points))
    order = np.argsort(labels, kind="stable")
    starts = np.flatnonzero(np.diff(labels[order], prepend=-1))
    out = []
    for own in np.split(order, starts[1:]):
        p = tris[own].reshape(-1, 3)
        out.append(Shell(tris[own], p.min(axis=0), p.max(axis=0)))
    return tuple(out)


def stretched(u: np.ndarray) -> np.ndarray:
    """Where a length of the model's stands on the ship: as it is through the saucer and the back disc, the columns' necks and the boom drawn
    out, what is beyond them moved."""
    u = np.asarray(u, dtype=float)
    return np.interp(u, [-300.0, -205.0, -154.0, -54.0, -19.4, 300.0], [-300.0 - FORE_U, -205.0 - FORE_U, -154.0, -54.0, -19.4 + AFT_U, 300.0 + AFT_U])


def placed(tris: np.ndarray) -> np.ndarray:
    """Points in the model's units brought to the ship's meters, aft from her bow."""
    out = np.asarray(tris, dtype=float).copy()
    out[..., 2] = stretched(out[..., 2]) - BOW_U
    return out * M_PER_U


def z_of(u: float) -> float:
    """The authored z of a length of the model's."""
    return float((stretched(np.asarray(u)) - BOW_U) * M_PER_U)


def turned(points: np.ndarray, turn: int) -> np.ndarray:
    """Points turned ``turn`` quarters round the ship's axis."""
    cos, sin = TURNS[turn % 4]
    out = np.asarray(points, dtype=float).copy()
    x, y = out[..., 0].copy(), out[..., 1].copy()
    out[..., 0], out[..., 1] = cos * x - sin * y, sin * x + cos * y
    return out


def bar(tris: np.ndarray, sides: int) -> np.ndarray:
    """A straight round bar as a prism of ``sides`` sides, as long and as thick as the model's."""
    p = np.unique(np.round(tris.reshape(-1, 3), 3), axis=0)
    middle = p.mean(axis=0)
    far = p[np.argmax(((p - middle) ** 2).sum(axis=1))]
    other = p[np.argmax(((p - far) ** 2).sum(axis=1))]
    ends = [p[((p - e) ** 2).sum(axis=1) < ((far - other) ** 2).sum() * 0.06].mean(axis=0) for e in (far, other)]
    way = (ends[1] - ends[0]) / np.linalg.norm(ends[1] - ends[0])
    along = (p - middle) @ way
    radius = float(np.sqrt((((p - middle) - along[:, None] * way) ** 2).sum(axis=1)).max())
    side = np.cross(way, (0.0, 0.0, 1.0) if abs(way[2]) < 0.9 else (1.0, 0.0, 0.0))
    side /= np.linalg.norm(side)
    up = np.cross(way, side)
    a = 2.0 * np.pi * (np.arange(sides) + 0.5) / sides
    ring = radius * (np.cos(a)[:, None] * side + np.sin(a)[:, None] * up)
    low, high = middle + along.min() * way + ring, middle + along.max() * way + ring
    return prism(low, high)


def prism(low: np.ndarray, high: np.ndarray) -> np.ndarray:
    """The faces between two convex outlines of as many corners each, and over both ends, facing out when ``low`` turns counterclockwise
    seen from ``high``."""
    n, out = len(low), []
    for i in range(n):
        j = (i + 1) % n
        out += [[low[i], low[j], high[j]], [low[i], high[j], high[i]]]
    out += [[low[0], low[k + 1], low[k]] for k in range(1, n - 1)] + [[high[0], high[k], high[k + 1]] for k in range(1, n - 1)]
    return np.array(out)


def plate(tris: np.ndarray, sides: int) -> np.ndarray:
    """A clamp plate that lies across the ship, as its rounded outline of ``sides`` corners, as thick as the model's."""
    p = np.unique(np.round(tris.reshape(-1, 3), 3), axis=0)
    points = p[np.lexsort((p[:, 1], p[:, 0]))][:, :2]
    rim: list[np.ndarray] = []
    for run in (points, points[::-1]):  # the convex outline, counterclockwise, one side and then the other
        half: list[np.ndarray] = []
        for q in run:
            while len(half) > 1 and _turn(half[-2], half[-1], q) <= 1e-9:
                half.pop()
            half.append(q)
        rim += half[:-1]
    while len(rim) > sides:  # the corner that says least goes first
        say = [_turn(rim[k - 1], rim[k], rim[(k + 1) % len(rim)]) for k in range(len(rim))]
        rim.pop(int(np.argmin(say)))
    outline = np.array(rim)
    low, high = (np.column_stack([outline, np.full(len(outline), v)]) for v in (p[:, 2].min(), p[:, 2].max()))
    return prism(low, high)


def _turn(a: np.ndarray, b: np.ndarray, c: np.ndarray) -> float:
    """Twice the area of the triangle through three places in a plane, over 0 when they turn left."""
    return float((b[0] - a[0]) * (c[1] - b[1]) - (b[1] - a[1]) * (c[0] - b[0]))


def thinned(tris: np.ndarray, drawn: Drawn) -> np.ndarray:
    """One shell as the hull draws it."""
    tris = stl_clean.cleaned(tris, WELD_U)
    if isinstance(drawn, tuple):
        kind, sides = drawn
        return bar(tris, sides) if kind == "bar" else plate(tris, sides)
    faces = drawn
    if faces <= 0 or len(tris) <= faces:
        return tris
    v, f = stl_clean.welded(tris, WELD_U)
    v, f = decimate(v, f, faces)
    return v[f]


def in_quarter(shell: Shell) -> bool:
    """Whether a shell stands in the top quarter; of two on the borders the port one counts."""
    x, y, _ = shell.middle
    return bool(y > 1.0 and -1.04 * y <= x < 0.96 * y)


@dataclass(frozen=True)
class Group:
    """Shells drawn together: those whose face count is in ``faces`` (each with what :func:`thinned` makes of it, 0 for all its faces) and whose middle lies
    between ``ahead`` and ``aft`` u and ``inner`` and ``outer`` u from the axis."""

    faces: dict[int, Drawn]
    ahead: float
    aft: float
    inner: float = 0.0
    outer: float = 400.0

    def takes(self, shell: Shell) -> bool:
        return shell.count in self.faces and self.ahead < shell.middle[2] < self.aft and self.inner <= shell.radius <= self.outer


GEAR: dict[int, Drawn] = {960: 144, 80: 0, 114: 0, 1248: ("bar", 8), 1824: ("bar", 6), 316: 56}
LINKS: dict[int, Drawn] = {444: ("plate", 12), 266: 104, 200: ("bar", 8), 300: ("bar", 8), 50: ("bar", 6)}
# Shells that lie in each other: of two bars on one line the starboard one runs inside the other, and blades that cross stand a little apart.
SLEEVED, SLEEVE = (200,), 0.92
CROSSED, BESIDE, BEAMS, APART_U = (80, 114), (16, 50), (16, 24, 28), 0.06
RODS = 304  # the dish's mast, whose rods cross in pairs
QUARTERS: dict[str, Group] = {
    "neck": Group(GEAR, -55.0, -15.0, 20.0, 80.0),
    "gear": Group(GEAR, 132.0, 166.0, 20.0, 80.0),
    "links_fore": Group(LINKS, 0.0, 22.0, 60.0, 80.0),
    "links_aft": Group(LINKS, 95.0, 118.0, 60.0, 80.0),
    "root": Group({224: 0, 16: 0}, 10.0, 50.0, 50.0, 80.0),
    "nozzle": Group({3204: 760}, 160.0, 230.0),
    "claws": Group({300: 0, 94: 0, 44: 0, 30: 0, 188: 44, 20: 0}, 166.0, 280.0),
    "struts": Group({978: 110, 240: 20, 96: 40}, -115.0, -60.0, 90.0, 130.0),
}


@functools.lru_cache(maxsize=16)
def pieces(name: str) -> tuple[tuple[int, np.ndarray], ...]:
    """The top quarter's shells of one group as they are drawn, in the model's units, each with its face count in the model."""
    group = QUARTERS[name]
    out, met = [], dict.fromkeys(group.faces, 0)
    for shell in shells():
        if not (group.takes(shell) and in_quarter(shell)):
            continue
        n = shell.count
        tris = thinned(shell.tris, group.faces[n])
        if n in SLEEVED and shell.middle[0] > 0.0:
            middle = tris.reshape(-1, 3).mean(axis=0)
            tris = middle + SLEEVE * (tris - middle)
        if n in CROSSED:
            tris = tris + (0.0, 0.0, APART_U * met[n])
        elif n in BESIDE:
            tris = tris + APART_U * (met[n] % 4) * np.array([1.0, -0.3, 0.0])
        met[n] += 1
        out.append((n, tris))
    return tuple(out)


def picked(pick: Callable[[Shell], Drawn | None]) -> list[tuple[int, np.ndarray]]:
    """The shells ``pick`` gives a way to draw, each with its face count in the model. Beams that cross in one plane stand a little apart."""
    out, beams, rods = [], 0, 0
    for shell in shells():
        drawn = pick(shell)
        if drawn is None:
            continue
        tris = thinned(shell.tris, drawn)
        if shell.count in BEAMS:
            tris = tris + 0.75 * APART_U * np.array([beams % 3 - 1 if shell.count != 16 else 0, beams - 14, 0.0])
            beams += 1
        elif shell.count == RODS:
            tris = tris + 1.5 * APART_U * np.array([rods % 4 - 1.5, 0.0, 0.0])
            rods += 1
        elif shell.count == 50:
            tris = tris + (0.0, 0.0, APART_U)  # a bar's end no longer lies in the plate it stands in
        out.append((shell.count, tris))
    return out


def joined(found: Sequence[tuple[int, np.ndarray]]) -> np.ndarray:
    """Shells as one soup."""
    return np.concatenate([tris for _, tris in found])


__all__ = ["AFT_U", "DISC_AT", "DISC_SCALE", "DISH_AT", "DISH_SCALE", "FORE_U", "LENGTH_M", "MODEL_FILE", "M_PER_U", "QUARTERS", "TURNS", "Drawn", "Group", "Shell", "bar",
           "in_quarter", "joined", "missing", "picked", "pieces", "placed", "shells", "stretched", "thinned", "turned", "z_of"]
