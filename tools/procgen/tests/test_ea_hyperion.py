"""``ea_hyperion``: the Hyperion-class heavy cruiser on the capital framework. Size, sections, the sixteen mounts with their arcs, the roof cannons' own model, the six
Starfury bays and the docking port, the marks and the lamps, a symmetric hull, collision coverage, the class budget, its look, the
measured table's license and each part's sections against the reference model (docs/agent-workflow.md, "STL fidelity").

The expected numbers are typed in from docs/assets-capital.md and docs/assets-capital/ships/ea_hyperion.md.
"""

from __future__ import annotations

import json
import tempfile
import unittest
from collections import Counter
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS, BUILD_ALONE
from tools.procgen.assets import ea_hyperion as eh
from tools.procgen.core import capital as cap
from tools.procgen.core import collision as col
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Mesh
from tools.procgen.parts import capital as cp
from tools.procgen.parts import ea_hyperion_dims as dims
from tools.procgen.parts import ea_hyperion_fidelity as fid
from tools.procgen.parts import ea_hyperion_guns as guns
from tools.procgen.styles.ea_hyperion import DEFAULT_LOOK, LOOKS, ea_hyperion, gun_style
from tools.procgen.tests import bay_interiors
from tools.procgen.tests.budget_table import read_budgets
from tools.refview import ea_hyperion_measure as measure
from tools.refview.sections import PASS_IOU, section_score

TEST_OPTIONS = {"atlas_px": 1024, "detail_px": 128}  # the smallest atlas its charts fit
LENGTH, SPAN = 1188.0, 307.8  # the rods' tips to the bells' mouths; the engine block and its lamps
SECTIONS = ("bow", "magazine", "bridge", "hangar_r", "hangar_l", "truss", "reactor", "spine_aft", "fuel_r", "fuel_l", "engines")
MOUNTS = {("turret", "ea_pulse_light"): 4, ("turret", "ea_plasma_medium"): 2, ("turret", "ea_plasma_heavy"): 2, ("interceptor", "ea_interceptor"): 2,
          ("beam", "ea_particle_cannon"): 2, ("missile", "ea_torpedo"): 4}


class HyperionBuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / "ea_hyperion"
        cls.out = eh.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))
        cls.offset = np.array(cls.manifest["centroid_offset"])
        cls.weapons = {w["name"]: w for w in cls.hp["weapons"]}

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def authored(self, v: list[float]) -> np.ndarray:
        """A body-frame point in the generator's frame (the rods' tips at z = 0, the hull's axis on x = 0)."""
        return np.array(v) + self.offset

    def test_registered_built_alone_and_covered(self) -> None:
        self.assertIs(ASSETS["ea_hyperion"], eh.build)
        self.assertIn("ea_hyperion", BUILD_ALONE, "a 4 096 px atlas: built alone")
        self.assertEqual(self.out.warnings, (), "the collision covers the hull")
        manifest_io.validate_manifest(self.manifest)
        cover = self.manifest["collision"]["coverage"]
        self.assertEqual((cover["covered"], cover["within_reach"]), (1.0, 1.0))

    def test_the_size_and_the_sections(self) -> None:
        size = self.manifest["dimensions_m"]
        self.assertAlmostEqual(size["length"], LENGTH, delta=0.5)
        self.assertAlmostEqual(size["span"], SPAN, delta=0.5)
        sections = {s["name"]: s for s in self.manifest["sections"]}
        self.assertEqual(tuple(sections), SECTIONS)
        self.assertAlmostEqual(sum(s["hull_share"] for s in sections.values()), 1.0, places=9)
        self.assertEqual({n for n, s in sections.items() if s.get("blast_energy_j", 0.0) > 0.0}, {"magazine", "fuel_r", "fuel_l", "reactor"})
        self.assertEqual(list(self.manifest["pieces"]), ["hull"], "no rotating section")

    def test_the_mounts_are_the_agreed_sixteen(self) -> None:
        self.assertEqual(Counter((w["kind"], w["weapon"]) for w in self.hp["weapons"]), MOUNTS)
        for name in ("pulse_tower", "pulse_deck", "pulse_engines", "pulse_keel", "interceptor_module", "interceptor_keel"):
            self.assertAlmostEqual(self.weapons[name]["position"][0], 0.0, places=4, msg=f"{name} is on the axis")
        self.assertLess(self.weapons["interceptor_keel"]["position"][2], self.weapons["pulse_keel"]["position"][2], "the fore one under the tower")

    def test_the_roof_cannons_only_tilt_and_their_lowest_shot_clears_the_bow(self) -> None:
        for side in "rl":
            gun = self.weapons[f"plasma_heavy_{side}"]
            arc = gun["arc"]
            self.assertEqual((gun["rig"], gun["rig_up"], gun["traverse_deg"], gun["barrels"]), (guns.CANNON_RIG, [0.0, 1.0, 0.0], 0.0, 2))
            self.assertEqual((arc["from_deg"], arc["to_deg"], arc["tilt_deg"], arc["rest_tilt_deg"]), (0.0, 0.0, [-4.0, 41.0], 12.0), "45 degrees in all, the ship turns to aim")
            hinge = self.authored(gun["position"])
            at_bow = hinge[1] + np.tan(np.radians(-4.0)) * (hinge[2] - dims.BOW_Z) - guns.CANNON_GAP / np.cos(np.radians(4.0))
            self.assertGreater(float(at_bow) - dims.ROOF_Y, 1.5, "the lower barrel's lowest shot, 1 m in radius, passes over the bow's roof")

    def test_the_beams_cross_ahead_and_the_torpedoes_leave_upward(self) -> None:
        for side in "rl":
            beam = self.weapons[f"particle_{side}"]
            self.assertEqual((beam["forward"], beam["arc_deg"], beam["crosses_ahead"]), ([0.0, 0.0, -1.0], 0.0, True))
            self.assertLess(beam["nearest_crossing_m"], 1500.0, "from the ship's middle: the forward hull's flanks let them turn in some 4 degrees")
        tubes = [w for w in self.hp["weapons"] if w["kind"] == "missile"]
        module = self.authored(self.weapons["interceptor_module"]["position"])
        for tube in tubes:
            self.assertEqual((tube["forward"], tube["cells"], tube["arc_deg"]), ([0.0, 1.0, 0.0], [1, 1], 125.0))
            self.assertLess(float(np.linalg.norm((self.authored(tube["position"]) - module)[[0, 2]])), 50.0, "round the module's dome")

    def test_six_starfury_bays_and_one_docking_port(self) -> None:
        bays = {b["name"]: b for b in self.hp["bays"]}
        self.assertEqual(len(bays), 6, "no shuttle bay")
        doors = {d["name"] for d in self.hp["doors"]}
        for name, bay in bays.items():
            self.assertEqual((bay["craft"], bay["capacity"], bay["mouth_m"], bay["depth_m"]), ("starfury_ally", 1, [21.9, 12.1], 15.5))
            side = 1.0 if name.endswith("_r") else -1.0
            self.assertGreater(side * (bay["exit"][0] - bay["position"][0]), 0.0, f"{name} opens outward")
            self.assertIn(f"{name}_door", doors)
        self.assertGreaterEqual(21.9, 17.9 + 4.0, "a Starfury with 2 m clear each side")
        bay_interiors.check(self, self.dir, self.manifest, self.hp, 6)
        (port,) = self.hp["docking_ports"]
        self.assertEqual(port["out"], [0.0, 0.0, 1.0], "in the tower's aft face")
        self.assertAlmostEqual(float(self.authored(port["position"])[1]), dims.PORT_Y, delta=0.01)

    def test_the_engines_and_the_lamps(self) -> None:
        xs = sorted(float(self.authored(e["position"])[0]) for e in self.hp["engines"])
        np.testing.assert_allclose(xs, [-80.2, 0.0, 80.2], atol=1e-3)
        self.assertEqual({e["name"] for e in self.hp["engines"]}, {"engine_centre", "engine_r", "engine_l"})
        for engine in self.hp["engines"]:
            self.assertEqual((engine["exhaust"], engine["radius_m"]), ([0.0, 0.0, 1.0], 32.6), "it faces aft, as wide as the bell's opening")
            self.assertAlmostEqual(float(self.authored(engine["position"])[2]), LENGTH, places=3, msg="at the bell's exit plane")
            self.assertEqual(engine["throat"]["half_m"], [32.6, 32.6], "the light's own disc fills the mouth")
            self.assertGreater(engine["housing"]["radius_m"], 32.6, "and a faction's paint finds the bell's outside")
        roles = Counter(light["role"] for light in self.hp["lights"])
        self.assertEqual(roles, {"tip": 9, "bay": 6, "beacon": 4, "flood": 7, "port": 1, "starboard": 1, "top": 1})
        port = next(light for light in self.hp["lights"] if light["role"] == "port")
        self.assertLess(port["position"][0], 0.0, "red to port")
        tips = [light["colour"] for light in self.hp["lights"] if light["role"] == "tip"]
        self.assertTrue(any(c[0] > 2.0 * c[2] for c in tips) and any(c[2] > 1.5 * c[0] for c in tips), "red and blue; the white one is the large lamp, a lit sphere of its own")

    def test_the_marks(self) -> None:
        marks = {m["name"]: m for m in self.hp["marks"]}
        self.assertEqual({n for n, m in marks.items() if m.get("text") == "name"}, {"mark_name_roof", "mark_name_roof_shadow", "mark_name_deck_r", "mark_name_deck_l", "mark_name_r", "mark_name_l"})
        self.assertEqual({n for n, m in marks.items() if m.get("text") == "number"}, {"mark_number_r", "mark_number_l", "mark_number_shadow_r", "mark_number_shadow_l"})
        crosses = [m for m in marks.values() if m.get("text") == "X"]
        self.assertEqual((len(crosses), {m["only_faction"] for m in crosses}), (3, {"renegades"}))
        self.assertEqual({n for n, m in marks.items() if m.get("outline")}, {"mark_number_r", "mark_number_l"}, "a thin dark line round the digits")
        face, shadow = marks["mark_number_r"], marks["mark_number_shadow_r"]
        self.assertTrue(max(shadow["colour"]) < 0.05 < min(face["colour"]), "hull-gray digits over a black print ((6), 02.jpg)")
        self.assertLess(shadow["position"][1], face["position"][1], "it falls below them")
        self.assertGreater(face["layer"], shadow.get("layer", 0), "and under them")
        self.assertGreater(min(marks["mark_name_roof"]["colour"]), max(marks["mark_name_roof_shadow"]["colour"]), "light letters over a dark print (01.jpg)")
        self.assertGreater(marks["mark_name_r"]["colour"][2], marks["mark_name_r"]["colour"][0], "the tower's name in blue")
        for side in "rl":
            name, emblem = self.authored(marks[f"mark_name_{side}"]["position"]), self.authored(marks[f"mark_emblem_{side}"]["position"])
            self.assertLess(float(emblem[1]), float(name[1]), "the emblem under the name")
            self.assertEqual((marks[f"mark_emblem_{side}"]["width_m"], marks[f"mark_emblem_{side}"]["height_m"]), (41.0, 23.0), "a wide plate, as in 03.jpg")
        r, l = self.authored(marks["mark_number_r"]["position"]), self.authored(marks["mark_number_l"]["position"])
        np.testing.assert_allclose(r * (-1.0, 1.0, 1.0), l, atol=1e-3)
        self.assertTrue(dims.BOW_BANDS[1][1] < r[2] < 346.0 - 21.3, "between the bow band and the flank dome")

    def test_every_flood_pool_has_its_lamp(self) -> None:
        lamps = [light for light in self.hp["lights"] if light["role"] == "flood"]
        for pool in (m for _, m in eh.spec().markings if m.kind == "flood"):
            gaps = [float(np.linalg.norm(self.authored(light["position"]) - np.asarray(pool.params["centre"]))) for light in lamps]
            lamp = lamps[int(np.argmin(gaps))]
            self.assertLess(min(gaps), 2.0, lamp["name"])
            self.assertGreater(float(np.dot(lamp["direction"], pool.params["direction"])), 0.99, "the lamp shines where its pool is")

    def test_the_hull_is_inside_the_capital_budget(self) -> None:
        budget = self.manifest["budget"]
        self.assertEqual(budget["class"], "capital")
        self.assertLessEqual(budget["triangles"], read_budgets()["capital"].triangles)
        self.assertEqual([p.atlas_px for p in eh.PIECES], [4096])
        self.assertEqual(over_budget("capital", budget["triangles"], texture_mb([4096], 1024), low_set_mb([4096], 1024)), [])


class HyperionSpecTests(unittest.TestCase):
    def test_the_spec_has_no_problems(self) -> None:
        self.assertEqual((sorted(LOOKS), DEFAULT_LOOK), (["a"], "a"))
        for look in LOOKS:
            self.assertEqual(cap.problems(eh.spec(look)), [], look)
        with self.assertRaises(ValueError):
            ea_hyperion("b")

    def test_the_hull_is_symmetric(self) -> None:
        """Only the nose panel's fittings, the two antenna arrays and the running lights stand to one side."""
        lone = {m.name for m in eh.modules() if m.side == cp.LONE}
        self.assertTrue(all(n.startswith(("nose_", "chin_")) or n in ("light_port", "light_starboard") for n in lone), sorted(lone))
        boxes = {m.name: np.array(m.part.mesh.bounds()) for m in eh.modules() if m.side == cp.CENTRE and m.part.mesh.vertices.size}
        for name, (lo, hi) in boxes.items():
            twin = np.array([(-hi[0], lo[1], lo[2]), (-lo[0], hi[1], hi[2])])
            self.assertLess(min(float(np.abs(box - twin).max()) for box in boxes.values()), 0.05, f"{name} is off the axis and has no twin")

    def test_the_antenna_rods_run_straight_ahead(self) -> None:
        rods = [m for m in eh.modules() if any(h.name.startswith(("light_nose_rod", "light_chin_rod")) for h in m.hardpoints)]
        self.assertEqual(len(rods), 2)
        for h in (h for m in rods for h in m.hardpoints):
            self.assertEqual(tuple(h.forward), (0.0, 0.0, -1.0))

    def test_every_gun_barrel_is_plain_smooth_metal(self) -> None:
        for look in LOOKS:
            style = ea_hyperion(look).style
            self.assertTrue(style.material("barrel").smooth and style.material("bore").smooth)
            self.assertFalse(style.material("hull").smooth)
            band = style.material("saucer_yellow")
            self.assertTrue(0.3 < band.emissive_strength <= 1.0 and band.emissive[0] > band.emissive[1] > 4.0 * band.emissive[2], "the crown's yellow band glows, without a flare")

    def test_every_dome_has_a_model_of_what_turns_and_none_of_it_in_the_hull(self) -> None:
        domes = [h for m in cp.with_twins(eh.modules()) for h in m.hardpoints if str(h.params.get("rig", "")) in guns.DOME_RIGS.values()]
        self.assertEqual(sorted(h.name for h in domes), ["interceptor_keel", "interceptor_module", "plasma_flank_l", "plasma_flank_r", "pulse_deck", "pulse_engines", "pulse_keel", "pulse_tower"])
        self.assertEqual({h.params["rig"] for h in domes}, set(guns.DOME_RIGS.values()))
        for m in eh.modules():
            self.assertNotIn("_barrels", m.name)
        for radius in guns.DOME_RIGS:
            self.assertEqual(sorted(guns.dome_shapes(radius)), ["carriage", "pair"])
            reach = min(float(np.asarray(q.points)[:, 2].min()) for q in guns.dome_shapes(radius)["pair"])
            rig = guns.dome_rig(radius, gun_style())
            self.assertGreater(reach, rig.pitch_muzzles[0][2], "a shot starts ahead of its barrel's shape")

    def test_the_measured_table_carries_its_license(self) -> None:
        table = dims.measured()
        self.assertIn("CC BY-NC-SA 4.0", table["_licence"])
        self.assertIn("thing:917326", table["_licence"])


class RoofCannonTests(unittest.TestCase):
    """The model of what tilts on the roof cannons' hinges."""

    def setUp(self) -> None:
        self.rig = guns.cannon_rig(gun_style())
        self.tilting = next(n for n in self.rig.nodes if n.name == "pitch")

    def test_it_builds_in_the_turret_rigs_format(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out = ASSETS[guns.CANNON_RIG](BuildContext(Path(tmp), seed=42, options={"model_atlas_px": 256}))
        self.assertEqual([n["name"] for n in out.manifest["turret"]["rig"]], ["yaw", "pitch"])
        self.assertEqual([p["name"] for p in out.manifest["collision"]["pieces"]], ["pair"], "the hinge is not solid: the cheeks are the hull's")
        self.assertEqual(out.manifest["turret"]["pitch_muzzles"], [[0.0, -3.4, -50.0], [0.0, 3.4, -50.0]])

    def test_its_shapes_cover_the_gun_and_a_shot_starts_ahead_of_them(self) -> None:
        shapes = guns.cannon_shapes()
        col.check_budget(guns.CANNON_RIG, list(shapes))
        points = np.concatenate([m.vertices[m.faces].mean(axis=1) for _, m in self.tilting.meshes])
        self.assertLess(col.gaps(shapes, points).max(), 1.6)
        self.assertGreater(min(float(np.asarray(q.points)[:, 2].min()) for q in shapes), -guns.CANNON_LENGTH)

    def test_no_tilt_brings_it_into_the_hull(self) -> None:
        hull = np.concatenate([m.part.mesh.vertices[m.part.mesh.faces] for m in cp.with_twins(eh.modules())])
        hull = hull - np.array([guns.CANNON_X, guns.CANNON_Y, guns.CANNON_Z])
        near = hull[(np.abs(hull[..., 0]).min(axis=1) < 2.7) & (hull[..., 2].max(axis=1) > -60.0) & (hull[..., 2].min(axis=1) < 12.0) & (hull[..., 1].max(axis=1) > -40.0)]
        w = np.random.default_rng(3).dirichlet((1.0, 1.0, 1.0), 400)
        skin = np.einsum("kc,tcx->tkx", w, near).reshape(-1, 3)
        skin = skin[np.abs(skin[:, 0]) < 2.7]
        for tilt in np.radians(np.linspace(*guns.CANNON_TILT_DEG, 10)):
            c, d = np.cos(tilt), np.sin(tilt)
            ahead, over = -c * skin[:, 2] + d * skin[:, 1], d * skin[:, 2] + c * skin[:, 1]  # in the cradle's own frame
            self.assertFalse(((ahead > 14.0) & (ahead < 50.0) & (np.abs(over) < 5.4)).any(), f"a barrel meets the hull at {np.degrees(tilt):.0f} degrees")
            self.assertFalse(((ahead > -7.0) & (ahead <= 14.0) & (np.abs(over) < 4.0)).any(), f"the cradle meets the hull at {np.degrees(tilt):.0f} degrees")


@unittest.skipUnless(measure.STL.is_file(), "the reference model is gitignored, so it is not on every machine")
class HyperionSectionTests(unittest.TestCase):
    """Each part's sections against the reference model: IoU >= 0.90, or waived for the picture that overrules it."""

    def test_every_part_passes_or_is_waived_for_a_picture(self) -> None:
        mesh = Mesh.concatenate([m.part.mesh for m in cp.with_twins(eh.modules())])
        model, reference = mesh.vertices[mesh.faces], measure.ship()
        for part, planes in fid.PLANES.items():
            with self.subTest(part=part):
                low = {p.name: round(s.iou, 3) for p in planes if (s := section_score(reference, model, p)).iou < PASS_IOU}
                self.assertEqual({n: v for n, v in low.items() if n not in fid.WAIVED}, {})

    def test_every_waiver_names_a_plane_and_a_picture(self) -> None:
        names = {p.name for planes in fid.PLANES.values() for p in planes}
        for name, reason in fid.WAIVED.items():
            self.assertIn(name, names)
            self.assertRegex(reason, r"Pasted image|\.jpg", name)

    def test_the_table_is_the_models(self) -> None:
        table = dims.measured()
        fresh = json.loads(json.dumps(measure.table()))
        self.assertEqual({k: v for k, v in table.items() if k != "_licence"}, fresh)


if __name__ == "__main__":
    unittest.main()
