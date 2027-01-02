"""``ea_omega`` (M10-T21, Q53; D12.1; rebuilt on the four-part kit and fitted to the Agamemnon in M10-T68): the Omega-class destroyer,
as built once into files. Size, the sections and the rotating section's piece, the hull drawn in its cut plan's sections, the hardpoints
against the loadout (32 mounts, one forward bay of 32 Starfuries), the turrets on the model's own guns, collision coverage and its shape
budget, the paint and marks, and the class budget. The modules' own checks are in ``test_ea_omega_modules``, every look's spec in
``test_ea_omega_looks`` (split to stay under about 5 minutes a file, M10-T68).
"""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np
from PIL import Image

from tools.procgen.assets import ASSETS, BUILD_ALONE
from tools.procgen.assets import ea_omega as eo
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import over_budget, texture_mb, low_set_mb
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Material, Mesh
from tools.procgen.core.glb import read_glb
from tools.procgen.core.sections import SKIRT_INSET_M
from tools.procgen.parts import capital as cp
from tools.procgen.parts import ea_omega_guns as guns
from tools.procgen.tests import bay_interiors, crossing_checks
from tools.procgen.tests import omega_fixture as fx
from tools.procgen.tests.budget_table import read_budgets
from tools.procgen.tests.mesh_checks import assert_walls_inside
from tools.procgen.tests.omega_fixture import (BAYS, DRAWN_BUDGET, DRUM_SECTIONS, HEIGHT, LENGTH, MARK_CLEAR_OF_CUTS_M, MOUNTS, SECTIONS,
                                              SHAPE_BUDGET, SPAN, STARFURIES, TEST_OPTIONS)
from tools.refview import hull_gates


def setUpModule() -> None:  # noqa: N802 - unittest's hook
    fx.cache_modules()


def tearDownModule() -> None:  # noqa: N802 - unittest's hook
    fx.uncache_modules()


class OmegaBuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / "ea_omega"
        cls.out = eo.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))
        cls.offset = np.array(cls.manifest["centroid_offset"])
        cls.sections = {s["name"]: s for s in cls.manifest["sections"]}

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def authored(self, v: list[float]) -> np.ndarray:
        """A body-frame point in the generator's frame (the boom's tip at z = 0, the spine's axis on y = 0)."""
        return np.array(v) + self.offset

    def test_registered_built_alone_and_covered(self) -> None:
        self.assertIs(ASSETS["ea_omega"], eo.build)
        self.assertIn("ea_omega", BUILD_ALONE, "two 4 096 px atlases: built alone")
        self.assertEqual(self.out.warnings, (), "the collision covers the hull")
        manifest_io.validate_manifest(self.manifest)
        cover = self.manifest["collision"]["coverage"]
        self.assertEqual((cover["covered"], cover["within_reach"]), (1.0, 1.0))
        shapes = sum(len(p["shapes"]) for p in self.manifest["collision"]["pieces"])
        self.assertLess(shapes, SHAPE_BUDGET, "box hulls under the shape budget")

    def test_the_bays_are_on_the_interior_layer(self) -> None:
        """M10-T72 (Q68): its forward bay's hall out of the sun's light."""
        bay_interiors.check(self, self.dir, self.manifest, self.hp, 1)

    def test_size(self) -> None:
        dims = self.manifest["dimensions_m"]
        self.assertAlmostEqual(dims["length"], LENGTH, places=2)
        self.assertAlmostEqual(dims["span"], SPAN, delta=0.01 * SPAN)
        self.assertAlmostEqual(dims["height"], HEIGHT, delta=0.01 * HEIGHT)

    def test_the_sections_and_the_drum_piece(self) -> None:
        self.assertEqual(tuple(self.sections), SECTIONS)
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.sections.values()), 1.0, places=9)
        for name in ("fuel", "magazine", "reactor"):
            self.assertGreater(self.sections[name]["blast_energy_j"], 0.0, name)
        pieces = self.manifest["pieces"]
        self.assertEqual(list(pieces), ["hull", "drum"])
        self.assertEqual(pieces["drum"]["sections"], DRUM_SECTIONS)
        np.testing.assert_allclose(self.authored(pieces["drum"]["pivot"]), eo.om.DRUM_PIVOT, atol=1e-3)
        self.assertEqual(pieces["drum"]["axis"], [0.0, 0.0, 1.0])
        self.assertAlmostEqual(pieces["drum"]["spin_rad_s"], eo.DRUM_SPIN_RAD_S)
        self.assertEqual(self.hp["rotors"][0]["sections"], DRUM_SECTIONS)

    def test_the_mounts_and_bays_are_the_loadouts(self) -> None:
        self.assertEqual(loadout.problems(self.hp, loadout.read(), "ea_omega"), [])
        kinds: dict[str, int] = {}
        for w in self.hp["weapons"]:
            kinds[w["kind"]] = kinds.get(w["kind"], 0) + 1
        self.assertEqual(kinds, MOUNTS)
        self.assertEqual(len(self.hp["bays"]), BAYS)
        self.assertEqual(sum(b["capacity"] for b in self.hp["bays"]), STARFURIES)
        # The one bay faces the bow from the command block's fore face, above the retro thrusters (the maintainer, 2026-11-21).
        bay = self.hp["bays"][0]
        self.assertEqual(bay["section"], "bow")
        np.testing.assert_allclose(bay["forward"], [0.0, 0.0, -1.0], atol=1e-6, err_msg="it launches forward")
        exit_at = self.authored(bay["exit"])
        self.assertAlmostEqual(exit_at[2], eo.om.BAY_MOUTH_Z, places=3, msg="its mouth in the fore face")
        self.assertAlmostEqual(exit_at[0], 0.0, places=3)
        retros = [m for m in cp.with_twins(eo.modules()) if m.name.startswith("retro_")]
        self.assertEqual(len(retros), 2, "two oval retro thrusters")
        retro_top = max(float(m.part.mesh.bounds()[1][1]) for m in retros)
        self.assertGreater(eo.om.BAY_Y - 0.5 * eo.om.BAY_MOUTH[1], retro_top, "the mouth above the retro thrusters")
        self.assertNotIn(bay["section"], DRUM_SECTIONS, "the drum's rims have no bays")

    def test_the_bow_pods_guns_cross_ahead_clear_of_its_own_hull(self) -> None:
        pods = ["beam_fore_l", "beam_fore_r", "pulse_bow_l", "pulse_bow_r"]
        crossing_checks.check(self, self.dir, self.manifest, self.hp, pods, limited=pods)
        at = {w["name"]: w for w in self.hp["weapons"]}
        for side in "lr":
            beam, pulse = at[f"beam_fore_{side}"], at[f"pulse_bow_{side}"]
            self.assertEqual((pulse["weapon"], pulse["section"], beam["section"]), ("ea_pulse_medium", "bow", "bow"))
            for mount, muzzle in ((pulse, eo.pods.PULSE_MUZZLE), (beam, eo.pods.BEAM_MUZZLE)):
                np.testing.assert_allclose(self.authored(mount["position"]) * (1.0 if side == "r" else -1.0, 1.0, 1.0), muzzle, atol=2e-3, err_msg="each gun at its own barrel's tip")

    def test_each_bow_housing_has_the_larger_barrel_on_top(self) -> None:
        """The pulse cannon's barrel stands over the beam's and is the thicker, the same on both sides, and each barrel's mouth is open."""
        built = {m.name: m.part.mesh.vertices[m.part.mesh.faces] for m in cp.with_twins(eo.modules()) if m.name.startswith("bow_guns_")}
        self.assertEqual(sorted(built), ["bow_guns_l", "bow_guns_r"])
        np.testing.assert_allclose(np.sort((built["bow_guns_l"] * (-1.0, 1.0, 1.0)).reshape(-1, 3), 0), np.sort(built["bow_guns_r"].reshape(-1, 3), 0), atol=0.25,
                                   err_msg="the port housing is the starboard one mirrored")  # flush faces are set back a little, a side each
        reach = {}
        for name, muzzle in (("pulse", eo.pods.PULSE_MUZZLE), ("beam", eo.pods.BEAM_MUZZLE)):
            c = built["bow_guns_r"].mean(1)
            lip = c[np.abs(c[:, 2] - muzzle[2]) < 0.3]
            off = np.hypot(lip[:, 0] - muzzle[0], lip[:, 1] - muzzle[1])
            off = off[off < 9.0]
            self.assertGreater(float(off.min()), 1.5, f"{name}: nothing closes the muzzle")
            reach[name] = float(off.max())
        self.assertGreater(eo.pods.PULSE_MUZZLE[1], eo.pods.BEAM_MUZZLE[1])
        self.assertGreater(reach["pulse"], 2.0 * reach["beam"])

    def test_turrets_only_on_the_models_own_guns(self) -> None:
        # The maintainer, 2026-12-03: every turret on a gun house the Agamemnon shows, none on a painted mark, none drawn twice.
        self.assertEqual(len(self.hp["seats"]), 14, "the twelve gun houses and the bow pods' two muzzles")
        self.assertEqual(hull_gates.mounts_off_seats(self.hp), [], "every turret's pivot on its house's ring")
        self.assertEqual(hull_gates.doubled_seats(self.hp), [])
        self.assertEqual(hull_gates.mounts_on_marks(self.hp), [], "no mount on the name board, an emblem or a sticker")
        built = cp.with_twins(eo.modules())
        for seat in guns.seats():
            house = np.array(max(seat.pieces, key=guns._volume), dtype=float)
            for sx in (1.0, -1.0):
                at = guns.mount_at(seat) * (sx, 1.0, 1.0)
                lo = np.minimum(house[0:3] * (sx, 1.0, 1.0), house[3:6] * (sx, 1.0, 1.0)) + 0.5
                hi = np.maximum(house[0:3] * (sx, 1.0, 1.0), house[3:6] * (sx, 1.0, 1.0)) - 0.5
                own = [m.name for m in built if any(h.kind == cp.SEAT and np.allclose(h.position, at, atol=1e-3) for h in m.hardpoints)]
                self.assertEqual(len(own), 1, f"{seat.name} at x {sx:+.0f}: one gun drawn on the house")
                for m in built:
                    if m.name in own or m.name.startswith(eo.CARRIERS):  # a carrier's 5 cm blocks hold mounts sharing the gun
                        continue
                    c = m.part.mesh.vertices[m.part.mesh.faces].mean(1)
                    inside = int(np.all((c > lo) & (c < hi), axis=1).sum())
                    self.assertEqual(inside, 0, f"{m.name} draws {inside} faces inside {own[0]}'s house: a second turret on it")

    def test_the_forward_thrusters_stay_open_near_and_far(self) -> None:
        """Near and at the nearer far level no face is drawn across an oval's mouth, and at every level what shows there is painted dark (the
        far mesh is too coarse for the slot, half a pixel wide where it takes over: there the paint alone keeps it open)."""
        for level in ("", "_mid", "_far"):
            tris, uv = [], []
            for p in read_glb(self.dir / f"ea_omega{level}.glb").primitives:
                corners = p.indices.reshape(-1, 3)
                tris.append(p.positions[corners] + self.offset)
                uv.append(p.uv[corners])
            tris, uv = np.concatenate(tris), np.concatenate(uv)
            paint = np.asarray(Image.open(self.dir / f"ea_omega{level}_albedo.png").convert("L"), dtype=float)

            def look(x: float, y: float) -> float:
                _, face, share = fx.first_face_aft(tris, x, y)
                u, v = share @ uv[face] % 1.0
                return float(paint[int(v * paint.shape[0]), int(u * paint.shape[1])])

            for x in (-fx.OVAL_X, fx.OVAL_X):
                if level != "_far":
                    for y in fx.OVAL_LOOKS_Y:
                        self.assertGreater(fx.first_face_aft(tris, x, y)[0], fx.OVAL_MOUTH_Z + 20.0, f"level {level or 'near'}: the oval at {x}, {y} is open")
                # Against its own rim: this build's small texture mixes some of the hull's gray into the slot. A closed mouth reads as its rim.
                slot, rim = (float(np.median([look(x + aside, y) for y in fx.OVAL_LOOKS_Y for aside in at])) for at in ((-2.0, 0.0, 2.0), fx.OVAL_RIM))
                self.assertLess(slot, 0.75 * rim, f"level {level or 'near'}: the oval at {x} is dark")

    def test_every_drum_piece_turns_with_the_drum(self) -> None:
        # The maintainer, 2026-12-03: the lattice on the drum's fore face sat in the fixed hull and stood still while the drum turned.
        z0, z1 = eo.om.DRUM_Z
        depth = lambda p: np.minimum(p[:, 2] - z0, z1 - p[:, 2])  # noqa: E731 - the drum's swept volume, generator frame
        parts = [(m.name, m.section, m.part.mesh.vertices[m.part.mesh.faces]) for m in cp.with_twins(eo.modules())]
        self.assertEqual(hull_gates.rotor_strays(parts, DRUM_SECTIONS, depth), [])
        for name in ("ea_omega.glb", "ea_omega_far.glb"):  # the fixed hull as drawn, near and far, draws nothing the drum sweeps
            mesh = read_glb(self.dir / name).primitives
            tris = np.concatenate([p.positions[p.indices.reshape(-1, 3)] for p in mesh]) + self.offset
            self.assertEqual(int((depth(tris.mean(1)) > hull_gates.ROTOR_TOLERANCE_M).sum()), 0, name)
        s = eo.style().style
        turned = [m for m in eo._drum(s, eo.REST_DRUM_DEG + 45.0) if m.name.startswith("collar_fittings_hangar")]
        rest = {m.name: m for m in eo._drum(s, eo.REST_DRUM_DEG) if m.name.startswith("collar_fittings_hangar")}
        self.assertEqual(sorted(m.name for m in turned), sorted(rest), "the lattice is the drum's")
        for m in turned:
            self.assertFalse(np.allclose(m.part.mesh.vertices, rest[m.name].part.mesh.vertices), f"{m.name} turns with the drum")

    def test_the_hull_is_drawn_in_its_cut_plan_sections(self) -> None:
        # M10-T68's cut plan (the maintainer, 2026-12-03): four sections cut on joints, the drum whole, no mark near a cut.
        whole = self.manifest["pieces"]["hull"]["mesh"]
        listed = whole["sections"]
        self.assertEqual([s["name"] for s in listed], list(eo.HULL_SLICES))
        self.assertEqual(hull_gates.section_joins(listed), [])
        assert_walls_inside(self, self.dir, eo.modules())
        planes = [z - float(self.offset[2]) for z in eo.HULL_SLICE_Z]
        np.testing.assert_allclose([s["z1"] for s in listed[:-1]], planes, atol=1e-3)
        self.assertNotIn("sections", self.manifest["pieces"]["drum"]["mesh"], "the drum turns as one")
        cut = sum(int(s["triangles"]) for s in listed)
        self.assertTrue(whole["triangles"] <= cut <= 1.02 * whole["triangles"], f"{cut} triangles cut from {whole['triangles']}")
        grey = (Material("grey", (0.5, 0.5, 0.5)),)
        drawn = []
        for s in listed:
            prims = read_glb(self.dir / s["file"]).primitives
            tris = np.concatenate([q.positions[q.indices.reshape(-1, 3)] for q in prims]) + np.array(s["origin"])
            # The skirts (walls in the cut planes, behind the hull, seen only through a crack) overlap each other by design.
            skirt = np.zeros(len(tris), dtype=bool)
            for z in planes:
                for side in (-1.0, 1.0):
                    skirt |= np.abs(tris[:, :, 2] - (z + side * SKIRT_INSET_M)).max(1) < 1e-3
            self.assertEqual(int(skirt.sum()), int(s["skirt_triangles"]), f"{s['name']}: only its skirts lie in a cut plane")
            hull = tris[~skirt]
            drawn.append((s["name"], Mesh(hull.reshape(-1, 3), np.arange(3 * len(hull)).reshape(-1, 3), np.zeros(len(hull), dtype=int), grey)))
        for s in listed:  # the halls' faces, drawn on the interior layer, against the sections round them (M10-T68)
            if s.get("interior_file"):
                inner = self._drawn(s["interior_file"], s["origin"])
                drawn.append((f"{s['name']}_in", Mesh(inner.reshape(-1, 3), np.arange(3 * len(inner)).reshape(-1, 3), np.zeros(len(inner), dtype=int), grey)))
        self.assertEqual(hull_gates.cut_plane_flicker(drawn, planes), [])
        self.assertEqual(hull_gates.flicker_scan({"sections": drawn})["sections"], [])
        for mark in self.hp["marks"]:
            gap = min(abs(float(mark["position"][2]) - z) for z in planes)
            self.assertGreater(gap, MARK_CLEAR_OF_CUTS_M, f"{mark['name']} is {gap:.1f} m from a cut")

    def test_the_bay_hall_is_clear_closed_and_as_deep_as_the_agamemnons(self) -> None:
        """The maintainer, 2026-12-03: seen from inside the bay, nothing of the hull stands in the hall (the sections' skirts hung
        across it at the bow cut, a striped frame), no gap shows space through its walls, and the hall runs 220 m to its back
        wall, the Agamemnon's (z 413); drawn in sections near and whole for the far proxy."""
        bay = self.hp["bays"][0]
        mesh = self.manifest["pieces"]["hull"]["mesh"]
        listed = mesh["sections"]
        planes = [z - float(self.offset[2]) for z in eo.HULL_SLICE_Z]
        centre, _, half = hull_gates.hall_box(bay)
        by_cuts = [[x, centre[1] + y, z + dz] for z in planes if abs(z - centre[2]) < half[2] for dz in (-1.0, 1.0)
                   for x in (-25.0, 0.0, 25.0) for y in (-10.0, 10.0)]
        self.assertTrue(by_cuts, "the bow cut crosses the hall")
        sliced = (np.concatenate([self._drawn(s["file"], s["origin"]) for s in listed]),
                  np.concatenate([self._drawn(s["interior_file"], s["origin"]) for s in listed if s.get("interior_file")]))
        whole = (self._drawn(mesh["file"], [0.0, 0.0, 0.0]), self._drawn(mesh["interior_file"], [0.0, 0.0, 0.0]))
        for name, (hull, inner) in (("sections", sliced), ("whole", whole)):
            drawn = np.concatenate([hull, inner])
            self.assertEqual(hull_gates.hall_strays(hull, bay), 0, f"{name}: hull faces standing in the hall")
            self.assertEqual(hull_gates.hall_leaks(drawn, bay, origins=by_cuts), [], f"{name}: space seen through the hall's walls")
            self.assertAlmostEqual(hull_gates.hall_depth(drawn, bay), eo.om.BAY_DEPTH, delta=0.5, msg=f"{name}: the hall's depth")

    def _drawn(self, file: str, origin: list[float]) -> np.ndarray:
        """A built glb's triangles in the body frame (a section's at its origin)."""
        prims = read_glb(self.dir / file).primitives
        return np.concatenate([q.positions[q.indices.reshape(-1, 3)] for q in prims]) + np.asarray(origin, dtype=float)

    def test_engines_and_lights(self) -> None:
        self.assertEqual(len(self.hp["engines"]), 4)
        self.assertAlmostEqual(sum(e["share"] for e in self.hp["engines"]), 1.0)
        for e in self.hp["engines"]:
            self.assertAlmostEqual(self.authored(e["position"])[2], eo.om.ENGINE_MOUTH_Z, places=3)
        self.assertEqual(hull_gates.painted_engine_light(self.dir, self.hp), {}, "its nozzles are dark until the game lights them")
        roles = sorted(light["role"] for light in self.hp["lights"])
        self.assertEqual(roles, ["bay"] * BAYS + ["beacon"] * 6 + ["flood"] * 4 + ["port", "starboard"] + ["tip"] * 4 + ["top"],
                         "one red light in each bay, beacons at the keel, the stern, the three tips and the bow, a flood over each name and under each emblem, "
                         "a lamp on each of the bay's four posts")
        bay_lights = {light["name"]: light for light in self.hp["lights"] if light["role"] == "bay"}
        for bay in self.hp["bays"]:
            light = bay_lights[f"{bay['name']}_light"]
            self.assertEqual(light["section"], bay["section"])
            self.assertNotIn("craft", light, "a bay's craft and capacity are its launch point's alone")
        port = next(light for light in self.hp["lights"] if light["role"] == "port")
        self.assertLess(port["position"][0], 0.0, "red to port")

    def test_its_two_ovals_are_its_braking_engines(self) -> None:
        self.assertEqual([r["name"] for r in sorted(self.hp["retros"], key=lambda r: -r["position"][0])], ["retro_r", "retro_l"])
        for retro, (at, ahead, width, height) in zip(sorted(self.hp["retros"], key=lambda r: -r["position"][0]), eo.om.THRUSTER_MOUTHS, strict=True):
            np.testing.assert_allclose(self.authored(retro["position"]), at, atol=1e-3)
            np.testing.assert_allclose(retro["exhaust"], ahead, atol=1e-6)
            self.assertEqual((retro["section"], retro["share"]), ("fuel", 0.5))
            np.testing.assert_allclose(retro["throat"]["half_m"], (0.5 * width, 0.5 * height))
            self.assertTrue(retro["throat"]["slot"])

    def test_each_shield_wears_the_name_letter_on_its_lower_panel(self) -> None:
        marks = {m["name"]: m for m in self.hp["marks"]}
        stickers = [f"mark_sticker_{block}_{side}" for block in ("aft", "fore") for side in ("l", "r")]
        self.assertEqual(sorted(marks), sorted(["mark_emblem_l", "mark_emblem_r", "mark_initial_l", "mark_initial_r", "mark_name_l", "mark_name_r",
                                                 *stickers, "mark_x_l", "mark_x_r", "mark_x_roof"]))
        right, left = marks["mark_initial_r"], marks["mark_initial_l"]
        self.assertEqual((right["text"], right["section"], right["height_m"]), ("initial", "bow", eo.om.MARK_HEIGHT_M))
        self.assertGreater(right["normal"][0], 0.9, "the starboard letter faces outward")
        self.assertAlmostEqual(left["position"][0], -right["position"][0], places=3)
        self.assertAlmostEqual(left["normal"][0], -right["normal"][0], places=3)
        self.assertLess(self.authored(right["position"])[1], -120.0, "at the bottom of the shield, on the leaning panel")
        self.assertAlmostEqual(float(np.dot(right["normal"], right["up"])), 0.0, places=3)
        self.assertGreater(right["up"][1], 0.9, "the letter stands upright")
        atlas = self.hp["mark_atlas"]
        self.assertTrue((self.dir / atlas["file"]).is_file())
        self.assertTrue((self.dir / (atlas["file"] + ".import")).is_file())

    def test_the_paint_after_the_stills_and_the_agamemnon(self) -> None:
        """M10-T68: the name on its board high on each shield's vertical panel, the emblem under it, the warning stickers as
        pictures, the floods' pools and the plates' edge band baked."""
        marks = {m["name"]: m for m in self.hp["marks"]}
        name, emblem = marks["mark_name_r"], marks["mark_emblem_r"]
        self.assertEqual(name["text"], "name")
        self.assertGreater(self.authored(name["position"])[1], self.authored(emblem["position"])[1], "the name above the emblem")
        self.assertGreater(name["normal"][0], 0.9)
        self.assertEqual(emblem["image"].endswith(".png"), True)
        lamp = next(light for light in self.hp["lights"] if light["name"] == "flood_name_r")
        off = np.subtract(lamp["position"], name["position"])
        self.assertTrue(off[0] > 20.0 and off[1] > 15.0 and abs(off[2]) < 1.0, "the name's lamp stands well off the panel and over the name")
        np.testing.assert_allclose(name["glow"]["lamp"], (-off[2], off[1], off[0]), atol=1.5, err_msg="and the light on the name is that lamp's")
        self.assertLess(max(name["placard"]["colour"]), 0.4, "a board in the hull's gray, not a pale sign")
        self.assertAlmostEqual(name["height_m"] * (1.0 + 2.0 * name["placard"]["margin"]), 18.7, delta=0.5, msg="as high as the still's")
        self.assertEqual(marks["mark_initial_r"]["colour"], name["placard"]["colour"], "the letter under it in the same gray")
        running = next(light for light in self.hp["lights"] if light["role"] == "starboard")
        self.assertGreater(running["position"][1] - 2.0, name["position"][1] + 0.5 * 18.7 + 0.8, "the running light clear above the board, however long the name")
        self.assertTrue(all(m["image"].endswith(".png") for k, m in marks.items() if "sticker" in k))
        self.assertTrue((self.dir / "ea_omega_hazard_stripes.png").is_file())

    def test_the_renegades_red_x_marks_are_for_renegades_only(self) -> None:
        xs = [m for m in self.hp["marks"] if m.get("text") == "X"]
        self.assertEqual(len(xs), 3, "one on each shield and one on the roof")
        for m in xs:
            self.assertEqual(m["only_faction"], "renegades")
            self.assertGreater(m["colour"][0], 0.6)
            self.assertLess(m["colour"][1], 0.2)
        self.assertNotIn("only_faction", next(m for m in self.hp["marks"] if m["name"] == "mark_initial_r"), "the name letter is for everyone")

    def test_the_hull_is_inside_the_capital_budget(self) -> None:
        budget = self.manifest["budget"]
        self.assertEqual(budget["class"], "capital")
        row = read_budgets()["capital"]
        self.assertLessEqual(budget["triangles"], row.triangles)
        self.assertLessEqual(budget["triangles"], DRAWN_BUDGET, "the drawn mesh's LOD0")
        self.assertEqual([p.atlas_px for p in eo.PIECES], [4096, 4096])
        self.assertEqual([p.band_shrink for p in eo.PIECES], [1, 2], "the drum's band map at half size (Q121)")
        high, low = texture_mb([4096, 4096], 1024, band_px=[4096, 2048]), low_set_mb([4096, 4096], 1024, band_px=[4096, 2048])
        self.assertEqual(over_budget("capital", budget["triangles"], high, low), [])
        self.assertAlmostEqual(budget["texture_mb"], texture_mb([1024, 1024], TEST_OPTIONS["detail_px"], band_px=[1024, 512]), places=2,
                               msg="this build's, with its near tile (Q109's v4) and both pieces' band maps (the drum's at half, Q121)")


if __name__ == "__main__":
    unittest.main()
