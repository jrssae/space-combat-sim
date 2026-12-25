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
from tools.procgen.parts import isa_victory_fittings as fittings
from tools.procgen.parts import isa_victory_guns as guns
from tools.procgen.parts import isa_victory_hall as hall
from tools.procgen.parts import isa_victory_hull as hull
from tools.procgen.parts import isa_victory_source as source
from tools.procgen.styles.isa_victory import HANGAR, HANGAR_LIGHTS, METAL, SATIN, SHEEN, isa_victory
from tools.procgen.tests import beam_checks

ROOT = Path(__file__).resolve().parents[3]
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


def _craft(name: str) -> dict:
    """What a craft measures as built; empty when it is not here."""
    folder = ROOT / "assets/generated" / name
    if not (folder / "manifest.json").exists():
        return {}
    return json.loads((folder / "manifest.json").read_text(encoding="utf-8"))["dimensions_m"] | {"folder": folder}


def _inside(outline: tuple, x: float, y: float) -> bool:
    """Whether a point lies within an outline."""
    sides = zip(outline, (*outline[1:], outline[0]), strict=True)
    return sum((ay > y) != (by > y) and x < ax + (bx - ax) * (y - ay) / (by - ay) for (ax, ay), (bx, by) in sides) % 2 == 1


def _points_on(faces: np.ndarray, step: float = 1.5) -> np.ndarray:
    """Points spread over faces, (n, 3, 3), no farther apart than ``step`` along a face's sides."""
    out = []
    long = np.sqrt(((faces - np.roll(faces, 1, axis=1)) ** 2).sum(axis=2)).max(axis=1)
    for n in np.unique(cuts := np.ceil(long / step).astype(int)):
        i, j = np.meshgrid(np.arange(n + 1), np.arange(n + 1), indexing="ij")
        u, v = (i[i + j <= n] / n, j[i + j <= n] / n)
        some = faces[cuts == n]
        out.append((some[:, None, 0] * (1.0 - u - v)[None, :, None] + some[:, None, 1] * u[None, :, None] + some[:, None, 2] * v[None, :, None]).reshape(-1, 3))
    return np.concatenate(out)


def _lane_room(points: np.ndarray, berth: bay.Berth, half: tuple[float, float], z: tuple[float, float]) -> np.ndarray:
    """The points inside the box a craft sweeps on its lane between two places along the ship: ``half`` its half width and height."""
    p = points[(points[:, 2] > z[0]) & (points[:, 2] < min(z[1], berth.z))]
    return p[(np.abs(p[:, 0] - berth.x) < half[0]) & (np.abs(p[:, 1] - bay.lane(p[:, 2], berth.y)) < half[1])]


class VictoryHangarTests(unittest.TestCase):
    def test_the_hall_the_door_and_the_lamps_belong_together(self) -> None:
        points = {p.name: p for p in bay.points()}
        hall = bays.hall_of(points[bay.NAME])
        np.testing.assert_allclose(np.sort([hall.centre - hall.half, hall.centre + hall.half], axis=0), [bay.LO, bay.HI], atol=1e-6)
        np.testing.assert_allclose(points[bay.NAME].forward, (0.0, 0.0, -1.0), err_msg="craft go out ahead")
        door, lamp, porch = (points[f"{bay.NAME}{part}"] for part in ("_door", "_light", "_porch_light"))
        self.assertAlmostEqual(door.position[2], bay.LO[2], delta=2.0)
        self.assertTrue(((np.array(lamp.position) > bay.LO) & (np.array(lamp.position) < bay.HI)).all())
        self.assertTrue(bay.PORCH_Z < porch.position[2] < bay.LO[2])
        self.assertEqual(porch.params["bay"], bay.NAME)

    def test_twelve_starfuries_have_a_place_each_beside_a_lane(self) -> None:
        own = [b for b in bay.BERTHS if b.craft == bay.FIGHTER]
        self.assertEqual(sum(len(b.stands) for b in own), bay.FIGHTERS)
        self.assertEqual(len(own), 6, "a wing has a lane each")
        size = _craft("starfury_aurora")
        if not size:
            self.skipTest("the Starfury is not generated")
        boxes = [np.array([b.x + x, b.y + y, b.z + z]) for b in own for x, y, z in b.stands]
        reach = np.array([size["span"], size["height"], size["length"]])
        for k, at in enumerate(boxes):
            for other in boxes[:k]:
                self.assertTrue((np.abs(at - other) > reach + 1.0).any(), "no two touch")
            self.assertGreater(abs(at[0]) - 0.5 * size["span"], 0.5 * size["span"] + 3.0, "and one in the lane passes")

    def test_a_folded_kestrel_and_a_starfury_fit_through_the_opening(self) -> None:
        (wide, low), (_, high) = bay.OPENING[0], bay.OPENING[2]
        for name, spare in (("starfury_aurora", 5.0), (bay.SHUTTLE, 2.0)):
            size = _craft(name)
            if not size:
                self.skipTest(f"{name} is not generated")
            across = 23.3 if name == bay.SHUTTLE else size["span"]  # its wings folded
            self.assertGreater(2.0 * wide - across, 2.0 * spare, name)
            self.assertGreater(high - low - (19.5 if name == bay.SHUTTLE else size["height"]), 2.0 * spare, name)
        self.assertTrue(all(_inside(hall.HOLE_OUTLINE, x, y) for x in np.linspace(-wide, wide, 9) for y in np.linspace(low, high, 9)), "within the door's own gap")

    def test_the_lanes_pass_far_under_the_forward_guns(self) -> None:
        guns_at = [p for key in hull.regions() for p in guns.points_on(key) if p.kind == cp.BEAM and p.forward[2] < -0.9 and "turret" not in p.params]
        self.assertEqual(len(guns_at), 5)
        for berth in bay.BERTHS:
            for gun in guns_at:
                self.assertGreater(gun.position[1] - float(bay.lane(np.array([gun.position[2]]), berth.y)[0]), 100.0, gun.name)


class VictoryLiningTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.lining = hall.lining()
        cls.soup = np.concatenate(cls.lining.soups)
        cls.points = _points_on(cls.soup[..., :3])

    def test_it_is_painted_with_the_hangars_paints_alone(self) -> None:
        self.assertLessEqual(set(np.concatenate(self.lining.roles)), set(HANGAR) | set(HANGAR_LIGHTS))
        self.assertLess(len(self.soup), 5000, "what the hull leaves of its class's triangles")

    def test_no_face_is_a_sliver_and_each_looks_the_way_its_normal_says(self) -> None:
        p = self.soup[..., :3]
        across = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
        self.assertGreater(float(np.sqrt((across**2).sum(axis=1)).min()), 0.05)
        self.assertTrue(((across * self.soup[:, 0, 3:]).sum(axis=1) > 0.0).all())

    def test_the_lanes_are_clear_of_it(self) -> None:
        for berth in bay.BERTHS:
            half = (7.8, 3.95) if berth.craft == bay.FIGHTER else (11.7, 9.8)
            if berth.use == "own":
                self.assertEqual(len(_lane_room(self.points, berth, half, (900.0, 1600.0))), 0, berth)

    def test_the_parked_fighters_touch_nothing_but_what_holds_them(self) -> None:
        paint = np.concatenate([np.full(len(_points_on(s[..., :3])), r[0], dtype=object) for s, r in zip(self.lining.soups, self.lining.roles, strict=True)])
        points = np.concatenate([_points_on(s[..., :3]) for s in self.lining.soups])[paint != "bay_steel"]
        for berth in bay.BERTHS:
            for x, y, z in berth.stands:
                off = np.abs(points - (berth.x + x, berth.y + y, berth.z + z))
                self.assertFalse((off < (7.6, 3.6, 4.9)).all(axis=1).any(), berth)

    def test_the_lamps_light_their_own_part_only(self) -> None:
        at = np.array([[0.0, -310.5, 1399.5], [0.0, -310.2, 1391.0]])
        up = np.tile([0.0, 1.0, 0.0], (2, 1))
        cool = [lamp for lamp in self.lining.lamps if lamp.light == "cool"]
        lit = fittings.light_at(at, up, cool, "hall")
        self.assertGreater(float(lit[0].min()), 0.1)
        self.assertEqual(float(fittings.light_at(at, up, cool, "lane").max()), 0.0)


@unittest.skipIf(source.missing(), "the source model is not here")
class VictoryHangarRoomTests(unittest.TestCase):
    def test_no_collision_hull_reaches_into_a_lane(self) -> None:
        found = 0
        for key, region in hull.regions().items():
            if hull.FITTINGS in key or hull.HALL in key:
                continue
            for points in hull.hulls_of(key, region):
                if points[:, 2].min() > 1590.0 or np.abs(points[:, 0]).min() > 60.0 or (shape := hull._hull(key, hull._outermost(points))) is None:
                    continue
                found += 1
                faces = col.hull_faces(np.asarray(shape.points))
                for berth in bay.BERTHS:
                    half = (7.8, 3.95) if berth.craft == bay.FIGHTER else (11.7, 9.8)
                    z = np.arange(850.0, berth.z, 6.0)
                    y = bay.lane(z, berth.y if berth.craft else bay.LANE_Y)
                    room = np.concatenate([np.column_stack([np.full(len(z), berth.x + a * half[0]), y + b * half[1], z]) for a in (-1.0, 0.0, 1.0) for b in (-1.0, 0.0, 1.0)])
                    self.assertFalse(((room @ faces.normals.T) <= faces.offsets - 0.1).all(axis=1).any(), f"{key} {berth}")
        self.assertGreater(found, 10, "the blade, the neck, the tubes and the forward pod")

    def test_the_hull_as_drawn_leaves_the_lanes_open(self) -> None:
        drawn = np.concatenate([s[..., :3] for key, region in hull.regions().items() for name, s in region.shells if name != "door"])
        near = drawn[(drawn[..., 2].max(axis=1) > 850.0) & (drawn[..., 2].min(axis=1) < 1590.0) & (np.abs(drawn[..., 0]).min(axis=1) < 14.0) & (drawn[..., 1].min(axis=1) < -270.0)]
        points = _points_on(near)
        for berth in bay.BERTHS:
            if berth.use == "own":
                half = (7.7, 3.85) if berth.craft == bay.FIGHTER else (11.65, 9.75)
                self.assertEqual(len(_lane_room(points, berth, half, (850.0, 1600.0))), 0, berth)

    def test_the_door_opens_out_of_the_opening_along_the_models_seam(self) -> None:
        (shut,) = source.drawn()[0]["door"]
        upper, lower = bay.leaves(shut)
        top, foot = max(y for _, y in bay.OPENING), min(y for _, y in bay.OPENING)
        self.assertAlmostEqual(float(upper[..., 1].min()), float(lower[..., 1].max()), places=5)
        self.assertGreater(float(upper[..., 1].min()) + bay.UP_M, top - 14.0)
        inside = [(x, y) for x in np.linspace(-12.5, 12.5, 11) for y in np.linspace(foot + 0.5, top - 0.5, 11)]
        for leaf, way in ((upper, bay.UP_M), (lower, -bay.DOWN_M)):
            moved = leaf[..., :3] + [0.0, way, 0.0]
            for x, y in inside:
                self.assertFalse(_covers(moved, x, y), f"open, a leaf still covers {x:.1f}, {y:.1f}")

    def test_the_rear_slats_are_the_hulls_own_again(self) -> None:
        at = np.concatenate([s[..., :3].mean(axis=1) for region in hull.regions().values() for _, s in region.shells])
        rear = (np.abs(at[:, 0]) < 36.0) & (np.abs(at[:, 1] + 420.0) < 54.0) & (np.abs(at[:, 2] - 2617.0) < 14.0)
        self.assertGreater(int(rear.sum()), 60, "nine slats fill the vent")
        self.assertFalse([p for key in hull.regions() for p in asset._points(key) if p.kind in (cp.BAY, cp.DOOR) and p.position[2] > 1600.0], "no hangar astern")


def _covers(faces: np.ndarray, x: float, y: float) -> bool:
    """Whether any face lies over a point as seen from ahead."""
    a, b, c = (faces[:, k, :2] for k in range(3))
    sides = [(q[:, 0] - p[:, 0]) * (y - p[:, 1]) - (q[:, 1] - p[:, 1]) * (x - p[:, 0]) for p, q in ((a, b), (b, c), (c, a))]
    low, high = np.min(sides, axis=0), np.max(sides, axis=0)
    return bool(((low > 1e-6) | (high < -1e-6)).any())


if __name__ == "__main__":
    unittest.main()
