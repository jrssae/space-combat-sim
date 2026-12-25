"""The cabins of the Centauri shuttle and the Brezebel's bridge: they wear their baked light, keep the uniform screens in place, look out
through the ship's own windows, and the hull leaves those windows open to the pilot."""

from __future__ import annotations

import unittest
from collections.abc import Sequence
from pathlib import Path

import numpy as np

from tools.procgen.assets import centauri_shuttle as shuttle
from tools.procgen.core.geometry import Mesh
from tools.procgen.parts import brezebel, brezebel_front
from tools.procgen.parts import centauri_brezebel_cockpit as bridge
from tools.procgen.parts import centauri_shuttle as cp
from tools.procgen.parts import centauri_shuttle_cockpit as cabin
from tools.procgen.parts.centauri_sentri_cockpit import GLOWING
from tools.procgen.parts.cockpit import cockpit_screens
from tools.procgen.parts.ea_shuttle import drawn
from tools.procgen.styles.centauri_sentri import SENTRI

ORIGIN = np.zeros(3)


def reach(tris: np.ndarray, ways: Sequence[tuple[float, float]], one_sided: bool = False) -> np.ndarray:
    """How far each look from the origin (degrees to starboard, degrees up) gets before it meets a face (inf: it never does);
    ``one_sided`` passes the faces turned away."""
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


def assert_built_cabin(test: unittest.TestCase, folder: Path, hardpoints: dict) -> None:
    """The cabin a ship's build wrote: its screens, and a share of light on every vertex, dark in the recesses and bright on the panes."""
    test.assertEqual(set(hardpoints["screens"]), {"octagon", "left", "right"})
    rows = [line.split() for line in (folder / "cockpit_interior.obj").read_text(encoding="utf-8").splitlines() if line.startswith("v ")]
    test.assertEqual({len(row) for row in rows}, {7}, "every vertex has its share of light")
    values = np.array([[float(v) for v in row[1:]] for row in rows])
    light = values[:, 3:]
    test.assertGreaterEqual(float(light.min()), 0.0)
    test.assertLessEqual(float(light.max()), 1.0)
    test.assertLess(float(np.percentile(light, 5)), 0.4, "dark recesses")
    test.assertGreater(float(np.percentile(light, 95)), 0.6, "lit panes")
    away = np.linalg.norm(values[:, :3] - np.array(hardpoints["cockpit_camera"]["position"]), axis=1)
    test.assertGreater(float(away.min()), 0.12, "nothing in the pilot's face")


class CabinChecks:
    """The checks both cabins share; a subclass gives the interior round the origin and the ways its windows open and its walls close."""

    INSIDE: Mesh
    OPEN: Sequence[tuple[float, float]]
    CLOSED: Sequence[tuple[float, float]]

    @property
    def tris(self) -> np.ndarray:
        return self.INSIDE.vertices[self.INSIDE.faces]

    def test_the_windows_are_open_and_the_room_is_closed(self) -> None:
        both = lambda ways: [(side * yaw, pitch) for yaw, pitch in ways for side in (1.0, -1.0)]  # noqa: E731
        blocked = [way for way, far in zip(both(self.OPEN), reach(self.tris, both(self.OPEN)), strict=True) if np.isfinite(far)]
        self.assertEqual(blocked, [], "a clear view")
        through = [way for way, far in zip(both(self.CLOSED), reach(self.tris, both(self.CLOSED)), strict=True) if far > 6.0]
        self.assertEqual(through, [], "the cabin's walls")

    def test_nothing_stands_in_the_pilots_face(self) -> None:
        every = [(yaw + 0.3, pitch) for yaw in range(0, 360, 20) for pitch in (-60, -30, 0, 30, 60)]
        self.assertGreater(float(reach(self.tris, every).min()), 0.2)

    def test_the_materials_are_those_the_game_draws_with_their_baked_light(self) -> None:
        names = {self.INSIDE.materials[k].name for k in np.unique(self.INSIDE.face_material)}
        self.assertTrue(all(n.startswith(("st_cockpit_", "ef_cockpit_ind_")) for n in names), sorted(names))
        self.assertTrue(set(GLOWING) <= {n.rpartition("_")[2] for n in names})


class ShuttleCabinTests(CabinChecks, unittest.TestCase):
    OPEN = ((0.3, 0.0), (0.3, -8.0), (10.0, 10.0), (0.3, 40.0), (55.0, 0.0))
    CLOSED = ((0.3, -30.0), (90.0, 0.0), (120.0, 0.0), (180.0, 0.0), (0.3, 85.0), (40.0, -50.0))

    @classmethod
    def setUpClass(cls) -> None:
        panes, foot, head = cp.window_plane()
        at = np.array(cp.EYE[1:])
        cls.INSIDE = cabin.interior(ORIGIN, panes, foot - at, head - at, SENTRI)

    def test_the_hull_leaves_the_window_open(self) -> None:
        fore = [drawn(p.part.mesh) for p in shuttle.assemble(shuttle.SHUTTLE_LOOK.style) if p.name in shuttle.IN_CABIN]
        hull = Mesh.concatenate(fore).translated(-np.array(cp.EYE))
        self.assertGreater(float(reach(hull.vertices[hull.faces], ((0.3, 0.0), (0.3, 20.0), (15.0, 5.0)), one_sided=True).min()), 3.0)

    def test_only_the_pieces_round_the_cabin_are_left_out_of_the_cockpit_view(self) -> None:
        for p in shuttle.assemble(shuttle.SHUTTLE_LOOK.style):
            clear = {"canopy" in m.name for m in p.part.mesh.materials}
            self.assertEqual(clear, {p.part.name.removesuffix("_r") in shuttle.IN_CABIN}, p.part.name)


class BridgeTests(CabinChecks, unittest.TestCase):
    OPEN = ((0.3, 0.0), (0.3, -10.0), (12.0, 5.0), (0.3, 40.0), (50.0, 0.0), (50.0, 15.0), (68.5, 5.0))
    CLOSED = ((31.0, 5.0), (0.3, -30.0), (90.0, 0.0), (120.0, 0.0), (180.0, 0.0), (0.3, 85.0))

    @classmethod
    def setUpClass(cls) -> None:
        cls.INSIDE = bridge.interior(ORIGIN, SENTRI)

    def test_every_window_stands_in_its_own_recess(self) -> None:
        for k in range(3):
            for x, y in bridge.window_outline(k):
                self.assertLessEqual(abs(x - k * brezebel_front.WINDOW_PITCH), brezebel_front.WINDOW_HALF + 1e-9)
                self.assertGreaterEqual(y + bridge.EYE_Y, brezebel_front.WINDOW_Y[0] - 1e-9)
                self.assertLessEqual(y + bridge.EYE_Y, brezebel_front.WINDOW_Y[1] + 1e-9)
        face, out = brezebel.dorsal_face()
        row = face - np.array(bridge.EYE)
        self.assertAlmostEqual(row[2], brezebel_front.RAKE * row[1] - bridge.AHEAD_M, places=3, msg="the wall lies on the recesses' floors")
        self.assertAlmostEqual(out[1] / -out[2], brezebel_front.RAKE, places=3)


class ScreenTests(unittest.TestCase):
    def test_both_dashes_hold_the_uniform_screens(self) -> None:
        for spec, screens in ((cabin.SPEC, cabin.screens(ORIGIN)), (bridge.SPEC, bridge.screens(ORIGIN))):
            self.assertEqual(set(screens), {"octagon", "left", "right"})
            for name, screen in cockpit_screens(spec, ORIGIN).items():
                np.testing.assert_allclose(screens[name]["center"], screen["center"])


if __name__ == "__main__":
    unittest.main()
