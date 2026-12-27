"""``minbari_sharlin`` (1 600 m): the Minbari warcruiser on the capital framework, drawn with its source model's own faces (under Git LFS;
docs/assets-capital/ships/minbari_sharlin.md), as built: size, sections, the nineteen beams on the model's bulbs with their arcs clear of the
ship, the one docking bay, a drive with no light, the jump point, the highlight, collision coverage, the class budget and a far mesh whose
blades keep their tips. The hull before it is built is ``test_minbari_sharlin_layout.py``'s: apart, so the two run side by side."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import minbari_sharlin as sharlin
from tools.procgen.core import capital as cap
from tools.procgen.core import far_mesh
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Material, Mesh
from tools.procgen.parts import minbari_sharlin_source as source
from tools.procgen.parts.minbari_sharlin_door import DESIGNS
from tools.procgen.styles.minbari_sharlin import HIGHLIGHT
from tools.procgen.tests import bay_interiors
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds, assert_walls_inside, glb_triangles
from tools.refview import hull_gates
from tools.refview import minbari_sharlin_guns as sweep

TEST_OPTIONS = {"atlas_px": 2048, "detail_px": 128, "spacing": 5.0}
LENGTH_M, SPAN_M, HEIGHT_M = 1600.0, 557.4, 1952.1  # the source model's box
PAIRED = ("ventral", "side_vane", "aft_vane")
SECTIONS = ("bow", "bridge", "core", "reactor", "tail", "dorsal", "bay", *(f"{name}_{side}" for name in PAIRED for side in "rl"))
MAINS = {"main_bow_top": 1, "main_bow_low": 1, "main_pod_r": 1, "main_pod_l": 1, "main_stern_r": -1, "main_stern_l": -1}  # 1 ahead, -1 astern
HALL_DEPTH_M = 164.0  # from where the mouth's jamb ends to the inner door's frame
FLYER_M, NIAL_M = (18.4, 8.2, 40.0), (7.4, 6.9, 16.0)  # how wide, high and long each is
BEAM_HALF_M = 1.5  # half the width each of a pair's two beams is drawn at
TIP_M = 3.0  # how near the far mesh comes to the hull's farthest points


def soup(tris: np.ndarray) -> Mesh:
    """Triangles as a mesh the scans read."""
    return Mesh(tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), np.zeros(len(tris), dtype=int), (Material("gray", (0.5, 0.5, 0.5)),))


def _between_lobes(z: float, share: float) -> float:
    """The height ``share`` of the way down from the upper lobe (0) past the middle one (1) to the lower one (2) at ``z``."""
    lobes = json.loads((source.DATA / "lobes.json").read_text(encoding="utf-8"))["lobes"]
    heights = [float(np.interp(z, *np.array(lobes[name], dtype=float)[:, (0, 2)].T)) for name in ("upper", "middle", "lower")]
    return float(np.interp(share, (0.0, 1.0, 2.0), heights))


def _crossings(triangles: np.ndarray, y: float, z: float) -> np.ndarray:
    """Where a line straight across the ship at ``(y, z)`` meets ``triangles``."""
    a, b, c = triangles[:, 0], triangles[:, 1], triangles[:, 2]
    area = (b[:, 1] - a[:, 1]) * (c[:, 2] - a[:, 2]) - (c[:, 1] - a[:, 1]) * (b[:, 2] - a[:, 2])
    flat = np.abs(area) < 1e-6
    area = np.where(flat, 1.0, area)
    u = ((y - a[:, 1]) * (c[:, 2] - a[:, 2]) - (c[:, 1] - a[:, 1]) * (z - a[:, 2])) / area
    v = ((b[:, 1] - a[:, 1]) * (z - a[:, 2]) - (y - a[:, 1]) * (b[:, 2] - a[:, 2])) / area
    met = ~flat & (u >= 0.0) & (v >= 0.0) & (u + v <= 1.0)
    return (a[:, 0] + u * (b[:, 0] - a[:, 0]) + v * (c[:, 0] - a[:, 0]))[met]


class SharlinBuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / sharlin.ASSET_ID
        cls.out = sharlin.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.mesh = cls.manifest["pieces"][cap.HULL_PIECE]["mesh"]
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))
        cls.offset = np.array(cls.manifest["centroid_offset"])
        cls.weapons = {w["name"]: w for w in cls.hp["weapons"]}

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def test_built_and_covered(self) -> None:
        manifest_io.validate_manifest(self.manifest)
        cover = self.manifest["collision"]["coverage"]
        self.assertGreater(cover["covered"], 0.99, "the collision covers the hull")
        self.assertLess(cover["worst_gap_m"], 25.0)
        self.assertGreater(cover["within_reach"], 0.94, "and stands off it at the lobes' open stern ends alone")
        self.assertLess(cover["worst_excess_m"], 75.0)
        counts = [len(p["shapes"]) for p in self.manifest["collision"]["pieces"]]
        self.assertLessEqual(max(counts), sharlin.COLLISION.max_shapes)
        self.assertLessEqual(sum(counts), 340)

    def test_size_frame_and_sections(self) -> None:
        dims = self.manifest["dimensions_m"]
        for key, want in (("length", LENGTH_M), ("span", SPAN_M), ("height", HEIGHT_M)):
            self.assertAlmostEqual(dims[key], want, delta=1.0, msg=key)
        self.assertEqual(sorted(s["name"] for s in self.manifest["sections"]), sorted(SECTIONS))
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.manifest["sections"]), 1.0, places=9)
        self.assertEqual([s["name"] for s in self.manifest["sections"] if s.get("blast_energy_j", 0.0) > 0.0], ["reactor"])
        self.assertEqual(list(self.manifest["pieces"]), [cap.HULL_PIECE])

    def test_the_render_sections_join_without_a_step(self) -> None:
        listed = self.mesh["sections"]
        self.assertEqual([s["name"] for s in listed], list(sharlin.HULL_SLICES))
        self.assertEqual(hull_gates.section_joins(listed), [])
        assert_walls_inside(self, self.dir, sharlin.modules())

    def test_nineteen_beams_on_the_models_bulbs_built_to_the_loadout(self) -> None:
        self.assertEqual(loadout.problems(self.hp, json.loads(loadout.LOADOUTS.read_text(encoding="utf-8")), sharlin.ASSET_ID), [])
        mains = {n: w for n, w in self.weapons.items() if n.startswith("main_")}
        self.assertEqual({n: -int(w["forward"][2]) for n, w in mains.items()}, MAINS, "four ahead and two astern")
        self.assertEqual(len(self.weapons), 19)
        self.assertEqual({w["kind"] for w in self.weapons.values()}, {"beam"})
        for name, w in self.weapons.items():
            self.assertGreaterEqual(w["arc_deg"], 16.0 if name == "small_dish" else 24.0, f"{name} swings")  # the dish's bowl stands round its feed
        self.assertEqual(hull_gates.mounts_off_seats(self.hp, ("beam",), 0.1), [], "each on the tip of a bulb the model has")
        self.assertEqual(hull_gates.doubled_seats(self.hp), [])
        self.assertEqual(hull_gates.mounts_on_marks(self.hp), [])
        self.assertEqual([s["role"] for s in self.hp["seats"] if s["name"] == "tractor"], ["tractor"], "a place for the tractor beam, no weapon on it")

    def test_no_beam_can_reach_its_own_ship(self) -> None:
        """A cone as wide as each beam's arc, from every tip it is drawn from, meets no face of the hull but its own bulb's behind the tip."""
        points = self.drawn_points()
        for name, w in self.weapons.items():
            for tip in self.tips(w):
                _way, far, ahead = self.clear_of_the_bulb(points, tip, w)
                off = np.degrees(np.arccos(np.clip(ahead / far, -1.0, 1.0)))
                self.assertGreater(float(off.min()), w["arc_deg"], name)

    def test_a_pair_fires_as_one_from_both_its_bulbs_and_neither_line_crosses_the_hull(self) -> None:
        """Drawn to where the pair's one shot ends, near or far, at the edge of its arc: the two lines come together there."""
        self.assertEqual({n for n, w in self.weapons.items() if "twin" in w}, {"main_stern_r", "main_stern_l"})
        points = self.drawn_points()
        round_it = np.radians(np.arange(0.0, 360.0, 15.0))
        for name in ("main_stern_r", "main_stern_l"):
            w = self.weapons[name]
            tips, arc = self.tips(w), np.radians(w["arc_deg"])
            self.assertAlmostEqual(float(np.linalg.norm(tips[1] - tips[0])), 47.5, delta=1.0, msg="the two bulbs, one over the other")
            ways = np.stack([np.sin(arc) * np.cos(round_it), np.sin(arc) * np.sin(round_it), np.full(len(round_it), np.cos(arc))], axis=1)
            for tip in tips:
                way, far, ahead = self.clear_of_the_bulb(points, tip, w)
                way = way[ahead > 0.7 * far]  # no line leaves its bulb further off than that
                for end in (tips[0] + reach * out for reach in (200.0, 600.0, 9000.0) for out in ways):
                    line = (end - tip) / np.linalg.norm(end - tip)
                    along = way @ line
                    aside = np.linalg.norm(way - along[:, None] * line, axis=1)
                    self.assertGreater(float(aside[(along > 0.0) & (along < np.linalg.norm(end - tip))].min(initial=np.inf)), BEAM_HALF_M, name)

    def drawn_points(self) -> np.ndarray:
        tris = np.concatenate([glb_triangles(self.dir / self.mesh[k]) for k in ("file", "interior_file")])
        weights = np.array([(a, b, 1.0 - a - b) for a in np.linspace(0, 1, 4) for b in np.linspace(0, 1, 4) if a + b <= 1.0])
        return np.einsum("wk,fkc->wfc", weights, tris).reshape(-1, 3)

    @staticmethod
    def tips(w: dict) -> list[np.ndarray]:
        return [np.array(w[key]) for key in ("position", "twin") if key in w]

    @staticmethod
    def clear_of_the_bulb(points: np.ndarray, tip: np.ndarray, w: dict) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
        """The way to every point but the bulb's own, behind the tip or level with it; how far, and how far ahead."""
        way = points - tip
        far, ahead = np.linalg.norm(way, axis=1), way @ np.array(w["forward"])
        keep = (far > sweep.BULB_M) | (ahead > sweep.TIP_M)
        return way[keep], far[keep], ahead[keep]

    def test_one_docking_bay_ahead_for_fifteen_nials_and_a_visitor(self) -> None:
        self.assertEqual([b["name"] for b in self.hp["bays"]], ["bay_fore"], "none at the flanks")
        bay = self.hp["bays"][0]
        bay_interiors.check(self, self.dir, self.manifest, self.hp, 1)
        self.assertEqual((bay["craft"], bay["capacity"], bay["section"], bay["forward"]), ("minbari_nial", 15, "bay", [0.0, 0.0, -1.0]))
        self.assertEqual(bay["berth_use"], ["own"] * 15 + ["visitor"])
        self.assertEqual(sum(len(stands) for stands in bay["berth_stands"]), 15, "every Nial waits in sight")
        inner, outer = (glb_triangles(self.dir / self.mesh[k]) for k in ("interior_file", "file"))
        # Looked at through the mouth, which is narrower than the hall's box: lines beside it would meet the throat's walls from behind.
        seen = {**bay, "mouth_m": [40.0, bay["mouth_m"][1]]}
        self.assertAlmostEqual(hull_gates.hall_depth(np.concatenate([inner, outer]), seen), HALL_DEPTH_M, delta=3.0)

    def test_the_bays_door_is_made_of_leaves_the_game_can_move_and_stop_shots_on(self) -> None:
        self.assertEqual([d["name"] for d in self.hp["doors"]], ["bay_fore_door"])
        door = self.hp["doors"][0]
        self.assertEqual((door["section"], door["leaves"], len(door["plates"])), ("bay", True, len(DESIGNS[sharlin.DOOR].sides)))
        built = {Path(f).name for f in self.out.files}
        self.assertTrue({door["mesh"]["file"], *(p["file"] for p in door["plates"])} <= built, "its files are the asset's")
        low, high = np.array(door["mesh"]["aabb_min"]), np.array(door["mesh"]["aabb_max"])
        solids = np.concatenate([p["hull"] for p in door["plates"]])
        np.testing.assert_allclose([solids.min(axis=0), solids.max(axis=0)], [low, high], atol=0.02, err_msg="the solids are where the leaves are drawn")
        for plate in door["plates"]:
            self.assertLessEqual(len(plate["hull"]), 32)
            shares = [step[0] for step in plate["way"]]
            self.assertEqual((shares[0], shares[-1], shares), (0.0, 1.0, sorted(shares)))
            self.assertEqual(plate["way"][0][1], [0.0, 0.0, 0.0], "it is built shut")
        lamps = [x for x in self.hp["lights"] if x.get("role") == "bay"]
        self.assertTrue(lamps and all(x["steady"] for x in lamps), "the hall is lit behind it")

    def test_every_craft_has_its_room_in_the_mouth_and_the_hall(self) -> None:
        """Boxes as big as the craft, in the lanes and the places beside them: no face of the ship, inside or out, comes into one or nearer to
        a lane than the usual 2.5 m."""
        bay = self.hp["bays"][0]
        middle = np.array(bay["exit"]) + (0.0, bay["mouth_m"][1] / 6.0, 0.0)
        tris = np.concatenate([glb_triangles(self.dir / self.mesh[k]) for k in ("interior_file", "file")])
        weights = np.array([(a, b, 1.0 - a - b) for a in np.linspace(0, 1, 9) for b in np.linspace(0, 1, 9) if a + b <= 1.0 + 1e-9])
        near = tris[(np.abs(tris[..., 0]).min(axis=1) < 40.0) & (tris[..., 2].min(axis=1) < middle[2] + 200.0)]
        points = np.einsum("wk,fkc->wfc", weights, near).reshape(-1, 3) - middle

        def met(size: tuple[float, float, float], x: float, y: float, z: tuple[float, float], room: float) -> int:
            off = np.abs(points[:, :2] - (x, y)) < (0.5 * size[0] + room, 0.5 * size[1] + room)
            return int((off.all(axis=1) & (points[:, 2] > z[0]) & (points[:, 2] < z[1])).sum())

        for run, across, high, stands in zip(bay["berth_run_m"][:-1], bay["berth_across_m"][:-1], bay["berth_height_m"][:-1], bay["berth_stands"][:-1], strict=True):
            self.assertEqual(met(NIAL_M, across, high, (-300.0, run + 0.5 * NIAL_M[2]), 2.5), 0, "a Nial's lane")
            for x, y, z in stands:
                self.assertEqual(met(NIAL_M, across + x, high + y, (run + z - 5.6, run + z + 10.5), 0.05), 0, "a waiting Nial")
                self.assertGreater(abs(across + x) - 0.5 * NIAL_M[0] - 0.5 * FLYER_M[0], 2.5, "a Flyer passes it")
                self.assertGreater(abs(x) - NIAL_M[0], 2.5, "another Nial passes it")
        self.assertEqual(met(FLYER_M, 0.0, 0.0, (-300.0, bay["berth_run_m"][-1]), 2.5), 0, "a Flyer's lane")

    def test_the_drive_pushes_through_the_middle_and_shows_no_light(self) -> None:
        engines = self.hp["engines"]
        sections = {s["name"]: s["kind"] for s in self.manifest["sections"]}
        self.assertEqual({sections[e["section"]] for e in engines}, {"engine"}, "a section lost takes its push")
        self.assertAlmostEqual(sum(e["share"] for e in engines), 1.0)
        middle = sum(e["share"] * np.array(e["position"]) for e in engines)
        np.testing.assert_allclose(middle[:2], np.array(self.hp["center_of_mass"])[:2], atol=0.5, err_msg="no push that pitches or yaws it")
        self.assertEqual(([light["name"] for light in self.hp["lights"]], self.hp["nav_lights"]), (["bay_fore_light", "bay_fore_throat_light"], {}), "the docking bay's lamps alone")

    def test_its_own_jump_point_stands_ahead_of_the_stalks(self) -> None:
        self.assertAlmostEqual(self.manifest["aabb_min"][2] - self.hp["jump_point"]["position"][2], 1500.0, delta=1.0)

    def test_the_chase_camera_sees_a_target_dead_ahead_over_the_dorsal_fin(self) -> None:
        _x, up, back = self.hp["chase_anchor"]["position"]
        hull = glb_triangles(self.dir / self.mesh["file"]).reshape(-1, 3)
        for target_m in (5000.0, 9000.0):
            line = up * (hull[:, 2] + target_m) / (back + target_m)  # the height of the line of sight over each point of the hull
            self.assertLess(float((hull[:, 1] - line).max()), -50.0, f"{target_m} m off")
        self.assertGreater(back, 1.3 * HEIGHT_M, "and the whole ship is in the picture")

    def test_the_highlight_is_the_styles_on_every_level(self) -> None:
        for entry in (self.mesh, *self.mesh["lods"]):
            lit = [s["highlight"] for s in entry["surfaces"] if "highlight" in s]
            self.assertTrue(lit)
            for highlight in lit:
                self.assertEqual(highlight["strength"], HIGHLIGHT["strength"])

    def test_inside_the_capital_budget_with_a_low_set_and_a_far_mesh_that_keeps_its_tips(self) -> None:
        budget = self.manifest["budget"]
        self.assertEqual(budget["class"], "capital")
        self.assertEqual(over_budget("capital", budget["triangles"], texture_mb([sharlin.ATLAS_PX], 1024), low_set_mb([sharlin.ATLAS_PX], 1024)), [])
        assert_far_mesh_holds(self, self.dir, self.mesh, self.hp["length_m"])
        full, far = (glb_triangles(self.dir / f).reshape(-1, 3) for f in (self.mesh["file"], self.mesh["lods"][0]["file"]))
        cell = LENGTH_M / far_mesh.GRID_CELLS
        for way in ((0, 1, 0), (0, -1, 0), (0, 0, 1), (1, 0, 0), (-1, 0, 0)):
            d = np.array(way, dtype=float)
            self.assertAlmostEqual(float((full @ d).max()), float((far @ d).max()), delta=max(TIP_M, 2.0 * cell), msg=str(way))

    def test_the_huds_wireframe_has_a_mesh_of_the_big_shapes(self) -> None:
        wire = self.manifest["mesh"]["wire"]
        self.assertEqual(self.manifest["pieces"][cap.HULL_PIECE]["mesh"]["wire"], wire)
        self.assertIn(self.dir / wire["file"], [Path(p) for p in self.out.files])
        drawn = glb_triangles(self.dir / wire["file"])
        self.assertEqual(len(drawn), wire["triangles"])
        self.assertLess(len(drawn), 4000)
        spread = np.abs(np.ptp(drawn.reshape(-1, 3), axis=0) - (SPAN_M, HEIGHT_M, LENGTH_M))
        self.assertLess(float(spread.max()), 40.0, "the blades' tips and the lobes' sides are in it")

    def test_the_wireframe_is_not_hollow(self) -> None:
        drawn = glb_triangles(self.dir / self.manifest["mesh"]["wire"]["file"]) + np.array(self.manifest["centroid_offset"])
        # Straight across the ship from its side, in the gaps above and below the middle lobe: a wall on either side is met.
        for z in (500.0, 650.0, 800.0, 900.0):
            for share in (0.5, 1.5):
                y = _between_lobes(z, share)
                met = _crossings(drawn, y, z)
                self.assertTrue((met > 0.0).any() and (met < 0.0).any(), f"nothing drawn at y {y:.0f}, z {z:.0f}")

    def test_the_files_the_game_draws_do_not_flicker(self) -> None:
        near = [(k, soup(glb_triangles(self.dir / self.mesh[k]))) for k in ("file", "interior_file")]
        far = [(lod["file"], soup(glb_triangles(self.dir / lod["file"]))) for lod in self.mesh["lods"]]
        self.assertEqual(hull_gates.flicker_scan({"LOD0": near, "far": far}), {"LOD0": [], "far": []})


if __name__ == "__main__":
    unittest.main()
