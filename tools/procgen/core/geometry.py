"""Triangle meshes for hard-surface parts: primitives, transforms and per-face/per-vertex queries.

Everything is authored in the Godot frame (+X right, +Y up, -Z forward, metres). Faces are
counter-clockwise seen from outside, so ``face_normals`` point outwards. Vertex sharing is
deliberate: vertices shared between faces are smooth-shaded by ``vertex_normals``, duplicated
vertices make a hard edge. Builders pass ``creases`` where a lathe profile should break.

Each face carries a material index into ``Mesh.materials``; materials are plain data
(:class:`Material`) chosen by a style (``styles/``), so the same primitive serves every faction.

The types live in ``mesh.py`` and the builders in ``primitives.py``; this module gathers them so every importer reads one place.
"""

from __future__ import annotations

from .mesh import (
    MIRROR_AXES,
    NO_CHART,
    Material,
    Mesh,
    MeshStats,
    Vec3,
    basis_from_z,
    mirror_matrix,
    rotation_x,
    rotation_y,
    rotation_z,
    stats,
    tangent_basis,
    unit,
)
from .primitives import (
    _fan_faces,
    _quad_faces,
    assign_material_by_predicate,
    box,
    ellipsoid_cap,
    inset_convex_polygon,
    lathe,
    loft,
    planar_uv,
    polygon_area_2d,
    prism,
    superellipse_ring,
    sweep_rect,
    tapered_box,
)

__all__ = [
    "NO_CHART",
    "Material",
    "Mesh",
    "MeshStats",
    "assign_material_by_predicate",
    "basis_from_z",
    "box",
    "ellipsoid_cap",
    "inset_convex_polygon",
    "lathe",
    "loft",
    "mirror_matrix",
    "planar_uv",
    "polygon_area_2d",
    "prism",
    "rotation_x",
    "rotation_y",
    "rotation_z",
    "stats",
    "superellipse_ring",
    "sweep_rect",
    "tangent_basis",
    "tapered_box",
    "unit",
]
