"""``narn_defense_platform`` (100 m over its crescent) and the gun house that turns on it (docs/assets-capital/ships/narn_defense_platform.md):
closed solids that make one hull, the gun house clear of the body at every bearing and tilt and the crescent clear of the gun house, the two
lasers and the rounds that ride on it, the sections, the class budget and the two far meshes, and no flicker, bleed or place seen from behind."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import narn_defense_platform as platform
from tools.procgen.core import capital as cap
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Material, Mesh
from tools.procgen.parts import capital_gun_rigs as rigs
from tools.procgen.parts import grid_turret_kit as kit
from tools.procgen.parts import narn_platform_guns as guns
from tools.procgen.parts import narn_platform_hull as hull
from tools.procgen.parts.narn_station_solids import signed_volume
from tools.procgen.styles.narn_platform import gun_style
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds, glb_triangles
from tools.refview import hull_gates

TEST_OPTIONS = {"atlas_px": 1024, "detail_px": 128, "spacing": 1.5}
CLEAR_M = 0.15  # the gun house passes the body, and the crescent the gun house, no nearer than this, m


def soup(tris: np.ndarray) -> Mesh:
    """Triangles as a mesh the scans read."""
    return Mesh(tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), np.zeros(len(tris), dtype=int), (Material("gray", (0.5, 0.5, 0.5)),))


def _parts() -> list[tuple[str, Mesh]]:
    return [(m.name, m.part.mesh) for m in platform.modules()]


def _axis_turn(axis: int, degrees: float) -> np.ndarray:
    c, s = np.cos(np.radians(degrees)), np.sin(np.radians(degrees))
    return np.array([[1, 0, 0], [0, c, -s], [0, s, c]]) if axis == 0 else np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])


def _spread(shapes: list) -> np.ndarray:  # type: ignore[type-arg]
    """Points all over the faces of drawn solids, a meter or so apart."""
    tris = np.concatenate(shapes)
    weights = [(a, b, 1.0 - a - b) for a in np.linspace(0.0, 1.0, 5) for b in np.linspace(0.0, 1.0, 5) if a + b <= 1.0001]
    return np.unique(np.round(np.concatenate([a * tris[:, 0] + b * tris[:, 1] + c * tris[:, 2] for a, b, c in weights]), 1), axis=0)


class ShapeTests(unittest.TestCase):
    """The drawing itself, before any build."""

    def test_every_solid_is_closed_and_turned_outward(self) -> None:
        turning = {"neck": guns.neck(), "house": guns.house(), "crest": guns.crest(), "missile": guns.missile(), "rocket": guns.rocket()}
        for name, solids in {**hull.drawn(), **turning}.items():
            for k, tris in enumerate(solids.solids):
                self.assertGreater(signed_volume(tris), 0.0, f"{name} {k}")
                edges = np.round(np.concatenate([tris[:, [0, 1]], tris[:, [1, 2]], tris[:, [2, 0]]]), 4) + 0.0
                forth, back = ({tuple(e.reshape(-1)) for e in way} for way in (edges, edges[:, ::-1]))
                self.assertEqual(forth, back, f"{name} {k}: every edge is shared by two faces")

    def test_it_is_one_hull_with_nothing_loose(self) -> None:
        self.assertEqual(hull_gates.one_hull([b for s in hull.drawn().values() for b in s.solids]), [])

    def test_it_measures_100_m_over_its_crescent(self) -> None:
        along = guns.crest().shells()[..., 2]
        self.assertAlmostEqual(float(np.ptp(along)), platform.SPAN_M, delta=0.5)

    def test_the_gun_house_clears_the_body_at_every_bearing_and_tilt(self) -> None:
        shapes = [s for m in platform.modules() for s in m.shapes if m.name != "post"]
        rounds = [t + np.array(at) for solids, laid in ((guns.missile(), guns.rounds()[0]), (guns.rocket(), guns.rounds()[1])) for t in solids.solids for at in laid["places"]]
        turning = _spread([*guns.house().solids, *rounds])
        seat = hull.place((*hull.MOUNT, 0.0))
        for tilt in (guns.TILT_DEG[0], 0.0, guns.TILT_DEG[1]):
            tilted = turning @ _axis_turn(0, tilt).T + guns.PIN
            low = tilted[tilted[:, 1] < 3.0 + tilted[:, 1].min()]
            for bearing in range(0, 360, 10):
                points = low @ _axis_turn(1, bearing).T + seat
                for shape in shapes:
                    self.assertGreater(float(shape.distance(points).min()), CLEAR_M, f"tilt {tilt:.0f}, bearing {bearing}: {shape.name}")

    def test_the_crescent_goes_round_clear_of_the_gun_house(self) -> None:
        crest = guns.crest().shells().reshape(-1, 3)
        beyond = crest[np.hypot(crest[:, 0], crest[:, 2]) > 0.13 * hull.UNIT_M]  # its foot stands on the post it turns on
        self.assertGreater(float(beyond[:, 1].min()), guns.HALF_HIGH * hull.UNIT_M + 0.5)

    def test_the_lasers_lie_side_by_side_and_every_round_has_a_place(self) -> None:
        port, starboard = np.array(guns.muzzles())
        self.assertAlmostEqual(port[0], -starboard[0], places=6)
        self.assertAlmostEqual(port[1], starboard[1], places=6)
        self.assertEqual({r["weapon"]: (len(r["places"]), r["way"][2]) for r in guns.rounds()}, {guns.MISSILE: (16, 1.0), guns.ROCKET: (10, -1.0)})
        for laid in guns.rounds():
            at = np.array(laid["places"])
            apart = np.linalg.norm(at[:, None, :2] - at[None, :, :2], axis=2) + 9.0 * np.eye(len(at))
            self.assertGreater(float(apart.min()), 2.0 * 0.027 * hull.UNIT_M, laid["weapon"])
        rig = guns.rig(gun_style())
        self.assertEqual((rig.node(kit.PITCH).parent, rig.node("crest").parent), (kit.YAW, kit.PITCH))

    def test_no_part_is_buried_or_bleeds_through(self) -> None:
        self.assertEqual(hull_gates.bleed_scan(_parts()), [])

    def test_the_drawing_does_not_flicker(self) -> None:
        self.assertEqual(hull_gates.flicker_scan({"LOD0": _parts()}), {"LOD0": []})
        for node in guns.rig(gun_style()).nodes:
            self.assertEqual(hull_gates.flicker_scan({"LOD0": list(node.meshes)}), {"LOD0": []}, node.name)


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
        self.assertEqual({s["name"]: s["kind"] for s in self.manifest["sections"]}, {"mount": "bridge", "foot": "fuel", "body": "reactor"})
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.manifest["sections"]), 1.0, places=9)
        self.assertGreater(self.manifest["collision"]["coverage"]["covered"], 0.95)

    def test_its_weapons_are_the_loadouts_and_ride_on_the_gun_house(self) -> None:
        self.assertEqual(loadout.problems(self.hp, loadout.read(), platform.ASSET_ID), [])
        self.assertEqual([(h["name"], h["rig"], h["arc"]["tilt_deg"]) for h in self.hp["gun_houses"]], [(guns.HOUSE, guns.RIG_ID, list(guns.TILT_DEG))])
        riding = sorted((w["weapon"], w["rides"]) for w in self.hp["weapons"])
        self.assertEqual(riding, sorted([(guns.LASER, guns.HOUSE)] * 2 + [(guns.MISSILE, guns.HOUSE), (guns.ROCKET, guns.HOUSE)]))
        self.assertEqual(self.hp.get("bays", []), [], "no crew, so no pods and no craft")

    def test_the_gun_house_shapes_cover_what_it_draws(self) -> None:
        for piece, solids in ((rigs.TILTING, guns.house()), (rigs.SPINNING, guns.crest())):
            at = np.unique(np.round(solids.shells().reshape(-1, 3), 2), axis=0)
            if piece == rigs.TILTING:
                at = at[at[:, 1] < (guns.HALF_HIGH + 0.02) * hull.UNIT_M]  # the crescent's post has none
            off = np.min([s.distance(at) for s in guns.shapes()[piece]], axis=0)
            self.assertLess(float(off.max()), 1.5, piece)

    def test_inside_the_cruiser_budget_with_far_meshes_that_hold(self) -> None:
        budget = self.manifest["budget"]
        self.assertLess(budget["triangles"], 14_000)
        maps = [platform.ATLAS_PX], 1024, 0, [platform.ATLAS_PX]
        self.assertEqual(over_budget(platform.SHIP_CLASS, budget["triangles"], texture_mb(*maps), low_set_mb(*maps)), [])
        self.assertEqual([lod["triangles"] <= most for lod, most in zip(self.mesh["lods"], (1600, 800), strict=True)], [True, True])
        assert_far_mesh_holds(self, self.dir, self.mesh, self.hp["length_m"])

    def test_the_files_the_game_draws_do_not_flicker_and_are_shut(self) -> None:
        near = [("file", soup(self.tris))]
        far = [(lod["file"], soup(glb_triangles(self.dir / lod["file"]))) for lod in self.mesh["lods"]]
        self.assertEqual(hull_gates.flicker_scan({"LOD0": near, "far": far[:1], "far2": far[1:]}), {"LOD0": [], "far": [], "far2": []})
        self.assertEqual(hull_gates.see_through([self.tris]), [])


if __name__ == "__main__":
    unittest.main()
