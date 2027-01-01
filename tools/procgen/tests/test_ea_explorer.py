"""``ea_explorer`` (6 103 m): the Earth Alliance's exploration vessel on the capital framework, drawn with its source model's own faces (under Git LFS;
docs/assets-capital/ships/ea_explorer.md): its outline against the model's beside hulls that must fail it, and as built its size, sections, the two
open bays and their lanes, eight dark nozzles for the game to light, the turning wheel, the class budget and the far meshes."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS, BUILD_ALONE, NEEDS_SOURCE, PEAK_MB
from tools.procgen.assets import ea_explorer as explorer
from tools.procgen.core import capital as cap
from tools.procgen.core import collision
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Material, Mesh
from tools.procgen.core.hull_decals import flood_light
from tools.procgen.core.markings import FLOOD_GREY
from tools.procgen.parts import ea_explorer_finish as finish
from tools.procgen.parts import ea_explorer_hull as hull
from tools.procgen.parts import ea_explorer_marks as marks
from tools.procgen.parts import ea_explorer_middle as middle
from tools.procgen.parts import ea_explorer_source as source
from tools.procgen.styles.ea_explorer import COAT, GLINT, LIGHTS, ea_explorer, trims
from tools.procgen.tests import bay_interiors
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds, assert_walls_inside, glb_triangles
from tools.refview import compare, hull_gates
from tools.refview.ea_explorer_score import without_middle

TEST_OPTIONS = {"atlas_px": 1024, "detail_px": 128, "spacing": 16.0, "cover_spacing": 24.0}
LENGTH_M, SPAN_M, HEIGHT_M = 6103.0, 845.6, 2525.8
PAIRED = ("fuel", "panels", "engine")
SECTIONS = ("bow", "bridge", "hangar", "truss", "wheel", "vanes", "reactor", *(f"{name}_{side}" for name in PAIRED for side in "rl"))
MIN_IOU, CONTROL_MARGIN = 0.95, 0.01
STARFURY_M = (12.0, 9.0, 12.0)


def soup(tris: np.ndarray) -> Mesh:
    """Triangles as a mesh the scans read."""
    return Mesh(tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), np.zeros(len(tris), dtype=int), (Material("gray", (0.5, 0.5, 0.5)),))


class ExplorerBuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / explorer.ASSET_ID
        explorer.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.mesh = cls.manifest["pieces"][cap.HULL_PIECE]["mesh"]
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def drawn(self) -> tuple[np.ndarray, np.ndarray]:
        """The bays' faces and the rest of the hull's, as the game loads them."""
        inner, outer = (glb_triangles(self.dir / self.mesh[k]) for k in ("interior_file", "file"))
        return inner, outer

    def test_size_sections_and_collision(self) -> None:
        manifest_io.validate_manifest(self.manifest)
        for key, want in (("length", LENGTH_M), ("span", SPAN_M), ("height", HEIGHT_M)):
            self.assertAlmostEqual(self.manifest["dimensions_m"][key], want, delta=1.0, msg=key)
        self.assertEqual(sorted(s["name"] for s in self.manifest["sections"]), sorted(SECTIONS))
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.manifest["sections"]), 1.0, places=9)
        self.assertEqual({s["name"] for s in self.manifest["sections"] if s.get("blast_energy_j", 0.0) > 0.0}, {"reactor", "fuel_r", "fuel_l"})
        self.assertGreater(self.manifest["collision"]["coverage"]["covered"], 0.99)

    def test_it_is_unarmed_and_built_to_the_loadout(self) -> None:
        self.assertEqual(loadout.problems(self.hp, loadout.read(), explorer.ASSET_ID), [])
        self.assertEqual((self.hp["weapons"], self.hp["turrets"], self.hp["muzzles"]), ([], [], []))

    def test_two_open_bays_of_twelve_starfuries_with_clear_lanes(self) -> None:
        bays = {b["name"]: b for b in self.hp["bays"]}
        self.assertEqual({n: (b["craft"], b["capacity"], tuple(b["forward"]), b["berths"]) for n, b in bays.items()},
                         {f"bay_{n}": ("starfury_ally", 12, (0.0, 0.0, -1.0), 3) for n in ("low", "top")})  # fmt: skip
        self.assertTrue(all(b["exit"][0] < 0.0 for b in bays.values()), "both to port")
        bay_interiors.check(self, self.dir, self.manifest, self.hp, 2)
        inner, outer = self.drawn()
        faces, half = np.concatenate([inner, outer]), 0.5 * np.array(STARFURY_M)
        for name, bay in bays.items():
            self.assertEqual(hull_gates.hall_strays(outer, bay), 0, name)
            for across, run, up in zip(bay["berth_across_m"], bay["berth_run_m"], bay["berth_height_m"], strict=True):
                at = np.array([bay["exit"][0] + across, bay["exit"][1] + bay["mouth_m"][1] / 6.0 + up, bay["exit"][2]])
                lo, hi = at - half - (0.0, 0.0, 400.0), at + half + (0.0, 0.0, run)
                inside = np.all((faces.max(axis=1) > lo) & (faces.min(axis=1) < hi), axis=1)
                self.assertEqual(int(inside.sum()), 0, f"{name}, lane {across}: nothing of the hull in it")

    def test_eight_nozzles_push_evenly_and_hold_no_light_of_their_own(self) -> None:
        engines = {e["name"]: e for e in self.hp["engines"]}
        self.assertEqual({n: e["share"] for n, e in engines.items()}, {f"engine_{n}_{s}": 0.23 if n == "main" else 0.09 for n in ("main", "out", "top", "low") for s in "rl"})
        self.assertTrue(all(tuple(e["exhaust"]) == (0.0, 0.0, 1.0) and e["throat"]["depth_m"] > 0.0 for e in engines.values()))
        self.assertEqual(hull_gates.painted_engine_light(self.dir, self.hp), {})

    def test_its_two_round_tubes_are_its_braking_engines(self) -> None:
        self.assertEqual([r["name"] for r in self.hp["retros"]], ["retro_in", "retro_out"])
        for retro, (x, y) in zip(self.hp["retros"], hull.TUBES, strict=True):
            np.testing.assert_allclose(np.add(retro["position"], self.manifest["centroid_offset"]), (x, y, hull.TUBE_Z[0]), atol=0.01)
            self.assertEqual((retro["exhaust"], retro["section"], retro["share"]), ([0.0, 0.0, -1.0], "bow", 0.5))
            self.assertEqual(retro["throat"]["half_m"], [hull.TUBE_BORE_R] * 2, "round, as wide as the tube")

    def test_the_wheel_turns_about_the_ships_axis(self) -> None:
        (wheel,) = self.hp["rotors"]
        self.assertEqual((wheel["axis"], wheel["sections"]), ([0.0, 0.0, 1.0], ["wheel"]))
        self.assertAlmostEqual(wheel["pivot"][2] + self.manifest["centroid_offset"][2], middle.WHEEL_AT[2], delta=0.1)
        self.assertAlmostEqual(wheel["spin_rad_s"], explorer.WHEEL_SPIN_RAD_S)

    def test_inside_the_dreadnought_budget_with_far_meshes_that_hold(self) -> None:
        self.assertEqual(self.manifest["budget"]["class"], "dreadnought")
        self.assertLessEqual(self.manifest["budget"]["triangles"], 150_000)
        self.assertEqual(len(self.mesh["lods"]), 2, "one for the middle distance, one for afar")
        assert_far_mesh_holds(self, self.dir, self.mesh, self.hp["length_m"])

    def test_it_has_no_clear_coat_and_no_mesh_flares_edge_on(self) -> None:
        self.assertEqual(COAT["share"], 0.0)
        meshes = [p["mesh"] for p in self.manifest["pieces"].values()]
        self.assertTrue(all(s["coat"] == COAT and s["glint"] == GLINT for m in meshes for s in (*m["surfaces"], *(s for lod in m["lods"] for s in lod["surfaces"]))))

    def test_the_walls_at_the_cuts_stand_inside_the_hull(self) -> None:
        assert_walls_inside(self, self.dir, cap.all_modules(explorer.spec()))

    def test_the_files_the_game_draws_do_not_flicker(self) -> None:
        near = list(zip(("interior_file", "file"), map(soup, self.drawn()), strict=True))
        self.assertEqual(hull_gates.flicker_scan({"LOD0": near}), {"LOD0": []})


class ExplorerLayoutTests(unittest.TestCase):
    def test_the_spec_has_no_problems(self) -> None:
        self.assertEqual(cap.problems(explorer.spec()), [])

    def test_the_outline_is_the_source_models_and_a_wrong_hull_fails(self) -> None:
        tris, shells = source.reference()
        model = without_middle(tris[np.isin(shells, [e["id"] for e in source.entries()])])
        drawn = [(e["name"], p[..., :3]) for e, p in source.drawn()]
        score = lambda *without: compare.compare_shapes(model, without_middle(np.concatenate([p for n, p in drawn if n not in without])), source.LENGTH_M)  # noqa: E731
        whole = score()
        for view, s in whole.views.items():
            self.assertGreaterEqual(s.iou, MIN_IOU, view)
        for side, ratio in whole.ratios.items():
            self.assertAlmostEqual(ratio, 1.0, delta=0.01, msg=side)
        for view, missing in {"side": ("fin",), "front": ("panel",), "top": ("panel",)}.items():
            self.assertLess(score(*missing).views[view].iou, whole.views[view].iou - CONTROL_MARGIN, f"the {view} view must see what is missing")

    def test_no_solid_stands_in_a_launch_lane(self) -> None:
        """A Starfury's box all the way down each lane and a hundred meters out stays a meter clear of every collision solid."""
        shapes = [s for m in explorer.modules() for s in m.shapes]
        lanes = np.array([(x + lane + dx, y - hull.BAY_IN[3][1] / 3.0 - 4.0 + dy, z) for x, y in hull.BAYS.values() for lane in hull.LANES for dx in (-5.0, 5.0) for dy in (-3.0, 3.0)
                          for z in np.arange(hull.BAY_Z[0] - 100.0, hull.BAY_Z[0] + hull.LANE_RUN_M + 6.0, 2.0)])  # fmt: skip
        self.assertGreater(float(collision.gaps(shapes, lanes).min()), 1.0)

    def test_every_part_of_the_middle_is_a_closed_shell(self) -> None:
        for name, p in (*middle.wheel(), *middle.collar(), *middle.vanes()):
            self.assertEqual(source.open_loops(p[..., :3]), [], name)

    def test_the_far_outline_reads_the_same_as_the_whole_box_scan(self) -> None:
        """Every pixel middle of a long thin triangle, against the plain test of its whole box."""
        from tools.procgen.core import silhouette  # noqa: PLC0415

        rng = np.random.default_rng(3)
        tri = np.concatenate([rng.uniform(0.0, 64.0, (200, 3, 2)), np.array([[[1.0, 1.0], [62.0, 60.0], [62.5, 60.2]], [[4.5, 9.5], [40.5, 9.5], [20.0, 9.5]]])])
        got = np.zeros((64, 64), dtype=bool)
        silhouette._fill(got, tri)
        y, x = np.mgrid[0:64, 0:64] + 0.5
        want = np.zeros((64, 64), dtype=bool)
        for a, b, c in tri:
            e = [(q[0] - p[0]) * (y - p[1]) - (q[1] - p[1]) * (x - p[0]) for p, q in ((a, b), (b, c), (c, a))]
            box = (x > min(a[0], b[0], c[0]) - 1) & (x < max(a[0], b[0], c[0]) + 1)
            want |= box & (np.all([k >= 0 for k in e], axis=0) | np.all([k <= 0 for k in e], axis=0))
        self.assertTrue(np.array_equal(got[10:], want[10:]))
        self.assertGreater(int(want.sum()), 1000)

    def test_the_structure_is_blotchy_metal_and_the_panels_are_paint(self) -> None:
        """Every finished module exists, its finish varies within its numbers, and only the structure is half metal."""
        fields = {key: m.params["field"] for key, m in finish.finishes()}
        self.assertLessEqual(set(fields), {m.name for m in explorer.modules()})
        p = np.random.default_rng(5).uniform((-340.0, -260.0, 430.0), (-220.0, 260.0, 1440.0), (20_000, 3))
        n, given = np.tile((-1.0, 0.0, 0.0), (len(p), 1)), np.full(len(p), 0.7)
        rough, metal = fields["blocks"](p, n, given, 0.1 * given)
        look = finish.LOOK
        self.assertGreater(float(np.ptp(rough)), 0.8 * (look.skin.rough[0] - look.skin.rough[1]))
        self.assertTrue(np.all((rough <= look.skin.rough[0] + 1e-9) & (rough >= look.skin.rough[1] - 1e-9)))
        self.assertGreater(float(metal.mean()), 0.3)
        rough, metal = fields["panels_l"](p, n, given, 0.1 * given)
        self.assertLess(float(metal.mean()), 0.2)
        self.assertGreater(float(rough.std()), 0.05)

    def test_each_name_stands_in_the_light_of_a_lamp_over_it(self) -> None:
        pools = [name for name, m in marks.markings(trims(), LIGHTS) if name.startswith("panels") and m.kind == "flood" and m.params["centre"][1] > 0.0]
        self.assertEqual(sorted(pools), ["panels_l", "panels_r"], "one a side")
        for side, sign in (("r", 1.0), ("l", -1.0)):
            (mark,) = marks.points_on(LIGHTS)(f"panels_{side}")
            glow = mark.params["glow"]
            at = np.array([[x, 0.0, 0.0] for x in (0.0, 60.0, -60.0, 160.0)])
            pool = flood_light(at, np.ones((4, 3)), glow, FLOOD_GREY)[:, 0] * glow["strength"]
            self.assertTrue(0.4 < pool[0] < 0.6, "clear on its middle, not glaring")
            self.assertAlmostEqual(float(pool[1]), float(pool[2]), places=3, msg="as much to the one end as to the other")
            self.assertTrue(0.25 < pool[1] / pool[0] < 0.7 and pool[3] < 0.1, "falling off along it, never an even sign")
            self.assertGreater(glow["lamp"][2], 30.0, "the lamp stands well off the panel")
            self.assertGreater(glow["lamp"][1], 0.5 * marks.NAME_HEIGHT_M + 10.0, "and over the name")
            self.assertGreater(sign * mark.position[0], 0.0)
        lamps = marks.lamps(ea_explorer().style)
        self.assertLess(sum(len(m.part.mesh.faces) for m in lamps) * 2, 100, "a few triangles")
        self.assertFalse(any(m.shapes for m in lamps), "shots pass through the arm")
        self.assertLessEqual({m.name for m in lamps}, {m.name for m in explorer.modules()})

    def test_registered_and_its_source_is_fetched(self) -> None:
        self.assertEqual(source.missing(), "", "the model is in git under LFS: CI's jobs fetch it")
        self.assertIs(ASSETS[explorer.ASSET_ID], explorer.build)
        self.assertIn(explorer.ASSET_ID, BUILD_ALONE, "4 096 px atlases: built alone")
        self.assertIn(explorer.ASSET_ID, PEAK_MB)
        self.assertIs(NEEDS_SOURCE[explorer.ASSET_ID], explorer.missing)
        self.assertEqual(hull.CRAFT_PER_BAY, 12)


if __name__ == "__main__":
    unittest.main()
