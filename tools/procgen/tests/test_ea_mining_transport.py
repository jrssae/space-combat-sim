"""``ea_mining_transport``: the mining transport on the capital framework. Size closed and open, the pieces that slide and the gears
that turn, an unarmed loadout, four docking collars with a crew shuttle swept onto each, the hold on the interior layer with its work
lights, collision that leaves the hold hollow, the paint, walls that never share a plane, and the ship against its source model closed and
open (docs/agent-workflow.md, "STL fidelity").

The expected numbers are typed in from docs/assets-capital/ships/ea_mining_transport.md, data/capitals/loadouts.json and the sizes the
maintainer gave: 632 m closed, 716 m open.
"""

from __future__ import annotations

import json
import math
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ASSETS, BUILD_ALONE
from tools.procgen.assets import ea_mining_transport as ea
from tools.procgen.core import capital as cap
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import low_set_mb, over_budget, texture_mb
from tools.procgen.core.context import BuildContext
from tools.procgen.parts import capital as cp
from tools.procgen.parts import ea_mining_transport as ship
from tools.procgen.parts import ea_mining_transport_fidelity as fid
from tools.procgen.parts import ea_mining_transport_source as source
from tools.procgen.parts import ea_mining_transport_wear as wear
from tools.procgen.styles import ea_mining_transport as st
from tools.procgen.tests import mesh_checks
from tools.procgen.tests import convex_gap as cg
from tools.procgen.tests.budget_table import read_budgets
from tools.procgen.tests.test_ea_asimov import DOCK_GAP_M, OFF_LANE, SHUTTLE, _shape_points
from tools.refview import hull_gates
from tools.refview.sections import PASS_IOU, section_score

TEST_OPTIONS = {"atlas_px": 1024, "detail_px": 128}
CLOSED_M, OPEN_M, WIDE_M = 632.4, 716.3, 347.4
ROCK_R, ROCK_AHEAD_M = 90.0, 45.0  # a rock in the open hold, its middle this far ahead of the gap's
SECTIONS = ("bridge", "spine", "face", "sphere_fore", "sphere_aft", "reactor", "engine_r", "engine_l", "pins", *ea.GEARS)


def _placed() -> dict[str, list[cp.Module]]:
    """The ship's modules by the piece they ride on."""
    spec = ea.spec()
    piece = {s.name: s.piece for s in cap.all_sections(spec)}
    out: dict[str, list[cp.Module]] = {}
    for m in cp.with_twins(spec.modules):
        out.setdefault(piece[m.section], []).append(m)
    return out


def _soup(placed: dict[str, list[cp.Module]], opened: bool = False) -> np.ndarray:
    slide = {p.name: p.open_m for p in ea.PIECES if p.move_s > 0.0} if opened else {}
    return np.concatenate([m.part.mesh.vertices[m.part.mesh.faces] + [0.0, 0.0, slide.get(name, 0.0)] for name, ms in placed.items() for m in ms])


@unittest.skipIf(source.missing(), source.missing())
class MiningTransportBuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / "ea_mining_transport"
        cls.out = ea.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))
        cls.offset = np.array(cls.manifest["centroid_offset"])

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def test_registered_built_alone_and_covered(self) -> None:
        self.assertIs(ASSETS["ea_mining_transport"], ea.build)
        self.assertIn("ea_mining_transport", BUILD_ALONE)
        self.assertEqual(self.out.warnings, (), "the collision covers the hull")
        manifest_io.validate_manifest(self.manifest)
        cover = self.manifest["collision"]["coverage"]
        self.assertEqual((cover["covered"], cover["within_reach"]), (1.0, 1.0))

    def test_size(self) -> None:
        dims = self.manifest["dimensions_m"]
        self.assertAlmostEqual(dims["length"], CLOSED_M, delta=0.005 * CLOSED_M)
        self.assertAlmostEqual(dims["span"], WIDE_M, delta=0.01 * WIDE_M)
        self.assertAlmostEqual(dims["height"], WIDE_M, delta=0.01 * WIDE_M)

    def test_the_sections(self) -> None:
        sections = {s["name"]: s for s in self.manifest["sections"]}
        self.assertEqual(sorted(sections), sorted(SECTIONS))
        self.assertAlmostEqual(sum(s["hull_share"] for s in sections.values()), 1.0, places=9)
        self.assertGreater(sections["reactor"]["blast_energy_j"], 0.0)

    def test_the_bow_and_the_pins_slide_and_the_gears_turn_only_while_open(self) -> None:
        moving = {r["name"]: r for r in self.hp["rotors"]}
        self.assertEqual(sorted(moving), sorted(["bow", "pins", *ea.GEARS]))
        for name, far in (("bow", OPEN_M - CLOSED_M), ("pins", ship.PINS_OPEN_M)):
            self.assertAlmostEqual(moving[name]["swing"]["open_m"], -far, delta=0.1, msg=f"{name} goes forward")
            self.assertEqual(moving[name]["swing"]["move_s"], 40.0)
            self.assertEqual(moving[name]["axis"], [0.0, 0.0, 1.0])
        for name in ea.GEARS:
            self.assertTrue(moving[name]["runs_open"], name)
            self.assertNotIn("swing", moving[name])
            self.assertLess(abs(moving[name]["spin_rad_s"]), 0.25, "slowly")

    def test_its_far_meshes_are_light_and_hold_its_outline(self) -> None:
        for name, piece in self.manifest["pieces"].items():
            mesh = piece["mesh"]
            self.assertEqual(len(mesh["lods"]), 1, name)
            self.assertLess(mesh["lods"][0]["triangles"], min(4000, mesh["triangles"]), name)
            if name != "pins":  # thin rods, seen end on only through the halves they run in
                mesh_checks.assert_far_mesh_holds(self, self.dir, mesh, self.manifest["dimensions_m"]["length"], name)

    def test_unarmed_with_four_engines_and_its_lights(self) -> None:
        self.assertEqual(loadout.problems(self.hp, loadout.read(), "ea_mining_transport"), [])
        self.assertEqual(self.hp["weapons"], [])
        self.assertEqual(self.hp.get("bays", []), [])
        self.assertEqual(len(self.hp["engines"]), 4)
        self.assertAlmostEqual(sum(e["share"] for e in self.hp["engines"]), 1.0)
        self.assertEqual(hull_gates.painted_engine_light(self.dir, self.hp), {}, "its nozzles are dark until the game lights them")
        roles = sorted(light["role"] for light in self.hp["lights"])
        self.assertEqual(roles, ["beacon", "beacon", "hold", "hold", "hold", "port", "starboard", "top"])

    def test_the_hold_is_on_the_interior_layer(self) -> None:
        pieces = self.manifest["pieces"]
        for name in ("hull", "bow"):
            self.assertGreater(pieces[name]["mesh"]["interior_triangles"], 1000, f"{name}: the sun does not light its hold through the shell")
        self.assertEqual(pieces["pins"]["mesh"].get("interior_triangles", 0), 0)

    def _hull(self, opened: bool, but: str = "-") -> cg.Body:
        """Every collision shape in the body's frame, closed or open, but those whose names begin with ``but``."""
        names, sets = [], []
        for entry in self.manifest["collision"]["pieces"]:
            piece = self.manifest["pieces"][entry["piece"]]
            at = np.zeros(3) if entry["piece"] == cap.HULL_PIECE else np.array(piece["pivot"])
            slide = next((p.open_m for p in ea.PIECES if p.name == entry["piece"] and p.move_s > 0.0), 0.0) if opened else 0.0
            for shape in (q for q in entry["shapes"] if not q["name"].startswith(but)):
                names.append(shape["name"])
                sets.append(_shape_points(shape) + at + [0.0, 0.0, slide])
        return cg.Body(names, sets)

    def test_the_open_hold_takes_a_rock(self) -> None:
        """A rock 180 m across lies in the open hold clear of everything, the gears and the face too."""
        whole = self._hull(True)
        middle = 0.5 * (ship.PART_Z - ship.OPEN_M + ship.PART_Z) - self.offset[2]
        points = np.array([[math.sin(p) * math.cos(a), math.sin(p) * math.sin(a), math.cos(p)] for p in np.linspace(0.0, math.pi, 5) for a in np.linspace(0.0, 2.0 * math.pi, 9)[:-1]])
        rock = cg.Body(["rock"], [points * ROCK_R + [-self.offset[0], -self.offset[1], middle - ROCK_AHEAD_M]])
        gap, where = cg.gap(rock, whole)
        self.assertGreater(gap, 2.0, where)

    def test_four_docking_collars_face_forward_and_a_crew_shuttle_backs_onto_each(self) -> None:
        ports = {p["name"]: p for p in self.hp["docking_ports"]}
        self.assertEqual(sorted(ports), ["collar_lower_l", "collar_lower_r", "collar_upper_l", "collar_upper_r"])
        for name, port in ports.items():
            self.assertEqual((port["out"], port["up"], port["section"]), ([0.0, 0.0, -1.0], [0.0, 1.0, 0.0], "face"), name)
        if not SHUTTLE.exists():
            self.skipTest("ea_shuttle is not built")
        shuttle = cg.craft_body(SHUTTLE, None)
        hatch = np.array(json.loads(SHUTTLE.read_text(encoding="utf-8"))["docking_ports"][0]["position"])
        at = {name: np.array(p["position"]) + np.array(p["out"]) * DOCK_GAP_M - hatch for name, p in ports.items()}
        for name in ("collar_lower_l", "collar_upper_l"):
            rest = self._hull(False, name)
            for limit, (dx, dy, roll) in ((5.0, (0.0, 0.0, 0.0)), *((3.5, o) for o in OFF_LANE)):
                body = shuttle.moved(cg.rolled(np.eye(3), roll), at[name] + [dx, dy, 0.0])
                gap, where = cg.least_gap((body.moved(np.eye(3), (0.0, 0.0, -t)) for t in np.arange(0.0, 160.0, 4.0)), rest)
                self.assertGreaterEqual(gap, limit, f"{name} off by {(dx, dy, roll)} ({where})")
        mated = {name: shuttle.moved(np.eye(3), at[name]) for name in ports}
        names = sorted(mated)
        for i, a in enumerate(names):
            for b in names[i + 1:]:
                self.assertGreaterEqual(cg.gap(mated[a], mated[b])[0], 8.0, f"{a} and {b}")

    def test_the_hull_is_inside_the_capital_budget(self) -> None:
        budget = self.manifest["budget"]
        self.assertEqual(budget["class"], "capital")
        self.assertLessEqual(budget["triangles"], read_budgets()["capital"].triangles)
        sizes = [p.atlas_px for p in ea.PIECES]
        self.assertEqual(over_budget("capital", budget["triangles"], texture_mb(sizes, 1024), low_set_mb(sizes, 1024)), [])


@unittest.skipIf(source.missing(), source.missing())
class MiningTransportModelTests(unittest.TestCase):
    """The ship's modules as made, and against the model they are drawn from: silhouettes and sections with an IoU of 0.90 or more."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.placed = _placed()

    def test_the_spec_has_no_problems(self) -> None:
        self.assertEqual(cap.problems(ea.spec()), [])

    def test_no_two_walls_share_a_plane(self) -> None:
        parts = [(m.name, m.part.mesh) for ms in self.placed.values() for m in ms]
        hits = hull_gates.flicker_scan({"LOD0": parts})["LOD0"]
        self.assertEqual([f"{h.first} / {h.second}" for h in hits], [])

    def test_closed_it_is_the_model(self) -> None:
        from tools.refview.compare import compare_shapes, judge  # noqa: PLC0415

        model, built = fid.model(), _soup(self.placed)
        result = compare_shapes(model, built, CLOSED_M)
        self.assertEqual(judge({k: v.iou for k, v in result.views.items()}, result.ratios), [])
        for part, planes in fid.PLANES.items():
            with self.subTest(part=part):
                self.assertEqual([f"{p.name} {s.iou:.3f}" for p in planes if (s := section_score(model, built, p)).iou < PASS_IOU], [])

    def test_open_it_is_the_model_slid_apart(self) -> None:
        from tools.refview.compare import compare_shapes, judge  # noqa: PLC0415

        model, built = fid.model(True), _soup(self.placed, True)
        result = compare_shapes(model, built, OPEN_M)
        self.assertEqual(judge({k: v.iou for k, v in result.views.items()}, result.ratios), [])
        self.assertAlmostEqual(float(np.ptp(built[..., 2])), OPEN_M, delta=0.5)
        for plane in fid.OPEN_PLANES:
            self.assertGreaterEqual(section_score(model, built, plane).iou, PASS_IOU, plane.name)

    def test_the_gears_and_the_hold_are_the_models(self) -> None:
        gears = np.concatenate([m.part.mesh.vertices[m.part.mesh.faces] for name in ea.GEARS for m in self.placed[name]])
        for plane in fid.GEAR_PLANES:
            self.assertGreaterEqual(section_score(fid.gears(), gears, plane).iou, 0.95, plane.name)
        for z in fid.HOLD_Z:
            self.assertAlmostEqual(ship.wall_r(z), fid.hold_radius(z), delta=2.5, msg=f"the hold's wall at {z}")

    def test_the_sun_lights_all_of_the_skin_and_none_of_the_hold(self) -> None:
        """What lies in the hold is steel; the skin's paint, the sunken bands' floor and their windows are outside it."""
        inside = {"hold", "hold_dark", "rod"}
        for ms in self.placed.values():
            for m in (q for q in ms if q.section in ("sphere_fore", "sphere_aft")):
                mesh = m.part.mesh
                role = np.array([mat.name for mat in mesh.materials])[mesh.face_material]
                hold = ship.in_hold(m.section == "sphere_aft")(mesh.vertices[mesh.faces].mean(axis=1))
                steel = np.isin(role, [f"{st.PREFIX}_{r}" for r in inside])
                self.assertEqual(int((hold != steel).sum()), 0, m.name)

    def test_the_gears_mesh_as_they_turn(self) -> None:
        """Teeth that meet run at one speed: the sun turns against the planets, the ring with them."""
        spin = ship.gear_spins()
        for planet in ("gear_1", "gear_2", "gear_3"):
            self.assertAlmostEqual(spin["gear_sun"] * ship.TEETH_SUN, -spin[planet] * ship.TEETH_PLANET)
            self.assertAlmostEqual(spin["gear_ring"] * ship.TEETH_RING, spin[planet] * ship.TEETH_PLANET)

    def test_the_paint(self) -> None:
        """The ring round the face in the ship's color with no bar running aft of it, and warning stripes along both edges of the parting."""
        warned = set()
        for ms in self.placed.values():
            for m in ms:
                mesh = m.part.mesh
                names = np.array([mat.name for mat in mesh.materials])[mesh.face_material]
                z = mesh.vertices[mesh.faces][:, :, 2].mean(axis=1)
                ring = np.char.endswith(names.astype(str), "_stripe")
                on_sphere = m.section in ("sphere_fore", "sphere_aft")
                if on_sphere and ring.any():
                    self.assertLess(float(z[ring].max()), ship.RING_Z[1] + 0.5, f"{m.name}: no bars aft of the ring")
                warning = np.char.find(names.astype(str), "warning") >= 0
                if warning.any():
                    warned.add(m.section)
                    self.assertLess(float(np.abs(z[warning] - ship.PART_Z).max()), ship.STRIPES_M + 1.0, m.name)
        self.assertEqual(warned, {"sphere_fore", "sphere_aft"}, "both edges")
        self.assertEqual(sorted(st.WARNING), ["warning", "warning_dark"])


def _on_sphere(door_m: np.ndarray, angle: np.ndarray, aft: bool) -> tuple[np.ndarray, np.ndarray]:
    """Points on a half's skin so far from the doors at a bearing round the axis, and which way each faces."""
    z = ship.PART_Z + door_m * (1.0 if aft else -1.0)
    r = np.array([ship.skin_r(ship.mirrored(q) if aft else q) for q in z])
    middle = ship.mirrored(ship.SPHERE_Z) if aft else ship.SPHERE_Z
    p = np.column_stack([r * np.cos(angle), r * np.sin(angle), z])
    n = p - [0.0, 0.0, middle]
    return p, n / np.linalg.norm(n, axis=1)[:, None]


class MiningTransportWearTests(unittest.TestCase):
    """The worn finish: each kind of wear lies where the work puts it, at either strength."""

    COUNT = 4000

    @classmethod
    def setUpClass(cls) -> None:
        rng = np.random.Generator(np.random.PCG64(7))
        cls.angle, cls.share = rng.random(cls.COUNT) * 2.0 * math.pi, rng.random(cls.COUNT)

    def _mean(self, cover: wear.Cover, door: tuple[float, float], aft: bool, angle: np.ndarray | None = None) -> float:
        p, n = _on_sphere(door[0] + (door[1] - door[0]) * self.share, self.angle if angle is None else angle, aft)
        out = cover(p, n)
        self.assertTrue(bool(((out >= 0.0) & (out <= 1.0)).all()))
        return float(out.mean())

    def test_the_doors_are_bare_at_their_lips_and_painted_away_from_them(self) -> None:
        for name, worn in wear.STRENGTHS.items():
            for aft in (False, True):
                with self.subTest(strength=name, aft=aft):
                    steel = wear.shell_steel(worn, aft)
                    self.assertGreater(self._mean(steel, (0.2, 0.6), aft), 0.35)
                    self.assertLess(self._mean(steel, (25.0, 70.0), aft), 0.05)

    def test_dust_lies_on_top_and_not_below(self) -> None:
        for name, worn in wear.STRENGTHS.items():
            with self.subTest(strength=name):
                dust = wear.shell_dust(worn)
                top, keel = (self._mean(dust, (45.0, 80.0), False, a + 0.6 * (self.share - 0.5)) for a in (0.5 * math.pi, -0.5 * math.pi))
                self.assertGreater(top, 3.0 * keel)

    def test_the_stripes_and_the_ring_still_read(self) -> None:
        """Partly worn off: something is gone from each, and most of it is left."""
        ring = tuple(ship.PART_Z - z for z in reversed(ship.RING_Z))
        for name, worn in wear.STRENGTHS.items():
            for place, door in (("stripes", (1.0, ship.STRIPES_M)), ("ring", ring)):
                with self.subTest(strength=name, place=place):
                    gone = self._mean(wear.rubbed(worn), door, False)
                    self.assertGreater(gone, 0.05)
                    self.assertLess(gone, 0.5)

    def test_heavy_is_more_worn_than_medium(self) -> None:
        for cover, door in ((wear.shell_steel, (0.2, 5.0)), (wear.shell_streaks, (45.0, 85.0))):
            medium, heavy = (self._mean(cover(worn, True), door, True) for worn in (wear.MEDIUM, wear.HEAVY))
            self.assertGreater(heavy, medium, cover.__name__)

    def test_the_paint_is_dull_and_only_steel_shines(self) -> None:
        style = st.ea_mining_transport()
        self.assertEqual(style.surface["coat"]["share"], 0.0, "no clear coat")
        for role in (*st.PAINT, *st.WARNING):
            self.assertGreaterEqual(style.style.materials[role].roughness_value, 0.85, role)
        for module, coats in wear.layers(wear.MEDIUM, st.PAINT["hull"]).items():
            for coat in coats:
                self.assertTrue(coat.metal <= 0.0 or coat.color in (wear.STEEL, wear.KNOCKED), module)

    def test_every_worn_module_is_the_ships(self) -> None:
        if source.missing():
            self.skipTest(source.missing())
        self.assertLessEqual(set(wear.layers(wear.MEDIUM, 0)), {m.name for m in ea.spec().modules})


if __name__ == "__main__":
    unittest.main()
