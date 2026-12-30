"""The mesh types the generators share: :class:`Material`, :class:`Mesh` and its stats, unit vectors, rotations and mirrors.

Everything is authored in the Godot frame (+X right, +Y up, -Z forward, metres); faces are counter-clockwise seen from outside.
``core/geometry.py`` re-exports every name here with the primitives built on them.
"""

from __future__ import annotations

import math
from collections.abc import Iterable, Sequence
from dataclasses import dataclass

import numpy as np

Vec3 = tuple[float, float, float]


DRIVE_REST = 0.2  # a gravity drive's glow as it coasts: the shader's `rest` (assets/shaders/hull_drive.gdshader)


@dataclass(frozen=True)
class Material:
    """A surface finish: linear-RGB albedo plus how the sampler should treat it.

    ``transmittance`` is the fraction of light that should pass through the whole surface
    (0 = opaque hull, 0.7 = tinted glass); the textured mesh draws it as glass.
    ``paneled`` surfaces get the style's panel lines; ``smooth`` ones (gun barrels) take no weathering at all. ``metallic``, ``roughness`` (``None``: a default from the
    metalness) and the emissive colour and strength reach the textured mesh's maps. A ``lamp`` is a running lamp painted on
    the hull: the textured mesh draws it on a surface of its own, so the game's running-lights switch can put it out. A ``door`` is
    skin over a bay's mouth, drawn on a surface of its own too, so the game can leave it out while the door stands open. A ``drive``
    is a face that holds a drive's light, painted as at full thrust: on a surface of its own the game dims it with the thrust. ``drive_rest``
    is the share it keeps in a picture of the hull that nobody flies: 0 for a drive that burns, whose nozzles are dark as it coasts.
    """

    name: str
    albedo: Vec3
    transmittance: float = 0.0
    paneled: bool = False
    metallic: float = 0.0
    roughness: float | None = None
    emissive: Vec3 = (0.0, 0.0, 0.0)
    emissive_strength: float = 0.0
    smooth: bool = False
    lamp: bool = False
    door: bool = False
    drive: bool = False
    drive_rest: float = DRIVE_REST

    def __post_init__(self) -> None:
        if not self.name:
            raise ValueError("material needs a name")
        if len(self.albedo) != 3 or any(c < 0.0 for c in self.albedo):
            raise ValueError(f"material {self.name!r}: albedo must be 3 non-negative values")
        if not 0.0 <= self.transmittance < 1.0:
            raise ValueError(f"material {self.name!r}: transmittance must be in [0, 1)")
        if self.roughness is not None and not 0.0 <= self.roughness <= 1.0:
            raise ValueError(f"material {self.name!r}: roughness must be in [0, 1]")
        if len(self.emissive) != 3 or any(c < 0.0 for c in self.emissive) or self.emissive_strength < 0.0:
            raise ValueError(f"material {self.name!r}: emissive must be 3 non-negative values with a non-negative strength")

    @property
    def roughness_value(self) -> float:
        """The roughness the maps use: as set, else matte paint that gets smoother the more metallic it is."""
        return 0.7 - 0.35 * self.metallic if self.roughness is None else self.roughness


def unit(v: np.ndarray) -> np.ndarray:
    """Normalise along the last axis (zero vectors stay zero)."""
    v = np.asarray(v, dtype=float)
    n = np.linalg.norm(v, axis=-1, keepdims=True)
    return v / np.where(n == 0.0, 1.0, n)


def tangent_basis(n: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Two unit vectors orthogonal to each unit vector in ``n`` (shape ``(..., 3)``), right-handed
    with it: ``cross(e1, e2) == n``."""
    n = np.asarray(n, dtype=float)
    helper = np.where(
        np.abs(n[..., 1:2]) > 0.95, np.array([1.0, 0.0, 0.0]), np.array([0.0, 1.0, 0.0])
    )
    e1 = unit(np.cross(helper, n))
    e2 = np.cross(n, e1)
    return e1, e2


# --- rotations -------------------------------------------------------------------------------
def rotation_x(angle_rad: float) -> np.ndarray:
    c, s = math.cos(angle_rad), math.sin(angle_rad)
    return np.array([[1.0, 0.0, 0.0], [0.0, c, -s], [0.0, s, c]])


def rotation_y(angle_rad: float) -> np.ndarray:
    c, s = math.cos(angle_rad), math.sin(angle_rad)
    return np.array([[c, 0.0, s], [0.0, 1.0, 0.0], [-s, 0.0, c]])


def rotation_z(angle_rad: float) -> np.ndarray:
    c, s = math.cos(angle_rad), math.sin(angle_rad)
    return np.array([[c, -s, 0.0], [s, c, 0.0], [0.0, 0.0, 1.0]])


def basis_from_z(z_axis: Sequence[float], x_hint: Sequence[float] | None = None) -> np.ndarray:
    """Rotation matrix whose third column is ``z_axis`` and whose first column is as close to
    ``x_hint`` as possible (columns are the local axes in world space)."""
    z = unit(np.asarray(z_axis, dtype=float))
    if x_hint is None:
        x, _ = tangent_basis(z)
    else:
        hint = np.asarray(x_hint, dtype=float)
        x = unit(hint - z * float(hint @ z))
        if np.linalg.norm(x) == 0.0:
            x, _ = tangent_basis(z)
    y = np.cross(z, x)
    return np.stack([x, y, z], axis=1)


MIRROR_AXES = {"x": 0, "y": 1, "z": 2}


def mirror_matrix(axis: str) -> np.ndarray:
    m = np.eye(3)
    m[MIRROR_AXES[axis], MIRROR_AXES[axis]] = -1.0
    return m


# --- mesh ------------------------------------------------------------------------------------
NO_CHART = -1


@dataclass
class Mesh:
    """Indexed triangle mesh with one material index per face.

    A primitive that knows its parametrisation also writes a UV per face corner in metres (``face_uv``) and a chart id per
    face (``face_chart``; ``NO_CHART`` where the atlas packer must unwrap the face itself), so a texture atlas keeps
    its texels the same size on a cylinder and a box. Both ride through every transform and ``concatenate``.

    ``vertex_normal`` is a normal per vertex the builder knows better than the faces do: an organic body's, from its
    field, so a hull cut into sections shades as one skin across the cuts. Without it the normals come from the faces.
    """

    vertices: np.ndarray
    faces: np.ndarray
    face_material: np.ndarray
    materials: tuple[Material, ...]
    face_chart: np.ndarray | None = None
    face_uv: np.ndarray | None = None
    vertex_normal: np.ndarray | None = None

    def __post_init__(self) -> None:
        self.vertices = np.asarray(self.vertices, dtype=np.float64).reshape(-1, 3)
        self.faces = np.asarray(self.faces, dtype=np.int64).reshape(-1, 3)
        self.face_material = np.asarray(self.face_material, dtype=np.int64).reshape(-1)
        self.materials = tuple(self.materials)
        if self.face_chart is None:
            self.face_chart = np.full(self.face_count, NO_CHART, dtype=np.int64)
        else:
            self.face_chart = np.asarray(self.face_chart, dtype=np.int64).reshape(-1)
        if self.face_uv is None:
            self.face_uv = np.zeros((self.face_count, 3, 2), dtype=np.float64)
        else:
            self.face_uv = np.asarray(self.face_uv, dtype=np.float64).reshape(-1, 3, 2)
        if self.vertex_normal is not None:
            self.vertex_normal = np.asarray(self.vertex_normal, dtype=np.float64).reshape(-1, 3)
        self.validate()

    # -- queries --
    @property
    def vertex_count(self) -> int:
        return int(self.vertices.shape[0])

    @property
    def face_count(self) -> int:
        return int(self.faces.shape[0])

    def validate(self) -> None:
        if self.face_material.shape[0] != self.face_count:
            raise ValueError("one material index per face is required")
        if self.face_count and (self.faces.min() < 0 or self.faces.max() >= self.vertex_count):
            raise ValueError("face index out of range")
        if self.face_count and (
            self.face_material.min() < 0 or self.face_material.max() >= len(self.materials)
        ):
            raise ValueError("material index out of range")
        if not np.all(np.isfinite(self.vertices)):
            raise ValueError("non-finite vertex")
        if self.face_chart.shape[0] != self.face_count or self.face_uv.shape[0] != self.face_count:
            raise ValueError("one chart id and three corner UVs per face are required")
        if not np.all(np.isfinite(self.face_uv)):
            raise ValueError("non-finite UV")
        if self.vertex_normal is not None and (self.vertex_normal.shape[0] != self.vertex_count or not np.all(np.isfinite(self.vertex_normal))):
            raise ValueError("one finite normal per vertex is required")

    @property
    def chart_count(self) -> int:
        """How many charts the primitives wrote (faces with ``NO_CHART`` are not counted)."""
        return int(self.face_chart.max()) + 1 if self.face_count and self.face_chart.max() >= 0 else 0

    def corners(self) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
        v = self.vertices
        return v[self.faces[:, 0]], v[self.faces[:, 1]], v[self.faces[:, 2]]

    def face_normals(self) -> np.ndarray:
        a, b, c = self.corners()
        return unit(np.cross(b - a, c - a))

    def face_areas(self) -> np.ndarray:
        a, b, c = self.corners()
        return 0.5 * np.linalg.norm(np.cross(b - a, c - a), axis=1)

    def face_centroids(self) -> np.ndarray:
        a, b, c = self.corners()
        return (a + b + c) / 3.0

    def area(self) -> float:
        return float(self.face_areas().sum())

    def area_centroid(self) -> np.ndarray:
        """Surface-area weighted centroid: the expected mean of uniform surface samples."""
        areas = self.face_areas()
        total = areas.sum()
        if total == 0.0:
            return self.vertices.mean(axis=0)
        return (self.face_centroids() * areas[:, None]).sum(axis=0) / total

    def vertex_normals(self) -> np.ndarray:
        """The builder's normals where it gave them; else area-weighted per vertex: shared vertices smooth, duplicated ones
        stay hard."""
        if self.vertex_normal is not None:
            return self.vertex_normal.copy()
        a, b, c = self.corners()
        weighted = np.cross(b - a, c - a)  # 2 * area * normal
        acc = np.zeros_like(self.vertices)
        for k in range(3):
            np.add.at(acc, self.faces[:, k], weighted)
        normals = unit(acc)
        degenerate = np.linalg.norm(acc, axis=1) == 0.0
        if degenerate.any():
            normals[degenerate] = np.array([0.0, 1.0, 0.0])
        return normals

    def bounds(self) -> tuple[np.ndarray, np.ndarray]:
        return self.vertices.min(axis=0), self.vertices.max(axis=0)

    def material_index(self, name: str) -> int:
        for i, m in enumerate(self.materials):
            if m.name == name:
                return i
        raise KeyError(name)

    # -- transforms (all return new meshes) --
    def transformed(self, rotation: np.ndarray, translation: Sequence[float] = (0.0, 0.0, 0.0)) -> Mesh:
        """Apply ``p' = R p + t``. A reflecting ``R`` (det < 0) flips the winding to keep normals outward."""
        r = np.asarray(rotation, dtype=float)
        t = np.asarray(translation, dtype=float)
        verts = self.vertices @ r.T + t
        reflecting = np.linalg.det(r) <= 0
        faces = self.faces[:, ::-1] if reflecting else self.faces
        uv = self.face_uv[:, ::-1] if reflecting else self.face_uv
        normals = None if self.vertex_normal is None else unit(self.vertex_normal @ np.linalg.inv(r))
        return Mesh(verts, faces.copy(), self.face_material.copy(), self.materials, self.face_chart.copy(), uv.copy(), normals)

    def translated(self, offset: Sequence[float]) -> Mesh:
        return self.transformed(np.eye(3), offset)

    def mirrored(self, axis: str) -> Mesh:
        return self.transformed(mirror_matrix(axis))

    def flipped(self) -> Mesh:
        """Reverse every face so normals point the other way (interior surfaces)."""
        return Mesh(self.vertices.copy(), self.faces[:, ::-1].copy(), self.face_material.copy(), self.materials,
                    self.face_chart.copy(), self.face_uv[:, ::-1].copy(), None if self.vertex_normal is None else -self.vertex_normal)

    def face_subset(self, mask: np.ndarray) -> Mesh:
        """The faces selected by ``mask`` (vertices and materials kept as they are)."""
        mask = np.asarray(mask, dtype=bool).reshape(self.face_count)
        return Mesh(
            self.vertices.copy(),
            self.faces[mask].copy(),
            self.face_material[mask].copy(),
            self.materials,
            self.face_chart[mask].copy(),
            self.face_uv[mask].copy(),
            None if self.vertex_normal is None else self.vertex_normal.copy(),
        )

    def with_material(self, material: Material) -> Mesh:
        return Mesh(self.vertices.copy(), self.faces.copy(), np.zeros(self.face_count, dtype=np.int64), (material,),
                    self.face_chart.copy(), self.face_uv.copy(), None if self.vertex_normal is None else self.vertex_normal.copy())

    @staticmethod
    def empty() -> Mesh:
        return Mesh(np.zeros((0, 3)), np.zeros((0, 3), dtype=np.int64), np.zeros(0, dtype=np.int64), ())

    @staticmethod
    def concatenate(meshes: Iterable[Mesh]) -> Mesh:
        """Merge meshes; materials are shared by name (same name must mean the same material)."""
        meshes = list(meshes)
        materials: list[Material] = []
        by_name: dict[str, int] = {}
        verts, faces, face_mat, charts, uvs = [], [], [], [], []
        offset = 0
        chart_offset = 0
        for mesh in meshes:
            remap = np.zeros(max(len(mesh.materials), 1), dtype=np.int64)
            for i, m in enumerate(mesh.materials):
                if m.name not in by_name:
                    by_name[m.name] = len(materials)
                    materials.append(m)
                elif materials[by_name[m.name]] != m:
                    raise ValueError(f"material {m.name!r} defined twice with different values")
                remap[i] = by_name[m.name]
            verts.append(mesh.vertices)
            faces.append(mesh.faces + offset)
            face_mat.append(remap[mesh.face_material] if mesh.face_count else mesh.face_material)
            # Each mesh keeps its own charts: a mirrored part never shares a chart with its original.
            charts.append(np.where(mesh.face_chart >= 0, mesh.face_chart + chart_offset, NO_CHART))
            uvs.append(mesh.face_uv)
            chart_offset += mesh.chart_count
            offset += mesh.vertex_count
        if not meshes:
            return Mesh.empty()
        # One mesh with its builder's normals is enough for the whole to carry normals: the others give their faces'.
        normals = np.concatenate([m.vertex_normals() for m in meshes]) if any(m.vertex_normal is not None for m in meshes) else None
        return Mesh(np.concatenate(verts), np.concatenate(faces), np.concatenate(face_mat), tuple(materials),
                    np.concatenate(charts), np.concatenate(uvs), normals)


@dataclass
class MeshStats:
    vertices: int
    faces: int
    area: float
    bounds_min: np.ndarray
    bounds_max: np.ndarray


def stats(mesh: Mesh) -> MeshStats:
    lo, hi = mesh.bounds()
    return MeshStats(mesh.vertex_count, mesh.face_count, mesh.area(), lo, hi)
