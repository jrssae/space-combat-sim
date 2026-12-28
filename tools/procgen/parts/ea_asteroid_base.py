"""The Earth asteroid base put together, in either form: its modules, sections, bays and lights.

* **military** (``assets/ea_asteroid_base.py``): the three towers, five fighter bays open at both ends, the shuttle bay.
* **colony** (``assets/ea_asteroid_colony.py``): the same rock with its fighter bays never dug (``plugs``) and no tower ahead.

The buildings are the body. The rock is a piece of its own, the same in both forms, so that it has its own maps and its own stone tile; so
are the colony's plugs. Frame as ``ea_asteroid_base_source.py``'s.
"""

from __future__ import annotations

import dataclasses
import functools
from collections.abc import Sequence

import numpy as np

from ..core import capital as cap
from ..core import collision as col
from ..core import far_backing, far_mesh
from ..core.geometry import Mesh
from ..styles import Style
from ..styles import ea_asteroid_base as looks
from . import capital as cp
from . import capital_bays as bays
from . import capital_fittings as fittings
from . import ea_asteroid_base_guns as guns
from . import ea_asteroid_base_shapes as shapes
from . import ea_asteroid_base_source as source
from . import ea_asteroid_base_works as works
from .ea_asteroid_base_source import FIGHTER_BAYS, SHUTTLE_BACK_Z, SHUTTLE_BAY, Bay

ROCK, PLUGS = "rock", "plugs"  # the pieces beside the buildings
BUILDINGS_PX, ROCK_PX, PLUGS_PX = 2048, 2048, 512
FINE_REACH_M = 1.9  # the downloaded skin's corners stand 1.2 m apart
ROCK_DENSITY, ROCK_FILL = 2200.0, 0.8  # kg a cubic meter, and how much of the rock was not dug out
LAYER_Y = (-38.5, -6.0)  # where the rock's three sections part: in the deck under the fighter bays, and over them
LAYERS = ("keel", "middle", "crown")
# Along each tower, where its outline steps: one shape between each two.
STEPS = {"tower_top": (52.0, 65.45, 70.6, 76.0), "tower_fore": (-71.5, -66.35, -61.65, -40.0), "tower_aft": (21.0, 39.75, 49.25, 61.85, 74.5)}
RED, GREEN, WHITE = (1.0, 0.05, 0.03), (0.05, 1.0, 0.1), (1.0, 1.0, 1.0)
BEACON = (1.0, 0.22, 0.05)
WORK_WHITE = [1.0, 0.87, 0.68]
UP = (0.0, 1.0, 0.0)


def sections(military: bool) -> tuple[cap.Section, ...]:
    """The damage sections. There is no reactor among them: a rock this size is not blown up, it is put out of action."""
    lost = {"keel": 0.20, "middle": 0.26, "crown": 0.20} if military else {"keel": 0.24, "middle": 0.27, "crown": 0.24}
    rock = [cap.Section(f"rock_{layer}", "structure", share, piece=ROCK) for layer, share in lost.items()]
    own = [cap.Section("command", "bridge", 0.10), cap.Section("tower_aft", "habitat", 0.06), cap.Section("shuttle_bay", "hangar", 0.08)]
    if military:
        return tuple([*own, cap.Section("tower_fore", "structure", 0.05), cap.Section("fighter_bays", "hangar", 0.05), *rock])
    return tuple([*own, *rock, cap.Section("face", "structure", 0.01, piece=PLUGS)])


def pieces(military: bool) -> tuple[cap.PieceSpec, ...]:
    out = [cap.PieceSpec(cap.HULL_PIECE, BUILDINGS_PX, normal_shrink=8, backs=True), cap.PieceSpec(ROCK, ROCK_PX, fixed=True)]
    return tuple(out if military else [*out, cap.PieceSpec(PLUGS, PLUGS_PX, fixed=True)])


@functools.cache
def fine() -> Mesh:
    """The rock as downloaded, for the normal maps."""
    points, faces = source.fine_rock()
    return Mesh(points, faces, np.zeros(len(faces), dtype=np.int64), (looks.ea_asteroid_base(looks.MILITARY).style.material("rock"),))


def with_bay_walls(_corners: np.ndarray, samples: far_mesh.Samples, cell_m: float) -> far_mesh.Samples:
    """The rock's samples for its far mesh, with those of its walls along the bays (``works.rock_walls``), which have no paint."""
    tris = works.rock_walls()
    walls = far_mesh.sample(tris, np.zeros((len(tris), 3, 2)), np.full(len(tris), far_mesh.NO_SURFACE), cell_m / far_mesh.SAMPLES_PER_CELL)
    return far_mesh.Samples(*(np.concatenate([getattr(samples, key), getattr(walls, key)]) for key in ("position", "normal", "uv", "surface")))


def far_care() -> dict[str, far_mesh.FarCare]:
    """What each piece asks of its far mesh. The buildings' bays and the plugs are sheets with nothing behind them."""
    backed = far_mesh.FarCare(prepare=far_backing.with_backs)
    return {cap.HULL_PIECE: backed, ROCK: far_mesh.FarCare(prepare=with_bay_walls), PLUGS: backed}


def _layers(soup: np.ndarray) -> dict[str, np.ndarray]:
    """The rock's skin cut level into its three sections."""
    low, rest = source.split(soup, np.array(UP), LAYER_Y[0])
    middle, high = source.split(rest, np.array(UP), LAYER_Y[1])
    return dict(zip(LAYERS, (low, middle, high), strict=True))


def _volume(soup: np.ndarray) -> float:
    tris = soup[..., :3]
    return abs(float(np.einsum("ij,ij->i", tris[:, 0], np.cross(tris[:, 1], tris[:, 2])).sum()) / 6.0)


def rock_modules(military: bool, style: Style) -> list[cp.Module]:
    kept = shapes.rock_shapes(military)  # their hulls leave hair cracks deep inside: a few blocks shut them
    if military:
        kept = {"keel": [*kept["keel"], col.box("rock_deck", (-53.8, -39.8, -32.3), (5.0, 3.0, 5.0))],
                "middle": [*kept["middle"], col.box("rock_core", (-71.5, -7.9, 3.3), (11.0, 3.0, 8.0))],
                "crown": [*kept["crown"], col.box("rock_brow", (56.0, 26.0, -20.6), (5.0, 3.0, 14.0))]}
    else:
        kept = {**kept, "keel": [*kept["keel"], col.box("rock_deck", (0.0, -38.6, -36.0), (98.0, 4.4, 11.0))],
                "middle": [*kept["middle"], col.box("rock_core", (0.0, -15.0, -9.5), (80.0, 26.0, 53.0))]}
    mass = _volume(source.closed_rock()) * ROCK_DENSITY * ROCK_FILL
    layers = _layers(source.rock())
    area = {layer: works.rock_mesh(soup, style).area() for layer, soup in layers.items()}
    out = []
    for layer, soup in layers.items():
        made = cp.module(f"rock_{layer}", works.rock_mesh(soup, style), kept[layer], skin=cp.SKIN_NONE).in_section(f"rock_{layer}").on_side(cp.LONE)
        out.append(dataclasses.replace(made, part=dataclasses.replace(made.part, mass_kg=round(mass * area[layer] / sum(area.values()), 1))))
    if not military:
        for k, bay in enumerate(FIGHTER_BAYS):
            soup = source.plugs(bay)
            front = soup[soup[..., 2].mean(axis=1) < 0.0]
            skin = [col.box_around(f"plug_{k + 1}_{end}", _inset(part[..., :3].reshape(-1, 3))) for end, part in (("front", front), ("back", soup[soup[..., 2].mean(axis=1) >= 0.0]))]
            out.append(cp.module(f"plug_{k + 1}", works.rock_mesh(soup, style), skin, skin=cp.SKIN_NONE).in_section("face").on_side(cp.LONE))
    return out


def _inset(points: np.ndarray) -> np.ndarray:
    """A thin box's points well inside the rock behind a plug, so that the plug's section has a place without standing out of the rock."""
    lo, hi = points.min(axis=0), points.max(axis=0)
    behind = hi[2] + 1.0 if hi[2] < 0.0 else lo[2] - 2.0
    return np.array([[x, y, z] for x in (lo[0] + 4.0, hi[0] - 4.0) for y in (lo[1] + 2.0, hi[1] - 2.0) for z in (behind, behind + 1.0)])


def _stack(name: str, soup: np.ndarray, axis: int, cuts: Sequence[float]) -> list[col.Shape]:
    """A hull round each part of a mesh between two cuts along an axis."""
    normal = np.zeros(3)
    normal[axis] = 1.0
    out = []
    for k, (low, high) in enumerate(zip(cuts, cuts[1:], strict=False)):
        part = source.split(source.split(soup, normal, low)[1], normal, high)[0]
        if len(part):
            out.append(col.hull(f"{name}_{k + 1}", part[..., :3].reshape(-1, 3), strict=False))
    return out


def tower_modules(which: str, section: str, style: Style) -> list[cp.Module]:
    """A tower and its dish."""
    axis = source.TOWER_BOTTOM[f"tower_{which}"][0]
    soups = source.buildings()
    bowl = soups[f"dish_{which}"]
    span = bowl[..., axis]
    dish_cuts = np.linspace(span.min() - 0.01, span.max() + 0.01, 3)
    return [cp.module(f"tower_{which}", works.tower(f"tower_{which}", style), _stack(f"tower_{which}", soups[f"tower_{which}"], axis, STEPS[f"tower_{which}"]), skin=cp.SKIN_FITTING)
            .in_section(section).on_side(cp.LONE),
            cp.module(f"dish_{which}", works.dish(f"dish_{which}", style), _stack(f"dish_{which}", bowl, axis, dish_cuts), skin=cp.SKIN_NONE).in_section(section).on_side(cp.LONE)]


def _wall(name: str, bay: Bay, side: int, z0: float, z1: float, thick: float) -> col.Shape:
    """One of a bay's six walls as a slab, its face a hair behind the drawn one."""
    inner, outer = bay.outline(0.02), bay.outline(thick)
    corners = np.array([line[k % 6] for line in (inner, outer) for k in (side, side + 1)])
    return col.hull(name, np.concatenate([np.column_stack([corners, np.full(4, z)]) for z in (z0, z1)]), strict=False)


def _bay_point(bay: Bay, mouth: float, back: float, half_w: float, half_h: float, **params) -> cp.Hardpoint:
    """A bay's hardpoint as ``capital_bays.launch_bay`` gives one, its mouth at z ``mouth``."""
    out = 1.0 if mouth > back else -1.0
    y = bay.y - half_h / 3.0
    return cp.Hardpoint(bay.name, cp.BAY, (bay.x, y, 0.5 * (mouth + back)), (0.0, 0.0, out), UP,
                        {bays.EXIT: (bay.x, y, mouth), "mouth_m": [round(2.0 * half_w, 3), round(2.0 * half_h, 3)], "depth_m": round(abs(mouth - back), 3), **params})


def _bay_lamp(name: str, at: Sequence[float], color: list[float], **params) -> cp.Hardpoint:
    return cp.Hardpoint(name, cp.LIGHT, tuple(at), (0.0, 0.0, -1.0), UP, {"role": bays.BAY_LIGHT_ROLE, "colour": color, "steady": True, **params})


def fighter_bay_modules(style: Style) -> list[cp.Module]:
    """The five ways through the rock. Their side walls are the rock's own shapes; deck and roof are the bays' section."""
    out = []
    for bay in FIGHTER_BAYS:
        mesh, z0, z1 = works.fighter_bay(bay, style)
        walls = [_wall(f"{bay.name}_{word}", bay, side, z0, z1, 0.8) for word, side in (("roof", 1), ("deck", 4))]
        points = [_bay_point(bay, z0, z1, bay.half_w, bay.half_h, through=True),
                  _bay_lamp(f"{bay.name}_light", (bay.x, bay.y + 2.6, 0.5 * (z0 + z1)), WORK_WHITE, range_m=48.0, energy=2.2, attenuation=0.8, specular=0.3)]
        out.append(cp.module(bay.name, mesh, walls, points, skin=cp.SKIN_NONE).in_section("fighter_bays").on_side(cp.LONE))
    return out


def shuttle_modules(style: Style) -> list[cp.Module]:
    """The shuttle bay, open aft, with its two doors standing open and their hinges."""
    bay, back = SHUTTLE_BAY, SHUTTLE_BACK_Z
    mesh = works.shuttle_bay(style)
    mouth = works.FRAME_Z
    floor = bay.y - bay.half_h
    solids = [_wall(f"shuttle_bay_wall_{k + 1}", bay, k, back, mouth, works.FRAME_W) for k in range(6)]
    solids += [col.box("shuttle_bay_back", (bay.x, bay.y, back - 0.5), (2.0 * bay.half_flat, 2.0 * bay.half_h, 1.0)),
               col.box("shuttle_bay_lock", (bay.x, floor + 4.75, back + 0.35), (18.0, 9.5, 0.7)),
               col.box("shuttle_bay_control", (bay.x, bay.y + 5.5, back + 1.4), (24.0, 5.8, 2.8))]
    depth = mouth - back
    points = [_bay_point(bay, mouth, back, bay.half_w, bay.half_h),
              _bay_lamp("shuttle_bay_light", (bay.x, bay.y + 7.0, back + 0.5 * depth), WORK_WHITE, range_m=70.0, energy=1.8, attenuation=0.8, specular=0.3)]
    out = [cp.module(bay.name, mesh, solids, points, skin=cp.SKIN_NONE)]
    for k, word in enumerate(("lower", "upper")):
        slab, pivot = works.door(k, style), works.hinge(k, style)
        out.append(cp.module(f"door_{word}", slab, [col.hull(f"door_{word}", slab.vertices, strict=False)], skin=cp.SKIN_FITTING))
        x = pivot.vertices[:, 0]
        middle = 0.5 * (x.min() + x.max())
        halves = [col.hull(f"hinge_{word}_{side}", pivot.vertices[keep], strict=False) for side, keep in (("port", x <= middle), ("starboard", x >= middle))]
        out.append(cp.module(f"hinge_{word}", pivot, halves, skin=cp.SKIN_FITTING))
    return [m.in_section("shuttle_bay").on_side(cp.LONE) for m in out]


def _on_rock(x: float, y: float, z: float, axis: int) -> tuple[float, float, float]:
    """The rock's outermost point along ``axis`` over a place: where a lamp stands. The place's own number there gives the side."""
    at = np.array([x, y, z])
    tris = source.closed_rock()[..., :3]
    other = [k for k in range(3) if k != axis]
    middle = tris.mean(axis=1)
    near = np.linalg.norm(middle[:, other] - at[other], axis=1) < 4.0
    way = 1.0 if at[axis] > 0.0 else -1.0
    at[axis] = way * float((way * middle[near][:, axis]).max())
    return tuple(float(v) for v in at)


def light_modules(military: bool) -> list[cp.Module]:
    """The running lights: red to port, green to starboard, white on the top tower, a red beacon at the ends of the base and two white
    lamps either side of the shuttle bay's mouth."""
    lamp = fittings.lamp
    port, starboard, keel = _on_rock(-90.0, 0.0, -10.0, 0), _on_rock(90.0, 0.0, -10.0, 0), _on_rock(0.0, -80.0, -10.0, 1)
    aft = float(source.buildings()["tower_aft"][..., 2].max())
    top = source.buildings()["tower_top"][..., :3].reshape(-1, 3)
    peak = top[top[:, 1].argmax()]
    out = [
        lamp("light_port", "port", RED, 220.0, 1.6).mounted(port, (-1.0, 0.0, 0.0)).in_section("command"),
        lamp("light_starboard", "starboard", GREEN, 220.0, 1.6).mounted(starboard, (1.0, 0.0, 0.0)).in_section("command"),
        lamp("light_top", "top", WHITE, 220.0, 1.2).mounted(tuple(float(v) for v in peak), UP).in_section("command"),
        lamp("light_keel", "beacon", BEACON, 260.0, 1.6).mounted(keel, (0.0, -1.0, 0.0)).in_section("shuttle_bay"),
        lamp("light_aft", "beacon", BEACON, 260.0, 1.6).mounted((10.0, 19.1, aft), (0.0, 0.0, 1.0), UP).in_section("tower_aft"),
    ]
    for word, side in (("port", -1.0), ("starboard", 1.0)):
        at = (SHUTTLE_BAY.x + side * SHUTTLE_BAY.half_flat, SHUTTLE_BAY.y + SHUTTLE_BAY.half_h + 0.5 * works.FRAME_W, works.FRAME_Z)
        out.append(lamp(f"light_shuttles_{word}", "top", WHITE, 120.0, 0.9).mounted(at, (0.0, 0.0, 1.0), UP).in_section("shuttle_bay"))
    return [m.on_side(cp.LONE) for m in out]


@functools.cache
def modules(military: bool) -> tuple[cp.Module, ...]:
    """Every module of a form in its place and section."""
    style = looks.ea_asteroid_base(looks.MILITARY if military else looks.COLONY).style
    out = [*tower_modules("top", "command", style), *tower_modules("aft", "tower_aft", style), *shuttle_modules(style)]
    if military:
        out += [*tower_modules("fore", "tower_fore", style), *fighter_bay_modules(style)]
    return tuple([*out, *guns.plinths(military, style), *light_modules(military), *rock_modules(military, style)])


__all__ = ["FINE_REACH_M", "PLUGS", "ROCK", "fine", "modules", "pieces", "sections"]
