"""``ea_omega`` (M10-T21, Q53; D12.1; rebuilt on the four-part kit and fitted to the Agamemnon in M10-T68): the Omega-class destroyer on the capital framework.
Files and pieces, size, the sections and the rotating section's piece (its arms up and down at rest), the hardpoints against the
loadout (32 mounts, one forward bay of 32 Starfuries), the lone sensor boom, collision coverage and its shape budget, the class
budget, the looks and the renegade livery hook, and the 90 % rule against the Agamemnon model (CLAUDE.md, "STL fidelity"; Q103): three
silhouettes and the sizes, each part's sections, and the open-frame bow's face sweeps and depth map.

The expected numbers are typed in from docs/assets-capital.md, data/capitals/loadouts.json and the generator's docstring.
"""

from __future__ import annotations

import functools
import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS, BUILD_ALONE
from tools.procgen.assets import ea_omega as eo
from tools.procgen.core import capital as cap
from tools.procgen.core import floating
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import over_budget, texture_mb, low_set_mb
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Material, Mesh
from tools.procgen.core.glb import read_glb
from tools.procgen.core.sections import SKIRT_INSET_M
from tools.procgen.parts import capital as cp
from tools.procgen.parts import ea_omega_fidelity as fid
from tools.procgen.parts import ea_omega_guns as guns
from tools.procgen.styles.ea_capital import DEFAULT_LOOK, LOOKS, ea_capital
from tools.procgen.tests import bay_interiors
from tools.procgen.tests.budget_table import read_budgets
from tools.refview import hull_gates
from tools.refview.sections import PASS_IOU, section_score

ROOT = Path(__file__).resolve().parents[3]
REFERENCE = ROOT / "references" / fid.REFERENCE
TEST_OPTIONS = {"atlas_px": 1024, "detail_px": 128}  # the default sample spacing: the coverage check needs it; the fittings' charts need 1 024 px
LENGTH, SPAN, HEIGHT = 1714.3, 272.0, 616.0  # T01's length; the yard across the bow (the Agamemnon's); the drum's reach up and down (at rest)
SHAPE_BUDGET = 400  # the hull's collision shapes, all sections (the maintainer, M10-T68)
FLOAT_GAP_M = 0.05  # no drawn part further than this from the rest of the hull (review 11)
DRAWN_BUDGET = 90_000  # LOD0 triangles the game draws (hull, drum, bay hall; the break-up chunks do not count: the maintainer, M10-T68)
SECTIONS = ("bow", "bridge", "fuel", "spine_fore", "drum_hub", "hangar_r", "hangar_l", "magazine", "spine_aft", "reactor",
            "engine_r", "engine_l")
DRUM_SECTIONS = ["drum_hub", "hangar_r", "hangar_l"]
MOUNTS = {"turret": 16, "beam": 6, "missile": 2, "interceptor": 8}
BAYS, STARFURIES = 1, 32
MARK_CLEAR_OF_CUTS_M = 10.0  # a mark this far from every cut plane rides one section whole (the cut plan)


_UNCACHED = eo.modules


def setUpModule() -> None:  # noqa: N802 - unittest's hook
    """Builds the Omega's modules once for the whole file (each build takes about a minute): every test, and ``spec`` and
    ``build`` inside them, reads the same modules for a look and a drum angle, each time as a list of its own."""
    cached = functools.lru_cache(maxsize=8)(_UNCACHED)
    eo.modules = lambda *args, **kwargs: list(cached(*args, **kwargs))


def tearDownModule() -> None:  # noqa: N802 - unittest's hook
    eo.modules = _UNCACHED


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

    def test_turrets_only_on_the_models_own_guns(self) -> None:
        # The maintainer, 2026-12-03: every turret on a gun house the Agamemnon shows, none on a painted mark, none drawn twice.
        self.assertEqual(len(self.hp["seats"]), 12, "the twelve gun houses")
        self.assertEqual(hull_gates.mounts_off_seats(self.hp), [], "every turret's pivot on a house's middle")
        self.assertEqual(hull_gates.doubled_seats(self.hp), [])
        self.assertEqual(hull_gates.mounts_on_marks(self.hp), [], "no mount on the name board, an emblem or a sticker")
        built = cp.with_twins(eo.modules())
        for seat in guns.seats():
            house = np.array(max(seat.pieces, key=guns._volume), dtype=float)
            for sx in (1.0, -1.0):
                at = seat.pivot * (sx, 1.0, 1.0)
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
        self.assertEqual(hull_gates.cut_plane_flicker(drawn, planes), [])
        self.assertEqual(hull_gates.flicker_scan({"sections": drawn})["sections"], [])
        for mark in self.hp["marks"]:
            gap = min(abs(float(mark["position"][2]) - z) for z in planes)
            self.assertGreater(gap, MARK_CLEAR_OF_CUTS_M, f"{mark['name']} is {gap:.1f} m from a cut")

    def test_engines_and_lights(self) -> None:
        self.assertEqual(len(self.hp["engines"]), 4)
        self.assertAlmostEqual(sum(e["share"] for e in self.hp["engines"]), 1.0)
        for e in self.hp["engines"]:
            self.assertAlmostEqual(self.authored(e["position"])[2], eo.om.ENGINE_MOUTH_Z, places=3)
        roles = sorted(light["role"] for light in self.hp["lights"])
        self.assertEqual(roles, ["bay"] * BAYS + ["beacon"] * 6 + ["flood"] * 4 + ["port", "starboard", "top"],
                         "one red light in each bay, beacons at the keel, the stern, the three tips and the bow, a flood under each name and emblem")
        bay_lights = {light["name"]: light for light in self.hp["lights"] if light["role"] == "bay"}
        for bay in self.hp["bays"]:
            light = bay_lights[f"{bay['name']}_light"]
            self.assertEqual(light["section"], bay["section"])
            self.assertNotIn("craft", light, "a bay's craft and capacity are its launch point's alone")
        port = next(light for light in self.hp["lights"] if light["role"] == "port")
        self.assertLess(port["position"][0], 0.0, "red to port")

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


class OmegaSpecTests(unittest.TestCase):
    def test_the_spec_has_no_problems_in_any_look(self) -> None:
        for look in LOOKS:
            self.assertEqual(cap.problems(eo.spec(look)), [], look)

    def test_the_sensor_boom_is_one_sided(self) -> None:
        boom = [m for m in eo.modules() if m.name == "sensor_boom"]
        self.assertEqual(len(boom), 1)
        self.assertEqual(boom[0].side, cp.LONE)
        self.assertLess(float(boom[0].part.mesh.bounds()[1][0]), 0.0, "it hangs to port")
        self.assertNotIn("sensor_boom_l", [m.name for m in cp.with_twins(eo.modules())])

    def test_the_launch_path_ahead_of_the_bay_is_clear(self) -> None:
        """Nothing of the hull stands in the mouth's way out to the bow (T17 launches through it)."""
        hw, hh = 0.5 * eo.om.BAY_MOUTH[0], 0.5 * eo.om.BAY_MOUTH[1]
        lo, hi = np.array([-hw, eo.om.BAY_Y - hh, -1.0]), np.array([hw, eo.om.BAY_Y + hh, eo.om.BAY_MOUTH_Z - 0.01])
        for m in cp.with_twins(eo.modules()):
            if m.name.startswith("bay_fore"):
                continue
            corners = m.part.mesh.vertices[m.part.mesh.faces]  # a face, not a part's box: the face's fittings are one part a section
            ahead = np.all((corners.max(axis=1) > lo) & (corners.min(axis=1) < hi), axis=1)
            self.assertFalse(bool(ahead.any()), f"{m.name} stands ahead of the bay")

    def test_shots_fly_down_the_hall_to_its_back_wall(self) -> None:
        """The hall is open to its back wall (413 m, the Agamemnon's): no collision but the hall's own stands in it."""
        hw, hh = 0.5 * eo.om.BAY_MOUTH[0] - 1.0, 0.5 * eo.om.BAY_MOUTH[1] - 1.0
        grid = np.meshgrid(np.linspace(-hw, hw, 9), eo.om.BAY_Y + np.linspace(-hh, hh, 5),
                           np.arange(eo.om.BAY_MOUTH_Z + 1.0, eo.om.BAY_MOUTH_Z + eo.om.BAY_DEPTH - 1.0, 4.0), indexing="ij")
        points = np.stack([g.ravel() for g in grid], 1)
        for m in cp.with_twins(eo.modules()):
            if m.name.startswith("bay_fore"):
                continue
            for shape in m.shapes:
                self.assertFalse(bool((shape.distance(points) < 1e-6).any()), f"{shape.name} stands in the hall")

    def test_nothing_floats(self) -> None:
        """The drawn hull is one piece (reviews 11 and 12): every part joins the rest through parts that touch (cut in or within
        5 cm), so no group of parts touching only each other stands off the hull."""
        tris = np.concatenate([m.part.mesh.vertices[m.part.mesh.faces] for m in cp.with_twins(eo.modules())])
        loose = [(round(d, 3), lo.round(1).tolist(), (hi - lo).round(2).tolist()) for d, lo, hi, _ in floating.loose_groups(tris, FLOAT_GAP_M)]
        self.assertEqual(loose, [], "groups off the hull: (distance, corner, size)")

    def test_a_ring_face_closes_round_another_end(self) -> None:
        """The command block's front is a ring round the bow block (``ea_omega_loft.ring_face``): the outer face less the inner."""
        def square(r: float) -> np.ndarray:
            return np.array([(-r, -r), (r, -r), (r, r), (-r, r)], dtype=float)

        tris = eo.om.loft.ring_face(square(5.0), square(2.0), 10.0, facing_aft=False)
        area = 0.5 * np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
        self.assertAlmostEqual(float(-area[:, 2].sum()), 100.0 - 16.0, places=6)
        self.assertTrue(bool((area[:, 2] < 0.0).all()), "it faces the bow")
        self.assertTrue(bool(np.allclose(tris[:, :, 2], 10.0)))

    def test_the_drum_rests_with_its_arms_up_and_down(self) -> None:
        """The kit's pose (M10-T68): both arms built where they stand, the starboard-built one up; turned to 0 the port arm
        is the starboard one's twin, the same modules only turned."""
        rest = [m for m in eo.modules() if m.section in DRUM_SECTIONS]
        self.assertTrue(rest and all(m.side == cp.LONE for m in rest))
        self.assertEqual({m.section for m in rest}, set(DRUM_SECTIONS))
        top = [m for m in rest if m.section == "hangar_r"]
        self.assertGreater(min(float(m.part.mesh.bounds()[0][1]) for m in top), 50.0, "hangar_r stands above the hub (its foot 54 m up, the spec's)")
        flat = [m for m in cp.with_twins(eo.modules(drum_deg=0.0)) if m.section in DRUM_SECTIONS]
        self.assertEqual(len(rest), len(flat), "the same modules, only turned")

    def test_the_bow_is_the_kits_open_frame(self) -> None:
        """M10-T68 (Q62, Q103; the spec-first rebuild): the bow block framing the bay, the bay's hall, the three-panel shields, the
        face's fittings and the interior modules are there."""
        names = {m.name for m in cp.with_twins(eo.modules())}
        self.assertTrue({"bay_fore_frame", "bay_fore", "shield_lower_r", "shield_mid_l", "shield_upper_r", "bow_fittings_bow"} <= names)
        for name in eo.bow.INTERIOR_MODULES:
            self.assertIn(name, names)
        self.assertNotIn("command_head", names, "no solid plate round the bay")

    def test_the_looks_and_the_livery_hook(self) -> None:
        self.assertEqual(sorted(LOOKS), ["a", "b", "c"])
        self.assertIn(DEFAULT_LOOK, LOOKS)
        plain = ea_capital(DEFAULT_LOOK).style
        marked = ea_capital(DEFAULT_LOOK, livery={"stripe": 0x101010}).style
        self.assertNotEqual(plain.material("stripe").albedo, marked.material("stripe").albedo, "the livery repaints its role")
        self.assertEqual(plain.material("hull").albedo, marked.material("hull").albedo, "and only that role")
        self.assertNotEqual(plain.material("stripe").name, marked.material("stripe").name, "under its own material name")
        with self.assertRaises(ValueError):
            ea_capital("d")
        with self.assertRaises(ValueError):
            ea_capital(DEFAULT_LOOK, livery={"no_such_role": 0})


def _box(lo: tuple[float, float, float], hi: tuple[float, float, float]) -> np.ndarray:
    """A closed box as triangles (n, 3, 3)."""
    (x0, y0, z0), (x1, y1, z1) = lo, hi
    v = np.array([[x0, y0, z0], [x1, y0, z0], [x1, y1, z0], [x0, y1, z0], [x0, y0, z1], [x1, y0, z1], [x1, y1, z1], [x0, y1, z1]], float)
    quads = ((0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (3, 7, 6, 2), (0, 4, 7, 3), (1, 2, 6, 5))
    return np.array([t for a, b, c, d in quads for t in ([v[a], v[b], v[c]], [v[a], v[c], v[d]])])


@unittest.skipUnless(REFERENCE.is_file(), "the Agamemnon model in the ship's frame is gitignored (references/, on the maintainer's machine)")
class OmegaSectionTests(unittest.TestCase):
    """The 90 % rule against the Agamemnon (Q103): three silhouettes and the sizes, each part's sections (IoU >= 0.90, or an
    exemption with its reason) and the bow face's floors."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.stl = np.load(REFERENCE)
        mesh = Mesh.concatenate([m.part.mesh for m in cp.with_twins(eo.modules())])
        cls.model = mesh.vertices[mesh.faces]

    def test_silhouettes_and_sizes(self) -> None:
        from tools.refview import compare  # noqa: PLC0415

        comparison = compare.compare_shapes(self.stl, self.model, LENGTH)
        self.assertEqual(compare.judge({k: v.iou for k, v in comparison.views.items()}, comparison.ratios), [])

    def test_every_part_passes(self) -> None:
        for part, planes in fid.PLANES.items():
            with self.subTest(part=part):
                failures = [f"{p.name} {s.iou:.3f}" for p in planes if (s := section_score(self.stl, self.model, p)).iou < PASS_IOU
                            and p.name not in fid.EXEMPT]
                self.assertEqual(failures, [], f"{part}: sections under {PASS_IOU}")

    def test_the_bow_face_holds_its_floors(self) -> None:
        """T66's sweeps and depth map over the open-frame bow (M10-T68, as the Nova's): each sweep's mean IoU (the x cuts by face
        depth) and the face's depth agreement, both halls scored as closed at the build's back wall."""
        from tools.refview import fidelity  # noqa: PLC0415

        plug = _box(*fid.BAY_PLUG)
        stl, model = np.concatenate([self.stl, plug]), np.concatenate([self.model, plug])
        for axis, (span, step, window) in fid.FACE_SWEEPS.items():
            by_depth = fid.FACE_BY_DEPTH[axis]
            scores = fidelity.sweep(stl, model, "xyz".index(axis), span, step, 1.0, window, outline=not by_depth, face=by_depth)
            with self.subTest(axis=axis):
                self.assertGreaterEqual(float(np.mean([s.iou for s in scores])), fid.FACE_MEAN_IOU[axis])
        maps = [fidelity.depth_map(m, "front", fid.FACE_BOX, 1.0) for m in (stl, model)]
        summary = fidelity.depth_diff(*maps, fidelity.DEFAULT_TOLERANCE_M, 1.0).summary
        self.assertGreaterEqual(summary["within_tolerance"], fid.FACE_DEPTH["within_tolerance"])
        self.assertLessEqual(summary["mean_abs_depth_diff_m"], fid.FACE_DEPTH["mean_abs_depth_diff_m"])

    def test_every_exemption_names_a_plane_and_a_reason(self) -> None:
        names = {p.name for planes in fid.PLANES.values() for p in planes}
        for name, reason in fid.EXEMPT.items():
            self.assertIn(name, names)
            self.assertGreater(len(reason), 20, name)


class OmegaSkinTests(unittest.TestCase):
    """The skin rework (the maintainer, 2026-11-29, Q109): satin-matte light grey metal, the plate mosaic, a dark crease band,
    no band paint along the plates' triangles and no board behind the name letter; the Omega's alone."""

    def test_satin_matte_metal_in_a_neutral_to_cool_grey(self) -> None:
        from tools.procgen.styles.ea_omega import ea_omega  # noqa: PLC0415

        style = ea_omega().style
        for role in ("hull", "hull_panel", "hull_dark"):
            m = style.material(role)
            self.assertAlmostEqual(m.metallic, 0.25, places=6, msg=role)
            self.assertGreaterEqual(m.roughness, 0.65, role)
            self.assertLessEqual(m.albedo[0], m.albedo[2], f"{role}: no warmer than neutral (the key star is warm)")
        self.assertGreater(style.material("hull").albedo[1], 4.0 * style.material("hull_dark").albedo[1], "near-black recesses")
        self.assertGreaterEqual(float(style.extra["crease_band_m"]), 1.8, "two texels or more on the hull's 0.9 m atlas")

    def test_the_skin_is_the_omegas_alone(self) -> None:
        plain = ea_capital(DEFAULT_LOOK, finish="soft").style
        self.assertNotIn("crease_band_m", plain.extra, "the fleet's soft finish keeps no crease band")

    def test_only_the_floods_are_baked_beyond_the_plating(self) -> None:
        kinds = {m.kind for _, m in eo.markings()}
        self.assertEqual(kinds, {"flood"}, "no edge band paint (its diagonals read as strips across the command section)")

    def test_the_name_letter_is_painted_on_the_panel_itself(self) -> None:
        modules = eo.modules()
        panel = next(m for m in modules if m.name == "shield_lower_r")
        mark = next(h for m in modules for h in m.hardpoints if h.name == "mark_initial_r")
        tris = panel.part.mesh.vertices[panel.part.mesh.faces]
        gap = float(floating._point_triangle(np.asarray([mark.position], dtype=float), tris).min())
        self.assertLess(gap, 0.2, "on the lower panel's face, no board under it")

    def test_hard_corners_are_shaded_flat(self) -> None:
        """The bleed-through pass (Q109's v4): a box welded for its chart read as a balloon; its corners are split now, and what
        still shares a normal across 30 degrees is a curve's chained facets, a few percent of the vertices at most."""
        from tools.procgen.core.bleed import smoothed_corners  # noqa: PLC0415

        mods = cp.with_twins(eo.modules())
        smooth = sum(int(smoothed_corners(m.part.mesh).sum()) for m in mods)
        total = sum(len(m.part.mesh.vertices) for m in mods)
        self.assertLess(smooth / total, 0.05, f"{smooth} of {total} vertices shaded across hard corners")

    def test_the_skin_lays_its_near_tile(self) -> None:
        """Q109's v4: the atlas, at about a metre a texel, keeps no hard-edged pattern (it read as blurred blocks up close); the
        plating is a 16 m tile the game lays in world space."""
        from tools.procgen.styles.ea_omega import ea_omega  # noqa: PLC0415

        skin = ea_omega().skin
        self.assertEqual(skin.patches, ())
        self.assertEqual(skin.tone, 0.0)
        self.assertAlmostEqual(skin.tile_m, 16.0)
        maps = skin.detail_tile(64, 0)
        self.assertIsNotNone(maps)
        self.assertEqual(maps["albedo"].shape, (64, 64, 4))

    def test_the_crease_band_is_cut_in_the_shader(self) -> None:
        """Q109's v5: the atlas holds the band's distance and the hull shader cuts it sharp (``edge_band``), in the approved width and
        shade; the broad tones are soft patches a dozen metres across, smooth at the atlas's texel."""
        from tools.procgen.styles.ea_omega import CREASE_BAND, EDGE_BAND, ea_omega  # noqa: PLC0415

        style = ea_omega()
        self.assertTrue(style.style.extra["crease_band_in_shader"])
        self.assertEqual(style.surface["edge_band"], EDGE_BAND)
        self.assertAlmostEqual(EDGE_BAND["shade"], CREASE_BAND["crease_band_shade"])
        self.assertAlmostEqual(float(style.style.extra["crease_band_m"]), 3.0)
        self.assertGreaterEqual(float(style.style.extra["mottle_m"]), 8.0, "many texels across: no blocks")

    def test_no_two_pieces_can_flicker(self) -> None:
        """M10-T68's z-fighting scan: no two pieces of the drawn hull (within a part or across parts) face the same way within 2 cm
        of each other over an overlap (481 such pairs before the scan, mostly fittings merged into one greeble part), with a margin
        for the game's single-precision meshes (the drum rim's strips sat exactly 2 cm apart and fought once imported)."""
        from tools.procgen.core.coplanar import FLICKER_GAP_M, flicker_hits  # noqa: PLC0415

        hits = flicker_hits([(m.name, m.part.mesh) for m in cp.with_twins(eo.modules())], gap_m=FLICKER_GAP_M + eo.FLICKER_MARGIN_M,
                            pieces=True)
        self.assertEqual([(h.first, h.second, h.area, h.at) for h in hits], [])

    def test_the_emblem_is_painted_on_the_panel_itself(self) -> None:
        modules = eo.modules()
        panel = next(m for m in modules if m.name == "shield_mid_r")
        mark = next(h for m in modules for h in m.hardpoints if h.name == "mark_emblem_r")
        tris = panel.part.mesh.vertices[panel.part.mesh.faces]
        gap = float(floating._point_triangle(np.asarray([mark.position], dtype=float), tris).min())
        self.assertLess(gap, 0.2, "on the vertical panel's face, no backing plate under it")

if __name__ == "__main__":
    unittest.main()
