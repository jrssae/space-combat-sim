"""The Earth asteroid base in both forms (``ea_asteroid_base``, ``ea_asteroid_colony``) and their turrets: the size, five bays a Starfury
flies through on the military form and shut ones on the colony, collision that covers the skin, sections, guns on seats that hold them
clear of the rock and of each other, few red parts, texture memory, and the colony's use of the base's maps.

The expected numbers are typed in from docs/assets-capital/ships/ea_asteroid_base.md and data/capitals/loadouts.json.
"""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np
from PIL import Image

from tools.procgen.assets import ASSETS
from tools.procgen.assets import ea_asteroid_base as military
from tools.procgen.assets import ea_asteroid_colony as colony
from tools.procgen.core import capital as cap
from tools.procgen.core import collision as col
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.core.context import BuildContext
from tools.procgen.parts import capital as cp
from tools.procgen.parts import ea_asteroid_base_guns as guns
from tools.procgen.parts import ea_asteroid_base_shapes as rock_shapes
from tools.procgen.parts import ea_asteroid_base_source as source
from tools.procgen.tests import mesh_checks

TEST_OPTIONS = {"atlas_px": 1024, "detail_px": 128, "cover_spacing": 4.0}
WIDE_M = 185.0
STARFURY_HALF_M = (8.2, 4.2)  # half of 15.4 m by 7.5 m, with half a meter to spare
RISE_M = 1.1  # it flies this far over the bays' middle: the shuttle doors' upper hinge stands in the middle bay's floor
FORMS = {military.ASSET_ID: military, colony.ASSET_ID: colony}


def _shapes(spec: cap.CapitalSpec) -> list[col.Shape]:
    return [s for m in cp.with_twins(spec.modules) for s in m.shapes]


@unittest.skipIf(source.missing(), source.missing())
class AsteroidBaseSpecTests(unittest.TestCase):
    """What needs no build."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.specs = {name: asset.spec() for name, asset in FORMS.items()}

    def test_both_specs_are_sound_and_registered(self) -> None:
        for name, spec in self.specs.items():
            self.assertEqual(cap.problems(spec), [], name)
            self.assertIn(name, ASSETS)
            self.assertIn(f"{name}_turret", ASSETS)

    def test_its_rock_is_185_m_wide(self) -> None:
        for name, spec in self.specs.items():
            rock = np.concatenate([m.part.mesh.bounds() for m in spec.modules if m.name.startswith("rock_")])
            self.assertAlmostEqual(float(np.ptp(rock[:, 0])), WIDE_M, delta=0.02 * WIDE_M, msg=name)

    def test_a_starfury_flies_through_every_bay_of_the_base_and_none_of_the_colonys(self) -> None:
        for name, is_open in ((military.ASSET_ID, True), (colony.ASSET_ID, False)):
            shapes = _shapes(self.specs[name])
            for bay in source.FIGHTER_BAYS:
                self.assertEqual(rock_shapes.bay_is_clear(shapes, bay, *STARFURY_HALF_M, RISE_M), is_open, f"{name} {bay.name}")

    def test_no_rock_is_drawn_inside_an_open_bay(self) -> None:
        spec = self.specs[military.ASSET_ID]
        for bay in source.FIGHTER_BAYS:
            for m in (m for m in spec.modules if m.name != "hinge_upper"):  # in the floor's end, as on the model
                middles = m.part.mesh.vertices[m.part.mesh.faces].mean(axis=1)
                self.assertFalse(bool(bay.holds(middles, -2.0).any()), f"{m.name} in {bay.name}")

    def test_the_turrets_stand_clear_of_the_hull_and_of_each_other_all_round(self) -> None:
        for name, is_military in ((military.ASSET_ID, True), (colony.ASSET_ID, False)):
            hull = _shapes(self.specs[name])
            seats = guns.seats(is_military)
            self.assertEqual(len(seats), 6 if is_military else 4)
            reach = max(float(np.linalg.norm(s.points[:, [0, 2]], axis=1).max()) for ss in guns.rig_shapes(is_military).values() for s in ss)
            reach += max(0.0, float(np.hypot(guns.PIN[is_military][0], guns.PIN[is_military][2])))
            for one, other in zip(seats[::2], seats[1::2], strict=True):
                self.assertGreater(float(np.linalg.norm(np.subtract(one.at, other.at))), 2.0 * guns.PLINTH_R[is_military], name)
            for seat in seats:
                basis = cp.mount_basis(seat.up, seat.ahead)
                turn = 2.0 * np.pi * np.arange(24) / 24
                pin = guns.PIN[is_military]
                ring = np.array([[r * np.sin(a), guns.PLINTH_M + pin[1], r * np.cos(a)] for a in turn for r in np.linspace(1.0, reach, 6)])
                gaps = col.gaps([s for s in hull if not s.name.startswith("plinth")], ring @ basis.T + seat.at)
                self.assertGreater(float(gaps.min()), 0.0, f"{name} {seat.name}: its level barrels meet the hull")

    def test_the_guns_are_the_loadouts(self) -> None:
        data = loadout.read()
        for name, weapon, count in ((military.ASSET_ID, "ea_pulse_medium", 6), (colony.ASSET_ID, "civil_turret_light", 4)):
            mounts = [h for m in self.specs[name].modules for h in m.hardpoints if h.kind == cp.TURRET]
            self.assertEqual([h.params["weapon"] for h in mounts], [weapon] * count, name)
            self.assertEqual({h.params["rig"] for h in mounts}, {f"{name}_turret"})
            self.assertEqual(data["hulls"][name]["weapons"], {weapon: count})
            self.assertTrue(data["hulls"][name]["moored"])


@unittest.skipIf(source.missing(), source.missing())
class AsteroidBaseBuildTests(unittest.TestCase):
    """Both forms built small."""

    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.out, cls.manifest, cls.hp = {}, {}, {}
        for name, asset in FORMS.items():
            folder = Path(cls._tmp.name) / name
            cls.out[name] = asset.build(BuildContext(folder, seed=42, options=TEST_OPTIONS))
            cls.manifest[name] = manifest_io.read_manifest(folder)
            cls.hp[name] = json.loads((folder / "hardpoints.json").read_text(encoding="utf-8"))

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def test_the_collision_covers_the_skin(self) -> None:
        for name in FORMS:
            self.assertEqual(self.out[name].warnings, (), name)
            manifest_io.validate_manifest(self.manifest[name])
            self.assertEqual(self.manifest[name]["collision"]["coverage"]["covered"], 1.0, name)

    def test_the_halls_glow_is_a_gray_the_texture_compression_keeps(self) -> None:
        """Texture compression stores a dim red and blue in steps of 8 and green in steps of 4, so any other dim value turns green in the game."""
        for name in FORMS:
            glow = np.asarray(Image.open(Path(self._tmp.name) / name / f"{name}_emissive.png").convert("RGB")).reshape(-1, 3)
            dim = glow[(glow.max(axis=1) > 0) & (glow.max(axis=1) < 24)]
            self.assertGreater(len(dim), 0.01 * len(glow), name)
            self.assertGreater(float(np.mean(np.all(dim == 8, axis=1))), 0.9, name)

    def test_the_sections(self) -> None:
        both = {"command", "tower_aft", "shuttle_bay", "rock_keel", "rock_middle", "rock_crown"}
        for name, own in ((military.ASSET_ID, {"tower_fore", "fighter_bays"}), (colony.ASSET_ID, {"face"})):
            sections = self.manifest[name]["sections"]
            self.assertEqual({s["name"] for s in sections}, both | own)
            self.assertAlmostEqual(sum(s["hull_share"] for s in sections), 1.0, places=9)
            self.assertEqual(self.hp[name].get("engines", []), [], "a station has no engine")

    def test_its_bays_and_guns_are_listed(self) -> None:
        self.assertEqual(sorted(b["name"] for b in self.hp[military.ASSET_ID]["bays"]), [*(b.name for b in source.FIGHTER_BAYS), source.SHUTTLE_BAY.name])
        self.assertEqual([b["name"] for b in self.hp[colony.ASSET_ID]["bays"]], [source.SHUTTLE_BAY.name])
        for name in FORMS:
            self.assertEqual(loadout.problems(self.hp[name], loadout.read(), name), [])

    def test_the_rock_stands_still(self) -> None:
        for name in FORMS:
            for part in self.hp[name]["rotors"]:
                self.assertEqual(part["spin_rad_s"], 0.0)
                self.assertNotIn("swing", part)

    def test_budgets(self) -> None:
        """At the full sizes, with the rock's maps counted to each form though the game holds them once."""
        for name, asset in FORMS.items():
            spec = asset.spec()
            atlases = [p.atlas_px for p in spec.pieces]
            self.assertEqual(atlases, [2048, 2048] if name == military.ASSET_ID else [2048, 2048, 512])
            normal_px = atlases[0] // spec.pieces[0].normal_shrink
            tiles = [t.px for t in {t.name: t for t in spec.piece_tiles.values()}.values()]
            made = [size(atlases, spec.detail_px, normal_px, more_tiles_px=tiles) for size in (texture_mb, low_set_mb)]
            self.assertEqual(over_budget(asset.SHIP_CLASS, self.manifest[name]["budget"]["triangles"], *made), [], name)
            hull = [size(atlases[:1], 0, normal_px) for size in (texture_mb, low_set_mb)]
            self.assertLessEqual(hull[0], 8.1, f"{name}: the buildings' own set")
            self.assertLessEqual(hull[1], 2.1, f"{name}: the buildings' own low set")

    def test_the_colony_names_the_bases_rock_maps_and_keeps_none(self) -> None:
        folder = Path(self._tmp.name) / colony.ASSET_ID
        self.assertEqual([p.name for p in folder.glob("ea_asteroid_colony_rock_*.png")] + [p.name for p in folder.glob("ea_asteroid_colony_stone_*.png")], [])
        text = (folder / "manifest.json").read_text(encoding="utf-8")
        named = {w for w in text.replace('"', " ").split() if w.startswith("../")}
        self.assertTrue(named)
        for file in named:
            self.assertTrue((folder / file).is_file(), file)

    def test_both_rocks_are_drawn_from_one_layout_where_they_share_maps(self) -> None:
        """The colony's rock must lie on the same places of the shared atlas as the base's."""
        ours, theirs = ((Path(self._tmp.name) / n / f"{n}_rock.glb") for n in FORMS)
        self.assertTrue(np.array_equal(mesh_checks.glb_triangles(ours), mesh_checks.glb_triangles(theirs)))


if __name__ == "__main__":
    unittest.main()
