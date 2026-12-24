"""The Sharlin's unwrap. Its skin is thousands of small curved faces, on which the framework's unwrapper (``core/uv_atlas``) leaves
islands of one or two faces and long arcs in big empty boxes. Here faces are joined by place, a region grows about its own running mean,
islands too small to matter join a neighbor, a region that fills little of its box is split, faces that would lie over others of their
region (a fold seen from the side) get a chart of their own, and each lies turned to its smallest box.
"""

from __future__ import annotations

from dataclasses import replace

import numpy as np

from ..core.geometry import Mesh, tangent_basis

GROW_COS = float(np.cos(np.radians(52.0)))  # a face joins a region this near its mean
JOIN_COS = float(np.cos(np.radians(66.0)))  # an island joins a neighbor this near its mean
SMALL_M2 = 160.0  # an island
FILL_MIN, SPLIT_M = 0.5, 40.0  # a region filling less of its box is split, unless its box is this small
SLIVER_M = 0.4  # a face this narrow has no direction to speak of and no texel of its own: it goes with its neighbors
LAP_CELL_M, LAP_CELLS = 0.35, 900  # overlaps are looked for on a grid this fine, a region's length this many cells at most
LAP_SHARE = 0.04  # how much of a face may lie over another: a rounded corner of a cell
TURNS = np.radians(np.arange(0.0, 90.0, 3.0))


def _links(mesh: Mesh) -> list[list[int]]:
    """The faces that share an edge by place."""
    _, at = np.unique(np.round(mesh.vertices / 1e-2).astype(np.int64), axis=0, return_inverse=True)
    f = at.reshape(-1)[mesh.faces]
    edges = np.sort(np.stack([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]], axis=1).reshape(-1, 2), axis=1)
    key = edges[:, 0] * (int(at.max()) + 2) + edges[:, 1]
    order = np.argsort(key, kind="stable")
    cuts = np.flatnonzero(np.diff(key[order])) + 1
    links: list[list[int]] = [[] for _ in range(mesh.face_count)]
    for group in np.split(order // 3, cuts):
        for a in group:
            links[int(a)].extend(int(b) for b in group if b != a)
    return links


def _regions(mesh: Mesh, links: list[list[int]], n: np.ndarray, area: np.ndarray) -> np.ndarray:
    """Every face's region: grown from the biggest face left, nearest in direction first come."""
    label = np.full(mesh.face_count, -1, dtype=np.int64)
    count = 0
    for seed in np.argsort(-area, kind="stable"):
        if label[seed] >= 0:
            continue
        label[seed] = count
        total, front = n[seed] * area[seed], [int(seed)]
        while front:
            ahead = []
            for face in front:
                mean = total / max(float(np.linalg.norm(total)), 1e-12)
                for other in links[face]:
                    if label[other] < 0 and mesh.face_material[other] == mesh.face_material[seed] and float(n[other] @ mean) >= GROW_COS:
                        label[other] = count
                        total = total + n[other] * area[other]
                        ahead.append(other)
            front = ahead
        count += 1
    return label


def _slivers(mesh: Mesh, area: np.ndarray) -> np.ndarray:
    at = mesh.vertices[mesh.faces]
    longest = np.sqrt(((at - np.roll(at, 1, axis=1)) ** 2).sum(axis=2)).max(axis=1)
    return 2.0 * area < SLIVER_M * longest


def _join_slivers(mesh: Mesh, links: list[list[int]], area: np.ndarray, label: np.ndarray, thin: np.ndarray) -> np.ndarray:
    """Every sliver laid in the region of the biggest face beside it, from the wide faces inward."""
    settled = ~thin
    for _ in range(12):
        moved = []
        for face in np.flatnonzero(~settled):
            near = [o for o in links[face] if settled[o] and mesh.face_material[o] == mesh.face_material[face]]
            if near:
                moved.append((face, label[max(near, key=lambda o: (area[o], -o))]))
        if not moved:
            break
        for face, k in moved:
            label[face], settled[face] = k, True
    return np.unique(label, return_inverse=True)[1].reshape(-1)


def _join_islands(mesh: Mesh, links: list[list[int]], n: np.ndarray, area: np.ndarray, label: np.ndarray, thin: np.ndarray) -> np.ndarray:
    """Small regions given to the neighbor they lie nearest to in direction."""
    count = int(label.max()) + 1
    size = np.bincount(label, area, count)
    total = np.stack([np.bincount(label, n[:, k] * area, count) for k in range(3)], axis=1)
    members: list[list[int]] = [[] for _ in range(count)]
    for face, k in enumerate(label):
        members[k].append(face)
    for k in np.argsort(size, kind="stable"):
        if size[k] > SMALL_M2:
            break
        near = {int(label[o]) for f in members[k] for o in links[f] if label[o] != k and mesh.face_material[o] == mesh.face_material[f]}
        best, best_cos = -1, JOIN_COS
        for j in sorted(near):
            mean = total[j] / max(float(np.linalg.norm(total[j])), 1e-12)
            wide = [f for f in members[k] if not thin[f]] or members[k]
            worst = float((n[wide] @ mean).min())
            if worst > best_cos:
                best, best_cos = j, worst
        if best >= 0:
            label[members[k]] = best
            members[best] += members[k]
            members[k] = []
            size[best] += size[k]
            total[best] = total[best] + total[k]
    return label


def _turned(uv: np.ndarray) -> np.ndarray:
    """A region turned to its smallest box."""
    flat = uv.reshape(-1, 2)
    best, best_area = uv, np.inf
    for turn in TURNS:
        c, s = np.cos(turn), np.sin(turn)
        q = flat @ np.array([[c, s], [-s, c]])
        box = float(np.prod(q.max(axis=0) - q.min(axis=0)))
        if box < best_area - 1e-9:
            best, best_area = q.reshape(uv.shape), box
    return best - best.reshape(-1, 2).min(axis=0)


def _folded(uv: np.ndarray, area: np.ndarray) -> np.ndarray:
    """The faces that lie over bigger ones of their region: two faces on the same texels would wear each other's paint."""
    a, b, c = uv[:, 0], uv[:, 1], uv[:, 2]
    step = max(float(uv.reshape(-1, 2).max()) / LAP_CELLS, LAP_CELL_M)
    lo = np.floor(uv.min(axis=1) / step).astype(np.int64)
    hi = np.ceil(uv.max(axis=1) / step).astype(np.int64)
    top = hi.max(axis=0) + 2
    taken = np.zeros((int(top[0]), int(top[1])), dtype=bool)
    out = np.zeros(len(uv), dtype=bool)
    for k in np.argsort(-area, kind="stable"):
        x, y = np.meshgrid(np.arange(lo[k, 0], hi[k, 0] + 1), np.arange(lo[k, 1], hi[k, 1] + 1), indexing="ij")
        px, py = (x + 0.5) * step, (y + 0.5) * step
        side = [(q[0] - p[0]) * (py - p[1]) - (q[1] - p[1]) * (px - p[0]) for p, q in ((a[k], b[k]), (b[k], c[k]), (c[k], a[k]))]
        inside = ((side[0] > 0) & (side[1] > 0) & (side[2] > 0)) | ((side[0] < 0) & (side[1] < 0) & (side[2] < 0))
        x, y = x[inside], y[inside]
        if int(taken[x, y].sum()) > 1 + LAP_SHARE * len(x):
            out[k] = True
        else:
            taken[x, y] = True
    return out


def _pieces(faces: np.ndarray, links: list[list[int]]) -> list[np.ndarray]:
    """Faces sorted into groups that hang together."""
    left, out = set(faces.tolist()), []
    for first in faces.tolist():
        if first not in left:
            continue
        left.discard(first)
        group, front = [first], [first]
        while front:
            front = [o for f in front for o in links[f] if o in left and not left.discard(o)]
            group += front
        out.append(np.array(sorted(group)))
    return out


def charted(mesh: Mesh) -> Mesh:
    """The mesh with every face in a chart of its own unwrap, in meters."""
    n, area = mesh.face_normals(), mesh.face_areas()
    links = _links(mesh)
    thin = _slivers(mesh, area)
    label = _join_slivers(mesh, links, area, _regions(mesh, links, n, area), thin)
    label = _join_islands(mesh, links, n, area, label, thin)
    corners = mesh.vertices[mesh.faces]
    uv_all, chart = np.zeros((mesh.face_count, 3, 2)), np.zeros(mesh.face_count, dtype=np.int64)
    work = [np.flatnonzero(label == k) for k in range(int(label.max()) + 1)]
    count = 0
    while work:
        faces = work.pop()
        if not len(faces):
            continue
        mean = (n[faces] * area[faces, None]).sum(axis=0)
        e1, e2 = tangent_basis(mean / max(float(np.linalg.norm(mean)), 1e-12))
        uv = _turned(np.stack([corners[faces] @ e1, corners[faces] @ e2], axis=-1))
        box = uv.reshape(-1, 2).max(axis=0)
        long = int(np.argmax(box))
        if len(faces) > 1 and box[long] > SPLIT_M and area[faces].sum() < FILL_MIN * float(box.prod()):
            at = uv[..., long].mean(axis=1)
            low = at < 0.5 * box[long]
            if low.any() and not low.all():
                work += [faces[low], faces[~low]]
                continue
        a, b, c = uv[:, 0], uv[:, 1], uv[:, 2]
        over = (b[:, 0] - a[:, 0]) * (c[:, 1] - a[:, 1]) - (c[:, 0] - a[:, 0]) * (b[:, 1] - a[:, 1]) < 0.0
        over &= ~thin[faces]
        if over.any() and not over.all():  # a face seen from behind in its region's plane lies on its own
            work += [faces[~over], *(faces[k : k + 1] for k in np.flatnonzero(over))]
            continue
        folded = _folded(uv, area[faces]) if len(faces) > 1 else np.zeros(1, dtype=bool)
        if folded.any():
            work += [faces[~folded], *_pieces(faces[folded], links)]
            continue
        uv_all[faces], chart[faces] = uv, count
        count += 1
    return replace(mesh, face_uv=uv_all, face_chart=chart)


__all__ = ["charted"]
