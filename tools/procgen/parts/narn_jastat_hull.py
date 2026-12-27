"""The Narn Jastat station's hull as capital modules: the blade ahead (``parts/narn_jastat_blade.py``) placed five times round the hub
(``parts/narn_jastat_hub.py``), each in its damage section and with the convex solids shots and ships meet.

The ring is solid in twenty pieces, so its opening stays open, and between the blades there is nothing but the links. The paint's pattern
and the lights are ``parts/narn_jastat_marks.py``'s.

Frame: the station's (``parts/narn_jastat_source.py``); its origin is on the hub's axis, in the blades' middle plane.
"""

from __future__ import annotations

import dataclasses
import functools
import json
from collections.abc import Callable, Iterable, Sequence
from pathlib import Path

import numpy as np

from ..core import collision as col
from ..core.geometry import Mesh
from ..styles import Style
from . import Part
from . import capital as cp
from . import narn_jastat_blade as blade
from . import narn_jastat_hub as hub
from . import narn_jastat_source as source
from .centauri_primus_hull import _flat, _hull, mesh_of, piece
from .ea_warlock_kit import Kit, _mesh
from .narn_gquan_hull import celled, charted

SPAN_M = source.SPAN_M
CELLS_FILE = Path(__file__).with_name("narn_jastat_data") / "collision.json"  # written by tools/refview/narn_jastat_collision.py
BLADES = ("blade_ahead", "blade_port", "blade_port_aft", "blade_starboard_aft", "blade_starboard")  # the sections, round to port
CHART_M = (np.inf, 210.0)  # the slab's faces are cut into lengths this long, so its long triangles fill the atlas
RING_PIECES, CROWN_PIECES, ROUND_POINTS = 20, 12, 10


@functools.lru_cache(maxsize=1)
def _slab() -> tuple[np.ndarray, np.ndarray]:
    """The model's own faces of the blade ahead, cut for the atlas, with their normals, and each one's paint."""
    tris = source.blade()
    soup = celled(np.concatenate([tris, np.repeat(_flat(tris)[:, None], 3, axis=1)], axis=2), CHART_M)
    return soup, blade.roles_of(soup[..., :3], soup[:, 0, 3:])


def _merged(a: Mesh, b: Mesh) -> Mesh:
    """Two meshes with charts of their own as one."""
    materials = tuple(dict.fromkeys((*a.materials, *b.materials)))
    paint = [np.array([materials.index(m) for m in x.materials])[x.face_material] for x in (a, b)]
    return Mesh(np.concatenate([a.vertices, b.vertices]), np.concatenate([a.faces, b.faces + len(a.vertices)]), np.concatenate(paint), materials,
                np.concatenate([a.face_chart, b.face_chart + int(a.face_chart.max()) + 1]), np.concatenate([a.face_uv, b.face_uv]),
                vertex_normal=np.concatenate([a.vertex_normal, b.vertex_normal]))  # fmt: skip


def _turned(mesh: Mesh, turn: np.ndarray) -> Mesh:
    return dataclasses.replace(mesh, vertices=mesh.vertices @ turn.T, vertex_normal=mesh.vertex_normal @ turn.T)


def _of(kit: Kit, s: Style, solid: bool) -> Mesh | None:
    """A kit's shapes that stop shots, or the others."""
    shapes = [shape for shape, _ in kit.shapes if shape.solid == solid]
    return _mesh(shapes, s) if shapes else None


# --- the solids --------------------------------------------------------------------------------------------------------------------
@functools.lru_cache(maxsize=1)
def _cells() -> list[list[float]]:
    return json.loads(CELLS_FILE.read_text(encoding="utf-8"))["blade"] if CELLS_FILE.is_file() else []


@functools.lru_cache(maxsize=1)
def blade_solids() -> tuple[col.Shape, ...]:
    """The blade ahead's convex pieces, its tubes and struts with it."""
    out = [p for box in _cells() if len(p := piece(source.blade_shell(), box))]
    for side in (-1.0, 1.0):
        out.append(_drum((side * blade.STRUT_X, 0.0, 0.0), (0.0, 0.0, -1.0), [(o, blade.STRUT_R) for o in blade.STRUT_OUT]))
        line = blade.tube_outline()
        for a, b in ((697.0, 812.0), (812.0, 958.0)):
            out.append(_drum((side * blade.TUBE_X, 0.0, 0.0), (0.0, 0.0, -1.0), [(o, r) for o, r in [*line, blade.MOUTH[1]] if a - 1.0 <= o <= b + 11.0]))
    return _shapes("blade", out)


def _drum(at: Sequence[float], axis: Sequence[float], line: Iterable[tuple[float, float]], sides: int = ROUND_POINTS) -> np.ndarray:
    """The corners round a turned part: (along the axis, radius) pairs."""
    way = np.asarray(axis, dtype=float)
    e = np.cross(way, (0.0, 1.0, 0.0) if abs(way[1]) < 0.9 else (1.0, 0.0, 0.0))
    f = np.cross(way, e)
    a = 2.0 * np.pi * (np.arange(sides) + 0.5) / sides
    ring = np.cos(a)[:, None] * e + np.sin(a)[:, None] * f
    return np.concatenate([np.asarray(at) + way * h + ring * r / np.cos(np.pi / sides) ** 0.5 for h, r in line])


def _arc(name: str, pieces: int) -> np.ndarray:
    """A ring's outline swept through the first of its pieces."""
    return np.array([(-np.sin(t) * r, h, -np.cos(t) * r) for t in 2.0 * np.pi * np.linspace(0.0, 1.0, 3) / pieces for r, h in source.profiles()[name]])


def _shapes(name: str, solids: Sequence[np.ndarray]) -> tuple[col.Shape, ...]:
    """The convex hulls round corners."""
    return tuple(h for k, p in enumerate(solids) if (h := _hull(f"{name}_{k}", p)) is not None)


def _round(name: str, shapes: Sequence[col.Shape], turns: Iterable[float]) -> tuple[col.Shape, ...]:
    """The same solids again at every turn round the hub (in blades)."""
    return tuple(dataclasses.replace(shape.transformed(source.turn(t), (0.0, 0.0, 0.0)), name=f"{name}_{k}_{i}") for k, t in enumerate(turns) for i, shape in enumerate(shapes))


def _stack(name: str, *spans: tuple[int, int]) -> list[np.ndarray]:
    """Runs of a turned part's outline, each a solid of its own."""
    line = source.profiles()[name]
    return [_drum((0.0, 0.0, 0.0), (0.0, 1.0, 0.0), [(h, r) for r, h in line[a : b + 1]], 12) for a, b in spans]


@functools.lru_cache(maxsize=1)
def hub_solids() -> dict[str, tuple[col.Shape, ...]]:
    """The hub's convex pieces by module, and one ``link``, ahead."""
    spoke = _drum((0.0, 0.0, 0.0), (0.0, 0.0, -1.0), hub.SPOKE, 8)
    around = lambda name, pieces: _round(name, _shapes(name, [_arc(name, pieces)]), [k * source.BLADES / pieces for k in range(pieces)])  # noqa: E731
    w, h, (a, b) = hub.PORT_HALF_W, hub.PORT_HALF_H, hub.PORT_OUT
    port = np.array([(x * w, y * h, -o) for o in (a, b) for x, y in ((1.0, 0.45), (0.68, 1.0), (-0.68, 1.0), (-1.0, 0.45), (-1.0, -0.45), (-0.68, -1.0), (0.68, -1.0), (1.0, -0.45))])
    line = source.profiles()["link"]
    at = (0.0, 0.0, -hub.LINK_OUT)
    ends = [[(x, r) for x, r in line if lo <= x <= hi] for lo, hi in ((-130.0, -96.0), (-97.0, -57.0), (-58.0, -37.0), (37.0, 58.0), (57.0, 97.0), (96.0, 130.0))]
    return {
        "core": (*_shapes("core", _stack("core", (0, 3), (3, 6), (6, 7), (7, 9), (9, 18), (18, 20))), *_round("spoke", _shapes("spoke", [spoke]), hub.HALF)),
        "ring": (*around("ring", RING_PIECES), *_round("port", _shapes("port", [port]), hub.HALF)),
        "mast": _shapes("mast", _stack("mast", (1, 5), (5, 11), (11, 13), (13, 14), (14, 18))),
        "crown": around("crown", CROWN_PIECES),
        "fins": (),
        "aerial": _shapes("aerial", _stack("aerial", (2, 19), (19, 30))),
        "link": _shapes("link", [*(_drum(at, (1.0, 0.0, 0.0), p, 8) for p in ends), _drum(at, (1.0, 0.0, 0.0), ((-38.0, 11.8), (-19.5, 19.3), (19.5, 19.3), (38.0, 11.8)), 8)]),
    }


# --- the modules -------------------------------------------------------------------------------------------------------------------
SECTION_OF = {"core": "core", "ring": "ring", "mast": "hub", "crown": "hub", "fins": "hub", "aerial": "core"}


def _module(name: str, section: str, mesh: Mesh, shapes: Sequence[col.Shape], points: Sequence[cp.Hardpoint], skin: str, covered: bool = True) -> cp.Module:
    return cp.Module(Part(name, mesh, {}, [], round(mesh.area() * cp.AREAL_DENSITY_KG_M2, 1), ""), tuple(shapes), tuple(points), None, cp.LONE, 1.0, section, skin, covered)


def modules(s: Style, points: Callable[[str], Sequence[cp.Hardpoint]]) -> list[cp.Module]:
    """Every module of the station; ``points`` gives the hardpoints a module carries. A blade is its ``slab`` with the tubes, and its
    ``fit``: what stands on it and lets shots through."""
    out = []
    kits = blade.kits()
    soup, role = _slab()
    solid = charted(mesh_of(soup, role, s), CHART_M)
    loose: Mesh | None = None
    for name, kit in kits.items():
        if name in ("works", "tubes"):  # the machinery wears the G'Quan's bright steel
            kit.shapes = [(shape._replace(role="core_steel") if shape.role == "steel" else shape, section) for shape, section in kit.shapes]
        if (own := _of(kit, s, True)) is not None:
            solid = _merged(solid, own)
        if (own := _of(kit, s, False)) is not None:
            loose = own if loose is None else _merged(loose, own)
    hubs, solids = hub.kits(), hub_solids()
    for k, section in enumerate(BLADES):
        turn = source.turn(k)
        side = section.removeprefix("blade_")
        out.append(_module(f"slab_{side}", section, _turned(solid, turn), _round(f"slab_{side}", blade_solids(), [k]), points(f"slab_{side}"), cp.SKIN_HULL))
        out.append(_module(f"fit_{side}", section, _turned(loose, turn), (), points(f"fit_{side}"), cp.SKIN_FITTING, False))
        half = source.turn(k + 0.5)
        link = Kit()
        link.shapes = [(hub.turned(shape, half), "") for shape, _ in hubs["link"].shapes]
        for part, stops in (("link", True), ("cage", False)):
            out.append(_module(f"{part}_{side}", section, _of(link, s, stops), _round(f"link_{side}", solids["link"], [k + 0.5]) if stops else (), (), cp.SKIN_FITTING, stops))
    for name, section in SECTION_OF.items():
        for stops in (True, False):
            mesh = _of(hubs[name], s, stops)
            if mesh is not None:
                key = name if stops else f"{name}_fit"
                out.append(_module(key, section, mesh, solids[name] if stops else (), points(key), cp.SKIN_HULL if stops else cp.SKIN_FITTING, stops))
    return out


__all__ = ["BLADES", "CELLS_FILE", "SPAN_M", "blade_solids", "hub_solids", "modules"]
