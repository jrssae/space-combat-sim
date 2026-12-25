"""The Victory's hull as capital modules: its source model's own shells (``parts/isa_victory_source.py``) sorted into damage sections and
painted by part (``parts/isa_victory_paint.py``), with collision hulls round pieces of the big ones.

Each section has a module of its big shells, which stop shots, and one of the small fittings on them, which do not. The lower hull, one
shell, is cut between faces into the core and the stern, and the blade under the neck into the hangar and the spine. The hangar's hall, deck
and door (``parts/isa_victory_bay.py``) are modules of their own, for they wear their own paint and no coats.

Authored frame: x to starboard, y up from the box's middle, z aft from the forward pod's nose; meters. The hull's own line lies at about
y -250, for the one upper wing is longer than the two lower ones are deep.
"""

from __future__ import annotations

import functools
from collections.abc import Callable, Sequence
from typing import NamedTuple

import numpy as np

from ..styles import Style
from . import Part
from . import capital as cp
from . import isa_victory_bay as bay
from . import isa_victory_paint as paint
from . import isa_victory_source as source
from .centauri_primus_hull import _hull, mesh_of
from .minbari_sharlin_charts import charted
from .minbari_sharlin_hull import _cells, _outermost, _step

FAR = 1.0e4
STERN_Z = 2560.0  # the lower hull is the core's ahead of here and the stern's behind it
FITTINGS = "_fittings"
HALL = "_hall"  # a module of what shows in the hangar
SMALL = ("pod_core", "neck_rail", "band", "barrel", "rod", "tip_part", "bridge", "small")  # parts shots pass through
DISC_FACES = 1000  # the bridge's disc is its one shell with more faces than this
AHEAD, ASTERN, UP = (0.0, 0.0, -1.0), (0.0, 0.0, 1.0), (0.0, 1.0, 0.0)


class Region(NamedTuple):
    """One module's faces: its section, and its shells, each with its part's name."""

    section: str
    shells: tuple[tuple[str, np.ndarray], ...]


def _side(x: float) -> str:
    return "_r" if x > 0.0 else "_l"


def section_of(name: str, at: np.ndarray) -> str:
    """The damage section of a shell, by its part and the middle of its box."""
    x, y, z = at
    if name.startswith("pod_") and name not in ("pod_shell", "pod_core") or name == "tip_part":
        return "pod_top" if y > 0.0 else "pod" + _side(x)
    if name in ("wing", "dome"):
        return "wing_top" if y > 0.0 else "wing" + _side(x)
    if name == "small" and (abs(x) > 150.0 or y > 20.0):
        far = y > 560.0 or (abs(x) > 600.0 and y < -560.0)
        return ("pod" if far else "wing") + ("_top" if y > 0.0 else _side(x))
    if name == "bridge":
        return "bridge" if z < 1990.0 and y < 0.0 else "wing_top" if y > 0.0 else "upper_body"
    if name in ("neck", "neck_rail", "band"):
        return "neck"
    if name in ("blade", "housing"):
        return "spine"
    if z < 716.0:
        return "bow"
    if z > 1880.0:
        if y < -345.0 and z < 2700.0:
            return "belly"
        if name in ("stern_plate", "trough") or (y < -190.0 and name != "plate"):
            return "stern" if z > STERN_Z else "core"
        return "upper_body" if z > 1700.0 else "neck"
    return "neck" if z < 1300.0 else "spine"  # the two long strips of the body's skin under the neck lie here too


@functools.lru_cache(maxsize=1)
def regions() -> dict[str, Region]:
    """Every module's shells."""
    out: dict[str, Region] = {}
    doors: list[tuple[str, np.ndarray]] = []

    def add(section: str, name: str, soup: np.ndarray) -> None:
        small = name in SMALL and not (name == "bridge" and len(soup) > DISC_FACES)
        key = section[:-2] + FITTINGS + section[-2:] if small and section[-2:] in ("_r", "_l") else section + (FITTINGS if small else "")
        kept = out.get(key, Region(section, ()))
        out[key] = Region(section, (*kept.shells, (name, soup)))

    def in_two(name: str, soup: np.ndarray, at: float, fore: str, aft: str) -> None:
        behind = soup[..., 2].mean(axis=1) > at
        add(fore, name, soup[~behind])
        add(aft, name, soup[behind])

    for name, shells in source.drawn()[0].items():
        for soup in shells:
            p = soup[..., :3].reshape(-1, 3)
            if name in ("blade", "neck"):
                soup = bay.cut(soup)
                roles = bay.roles_of(name, soup)
                shown = np.array([role is not None for role in roles])
                section = "bay" if name == "blade" else "neck"
                out[section + HALL] = Region(section, ((name, soup[shown & ~bay.lined(name, soup, roles)]),))
                soup = soup[~shown]
            if name in ("door", "door_frame"):
                doors.append((name, soup))
            elif name == "hull":
                in_two(name, soup, STERN_Z, "core", "stern")
            elif name == "blade":
                in_two(name, soup, bay.END_Z, "bay", "spine")
            else:
                add(section_of(name, 0.5 * (p.min(axis=0) + p.max(axis=0))), name, soup)
    out["bay" + HALL] = Region("bay", (*out["bay" + HALL].shells, *doors))
    return dict(sorted(out.items()))


# --- the engines --------------------------------------------------------------------------------------------------------
class Engine(NamedTuple):
    """A wing-tip pod's drive: the middle of its flat aft face, the way its short side points and half the size of what shines there."""

    name: str
    module: str
    at: tuple[float, float, float]
    up: tuple[float, float, float]


ENGINE_HALF_M = (58.0, 18.0)  # the panel between the pod's two caps, 126 m by 37 m, with a dark edge left round the light
ENGINE_OFF_M, ENGINE_DEEP_M = 2.6, 2.0  # the light lies this far astern of the face, in a bell this deep
ENGINES = (
    Engine("engine_top", "pod_top", (0.0, 673.7, 2491.9), (0.0, 1.0, 0.0)),
    Engine("engine_r", "pod_r", (708.9, -660.0, 2365.2), (0.857, -0.515, 0.0)),
    Engine("engine_l", "pod_l", (-708.9, -660.0, 2365.2), (-0.857, -0.515, 0.0)),
)


def engine_points(module: str) -> list[cp.Hardpoint]:
    """The drive a wing-tip pod carries. ``mouth_up`` turns its light with the pod."""
    out = []
    for e in ENGINES:
        if e.module == module:
            x, y, z = e.at
            params = {"share": 1.0 / 3.0, "radius_m": ENGINE_HALF_M[1], "throat": cp.throat(*ENGINE_HALF_M, 0.94, ENGINE_DEEP_M, square=True), "mouth_up": list(e.up)}
            out.append(cp.Hardpoint(e.name, cp.ENGINE, (x, y, z + ENGINE_OFF_M), AHEAD, UP, params))
    return out


# --- collision ------------------------------------------------------------------------------------------------------------------------
SPAN = {"r": paint.OUT_LOW, "l": paint.OUT_LOW * [-1.0, 1.0, 1.0]}  # out along a lower wing


def _along(points: np.ndarray, way: np.ndarray, cuts: Sequence[float]) -> list[np.ndarray]:
    """A soup's faces cut across a direction in the ship's cross section, as the corners of each piece."""
    turn = np.array([way, np.cross([0.0, 0.0, 1.0], way), [0.0, 0.0, 1.0]])
    return [c @ turn for c in _cells(points @ turn.T, (cuts, (), ()))]


def _beside_lane(blade: np.ndarray) -> list[np.ndarray]:
    """The corners of the blade's fore part in pieces that leave the deck, the hall and the way over the chin open: what lies under the deck, the
    walls on both sides of it, and the hall's back wall."""
    from tools.refview.compare import clip_slab  # noqa: PLC0415

    chin, rest = clip_slab(blade, 2, -FAR, bay.CHIN_Z), clip_slab(blade, 2, bay.CHIN_Z, FAR)
    half, floor, back = 0.5 * bay.CHIN_WIDE_M, float(bay.LO[1]), float(bay.HI[2]) - 1.0
    stops = (1265.0, float(bay.LO[2]))
    walls = [clip_slab(clip_slab(rest, 1, floor, FAR), 0, *side) for side in ((-FAR, 0.0), (0.0, FAR))]
    pieces = [*_cells(chin, ((-half, half), (), (980.0,))), *_cells(clip_slab(rest, 1, -FAR, floor), ((), (), stops))]
    pieces += [c for w in walls for c in _cells(clip_slab(w, 2, -FAR, back), ((), (), stops))]
    return [*pieces, *_cells(clip_slab(clip_slab(rest, 1, floor, FAR), 2, back, FAR), ((), (), ()), least=0.5)]


def hulls_of(key: str, region: Region) -> list[np.ndarray]:
    """The points each collision hull of a module goes round. The forward pod's four shells keep apart, so its slits stay open."""
    out: list[np.ndarray] = []
    plates = [s for n, s in region.shells if n == "plate"]
    for name, soup in region.shells:
        f = soup[..., :3]
        lo, hi = f.min(axis=(0, 1)), f.max(axis=(0, 1))
        z = lambda about, a=float(lo[2]), b=float(hi[2]): _step(a, b, about)  # noqa: E731
        if name == "pod_shell":
            out += _cells(f, ((), (), z(145.0)))
        elif name == "neck":
            out += _cells(f, ((), (), z(330.0)))
        elif name == "blade":
            out += _beside_lane(f) if key == "bay" else _cells(f, ((), (-262.0,), z(170.0)))
        elif name == "housing":
            out += _cells(f, ((), (), z(190.0))) if len(soup) > 1000 else []
        elif name == "hull":
            out += _cells(f, ((0.0,) if key == "stern" else (), (), z(110.0)))
        elif name == "body":
            out += _cells(f, ((), (), z(155.0))) if len(soup) > 1000 else []
        elif name == "belly":
            out += _cells(f, ((), (), z(170.0))) if hi[1] < -300.0 else []
        elif name == "wing":
            way = np.array([0.0, 1.0, 0.0]) if hi[1] > 0.0 else SPAN[key[-1]]
            s = f @ way
            out += _along(f, way, _step(float(s.min()), float(s.max()), 120.0))
        elif name in ("pod_inner", "pod_outer", "pod_fin"):
            out += _cells(f, ((), (), z(210.0)))
        elif name in ("dome", "tube", "trough", "stern_plate", "bridge"):
            out.append(f.reshape(-1, 3))
    if plates:
        p = np.concatenate(plates)[..., :3]
        stops = [-np.inf, *_step(float(p[..., 2].min()), float(p[..., 2].max()), 130.0), np.inf]
        middle = np.array([s[..., 2].mean() for s in plates])
        for a, b in zip(stops[:-1], stops[1:], strict=True):
            some = [s[..., :3] for s, m in zip(plates, middle, strict=True) if a <= m < b]
            if some:
                out.append(np.concatenate(some).reshape(-1, 3))
    return out


# --- the modules ----------------------------------------------------------------------------------------------------------------------
def modules(s: Style, points: Callable[[str], Sequence[cp.Hardpoint]]) -> list[cp.Module]:
    """Every module in its place and section; ``points`` gives the hardpoints a module carries."""
    lit = paint.panes()
    ours, wear = bay.added()
    out = []
    for key, region in regions().items():
        faces = np.concatenate([soup for _, soup in region.shells])
        roles = np.concatenate([paint.roles_of(name, soup) for name, soup in region.shells])
        hall = key == "bay" + HALL
        if hall:
            faces, roles = np.concatenate([faces, ours]), np.concatenate([roles, wear])
        small = FITTINGS in key or HALL in key
        shapes = () if small else tuple(h for k, p in enumerate(hulls_of(key, region)) if (h := _hull(f"{key}_{k}", _outermost(p))) is not None)
        if key in lit:
            panes, shine = lit[key]
            faces, roles = np.concatenate([faces, panes]), np.concatenate([roles, shine])
        mesh = charted(mesh_of(faces, roles, s))
        out.append(cp.Module(Part(key, mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), ""), shapes, tuple(points(key)), None, cp.LONE, 1.0, region.section,
                             cp.SKIN_FITTING if small else cp.SKIN_HULL, bool(shapes)))  # fmt: skip
    return out


__all__ = ["ENGINES", "FITTINGS", "Engine", "Region", "engine_points", "hulls_of", "modules", "regions", "section_of"]
