"""The defense grid's bays cut into the reference station's skin (Q167): every mount of ``data/station/grid_mounts.json`` gets a
real opening the shape of its turret's housing, the skin's triangles cut round it, whatever lay inside the bay taken out, and a
collar from the housing's rim up to the skin where the skin stands above it.

A mount's frame is its turret's: +Y its ``up`` (the yaw axis), -Z its ``forward`` laid flat on the base (the rest direction),
+X = Y x Z. A casemate (the twin turret, the rapid gun) opens toward -Z: set into a side wall (W1, W2) or back-mounted in a deck
or the ring's underside, its door then flush with the skin; a deck bay (the interceptor, the heavy cannon) opens toward +Y. The
skin lies at ``skin_m`` on the mouth's axis: the turret's stowed casing stands no more than ``MAX_PROUD_M`` out of it."""

from __future__ import annotations

import importlib
import json
from collections.abc import Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import numpy as np

from ..core.portable_math import hypot
from . import station_ref as ref
from .station_ref_cobra import _minus_rects

MOUNTS_FILE = Path(__file__).resolve().parents[3] / "data" / "station" / "grid_mounts.json"
MAX_PROUD_M = 2.0  # how far a stowed turret may stand out of the skin round it (Q167)
NEAR_M = 4.0  # how far off the mouth's plane a skin triangle may lie and still be cut round the opening
RIM_STEP_M = 2.0


@dataclass(frozen=True)
class Bay:
    """One turret type's opening, built size: the mouth's axis (``front``: -Z, ``top``: +Y), the housing's outline on the mouth's
    plane (``a0, a1, b0, b1``: x and y for ``front``, x and z for ``top``), where the skin lies on the mouth's axis, how deep the
    housing runs past it and where its rim lies (the housing's outer face at the mouth)."""

    model: str
    mouth: str
    outline: tuple[float, float, float, float]
    skin_m: float
    rim_m: float
    depth_m: float


# Read off each turret's housing (``tools/procgen/assets/grid_*``): its outer box at the mouth, and its rim's place on the mouth's
# axis (the casemate's box starts at z = 5, the rapid gun's face at z = 15; the deck bays' deck plates have their top at y = 0).
BAYS = {
    "light_pulse": Bay("grid_small_turret", "front", (-24.0, 24.0, -2.0, 27.2), 5.0, 5.0, 28.0),
    "rapid_fire": Bay("grid_rapid_gun", "front", (-18.0, 18.0, -2.0, 23.0), 14.0, 15.0, 55.0),
    "interceptor": Bay("grid_interceptor_turret", "top", (-21.0, 21.0, -17.0, 17.0), 0.5, 0.0, 35.5),
    "heavy_cannon": Bay("grid_heavy_turret", "top", (-34.2, 34.2, -16.0, 16.0), 1.7, 0.0, 54.3),
}


def stowed_points(asset_id: str) -> np.ndarray:
    """Every corner of a turret's rig posed stowed, in the mount's frame: each node at its motion's stowed end (a slide's
    ``from``, a hinge's ``from_deg``, a scale's ``from``) and the barrels at the park elevation, as ``TurretRig`` poses them."""
    rig = importlib.import_module(f"tools.procgen.assets.{asset_id}").rig()
    nodes = {n.name: n for n in rig.nodes}

    def place(name: str, pts: np.ndarray) -> np.ndarray:
        node = nodes[name]
        o = np.asarray(node.origin, dtype=float)
        motion = node.motion or {}
        if motion.get("kind") == "slide":
            pts = pts + np.asarray(motion["from"], dtype=float)
        elif motion.get("kind") == "hinge":
            pts = (pts - o) @ _turn(motion["axis"], motion["from_deg"]).T + o
        elif motion.get("kind") == "scale":
            pts = (pts - o) * np.asarray(motion["from"], dtype=float) + o
        if name == "pitch":
            pts = (pts - o) @ _turn((1.0, 0.0, 0.0), rig.park_elevation_deg).T + o
        return place(node.parent, pts) if node.parent in nodes else pts

    return np.concatenate([place(n.name, np.asarray(m.vertices, dtype=float).reshape(-1, 3)) for n in rig.nodes for _, m in n.meshes])


def stowed_proud(kind: str) -> float:
    """How far a kind's stowed turret stands out of a flat skin at its ``skin_m``, m."""
    bay = BAYS[kind]
    pts = stowed_points(bay.model)
    return float(bay.skin_m - pts[:, 2].min()) if bay.mouth == "front" else float(pts[:, 1].max() - bay.skin_m)


def _turn(axis: Sequence[float], degrees: float) -> np.ndarray:
    k = _unit(axis)
    a = np.radians(degrees)
    K = np.array([[0.0, -k[2], k[1]], [k[2], 0.0, -k[0]], [-k[1], k[0], 0.0]])
    return np.eye(3) + np.sin(a) * K + (1.0 - np.cos(a)) * K @ K


def mounts(path: Path = MOUNTS_FILE) -> list[dict[str, Any]]:
    """The built mounts (not those left out)."""
    return list(json.loads(path.read_text(encoding="utf-8"))["mounts"])


def _unit(v: Sequence[float]) -> np.ndarray:
    v = np.asarray(v, dtype=float)
    return v / np.linalg.norm(v)


def axes(mount: dict[str, Any]) -> np.ndarray:
    """The mount's X, Y, Z (rows) in the body's frame."""
    y = _unit(mount["up"])
    f = np.asarray(mount.get("forward") or mount["rest"], dtype=float)  # the rest direction, as StationGrid.rest_of takes it
    z = -_unit(f - y * float(f @ y))
    return np.array([np.cross(y, z), y, z])


def mouth_frame(mount: dict[str, Any]) -> tuple[np.ndarray, np.ndarray, Bay]:
    """The mount's mouth: its plane's two in-plane axes and outward normal (rows a, b, n), the skin's point on the mount's pivot
    line, and its bay."""
    bay = BAYS[mount["kind"]]
    x, y, z = axes(mount)
    p = np.asarray(mount["position"], dtype=float)
    if bay.mouth == "front":
        abn = np.array([x, y, -z])
        origin = p + z * bay.skin_m
    else:
        abn = np.array([x, z, y])
        origin = p + y * bay.skin_m
    return abn, origin, bay


def rim_height(bay: Bay) -> float:
    """The housing's rim on the outward axis, measured from the skin (<= 0: under it)."""
    return (bay.skin_m - bay.rim_m) if bay.mouth == "front" else (bay.rim_m - bay.skin_m)


def _ray_hits(points: np.ndarray, direction: np.ndarray, tris: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """For each point, the nearest hit along +/-``direction`` on ``tris`` (Moller-Trumbore, both ways): signed distance (nan for
    none) and the triangle's index."""
    v0, e1, e2 = tris[:, 0], tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    pv = np.cross(direction, e2)
    det = np.einsum("ij,ij->i", e1, pv)
    ok = np.abs(det) > 1e-12
    inv = np.where(ok, 1.0 / np.where(ok, det, 1.0), 0.0)
    out_t = np.full(len(points), np.nan)
    out_i = np.full(len(points), -1)
    for k, o in enumerate(points):
        tv = o - v0
        u = np.einsum("ij,ij->i", tv, pv) * inv
        qv = np.cross(tv, e1)
        v = (qv @ direction) * inv
        t = np.einsum("ij,ij->i", e2, qv) * inv
        hit = ok & (u >= -1e-9) & (v >= -1e-9) & (u + v <= 1.0 + 1e-9)
        if hit.any():
            j = np.flatnonzero(hit)[np.argmin(np.abs(t[hit]))]
            out_t[k], out_i[k] = t[j], j
    return out_t, out_i


def open_bays(faces: ref.Faces, mount_list: Sequence[dict[str, Any]] | None = None) -> tuple[ref.Faces, list[dict[str, Any]]]:
    """The frame's triangles (its own frame, the mounts' body frame) with every grid bay opened, and what each opening did: its
    name, the triangles cut and removed, the skin's lowest and highest point round the rim off the mouth's plane, any skin
    left over the opening (none) and how far the stowed turret stands out of the skin round it."""
    mount_list = mounts() if mount_list is None else mount_list
    positions, normals, uvs, home = faces.positions, faces.normals, faces.uvs, faces.home
    keep = np.ones(len(home), dtype=bool)
    added: list[tuple[np.ndarray, np.ndarray, np.ndarray, int]] = []
    report = []
    for mount in mount_list:
        if mount.get("body", "frame") != "frame":
            raise ValueError(f"grid mount {mount['name']}: only the frame's bays are cut")
        abn, origin, bay = mouth_frame(mount)
        a0, a1, b0, b1 = bay.outline
        # every triangle whose box reaches near the outline (the skin's triangles can be hundreds of metres long)
        span = max(a1 - a0, b1 - b0) + 2.0 * NEAR_M + bay.depth_m
        box_lo, box_hi = origin - span, origin + span
        near = keep & np.all(positions.max(axis=1) > box_lo, axis=1) & np.all(positions.min(axis=1) < box_hi, axis=1)
        idx = np.flatnonzero(near)
        corners = (positions[idx] - origin) @ abn.T  # (k, 3, 3): a, b, height over the mouth's plane
        lo, hi = corners.min(axis=1), corners.max(axis=1)
        loc = np.zeros((len(home), 3))
        loc[idx] = corners.mean(axis=1)
        over = (hi[:, 0] > a0) & (lo[:, 0] < a1) & (hi[:, 1] > b0) & (lo[:, 1] < b1)
        n_out = (normals[idx] @ abn[2]).mean(axis=1)
        skin = over & (lo[:, 2] > -NEAR_M) & (hi[:, 2] < NEAR_M) & (n_out > 0.5)
        # the rim's skin: the plane's skin triangles round the opening, before any cut
        ring = idx[(lo[:, 2] < NEAR_M) & (hi[:, 2] > -NEAR_M) & (n_out > 0.5)]
        rim_pts = _rim_points(bay.outline)
        rim_t, rim_i = _ray_hits(origin + rim_pts @ abn[:2] + abn[2] * NEAR_M, -abn[2], positions[ring]) if len(ring) else (
            np.full(len(rim_pts), np.nan), np.full(len(rim_pts), -1))
        rim_h = NEAR_M - rim_t
        # inside the bay's volume: whatever lies within the outline from the skin down past the housing's back
        inside = ((lo[:, 0] > a0 - 0.05) & (hi[:, 0] < a1 + 0.05) & (lo[:, 1] > b0 - 0.05) & (hi[:, 1] < b1 + 0.05)
                  & (hi[:, 2] < NEAR_M) & (lo[:, 2] > -(bay.depth_m + 2.0)))
        cut, removed = 0, int((inside & ~skin).sum())
        keep[idx[inside & ~skin]] = False
        for j in np.flatnonzero(skin):
            i = idx[j]
            tri = corners[j][:, :2]
            pieces = _minus_rects(tri, [bay.outline])
            if len(pieces) == 1 and len(pieces[0]) == 3 and np.allclose(pieces[0][:, 2:], np.eye(3)):
                continue
            keep[i] = False
            cut += 1
            for poly in pieces:
                for k in range(1, len(poly) - 1):
                    w = poly[[0, k, k + 1], 2:]
                    added.append((w @ positions[i], w @ normals[i], w @ uvs[i], int(home[i])))
        # the collar: from the housing's rim up to the skin, round the outline, facing in
        floor = rim_height(bay)
        for (p0, p1), h0, h1, i0, i1 in _edges(rim_pts, rim_h, rim_i):
            top0, top1 = max(h0, floor) + 0.05, max(h1, floor) + 0.05
            if max(h0, h1) <= floor + 0.01:  # the skin lies on the rim: nothing to cover
                continue
            src = ring[i0 if i0 >= 0 else max(i1, 0)] if len(ring) else 0
            quad = [origin + p0 @ abn[:2] + abn[2] * floor, origin + p1 @ abn[:2] + abn[2] * floor,
                    origin + p1 @ abn[:2] + abn[2] * top1, origin + p0 @ abn[:2] + abn[2] * top0]
            inward = _inward(p0, p1, bay.outline) @ abn[:2]
            uv = uvs[src].mean(axis=0)
            for tri in ((quad[0], quad[1], quad[2]), (quad[0], quad[2], quad[3])):
                t = np.array(tri)
                if np.cross(t[1] - t[0], t[2] - t[0]) @ inward < 0.0:
                    t = t[[0, 2, 1]]
                added.append((t, np.tile(inward, (3, 1)), np.tile(uv, (3, 1)), int(home[src])))
        report.append({"name": mount["name"], "kind": mount["kind"], "cut": cut, "removed": removed,
                       "rim_m": [round(float(np.nanmin(rim_h)), 3), round(float(np.nanmax(rim_h)), 3)],
                       "rim_missing": int(np.isnan(rim_h).sum())})
    out = [positions[keep], normals[keep], uvs[keep], home[keep]]
    if added:
        out = [np.concatenate([out[0], np.array([a[0] for a in added])]), np.concatenate([out[1], np.array([a[1] for a in added])]),
               np.concatenate([out[2], np.array([a[2] for a in added])]),
               np.concatenate([out[3], np.array([a[3] for a in added], dtype=home.dtype)])]
    opened = ref.Faces(*out)
    proud = {kind: stowed_proud(kind) for kind in {m["kind"] for m in mount_list}}
    for r, mount in zip(report, mount_list, strict=True):
        r["skin_left"] = skin_left(opened, mount)
        # the stowed casing over the lowest skin round the rim
        r["proud_m"] = round(proud[mount["kind"]] - min(r["rim_m"][0], 0.0), 3)
    return opened, report


def skin_left(faces: ref.Faces, mount: dict[str, Any]) -> int:
    """How many points of a 2 m grid over the opening (0.5 m in from its outline) still find skin within ``NEAR_M`` of the
    mouth's plane: 0 once it is open."""
    abn, origin, bay = mouth_frame(mount)
    a0, a1, b0, b1 = bay.outline
    span = max(a1 - a0, b1 - b0) + 2.0 * NEAR_M
    pos = faces.positions
    near = np.all(pos.max(axis=1) > origin - span, axis=1) & np.all(pos.min(axis=1) < origin + span, axis=1)
    a, b = np.meshgrid(np.arange(a0 + 0.5, a1 - 0.5 + 1e-6, 2.0), np.arange(b0 + 0.5, b1 - 0.5 + 1e-6, 2.0), indexing="ij")
    pts = origin + np.column_stack([a.ravel(), b.ravel()]) @ abn[:2] + abn[2] * NEAR_M
    t, _ = _ray_hits(pts, -abn[2], pos[near]) if near.any() else (np.full(len(pts), np.nan), None)
    return int(((t >= 0.0) & (t <= 2.0 * NEAR_M)).sum())


def _rim_points(outline: tuple[float, float, float, float]) -> np.ndarray:
    """The outline's corners and points every ``RIM_STEP_M`` along it, in order round it."""
    a0, a1, b0, b1 = outline
    pts = []
    for (pa, pb), (qa, qb) in (((a0, b0), (a1, b0)), ((a1, b0), (a1, b1)), ((a1, b1), (a0, b1)), ((a0, b1), (a0, b0))):
        n = max(1, int(np.ceil(hypot(qa - pa, qb - pb) / RIM_STEP_M)))
        pts += [(pa + (qa - pa) * k / n, pb + (qb - pb) * k / n) for k in range(n)]
    return np.array(pts)


def _edges(pts: np.ndarray, h: np.ndarray, tri: np.ndarray):
    n = len(pts)
    for k in range(n):
        j = (k + 1) % n
        h0 = 0.0 if np.isnan(h[k]) else h[k]
        h1 = 0.0 if np.isnan(h[j]) else h[j]
        yield (pts[k], pts[j]), h0, h1, int(tri[k]), int(tri[j])


def _inward(p0: np.ndarray, p1: np.ndarray, outline: tuple[float, float, float, float]) -> np.ndarray:
    """The in-plane direction from an edge of the outline toward its middle."""
    a0, a1, b0, b1 = outline
    mid = 0.5 * (p0 + p1)
    c = np.array([0.5 * (a0 + a1), 0.5 * (b0 + b1)])
    e = p1 - p0
    nrm = np.array([-e[1], e[0]]) / max(np.linalg.norm(e), 1e-9)
    return nrm if nrm @ (c - mid) > 0.0 else -nrm


__all__ = ["BAYS", "MAX_PROUD_M", "MOUNTS_FILE", "Bay", "axes", "mounts", "mouth_frame", "open_bays", "rim_height", "skin_left", "stowed_points", "stowed_proud"]
