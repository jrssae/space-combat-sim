"""Every free-flight ship's cockpit view against its generated hull (M10-T97, after T100 made them all flyable): nothing of the
hull is drawn within the camera's near plane, no part of the hull right by the eye hides the view ahead, and the hull close by
leaves most of the view open. The game draws the hull single-sided, so only faces turned towards the eye are seen; a ray's view is the nearest of those.
A ship with an interior is held to what the game shows there (``ShipLooks``): the surfaces named "canopy" cleared, the others from both sides, and
none of it where the interior stands before it.
Reads the shared ``assets/generated`` build, as the bay clearance test does."""

from __future__ import annotations

import json
import math
import re
import unittest
from functools import cache
from pathlib import Path

import numpy as np

from tools.procgen.core.obj import read_obj

REPO = Path(__file__).resolve().parents[3]
ROOT = REPO / "assets" / "generated"
SHIPS_GD = REPO / "src" / "game" / "free_flight_ships.gd"
NEAR_M = 0.05  # the cockpit camera's near plane (src/camera/camera_rig.tscn)
NEAR_MARGIN_M = 0.1  # nothing seen closer than this, so a free-look turn never clips a face
AHEAD_HALF_DEG = 15.0  # the middle of the view, where the pilot aims
AHEAD_CLEAR_M = 1.0  # no hull this close in the middle of the view: farther off it is the nose, which a pilot does see
NEARBY_M, NEARBY_SHARE = 3.0, 0.5  # the hull within this reach fills at most this share of the view and of its middle
FOV_DEG, ASPECT = 75.0, 16.0 / 9.0  # the cockpit camera's vertical field of view, at the captures' aspect


def free_flight_ships() -> list[str]:
    """The ship types in `FreeFlightShips.SHIPS`, in menu order."""
    return re.findall(r'\{"type": &"(\w+)"', SHIPS_GD.read_text(encoding="utf-8"))


def has_interior(asset_id: str) -> bool:
    return (ROOT / asset_id / "cockpit_interior.obj").exists()


@cache
def hull(asset_id: str) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """The generated hull's triangles (corners a, b, c) and the eye, in the game's frame."""
    obj = read_obj(ROOT / asset_id / f"{asset_id}.obj")
    tri = np.asarray(obj.vertices, dtype=float)[np.asarray(obj.faces)]
    if has_interior(asset_id):
        tri = tri[np.array(["canopy" not in name for name in obj.face_materials])]
    eye = np.array(json.loads((ROOT / asset_id / "hardpoints.json").read_text())["cockpit_camera"]["position"], dtype=float)
    return tri, eye, tri.mean(axis=1)


def view_rays(half_x_deg: float, half_y_deg: float, nx: int, ny: int) -> np.ndarray:
    """A grid of unit directions over a view looking down -Z."""
    xs = np.linspace(-1.0, 1.0, nx) * math.tan(math.radians(half_x_deg))
    ys = np.linspace(-1.0, 1.0, ny) * math.tan(math.radians(half_y_deg))
    d = np.array([[x, y, -1.0] for y in ys for x in xs])
    return d / np.linalg.norm(d, axis=1, keepdims=True)


FRUSTUM = view_rays(math.degrees(math.atan(math.tan(math.radians(FOV_DEG / 2.0)) * ASPECT)), FOV_DEG / 2.0, 17, 11)
AHEAD = view_rays(AHEAD_HALF_DEG, AHEAD_HALF_DEG, 9, 9)


@cache
def interior(asset_id: str) -> np.ndarray:
    """The triangles of the ship's cockpit interior, in the game's frame."""
    obj = read_obj(ROOT / asset_id / "cockpit_interior.obj")
    return np.asarray(obj.vertices, dtype=float)[np.asarray(obj.faces)]


def hits(tri: np.ndarray, eye: np.ndarray, rays: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Per ray and triangle (Moller-Trumbore): the distance to the hit (inf for a miss) and whether the face is turned towards the eye."""
    a, e1, e2 = tri[:, 0], tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]
    s = eye - a
    q = np.cross(s, e1)
    facing = np.einsum("ij,ij->i", np.cross(e1, e2), s) > 0.0
    p = np.cross(rays[:, None, :], e2[None, :, :])
    det = np.einsum("tj,rtj->rt", e1, p)
    with np.errstate(divide="ignore", invalid="ignore"):
        inv = 1.0 / det
        u = np.einsum("tj,rtj->rt", s, p) * inv
        v = np.einsum("rj,tj->rt", rays, q) * inv
        t = np.einsum("tj,tj->t", e2, q)[None, :] * inv
        ok = (np.abs(det) > 1e-12) & (u >= 0.0) & (v >= 0.0) & (u + v <= 1.0) & (t > 1e-9)
    return np.where(ok, t, np.inf), np.broadcast_to(facing, ok.shape)


def nearest_seen(asset_id: str, rays: np.ndarray, within_m: float) -> np.ndarray:
    """Per ray, the distance to the nearest face the eye sees within ``within_m`` (inf for none)."""
    tri, eye, centre = hull(asset_id)
    radius = np.linalg.norm(tri - centre[:, None, :], axis=2).max(axis=1)
    near = np.linalg.norm(centre - eye, axis=1) - radius < within_m
    t, facing = hits(tri[near], eye, rays)
    seen = np.where((facing | has_interior(asset_id)) & (t < within_m), t, np.inf).min(axis=1, initial=np.inf)
    if has_interior(asset_id):
        met = np.flatnonzero(np.isfinite(seen))
        walls = hits(interior(asset_id), eye, rays[met])[0].min(axis=1, initial=np.inf)
        seen[met[walls < seen[met]]] = np.inf
    return seen


class CockpitViewTests(unittest.TestCase):
    def test_the_list_is_read(self) -> None:
        ships = free_flight_ships()
        self.assertIn("starfury_aurora", ships)
        self.assertGreaterEqual(len(ships), 20)

    def test_nothing_is_drawn_inside_the_near_plane(self) -> None:
        for ship in free_flight_ships():
            with self.subTest(ship=ship):
                seen = nearest_seen(ship, FRUSTUM, NEAR_MARGIN_M)
                self.assertGreater(float(seen.min()), NEAR_MARGIN_M, f"a face {seen.min():.3f} m from the eye (near plane {NEAR_M} m)")

    def test_no_hull_by_the_eye_hides_the_view_ahead(self) -> None:
        for ship in free_flight_ships():
            with self.subTest(ship=ship):
                seen = nearest_seen(ship, AHEAD, AHEAD_CLEAR_M)
                blocked = int(np.isfinite(seen).sum())
                self.assertEqual(blocked, 0, f"{blocked} of {len(AHEAD)} rays ahead meet the hull, the nearest at {seen.min():.2f} m")

    def test_the_hull_close_by_leaves_most_of_the_view_open(self) -> None:
        for ship in free_flight_ships():
            with self.subTest(ship=ship):
                for name, rays in (("view", FRUSTUM), ("middle", AHEAD)):
                    share = float(np.isfinite(nearest_seen(ship, rays, NEARBY_M)).mean())
                    self.assertLessEqual(share, NEARBY_SHARE, f"the hull within {NEARBY_M} m fills {share:.0%} of the {name}")


if __name__ == "__main__":
    unittest.main()
