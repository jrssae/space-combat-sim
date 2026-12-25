"""The Starfury's physics is pinned (M10-T68, maintainer 2026-11-29): its body frame, centre of mass, inertia and break-up chunks
are spec values, so an edit to its mesh (M10-T79's cockpit faces and struts) never moves the collision shapes, hardpoints,
muzzles or mass every recorded battle was flown on. The pins must still describe the hull: each stays within a few centimetres
of what the mesh itself measures (by its skin's area: the framed canopy's plated and lined cabin sides draw that forward)."""

from __future__ import annotations

import dataclasses
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import starfury_aurora as ship
from tools.procgen.core.chunks import chunk_offsets, write_chunks
from tools.procgen.core.context import BuildContext

# The hardpoints that make the ship's physics; the rest (its drawn size, the running lights, the screens) may follow the mesh.
PHYSICS_KEYS = ("mass_kg", "inertia_estimate_kg_m2", "center_of_mass", "cockpit_camera", "muzzles", "pods", "rcs", "collision",
                "chunks")


def _hardpoints(placed: list[ship.Placed], out_dir: Path) -> dict:
    """The hardpoints document as `ship.build` writes it, without the textures."""
    out_dir.mkdir(parents=True, exist_ok=True)
    _, entries = write_chunks(out_dir, ship.ASSET_ID, ship.build_chunks(placed), with_meshes=True,
                              centroids=ship.PINNED_CHUNK_OFFSETS)
    return ship.hardpoints(placed, ship.DEFAULT_SPEC, entries)


class StarfuryPhysicsPinTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.root = Path(cls._tmp.name)
        spacing = ship.DEFAULT_SPACING_M
        raw = ship.build_parts(ship.DEFAULT_SPEC, ship.STYLE, BuildContext(cls.root / "a", seed=42), spacing,
                               ship.COCKPIT_SPACING_FACTOR * spacing)
        cls.placed, cls.offset = ship.body_centre(raw)
        cls.hp = _hardpoints(cls.placed, cls.root / "a")

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def test_a_changed_mesh_moves_none_of_the_physics(self) -> None:
        # Every hull part's mesh nudged and its samples with it, as a cosmetic edit would; its anchors and shapes stay.
        nudge = np.array([0.0, 0.004, -0.003])
        moved = [
            ship.Placed(dataclasses.replace(p.part, mesh=p.part.mesh.translated(nudge)),
                        None if p.samples is None else p.samples.translated(nudge), p.hull)
            for p in self.placed
        ]
        self.assertNotEqual(ship.centre(moved)[1].tolist(), ship.centre(self.placed)[1].tolist(),
                            "the nudge moves what the mesh measures")
        other = _hardpoints(moved, self.root / "b")
        for key in PHYSICS_KEYS:
            self.assertEqual(other[key], self.hp[key], key)

    def test_a_finer_cockpit_moves_none_of_the_physics(self) -> None:
        spacing = ship.DEFAULT_SPACING_M
        raw = ship.build_parts(ship.DEFAULT_SPEC, ship.STYLE, BuildContext(self.root / "c", seed=42), spacing,
                               0.8 * ship.COCKPIT_SPACING_FACTOR * spacing)
        placed, offset = ship.body_centre(raw)
        self.assertEqual(offset.tolist(), self.offset.tolist(), "the body frame is pinned")
        other = _hardpoints(placed, self.root / "c")
        for key in PHYSICS_KEYS:
            self.assertEqual(other[key], self.hp[key], key)

    def test_the_pins_still_describe_the_hull(self) -> None:
        # The frame, mass and chunks the mesh measures now, in the authored frame, against the pins.
        uncentred = [p.translated(self.offset) for p in self.placed]
        np.testing.assert_allclose(ship.centre(uncentred)[1], ship.PINNED_OFFSET, atol=0.03, err_msg="the frame's origin")
        com_z, inertia = ship.measured_inertia(self.placed)
        self.assertAlmostEqual(com_z, ship.PINNED_COM_Z, delta=0.08, msg="the centre of mass")
        np.testing.assert_allclose(inertia, ship.PINNED_INERTIA, rtol=0.05, err_msg="the inertia")
        for name, centroid in chunk_offsets(ship.build_chunks(self.placed)).items():
            np.testing.assert_allclose(centroid, ship.PINNED_CHUNK_OFFSETS[name], atol=0.04, err_msg=f"chunk {name}")
        for name, joint in ship.chunk_joints(self.placed).items():
            np.testing.assert_allclose(joint, ship.PINNED_JOINTS[name], atol=0.002, err_msg=f"joint {name}")

    def test_the_hardpoints_carry_the_pins(self) -> None:
        self.assertEqual(self.hp["center_of_mass"][2], round(ship.PINNED_COM_Z, ship.JSON_DIGITS))
        self.assertEqual(self.hp["inertia_estimate_kg_m2"], [round(v, ship.JSON_DIGITS) for v in ship.PINNED_INERTIA])
        for entry in self.hp["chunks"]:
            self.assertEqual(entry["joint"], ship.PINNED_JOINTS[entry["name"]], entry["name"])
            self.assertEqual(entry["offset"], [round(v, 5) + 0.0 for v in ship.PINNED_CHUNK_OFFSETS[entry["name"]]])


if __name__ == "__main__":
    unittest.main()
