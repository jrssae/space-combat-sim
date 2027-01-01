"""The capital framework's section model (M10-T05, D12.1; ``core/capital.py``), on a three-module hull: the checks a spec must
pass, the port twins, each section's collision inside the budget, and the hardpoint lists."""

from __future__ import annotations

import dataclasses
import unittest

import numpy as np

from tools.procgen.core import capital as cap
from tools.procgen.core import collision as col
from tools.procgen.parts import capital as cp
from tools.procgen.parts import capital_engines as engines
from tools.procgen.parts import capital_fittings as fittings
from tools.procgen.parts import capital_hull as hull
from tools.procgen.parts import capital_weapons as weapons
from tools.procgen.styles.capital import FRAMEWORK_GREY, Seamless

STYLE = FRAMEWORK_GREY.style


def small_spec(**changes: object) -> cap.CapitalSpec:
    """A hull, a turret on it and an engine on each quarter: sections ``core`` (a reactor) and ``engine_r`` with its twin."""
    body = hull.hull_section("body", (hull.Station(0.0, 10.0, 6.0, 2.0), hull.Station(60.0, 10.0, 6.0, 2.0)), STYLE).in_section("core")
    turret = weapons.turret_mount("turret", 4.0, STYLE).mounted((0.0, 6.0, 20.0)).in_section("core")
    engine = engines.engine_block("engine_r", (6.0, 6.0, 12.0), (1, 1), STYLE, share=0.5).translated((8.0, 0.0, 52.0))
    spec = cap.CapitalSpec(
        asset_id="small", generator_version=1, ship_class="cruiser",
        modules=(body, turret, engine.in_section("engine_r").on_side(cp.RIGHT)),
        sections=(cap.Section("core", "reactor", 0.6, 1.0e12), cap.Section("engine_r", "engine", 0.2)),
        style=FRAMEWORK_GREY, bridge=cap.Pose((0.0, 6.0, 5.0)),
    )
    return dataclasses.replace(spec, **changes)


class CapitalFrameworkTests(unittest.TestCase):
    def test_a_sound_spec_has_no_problems(self) -> None:
        self.assertEqual(cap.problems(small_spec()), [])

    def test_starboard_sections_and_modules_get_port_twins(self) -> None:
        spec = small_spec()
        self.assertEqual([s.name for s in cap.all_sections(spec)], ["core", "engine_r", "engine_l"])
        self.assertEqual([(m.name, m.section) for m in cap.all_modules(spec)],
                         [("body", "core"), ("turret", "core"), ("engine_r", "engine_r"), ("engine_l", "engine_l")])
        self.assertAlmostEqual(sum(s.hull_share for s in cap.all_sections(spec)), 1.0)
        twin = cap.Section("pod_r", "fuel", 0.1, 5.0, joint=(4.0, 1.0, 2.0)).twin()
        self.assertEqual((twin.name, twin.joint, twin.blast_energy_j), ("pod_l", (-4.0, 1.0, 2.0), 5.0))

    def test_each_broken_rule_is_named(self) -> None:
        spec = small_spec()
        core, engine = spec.sections
        body, turret, eng = spec.modules
        cases = {
            "unknown kind": dict(sections=(dataclasses.replace(core, kind="galley"), engine)),
            "add up to": dict(sections=(dataclasses.replace(core, hull_share=0.5), engine)),
            "needs a blast energy": dict(sections=(dataclasses.replace(core, blast_energy_j=0.0), engine)),
            "only reactor, magazine and fuel": dict(sections=(core, dataclasses.replace(engine, blast_energy_j=1.0))),
            "unknown piece": dict(sections=(core, dataclasses.replace(engine, piece="ring"))),
            "above zero": dict(sections=(dataclasses.replace(core, hull_share=0.0), dataclasses.replace(engine, hull_share=0.5))),
            "unknown section": dict(modules=(body, turret.in_section("keel"), eng)),
            "has no module": dict(sections=(dataclasses.replace(core, hull_share=0.5), engine, cap.Section("spare", "structure", 0.1))),
            "module names must be unique": dict(modules=(body, turret, eng, turret)),
            "hardpoint names must be unique": dict(modules=(body, turret, eng, weapons.turret_mount("turret", 2.0, STYLE).in_section("core"))),
            "thrust shares": dict(modules=(body, turret)),
            "ends in _r": dict(modules=(body, turret.on_side(cp.RIGHT), eng)),
            "section names must be unique": dict(sections=(core, engine, dataclasses.replace(engine, hull_share=1e-9))),
            "needs a spin": dict(pieces=(cap.PieceSpec(), cap.PieceSpec("ring", 512))),
            "does not spin": dict(pieces=(cap.PieceSpec(spin_rad_s=0.1),)),
            "include 'hull'": dict(pieces=(cap.PieceSpec("body"),)),
        }
        for words, change in cases.items():
            if words == "thrust shares":  # one engine alone gives half the thrust
                change = dict(modules=(body, turret, eng.on_side(cp.CENTRE).in_section("core")), sections=(dataclasses.replace(core, hull_share=1.0),))
            found = cap.problems(small_spec(**change))
            self.assertTrue(any(words in p for p in found), f"{words!r} not in {found}")

    def test_a_broken_spec_is_not_built(self) -> None:
        from pathlib import Path
        from tools.procgen.core.context import BuildContext

        spec = small_spec(sections=(cap.Section("core", "reactor", 0.9, 1.0), cap.Section("engine_r", "engine", 0.2)))
        with self.assertRaisesRegex(ValueError, "small: the sections' hull shares add up to 1.3"):
            cap.build(spec, BuildContext(Path("unused"), seed=1))

    def test_each_section_gets_its_modules_shapes_inside_the_budget(self) -> None:
        spec = small_spec()
        shapes = cap.section_shapes(cap.all_modules(spec), cap.all_sections(spec), col.Budget(max_shapes=64))
        self.assertEqual(list(shapes), ["core", "engine_r", "engine_l"])
        self.assertEqual({s.name for s in shapes["core"]}, {"body_00", "turret", "turret_guns"})
        self.assertEqual({s.name for s in shapes["engine_l"]}, {"engine_l", "engine_l_bell"})
        tight = cap.section_shapes(cap.all_modules(spec), cap.all_sections(spec), col.Budget(max_shapes=2))
        self.assertTrue(all(len(group) <= 2 for group in tight.values()), "merged down to the budget")
        centre = np.array([[0.0, 0.0, 30.0]])
        self.assertEqual(float(col.gaps(tight["core"], centre).max()), 0.0, "the merged shapes still hold the hull")

    def test_the_skin_dresses_hull_and_fittings_and_leaves_bare_parts(self) -> None:
        mast = fittings.antenna("mast", 5.0, STYLE).mounted((0.0, 6.0, 40.0)).in_section("core")
        spec = small_spec(modules=(*small_spec().modules, mast))
        by_name = {m.name: m for m in cap.dressed(spec, 42)}
        self.assertTrue(by_name["body"].part.seams and by_name["turret"].part.seams)
        self.assertFalse(by_name["mast"].part.seams, "an antenna is bare")
        self.assertNotEqual(by_name["body"].part.seams.features(), by_name["turret"].part.seams.features())
        bare = cap.dressed(dataclasses.replace(spec, style=dataclasses.replace(FRAMEWORK_GREY, skin=Seamless())), 42)
        self.assertFalse(any(m.part.seams for m in bare), "a seamless skin draws no seams (Q46)")

    def test_hardpoints_are_listed_by_kind_in_the_body_frame(self) -> None:
        spec = small_spec()
        offset = np.array([0.0, 1.0, 30.0])
        lists = cap.hardpoint_lists(cap.all_modules(spec), offset)
        self.assertEqual({k: [e["name"] for e in v] for k, v in lists.items()},
                         {"weapons": ["turret"], "bays": [], "engines": ["engine_r", "engine_l"], "lights": [], "marks": []})
        turret = lists["weapons"][0]
        self.assertEqual((turret["kind"], turret["section"], turret["forward"], turret["up"]), ("turret", "core", [0.0, 0.0, -1.0], [0.0, 1.0, 0.0]))
        module = spec.modules[1]
        np.testing.assert_allclose(turret["position"], module.hardpoints[0].position - offset, atol=1e-5)
        right, left = lists["engines"]
        self.assertEqual((right["thrust"], right["exhaust"], right["share"]), ([0.0, 0.0, -1.0], [0.0, 0.0, 1.0], 0.5))
        self.assertEqual(left["position"], [-right["position"][0], right["position"][1], right["position"][2]])
        self.assertEqual((right["section"], left["section"]), ("engine_r", "engine_l"))

    def test_a_docking_collar_is_listed_as_a_docking_port_only_where_a_hull_has_one(self) -> None:
        spec = small_spec()
        offset = np.array([0.0, 1.0, 30.0])
        self.assertNotIn("docking_ports", cap.hardpoint_lists(cap.all_modules(spec), offset), "a hull without collars writes what it always did")
        body = spec.modules[0]
        collar = cp.Hardpoint("collar", cp.DOCK, (4.0, 2.0, -10.0), (0.0, 0.0, -2.0), (0.0, 1.0, 0.0), {"radius_m": 2.6})
        with_collar = (dataclasses.replace(body, hardpoints=(*body.hardpoints, collar)), *spec.modules[1:])
        (port,) = cap.hardpoint_lists(with_collar, offset)["docking_ports"]
        self.assertEqual(port, {"name": "collar", "section": body.section, "position": [4.0, 1.0, -40.0], "out": [0.0, 0.0, -1.0],
                                "up": [0.0, 1.0, 0.0], "radius_m": 2.6})

    def test_a_piece_spins_or_has_two_poses(self) -> None:
        def wrong(**motion: float) -> list[str]:
            return cap.problems(small_spec(pieces=(cap.PieceSpec(), cap.PieceSpec("engine_r", 512, **motion))))

        self.assertEqual(wrong(closed_deg=-40.0, move_s=4.0), [])
        self.assertEqual(wrong(spin_rad_s=0.2), [])
        self.assertTrue(any("not both" in p for p in wrong(closed_deg=40.0, move_s=4.0, spin_rad_s=0.2)))
        self.assertTrue(any("in some time" in p for p in wrong(closed_deg=40.0)))
        self.assertTrue(any("180 degrees" in p for p in wrong(closed_deg=200.0, move_s=4.0)))
        self.assertTrue(any("spin or swing" in p for p in cap.problems(small_spec(pieces=(cap.PieceSpec(closed_deg=5.0, move_s=1.0),)))))
        self.assertEqual(wrong(fixed=True), [], "one that stands still may break off by itself")
        self.assertTrue(any("not both" in p for p in wrong(fixed=True, spin_rad_s=0.2)))
        self.assertEqual(cap.PieceSpec("a", fixed=True).motion(), {"spin_rad_s": 0.0, "fixed": True})
        self.assertEqual(cap.PieceSpec("a", closed_deg=-40.0, move_s=4.0).motion(), {"spin_rad_s": 0.0, "swing": {"closed_deg": -40.0, "move_s": 4.0}})
        self.assertEqual(cap.PieceSpec("a", spin_rad_s=0.2).motion(), {"spin_rad_s": 0.2}, "a drum writes what it always did")

    def test_a_piece_slides_open_and_another_runs_while_it_is(self) -> None:
        def wrong(slide: dict, spin: dict) -> list[str]:
            core, quarter = small_spec().sections
            sections = (dataclasses.replace(core, piece="jaw"), dataclasses.replace(quarter, piece="gear"))
            return cap.problems(small_spec(sections=sections, pieces=(cap.PieceSpec(), cap.PieceSpec("jaw", 512, **slide), cap.PieceSpec("gear", 512, **spin))))

        opens, runs = dict(open_m=-20.0, move_s=4.0), dict(spin_rad_s=0.1, runs_open=True)
        self.assertFalse([p for p in wrong(opens, runs) if "'jaw'" in p or "'gear'" in p])
        self.assertTrue(any("in some time" in p for p in wrong(dict(open_m=-20.0), runs)))
        self.assertTrue(any("'jaw'" in p for p in wrong(dict(opens, closed_deg=40.0), runs)), "a turn or a slide, not both")
        self.assertTrue(any("only a spin runs" in p for p in wrong(dict(closed_deg=40.0, move_s=4.0), runs)), "nothing opens")
        self.assertEqual(cap.PieceSpec("a", **opens).motion(), {"spin_rad_s": 0.0, "swing": {"open_m": -20.0, "move_s": 4.0}})
        self.assertEqual(cap.PieceSpec("a", **runs).motion(), {"spin_rad_s": 0.1, "runs_open": True})

    def test_a_fixed_piece_stands_beside_the_hull_and_does_not_move(self) -> None:
        def wrong(*pieces: cap.PieceSpec) -> list[str]:
            return [p for p in cap.problems(small_spec(pieces=pieces)) if "fixed" in p or "'rock'" in p]

        self.assertEqual(wrong(cap.PieceSpec(), cap.PieceSpec("rock", 512, fixed=True)), [])
        self.assertTrue(wrong(cap.PieceSpec(), cap.PieceSpec("rock", 512)), "one that is not fixed must move")
        self.assertTrue(wrong(cap.PieceSpec(), cap.PieceSpec("rock", 512, fixed=True, spin_rad_s=0.1)))
        self.assertTrue(wrong(cap.PieceSpec(fixed=True)), "the hull is no such piece")

    def test_emitters_and_their_meeting_point_go_together_on_the_hull_that_stands_still(self) -> None:
        spec = small_spec()
        offset = np.array([0.0, 1.0, 30.0])
        self.assertNotIn("emitters", cap.hardpoint_lists(cap.all_modules(spec), offset), "a hull without them writes what it always did")
        body, turret, engine = spec.modules
        tips = tuple(cp.Hardpoint(f"tip_{k}", cp.EMITTER, (x, y, -5.0), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0))
                     for k, (x, y) in enumerate(((6.0, 4.0), (-6.0, 4.0), (6.0, -4.0), (-6.0, -4.0))))
        four = (dataclasses.replace(body, hardpoints=(*body.hardpoints, *tips)), turret, engine)
        meeting = cap.MeetingPoint("meeting", (0.0, 0.0, -5.0))
        self.assertEqual(cap.problems(small_spec(modules=four, meeting_point=meeting)), [])
        first = cap.hardpoint_lists(four, offset)["emitters"][0]
        self.assertEqual(first, {"name": "tip_0", "section": "core", "position": [6.0, 3.0, -35.0], "forward": [0.0, 0.0, -1.0], "up": [0.0, 1.0, 0.0]})
        for broken in (dict(modules=four), dict(meeting_point=meeting)):
            self.assertTrue(any("go together" in p for p in cap.problems(small_spec(**broken))), broken)
        named = cap.MeetingPoint("tip_0", (0.0, 0.0, -5.0))
        self.assertTrue(any("hardpoint's name" in p for p in cap.problems(small_spec(modules=four, meeting_point=named))))
        core, quarter = spec.sections
        moving = dict(sections=(dataclasses.replace(core, piece="ring"), quarter), pieces=(cap.PieceSpec(), cap.PieceSpec("ring", 512, spin_rad_s=0.1)))
        self.assertTrue(any("piece that moves" in p for p in cap.problems(small_spec(modules=four, meeting_point=meeting, **moving))))

    def test_a_cradle_is_listed_with_its_approach_only_where_a_hull_has_pads(self) -> None:
        spec = small_spec()
        offset = np.array([0.0, 1.0, 30.0])
        self.assertNotIn("cradles", cap.hardpoint_lists(cap.all_modules(spec), offset), "a hull without pads writes what it always did")
        body = spec.modules[0]
        pad = cp.Hardpoint("pad_000", cp.CRADLE, (0.0, 9.0, -10.0), (0.0, 0.0, -1.0), (0.0, 2.0, 0.0), {"ring": "mid", "craft": "raider_fighter", "approach_m": 60.0})
        with_pad = (dataclasses.replace(body, hardpoints=(*body.hardpoints, pad)), *spec.modules[1:])
        (cradle,) = cap.hardpoint_lists(with_pad, offset)["cradles"]
        self.assertEqual(cradle, {"name": "pad_000", "section": body.section, "position": [0.0, 8.0, -40.0], "ring": "mid", "craft": "raider_fighter",
                                  "forward": [0.0, 0.0, -1.0], "up": [0.0, 1.0, 0.0], "approach_from": [0.0, 68.0, -40.0],
                                  "approach": [0.0, -1.0, 0.0], "release": [0.0, 1.0, 0.0]})

    def test_jets_and_a_beams_other_barrels_are_listed_in_the_body_frame_only_where_a_hull_has_them(self) -> None:
        spec = small_spec()
        offset = np.array([0.0, 1.0, 30.0])
        self.assertNotIn("jets", cap.hardpoint_lists(cap.all_modules(spec), offset), "a hull without jets writes what it always did")
        body = spec.modules[0]
        jet = cp.Hardpoint("jet", cp.JET, (4.0, 2.0, -10.0), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0), {"radius_m": 0.9})
        beam = cp.Hardpoint("beam", cp.BEAM, (0.0, 2.0, -20.0), (0.0, 0.0, -1.0), (0.0, 1.0, 0.0), {"more_tips": [(3.0, 5.0, -20.0), (-3.0, 5.0, -20.0)]})
        lists = cap.hardpoint_lists((dataclasses.replace(body, hardpoints=(*body.hardpoints, jet, beam)), *spec.modules[1:]), offset)
        self.assertEqual(lists["jets"], [{"name": "jet", "section": body.section, "position": [4.0, 1.0, -40.0], "thrust": [0.0, 0.0, -1.0],
                                          "exhaust": [0.0, 0.0, 1.0], "radius_m": 0.9}])
        self.assertEqual(lists["weapons"][0]["more_tips"], [[3.0, 4.0, -50.0], [-3.0, 4.0, -50.0]])

    def test_braking_engines_are_listed_in_the_body_frame_only_where_a_hull_has_them(self) -> None:
        spec = small_spec()
        offset = np.array([0.0, 1.0, 30.0])
        self.assertNotIn("retros", cap.hardpoint_lists(cap.all_modules(spec), offset), "a hull without retros writes what it always did")
        body = spec.modules[0]
        mouth = {"share": 0.5, "radius_m": cp.slot_radius(4.0, 20.0), "throat": cp.throat(4.0, 20.0, 0.9, 6.0, slot=True)}
        retro = cp.Hardpoint("retro_r", cp.RETRO, (4.0, -2.0, 0.0), (0.0, 0.0, 1.0), (0.0, 1.0, 0.0), mouth)
        lists = cap.hardpoint_lists((dataclasses.replace(body, hardpoints=(*body.hardpoints, retro)), *spec.modules[1:]), offset)
        self.assertEqual(lists["retros"], [{"name": "retro_r", "section": body.section, "position": [4.0, -3.0, -30.0], "thrust": [0.0, 0.0, 1.0],
                                            "exhaust": [0.0, 0.0, -1.0], "share": 0.5, "radius_m": 9.87,
                                            "throat": {"half_m": [4.0, 20.0], "floor": 0.9, "depth_m": 6.0, "slot": True}}])
        self.assertEqual([e["name"] for e in lists["engines"]], ["engine_r"], "they are no main engines")

    def test_a_slots_radius_is_the_round_mouths_as_large(self) -> None:
        self.assertEqual(cp.slot_radius(5.0, 5.0), 5.0)
        self.assertAlmostEqual(np.pi * cp.slot_radius(4.0, 20.0) ** 2, np.pi * 16.0 + 8.0 * 32.0, delta=0.5)

    def test_the_sample_spacing_follows_the_length(self) -> None:
        self.assertEqual([cap.default_spacing(length) for length in (60.0, 300.0, 600.0, 3000.0)], [0.5, 1.0, 2.0, 4.0])


if __name__ == "__main__":
    unittest.main()
