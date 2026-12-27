"""``centauri_blockade_platform`` (100 m over its gun pods) and the ring that carries its guns (docs/assets-capital/ships/centauri_blockade_platform.md):
closed solids that make one hull, the pods clear of the body at every bearing and tilt, the four guns as one mount on its seat, the sections, the
class budget and the two far meshes, and no flicker, bleed or place seen from behind."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import centauri_blockade_platform as platform
from tools.procgen.core import capital as cap
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Material, Mesh
from tools.procgen.parts import centauri_platform_guns as guns
from tools.procgen.parts import centauri_platform_hull as hull
from tools.procgen.parts import grid_turret_kit as kit
from tools.procgen.parts.centauri_platform_solids import RING_M, Solids
from tools.procgen.parts.narn_station_solids import signed_volume
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds, glb_triangles
from tools.refview import hull_gates

TEST_OPTIONS = {"atlas_px": 1024, "detail_px": 128, "spacing": 1.5}
CLEAR_M = 0.15  # the pods pass the body no nearer than this, m


def soup(tris: np.ndarray) -> Mesh:
    """Triangles as a mesh the scans read."""
    return Mesh(tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), np.zeros(len(tris), dtype=int), (Material("gray", (0.5, 0.5, 0.5)),))


def _parts() -> list[tuple[str, Mesh]]:
    return [(m.name, m.part.mesh) for m in platform.modules()]


def _axis_turn(axis: int, degrees: float) -> np.ndarray:
    c, s = np.cos(np.radians(degrees)), np.sin(np.radians(degrees))
    return np.array([[1, 0, 0], [0, c, -s], [0, s, c]]) if axis == 0 else np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])


class ShapeTests(unittest.TestCase):
    """The drawing itself, before any build."""

    def test_every_solid_is_closed_and_turned_outward(self) -> None:
        for name, solids in {**hull.drawn(), "ring": guns.ring(), "pods": guns.pods()}.items():
            for k, tris in enumerate(solids.solids):
                self.assertGreater(signed_volume(tris), 0.0, f"{name} {k}")
                edges = np.round(np.concatenate([tris[:, [0, 1]], tris[:, [1, 2]], tris[:, [2, 0]]]), 4) + 0.0
                forth, back = ({tuple(e.reshape(-1)) for e in way} for way in (edges, edges[:, ::-1]))
                self.assertEqual(forth, back, f"{name} {k}: every edge is shared by two faces")

    def test_it_is_one_hull_with_nothing_loose(self) -> None:
        self.assertEqual(hull_gates.one_hull([b for s in hull.drawn().values() for b in s.solids]), [])

    def test_it_measures_100_m_over_its_pods(self) -> None:
        x = np.abs(guns.pods().shells()[..., 0]).max()
        self.assertAlmostEqual(2.0 * float(x), platform.SPAN_M, delta=1.5)

    def test_the_pods_and_arms_clear_the_body_at_every_bearing_and_tilt(self) -> None:
        shapes = [s for m in platform.modules() for s in m.shapes]
        pods = np.unique(np.round(guns.pods().shells().reshape(-1, 3), 2), axis=0)
        near = np.concatenate([np.unique(np.round(s.shells().reshape(-1, 3), 2), axis=0) for n, s in hull.drawn().items() if n not in ("seat",)])
        for tilt in (-60.0, -40.0, -20.0, 0.0, 30.0, 60.0):
            tilted = pods @ _axis_turn(0, tilt).T + guns.PIN
            for bearing in range(0, 180, 6):
                points = tilted @ _axis_turn(1, bearing).T
                for shape in shapes:
                    self.assertGreater(float(shape.distance(points).min()), CLEAR_M, f"tilt {tilt:.0f}, bearing {bearing}: {shape.name}")
        # What has no collision (spikes, the ball on its boom) stays outside the pods' path: a band round the axles' circle.
        r, y = np.hypot(near[:, 0], near[:, 2]), near[:, 1] - guns.PIN[1]
        inner, high = (guns.OUT - 0.22) * RING_M, (guns.HALF + 0.12) * RING_M
        self.assertFalse(bool(((r > inner + 0.09 * RING_M) & (np.abs(y) < high)).any()))

    def test_the_four_muzzles_stand_square_about_the_axles(self) -> None:
        at = np.array(guns.muzzles())
        self.assertEqual(at.shape, (4, 3))
        np.testing.assert_allclose(at.mean(axis=0)[:2], 0.0, atol=1e-9)
        rig = guns.rig(platform.gun_style())
        self.assertEqual((rig.volley, rig.node(kit.PITCH).parent), (4, kit.YAW))

    def test_no_part_is_buried_or_bleeds_through(self) -> None:
        self.assertEqual(hull_gates.bleed_scan(_parts()), [])

    def test_the_drawing_does_not_flicker(self) -> None:
        self.assertEqual(hull_gates.flicker_scan({"LOD0": _parts()}), {"LOD0": []})

    def test_a_hoop_is_closed(self) -> None:
        one = Solids()
        one.hoop([(0.9, 0.0), (1.0, 0.0), (1.0, 0.1), (0.9, 0.1)], "rim", 36)
        area = 0.5 * 36 * np.sin(np.radians(10.0)) * (1.0 - 0.81) * 0.1 * RING_M**3
        self.assertAlmostEqual(signed_volume(one.shells()), area, delta=1e-3 * area)


class BuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / platform.ASSET_ID
        platform.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.mesh = cls.manifest["pieces"][cap.HULL_PIECE]["mesh"]
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))
        cls.tris = glb_triangles(cls.dir / cls.mesh["file"])

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def test_sections_and_collision(self) -> None:
        manifest_io.validate_manifest(self.manifest)
        self.assertEqual({s["name"]: s["kind"] for s in self.manifest["sections"]}, {"cap": "bridge", "stern": "fuel", "body": "reactor"})
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.manifest["sections"]), 1.0, places=9)
        self.assertGreater(self.manifest["collision"]["coverage"]["covered"], 0.95)

    def test_its_guns_are_the_loadouts_and_stand_on_their_seat(self) -> None:
        self.assertEqual(loadout.problems(self.hp, loadout.read(), platform.ASSET_ID), [])
        self.assertEqual([(w["name"], w["weapon"], w["barrels"], w["rig"]) for w in self.hp["weapons"]], [(guns.MOUNT, guns.WEAPON, 4, guns.RIG_ID)])
        self.assertEqual(self.hp["weapons"][0]["arc"]["tilt_deg"], [-60.0, 60.0])
        self.assertEqual(hull_gates.mounts_off_seats(self.hp), [])
        self.assertEqual(self.hp.get("bays", []), [], "no crew, so no pods and no craft")

    def test_inside_the_cruiser_budget_with_far_meshes_that_hold(self) -> None:
        budget = self.manifest["budget"]
        self.assertLess(budget["triangles"], 14_000)
        maps = [platform.ATLAS_PX], 1024, 0, [platform.ATLAS_PX]
        self.assertEqual(over_budget(platform.SHIP_CLASS, budget["triangles"], texture_mb(*maps), low_set_mb(*maps)), [])
        self.assertEqual([lod["triangles"] <= most for lod, most in zip(self.mesh["lods"], (3000, 1200), strict=True)], [True, True])
        assert_far_mesh_holds(self, self.dir, self.mesh, self.hp["length_m"])

    def test_the_files_the_game_draws_do_not_flicker_and_are_shut(self) -> None:
        near = [("file", soup(self.tris))]
        far = [(lod["file"], soup(glb_triangles(self.dir / lod["file"]))) for lod in self.mesh["lods"]]
        self.assertEqual(hull_gates.flicker_scan({"LOD0": near, "far": far[:1], "far2": far[1:]}), {"LOD0": [], "far": [], "far2": []})
        self.assertEqual(hull_gates.see_through([self.tris]), [])


if __name__ == "__main__":
    unittest.main()
