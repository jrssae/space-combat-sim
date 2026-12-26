"""The Hyperion draws no two faces that can flicker (``docs/howto-capital-ship.md`` section 10): its parts with the roof cannons at every
tilt, the walls that hide the joints between its render sections, and the files the game draws."""

from __future__ import annotations

import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

import numpy as np

from tools.procgen.assets import ea_hyperion as eh
from tools.procgen.core import coplanar, hidden_faces
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Mesh, rotation_x
from tools.procgen.core.glb import read_glb
from tools.procgen.parts import capital as cp
from tools.procgen.parts import ea_hyperion_guns as guns
from tools.procgen.styles.ea_hyperion import gun_style
from tools.procgen.tests.test_ea_hyperion import TEST_OPTIONS
from tools.refview import hull_gates

CUT_BAND_M = 1.0  # the joints' walls stand this near their cut plane


def _mesh(tris: np.ndarray) -> SimpleNamespace:
    tris = np.asarray(tris, dtype=float).reshape(-1, 3, 3)
    return SimpleNamespace(vertices=tris.reshape(-1, 3), faces=np.arange(3 * len(tris)).reshape(-1, 3))


def _tris(path: Path) -> np.ndarray:
    return np.concatenate([p.positions.astype(float)[p.indices.reshape(-1, 3)] for p in read_glb(path).primitives])


def _hull() -> list[tuple[str, Mesh]]:
    return [(m.name, m.part.mesh) for m in cp.with_twins(eh.modules())]


class HyperionFlickerTests(unittest.TestCase):
    def test_no_two_pieces_of_the_hull_can_flicker(self) -> None:
        self.assertEqual(hull_gates.flicker_scan({"LOD0": _hull()})["LOD0"], [])

    def test_the_roof_cannons_clear_the_hull_at_every_tilt(self) -> None:
        # Only what stands near a cannon can fight it; the scan is on all of its tilts.
        at = np.array([guns.CANNON_X, guns.CANNON_Y, guns.CANNON_Z])
        near = []
        for name, mesh in _hull():
            tris = mesh.vertices[mesh.faces]
            keep = np.all(tris.max(axis=1) > at - (12.0, 60.0, 70.0), axis=1) & np.all(tris.min(axis=1) < at + (12.0, 60.0, 30.0), axis=1)
            if keep.any():
                near.append((name, _mesh(tris[keep])))
        gun = Mesh.concatenate([m for n in guns.cannon_rig(gun_style()).nodes for _, m in n.meshes])
        for tilt in np.linspace(*guns.CANNON_TILT_DEG, 6):
            posed = gun.transformed(rotation_x(np.radians(tilt)), at)
            hits = [h for h in coplanar.flicker_hits([*near, ("cannon", posed)]) if "cannon" in (h.first, h.second)]
            self.assertEqual(hits, [], f"tilted {tilt:.0f} degrees")

    def test_no_wall_at_a_cut_stands_outside_the_hull(self) -> None:
        tris = np.concatenate([m.vertices[m.faces] for _, m in _hull()])
        self.assertEqual(hull_gates.open_walls(tris, eh.HULL_SLICE_Z), dict.fromkeys(eh.HULL_SLICE_Z, 0.0))
        self.assertGreater(hull_gates.open_walls(tris, (806.0,))[806.0], 1000.0, "through the bars ahead of the module they hang in the open")


class HyperionFileFlickerTests(unittest.TestCase):
    """The files as the game draws them, at the tests' small atlas."""

    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / "ea_hyperion"
        eh.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))
        cls.mesh = manifest_io.read_manifest(cls.dir)["mesh"]

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def test_the_sections_the_far_mesh_and_the_chunks_are_clean(self) -> None:
        # The walls at the cuts lie inside closed shells (above), where they may cross each other unseen: they are left out here.
        planes = [s["z1"] for s in self.mesh["sections"] if s["z1"] is not None]
        drawn = []
        for section in self.mesh["sections"]:
            for key in ("file", "interior_file"):
                if key in section:
                    tris = _tris(self.dir / section[key]) + np.asarray(section["origin"])
                    wall = np.any([np.all(np.abs(tris[:, :, 2] - z) < CUT_BAND_M, axis=1) for z in planes], axis=0)
                    drawn.append((f"{section['name']} {key}", _mesh(tris[~wall])))
        levels = {"sections": drawn, "far": [("far", _mesh(_tris(self.dir / "ea_hyperion_far.glb")))]}
        levels |= {f.name: [(f.name, _mesh(_tris(f)))] for f in sorted(self.dir.glob("ea_hyperion_chunk_*.glb"))}
        self.assertEqual(len(levels), 2 + len(eh.SECTIONS) + 2 + 4, "the hangar and the tanks have port twins, and a hangar is three frames apart")
        for level, parts in levels.items():
            self.assertEqual(coplanar.flicker_hits(parts, hidden_faces.GAP_M - 0.002, pieces=True), [], level)


if __name__ == "__main__":
    unittest.main()
