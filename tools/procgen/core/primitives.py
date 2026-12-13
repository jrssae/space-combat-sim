"""The mesh primitives the parts are built from: boxes, lathes, lofts, prisms, swept rectangles and caps, and the polygon helpers
they use. ``core/geometry.py`` re-exports them with the mesh types."""

from __future__ import annotations

import math
from collections.abc import Iterable, Sequence
from itertools import pairwise

import numpy as np

from .mesh import Material, Mesh, unit


# --- primitives ------------------------------------------------------------------------------
def _quad_faces(ring_a: np.ndarray, ring_b: np.ndarray, closed: bool) -> np.ndarray:
    """Triangles between two index rings (``a`` then ``b`` further along the build direction)."""
    n = len(ring_a)
    count = n if closed else n - 1
    i = np.arange(count)
    j = (i + 1) % n
    tri1 = np.stack([ring_a[i], ring_b[j], ring_b[i]], axis=1)
    tri2 = np.stack([ring_a[i], ring_a[j], ring_b[j]], axis=1)
    return np.concatenate([tri1, tri2])


def _fan_faces(ring: np.ndarray, apex: int, closed: bool, apex_first: bool) -> np.ndarray:
    n = len(ring)
    count = n if closed else n - 1
    i = np.arange(count)
    j = (i + 1) % n
    if apex_first:  # apex before the ring along the build direction: normal faces backwards
        return np.stack([np.full(count, apex), ring[j], ring[i]], axis=1)
    return np.stack([np.full(count, apex), ring[i], ring[j]], axis=1)


def box(size: Sequence[float], material: Material, center: Sequence[float] = (0.0, 0.0, 0.0)) -> Mesh:
    """Axis-aligned box with hard edges (24 vertices)."""
    return tapered_box(size[2], (size[0], size[1]), (size[0], size[1]), material, center=center)


def tapered_box(
    length: float,
    size_a: Sequence[float],
    size_b: Sequence[float],
    material: Material,
    center: Sequence[float] = (0.0, 0.0, 0.0),
    offset_b: Sequence[float] = (0.0, 0.0),
    materials_by_face: dict[str, Material] | None = None,
) -> Mesh:
    """Box along local Z from ``-length/2`` (section ``size_a``) to ``+length/2`` (section ``size_b``,
    shifted by ``offset_b`` in X/Y). ``materials_by_face`` overrides materials for ``"front"``
    (-Z), ``"back"`` (+Z), ``"left"``, ``"right"``, ``"top"``, ``"bottom"``."""
    hx_a, hy_a = size_a[0] / 2.0, size_a[1] / 2.0
    hx_b, hy_b = size_b[0] / 2.0, size_b[1] / 2.0
    ox, oy = offset_b
    za, zb = -length / 2.0, length / 2.0
    # Corner order: (-x,-y), (+x,-y), (+x,+y), (-x,+y)
    ring_a = np.array([[-hx_a, -hy_a, za], [hx_a, -hy_a, za], [hx_a, hy_a, za], [-hx_a, hy_a, za]])
    ring_b = np.array(
        [[-hx_b + ox, -hy_b + oy, zb], [hx_b + ox, -hy_b + oy, zb], [hx_b + ox, hy_b + oy, zb], [-hx_b + ox, hy_b + oy, zb]]
    )
    sides = {
        "bottom": (ring_a[0], ring_a[1], ring_b[1], ring_b[0]),
        "right": (ring_a[1], ring_a[2], ring_b[2], ring_b[1]),
        "top": (ring_a[2], ring_a[3], ring_b[3], ring_b[2]),
        "left": (ring_a[3], ring_a[0], ring_b[0], ring_b[3]),
        "front": (ring_a[3], ring_a[2], ring_a[1], ring_a[0]),
        "back": (ring_b[0], ring_b[1], ring_b[2], ring_b[3]),
    }
    overrides = materials_by_face or {}
    verts, faces, mats, table, charts, uvs = [], [], [], [material], [], []
    for chart, (name, quad) in enumerate(sides.items()):
        mat = overrides.get(name, material)
        if mat not in table:
            table.append(mat)
        base = len(verts)
        verts.extend(quad)
        faces.append([base, base + 1, base + 2])
        faces.append([base, base + 2, base + 3])
        mats.extend([table.index(mat)] * 2)
        planar = planar_uv(np.asarray(quad, dtype=float))
        uvs.append(planar[[0, 1, 2]])
        uvs.append(planar[[0, 2, 3]])
        charts.extend([chart, chart])
    mesh = Mesh(np.array(verts), np.array(faces), np.array(mats), tuple(table), np.array(charts), np.array(uvs))
    return mesh.translated(center)


def planar_uv(points: np.ndarray) -> np.ndarray:
    """``(n, 2)`` coordinates of coplanar ``points`` in their own plane, metres, the first edge along u."""
    p = np.asarray(points, dtype=float).reshape(-1, 3)
    e1 = unit(p[1] - p[0])
    normal = unit(np.cross(p[1] - p[0], p[2] - p[0]))
    e2 = np.cross(normal, e1)
    d = p - p[0]
    return np.stack([d @ e1, d @ e2], axis=1)


def lathe(
    profile: Sequence[tuple[float, float]],
    segments: int,
    materials: Material | Sequence[Material],
    creases: Iterable[int] = (),
    phase: float = 0.0,
) -> Mesh:
    """Revolve a ``(z, r)`` polyline around local Z into a surface of revolution.

    The profile runs front (-Z) to back (+Z) along the outside of the solid; winding is chosen
    so normals point outwards for such a profile (a profile that runs back along an inner wall,
    as in a nozzle bell, keeps consistent outward normals for the solid it encloses).
    ``materials`` is one material or one per profile segment. ``r == 0`` points become poles.
    Rings are shared between neighbouring segments (smooth shading) except at profile indices
    in ``creases``, which get a duplicated ring (hard edge). ``phase`` rotates the first vertex.
    """
    profile = [(float(z), float(r)) for z, r in profile]
    if len(profile) < 2:
        raise ValueError("a lathe profile needs at least two points")
    if segments < 3:
        raise ValueError("a lathe needs at least three segments")
    n_seg = len(profile) - 1
    mats = [materials] * n_seg if isinstance(materials, Material) else list(materials)
    if len(mats) != n_seg:
        raise ValueError(f"expected {n_seg} segment materials, got {len(mats)}")
    table: list[Material] = []
    for m in mats:
        if m not in table:
            table.append(m)
    crease_set = set(creases)

    theta = phase + 2.0 * math.pi * np.arange(segments) / segments
    cos_t, sin_t = np.cos(theta), np.sin(theta)
    verts: list[np.ndarray] = []
    faces: list[np.ndarray] = []
    face_mats: list[np.ndarray] = []
    uvs: list[np.ndarray] = []
    # Texture space (metres): v runs along the profile, u around it at each ring's own radius, the seam at the first vertex.
    arc = np.concatenate([[0.0], np.cumsum([math.hypot(b[0] - a[0], b[1] - a[1]) for a, b in pairwise(profile)])])
    circumference = [2.0 * math.pi * r for _, r in profile]

    def ring(index: int) -> np.ndarray:
        z, r = profile[index]
        start = sum(len(v) for v in verts)
        if r == 0.0:
            verts.append(np.array([[0.0, 0.0, z]]))
            return np.array([start])
        verts.append(np.stack([r * cos_t, r * sin_t, np.full(segments, z)], axis=1))
        return start + np.arange(segments)

    def ring_uv(index: int, k: np.ndarray, around_r_of: int) -> np.ndarray:
        """Corner UVs at ring ``index`` for unwrapped angular indices ``k`` (``segments`` means the seam's far side)."""
        return np.stack([k / segments * circumference[around_r_of], np.full(len(k), arc[index])], axis=1)

    current = ring(0)
    for i in range(n_seg):
        nxt = ring(i + 1)
        if len(current) == 1 and len(nxt) == 1:
            raise ValueError("two consecutive poles in a lathe profile")
        k = np.arange(segments, dtype=float)
        if len(current) == 1:
            f = _fan_faces(nxt, int(current[0]), closed=True, apex_first=True)
            uv = np.stack([ring_uv(i, k + 0.5, i + 1), ring_uv(i + 1, k + 1.0, i + 1), ring_uv(i + 1, k, i + 1)], axis=1)
        elif len(nxt) == 1:
            f = _fan_faces(current, int(nxt[0]), closed=True, apex_first=False)
            uv = np.stack([ring_uv(i + 1, k + 0.5, i), ring_uv(i, k, i), ring_uv(i, k + 1.0, i)], axis=1)
        else:
            f = _quad_faces(current, nxt, closed=True)
            a_i, a_j = ring_uv(i, k, i), ring_uv(i, k + 1.0, i)
            b_i, b_j = ring_uv(i + 1, k, i + 1), ring_uv(i + 1, k + 1.0, i + 1)
            uv = np.concatenate([np.stack([a_i, b_j, b_i], axis=1), np.stack([a_i, a_j, b_j], axis=1)])
        faces.append(f)
        uvs.append(uv)
        face_mats.append(np.full(len(f), table.index(mats[i])))
        # Share the ring with the next segment unless a hard edge was requested there.
        current = ring(i + 1) if (i + 1) in crease_set and i + 1 < n_seg else nxt
    all_faces = np.concatenate(faces)
    return Mesh(np.concatenate(verts), all_faces, np.concatenate(face_mats), tuple(table),
                np.zeros(len(all_faces), dtype=np.int64), np.concatenate(uvs))


def superellipse_ring(width: float, height: float, points: int, exponent: float = 4.0) -> np.ndarray:
    """``(points, 2)`` closed outline of a rounded rectangle (``|x/a|^n + |y/b|^n = 1``), CCW."""
    t = 2.0 * math.pi * (np.arange(points) + 0.5) / points
    c, s = np.cos(t), np.sin(t)
    k = 2.0 / exponent
    x = 0.5 * width * np.sign(c) * np.abs(c) ** k
    y = 0.5 * height * np.sign(s) * np.abs(s) ** k
    return np.stack([x, y], axis=1)


def loft(
    sections: Sequence[np.ndarray],
    material: Material,
    cap_start: bool = True,
    cap_end: bool = True,
    cap_material: Material | None = None,
) -> Mesh:
    """Skin a sequence of closed ``(n, 3)`` rings (same ``n``, ordered front to back, CCW seen
    from the back/+Z side) into a smooth tube; a ``(1, 3)`` section is a pole. Caps are flat fans
    with hard edges."""
    if len(sections) < 2:
        raise ValueError("a loft needs at least two sections")
    cap_material = cap_material or material
    table = [material] if cap_material == material else [material, cap_material]
    verts: list[np.ndarray] = []
    faces: list[np.ndarray] = []
    mats: list[np.ndarray] = []
    rings: list[np.ndarray] = []
    for sec in sections:
        sec = np.asarray(sec, dtype=float).reshape(-1, 3)
        start = sum(len(v) for v in verts)
        verts.append(sec)
        rings.append(start + np.arange(len(sec)))
    for a, b in pairwise(rings):
        if len(a) == 1 and len(b) == 1:
            raise ValueError("two consecutive poles in a loft")
        if len(a) == 1:
            f = _fan_faces(b, int(a[0]), closed=True, apex_first=True)
        elif len(b) == 1:
            f = _fan_faces(a, int(b[0]), closed=True, apex_first=False)
        else:
            f = _quad_faces(a, b, closed=True)
        faces.append(f)
        mats.append(np.zeros(len(f), dtype=np.int64))

    def cap(ring_idx: int, forward: bool) -> None:
        ring = rings[ring_idx]
        if len(ring) == 1:
            return
        sec = verts[ring_idx]
        start = sum(len(v) for v in verts)
        verts.append(sec.copy())  # duplicate ring: hard edge
        verts.append(sec.mean(axis=0, keepdims=True))
        dup = start + np.arange(len(sec))
        apex = start + len(sec)
        f = _fan_faces(dup, apex, closed=True, apex_first=forward)
        faces.append(f)
        mats.append(np.full(len(f), table.index(cap_material)))

    if cap_start:
        cap(0, forward=True)
    if cap_end:
        cap(len(rings) - 1, forward=False)
    return Mesh(np.concatenate(verts), np.concatenate(faces), np.concatenate(mats), tuple(table))


def ellipsoid_cap(
    radii: Sequence[float],
    base_height: float,
    material: Material,
    rings: int = 10,
    segments: int = 36,
    axis_up: int = 1,
) -> Mesh:
    """The part of an ellipsoid (semi-axes ``radii``) above the plane ``axis_up = base_height``
    (``-r <= base_height < r``), open at the base. Rings share vertices (smooth)."""
    rx, ry, rz = (float(r) for r in radii)
    r_up = (rx, ry, rz)[axis_up]
    if not -r_up <= base_height < r_up:
        raise ValueError("base_height must be inside the ellipsoid")
    lat0 = math.asin(base_height / r_up)
    lats = np.linspace(lat0, math.pi / 2.0, rings + 1)
    theta = 2.0 * math.pi * np.arange(segments) / segments
    verts: list[np.ndarray] = []
    idx_rings: list[np.ndarray] = []
    for k, lat in enumerate(lats):
        start = sum(len(v) for v in verts)
        if k == rings:
            p = np.zeros((1, 3))
            p[0, axis_up] = r_up
            verts.append(p)
            idx_rings.append(np.array([start]))
            continue
        c = math.cos(lat)
        u, v = np.cos(theta) * c, np.sin(theta) * c
        p = np.zeros((segments, 3))
        others = [i for i in range(3) if i != axis_up]
        p[:, others[0]] = u * (rx, ry, rz)[others[0]]
        p[:, others[1]] = v * (rx, ry, rz)[others[1]]
        p[:, axis_up] = math.sin(lat) * r_up
        verts.append(p)
        idx_rings.append(start + np.arange(segments))
    faces: list[np.ndarray] = []
    for a, b in pairwise(idx_rings):
        if len(b) == 1:
            faces.append(_fan_faces(a, int(b[0]), closed=True, apex_first=False))
        else:
            faces.append(_quad_faces(a, b, closed=True))
    mesh = Mesh(np.concatenate(verts), np.concatenate(faces), np.zeros(sum(len(f) for f in faces), dtype=np.int64), (material,))
    # Winding: fix orientation so normals point away from the ellipsoid centre.
    outward = np.einsum("ij,ij->i", mesh.face_normals(), mesh.face_centroids())
    if outward.mean() < 0:
        mesh = mesh.flipped()
    return mesh


def polygon_area_2d(points: np.ndarray) -> float:
    """Signed area of a closed 2D polygon (positive when counter-clockwise)."""
    p = np.asarray(points, dtype=float).reshape(-1, 2)
    x, y = p[:, 0], p[:, 1]
    return 0.5 * float(np.dot(x, np.roll(y, -1)) - np.dot(y, np.roll(x, -1)))


def inset_convex_polygon(points: np.ndarray, distance: float) -> np.ndarray:
    """Move every edge of a convex counter-clockwise 2D polygon ``distance`` inwards (mitred
    corners). Used for frame bands around a pane."""
    p = np.asarray(points, dtype=float).reshape(-1, 2)
    if polygon_area_2d(p) <= 0.0:
        raise ValueError("inset_convex_polygon needs a counter-clockwise polygon")
    edges = np.roll(p, -1, axis=0) - p
    normals = np.stack(
        [-edges[:, 1], edges[:, 0]], axis=1
    )  # left of each edge = inside
    normals /= np.linalg.norm(normals, axis=1, keepdims=True)
    out = np.empty_like(p)
    for i in range(len(p)):
        n0, n1 = normals[i - 1], normals[i]  # the edges meeting at vertex i
        a = np.array([n0, n1])
        b = np.array([n0 @ p[i] + distance, n1 @ p[i] + distance])
        out[i] = (
            np.linalg.solve(a, b)
            if abs(np.linalg.det(a)) > 1e-9
            else p[i] + distance * n1
        )
    return out


def prism(
    polygons: Sequence[tuple[np.ndarray, Material]],
    loops: Sequence[tuple[np.ndarray, Material]],
    thickness: float,
) -> Mesh:
    """A flat solid of ``thickness`` along local Z (from ``-t/2`` to ``+t/2``) built from 2D
    pieces in the local X/Y plane.

    ``polygons`` are convex 2D polygons (any orientation) that tile the face, each with its
    material; they make the +Z and -Z faces (flat, hard edges). ``loops`` are the closed 2D
    boundaries that get side walls, each with its material: the first is the outer outline, any
    further loops are holes. Orientation is fixed here (outline counter-clockwise, holes
    clockwise), so every wall faces away from the material. T-junctions between face polygons
    are fine (the faces are only sampled, never welded)."""
    half = 0.5 * thickness
    table: list[Material] = []

    def mat_index(m: Material) -> int:
        if m not in table:
            table.append(m)
        return table.index(m)

    verts: list[np.ndarray] = []
    faces: list[np.ndarray] = []
    mats: list[int] = []

    def add_poly(points3: np.ndarray, material: Material) -> None:
        start = sum(len(v) for v in verts)
        verts.append(points3)
        n = len(points3)
        for k in range(1, n - 1):
            faces.append(np.array([start, start + k, start + k + 1]))
            mats.append(mat_index(material))

    for poly, material in polygons:
        p = np.asarray(poly, dtype=float).reshape(-1, 2)
        if polygon_area_2d(p) < 0.0:
            p = p[::-1]
        add_poly(
            np.column_stack([p, np.full(len(p), half)]), material
        )  # +Z face, CCW from +Z
        q = p[::-1]
        add_poly(np.column_stack([q, np.full(len(q), -half)]), material)  # -Z face
    for k, (loop, material) in enumerate(loops):
        p = np.asarray(loop, dtype=float).reshape(-1, 2)
        ccw = polygon_area_2d(p) > 0.0
        if (k == 0) != ccw:  # outer loop CCW, holes CW
            p = p[::-1]
        nxt = np.roll(p, -1, axis=0)
        for a, b in zip(p, nxt, strict=True):
            quad = np.array(
                [
                    [a[0], a[1], -half],
                    [b[0], b[1], -half],
                    [b[0], b[1], half],
                    [a[0], a[1], half],
                ]
            )
            add_poly(quad, material)
    if not faces:
        return Mesh.empty()
    return Mesh(np.concatenate(verts), np.array(faces), np.array(mats), tuple(table))


def sweep_rect(
    path: np.ndarray,
    width_axis: Sequence[float],
    widths: Sequence[float],
    thicknesses: Sequence[float],
    material: Material,
    end_material: Material | None = None,
) -> Mesh:
    """A bar of rectangular section along a polyline: ``widths[i]`` across ``width_axis`` (a fixed
    direction perpendicular to the whole path, e.g. the normal of the plane a bent vane lies in)
    and ``thicknesses[i]`` across ``tangent x width_axis``. Corners are mitred so a bend keeps the
    section's thickness. Four flat sides plus two end caps (hard edges); a zero width or
    thickness at an end makes a chisel or pointed tip."""
    p = np.asarray(path, dtype=float).reshape(-1, 3)
    n = len(p)
    if n < 2:
        raise ValueError("sweep_rect needs at least two path points")
    w_axis = unit(np.asarray(width_axis, dtype=float))
    seg = unit(np.diff(p, axis=0))
    if np.any(np.abs(seg @ w_axis) > 1e-6):
        raise ValueError("width_axis must be perpendicular to the path")
    tangents = np.empty_like(p)
    tangents[0], tangents[-1] = seg[0], seg[-1]
    for i in range(1, n - 1):
        tangents[i] = unit(seg[i - 1] + seg[i])
    widths = np.asarray(widths, dtype=float).reshape(n)
    thick = np.asarray(thicknesses, dtype=float).reshape(n)
    rails = []
    for i in range(n):
        t_axis = np.cross(tangents[i], w_axis)
        mitre = 1.0
        if 0 < i < n - 1:
            mitre = 1.0 / max(float(seg[i] @ tangents[i]), 0.2)
        hw, ht = 0.5 * widths[i], 0.5 * thick[i] * mitre
        rails.append(
            [
                p[i] + hw * w_axis + ht * t_axis,
                p[i] - hw * w_axis + ht * t_axis,
                p[i] - hw * w_axis - ht * t_axis,
                p[i] + hw * w_axis - ht * t_axis,
            ]
        )
    rails_arr = np.array(
        rails
    )  # (n, 4, 3): corners CCW seen looking back along the path
    end_material = end_material or material
    table = [material] if end_material == material else [material, end_material]
    verts: list[np.ndarray] = []
    faces: list[list[int]] = []
    mats: list[int] = []
    for side in range(4):
        a, b = side, (side + 1) % 4
        start = sum(len(v) for v in verts)
        strip = np.concatenate(
            [rails_arr[:, a], rails_arr[:, b]]
        )  # 0..n-1 rail a, n..2n-1 rail b
        verts.append(strip)
        for i in range(n - 1):
            faces.append([start + i, start + n + i, start + n + i + 1])
            faces.append([start + i, start + n + i + 1, start + i + 1])
            mats.extend([0, 0])
    for end, flip in ((0, True), (n - 1, False)):
        start = sum(len(v) for v in verts)
        verts.append(rails_arr[end])
        tri = [[start, start + 1, start + 2], [start, start + 2, start + 3]]
        faces.extend([t[::-1] for t in tri] if flip else tri)
        mats.extend([len(table) - 1] * 2)
    # (width_axis, t_axis, tangent) is right-handed, so the corners run counter-clockwise seen
    # from ahead along the path: side quads and the end caps above already face outwards.
    return Mesh(np.concatenate(verts), np.array(faces), np.array(mats), tuple(table))


def assign_material_by_predicate(mesh: Mesh, material: Material, mask: np.ndarray) -> Mesh:
    """Return a copy where faces selected by ``mask`` (per face) use ``material``."""
    table = list(mesh.materials)
    if material not in table:
        table.append(material)
    face_mat = mesh.face_material.copy()
    face_mat[np.asarray(mask, dtype=bool)] = table.index(material)
    return Mesh(mesh.vertices.copy(), mesh.faces.copy(), face_mat, tuple(table), mesh.face_chart.copy(), mesh.face_uv.copy(),
                None if mesh.vertex_normal is None else mesh.vertex_normal.copy())
