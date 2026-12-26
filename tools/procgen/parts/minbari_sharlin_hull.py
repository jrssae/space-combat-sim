"""The Minbari Sharlin's hull as capital modules: its source model's own faces (``parts/minbari_sharlin_source.py``) sorted into damage
sections, painted by part (``parts/minbari_sharlin_paint.py``), with a collision hull round each piece of them.

The model is one shell of six lobes and the webs between them, with fins, vanes, pods and stalks pushed into it. The shell is cut into a
fore and an aft half, between faces, so nothing of it is drawn twice. The docking bay in the bow plate and its rim are a section of their own
(``parts/minbari_sharlin_halls.py``).

Authored frame: x to starboard, y up from the box's middle, z aft from the foremost stalk's tip; meters.
"""

from __future__ import annotations

import functools
from collections.abc import Callable, Sequence
from typing import NamedTuple

import numpy as np

from ..styles import Style
from . import Part
from . import capital as cp
from . import minbari_sharlin_halls as halls
from . import minbari_sharlin_paint as paint
from . import minbari_sharlin_patches as patches
from . import minbari_sharlin_source as source
from .centauri_primus_hull import _hull, mesh_of
from .minbari_sharlin_charts import charted

FAR = 1.0e4
CORE_AFT_Z = 660.0  # the fore and the aft half of the shell meet here

# Each part's section and base paint. The shell is sorted by place (:func:`_shell_keys`).
SECTION = {"bow": "bow", "stalk_1": "bow", "stalk_2": "bow", "stalk_3": "bow", "stalk_4": "bow", "neck": "bridge", "dish": "bridge", "stalk_8": "reactor", "tail": "tail", "spar": "reactor", "rib": "core",
           "dorsal_fin": "dorsal", "dorsal_blade": "dorsal", "hall": "bay", "mouth": "bay", "side_vane": "side_vane", "aft_vane": "aft_vane", "ventral_fin": "ventral", "ventral_blade": "ventral", "pod": "ventral"}  # fmt: skip
SIDED_SECTIONS = ("side_vane", "aft_vane", "ventral")
BASE = {"rib": "rib", "tail": "vane", "side_vane": "vane", "aft_vane": "vane", "dish": "steel", "neck": "steel", "pod": "pod", "spar": "steel", "bow": "collar", "plate": "collar", "drive": "hollow", "slots": "hollow",
        **{f"stalk_{k}": "steel" for k in (1, 2, 3, 4, 8)}}  # fmt: skip
FITTINGS = ("stalk", "neck", "dish", "bow")


def _bare(name: str) -> tuple[str, str]:
    """A drawn part's name without its side, and its side."""
    return (name[:-2], name[-2:]) if name.endswith(("_r", "_l")) else (name, "")


class Region(NamedTuple):
    """One module's faces: its section, and each of its parts by name."""

    section: str
    part: str
    faces: np.ndarray


def _shell_keys(soup: np.ndarray) -> np.ndarray:
    """The module each face of the shell belongs to."""
    return np.where(soup[..., 2].mean(axis=1) < CORE_AFT_Z, "shell_fore", "shell_aft").astype(object)


@functools.lru_cache(maxsize=1)
def regions() -> dict[str, Region]:
    """Every module's faces."""
    out = {}
    for name, soup in source.drawn().items():
        if name == "shell":
            keys, kinds = _shell_keys(soup), patches.kinds()
            for key, section in (("shell_fore", "core"), ("shell_aft", "reactor")):
                out[key] = Region(section, "shell", soup[(keys == key) & (kinds == patches.SHELL)])
            out["plate"] = Region("core", "plate", soup[kinds == patches.PLATE])
            out["drive"] = Region("reactor", "drive", soup[kinds == patches.DRIVE])
            continue
        part, side = _bare(name)
        section = SECTION[part] + (side if SECTION[part] in SIDED_SECTIONS else "")
        if part.endswith("_fin"):
            dark = paint.slots(soup[..., :3])
            out[f"{name[:-2]}_slots{side}" if side else f"{name}_slots"] = Region(section, "slots", soup[dark])
            soup = soup[~dark]
        out[name] = Region(section, part, soup)
    return out


# Where the gravity drive pushes, by module: name, place, its share of the thrust. Nothing is drawn there: no nozzle and no light. The places
# stand inside the tail and the aft vanes, a pair low and one high, so the push goes through the ship's middle.
PUSH_R = 10.0
DRIVE = {"tail": ("drive_tail", (0.0, 60.0, 1050.0), 0.5), "aft_vane_r": ("drive_vane_r", (118.0, -60.0, 1200.0), 0.25),
         "aft_vane_l": ("drive_vane_l", (-118.0, -60.0, 1200.0), 0.25)}  # fmt: skip


def drive_points(module: str) -> list[cp.Hardpoint]:
    """The drive's push a module carries, for the flight and for what enemies aim at."""
    if module not in DRIVE:
        return []
    name, at, share = DRIVE[module]
    return [cp.Hardpoint(name, cp.ENGINE, at, (0.0, 0.0, -1.0), (0.0, 1.0, 0.0), {"share": share, "radius_m": PUSH_R})]


# --- collision ------------------------------------------------------------------------------------------------------------------------
LOBE_STEP_M = 118.0  # a lobe's collision hulls are about this long
LOBE_SIDES = 10
LID_IN_M = 4.0  # the lids on the lobes' open ends lie so far within the rim
HALL_END_Z = halls.BACK_Z + 2.0
HOLLOW_Z = 895.0  # astern of this the webs stand round the drive's open hollow


@functools.lru_cache(maxsize=3)
def _rim(name: str) -> np.ndarray:
    """How far astern a starboard lobe's rim reaches in each of the :data:`LOBE_SIDES` ways round it."""
    p = source.drawn()["shell"][..., :3].reshape(-1, 3)
    x, y = paint._curves()[name][0][-1, 1:3]
    p = p[(p[:, 0] > 0.0) & (p[:, 2] > 900.0)]
    p = p[np.abs(paint._on_curve(p, name)[1]) < 5.0]
    way = np.mod(np.round(np.arctan2(p[:, 1] - y, p[:, 0] - x) / (2.0 * np.pi / LOBE_SIDES)).astype(int), LOBE_SIDES)
    out = np.full(LOBE_SIDES, -np.inf)
    np.maximum.at(out, way, p[:, 2])
    return np.where(np.isfinite(out), out, out[np.isfinite(out)].min())


def _lobe_hulls(fore: bool) -> list[np.ndarray]:
    """Rings of points round the lobes' measured curves, two to a hull: the lobes are solid to shots, and their open ends are shut a few
    meters within the rim, which slants."""
    out = []
    turn = np.arange(LOBE_SIDES) * 2.0 * np.pi / LOBE_SIDES
    grow = 1.0 / np.cos(np.pi / LOBE_SIDES) * 0.985
    for name in paint.LOBES:
        t = paint._curves()[name][0]
        end = _rim(name) - LID_IN_M
        lo, hi = (t[0, 0], CORE_AFT_Z) if fore else (CORE_AFT_Z, float(end.max()))
        stops = np.linspace(lo, hi, round((hi - lo) / LOBE_STEP_M) + 1)
        for a, b in zip(stops[:-1], stops[1:], strict=True):
            for side in (1.0, -1.0):
                rings = []
                for z in (a, 0.5 * (a + b), b):
                    at = np.minimum(z, end)
                    x, y, r = (np.interp(at, t[:, 0], t[:, k]) for k in (1, 2, 3))
                    rings.append(np.column_stack([side * (x + grow * r * np.cos(turn)), y + grow * r * np.sin(turn), at]))
                out.append(np.concatenate(rings))
    return out


def _cells(faces: np.ndarray, cuts: Sequence[Sequence[float]], least: float = 3.0) -> list[np.ndarray]:
    """The corners of a soup's faces cut into cells by planes across x, y and z."""
    from tools.refview.compare import clip_slab  # noqa: PLC0415

    parts = [faces[..., :3]]
    for axis, planes in enumerate(cuts):
        edges = [-FAR, *planes, FAR]
        parts = [cut for p in parts for a, b in zip(edges[:-1], edges[1:], strict=True) if len(cut := clip_slab(p, axis, a, b))]
    return [p.reshape(-1, 3) for p in parts if np.sort(np.ptp(p.reshape(-1, 3), axis=0))[1] > least]


@functools.lru_cache(maxsize=1)
def _ways() -> np.ndarray:
    """Directions spread evenly over a ball."""
    k = np.arange(240) + 0.5
    y, turn = 1.0 - 2.0 * k / len(k), np.pi * (1.0 + np.sqrt(5.0)) * k
    flat = np.sqrt(1.0 - y * y)
    return np.column_stack([flat * np.cos(turn), y, flat * np.sin(turn)])


def _outermost(points: np.ndarray) -> np.ndarray:
    """The points a hull round all of them can touch, near enough: the farthest each way, after the box is made a cube."""
    size = np.maximum(np.ptp(points, axis=0), 1.0)
    return points[np.unique(((points / size) @ _ways().T).argmax(axis=0))]


def _off_lobes(faces: np.ndarray) -> np.ndarray:
    return faces[paint.on_lobe(faces[..., :3].mean(axis=1), faces[..., :3].mean(axis=1))[0] < 0]


def _round_hall(faces: np.ndarray) -> list[np.ndarray]:
    """The webs beside, over and under the docking bay's hall: cells like the others', cut along its box, and none in it."""
    half, high = halls.HALL[0] + 1.6, halls.HALF_H + 1.6
    cells = _cells(faces, ((-55.0, -half, half, 55.0), (-270.0, halls.MID_Y - high, halls.MID_Y + high, -100.0, 20.0), ()), 14.0)
    middle = [0.5 * (c.min(axis=0) + c.max(axis=0)) for c in cells]
    return [c for c, m in zip(cells, middle, strict=True) if abs(m[0]) > half or abs(m[1] - halls.MID_Y) > high]


def _step(lo: float, hi: float, about: float) -> list[float]:
    """Even cuts between two places."""
    n = max(1, round((hi - lo) / about))
    return [lo + (hi - lo) * k / n for k in range(1, n)]


def hulls_of(key: str, region: Region) -> list[np.ndarray]:
    """The points each collision hull of a module goes round."""
    f, part = region.faces, region.part
    if part in ("plate", "drive", "slots", "mouth"):
        return []  # the shell's and the fins' own hulls go round these too
    if part.endswith("_fin"):
        f = source.drawn()[key]
    if part == "shell":
        from tools.refview.compare import clip_slab  # noqa: PLC0415

        soup = source.drawn()["shell"]
        web = _off_lobes(soup[_shell_keys(soup) == key])
        if key in ("shell_fore", "shell_aft"):
            fore = key == "shell_fore"
            across, up = (-55.0, 55.0), (-270.0, -225.0, -170.0, -100.0, 20.0)
            if fore:
                beside, aft = clip_slab(web[..., :3], 2, -FAR, HALL_END_Z), clip_slab(web[..., :3], 2, HALL_END_Z, FAR)
                return _lobe_hulls(True) + _round_hall(beside) + _cells(aft, (across, up, (0.5 * (HALL_END_Z + CORE_AFT_Z),)), 14.0)
            # Ahead of the drive's hollow the ship is solid; round it the webs are followed, so it stays open.
            ahead = _cells(web, ((-84.0, 84.0), (-270.0, -235.0, -185.0, -138.0, -78.0, 20.0), (780.0, HOLLOW_Z)), 12.0)
            walls = _cells(web, ((-45.0, 45.0), (-270.0, -190.0, -138.0, -78.0, 20.0, 85.0), (HOLLOW_Z,)), 12.0)
            solid = [c for c in ahead if c[:, 2].max() <= HOLLOW_Z + 0.1]
            return _lobe_hulls(False) + solid + [c for c in walls if c[:, 2].min() >= HOLLOW_Z - 0.1]
    if part == "hall":
        return halls.walls()
    if part == "bow":  # its blocks over and under the docking bay's mouth, and what stands beside it: the mouth stays open
        return _cells(f, ((-27.0, 27.0), (halls.BLOCK_Y[0] + 0.1, halls.BLOCK_Y[1] - 0.1), ()), 2.0)
    if part == "rib":
        return _cells(f, ((), (-60.0, 20.0), _step(372.0, 950.0, 82.0)))
    if part == "tail":
        return _cells(f, ((), (-150.0, -50.0), _step(840.0, 1600.0, 126.0)))
    if part in ("side_vane", "aft_vane"):
        middle = -307.0 if part == "side_vane" else -95.0
        lo = float(f[..., 2].min())
        return _cells(f, ((), (middle - 24.0, middle + 24.0), _step(lo, float(f[..., 2].max()), 95.0)), 1.5)
    if part == "dorsal_fin":
        return _cells(f, ((), (60.0, 150.0, 240.0, 330.0, 430.0), (560.0, 640.0)))
    if part == "dorsal_blade":
        return _cells(f, ((), _step(468.0, 976.0, 72.0), ()))
    if part == "ventral_fin":
        return _cells(f, ((), _step(-706.0, -255.0, 75.0), ()))
    if part == "ventral_blade":
        return _cells(f, ((), _step(-976.0, -683.0, 72.0), ()))
    if part == "pod":
        return _cells(f, ((), (-613.0,), (612.0,)), 2.0)
    if part == "stalk_8":
        return _cells(f, ((), (140.0,), ()), 2.0)
    if part == "stalk_1":
        return _cells(f, ((), (-103.0, -62.0), ()), 2.0)
    if part in ("stalk_2", "stalk_3", "stalk_4"):
        return _cells(f, ((0.0,), (), ()), 2.0)
    if part == "spar":
        return _cells(f, ((), (), (900.0,)), 2.0)
    if part == "dish":
        return _cells(f, ((), (), (452.0,)))
    return [f[..., :3].reshape(-1, 3)]


# --- the modules ----------------------------------------------------------------------------------------------------------------------
def modules(s: Style, points: Callable[[str], Sequence[cp.Hardpoint]]) -> list[cp.Module]:
    """Every module in its place and section; ``points`` gives the hardpoints a module carries."""
    lit = paint.panes()
    out = []
    for key, region in regions().items():
        section, part, faces = region
        roles = np.array(source.bay_kinds()[part], dtype=object) if part in ("hall", "mouth") else np.full(len(faces), BASE.get(part, "hull"), dtype=object)
        shapes = tuple(h for k, p in enumerate(hulls_of(key, region)) if (h := _hull(f"{key}_{k}", _outermost(p))) is not None)
        if key in lit:
            faces, roles = np.concatenate([faces, lit[key]]), np.concatenate([roles, paint.pane_roles(key)])
        mesh = charted(mesh_of(faces, roles, s))
        skin = cp.SKIN_NONE if part in ("hall", "mouth") else cp.SKIN_FITTING if part.startswith(FITTINGS) else cp.SKIN_HULL
        out.append(cp.Module(Part(key, mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), ""), shapes, tuple(points(key)), None, cp.LONE, 1.0, section, skin, bool(shapes)))
    return out


__all__ = ["BASE", "CORE_AFT_Z", "Region", "drive_points", "hulls_of", "modules", "regions"]
