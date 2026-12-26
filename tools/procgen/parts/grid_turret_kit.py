"""What the defense grid's deployable turrets share (``assets/grid_small_turret.py``, ``grid_rapid_gun.py``,
``grid_interceptor_turret.py``, ``grid_heavy_turret.py``): the shapes they are built from, their paint, and the rig their manifests
describe.

Every one of them is a bay with a cover, a carriage that brings the gun out of it, and a gun head that turns and lifts. The frame
is the mount's (``parts/turret.py``): +Y the mount's up (the head turns about it), the barrels along -Z at rest, +X to the right,
the origin where the hull's skin meets the bay. A bay in a wall opens toward -Z and its floor is y = 0; a bay in a deck opens
toward +Y and lies below y = 0.

**The rig.** The model is written as one textured mesh and one cut per moving node. The manifest's ``turret.rig`` lists the nodes
in order, each ``{"name", "file", "parent", "origin", "motion"?}``: ``parent`` is ``mount`` or an earlier node, ``origin`` the
node's place in its parent, and ``motion`` how the deployment moves it, by the share of the deployment between ``t[0]`` and
``t[1]`` (eased):

* ``slide``: the node sits ``from`` off its origin when stowed and ``to`` when deployed;
* ``hinge``: turned ``from_deg`` to ``to_deg`` about ``axis`` through its origin;
* ``scale``: scaled ``from`` to ``to`` about its origin.

Three names are the mount's own: ``carriage`` (what the gun rides out on), ``yaw`` (turns with the azimuth) and ``pitch`` (lifts
with the elevation, its origin the trunnion). A turret with several heads names each head's place on the carriage in ``heads``;
the game draws the ``yaw`` and ``pitch`` cuts once per head.

**Size.** A generator's own numbers (its spec, the shapes it places) are its drawing's; its ``rig()`` hands the finished rig to
``sized``, which builds it ``SIZE`` times larger, so the manifest's lengths are the built turret's.
"""

from __future__ import annotations

import dataclasses
import math
from collections.abc import Callable, Sequence
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

import numpy as np

from ..core.chunks import ChunkCut, chunk_mesh_name
from ..core.civilian import DETAIL_LEVELS, at_texel, r, texel_of
from ..core.context import AssetOutputs, BuildContext
from ..core.coplanar import separate_meshes
from ..core.geometry import Material, Mesh, basis_from_z, box, lathe, loft, prism, rotation_x, rotation_y, rotation_z, unit
from ..core.hidden_faces import trim_mesh
from ..core.manifest import build_manifest, write_manifest
from ..core.markings import Marking
from ..core.obj import write_obj
from ..core.textured_mesh import TexturedPart, phase_steps, write_textured_mesh
from ..styles import Style
from ..styles.earth_alliance_station import EARTH_ALLIANCE_STATION, lin

MOUNT, CARRIAGE, YAW, PITCH = "mount", "carriage", "yaw", "pitch"
# How many times its drawing each turret is built (``sized``). The generators are written at the size the stills suggest for one
# gun; on the station that read too small beside a destroyer's batteries.
SIZE = 2.0
Z_TO_Y = rotation_x(-0.5 * math.pi)  # a lathe's axis stood up
Z_TO_X = rotation_y(0.5 * math.pi)  # a lathe's axis laid across
# Paint the station's palette has no role for (linear RGB).
HAZARD_YELLOW = lin(0xE3B81C)
HAZARD_BLACK = lin(0x15140F)
STENCIL_ORANGE = lin(0xE4572A)
BAND_RED = lin(0xB3261E)
DECK_RED = lin(0xC23A30)
PLACARD = lin(0xD9C9C4)


def fine_style(panel_m: float, noise_m: float = 1.5) -> Style:
    """The station's paint at a turret's scale: its own small panels and a fighter's wear (``at_texel`` scales it up)."""
    s = EARTH_ALLIANCE_STATION
    finish = dict(s.extra.get("metal_finish", {}))
    finish.update({"panel_m": panel_m, "noise_m": noise_m})
    extra = {k: v for k, v in s.extra.items() if k != "wear_scale"}
    extra.update({"metal_finish": finish, "rivets": 0.3})
    return dataclasses.replace(s, panel_size_m=panel_m, panel_line_width_m=0.06, groove_depth_m=0.012, hatch_depth_m=0.004,
                               edge_wear_width_m=0.04, grime_scale_m=1.0, extra=extra)


def lamp(name: str, hex_rgb: int, strength: float) -> Material:
    """A lit surface: a strip light, a lens at rest."""
    c = lin(hex_rgb)
    return Material(f"grid_{name}", tuple(0.35 * v for v in c), emissive=c, emissive_strength=strength)


# --- shapes ----------------------------------------------------------------------------------------------------------------
def join(meshes: Sequence[Mesh]) -> Mesh:
    return Mesh.concatenate(list(meshes))


def mirror_x(mesh: Mesh) -> Mesh:
    return Mesh.concatenate([mesh, mesh.mirrored("x")])


def cyl(a: Sequence[float], b: Sequence[float], radius: float, material: Material, segments: int = 16,
        end_radius: float | None = None) -> Mesh:
    """A closed cylinder (or cone frustum) from ``a`` to ``b``."""
    a, b = np.asarray(a, dtype=float), np.asarray(b, dtype=float)
    length = float(np.linalg.norm(b - a))
    r1 = radius if end_radius is None else end_radius
    solid = lathe([(0.0, 0.0), (0.0, radius), (length, r1), (length, 0.0)], segments, material, creases={1, 2})
    return solid.transformed(basis_from_z(unit(b - a)), a)


def turned(profile: Sequence[tuple[float, float]], materials: Material | Sequence[Material], at: Sequence[float] = (0.0, 0.0, 0.0),
           segments: int = 20, rotation: np.ndarray | None = None) -> Mesh:
    """A lathe of ``(distance along the axis, radius)`` with every corner creased, its axis +Z (or ``rotation`` of it), moved to
    ``at``."""
    solid = lathe(list(profile), segments, materials, creases=set(range(1, len(profile) - 1)))
    return solid.transformed(np.eye(3) if rotation is None else rotation, at)


def bar(a: Sequence[float], b: Sequence[float], width: float, thickness: float, material: Material) -> Mesh:
    """A square-edged bar from ``a`` to ``b``, ``width`` across the more level of its two sides."""
    a, b = np.asarray(a, dtype=float), np.asarray(b, dtype=float)
    d = unit(b - a)
    hint = np.array([0.0, 1.0, 0.0]) if abs(d[1]) < 0.9 else np.array([1.0, 0.0, 0.0])
    side = unit(np.cross(d, hint))
    up = np.cross(side, d)
    length = float(np.linalg.norm(b - a))
    rotation = np.column_stack([side, up, d])
    return box((width, thickness, length), material).transformed(rotation, 0.5 * (a + b))


def pipe(points: Sequence[Sequence[float]], radius: float, material: Material, segments: int = 12) -> Mesh:
    """A round pipe through ``points`` (a polyline; a bend is as smooth as its points are close)."""
    p = np.asarray(points, dtype=float)
    tangents = np.gradient(p, axis=0)
    rings = []
    hint = np.array([0.0, 1.0, 0.0])
    for at, t in zip(p, tangents, strict=True):
        t = unit(t)
        side = np.cross(t, hint)
        side = unit(side if np.linalg.norm(side) > 1e-6 else np.cross(t, [1.0, 0.0, 0.0]))
        hint = np.cross(side, t)
        angles = np.arange(segments) * (2.0 * math.pi / segments)
        rings.append(at + radius * (np.outer(np.cos(angles), side) - np.outer(np.sin(angles), hint)))  # anticlockwise about the way it runs: its skin looks out
    return loft(rings, material)


def arc(centre: Sequence[float], start: Sequence[float], end: Sequence[float], steps: int = 8) -> np.ndarray:
    """Points on the quarter bend from ``start`` to ``end`` round ``centre`` (both the same distance from it)."""
    c = np.asarray(centre, dtype=float)
    a, b = np.asarray(start, dtype=float) - c, np.asarray(end, dtype=float) - c
    out = []
    for k in range(steps + 1):
        f = 0.5 * math.pi * k / steps
        out.append(c + a * math.cos(f) + b * math.sin(f))
    return np.asarray(out)


def wedge(outline: Sequence[tuple[float, float]], thickness: float, material: Material, rotation: np.ndarray | None = None,
          at: Sequence[float] = (0.0, 0.0, 0.0)) -> Mesh:
    """A flat convex plate: ``outline`` in its own (x, y), ``thickness`` along its z, turned by ``rotation`` and moved to ``at``."""
    pts = np.asarray(outline, dtype=float)
    return prism([(pts, material)], [(pts, material)], thickness).transformed(np.eye(3) if rotation is None else rotation, at)


def slats(size: Sequence[float], count: int, axis: int, material: Material, centre: Sequence[float], gap: float = 0.45,
          tilt_rad: float = 0.0) -> Mesh:
    """A row of ``count`` slats filling a ``size`` box at ``centre``, spread along ``axis`` (0 x, 1 y, 2 z), each ``1 - gap`` of
    its pitch thick and leaning ``tilt_rad`` about x."""
    size = np.asarray(size, dtype=float)
    pitch = size[axis] / count
    one = size.copy()
    one[axis] = pitch * (1.0 - gap)
    out = []
    for k in range(count):
        at = np.asarray(centre, dtype=float).copy()
        at[axis] += (k + 0.5) * pitch - 0.5 * size[axis]
        out.append(box(tuple(one), material).transformed(rotation_x(tilt_rad), at))
    return join(out)


def open_box(inner: Sequence[float], wall: float, material: Material, lining: Material, open_axis: int, open_sign: float,
             centre: Sequence[float]) -> Mesh:
    """A bay: the five walls round an ``inner`` space at ``centre``, ``wall`` thick, the side toward ``open_sign`` of
    ``open_axis`` left open (the walls end flush with the inner space there); thin ``lining`` plates on the walls' insides keep
    the bay dark. No two walls share a face."""
    inner = np.asarray(inner, dtype=float)
    c = np.asarray(centre, dtype=float)
    u, v = (a for a in range(3) if a != open_axis)
    deep = c[open_axis] - open_sign * 0.5 * wall  # the side walls reach back over the back wall's thickness
    out = []
    for axis, across in ((u, inner[v] + 2.0 * wall), (v, inner[u])):
        other = v if axis == u else u
        for sign in (-1.0, 1.0):
            size, at = np.zeros(3), c.copy()
            size[axis], size[other], size[open_axis] = wall, across, inner[open_axis] + wall
            at[axis] += sign * 0.5 * (inner[axis] + wall)
            at[open_axis] = deep
            out.append(box(tuple(size), material, center=tuple(at)))
            skin, at_in = inner.copy(), c.copy()
            skin[axis] = 0.04
            at_in[axis] += sign * (0.5 * inner[axis] - 0.02)
            out.append(box(tuple(skin), lining, center=tuple(at_in)))
    size, at = inner.copy(), c.copy()
    size[open_axis] = wall
    at[open_axis] -= open_sign * 0.5 * (inner[open_axis] + wall)
    out.append(box(tuple(size), material, center=tuple(at)))
    skin, at_in = inner.copy(), c.copy()
    skin[open_axis] = 0.04
    at_in[open_axis] -= open_sign * (0.5 * inner[open_axis] - 0.02)
    out.append(box(tuple(skin), lining, center=tuple(at_in)))
    return join(out)


def toothed_crown(radius: float, teeth: int, tooth_m: float, depth: float, material: Material) -> Mesh:
    """A muzzle's crown facing -Z with its front in the plane z = 0: ``teeth`` triangular teeth pointing out from ``radius``,
    ``depth`` thick."""
    half = 0.8 * math.pi * radius / teeth
    tooth = [(-half, 0.96 * radius), (half, 0.96 * radius), (0.0, radius + tooth_m)]
    return join([wedge(tooth, depth, material, rotation_z(2.0 * math.pi * k / teeth), (0.0, 0.0, 0.5 * depth)) for k in range(teeth)])


# --- paint -----------------------------------------------------------------------------------------------------------------
def hazard_stripes(part: str, centre: Sequence[float], right: Sequence[float], up: Sequence[float], facing: Sequence[float],
                   size_m: Sequence[float], stripe_m: float = 0.6, depth_m: float = 0.6) -> list[Marking]:
    """A yellow and black warning band: a ``size_m`` strip at ``centre`` on the side facing ``facing``, its diagonal stripes
    ``stripe_m`` wide."""
    c, rt, upv, fc = (np.asarray(v, dtype=float) for v in (centre, unit(np.asarray(right, dtype=float)),
                                                             unit(np.asarray(up, dtype=float)), unit(np.asarray(facing, dtype=float))))
    half = 0.5 * np.asarray(size_m, dtype=float)

    def cover(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
        d = points - c
        u, v = d @ rt, d @ upv
        inside = (np.abs(u) <= half[0]) & (np.abs(v) <= half[1]) & (np.abs(d @ fc) <= depth_m) & (normals @ fc > 0.5)
        return inside & (np.floor((u + v) / stripe_m) % 2 == 0)

    def ground(points: np.ndarray, normals: np.ndarray) -> np.ndarray:
        d = points - c
        return (np.abs(d @ rt) <= half[0]) & (np.abs(d @ upv) <= half[1]) & (np.abs(d @ fc) <= depth_m) & (normals @ fc > 0.5)

    return [Marking.paint(part, HAZARD_BLACK, ground), Marking.paint(part, HAZARD_YELLOW, cover)]


def hazard_frame(part: str, centre: Sequence[float], right: Sequence[float], up: Sequence[float], facing: Sequence[float],
                 size_m: Sequence[float], width_m: float, stripe_m: float = 0.6) -> list[Marking]:
    """A warning border ``width_m`` wide round a ``size_m`` rectangle (its outside edge)."""
    c, rt, upv = np.asarray(centre, dtype=float), unit(np.asarray(right, dtype=float)), unit(np.asarray(up, dtype=float))
    w, h = float(size_m[0]), float(size_m[1])
    out: list[Marking] = []
    for sign in (-1.0, 1.0):
        out += hazard_stripes(part, c + sign * 0.5 * (h - width_m) * upv, rt, upv, facing, (w, width_m), stripe_m)
        out += hazard_stripes(part, c + sign * 0.5 * (w - width_m) * rt, rt, upv, facing, (width_m, h), stripe_m)
    return out


# --- the rig ---------------------------------------------------------------------------------------------------------------
@dataclass(frozen=True)
class Node:
    """One moving node of the rig: its named meshes (in the mount's frame, deployed and at rest), its parent node, where its own
    origin is (mount frame), how it moves, and the markings painted on its meshes."""

    name: str
    meshes: tuple[tuple[str, Mesh], ...]
    parent: str = MOUNT
    origin: tuple[float, float, float] = (0.0, 0.0, 0.0)
    motion: dict[str, Any] | None = None
    markings: tuple[Marking, ...] = ()


def slide(stowed: Sequence[float], t: Sequence[float], deployed: Sequence[float] = (0.0, 0.0, 0.0)) -> dict[str, Any]:
    return {"kind": "slide", "from": r(stowed), "to": r(deployed), "t": [float(t[0]), float(t[1])]}


def hinge(axis: Sequence[float], stowed_deg: float, deployed_deg: float, t: Sequence[float]) -> dict[str, Any]:
    return {"kind": "hinge", "axis": r(unit(np.asarray(axis, dtype=float))), "from_deg": float(stowed_deg),
            "to_deg": float(deployed_deg), "t": [float(t[0]), float(t[1])]}


def scale(stowed: Sequence[float], t: Sequence[float], deployed: Sequence[float] = (1.0, 1.0, 1.0)) -> dict[str, Any]:
    return {"kind": "scale", "from": r(stowed), "to": r(deployed), "t": [float(t[0]), float(t[1])]}


@dataclass(frozen=True)
class Rig:
    """A deployable turret: its nodes (parents first), each head's place on the carriage, the muzzles in the pitch frame in firing
    order and how many fire together, the lenses that glow before a shot, and its timing."""

    asset_id: str
    version: int
    nodes: tuple[Node, ...]
    trunnion: tuple[float, float, float]  # the pitch node's origin in the yaw node's frame
    pitch_muzzles: tuple[tuple[float, float, float], ...]
    volley: int
    deploy_s: float
    heads: tuple[tuple[float, float, float], ...] = ()  # each head's place on the carriage; none: one, where the yaw node is
    park_elevation_deg: float = 0.0  # where the barrels point while stowed
    unpark_at: float = 1.0  # the share of the deployment after which the barrels swing from the park to the rest elevation
    traverse_deg: float = 180.0  # how far the head turns either way from its rest
    arc_deg: float = 200.0
    muzzle_radius_m: float = 0.5
    lenses: tuple[tuple[float, float, float], ...] = ()
    atlas_px: int = 2048
    panel_m: float = 1.6
    extra: dict[str, Any] = field(default_factory=dict)  # more for the manifest's entry; every number in it is a length
    size: float = 1.0  # how many times its drawing it is built (``sized``)

    def node(self, name: str) -> Node:
        return next(n for n in self.nodes if n.name == name)

    def origin_in_parent(self, node: Node) -> np.ndarray:
        parent = np.zeros(3) if node.parent == MOUNT else np.asarray(self.node(node.parent).origin, dtype=float)
        return np.asarray(node.origin, dtype=float) - parent

    def head_places(self) -> tuple[tuple[float, float, float], ...]:
        """Each head's place in the yaw node's parent."""
        if self.heads:
            return self.heads
        x, y, z = self.origin_in_parent(self.node(YAW))
        return ((float(x), float(y), float(z)),)

    def barrel_m(self) -> float:
        return float(max(-m[2] for m in self.pitch_muzzles))

    def entry(self, section: dict[str, Any]) -> dict[str, Any]:
        """The manifest's ``turret`` entry."""
        nodes = []
        for n in self.nodes:
            item: dict[str, Any] = {"name": n.name, "file": chunk_mesh_name(self.asset_id, n.name), "parent": n.parent,
                                    "origin": r(self.origin_in_parent(n))}
            if n.motion:
                item["motion"] = n.motion
            nodes.append(item)
        return {
            "obj": f"{self.asset_id}.obj",
            "mesh": section,
            "rig": nodes,
            "heads": [r(h) for h in self.head_places()],
            "barrel_m": round(self.barrel_m(), 4),
            "trunnion": r(self.trunnion),
            "pitch_muzzles": [r(m) for m in self.pitch_muzzles],
            "volley": int(self.volley),
            "muzzle_radius_m": round(self.muzzle_radius_m, 4),
            "lenses": [r(p) for p in self.lenses],
            "deploy_s": round(self.deploy_s, 4),
            "park_elevation_deg": round(self.park_elevation_deg, 4),
            "unpark_at": round(self.unpark_at, 4),
            "traverse_deg": round(self.traverse_deg, 4),
            "arc_deg": round(self.arc_deg, 4),
            **self.extra,
        }


def sized(rig: Rig, k: float = SIZE) -> Rig:
    """``rig`` built ``k`` times its drawing: every mesh, place, travel and painted mark, and the panels with them, so it looks the
    same and stands larger. Angles and times stay."""
    grow = k * np.eye(3)

    def at(p: Sequence[float]) -> tuple[float, float, float]:
        return (float(k * p[0]), float(k * p[1]), float(k * p[2]))

    nodes = tuple(dataclasses.replace(n, meshes=tuple((name, mesh.transformed(grow)) for name, mesh in n.meshes), origin=at(n.origin),
                                      motion=_sized_motion(n.motion, k), markings=tuple(_sized_marking(m, k) for m in n.markings))
                  for n in rig.nodes)
    return dataclasses.replace(rig, nodes=nodes, trunnion=at(rig.trunnion), pitch_muzzles=tuple(at(m) for m in rig.pitch_muzzles),
                               heads=tuple(at(h) for h in rig.heads), lenses=tuple(at(p) for p in rig.lenses),
                               muzzle_radius_m=k * rig.muzzle_radius_m, panel_m=k * rig.panel_m, extra=_sized_lengths(rig.extra, k),
                               size=k * rig.size)


def apart(rig: Rig) -> Rig:
    """``rig`` with no two of its pieces' faces close enough to flicker, deployed and at rest, where its parts stand on each other:
    those in the scan's gap set apart (``coplanar.separate_meshes``), and what still lies hidden just behind another face taken out
    (``hidden_faces.trim_mesh``). Parts that slide past each other are kept apart by their own sizes."""
    meshes = iter(trim_mesh(m) for m in separate_meshes([m for n in rig.nodes for _, m in n.meshes]))
    nodes = tuple(dataclasses.replace(n, meshes=tuple((name, next(meshes)) for name, _ in n.meshes)) for n in rig.nodes)
    return dataclasses.replace(rig, nodes=nodes)


def _sized_motion(motion: dict[str, Any] | None, k: float) -> dict[str, Any] | None:
    if motion is None or motion["kind"] != "slide":
        return motion
    return {**motion, "from": r(k * np.asarray(motion["from"])), "to": r(k * np.asarray(motion["to"]))}


def _sized_lengths(value: Any, k: float) -> Any:
    if isinstance(value, dict):
        return {key: _sized_lengths(v, k) for key, v in value.items()}
    if isinstance(value, (list, tuple)):
        return [_sized_lengths(v, k) for v in value]
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        return round(k * float(value), 4)
    return value


# Each kind of marking's lengths, by parameter; ``centre`` is a place.
_MARK_LENGTHS = {"band": ("at_m", "width_m"), "text": ("height_m", "stroke_m"), "rect": ("size_m",)}


def _sized_marking(mark: Marking, k: float) -> Marking:
    """``mark`` as it lies on the part grown ``k`` times."""
    if mark.kind == "paint" and "origin" not in mark.params:
        cover = mark.params["cover"]
        return dataclasses.replace(mark, params={"cover": lambda points, normals: cover(points / k, normals)})
    if mark.kind not in _MARK_LENGTHS:
        raise ValueError(f"no way to resize a {mark.kind!r} marking")
    params = dict(mark.params)
    params["centre"] = tuple(k * float(v) for v in params["centre"])
    for key in _MARK_LENGTHS[mark.kind]:
        v = params[key]
        params[key] = tuple(k * float(x) for x in v) if isinstance(v, tuple) else k * float(v)
    return dataclasses.replace(mark, params=params)


def posed(rig: Rig, deploy: float, elevation_deg: float | None = None, azimuth_deg: float = 0.0) -> list[tuple[str, Mesh]]:
    """Every mesh of the rig as the game poses it at a share ``deploy`` of the deployment (the heads turned ``azimuth_deg``, the
    barrels at the elevation the deployment gives or ``elevation_deg``), in the mount's frame: for the checks and the sheets."""
    if elevation_deg is None:
        span = max(1.0 - rig.unpark_at, 1e-6)
        elevation_deg = rig.park_elevation_deg * (1.0 - eased((deploy - rig.unpark_at) / span))
    under_yaw = {YAW}
    for n in rig.nodes:
        if n.parent in under_yaw:
            under_yaw.add(n.name)
    out: list[tuple[str, Mesh]] = []
    for k, head in enumerate(rig.head_places()):
        placed: dict[str, tuple[np.ndarray, np.ndarray]] = {MOUNT: (np.eye(3), np.zeros(3))}
        for n in rig.nodes:
            local_r, local_t = np.eye(3), rig.origin_in_parent(n)
            if n.motion:
                share = eased((deploy - n.motion["t"][0]) / max(n.motion["t"][1] - n.motion["t"][0], 1e-6))
                if n.motion["kind"] == "slide":
                    local_t = local_t + (1.0 - share) * np.asarray(n.motion["from"]) + share * np.asarray(n.motion["to"])
                elif n.motion["kind"] == "hinge":
                    deg = (1.0 - share) * n.motion["from_deg"] + share * n.motion["to_deg"]
                    local_r = axis_rotation(n.motion["axis"], math.radians(deg))
                else:
                    local_r = np.diag((1.0 - share) * np.asarray(n.motion["from"]) + share * np.asarray(n.motion["to"]))
            if n.name == YAW:
                local_r, local_t = rotation_y(math.radians(azimuth_deg)), np.asarray(head, dtype=float)
            elif n.name == PITCH:
                local_r = rotation_x(math.radians(elevation_deg))
            parent_r, parent_t = placed[n.parent]
            world_r, world_t = parent_r @ local_r, parent_r @ local_t + parent_t
            placed[n.name] = (world_r, world_t)
            if k > 0 and n.name not in under_yaw:
                continue
            for name, mesh in n.meshes:
                out.append((name, mesh.translated(tuple(-np.asarray(n.origin, dtype=float))).transformed(world_r, world_t)))
    return out


def eased(x: float) -> float:
    """The game's ease over a motion's share (smoothstep)."""
    x = min(max(float(x), 0.0), 1.0)
    return x * x * (3.0 - 2.0 * x)


def axis_rotation(axis: Sequence[float], angle_rad: float) -> np.ndarray:
    """A rotation of ``angle_rad`` about ``axis`` (right handed)."""
    x, y, z = unit(np.asarray(axis, dtype=float))
    c, s = math.cos(angle_rad), math.sin(angle_rad)
    k = np.array([[0.0, -z, y], [z, 0.0, -x], [-y, x, 0.0]])
    return np.eye(3) + s * k + (1.0 - c) * (k @ k)


def build_rig(ctx: BuildContext, rig: Rig) -> AssetOutputs:
    """Write a rig's files into ``ctx.out_dir``: the textured mesh of the whole turret (deployed, at rest), one cut per node on the
    same maps (each about its own origin), the fallback OBJ and the manifest. Option: ``model_atlas_px``."""
    out_dir = Path(ctx.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    style = fine_style(rig.panel_m, 1.5 * rig.size)
    named = [(name, mesh) for n in rig.nodes for name, mesh in n.meshes]
    names = [name for name, _ in named]
    if len(set(names)) != len(names):
        raise ValueError(f"{rig.asset_id}: mesh names repeat: {sorted({n for n in names if names.count(n) > 1})}")
    whole = Mesh.concatenate(m for _, m in named)
    files: list[Path] = write_obj(out_dir / f"{rig.asset_id}.obj", whole, rig.asset_id,
                                  (f"{rig.asset_id} generator v{rig.version} seed {ctx.seed}",))
    marks: dict[str, list[Marking]] = {}
    for n in rig.nodes:
        for m in n.markings:
            marks.setdefault(m.part, []).append(m)
    textured = [TexturedPart(mesh, phase_steps(name, False), tuple(marks.get(name, ())), name) for name, mesh in named]
    atlas_px = int(ctx.option("model_atlas_px", rig.atlas_px))
    texel = texel_of(textured, atlas_px)
    cuts = [ChunkCut(n.name, tuple(name for name, _ in n.meshes), tuple(float(v) for v in n.origin)) for n in rig.nodes]
    paths, section = write_textured_mesh(out_dir, rig.asset_id, textured, at_texel(style, texel), atlas_px=atlas_px, texel_m=texel,
                                         seed=ctx.seed, occlusion=bool(ctx.option("occlusion", False)), normal_scale=1, chunks=cuts,
                                         grid=False, detail_levels=DETAIL_LEVELS)
    files += paths
    lo, hi = whole.bounds()
    manifest = build_manifest(
        asset_id=rig.asset_id,
        generator_version=rig.version,
        seed=ctx.seed,
        aabb_min=lo,
        aabb_max=hi,
        centroid_offset=(0.0, 0.0, 0.0),
        files={"obj": f"{rig.asset_id}.obj", "mesh": section["file"]},
        extra={
            "dimensions_m": {"height": round(float(hi[1] - lo[1]), 3), "span": round(float(hi[0] - lo[0]), 3),
                             "depth": round(float(hi[2] - lo[2]), 3)},
            "mesh": section,
            "turret": rig.entry(section),
        },
    )
    files.append(write_manifest(out_dir, manifest))
    return AssetOutputs(rig.asset_id, out_dir, manifest, tuple(files), ())


Cover = Callable[[np.ndarray, np.ndarray], np.ndarray]
