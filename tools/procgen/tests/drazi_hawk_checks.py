"""What the two Drazi cruisers, the Sunhawk and the Warbird, are both held to: their hulls, seats and sections are one code
(``parts/drazi_hawk_hull.py``). Each ship's test mixes these into a ``unittest.TestCase`` and adds what is its own."""

from __future__ import annotations

import json
from types import ModuleType

import numpy as np

from tools.procgen.assets import ASSETS, NEEDS_SOURCE, PEAK_MB
from tools.procgen.core import capital as cap
from tools.procgen.core import loadout, shell_close
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.core.image import read_png
from tools.procgen.tests import beam_checks
from tools.procgen.tests.build_cache import shared_build
from tools.procgen.tests.mesh_checks import assert_far_mesh_holds
from tools.refview import compare, hull_gates

TEST_OPTIONS = {"atlas_px": 1024, "detail_px": 128, "spacing": 1.5}
SECTIONS = ("nose", "bridge", "waist", "after", "stern", "pod_low", "pod_r", "pod_l", "wing_r", "wing_l", "gun_pod_r", "gun_pod_l")
MIN_IOU, CONTROL_MARGIN = 0.98, 0.05


class HawkBuildChecks:
    """What the built asset of either ship is held to. ``asset`` is its generator module; the rest are its measures."""

    asset: ModuleType
    size_m: tuple[float, float, float]
    unit: float  # its length against the 197 m the shared places are written for
    covered: float = 0.97

    @classmethod
    def setUpClass(cls) -> None:
        super().setUpClass()
        cls.dir = shared_build(cls.asset.ASSET_ID, cls.asset.build, options=TEST_OPTIONS).out_dir
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.mesh = cls.manifest["pieces"][cap.HULL_PIECE]["mesh"]
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))

    def test_size_sections_and_collision(self) -> None:
        manifest_io.validate_manifest(self.manifest)
        for key, want in zip(("length", "span", "height"), self.size_m, strict=True):
            self.assertAlmostEqual(self.manifest["dimensions_m"][key], want, delta=0.3, msg=key)
        self.assertEqual(sorted(s["name"] for s in self.manifest["sections"]), sorted(SECTIONS))
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.manifest["sections"]), 1.0, places=9)
        self.assertEqual({s["name"] for s in self.manifest["sections"] if s.get("blast_energy_j", 0.0) > 0.0}, {"waist", "after"})
        self.assertGreater(self.manifest["collision"]["coverage"]["covered"], self.covered)

    def test_its_guns_are_the_loadouts_and_stand_on_their_seats(self) -> None:
        self.assertEqual(loadout.problems(self.hp, json.loads(loadout.LOADOUTS.read_text(encoding="utf-8")), self.asset.ASSET_ID), [])
        self.assertEqual(hull_gates.mounts_off_seats(self.hp, ("beam", "turret", "missile"), 0.15), [])
        self.assertEqual(hull_gates.doubled_seats(self.hp), [])

    def test_the_three_fuselage_barrels_are_one_beam(self) -> None:
        (beam,) = [w for w in self.hp["weapons"] if w["kind"] == "beam"]
        self.assertEqual((beam["section"], tuple(beam["forward"]), beam["arc_deg"], beam["crosses_ahead"]), ("nose", (0.0, 0.0, -1.0), 0.0, True))
        starboard, port = beam["more_tips"]
        self.assertAlmostEqual(beam["position"][0], 0.0, places=6)
        self.assertGreater(starboard[0], 10.0 * self.unit)
        np.testing.assert_allclose(port, np.array(starboard) * (-1.0, 1.0, 1.0), atol=0.02)
        self.assertGreater(starboard[1], beam["position"][1] + 5.0 * self.unit)

    def test_twelve_racks_round_the_waist_fire_outward(self) -> None:
        racks = [w for w in self.hp["weapons"] if w["kind"] == "missile"]
        self.assertEqual((len(racks), {r["section"] for r in racks}), (12, {"waist"}))
        ways = np.array([r["forward"] for r in racks])
        self.assertTrue(np.allclose(ways[:, 2], 0.0))
        apart = np.diff(np.sort(np.degrees(np.arctan2(ways[:, 1], ways[:, 0]))))
        self.assertGreater(float(apart.min()), 10.0, "each its own way")

    def test_the_stern_is_the_drive_and_the_pods_nozzles_are_jets(self) -> None:
        (drive,) = self.hp["engines"]
        self.assertEqual((drive["section"], drive["share"], drive["exhaust"]), ("stern", 1.0, [0.0, 0.0, 1.0]))
        jets = self.hp["jets"]
        self.assertEqual(sorted(j["section"] for j in jets), ["pod_l", "pod_l", "pod_low", "pod_low", "pod_r", "pod_r"])
        self.assertAlmostEqual(sum(j["position"][0] for j in jets), 0.0, places=2)
        self.assertEqual((self.hp["bays"], self.hp.get("cradles", []), self.hp.get("docking_ports", []), self.hp.get("jump_point")), ([], [], [], None))

    def test_inside_the_cruiser_budget_with_a_far_mesh_that_holds(self) -> None:
        budget = self.manifest["budget"]
        self.assertEqual(budget["class"], "cruiser")
        px, drawn = self.asset.ATLAS_PX, self.mesh["map_px"]
        sizes = ((px, 1024), (drawn["albedo"], TEST_OPTIONS["detail_px"]))
        want = [count([p], tile, p // 2, [p // 2], [p]) for p, tile in sizes for count in (texture_mb, low_set_mb)]
        self.assertEqual(over_budget("cruiser", budget["triangles"], *want[:2]), [], "at the size the game's build has")
        self.assertEqual((budget["texture_mb"], budget["texture_mb_low"]), tuple(round(mb, 2) for mb in want[2:]), "and this small build counts its maps the same way")
        assert_far_mesh_holds(self, self.dir, self.mesh, self.hp["length_m"])

    def test_the_maps_are_small_where_they_hold_little_and_the_color_is_clean(self) -> None:
        name, px = self.asset.ASSET_ID, TEST_OPTIONS["atlas_px"]
        for key, high, low in (("albedo", 1, 2), ("orm", 1, 2), ("emissive", 1, 2), ("normal", 2, 4)):
            self.assertEqual([read_png(self.dir / f"{name}_{key}{end}.png").shape[0] for end in ("", "_low")], [px // high, px // low], key)
        self.assertEqual(read_png(self.dir / f"{name}_band.png").shape[0], px // 2)
        fine = {p.name for p in self.dir.glob("*.png.import") if "compress/high_quality=true" in p.read_text(encoding="utf-8")}
        self.assertEqual(fine, {f"{name}_albedo.png.import"}, "the full set's color alone")

    def test_an_option_builds_every_map_at_full_size(self) -> None:
        (lean,), (full,) = self.asset.spec().pieces, self.asset.spec(full_maps=True).pieces
        self.assertEqual((lean.normal_shrink, lean.band_shrink, lean.fine_color), (2, 2, True))
        self.assertEqual((full.normal_shrink, full.band_shrink, full.fine_color, full.atlas_px), (1, 1, False, lean.atlas_px))


class HawkLayoutChecks:
    """What either ship's modules are held to, unbuilt. ``hull`` and ``source`` are its part modules, ``lit`` the module of its drive's light."""

    asset: ModuleType
    hull: ModuleType
    source: ModuleType
    lit: str

    @classmethod
    def setUpClass(cls) -> None:
        super().setUpClass()
        cls.spec = cls.asset.spec()
        cls.modules = {m.name: m for m in cap.all_modules(cls.spec)}

    def test_the_spec_has_no_problems(self) -> None:
        self.assertEqual(cap.problems(self.spec), [])

    def test_its_beam_starts_on_the_hull(self) -> None:
        self.assertEqual(beam_checks.check(self, self.asset.ASSET_ID, list(self.modules.values())), 3, "a muzzle for each barrel")

    def test_every_shell_is_closed(self) -> None:
        for part, shells in self.source.shells().items():
            for k, shell in enumerate(shells):
                self.assertEqual(shell_close.open_edges(shell[..., :3]), 0, f"{part} {k}")

    def test_only_the_stern_light_is_drawn_in_the_drives_material(self) -> None:
        drive = {name for name, m in self.modules.items() if any("_drive" in x.name for x in m.part.mesh.materials)}
        self.assertEqual(drive, {self.lit})

    def test_the_outline_is_the_source_models_and_a_wrong_hull_fails(self) -> None:
        model = self.source.reference()[0]
        faces = {name: m.part.mesh.vertices[m.part.mesh.faces] for name, m in self.modules.items()}
        score = lambda without=(): compare.compare_shapes(model, np.concatenate([f for n, f in faces.items() if n not in without]), self.hull.LENGTH_M)  # noqa: E731
        whole = score()
        for view, s in whole.views.items():
            self.assertGreaterEqual(s.iou, MIN_IOU, view)
        for side, ratio in whole.ratios.items():
            self.assertAlmostEqual(ratio, 1.0, delta=0.01, msg=side)
        for view, missing in {"side": ("pod_low",), "front": ("gun_pod_r",), "top": ("gun_pod_r", "wing_r")}.items():
            self.assertLess(score(missing).views[view].iou, MIN_IOU - CONTROL_MARGIN, f"the {view} view must see what is missing")

    def test_no_two_faces_lie_in_one_plane_and_flicker(self) -> None:
        parts = [(name, m.part.mesh) for name, m in self.modules.items()]
        self.assertEqual(hull_gates.flicker_scan({"L": parts})["L"], [])

    def test_registered_and_its_source_is_fetched(self) -> None:
        self.assertEqual(self.source.missing(), "", "the model is in git under LFS: CI's jobs fetch it")
        self.assertIs(ASSETS[self.asset.ASSET_ID], self.asset.build)
        self.assertIn(self.asset.ASSET_ID, PEAK_MB)
        self.assertIs(NEEDS_SOURCE[self.asset.ASSET_ID], self.asset.missing)


__all__ = ["HawkBuildChecks", "HawkLayoutChecks"]
