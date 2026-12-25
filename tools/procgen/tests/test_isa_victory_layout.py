"""``isa_victory`` before it is built: its metal, its rear beams, its engine lights, and the hangar with its door (docs/assets-capital/ships/isa_victory.md)."""

from __future__ import annotations

import json
import unittest
from pathlib import Path
from types import SimpleNamespace

import numpy as np

from tools.procgen.assets import isa_victory as asset
from tools.procgen.core import collision as col
from tools.procgen.parts import capital as cp
from tools.procgen.parts import capital_bays as bays
from tools.procgen.parts import isa_victory_bay as bay
from tools.procgen.parts import isa_victory_guns as guns
from tools.procgen.parts import isa_victory_hull as hull
from tools.procgen.parts import isa_victory_source as source
from tools.procgen.styles.isa_victory import METAL, SATIN, SHEEN, isa_victory
from tools.procgen.tests import beam_checks

ROOT = Path(__file__).resolve().parents[3]
MARGIN_M = 3.0  # what a craft must have to spare to each side of it
FOLDED_M = 0.5 * bay.PLATE_M + bay.BAR_M[1]  # how far an open half slat reaches off the hall's wall
SWING_CLEAR_DEG = {"beam_stern_high": (6.0, 14.0), "beam_stern_low": (14.0, 10.0)}  # what the stern leaves clear above and below level


class VictoryStyleTests(unittest.TestCase):
    def test_the_metal_is_brushed_without_hexagons_or_shimmer(self) -> None:
        self.assertGreater(SHEEN.brush, 0.0)
        self.assertEqual(SHEEN.iri_strength, 0.0)
        self.assertIsNone(isa_victory().skin.detail_tile(64, 1))

    def test_the_wings_are_duller_than_the_pod(self) -> None:
        self.assertGreater(METAL["wing"][0], SATIN[0])
        self.assertLess(METAL["wing"][1], SATIN[1])

    def test_the_rear_beams_swing_ten_degrees_and_stay_clear(self) -> None:
        points = [p for p in guns.points_on("stern") if p.kind == cp.BEAM]
        self.assertEqual(len(points), 4)
        for p in points:
            up, down = SWING_CLEAR_DEG[p.name[:-2]]
            pitch = float(np.degrees(np.arctan2(p.forward[1], p.forward[2])))
            self.assertEqual(p.params["arc_deg"], 10.0, p.name)
            self.assertLessEqual(pitch + 10.0, up + 1e-3, p.name)
            self.assertLessEqual(10.0 - pitch, down + 1e-3, p.name)
            self.assertAlmostEqual(float(np.dot(p.forward, p.up)), 0.0, places=5)

    def test_every_engines_light_is_a_rectangle(self) -> None:
        for e in hull.ENGINES:
            (point,) = hull.engine_points(e.module)
            self.assertTrue(point.params["throat"]["square"], e.name)


class VictoryGunTests(unittest.TestCase):
    def test_every_beam_starts_on_the_hull(self) -> None:
        drawn = []  # the faces alone will do, without their texture's layout and collision
        for key, region in hull.regions().items():
            at = np.concatenate([soup[..., :3] for _, soup in region.shells]).reshape(-1, 3)
            mesh = SimpleNamespace(vertices=at, faces=np.arange(len(at)).reshape(-1, 3))
            drawn.append(SimpleNamespace(part=SimpleNamespace(mesh=mesh), hardpoints=guns.points_on(key)))
        self.assertEqual(beam_checks.check(self, asset.ASSET_ID, drawn), 9)

    def test_every_turret_has_a_beam_and_folds(self) -> None:
        points = {p.name: p for key in hull.regions() for p in guns.points_on(key)}
        turrets = [p for p in points.values() if p.kind == cp.INTERCEPTOR]
        self.assertEqual(len(turrets), 15)
        for turret in turrets:
            beam = points[f"beam_{turret.name}"]
            self.assertTrue(turret.params["folds"], turret.name)
            self.assertEqual((beam.kind, beam.params["turret"]), (cp.BEAM, turret.name))

    def test_the_big_guns_arcs_meet_in_one_place_ahead_of_the_bow(self) -> None:
        points = {p.name: p for key in hull.regions() for p in guns.points_on(key)}
        seats = [p for p in points.values() if p.params.get("role") == "big_gun_arc"]
        self.assertEqual(len(seats), 3)
        for seat in seats:
            np.testing.assert_allclose(np.asarray(seat.position) + seat.params["meet"], guns.BIG_GUN_MEET, atol=0.01)
        self.assertAlmostEqual(guns.BIG_GUN_MEET[1], points["big_gun"].position[1], places=2)


class VictoryHangarTests(unittest.TestCase):
    def test_the_hall_the_door_and_the_lamp_belong_together(self) -> None:
        by_kind = {p.kind: p for p in bay.points()}
        hall = bays.hall_of(by_kind[cp.BAY])
        np.testing.assert_allclose(np.sort([hall.centre - hall.half, hall.centre + hall.half], axis=0), [bay.LO, bay.HI], atol=1e-6)
        self.assertEqual(by_kind[cp.DOOR].name, f"{bay.NAME}_door")
        self.assertEqual(by_kind[cp.LIGHT].name, f"{bay.NAME}_light")
        self.assertTrue(((np.array(by_kind[cp.LIGHT].position) > bay.LO) & (np.array(by_kind[cp.LIGHT].position) < bay.HI)).all())
        self.assertEqual(len(by_kind[cp.DOOR].params["widths_m"]), by_kind[cp.DOOR].params["slats"])

    def test_a_starfury_and_a_shuttle_clear_the_open_door(self) -> None:
        free = min(bay.BAR_LENGTHS_M[3:6]) - 2.0 * FOLDED_M  # across the three middle slats
        for craft in ("starfury_aurora", bay.SHUTTLE):
            file = ROOT / "assets/generated" / craft / "manifest.json"
            if not file.exists():
                self.skipTest(f"{craft} is not generated")
            size = json.loads(file.read_text(encoding="utf-8"))["dimensions_m"]
            self.assertGreater(free, size["span"] + 2.0 * MARGIN_M, craft)
            self.assertGreater(3.0 * bay.MOUTH_M[1] / bay.SLATS, size["height"] + 2.0 * MARGIN_M, craft)

    def test_clearing_the_hall_cuts_exactly_at_its_walls(self) -> None:
        way = np.tile([0.0, 0.0, 1.0], (1, 3, 1))
        across = np.concatenate([[[[-90.0, -500.0, 2550.0], [90.0, -500.0, 2550.0], [0.0, -300.0, 2550.0]]], way], axis=2)
        left = bay.cleared(across)
        area = lambda s: 0.5 * np.linalg.norm(np.cross(s[:, 1, :3] - s[:, 0, :3], s[:, 2, :3] - s[:, 0, :3]), axis=1).sum()  # noqa: E731
        g = np.stack(np.meshgrid(np.linspace(-36.9, 36.9, 200), np.linspace(-474.9, -366.1, 300)), -1).reshape(-1, 2)
        inside = np.mean((np.abs(g[:, 0]) <= 90.0 * (-300.0 - g[:, 1]) / 200.0)) * 74.0 * 109.0
        self.assertAlmostEqual(area(across) - area(left), inside, delta=60.0)
        middles = left[..., :3].mean(axis=1)
        self.assertFalse(((middles > bay.LO) & (middles < bay.HI)).all(axis=1).any())


@unittest.skipIf(source.missing(), "the source model is not here")
class VictoryHangarRoomTests(unittest.TestCase):
    def test_no_collision_hull_reaches_into_the_hall_or_the_way_out(self) -> None:
        room = np.stack(np.meshgrid(np.linspace(-26.0, 26.0, 5), np.linspace(-466.0, -374.0, 7), np.linspace(2495.0, 2660.0, 12), indexing="ij"), -1).reshape(-1, 3)
        found = 0
        for key, region in hull.regions().items():
            if hull.FITTINGS in key:
                continue
            for points in hull.hulls_of(key, region):
                if (points.min(axis=0) < bay.HI + [1.0, 1.0, 60.0]).all() and (points.max(axis=0) > bay.LO - 1.0).all() and (shape := hull._hull(key, hull._outermost(points))) is not None:
                    found += 1
                    faces = col.hull_faces(np.asarray(shape.points))
                    self.assertFalse(((room @ faces.normals.T) <= faces.offsets - 0.5).all(axis=1).any(), key)
        self.assertGreater(found, 3, "the pod's walls round the hall")

    def test_the_slats_are_the_doors_and_not_the_hulls(self) -> None:
        self.assertEqual(sum(bay.is_door(s) for shells in source.drawn()[0].values() for s in shells), bay.SLATS + 1)
        self.assertFalse(any(bay.is_door(s) for region in hull.regions().values() for _, s in region.shells))


if __name__ == "__main__":
    unittest.main()
