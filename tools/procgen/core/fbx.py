"""A small reader for binary FBX files (version 7.x): the mesh objects of a scene, placed in its world frame, as triangles with
their own normals and UVs. Only what an exported, unanimated model needs: no skins, pivots, cameras or lights.

Polygons are split into triangles here; a concave one is cut by its ears, so no triangle leaves its outline.
"""

from __future__ import annotations

import struct
import zlib
from collections.abc import Sequence
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

import numpy as np

MAGIC = b"Kaydara FBX Binary  \x00"
HEADER_BYTES = 27
WIDE_VERSION = 7500  # from this version on a node's sizes are 64 bits
_SCALARS = {"Y": "<h", "C": "<?", "I": "<i", "F": "<f", "D": "<d", "L": "<q"}
_ARRAYS = {"f": "<f4", "d": "<f8", "l": "<i8", "i": "<i4", "b": "u1"}


@dataclass
class Node:
    """One node of the file: its name, its values and the nodes inside it."""

    name: str
    props: list[Any] = field(default_factory=list)
    nodes: list["Node"] = field(default_factory=list)

    def child(self, name: str) -> "Node | None":
        return next((n for n in self.nodes if n.name == name), None)

    def values(self) -> dict[str, list[Any]]:
        """The ``Properties70`` table: each property's values by its name."""
        table = self.child("Properties70")
        return {str(p.props[0]): p.props[4:] for p in table.nodes} if table is not None else {}


@dataclass(frozen=True)
class FbxMesh:
    """A mesh object in world space, a row per triangle: its corners' positions, normals and UVs, the vertex each corner is
    (``vertex``, the file's own sharing) and its material, an index into ``materials``."""

    name: str
    positions: np.ndarray
    normals: np.ndarray
    uvs: np.ndarray
    vertex: np.ndarray
    material: np.ndarray
    materials: tuple[str, ...]


def _prop(data: bytes, at: int) -> tuple[Any, int]:
    kind = chr(data[at])
    at += 1
    if kind in _SCALARS:
        return struct.unpack_from(_SCALARS[kind], data, at)[0], at + struct.calcsize(_SCALARS[kind])
    if kind in _ARRAYS:
        count, packed, size = struct.unpack_from("<III", data, at)
        raw = data[at + 12 : at + 12 + size]
        return np.frombuffer(zlib.decompress(raw) if packed else raw, _ARRAYS[kind], count), at + 12 + size
    if kind in "SR":
        size = struct.unpack_from("<I", data, at)[0]
        raw = data[at + 4 : at + 4 + size]
        return raw.decode("latin1") if kind == "S" else raw, at + 4 + size
    raise ValueError(f"fbx: unknown value type {kind!r}")


def _node(data: bytes, at: int, wide: bool) -> tuple[Node | None, int]:
    """The node at ``at`` and where the next one starts; None at the empty node that ends a list."""
    layout = "<QQQB" if wide else "<IIIB"
    end, count, _, name_size = struct.unpack_from(layout, data, at)
    at += struct.calcsize(layout)
    if end == 0:
        return None, at + name_size
    out = Node(data[at : at + name_size].decode("latin1"))
    at += name_size
    for _ in range(count):
        value, at = _prop(data, at)
        out.props.append(value)
    while at < end:
        inner, at = _node(data, at, wide)
        if inner is None:
            break
        out.nodes.append(inner)
    return out, end


def parse(data: bytes) -> Node:
    """The file's nodes, under a nameless root."""
    if not data.startswith(MAGIC):
        raise ValueError("not a binary FBX file")
    wide = struct.unpack_from("<I", data, HEADER_BYTES - 4)[0] >= WIDE_VERSION
    root, at = Node(""), HEADER_BYTES
    while at < len(data):
        inner, at = _node(data, at, wide)
        if inner is None:
            break
        root.nodes.append(inner)
    return root


def _rotation(degrees: Sequence[float]) -> np.ndarray:
    """FBX's default turn order: about x, then y, then z."""
    (cx, cy, cz), (sx, sy, sz) = np.cos(np.radians(degrees)), np.sin(np.radians(degrees))
    return (np.array([[cz, -sz, 0.0], [sz, cz, 0.0], [0.0, 0.0, 1.0]]) @ np.array([[cy, 0.0, sy], [0.0, 1.0, 0.0], [-sy, 0.0, cy]])
            @ np.array([[1.0, 0.0, 0.0], [0.0, cx, -sx], [0.0, sx, cx]]))


def _placement(model: Node) -> np.ndarray:
    """A model's 4 x 4 transform in its parent."""
    values = model.values()
    out = np.eye(4)
    out[:3, :3] = _rotation(values.get("Lcl Rotation", [0.0] * 3)) @ np.diag(values.get("Lcl Scaling", [1.0] * 3))
    out[:3, 3] = values.get("Lcl Translation", [0.0] * 3)
    return out


def _cross2(a: np.ndarray, b: np.ndarray, c: np.ndarray) -> float:
    return float((b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]))


def ear_clip(points: np.ndarray) -> list[tuple[int, int, int]]:
    """The triangles of one flat polygon (its corners in order), as indices into it, wound as it is."""
    normal = np.zeros(3)
    for k in range(1, len(points) - 1):
        normal += np.cross(points[k] - points[0], points[k + 1] - points[0])
    axis = int(np.argmax(np.abs(normal)))
    flat = points[:, [(axis + 1) % 3, (axis + 2) % 3]] * np.array([1.0, np.sign(normal[axis]) or 1.0])
    left, out = list(range(len(points))), []
    while len(left) > 3:
        best = 0  # a degenerate outline has no clean ear: take the first corner and go on
        for k in range(len(left)):
            a, b, c = (flat[left[(k + s) % len(left)]] for s in (-1, 0, 1))
            others = [flat[i] for s, i in enumerate(left) if s not in ((k - 1) % len(left), k, (k + 1) % len(left))]
            if _cross2(a, b, c) > 0.0 and not any(min(_cross2(a, b, p), _cross2(b, c, p), _cross2(c, a, p)) > 0.0 for p in others):
                best = k
                break
        out.append((left[best - 1], left[best], left[(best + 1) % len(left)]))
        del left[best]
    return [*out, tuple(left)]


def triangulate(points: np.ndarray, ends: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Triangles of the polygons whose corners are ``points`` in file order, each polygon ending at the corner ``ends`` names: the
    corners of each triangle ``(F, 3)`` and the polygon it is cut from. A convex polygon is a fan from its first corner."""
    starts = np.concatenate([[0], ends[:-1] + 1])
    sizes = ends - starts + 1
    corners, owner = [], []
    for size in np.unique(sizes[sizes >= 3]):
        polygons = np.flatnonzero(sizes == size)
        fan = np.array([(0, k, k + 1) for k in range(1, size - 1)])
        first = starts[polygons]
        p = points[first[:, None] + np.arange(size)]
        cross = np.cross(p[:, fan[:, 1]] - p[:, fan[:, 0]], p[:, fan[:, 2]] - p[:, fan[:, 0]])
        whole = cross.sum(axis=1, keepdims=True)
        concave = np.flatnonzero(((cross * whole).sum(axis=2) < -1e-6 * (whole**2).sum(axis=2)).any(axis=1))
        local = np.repeat(fan[None], len(polygons), axis=0)
        for k in concave:
            local[k] = ear_clip(p[k])
        corners.append((first[:, None, None] + local).reshape(-1, 3))
        owner.append(np.repeat(polygons, len(fan)))
    return np.concatenate(corners), np.concatenate(owner)


def _layer(geometry: Node, layer: str, data: str, index: str) -> np.ndarray:
    """A per-corner layer's value at every polygon corner."""
    node = geometry.child(layer)
    if node is None or node.child("MappingInformationType").props[0] != "ByPolygonVertex":
        raise ValueError(f"fbx: the mesh needs a {layer} given per polygon corner")
    values = node.child(data).props[0].reshape(-1, 2 if data == "UV" else 3)
    return values[node.child(index).props[0]] if node.child(index) is not None else values


def _mesh(name: str, geometry: Node, world: np.ndarray, materials: tuple[str, ...]) -> FbxMesh:
    index = geometry.child("PolygonVertexIndex").props[0]
    ends = np.flatnonzero(index < 0)  # a polygon's last corner is stored as -index - 1
    vertex = np.where(index < 0, -index - 1, index)
    points = geometry.child("Vertices").props[0].reshape(-1, 3) @ world[:3, :3].T + world[:3, 3]
    corners, polygon = triangulate(points[vertex], ends)
    normals = _layer(geometry, "LayerElementNormal", "Normals", "NormalsIndex") @ np.linalg.inv(world[:3, :3])
    normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-30)
    uvs = _layer(geometry, "LayerElementUV", "UV", "UVIndex")
    layer = geometry.child("LayerElementMaterial")
    of_polygon = layer.child("Materials").props[0] if layer is not None else np.zeros(1, dtype=np.int32)
    of_polygon = np.broadcast_to(of_polygon, len(ends)) if len(of_polygon) == 1 else of_polygon
    return FbxMesh(name, points[vertex][corners], normals[corners], uvs[corners], vertex[corners], of_polygon[polygon], materials)


def read_meshes(path: Path) -> dict[str, FbxMesh]:
    """Every mesh object of the file by its name, in the scene's world frame and units."""
    root = parse(Path(path).read_bytes())
    objects = {n.props[0]: n for n in root.child("Objects").nodes}
    links = [(c.props[1], c.props[2]) for c in root.child("Connections").nodes if c.props[0] == "OO"]
    parent = {a: b for a, b in links if a in objects and objects[a].name == "Model"}
    out: dict[str, FbxMesh] = {}
    for key, model in objects.items():
        inside = [objects[a] for a, b in links if b == key and a in objects]
        geometry = next((n for n in inside if n.name == "Geometry"), None)
        if model.name != "Model" or geometry is None:
            continue
        world, at = np.eye(4), key
        while at in objects:
            world = _placement(objects[at]) @ world
            at = parent.get(at, 0)
        name = str(model.props[1]).split("\x00")[0]
        out[name] = _mesh(name, geometry, world, tuple(str(n.props[1]).split("\x00")[0] for n in inside if n.name == "Material"))
    return out


__all__ = ["FbxMesh", "Node", "ear_clip", "parse", "read_meshes", "triangulate"]
