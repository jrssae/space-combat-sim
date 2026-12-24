"""A small software renderer for look previews without the game: a mesh drawn through a pinhole camera into buffers
(which face covers each pixel, and where on it), then shaded by a function of the surface's place and normal.

Not the game's renderer: a preview says what a skin's pattern and tones do at a range, nothing about the game's lights,
tone mapping or anti-aliasing. Sheets made with it say so.

    buffers = draw(vertices, faces, camera, width, height)
    place, normal = surface(buffers, vertices, faces, normals)
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np


@dataclass(frozen=True)
class Camera:
    """A camera at ``eye`` looking at ``target``; ``fov_deg`` is its upright field of view. With ``ortho_m`` set it is a
    parallel view that many metres high instead."""

    eye: np.ndarray
    target: np.ndarray
    up: np.ndarray
    fov_deg: float = 40.0
    ortho_m: float = 0.0

    def basis(self) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
        forward = np.asarray(self.target, dtype=float) - np.asarray(self.eye, dtype=float)
        forward /= np.linalg.norm(forward)
        right = np.cross(forward, np.asarray(self.up, dtype=float))
        right /= np.linalg.norm(right)
        return right, np.cross(right, forward), forward

    def project(self, points: np.ndarray, width: int, height: int) -> np.ndarray:
        """Pixel x, pixel y and depth along the view of each point."""
        right, up, forward = self.basis()
        rel = np.asarray(points, dtype=float) - np.asarray(self.eye, dtype=float)
        x, y, z = rel @ right, rel @ up, rel @ forward
        if self.ortho_m > 0.0:
            scale = height / self.ortho_m
            return np.stack([0.5 * width + scale * x, 0.5 * height - scale * y, z], axis=1)
        focal = 0.5 * height / np.tan(np.radians(0.5 * self.fov_deg))
        safe = np.where(z > 1e-6, z, 1e-6)
        return np.stack([0.5 * width + focal * x / safe, 0.5 * height - focal * y / safe, z], axis=1)

    def rays(self, width: int, height: int) -> tuple[np.ndarray, np.ndarray]:
        """Each pixel's ray: where it starts and its way, ``(height, width, 3)``."""
        right, up, forward = self.basis()
        px, py = np.meshgrid(np.arange(width) + 0.5 - 0.5 * width, 0.5 * height - (np.arange(height) + 0.5), indexing="xy")
        if self.ortho_m > 0.0:
            scale = self.ortho_m / height
            start = np.asarray(self.eye, dtype=float) + scale * (px[..., None] * right + py[..., None] * up)
            return start, np.broadcast_to(forward, start.shape)
        focal = 0.5 * height / np.tan(np.radians(0.5 * self.fov_deg))
        way = px[..., None] * right + py[..., None] * up + focal * forward
        return np.broadcast_to(np.asarray(self.eye, dtype=float), way.shape), way / np.linalg.norm(way, axis=2, keepdims=True)


@dataclass
class Buffers:
    face: np.ndarray  # the face over each pixel, -1 for none
    weights: np.ndarray  # its three corners' shares there
    depth: np.ndarray


def draw(vertices: np.ndarray, faces: np.ndarray, camera: Camera, width: int, height: int, near: float = 0.5) -> Buffers:
    """The nearest face over every pixel's middle. Faces that reach behind the camera are left out."""
    screen = camera.project(vertices, width, height)
    tri = screen[faces]
    ok = (tri[:, :, 2] > near).all(axis=1)
    lo = np.floor(tri[:, :, :2].min(axis=1) - 0.5).astype(np.int64) + 1
    hi = np.floor(tri[:, :, :2].max(axis=1) - 0.5).astype(np.int64)
    lo, hi = np.maximum(lo, 0), np.minimum(hi, [width - 1, height - 1])
    ok &= (lo <= hi).all(axis=1)
    a, b, c = tri[:, 0], tri[:, 1], tri[:, 2]
    area = (b[:, 0] - a[:, 0]) * (c[:, 1] - a[:, 1]) - (c[:, 0] - a[:, 0]) * (b[:, 1] - a[:, 1])
    ok &= np.abs(area) > 1e-12
    face = np.full((height, width), -1, dtype=np.int64)
    depth = np.full((height, width), np.inf)
    weights = np.zeros((height, width, 3))
    inv_z = 1.0 / np.where(tri[:, :, 2] > near, tri[:, :, 2], 1.0)
    for k in np.nonzero(ok)[0]:
        x = np.arange(lo[k, 0], hi[k, 0] + 1) + 0.5
        y = (np.arange(lo[k, 1], hi[k, 1] + 1) + 0.5)[:, None]
        w0 = ((b[k, 0] - x) * (c[k, 1] - y) - (c[k, 0] - x) * (b[k, 1] - y)) / area[k]
        w1 = ((c[k, 0] - x) * (a[k, 1] - y) - (a[k, 0] - x) * (c[k, 1] - y)) / area[k]
        w2 = 1.0 - w0 - w1
        inside = (w0 >= 0.0) & (w1 >= 0.0) & (w2 >= 0.0)
        if not inside.any():
            continue
        if camera.ortho_m > 0.0:
            z = w0 * tri[k, 0, 2] + w1 * tri[k, 1, 2] + w2 * tri[k, 2, 2]
            p0, p1, p2 = w0, w1, w2
        else:  # shares that are right in space, not on the screen
            p0, p1, p2 = w0 * inv_z[k, 0], w1 * inv_z[k, 1], w2 * inv_z[k, 2]
            total = p0 + p1 + p2
            z = 1.0 / np.where(total > 0.0, total, 1.0)
            p0, p1, p2 = p0 * z, p1 * z, p2 * z
        rows, cols = slice(lo[k, 1], hi[k, 1] + 1), slice(lo[k, 0], hi[k, 0] + 1)
        nearer = inside & (z < depth[rows, cols])
        if not nearer.any():
            continue
        depth[rows, cols][nearer] = z[nearer]
        face[rows, cols][nearer] = k
        weights[rows, cols][nearer] = np.stack([p0, p1, p2], axis=-1)[nearer]
    return Buffers(face, weights, depth)


def surface(buffers: Buffers, vertices: np.ndarray, faces: np.ndarray, normals: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """For the covered pixels: which they are (a mask), their places on the mesh and its normals there."""
    hit = buffers.face >= 0
    corners = faces[buffers.face[hit]]
    w = buffers.weights[hit]
    place = (vertices[corners] * w[:, :, None]).sum(axis=1)
    normal = (normals[corners] * w[:, :, None]).sum(axis=1)
    return hit, place, normal / np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-12)


def to_srgb(linear: np.ndarray) -> np.ndarray:
    """Linear light as 8-bit sRGB."""
    c = np.clip(linear, 0.0, 1.0)
    return np.round(255.0 * np.where(c <= 0.0031308, 12.92 * c, 1.055 * c ** (1.0 / 2.4) - 0.055)).astype(np.uint8)


def shrink(image: np.ndarray, by: int) -> np.ndarray:
    """A picture drawn ``by`` times too big, averaged down: its edges smoothed."""
    h, w = image.shape[0] // by * by, image.shape[1] // by * by
    return image[:h, :w].reshape(h // by, by, w // by, by, -1).mean(axis=(1, 3))


__all__ = ["Buffers", "Camera", "draw", "shrink", "surface", "to_srgb"]
