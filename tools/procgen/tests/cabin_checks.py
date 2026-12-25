"""What the tests of the ships' cabins and bridges share: how far the pilot sees each way, what a build wrote, and the checks every interior passes."""

from __future__ import annotations

import unittest
from collections.abc import Sequence
from pathlib import Path

import numpy as np

from tools.procgen.core.geometry import Mesh


def reach(mesh: Mesh, ways: Sequence[tuple[float, float]], one_sided: bool = False) -> np.ndarray:
    """How far each look from the origin (degrees to starboard, degrees up) gets before it meets a face (inf: it never does); ``one_sided``
    passes the faces turned away."""
    tris = mesh.vertices[mesh.faces]
    yaw, pitch = np.radians(np.asarray(ways, dtype=float)).T
    rays = np.stack([np.sin(yaw) * np.cos(pitch), np.sin(pitch), -np.cos(yaw) * np.cos(pitch)])
    a, b, c = (tris[:, k] for k in range(3))
    normal = np.cross(b - a, c - a)
    side = np.stack([np.cross(p, q) @ rays for p, q in ((a, b), (b, c), (c, a))])
    slope = normal @ rays
    met = ((side > 1e-9).all(axis=0) | (side < -1e-9).all(axis=0)) & (slope < -1e-12 if one_sided else np.abs(slope) > 1e-12)
    with np.errstate(divide="ignore", invalid="ignore"):
        far = np.einsum("ij,ij->i", a, normal)[:, None] / slope
    return np.where(met & (far > 0.0), far, np.inf).min(axis=0)


def both_sides(ways: Sequence[tuple[float, float]]) -> list[tuple[float, float]]:
    return [(side * yaw, pitch) for yaw, pitch in ways for side in (1.0, -1.0)]


def assert_built_cabin(test: unittest.TestCase, folder: Path, hardpoints: dict) -> None:
    """The cabin a ship's build wrote: its screens, and a share of light on every vertex, dark in the recesses and bright on what is lit."""
    test.assertEqual(set(hardpoints["screens"]), {"octagon", "left", "right"})
    rows = [line.split() for line in (folder / "cockpit_interior.obj").read_text(encoding="utf-8").splitlines() if line.startswith("v ")]
    test.assertEqual({len(row) for row in rows}, {7}, "every vertex has its share of light")
    values = np.array([[float(v) for v in row[1:]] for row in rows])
    light = values[:, 3:]
    test.assertGreaterEqual(float(light.min()), 0.0)
    test.assertLessEqual(float(light.max()), 1.0)
    test.assertLess(float(np.percentile(light, 5)), 0.4, "dark recesses")
    test.assertGreater(float(np.percentile(light, 95)), 0.6, "lit surfaces")
    away = np.linalg.norm(values[:, :3] - np.array(hardpoints["cockpit_camera"]["position"]), axis=1)
    test.assertGreater(float(away.min()), 0.12, "nothing in the pilot's face")


class CabinChecks:
    """The checks every interior passes; a subclass gives the interior round the origin, the ways its windows open and its walls close, how its
    materials' names start and which of them glow."""

    INSIDE: Mesh
    OPEN: Sequence[tuple[float, float]]
    CLOSED: Sequence[tuple[float, float]]
    PREFIX: str
    GLOWS: Sequence[str]

    def test_the_windows_are_open_and_the_room_is_closed(self) -> None:
        ways = both_sides(self.OPEN)
        self.assertEqual([way for way, far in zip(ways, reach(self.INSIDE, ways), strict=True) if np.isfinite(far)], [], "a clear view")
        every = both_sides(self.CLOSED)
        self.assertEqual([way for way, far in zip(every, reach(self.INSIDE, every), strict=True) if far > 6.0], [], "the cabin's walls")

    def test_nothing_stands_in_the_pilots_face(self) -> None:
        every = [(yaw + 0.3, pitch) for yaw in range(0, 360, 20) for pitch in (-60, -30, 0, 30, 60)]
        self.assertGreater(float(reach(self.INSIDE, every).min()), 0.2)

    def test_the_materials_are_those_the_game_draws_with_their_baked_light(self) -> None:
        names = {self.INSIDE.materials[k].name for k in np.unique(self.INSIDE.face_material)}
        self.assertTrue(all(n.startswith((self.PREFIX, "ef_cockpit_ind_")) for n in names), sorted(names))
        self.assertTrue(set(self.GLOWS) <= {n.rpartition("_")[2] for n in names}, sorted(names))


__all__ = ["CabinChecks", "assert_built_cabin", "both_sides", "reach"]
