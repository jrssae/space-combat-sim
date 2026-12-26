"""The Warlock's hull as capital modules: its source model's own faces without the turrets (``parts/ea_warlock_source.hull``), sorted
into damage sections and into three kinds of surface. The turrets, models of their own, are ``parts/ea_warlock_guns.py``'s; the paint
over the base coat, the marks and the lights are ``parts/ea_warlock_paint.py``'s.

The model is one welded shell, so nothing in it names a part. What tells its surfaces apart is how flat they are: a *plate* is a run of
faces in one plane (within ``PLATE_DEG``) of at least ``PLATE_M2``.

* **armor**: the big plates of the upper hull (the roof, the shoulders, the upper flanks and the aft house). They wear the diamond pattern;
* **plates**: every other plate, in the fleet's plating;
* **works**: all that is not flat: braces, tanks, pipes, dishes, the engines' bells, the two bow cannons.

Each section draws one module of each kind it has. A plate is drawn whole in the section its middle lies in.

Frame: x to starboard, y up, z aft from the boom's tip; meters. The model is not mirrored: the upper bow cannon lies 23 m to starboard
and the aft fins carry three small turrets a side to starboard, two to port.
"""

from __future__ import annotations

import dataclasses
import functools
from collections.abc import Sequence
from typing import NamedTuple

import numpy as np

from ..core import collision as col
from ..core import coplanar
from ..core.curved_refine import skinned
from ..core.floating import parts as connected
from ..core.portable_math import hypot
from ..core.seams import SeamLayout
from ..styles import Style
from . import capital as cp
from . import ea_warlock_bays as bays
from . import ea_warlock_collision as collision
from . import ea_warlock_fore as fore
from . import ea_warlock_source as source
from . import ea_warlock_stern as stern
from .centauri_primus_hull import module_of

LENGTH_M = 1992.0
CREASE_DEG = 30.0
PLATE_DEG, PLATE_M2 = 2.0, 600.0
ARMOR_M2, ARMOR_Z, ARMOR_HALF_W = 1200.0, (280.0, 1450.0), 95.0  # an armor plate's least area, where its middle lies and how far out it reaches
ARMOR, PLATES, WORKS, FITTINGS, FRAMES = "armor", "plates", "works", "fittings", "frames"
SKIN_OF = {ARMOR: cp.SKIN_NONE, PLATES: cp.SKIN_HULL, WORKS: cp.SKIN_FITTING}
AHEAD, UP = (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)

# The stations the sections change at: the cannons' roots, the fore hull's end, the lower block's back wall, the fins, the neck, the
# engine block and the bells.
BOW_Z, BOOM_Z, BOOM_Y, FORE_Z, MID_Z, AFT_Z, NECK_Z, BLOCK_Z, BELLS_Z = 290.0, 440.0, -35.0, 620.0, 944.0, 1200.0, 1445.0, 1617.0, 1850.0
POD_X, POD_Z = 95.0, (940.0, 1125.0)  # the torpedo pods and their pylons lie this far out, between these stations


class Engine(NamedTuple):
    """One nozzle: its axis (x, y), its mouth's z, the throat's and the bell's radius at the mouth and how deep the throat's floor lies."""

    axis: tuple[float, float]
    mouth_z: float
    throat_m: float
    bell_m: float
    deep_m: float
    share: float


_SHARE = {stern.BIG: 0.236, stern.SMALL: 0.132}  # as the model's throats share the push by their areas
ENGINES = {name: Engine(b.axis, b.mouth_z, b.inner_m, b.outer_m, b.deep_m, _SHARE[tuple(b[1:])]) for name, b in stern.BELLS.items()}
BELL_M, BELL_WIDER_M = 75.0, 12.0  # a bell reaches this far ahead of its mouth and grows this much wider than at the mouth

DARK_WALLS_Z = 1700.0  # aft of this the cuts' walls lie in the shade round the engines' bells

HULL_POINTS, HULL_GAP_M = 32, 1.0  # a collision hull's corners at most, and how far its dropped corners may leave the skin outside it


def _unit(v: np.ndarray) -> np.ndarray:
    return v / np.maximum(np.sqrt((v * v).sum(axis=-1, keepdims=True)), 1e-12)


class Surface(NamedTuple):
    """The hull's faces with a normal at each corner, the plate each lies in, and each plate's area, normal, middle and box."""

    soup: np.ndarray
    plate: np.ndarray
    area: np.ndarray
    normal: np.ndarray
    middle: np.ndarray
    lo: np.ndarray
    hi: np.ndarray


def _plates(tris: np.ndarray, flat: np.ndarray) -> np.ndarray:
    """The plate of each face: faces that share an edge and lie in one plane are one plate."""
    _, corner = np.unique(np.round(tris.reshape(-1, 3), 3), axis=0, return_inverse=True)
    faces = corner.reshape(-1, 3).astype(np.int64)
    edges = np.sort(np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]]), axis=1)
    key = edges[:, 0] * (int(faces.max()) + 1) + edges[:, 1]
    order = np.argsort(key, kind="stable")
    same = key[order][1:] == key[order][:-1]
    a, b = order[:-1][same] % len(faces), order[1:][same] % len(faces)
    level = (flat[a] * flat[b]).sum(axis=1) > np.cos(np.radians(PLATE_DEG))
    home = list(range(len(faces)))

    def find(k: int) -> int:
        while home[k] != k:
            home[k] = home[home[k]]
            k = home[k]
        return k

    for i, j in zip(a[level].tolist(), b[level].tolist(), strict=True):
        i, j = find(i), find(j)
        if i != j:
            home[max(i, j)] = min(i, j)
    return np.unique(np.array([find(k) for k in range(len(faces))]), return_inverse=True)[1]


def _apart(soup: np.ndarray, group: np.ndarray) -> np.ndarray:
    """The soup with no two of its drawn pieces left sharing a plane (a piece: what hangs together of one ``group``'s faces). The
    model lays some of its parts flush over others; there the smaller piece gives way a little, so the two do not flicker."""
    pieces, where = [], []
    for g in np.unique(group):
        index = np.flatnonzero(group == g)
        label = connected(soup[index, :, :3])
        for k in range(int(label.max()) + 1):
            where.append(index[label == k])
            pieces.append(soup[where[-1], :, :3])
    out = soup.copy()
    for index, moved in zip(where, coplanar.separate_pieces(pieces), strict=True):
        out[index, :, :3] = moved
    return out


@functools.lru_cache(maxsize=1)
def surface() -> Surface:
    soup = np.concatenate(skinned(source.hull(), CREASE_DEG).corners(), axis=2)
    tris = soup[..., :3]
    cross = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    area = 0.5 * np.sqrt((cross * cross).sum(axis=1))
    flat, middle = _unit(cross), tris.mean(axis=1)
    plate = _plates(tris, flat)
    count = int(plate.max()) + 1
    total = np.bincount(plate, weights=area, minlength=count)
    summed = lambda v: np.stack([np.bincount(plate, weights=v[:, k] * area, minlength=count) for k in range(3)], axis=1)  # noqa: E731
    lo, hi = np.full((count, 3), np.inf), np.full((count, 3), -np.inf)
    np.minimum.at(lo, plate, tris.min(axis=1))
    np.maximum.at(hi, plate, tris.max(axis=1))
    return Surface(soup, plate, total, _unit(summed(flat)), summed(middle) / np.maximum(total[:, None], 1e-12), lo, hi)


def section_at(p: np.ndarray) -> np.ndarray:
    """The damage section each point lies in."""
    x, y, z = np.asarray(p, dtype=float).reshape(-1, 3).T
    out = np.full(len(z), "core", dtype=object)
    out[z < MID_Z] = "hangar"
    out[(z < MID_Z) & (y >= 0.0)] = "fore"
    out[(z < FORE_Z) & (y >= 0.0)] = "bridge"
    out[(z < BOW_Z) | ((z < BOOM_Z) & (y < BOOM_Y))] = "cannons"
    pod = (np.abs(x) > POD_X) & (z > POD_Z[0]) & (z < POD_Z[1])
    out[pod & (x > 0.0)] = "magazine_r"
    out[pod & (x < 0.0)] = "magazine_l"
    for name, z0 in (("aft", AFT_Z), ("neck", NECK_Z), ("reactor", BLOCK_Z), ("engines", BELLS_Z)):
        out[z >= z0] = name
    return out


def kinds(s: Surface) -> np.ndarray:
    """Each face's kind of surface."""
    reach = np.maximum(np.abs(s.lo[:, 0]), np.abs(s.hi[:, 0]))
    armor = ((s.area >= ARMOR_M2) & (s.normal[:, 1] > -0.1) & (s.lo[:, 1] > -1.0) & (s.hi[:, 1] > 20.0) & (s.middle[:, 2] > ARMOR_Z[0]) & (s.middle[:, 2] < ARMOR_Z[1])
             & (reach < ARMOR_HALF_W))  # fmt: skip
    kind = np.where(armor, ARMOR, np.where(s.area >= PLATE_M2, PLATES, WORKS)).astype(object)
    return kind[s.plate]


def in_throat(p: np.ndarray, engine: Engine, slack_m: float = 0.1) -> np.ndarray:
    """Whether points lie inside an engine's throat: within its round, between its floor and its mouth."""
    return (hypot(p[..., 0] - engine.axis[0], p[..., 1] - engine.axis[1]) < engine.throat_m + slack_m) & (p[..., 2] > engine.mouth_z - engine.deep_m - 0.5)


def roles(s: Surface, kind: np.ndarray) -> np.ndarray:
    """Each face's paint: its kind's, the engines' throats and bells, and the upper cannon's barrel."""
    tris = s.soup[..., :3]
    middle = tris.mean(axis=1)
    role = np.where(kind == ARMOR, "hull", np.where(kind == PLATES, "hull_panel", "fitting")).astype(object)
    role[(kind == WORKS) & (middle[:, 2] < BOW_Z) & (middle[:, 1] > 0.0)] = "barrel"
    flat = _unit(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]))
    for engine in ENGINES.values():
        throat = in_throat(tris, engine).all(axis=1)
        out = middle[:, :2] - np.asarray(engine.axis)
        reach = hypot(out[:, 0], out[:, 1])
        # A bell's inside is dark to its lip: the walls that face its axis, and what faces aft within its throat.
        within = (reach < engine.bell_m) & (middle[:, 2] > engine.mouth_z - BELL_M) & (middle[:, 2] < engine.mouth_z + 0.5)
        inward = (flat[:, :2] * out).sum(axis=1) < -0.3 * np.maximum(reach, 1e-9)
        floor = (reach < engine.throat_m) & (flat[:, 2] > 0.3) & (middle[:, 2] < engine.mouth_z - 1.0)
        off = hypot(tris[..., 0] - engine.axis[0], tris[..., 1] - engine.axis[1]).max(axis=1)
        bell = (kind == WORKS) & (off < engine.bell_m + BELL_WIDER_M) & (middle[:, 2] > engine.mouth_z - BELL_M)
        role[bell] = "bell"
        role[throat | (within & (inward | floor))] = "nozzle_throat"
    return role


def cut_walls(drawn: set[tuple[str, str]]) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """What closes the hull where it was cut open (``source.walls``), as a soup with each face's section, kind and paint. ``drawn``: the
    sections' kinds there are; a wall joins its section's plates."""
    tris = source.walls()
    flat = _unit(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]))
    soup, middle = np.concatenate([tris, np.repeat(flat[:, None], 3, axis=1)], axis=2), tris.mean(axis=1)
    section = section_at(middle)
    kind = np.array([PLATES if (name, PLATES) in drawn else WORKS for name in section], dtype=object)
    return soup, section, kind, np.where(middle[:, 2] > DARK_WALLS_Z, "hull_dark", "hull_panel").astype(object)


def key(section: str, kind: str) -> str:
    """A module's name: its section's with its kind, a side's mark last."""
    side = section[-2:] if section.endswith(("_r", "_l")) else ""
    return f"{section.removesuffix(side)}_{kind}{side}"


def home(position: Sequence[float]) -> str:
    """The module that carries a hardpoint at a place: its section's works."""
    return key(str(section_at(np.asarray(position, dtype=float))[0]), WORKS)


# --- collision ---------------------------------------------------------------------------------------------------------------------
def _hull(name: str, points: np.ndarray) -> col.Shape:
    """A hull round points, drawn out until what its dropped corners leave outside it is no more than ``HULL_GAP_M``."""
    shape = col.hull(name, points, HULL_POINTS, strict=False)
    size = np.ptp(points, axis=0)
    for _ in range(3):
        left_out = float((points @ np.asarray(shape.faces.normals).T - np.asarray(shape.faces.offsets)).max())
        if left_out <= HULL_GAP_M:
            break
        way = _unit((shape.points - shape.points.mean(axis=0)) / np.maximum(0.5 * size, 1.0))
        shape = col.hull(name, shape.points + (left_out - 0.5 * HULL_GAP_M) * way, HULL_POINTS, strict=False)
    return shape


def hollows() -> tuple[collision.Hollow, ...]:
    """The boxes the collision leaves open: the bays, and where the print's parts gave way to the ship's own."""
    return (*bays.HOLLOWS, *fore.HOLLOWS, *stern.HOLLOWS)


@functools.lru_cache(maxsize=1)
def shapes() -> dict[str, tuple[col.Shape, ...]]:
    """Each section's collision: a hull round each of its cells (``parts/ea_warlock_collision.py``)."""
    return _named(collision.pieces(source.solid(), hollows()), "")


@functools.lru_cache(maxsize=1)
def frame_shapes() -> dict[str, tuple[col.Shape, ...]]:
    """Each section's hulls round what was built on the ship: the bays' frames, the bow cannon and its drums, the neck's flanks and the bells."""
    return _named((*bays.solids(), *fore.solids(), *stern.solids()), FRAMES + "_")


def _named(pieces: Sequence[tuple[str, np.ndarray]], prefix: str) -> dict[str, tuple[col.Shape, ...]]:
    out: dict[str, list[col.Shape]] = {}
    for section, points in pieces:
        group = out.setdefault(section, [])
        group.append(_hull(f"{section}_{prefix}{len(group):02d}", points))
    return {k: tuple(v) for k, v in out.items()}


# --- the modules -------------------------------------------------------------------------------------------------------------------
def engine_points() -> list[cp.Hardpoint]:
    """The six engines: the game lights their throats and draws their plumes as they burn; coasting, they are dark."""
    out = []
    for name, e in ENGINES.items():
        params = {"share": e.share, "radius_m": e.throat_m, "housing": cp.housing(round(e.bell_m + BELL_WIDER_M, 2), BELL_M), "throat": cp.throat(e.throat_m, e.throat_m, 1.0, e.deep_m)}
        out.append(cp.Hardpoint(name, cp.ENGINE, (*e.axis, e.mouth_z), AHEAD, UP, params))
    return out


def modules(s: Style, points: Sequence[cp.Hardpoint], armor: SeamLayout) -> list[cp.Module]:
    """Every module of the hull in its section, with the hardpoints that lie in it; ``armor`` is the pattern the armor plates wear."""
    whole = surface()
    kind, role = kinds(whole), roles(whole, kinds(whole))
    section = section_at(whole.middle)[whole.plate]
    closing = cut_walls(set(zip(section.tolist(), kind.tolist(), strict=True)))
    soup, section, kind, role = (np.concatenate(pair) for pair in zip((whole.soup, section, kind, role), closing, strict=True))
    soup = _apart(soup, np.char.add(section.astype(str), np.asarray(kind).astype(str)))
    carried: dict[str, list[cp.Hardpoint]] = {}
    for point in (*points, *engine_points()):
        carried.setdefault(home(point.position), []).append(point)
    out = []
    for name in dict.fromkeys(section.tolist()):
        drawn = [k for k in (WORKS, PLATES, ARMOR) if ((section == name) & (kind == k)).any()]
        lost = [p.name for k in (ARMOR, PLATES, WORKS) if k not in drawn for p in carried.get(key(name, k), ())]
        if lost:
            raise ValueError(f"section {name!r} draws nothing that carries {lost}")
        # The section's hulls are dealt out among its modules, so each is solid: a hull stops a shot whichever module holds it.
        solid = shapes().get(name, ())
        for at, k in enumerate(drawn):
            mine, mark = (section == name) & (kind == k), key(name, k)
            hulls = [np.asarray(shape.points) for shape in solid[at::len(drawn)]]
            module = module_of(mark, name, soup[mine], role[mine], s, carried.get(mark, ()), SKIN_OF[k], hulls)
            out.append(dataclasses.replace(module, part=module.part.with_seams(armor)) if k == ARMOR else module)
    return out


__all__ = ["ARMOR", "ENGINES", "FITTINGS", "FRAMES", "LENGTH_M", "PLATES", "WORKS", "Engine", "Surface", "cut_walls", "engine_points", "frame_shapes", "hollows", "home", "in_throat", "key", "kinds", "modules", "roles", "section_at", "shapes", "surface"]
