"""The Drazi Stormfalcon's hull as capital modules: its source model's own faces (``parts/drazi_stormfalcon_source.py``) in damage
sections, with the collision, the guns (``parts/drazi_stormfalcon_guns.py``), the engines and the one thing added, the fighter bay under the
bow (``parts/drazi_stormfalcon_bay.py``).

Authored frame: x to starboard, y up, z aft from the nose; meters. A starboard part is built once and mirrored to port.
"""

from __future__ import annotations

import functools
from collections.abc import Callable, Sequence

import numpy as np

from ..core import collision as col
from ..core.portable_math import hypot
from ..styles import Style
from . import Part
from . import capital as cp
from . import drazi_stormfalcon_bay as bay
from . import drazi_stormfalcon_guns as guns
from . import drazi_stormfalcon_source as source
from . import panes
from .brakiri_avioki_hull import _sliced
from .centauri_primus_hull import _flat, _hull, mesh_of
from .drazi_stormfalcon_charts import charted

LENGTH_M = float(source.table()["length_m"])
AHEAD, UP = guns.AHEAD, guns.UP
# The two big shells are cut into sections: the bow with the bay from the body, and the waist from the bulb, at the front of its red panels.
BOW_Z, BULB_Z = 222.0, 611.5
BAND_Z = (356.9, 457.6)  # the ribbed band round the body's after end
PANELS_Z = (611.5, 631.6)  # the panels round the bulb's front
MIDDLE_Y = (40.0, 37.0)  # the height of the middle of each
TIP_Z, MUZZLE_Z = 199.6, 291.0  # the red tip of the spine's barrel, and the dark block at the end of a pod's

# --- which module a part is drawn in ----------------------------------------------------------------------------------------------
MODULE_OF = {
    "spine_barrel": "spine", "spine_plate": "spine", "spine_ring": "spine", "spine_fin": "spine_fins", "waist_frame": "waist", "waist_fitting": "waist", "well": "well", "well_fitting": "well",
    "conduit": "conduit", "conduit_fitting": "conduit", "keel": "keel", "keel_root": "keel_root", "ball": "ball", "ball_barrel": "ball", "ball_fitting": "ball", "cage": "cage", "bulb_blister": "cage",
    "blister": "blisters", "blister_barrel": "blisters", "wing_inner": "wing", "wing_outer": "wing", "gun_pod": "gun_pod", "pod_barrel": "gun_pod", "pod_ring": "gun_pod", "pod_slat": "gun_pod",
    "pod_fitting": "gun_pod", "outlet": "gun_pod", "outer_pod": "outer_pod", "outer_fin": "outer_pod", "collar": "outer_pod", "collar_disc": "outer_pod",
}  # fmt: skip
SECTION_OF = {"bow": "bow", "bay_fittings": "bow", "blisters": "bow", "body": "core", "spine": "spine", "spine_fins": "spine", "waist_hull": "waist", "waist": "waist", "well": "waist", "conduit": "waist",
              "keel": "keel", "keel_root": "keel", "ball": "keel", "bulb": "bulb", "bulb_frame": "bulb", "cage": "bulb", "wing": "wing_r", "gun_pod": "gun_pod_r", "outer_pod": "outer_pod_r"}  # fmt: skip
# The small parts shots pass through: they lie on or in a part that stops them.
LOOSE = ("spine_plate", "spine_ring", "waist_fitting", "well_fitting", "conduit_fitting", "ball_fitting", "bulb_blister", "pod_ring", "pod_slat", "pod_fitting", "collar", "collar_disc", "lens", "bulb")

# --- the collision ------------------------------------------------------------------------------------------------------------------
# A shell's faces are cut at these planes (axis, places) and a convex hull goes round what lies in each cell.
CUTS: dict[str, tuple[tuple[int, tuple[float, ...]], ...]] = {
    "body": ((2, (265.0, 310.0, 357.0, 405.0, 440.0, 470.0)), (0, (-58.0, 58.0))),
    "waist_hull": ((2, (560.0,)),),
    "bulb_frame": ((2, (632.0, 665.0, 715.0, 760.0, 795.0)),),
    "cage": ((2, (665.0, 715.0, 760.0, 795.0)),),
    "well": ((2, (506.0, 535.0)),),
    "conduit": ((2, (598.0, 631.0)),),
    "keel_root": ((2, (490.0, 520.0, 610.0)),),
    "spine_barrel": ((2, (252.0,)),),
    "spine_fin": ((2, (290.0,)),),
    "pod_barrel": ((2, (290.0, 316.0, 412.0)),),
    "wing_inner": ((0, (50.0, 90.0)), (2, (470.0, 520.0, 560.0))),
    "wing_outer": ((0, (165.0, 200.0, 232.0)), (2, (430.0, 500.0, 560.0))),
    "gun_pod": ((2, (470.0, 550.0)),),
    "outer_pod": ((2, (378.0, 540.0)),),
    "outer_fin": ((2, (430.0, 480.0)),),
}
BAY_SLAB_Z = (150.0, 185.0)


def _bow_cells(shell: np.ndarray) -> list[np.ndarray]:
    """The bow's cells, which leave the bay and the way out of it open: the nose ahead of it, both sides, and what is over and under it."""
    nose, rest = _sliced(shell, 2, (116.5,))
    cells = _sliced(nose, 2, (30.0, 70.0))
    rest = np.concatenate([rest, bay.local(rest.reshape(-1, 3)).reshape(-1, 3, 3)], axis=2)  # and each corner's place in the hall
    port, middle, starboard = _sliced(rest, 0, (-bay.HALF_W, bay.HALF_W))
    under, level, over = _sliced(middle, 4, (-bay.HALF_H + 1e-4, bay.HALF_H - 1e-4))
    back = level[level[..., 5].max(axis=1) < 0.1 - bay.DEPTH_M]
    wall = np.concatenate([back[..., :3], back[..., :3] - 1.5 * bay.OUT])
    return [*cells, *(c for side in (port, starboard) for c in _sliced(side, 2, BAY_SLAB_Z)), *_sliced(over, 2, BAY_SLAB_Z), *_sliced(under, 2, (185.0,)), wall]


def _cells(part: str, shell: np.ndarray) -> list[np.ndarray]:
    if part == "bow":
        return _bow_cells(shell)
    cells = [shell]
    for axis, places in CUTS.get(part, ()):
        cells = [c for cell in cells for c in _sliced(cell, axis, places) if len(c) > 3]
    return cells


# --- the engines ------------------------------------------------------------------------------------------------------------------
ENGINE_NAMES = {"outer_pod": ("low", "top"), "outlet": ("in", "out")}
BELLS = {"outer_pod": (0.85, 23.4), "outlet": (0.95, 13.6)}  # the floor against the mouth, and how deep it lies
# The inner pods' openings are rectangles inside a wide lip, half their width and their mean half height: one end stands 1.4 m lower than the other.
SLOTS = {"in": (5.607, 3.03), "out": (6.343, 3.07)}


def nozzles(part: str) -> list[dict]:
    return [n for n in source.table()["nozzles"] if n["part"] == part]


def engine_points(part: str) -> list[cp.Hardpoint]:
    """A pod's two starboard engines. All eight push alike."""
    floor, depth = BELLS[part]
    out = []
    for name, nozzle in zip(ENGINE_NAMES[part], nozzles(part), strict=True):
        w, h = nozzle["half"]
        bell = cp.throat(*SLOTS[name], floor, depth, square=True) if name in SLOTS else cp.throat(w, h, floor, depth)
        params = {"share": 0.125, "radius_m": round(0.5 * (w + h), 3), "throat": bell}
        out.append(cp.Hardpoint(f"engine_{'outer' if part == 'outer_pod' else 'inner'}_{name}_r", cp.ENGINE, nozzle["mouth"], AHEAD, UP, params))
    return out


def jet_points() -> list[cp.Hardpoint]:
    """The starboard outer pod's collar discs, each a maneuvering jet that blows straight out of the collar; they add no thrust."""
    discs = [np.array(e["box"]).reshape(2, 3) for e in source.table()["shells"] if e["part"] == "collar_disc"]
    middle = np.mean([0.5 * (low + high) for low, high in discs], axis=0)
    out = []
    for k, (low, high) in enumerate(discs):
        across = int(np.argmin(high - low))  # the way the disc is thin is the way it faces
        mouth, away = 0.5 * (low + high), np.zeros(3)
        away[across] = 1.0 if mouth[across] > middle[across] else -1.0
        mouth[across] = high[across] if away[across] > 0.0 else low[across]
        r = round(0.25 * float(np.sort(high - low)[1:].sum()), 3)
        params = {"radius_m": r, "throat": cp.throat(round(0.7 * r, 3), round(0.7 * r, 3), 0.8, round(0.2 * r, 3))}
        up = (0.0, 0.0, -1.0) if across == 1 else UP
        out.append(cp.Hardpoint(f"jet_{k + 1}_r", cp.JET, tuple(round(float(v), 3) for v in mouth), tuple(-away), up, params))
    return out


# --- the paint by part --------------------------------------------------------------------------------------------------------------
def _in_bore(c: np.ndarray, n: np.ndarray, at: Sequence[float], half: Sequence[float], depth: float, aft: bool) -> np.ndarray:
    """Which faces line a barrel's bore or a nozzle: its walls, and its floor."""
    off = c[:, :2] - np.asarray(at[:2])
    near = hypot(off[:, 0] / half[0], off[:, 1] / half[1]) < 1.12
    deep = (c[:, 2] - at[2]) * (-1.0 if aft else 1.0)
    way = n[:, 2] * (1.0 if aft else -1.0)
    wall = ((off * n[:, :2]).sum(axis=1) < 0.0) & (np.abs(n[:, 2]) < 0.9)
    return near & (deep > -0.1) & (deep < depth + 1.0) & (wall | ((way > 0.7) & (deep > 0.8 * depth)))


def _grooved(soup: np.ndarray, n: np.ndarray, middle_y: float, wide_m: float) -> np.ndarray:
    """Which faces of a ring of ribs lie in the grooves between them: their walls, and what is narrow across (``wide_m``)."""
    p = soup[..., :2] - np.array([0.0, middle_y])
    c = p.mean(axis=1)
    out = c / np.maximum(hypot(c[:, 0], c[:, 1]), 1e-6)[:, None]
    across = p[..., 1] * out[:, None, 0] - p[..., 0] * out[:, None, 1]
    return (np.ptp(across, axis=1) < wide_m) | (np.abs((n[:, :2] * out).sum(axis=1)) < 0.4)


def roles_of(part: str, soup: np.ndarray) -> np.ndarray:
    """The paint role of each face of a shell, by the part it is of and, on the big shells, by where it lies."""
    c, n = soup[..., :3].mean(axis=1), _flat(soup)
    role = np.full(len(soup), PAINT.get(part, "hull"), dtype=object)
    if part == "bow":
        role[bay.in_hall(c)] = "bay_wall"
    elif part == "body":
        band = (c[:, 2] > BAND_Z[0]) & (c[:, 2] < BAND_Z[1])
        role[band] = np.where(_grooved(soup[band], n[band], MIDDLE_Y[0], 1.3), "groove", "band")
    elif part == "bulb_frame":
        panels = c[:, 2] < PANELS_Z[1]
        role[panels] = np.where(_grooved(soup[panels], n[panels], MIDDLE_Y[1], 1.6), "groove", "panels")
    elif part == "spine_barrel":
        role[c[:, 2] < TIP_Z] = "tip"
    elif part == "pod_barrel":
        role[c[:, 2] < MUZZLE_Z] = "muzzle"
    for nozzle in nozzles(part):
        role[_in_bore(c, n, nozzle["mouth"], nozzle["half"], BELLS[part][1], aft=True)] = "nozzle_throat"
    for barrel in (b for b in source.table()["barrels"] if b["part"] == part):
        role[_in_bore(c, n, barrel["muzzle"], (barrel["radius"],) * 2, 90.0, aft=False)] = "bore"
    return role


PAINT = {
    "spine_barrel": "spine", "spine_plate": "steel", "spine_ring": "steel", "spine_fin": "spine", "waist_frame": "hull", "waist_fitting": "steel", "well": "well", "well_fitting": "steel",
    "conduit": "hull", "conduit_fitting": "steel", "keel": "hull", "keel_root": "hull", "ball": "steel", "ball_barrel": "barrel", "ball_fitting": "steel", "cage": "cage", "bulb": "bulb", "bulb_frame": "cage",
    "bulb_blister": "cage", "blister": "blister", "blister_barrel": "barrel", "gun_pod": "pod", "pod_barrel": "barrel", "pod_ring": "steel", "pod_slat": "steel", "pod_fitting": "steel",
    "outlet": "steel", "outer_pod": "pod", "outer_fin": "hull", "collar": "steel", "collar_disc": "rcs", "lens": "lens",
}  # fmt: skip


# --- the modules --------------------------------------------------------------------------------------------------------------------
def _shell_of(part: str) -> np.ndarray:
    return next(shell for entry, shell in source.flat_shells() if entry["part"] == part)


PANE_OUT = 0.5  # how far a pane's faces look away from the bulb's middle line; the bars' flanks look along it


def _windows(shell: np.ndarray) -> np.ndarray:
    """Which faces of the bulb glow: the sunken panes between the bars, which are the one big piece."""
    piece = panes.pieces(shell)
    way, size = panes.outward(shell, piece, MIDDLE_Y[1])
    pane = (way > PANE_OUT) & (np.arange(len(size)) != size.argmax())
    return pane[piece] & (shell[..., 2].min(axis=1) > PANELS_Z[1])


@functools.lru_cache(maxsize=1)
def regions() -> dict[str, tuple[tuple[str, np.ndarray], ...]]:
    """Every module's shells: each one's part and faces with smooth normals, starboard or on the middle line."""
    out: dict[str, list[tuple[str, np.ndarray]]] = {}
    for entry, shell in source.flat_shells():
        part = entry["part"]
        if part == "fore_hull":
            bow, body = _sliced(source.smooth(bay.cut(shell)), 2, (BOW_Z,))
            out["bow"], out["body"] = [("bow", bow)], [("body", body)]
        elif part == "after_hull":
            waist, bulb = _sliced(source.smooth(shell), 2, (BULB_Z,))
            out["waist_hull"] = [("waist_hull", waist)]
            lit = _windows(bulb[..., :3])
            out["bulb"], out["bulb_frame"] = [("bulb", bulb[lit])], [("bulb_frame", bulb[~lit])]
        else:
            key = MODULE_OF[part]
            if part in ("conduit_fitting", "well_fitting", "ball_fitting", "waist_fitting", "spine_plate", "spine_ring", "ball_barrel", "bulb_blister") and entry["box"][0] + entry["box"][3] > 2.0:
                key += "_side"  # one of a pair, on a part that stands on the middle line
            out.setdefault(key, []).append((part, source.smooth(shell)))
    out["spine"].append(("lens", source.smooth(guns.lens())))
    return {key: tuple(parts) for key, parts in out.items()}


def _shapes(key: str, parts: Sequence[tuple[str, np.ndarray]]) -> list[col.Shape]:
    out = []
    for k, (part, soup) in enumerate(parts):
        if part not in LOOSE:
            out += [h for n, cell in enumerate(_cells(part, soup[..., :3])) if (h := _hull(f"{key}_{k}_{n}", cell)) is not None]
    return out


def _is_pair(key: str) -> bool:
    return key.endswith("_side") or key in ("blisters", "spine_fins", "wing", "gun_pod", "outer_pod")


def points_on(key: str, glow: Sequence[float]) -> list[cp.Hardpoint]:
    """The hardpoints a module carries: its guns, its engines, its jets, the bay."""
    engines = {"gun_pod_r": "outlet", "outer_pod_r": "outer_pod"}
    jets = jet_points() if key == "outer_pod_r" else ()
    return [*guns.points_on(key), *(engine_points(engines[key]) if key in engines else ()), *jets, *(bay.points(glow) if key == "bow" else ())]


def modules(s: Style, glow: Sequence[float], more: Callable[[str], Sequence[cp.Hardpoint]] = lambda _key: ()) -> list[cp.Module]:
    """Every module in its section, the starboard one of each pair; ``glow`` is the bay lamps' color, ``more`` gives a module further
    hardpoints (its lights)."""
    out = []
    for key, parts in regions().items():
        pair = _is_pair(key)
        name = f"{key.removesuffix('_side')}_{'side_' if key.endswith('_side') else ''}r" if pair else key
        soup, role = np.concatenate([p for _, p in parts]), np.concatenate([roles_of(part, p) for part, p in parts])
        mesh, shapes = charted(mesh_of(soup, role, s)), _shapes(name, parts)
        part = Part(name, mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), "")
        points = (*points_on(name, glow), *more(name))
        out.append(cp.Module(part, tuple(shapes), points, None, cp.RIGHT if pair else cp.LONE, 1.0, SECTION_OF[key.removesuffix("_side")], cp.SKIN_HULL, bool(shapes)))
    fitted = [(role, source.smooth(faces)) for role, faces in bay.fittings()]
    mesh = mesh_of(np.concatenate([p for _, p in fitted]), np.concatenate([np.full(len(p), role, dtype=object) for role, p in fitted]), s)
    part = Part("bay_fittings", mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), "")
    return [*out, cp.Module(part, (), (), None, cp.LONE, 1.0, "bow", cp.SKIN_FITTING, covered=False)]


def drawn() -> np.ndarray:
    """The whole ship's faces, port twins and the bay with them, (n, 3, 3)."""
    flip = np.array([-1.0, 1.0, 1.0])
    out = []
    for key, parts in regions().items():
        for _, soup in parts:
            out.append(soup[..., :3])
            if _is_pair(key):
                out.append((soup[..., :3] * flip)[:, ::-1])
    return np.concatenate(out + [p for _, p in bay.fittings()])


__all__ = ["BAND_Z", "BOW_Z", "BULB_Z", "LENGTH_M", "LOOSE", "PANELS_Z", "SECTION_OF", "drawn", "engine_points", "modules", "nozzles", "points_on", "regions", "roles_of"]
