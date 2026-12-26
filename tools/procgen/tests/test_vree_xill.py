"""``vree_xill`` (500 m): the Vree Xill on the capital framework, drawn with its source model's own faces (under Git LFS;
docs/assets-capital/ships/vree_xill.md). The import's repairs (every body closed and wound right), the three pieces that turn about one
upright and their directions, the battery's seats and its downward aim, the drive's light on the lanes, sections, collision, the class
budget, the far mesh, the outline against the source model, and no flicker or bleed."""

from __future__ import annotations

import json
import tempfile
import unittest
from collections import Counter
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS, NEEDS_SOURCE, PEAK_MB
from tools.procgen.assets import vree_xill as xill
from tools.procgen.core import capital as cap
from tools.procgen.core import collision as col
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core import stl_clean
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.core.context import BuildContext
from tools.procgen.parts import capital as cp
from tools.procgen.parts import vree_xill_hull as hull
from tools.procgen.parts import vree_xill_rim as rim
from tools.procgen.parts import vree_xill_source as source
from tools.procgen.tests.budget_table import read_budgets
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds
from tools.refview import compare, hull_gates

TEST_OPTIONS = {"atlas_px": 512, "detail_px": 128, "spacing": 5.0}  # the build itself samples every 1.7 m
SECTIONS = ("bridge", "reactor", "rim_fore_r", "rim_fore_l", "rim_aft_r", "rim_aft_l", "drive_top", "drive_belly", "battery")
MIN_IOU = 0.97  # the model's own faces are drawn, so far above the fleet's 0.90
SMALL = ("rods", "rim_blocks", "windows")


def open_edges(soup: np.ndarray) -> list[tuple[int, int]]:
    """The edges of a soup that no second face runs the other way along, or that two faces run the same way."""
    _, faces = stl_clean.welded(soup, source.WELD_M)
    ways = Counter(tuple(w) for w in np.concatenate([faces[:, [0, 1]], faces[:, [1, 2]], faces[:, [2, 0]]]).tolist())
    return [w for w, n in ways.items() if n != 1 or (w[1], w[0]) not in ways]


def volume(soup: np.ndarray) -> float:
    return float((soup[:, 0] * np.cross(soup[:, 1], soup[:, 2])).sum()) / 6.0


class VreeXillSource(unittest.TestCase):
    def test_every_body_is_closed_and_faces_out(self) -> None:
        parts = source.solids()
        whole = {k: parts[k] for k in ("core", "rim", "drive", "battery", "top_dish", *SMALL)}
        whole["lanes and their frames"] = np.concatenate([parts["frames"], parts["lanes"]])
        for name, soup in whole.items():
            self.assertEqual(open_edges(soup), [], name)
            self.assertGreater(volume(soup), 0.0, name)

    def test_nothing_of_the_model_is_left_out(self) -> None:
        kinds = {k: len(v) for k, v in source.shells().items()}
        self.assertEqual(sum(kinds.values()), 191 - 16, "the file has each of the sixteen windows twice")
        self.assertEqual((kinds["lane_top"], kinds["lane_belly"], kinds["rim_block"], kinds["rod"], kinds["window"]), (50, 50, 25, 25, 16))
        self.assertEqual(len(source.solids()["lanes"]), 400, "four faces a lane's floor")

    def test_the_turning_bodies_pass_each_other(self) -> None:
        # Along every standing wall the drive ring keeps a gap: no corner of it lies inside the core's or the rim's reach there.
        drive = source.solids()["drive"].reshape(-1, 3)
        r, y = source.reach(drive), drive[:, 1]
        self.assertGreater(float(r.min()), 100.0)
        self.assertLess(float(r.max()), 217.8)
        self.assertTrue(bool((r[(y > -19.0)] > 122.3).all()))

    def test_a_file_lfs_has_not_fetched_is_named(self) -> None:
        self.assertEqual(source.missing(), "", "the model is in git under LFS: CI's jobs fetch it")
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "model.stl"
            self.assertIn("not on this machine", source.missing(path))
            path.write_bytes(source.LFS_POINTER + b"v1\n")
            self.assertIn("git lfs pull", source.missing(path))


class VreeXillLayout(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.modules = xill.modules()
        cls.parts = [(m.name, m.part.mesh) for m in cls.modules]
        cls.points = [h for m in cls.modules for h in m.hardpoints]

    def test_the_framework_takes_it_and_it_is_registered(self) -> None:
        self.assertEqual(cap.problems(xill.spec()), [])
        self.assertIn(xill.ASSET_ID, ASSETS)
        self.assertIs(NEEDS_SOURCE[xill.ASSET_ID], xill.missing)
        self.assertIn(xill.ASSET_ID, PEAK_MB)
        self.assertLessEqual(sum(len(mesh.faces) for _, mesh in self.parts), read_budgets()["cruiser"].triangles, "even a cruiser's triangles hold it")

    def test_the_battery_turns_clockwise_and_the_drive_counterclockwise_seen_from_below(self) -> None:
        spins = {p.name: p for p in xill.PIECES if p.name != cap.HULL_PIECE}
        self.assertEqual(set(spins), {"drive", "hub"})
        ahead = np.array([0.0, 0.0, -1.0])  # a mark at the bow's side of the piece
        for name, clockwise in (("hub", True), ("drive", False)):
            piece = spins[name]
            self.assertEqual((piece.axis, piece.pivot[0], piece.pivot[2]), ((0.0, 1.0, 0.0), 0.0, source.MIDDLE_Z))
            moved = np.cross(np.array(piece.axis) * piece.spin_rad_s, ahead)
            # Seen from below with the bow up, starboard is on the left, so a mark at the top that goes clockwise goes to port.
            self.assertEqual(bool(moved[0] < 0.0), clockwise, name)

    def test_fifteen_cannons_in_the_hub_all_looking_straight_down(self) -> None:
        guns = [h for h in self.points if h.kind == cp.TURRET]
        self.assertEqual(len(guns), 15)
        seats = {tuple(h.position) for h in self.points if h.kind == cp.SEAT}
        for g in guns:
            self.assertEqual(tuple(g.forward), (0.0, -1.0, 0.0))
            self.assertIn(tuple(g.position), seats)
            self.assertLess(g.params["traverse_deg"], 45.0, "nothing level with the ship is in its swing")
            self.assertAlmostEqual(float(source.reach(g.position)), hull.CANNON_RING_M, places=2)
        turn = np.sort([float(hull.bearing(g.position)) for g in guns])
        np.testing.assert_allclose(np.diff(turn), 24.0, atol=0.01)
        self.assertEqual({m.section for m in self.modules if any(h.kind == cp.TURRET for h in m.hardpoints)}, {"battery"})
        # Each stands on the hub's skin, not in the air.
        skin = next(mesh for name, mesh in self.parts if name == "battery")
        low = skin.vertices[np.abs(skin.vertices[:, 1] - skin.vertices[:, 1].min()) < 1.0]
        self.assertAlmostEqual(float(low[:, 1].min()), hull.CANNON_Y, delta=0.8)

    def test_the_drives_light_is_the_lanes_alone_and_each_half_follows_its_engine(self) -> None:
        engines = [h for h in self.points if h.kind == cp.ENGINE]
        self.assertEqual([(e.name, float(e.position[0]), e.params["share"]) for e in engines], [("engine_top", 0.0, 0.5), ("engine_belly", 0.0, 0.5)])
        at = np.array([e.position for e in engines])
        for name, mesh in self.parts:
            lit = [k for k, material in enumerate(mesh.materials) if material.drive]
            faces = mesh.faces[np.isin(mesh.face_material, lit)]
            self.assertEqual(len(faces) > 0, name in ("lanes_top", "lanes_belly"), name)
            if len(faces):
                far = np.linalg.norm(mesh.vertices[faces].reshape(-1, 3)[:, None] - at[None], axis=2)
                self.assertEqual(set(far.argmin(axis=1)), {0 if name == "lanes_top" else 1}, name)

    def test_the_rim_carries_its_lights_in_clusters_inside_the_ships_length(self) -> None:
        places = np.array(rim.places())
        self.assertGreater(len(places), 250, "hundreds of small lights")
        turns = np.sort(places[:, 0] % 360.0)
        gaps = np.diff(turns)
        self.assertGreater(float(gaps.max()), 5.0 * float(np.median(gaps[gaps > 0.0])), "clusters with dark between them")
        for name, mesh in self.parts:
            if name.startswith("rim_lights"):
                self.assertLess(float(source.reach(mesh.vertices).max()), 0.5 * source.LENGTH_M * 1.01, name)
                self.assertFalse(any(material.drive for material in mesh.materials), "they burn whatever the drive does")

    def test_its_collision_hulls_fit_the_budget(self) -> None:
        for m in self.modules:
            col.check_budget(m.name, list(m.shapes), xill.BUDGET)

    def test_the_outline_is_the_source_models(self) -> None:
        lamps = {m.name for m in xill.light_modules()} | {name for name, _ in self.parts if name.startswith("rim_lights")}
        own = np.concatenate([mesh.vertices[mesh.faces] for name, mesh in self.parts if name not in lamps])
        found = compare.compare_shapes(source.reference(), own, source.LENGTH_M)
        for view, score in found.views.items():
            self.assertGreaterEqual(score.iou, MIN_IOU, view)
        for side, ratio in found.ratios.items():
            self.assertAlmostEqual(ratio, 1.0, delta=0.01, msg=side)

    def test_it_does_not_flicker_or_bleed(self) -> None:
        self.assertEqual(hull_gates.flicker_scan({"LOD0": self.parts})["LOD0"], [])
        self.assertEqual(hull_gates.bleed_scan(self.parts), [])

    def test_the_same_hull_every_time(self) -> None:
        first = [m.part.mesh for m in self.modules]
        for cached in (xill._drawn, source.reference, source.shells, source.solids, hull.bodies, hull.regions):
            cached.cache_clear()
        for a, b in zip(first, [m.part.mesh for m in xill.modules()], strict=True):
            np.testing.assert_array_equal(a.vertices, b.vertices)
            np.testing.assert_array_equal(a.faces, b.faces)


class VreeXillBuild(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / xill.ASSET_ID
        cls.out = xill.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def test_built_and_covered(self) -> None:
        self.assertEqual(self.out.warnings, (), "the collision covers the hull")
        manifest_io.validate_manifest(self.manifest)
        cover = self.manifest["collision"]["coverage"]
        self.assertEqual((cover["covered"], cover["within_reach"]), (1.0, 1.0))

    def test_size_and_frame(self) -> None:
        dims = self.manifest["dimensions_m"]
        for got, want in zip((dims["span"], dims["height"], dims["length"]), (500.0, 138.6, 500.0), strict=True):
            self.assertAlmostEqual(got, want, delta=0.01 * want)  # the lamps stand out a little
        self.assertAlmostEqual(self.manifest["centroid_offset"][0], 0.0, places=6, msg="its engines stand on the center line")

    def test_the_sections_and_the_pieces_that_turn(self) -> None:
        self.assertEqual(tuple(s["name"] for s in self.manifest["sections"]), SECTIONS)
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.manifest["sections"]), 1.0, places=9)
        self.assertEqual([s["name"] for s in self.manifest["sections"] if s.get("blast_energy_j", 0.0) > 0.0], ["reactor"])
        self.assertEqual(sorted(c["name"] for c in self.hp["chunks"]), sorted(SECTIONS), "each breaks off on its own")
        self.assertEqual({r["name"]: r["sections"] for r in self.hp["rotors"]}, {"drive": ["drive_top", "drive_belly"], "hub": ["battery"]})

    def test_the_battery_and_nothing_else_for_a_weapon_a_bay_or_a_jump_engine(self) -> None:
        self.assertEqual(Counter(w["weapon"] for w in self.hp["weapons"]), {hull.WEAPON: 15})
        self.assertEqual({w["section"] for w in self.hp["weapons"]}, {"battery"})
        self.assertEqual(hull_gates.mounts_off_seats(self.hp), [])
        self.assertEqual(hull_gates.doubled_seats(self.hp), [])
        self.assertEqual(self.hp["bays"], [])
        self.assertNotIn("jump_point", self.hp, "it leaves by a gate")
        self.assertEqual(sorted(light["role"] for light in self.hp["lights"]), ["beacon", "port", "starboard", "top"])

    def test_the_lanes_are_a_drive_surface_on_the_turning_ring_near_and_far(self) -> None:
        for name, piece in self.manifest["pieces"].items():
            drives = [s["name"] for s in piece["mesh"]["surfaces"] if s["name"].startswith("drive")]
            self.assertEqual(len(drives), 1 if name == "drive" else 0, name)

    def test_inside_the_budget_with_a_low_set_and_a_far_mesh(self) -> None:
        budget = self.manifest["budget"]
        atlases = [p.atlas_px for p in xill.PIECES]
        self.assertEqual(over_budget(budget["class"], budget["triangles"], texture_mb(atlases, 1024), low_set_mb(atlases, 1024)), [])
        for name in ("hull", "drive"):
            assert_far_mesh_holds(self, self.dir, self.manifest["pieces"][name]["mesh"], self.hp["length_m"])


if __name__ == "__main__":
    unittest.main()
