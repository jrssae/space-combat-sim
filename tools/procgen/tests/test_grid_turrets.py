"""The four deployable defense grid turrets (``grid_small_turret``, ``grid_rapid_gun``, ``grid_interceptor_turret``,
``grid_heavy_turret``) and the kit they share (``parts/grid_turret_kit``): each rig's nodes and what turns them, the barrels and
the order they fire in, that a stowed turret is behind its doors and a deployed one clear of them, and the files and manifest
entry of one build at a small atlas."""

from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS, PEAK_MB
from tools.procgen.assets import grid_heavy_turret as heavy
from tools.procgen.assets import grid_interceptor_turret as interceptor
from tools.procgen.assets import grid_rapid_gun as rapid
from tools.procgen.assets import grid_small_turret as small
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Mesh
from tools.procgen.parts import grid_turret_kit as kit

MODULES = (small, rapid, interceptor, heavy)
# The nodes that stay put: the bay and what is built into it.
FIXED = {"housing"}


def _bounds(meshes: list[tuple[str, Mesh]]) -> tuple[np.ndarray, np.ndarray]:
    lo, hi = Mesh.concatenate(m for _, m in meshes).bounds()
    return np.asarray(lo, dtype=float), np.asarray(hi, dtype=float)


def _moving(rig: kit.Rig, deploy: float, **pose: float) -> list[tuple[str, Mesh]]:
    """The posed meshes of every node but the fixed ones."""
    fixed = {name for n in rig.nodes if n.name in FIXED for name, _ in n.meshes}
    return [(name, mesh) for name, mesh in kit.posed(rig, deploy, **pose) if name not in fixed]


class RigTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.rigs = {m.ASSET_ID: m.rig() for m in MODULES}

    def test_every_rig_is_registered_with_its_memory_peak(self) -> None:
        for module in MODULES:
            self.assertIs(ASSETS[module.ASSET_ID], module.build)
            self.assertIn(module.ASSET_ID, PEAK_MB)

    def test_nodes_come_parents_first_with_one_yaw_and_one_pitch(self) -> None:
        for asset, rig in self.rigs.items():
            seen = {kit.MOUNT}
            for node in rig.nodes:
                self.assertIn(node.parent, seen, f"{asset}/{node.name}: its parent comes first")
                self.assertNotIn(node.name, seen, f"{asset}/{node.name}: named once")
                self.assertTrue(node.meshes, f"{asset}/{node.name} has meshes")
                seen.add(node.name)
            self.assertEqual(rig.node(kit.PITCH).parent, kit.YAW, f"{asset}: the barrels lift on the head that turns")
            names = [name for n in rig.nodes for name, _ in n.meshes]
            self.assertEqual(len(names), len(set(names)), f"{asset}: mesh names are unique")

    def test_each_turret_has_doors_and_something_that_brings_it_out(self) -> None:
        for asset, rig in self.rigs.items():
            moved = [n for n in rig.nodes if n.motion]
            self.assertGreaterEqual(len(moved), 2, f"{asset}: a cover and a carriage at least")
            for node in moved:
                start, end = node.motion["t"]
                self.assertTrue(0.0 <= start < end <= 1.0, f"{asset}/{node.name}: moves within the deployment")
            self.assertEqual(min(n.motion["t"][0] for n in moved), 0.0, f"{asset}: something starts at once")
            self.assertGreater(rig.deploy_s, 1.0)

    def test_the_barrels_and_their_firing_order(self) -> None:
        cases = {small.ASSET_ID: (2, 4, 2), rapid.ASSET_ID: (1, 4, 1), interceptor.ASSET_ID: (1, 4, 1), heavy.ASSET_ID: (1, 1, 1)}
        for asset, (heads, muzzles, volley) in cases.items():
            rig = self.rigs[asset]
            self.assertEqual(len(rig.head_places()), heads, f"{asset}: heads")
            self.assertEqual(len(rig.pitch_muzzles), muzzles, f"{asset}: barrels a head")
            self.assertEqual(rig.volley, volley, f"{asset}: barrels that fire together")
            for muzzle in rig.pitch_muzzles:
                self.assertLess(muzzle[2], 0.0, f"{asset}: the muzzles are ahead of the trunnion")

    def test_the_small_turret_fires_its_left_pair_then_its_right(self) -> None:
        # Left as the stills show the turret, from in front: the mount's +x.
        xs = [m[0] for m in self.rigs[small.ASSET_ID].pitch_muzzles]
        self.assertEqual([x > 0.0 for x in xs], [True, True, False, False])
        heads = self.rigs[small.ASSET_ID].head_places()
        self.assertAlmostEqual(heads[0][0], -heads[1][0], msg="the two heads mirror each other")

    def test_the_interceptor_fires_one_barrel_at_a_time_from_the_left_side_top_first(self) -> None:
        rig = self.rigs[interceptor.ASSET_ID]
        self.assertEqual(rig.volley, 1)
        corners = [(m[0] > 0.0, m[1] > 0.0) for m in rig.pitch_muzzles]
        self.assertEqual(corners, [(True, True), (True, False), (False, True), (False, False)])
        self.assertEqual(len(self.rigs[interceptor.ASSET_ID].lenses), 4, "a lens that glows on each barrel")

    def test_the_rapid_gun_fires_round_its_four_barrels(self) -> None:
        # Top left, top right, bottom right, bottom left, seen from in front of the gun (the mount's +x is on the left).
        corners = [(m[0] > 0.0, m[1] > 0.0) for m in self.rigs[rapid.ASSET_ID].pitch_muzzles]
        self.assertEqual(corners, [(True, True), (False, True), (False, False), (True, False)])

    def test_the_heavy_gun_has_one_wide_muzzle_on_a_long_barrel(self) -> None:
        rig, spec = self.rigs[heavy.ASSET_ID], heavy.DEFAULT_SPEC
        self.assertEqual(rig.extra["muzzle_size_m"], [kit.SIZE * spec.muzzle_w, kit.SIZE * spec.muzzle_h])
        self.assertGreaterEqual(rig.barrel_m(), 15.0 * kit.SIZE, "the muzzle stands well ahead of the trunnion")
        self.assertEqual(len(rig.lenses), 1, "one place the charge glows")

    def test_the_heavy_guns_bore_is_deep_gunmetal_and_dark_at_rest(self) -> None:
        rig, spec = self.rigs[heavy.ASSET_ID], heavy.DEFAULT_SPEC
        size = kit.SIZE  # the spec is the drawing's; the rig is built larger
        lift = size * (spec.yoke_y + spec.trunnion_up)
        bore = dict(rig.node(kit.PITCH).meshes)["bore"]
        lo, hi = bore.bounds()
        self.assertAlmostEqual(float(lo[2]), size * spec.muzzle_z, places=4, msg="the bore opens at the muzzle")
        self.assertGreaterEqual(float(hi[2]) - size * spec.muzzle_z, 10.0 * size, "and runs deep into the barrel")
        self.assertLess(float(hi[2]), size * spec.body_front_z, "inside the barrel, short of the body")
        self.assertAlmostEqual(0.5 * float(lo[1] + hi[1]), lift, places=4)
        used = {bore.materials[i].name for i in set(int(v) for v in bore.face_material)}
        self.assertEqual(used, {heavy.GUNMETAL.name, heavy.GUNMETAL_DEEP.name})
        # Nothing on the cannon is lit at rest: the green comes with the charge, from the game.
        for name, mesh in rig.node(kit.PITCH).meshes:
            for material in mesh.materials:
                self.assertEqual(material.emissive_strength, 0.0, f"{name}/{material.name}")

    def test_single_heads_sit_where_the_yaw_node_is(self) -> None:
        for asset in (rapid.ASSET_ID, interceptor.ASSET_ID, heavy.ASSET_ID):
            rig = self.rigs[asset]
            self.assertEqual(rig.heads, ())
            np.testing.assert_allclose(rig.head_places()[0], rig.origin_in_parent(rig.node(kit.YAW)))

    def test_deployed_and_level_a_single_head_is_posed_as_built(self) -> None:
        for asset in (rapid.ASSET_ID, interceptor.ASSET_ID, heavy.ASSET_ID):
            rig = self.rigs[asset]
            built = {name: mesh for n in rig.nodes if n.name in {kit.YAW, kit.PITCH} for name, mesh in n.meshes}
            for name, mesh in kit.posed(rig, 1.0, elevation_deg=0.0):
                if name in built:
                    np.testing.assert_allclose(mesh.bounds(), built[name].bounds(), atol=1e-6, err_msg=f"{asset}/{name}")


class SizeTests(unittest.TestCase):
    """Each turret is its drawing built ``kit.SIZE`` times over: shape, places, travel and paint alike."""

    def test_a_sized_rig_is_the_same_turret_larger(self) -> None:
        drawn = small.rig()
        twice = kit.sized(drawn, 2.0)
        self.assertEqual(twice.size, 2.0 * drawn.size)
        self.assertEqual((twice.volley, twice.deploy_s, twice.traverse_deg), (drawn.volley, drawn.deploy_s, drawn.traverse_deg))
        np.testing.assert_allclose(twice.pitch_muzzles, 2.0 * np.asarray(drawn.pitch_muzzles))
        np.testing.assert_allclose(twice.head_places(), 2.0 * np.asarray(drawn.head_places()))
        self.assertAlmostEqual(twice.muzzle_radius_m, 2.0 * drawn.muzzle_radius_m)
        self.assertAlmostEqual(twice.panel_m, 2.0 * drawn.panel_m)
        for deploy in (0.0, 0.5, 1.0):
            for (name, a), (_, b) in zip(kit.posed(drawn, deploy), kit.posed(twice, deploy), strict=True):
                np.testing.assert_allclose(b.bounds(), 2.0 * np.asarray(a.bounds()), atol=1e-4, err_msg=f"{name} at {deploy}")

    def test_the_paint_grows_with_the_part(self) -> None:
        marks = [m for n in rapid.rig().nodes for m in n.markings]
        grown = [kit._sized_marking(m, 3.0) for m in marks]
        self.assertEqual({m.kind for m in marks}, {"paint", "text", "rect", "band"})
        for before, after in zip(marks, grown, strict=True):
            if before.kind == "paint":
                points = np.array([[1.0, 2.0, 3.0], [-4.0, 0.5, 9.0], [0.0, 13.0, 1.0]])
                normals = np.array([[0.0, 1.0, 0.0], [0.0, 0.0, -1.0], [0.0, 1.0, 0.0]])
                np.testing.assert_array_equal(after.params["cover"](3.0 * points, normals), before.params["cover"](points, normals))
                continue
            np.testing.assert_allclose(after.params["centre"], 3.0 * np.asarray(before.params["centre"]))
            key = {"text": "height_m", "rect": "size_m", "band": "width_m"}[before.kind]
            np.testing.assert_allclose(after.params[key], 3.0 * np.asarray(before.params[key]))

    def test_every_grid_turret_is_built_at_the_kits_size(self) -> None:
        for module in MODULES:
            self.assertEqual(module.rig().size, kit.SIZE, module.ASSET_ID)


class StowedTests(unittest.TestCase):
    """Stowed, everything that moves is behind the doors; out, the muzzles are clear of the bay."""

    def test_the_rapid_gun_and_its_rails_wait_behind_the_hatch(self) -> None:
        spec, rig = rapid.DEFAULT_SPEC, rapid.rig()
        face_z = float(rig.extra["bay"]["face_z"])
        self.assertAlmostEqual(face_z, kit.SIZE * spec.face_z)
        stowed = [(n, m) for n, m in _moving(rig, 0.0) if n not in {name for leaf in ("hatch_left", "hatch_right") for name, _ in rig.node(leaf).meshes}]
        lo, _ = _bounds(stowed)
        self.assertGreaterEqual(lo[2], face_z - 1e-6, f"nothing ahead of the hull's face: {lo[2]:.2f} against {face_z}")
        out_lo, _ = _bounds(_moving(rig, 1.0, elevation_deg=0.0))
        self.assertLess(out_lo[2], face_z - kit.SIZE * spec.barrel_m, "deployed, the barrels stand out past the face")
        sled_lo, _ = _bounds([(n, m) for n, m in kit.posed(rig, 1.0) if n in {name for name, _ in rig.node("sled").meshes}])
        self.assertLess(sled_lo[2], face_z, "and the rails come out with the gun")

    def test_the_small_turrets_heads_wait_behind_the_shutter(self) -> None:
        rig = small.rig()
        housing_lo, _ = _bounds(list(rig.node("housing").meshes))
        heads = {name for n in rig.nodes if n.name in {kit.YAW, kit.PITCH} for name, _ in n.meshes}
        lo, _ = _bounds([(n, m) for n, m in kit.posed(rig, 0.0) if n in heads])
        self.assertGreater(lo[2], housing_lo[2], "stowed, the barrels are inside the casemate")
        out_lo, _ = _bounds([(n, m) for n, m in kit.posed(rig, 1.0, elevation_deg=0.0) if n in heads])
        self.assertLess(out_lo[2], housing_lo[2], "run out, they stand past its mouth")

    def test_the_deck_turrets_wait_below_the_deck_and_rise_above_it(self) -> None:
        for module in (interceptor, heavy):
            rig = module.rig()
            doors = {name for n in rig.nodes if n.parent == kit.MOUNT and n.motion and n.name != "elevator" for name, _ in n.meshes}
            stowed = [(n, m) for n, m in _moving(rig, 0.0) if n not in doors]
            _, hi = _bounds(stowed)
            self.assertLessEqual(hi[1], 1e-6, f"{module.ASSET_ID}: stowed, nothing stands over the deck ({hi[1]:.2f} m)")
            guns = {name for name, _ in rig.node(kit.PITCH).meshes}
            lo, _ = _bounds([(n, m) for n, m in kit.posed(rig, 1.0, elevation_deg=0.0) if n in guns])
            self.assertGreater(lo[1], 0.0, f"{module.ASSET_ID}: raised, the gun is clear of the deck")

    def test_the_barrels_park_and_swing_out_late(self) -> None:
        for module in MODULES:
            rig = module.rig()
            self.assertTrue(0.0 < rig.unpark_at <= 1.0)
            self.assertTrue(0.0 <= rig.park_elevation_deg <= 90.0)


class BuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / interceptor.ASSET_ID
        cls.rig = interceptor.rig()
        cls.out = interceptor.build(BuildContext(cls.dir, seed=42, options={"model_atlas_px": 256}))
        cls.manifest = manifest_io.read_manifest(cls.dir)

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def test_the_whole_mesh_and_a_cut_per_node_are_written(self) -> None:
        names = {p.name for p in self.dir.iterdir()}
        self.assertIn(f"{interceptor.ASSET_ID}.glb", names)
        self.assertIn(f"{interceptor.ASSET_ID}.obj", names)
        for node in self.rig.nodes:
            self.assertIn(f"{interceptor.ASSET_ID}_chunk_{node.name}.glb", names)
        self.assertEqual(sorted(p.name for p in self.out.files), sorted(names))

    def test_the_turret_entry(self) -> None:
        entry = self.manifest["turret"]
        self.assertEqual([n["name"] for n in entry["rig"]], [n.name for n in self.rig.nodes])
        for item, node in zip(entry["rig"], self.rig.nodes):
            self.assertEqual(item["file"], f"{interceptor.ASSET_ID}_chunk_{node.name}.glb")
            self.assertEqual(item["parent"], node.parent)
            np.testing.assert_allclose(item["origin"], self.rig.origin_in_parent(node), atol=1e-4)
            self.assertEqual("motion" in item, node.motion is not None)
        np.testing.assert_allclose(entry["heads"], self.rig.head_places(), atol=1e-4)
        np.testing.assert_allclose(entry["pitch_muzzles"], self.rig.pitch_muzzles, atol=1e-4)
        np.testing.assert_allclose(entry["trunnion"], self.rig.trunnion, atol=1e-4)
        self.assertEqual(entry["volley"], 1)
        self.assertEqual(len(entry["lenses"]), 4)
        self.assertAlmostEqual(entry["deploy_s"], self.rig.deploy_s)
        self.assertAlmostEqual(entry["barrel_m"], self.rig.barrel_m(), places=3)


if __name__ == "__main__":
    unittest.main()
