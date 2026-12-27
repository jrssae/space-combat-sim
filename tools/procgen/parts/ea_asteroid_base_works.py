"""What people built into the asteroid base's rock: the fighter bays' tunnels, the shuttle bay with its doors and hinges, the towers.

The towers and dishes are the source model's own faces. The rest is built from its measures: the model's door slabs, hinges and bay frame
are plain shapes a printer needed a hundred thousand triangles for. A tunnel's walls start on the very line where its hexagon cuts the
rock, under a steel lip that stands a little proud of it.

Frame and names as ``ea_asteroid_base_source.py``'s.
"""

from __future__ import annotations

from collections.abc import Sequence

import numpy as np

from ..core.curved_refine import skinned
from ..core.geometry import Mesh, box, lathe, rotation_y, unit
from ..styles import Style
from . import ea_asteroid_base_source as source
from .ea_asteroid_base_source import SCALE, Bay

LIP_M, LIP_W = 0.35, 0.8  # how far a mouth's steel lip stands proud of the rock, and how wide it is
RIB_M, RIB_W = 0.45, 0.9  # a tunnel's ribs: how far they stand in, and how wide they are
RIBS = 6
FRAME_Z, FRAME_W = 24.8, 0.9  # the shuttle bay's frame ends here, and its wall is this thick
DOORS = (14.0, 38.1)  # each door slab's underside, in the file's units
DOOR_NEAR, DOOR_FAR, DOOR_THICK = (37.2, 38.6), 11.4, 3.85
HINGES = ((33.55, 16.65), (35.85, 39.55))  # the hinges' middles, along and up, in the file's units
SMOOTH_DEG = 32.0
BEHIND_M = 0.5  # how far the rock's own walls lie behind the bays' steel
LAMP_EVERY_M, LAMP_M = 11.0, (4.2, 0.35)


def drawn(soup: np.ndarray, materials: Sequence, roles: np.ndarray) -> Mesh:
    """Triangles as a mesh, corners (n, 3, 6): places with their normals. Corners alike in both become one vertex."""
    corners = soup.reshape(-1, 6)
    keys = np.column_stack([np.round(corners[:, :3] / 1e-4), np.round(corners[:, 3:] / 0.01)]).astype(np.int64)
    _, first, faces = np.unique(keys, axis=0, return_index=True, return_inverse=True)
    vertices, faces = corners[first], faces.reshape(-1, 3)
    at = vertices[faces][..., :3]
    keep = np.linalg.norm(np.cross(at[:, 1] - at[:, 0], at[:, 2] - at[:, 0]), axis=1) > 1e-6
    return Mesh(vertices[:, :3], faces[keep], np.asarray(roles, dtype=np.int64)[keep], tuple(materials), vertex_normal=unit(vertices[:, 3:]))


def flat(tris: np.ndarray, material) -> Mesh:
    """Triangles as flat faces of one material."""
    tris = np.asarray(tris, dtype=float).reshape(-1, 3, 3)
    normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    good = np.linalg.norm(normal, axis=1) > 1e-6
    corners = np.concatenate([tris[good], np.repeat(unit(normal[good])[:, None], 3, axis=1)], axis=2)
    return drawn(corners, (material,), np.zeros(int(good.sum()), dtype=np.int64))


def _quads(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """The band between two closed lines of as many points, facing left of the way they run when seen with ``b`` beyond ``a``."""
    a1, b1 = np.roll(a, -1, axis=0), np.roll(b, -1, axis=0)
    return np.concatenate([np.stack([a, a1, b], axis=1), np.stack([a1, b1, b], axis=1)])


def _places(bay: Bay, line: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """For points on a bay's hexagon: which side each stands on and how far along it (0..1)."""
    corners = bay.outline()
    ends = np.roll(corners, -1, axis=0)
    along = np.stack([np.einsum("ij,j->i", line[:, :2] - a, b - a) / float((b - a) @ (b - a)) for a, b in zip(corners, ends, strict=True)], axis=1)
    off = np.stack([np.linalg.norm(line[:, :2] - (a + np.clip(t, 0, 1)[:, None] * (b - a)), axis=1) for a, b, t in zip(corners, ends, along.T, strict=True)], axis=1)
    side = off.argmin(axis=1)
    return side, np.clip(along[np.arange(len(line)), side], 0.0, 1.0)


def _grown(bay: Bay, line: np.ndarray, grow: float, z: np.ndarray) -> np.ndarray:
    """The line on the hexagon grown by ``grow``, each point in its own place along its side, at ``z``."""
    side, along = _places(bay, line)
    corners = bay.outline(grow)
    a, b = corners[side], np.roll(corners, -1, axis=0)[side]
    return np.column_stack([a + along[:, None] * (b - a), np.broadcast_to(z, len(line))])


def _ring(bay: Bay, grow: float, z: float) -> np.ndarray:
    return np.column_stack([bay.outline(grow), np.full(6, z)])


def _facing(tris: np.ndarray, toward: np.ndarray) -> np.ndarray:
    """The triangles, each turned so that it looks along its own row of ``toward``."""
    normal = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    wrong = np.einsum("ij,ij->i", normal, np.broadcast_to(toward, normal.shape)) < 0.0
    return np.where(wrong[:, None, None], tris[:, ::-1], tris)


def _to_axis(bay: Bay, tris: np.ndarray) -> np.ndarray:
    """From each triangle straight to the bay's axis."""
    return (np.array([bay.x, bay.y, 0.0]) - tris.mean(axis=1)) * [1.0, 1.0, 0.0]


def _to_ring(bay: Bay, line: np.ndarray, z: float) -> np.ndarray:
    """The walls between a mouth's ragged line and the clean hexagon at ``z``: on each side the line's steps fan out from the side's two
    corners, the near half from the one and the far half from the other."""
    corners = np.column_stack([bay.outline(), np.full(6, z)])
    first = [int(np.linalg.norm(line[:, :2] - c[:2], axis=1).argmin()) for c in corners]
    out = []
    for k in range(6):
        a, b = corners[k], corners[(k + 1) % 6]
        count = (first[(k + 1) % 6] - first[k]) % len(line)
        run = line[(first[k] + np.arange(count + 1)) % len(line)]
        half = int(np.linalg.norm(run[:, :2] - 0.5 * (a + b)[:2], axis=1).argmin())
        out += [[run[i], run[i + 1], a if i < half else b] for i in range(count)] + [[run[half], b, a]]
    return np.array(out)


def _lip(bay: Bay, line: np.ndarray, out: float, width: float, buried: np.ndarray, style: Style) -> Mesh:
    """The steel round a mouth: from the line out over the rock's edge and back down into the rock, to ``buried`` (z a point). ``out`` -1
    forward, +1 aft."""
    outer = _grown(bay, line, width, line[:, 2])
    face, skirt = _quads(line, outer), _quads(outer, _grown(bay, line, width + 0.2, buried))
    return flat(np.concatenate([_facing(face, np.array([0.0, 0.0, out])), _facing(skirt, -_to_axis(bay, skirt))]), style.material("lip"))


def fighter_bay(bay: Bay, style: Style) -> tuple[Mesh, float, float]:
    """A fighter bay's tunnel, open at both ends, and where its clean part starts and ends."""
    front, back = source.rims(bay)
    front, back = front - [0.0, 0.0, LIP_M], back + [0.0, 0.0, LIP_M]
    z0, z1 = float(front[:, 2].max()) + 0.6, float(back[:, 2].min()) - 0.6
    walls = [_to_ring(bay, front, z0), _to_ring(bay, back, z1), _quads(_ring(bay, 0.0, z0), _ring(bay, 0.0, z1))]
    parts = [_inward(bay, np.concatenate(walls), style.material("bay_hall")), _lip(bay, front, -1.0, LIP_W, front[:, 2] + 2.4, style), _lip(bay, back, 1.0, LIP_W, back[:, 2] - 2.4, style)]
    for z in np.linspace(z0 + 2.0, z1 - 2.0, RIBS):
        a, b = _ring(bay, 0.0, z - 0.5 * RIB_W), _ring(bay, -RIB_M, z - 0.3 * RIB_W)
        c, d = _ring(bay, -RIB_M, z + 0.3 * RIB_W), _ring(bay, 0.0, z + 0.5 * RIB_W)
        parts.append(_inward(bay, np.concatenate([_quads(a, b), _quads(b, c), _quads(c, d)]), style.material("bay_rib"), z))
    parts.append(_lamps(bay, z0 + 5.0, z1 - 5.0, style))
    return Mesh.concatenate(parts), z0, z1


def _inward(bay: Bay, tris: np.ndarray, material, middle: float | None = None) -> Mesh:
    """Flat faces turned to look at the bay's axis (a rib's flanks along it: away from the rib's ``middle``)."""
    toward = _to_axis(bay, tris)
    if middle is not None:
        toward[:, 2] = 4.0 * (tris.mean(axis=1)[:, 2] - middle)
    return flat(_facing(tris, toward), material)


def _slab(lo: Sequence[float], hi: Sequence[float], material) -> Mesh:
    lo, hi = np.asarray(lo, dtype=float), np.asarray(hi, dtype=float)
    return box(hi - lo, material, 0.5 * (lo + hi))


def _lamps(bay: Bay, z0: float, z1: float, style: Style, role: str = "bay_lamp") -> Mesh:
    """Rows of lamps along a bay's roof, left and right of its middle."""
    count = max(2, round((z1 - z0) / LAMP_EVERY_M))
    roof = bay.y + bay.half_h
    out = []
    for z in z0 + (z1 - z0) * (np.arange(count) + 0.5) / count:
        for x in (-0.72 * bay.half_flat, 0.72 * bay.half_flat):
            out.append(_slab((bay.x + x - LAMP_M[1], roof - 0.22, z - 0.5 * LAMP_M[0]), (bay.x + x + LAMP_M[1], roof + 0.1, z + 0.5 * LAMP_M[0]), style.material(role)))
    return Mesh.concatenate(out)


def shuttle_bay(style: Style) -> Mesh:
    """The shuttle bay: its frame standing out of the rock, walls, deck and roof, and the back wall with a lock and a control room."""
    bay, back = source.SHUTTLE_BAY, source.SHUTTLE_BACK_Z
    rim = max(source.rims(bay), key=len)
    front = rim.copy()
    front[:, 2] = np.maximum(rim[:, 2] + LIP_M, FRAME_Z)
    z1 = float(front[:, 2].min()) - 0.6
    walls = np.concatenate([_to_ring(bay, front, z1), _quads(_ring(bay, 0.0, back), _ring(bay, 0.0, z1))])
    ring = _ring(bay, 0.0, back)
    wall = np.array([[ring[0], ring[k], ring[k + 1]] for k in range(1, 5)])
    parts = [_inward(bay, walls, style.material("shuttle_hall")), _lip(bay, front, 1.0, FRAME_W, rim[:, 2] - 3.0, style), flat(_facing(wall, np.array([0.0, 0.0, 1.0])), style.material("shuttle_hall"))]
    floor = bay.y - bay.half_h
    lock_w, lock_h = 9.0, 9.5
    x, y = bay.x, bay.y
    parts += [
        _slab((x - lock_w, floor, back), (x + lock_w, floor + lock_h, back + 0.7), style.material("bay_rib")),  # the inner lock's frame and leaves
        _slab((x - lock_w + 1.0, floor, back + 0.7), (x - 0.15, floor + lock_h - 1.0, back + 0.95), style.material("lock")),
        _slab((x + 0.15, floor, back + 0.7), (x + lock_w - 1.0, floor + lock_h - 1.0, back + 0.95), style.material("lock")),
        _slab((x - 12.0, y + 2.6, back), (x + 12.0, y + 8.4, back + 2.8), style.material("bay_rib")),  # the control room over it
        _slab((x - 11.0, y + 4.0, back + 2.8), (x + 11.0, y + 6.6, back + 2.95), style.material("window")),
    ]
    for z in np.linspace(back + 9.0, z1 - 3.0, 4):
        a, b = _ring(bay, 0.0, z - RIB_W), _ring(bay, -RIB_M, z - 0.6 * RIB_W)
        c, d = _ring(bay, -RIB_M, z + 0.6 * RIB_W), _ring(bay, 0.0, z + RIB_W)
        flanks = np.concatenate([_quads(a, b), _quads(b, c), _quads(c, d)])
        deck = flanks[:, :, 1].max(axis=1) < floor + 0.6  # none on the deck: shuttles taxi there
        parts.append(_inward(bay, flanks[~deck], style.material("bay_rib"), z))
    parts.append(_lamps(bay, back + 4.0, z1 - 2.0, style, "work_lamp"))
    return Mesh.concatenate(parts)


def rock_walls() -> np.ndarray:
    """The rock's own faces along every bay, a little behind the bays' steel. No one sees them, so the rock is drawn without; with them its
    shell is closed, as the far meshes need it."""
    out = []
    for bay in source.FIGHTER_BAYS:
        front, back = source.rims(bay)
        z0, z1 = float(front[:, 2].max()) + 0.6, float(back[:, 2].min()) - 0.6
        out.append(_facing_in(bay, np.concatenate([_to_ring(bay, front, z0), _to_ring(bay, back, z1), _quads(_ring(bay, BEHIND_M, z0), _ring(bay, BEHIND_M, z1))])))
    bay, z0 = source.SHUTTLE_BAY, source.SHUTTLE_BACK_Z - BEHIND_M
    rim = max(source.rims(bay), key=len)
    z1 = float(rim[:, 2].min()) - 0.6
    out.append(_facing_in(bay, np.concatenate([_to_ring(bay, rim, z1), _quads(_ring(bay, BEHIND_M, z0), _ring(bay, BEHIND_M, z1))])))
    ring = _ring(bay, BEHIND_M, z0)
    out.append(_facing(np.array([[ring[0], ring[k], ring[k + 1]] for k in range(1, 5)]), np.array([0.0, 0.0, 1.0])))
    return np.concatenate(out)


def _facing_in(bay: Bay, tris: np.ndarray) -> np.ndarray:
    return _facing(tris, _to_axis(bay, tris))


def door(which: int, style: Style) -> Mesh:
    """One of the shuttle bay's two half-hexagon doors, standing open: a slab with a deep slot along its far edge."""
    y0 = (DOORS[which] - source.MIDDLE[2]) * SCALE
    y1 = y0 + DOOR_THICK * SCALE
    near = (DOOR_NEAR[which] - source.MIDDLE[1]) * SCALE
    far = near + DOOR_FAR * SCALE
    x, wide, narrow = source.SHUTTLE_BAY.x, source.SHUTTLE_BAY.half_w, source.SHUTTLE_BAY.half_flat
    plan = np.array([[x + narrow, near], [x + wide, far - 0.4], [x + wide, far], [x - wide, far], [x - wide, far - 0.4], [x - narrow, near]])
    at = lambda p, y: np.column_stack([p[:, 0], np.full(len(p), y), p[:, 1]])  # noqa: E731
    top, bottom = at(plan, y1), at(plan, y0)
    faces = [[top[0], top[k + 1], top[k]] for k in range(1, 5)] + [[bottom[0], bottom[k], bottom[k + 1]] for k in range(1, 5)]
    sides = []
    for k in range(6):
        if k == 2:
            continue  # the far edge has the slot
        a, b = k, (k + 1) % 6
        sides += [[top[a], top[b], bottom[a]], [top[b], bottom[b], bottom[a]]]
    lip = 0.8
    outer = np.array([[x + wide, y0, far], [x + wide, y1, far], [x - wide, y1, far], [x - wide, y0, far]])
    inner = outer + np.array([[-2.4 * lip, lip, 0], [-2.4 * lip, -lip, 0], [2.4 * lip, -lip, 0], [2.4 * lip, lip, 0]])
    deep = inner - [0.0, 0.0, 2.2]
    rim, slot = _quads(outer, inner), _quads(inner, deep)
    floor = np.array([[deep[0], deep[1], deep[2]], [deep[0], deep[2], deep[3]]])
    tris = np.concatenate([np.array(faces + sides), rim])
    middle = np.array([x, 0.5 * (y0 + y1), 0.5 * (near + far)])
    body = flat(_facing(tris, tris.mean(axis=1) - middle), style.material("door"))
    hollow = np.concatenate([slot, floor])
    dark = flat(_facing(hollow, middle * [1.0, 1.0, 0.0] + [0.0, 0.0, far + 60.0] - hollow.mean(axis=1)), style.material("slot"))
    lamps = [_slab((x + s * wide * 0.62 - 3.0, y0 + 1.7, far - 2.25), (x + s * wide * 0.62 + 3.0, y1 - 1.7, far - 2.0), style.material("work_lamp")) for s in (-1.0, 0.0, 1.0)]
    return Mesh.concatenate([body, dark, *lamps])


def hinge(which: int, style: Style) -> Mesh:
    """A door's hinge: two disks with a dome on the outer side of each."""
    profile = [(0.55, 0.0), (0.55, 4.7), (0.85, 5.05), (2.8, 5.05), (3.1, 4.7), (3.1, 3.5), (4.0, 3.1), (4.9, 2.3), (5.5, 1.2), (5.75, 0.0)]
    turned = lathe([(a * SCALE, r * SCALE) for a, r in profile], 24, style.material("hinge"), creases=(1, 2, 3, 4, 5))
    along, up = HINGES[which]
    at = ((source.MIDDLE[0] - 1.95) * SCALE, (up - source.MIDDLE[2]) * SCALE, (along - source.MIDDLE[1]) * SCALE)
    return Mesh.concatenate([turned.transformed(rotation_y(np.pi / 2.0), at), turned.transformed(rotation_y(-np.pi / 2.0), at)])


def tower(name: str, style: Style) -> Mesh:
    """A tower (``tower_fore``, ``tower_aft``, ``tower_top``) as the model has it: its broad faces in the hull's paint, its outer ribs in the panels'."""
    soup = source.buildings()[name]
    skin = skinned(soup, SMOOTH_DEG)
    corners = np.concatenate(skin.corners(), axis=2)
    middle = corners[..., :3].mean(axis=1)
    across = np.delete(middle, 1 if name == "tower_top" else 2, axis=1)
    centre = np.array([10.0, -18.0 if name == "tower_top" else 19.1])
    out = np.linalg.norm(across - centre, axis=1)
    return drawn(corners, (style.material("hull"), style.material("hull_panel")), (out > 16.2 * SCALE).astype(np.int64))


def dish(name: str, style: Style) -> Mesh:
    skin = skinned(source.buildings()[name], SMOOTH_DEG)
    corners = np.concatenate(skin.corners(), axis=2)
    return drawn(corners, (style.material("dish"),), np.zeros(len(corners), dtype=np.int64))


def rock_mesh(soup: np.ndarray, style: Style) -> Mesh:
    return drawn(soup, (style.material("rock"),), np.zeros(len(soup), dtype=np.int64))


__all__ = ["dish", "door", "drawn", "fighter_bay", "flat", "hinge", "rock_mesh", "shuttle_bay", "tower"]
