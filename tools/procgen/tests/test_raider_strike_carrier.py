"""``raider_strike_carrier`` (M10-T122, Q25-Q30 with the length and the bay of 2026-12-14; M10-T148): the raiders' strike carrier
on the capital framework, drawn with its source model's own faces (under Git LFS) and laid out from the shells measured off it.
The source model is fetched and drawn whole within the cruiser budget, the engine's bell at its own detail. Files, size, sections,
no weapons, the eighteen cradles on the drum's arms and the two rings with a raider swept onto each, the docking bay in the drum's
bore (on the interior layer, clear, closed and as deep as the spec) with each visiting craft swept down the berth's lane through
the mouth, the bridge's gallery, the engine, the jump point, the lights, collision coverage, the class budget, the steel paint,
and the recipe's final gates (one hull, no flicker, no smooth-shaded corner).

The expected numbers are typed in from docs/assets-capital.md, data/capitals/loadouts.json and the generator's docstring.
"""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import raider_strike_carrier as rsc
from tools.procgen.core import capital as cap
from tools.procgen.core import color
from tools.procgen.core import loadout
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.budgets import over_budget, low_set_mb, texture_mb
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Material, Mesh
from tools.procgen.core.glb import read_glb
from tools.procgen.parts import capital as cp
from tools.procgen.parts import raider_carrier_hull as hull
from tools.procgen.parts import raider_carrier_shells as rcs
from tools.procgen.parts import raider_carrier_source as source
from tools.procgen.styles.raider_capital import carrier_style
from tools.procgen.tests import bay_interiors
from tools.procgen.tests import convex_gap as cg
from tools.procgen.tests.budget_table import read_budgets
from tools.refview import hull_gates

ROOT = Path(__file__).resolve().parents[3]
CRAFT_DIR = ROOT / "assets" / "generated"
FOLDS = ROOT / "data" / "ships" / "wing_folds.json"
TEST_OPTIONS = {"atlas_px": 1024, "detail_px": 128}  # the default sample spacing: the coverage check needs it; its charts need 1 024 px
LENGTH, SPAN, HEIGHT = 293.2, 224.2, 221.2
SECTIONS = ("drum", "bridge", "ring_mid", "ring_outer", "spine", "reactor", "box_r", "box_l", "fuel", "engine")
# A ring's cradles: how many, and their clock angles (degrees from up; each but 0 and 180 has a twin to port).
RINGS = {"drum": (3, (0, 120)), "mid": (6, (0, 60, 120, 180)), "outer": (9, (0, 40, 80, 120, 160))}
FIGHTER = "raider_fighter"
REST_GAP_M = 0.05  # CarrierDock.DOCK_GAP_M: a docked craft's belly over its pad or the deck
PAD_HEIGHTS_M = (60.0, 30.0, 15.0, 8.0, 4.0, 2.0, 1.0, 0.5)  # a fighter comes down onto its pad from the approach point
# The frame's clear opening over the landing deck, the hall across from the deck to the roof, the hall's depth.
MOUTH_M, HALL_M, DEPTH_M = (46.253, 30.792), (48.56, 31.642), 63.09
# The berth's lane is swept from the berth to clear of the bow; every craft is tens of meters long, so at 2 m steps it overlaps
# any lip of the frame along the lane at every step.
SWEEP_OUT_M, SWEEP_STEP_M = 150.0, 2.0
OFF_LANE = [(dx, dy, roll) for dx in (-0.75, 0.75) for dy in (-0.75, 0.75) for roll in (-2.0, 2.0)]
DECK_SHAPES = ("drum_deck",)  # a berthed craft stands on it
SHAPE_BUDGET = 180  # the hull's collision shapes, all sections


def _segment_gap(point: np.ndarray, a: np.ndarray, b: np.ndarray) -> float:
    """How far ``point`` is from the segment ``a``-``b``."""
    t = float(np.clip(np.dot(point - a, b - a) / np.dot(b - a, b - a), 0.0, 1.0))
    return float(np.linalg.norm(point - (a + t * (b - a))))


class RaiderStrikeCarrierBuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls._tmp.name) / rsc.ASSET_ID
        cls.out = rsc.build(BuildContext(cls.dir, seed=42, options=TEST_OPTIONS))
        cls.manifest = manifest_io.read_manifest(cls.dir)
        cls.hp = json.loads((cls.dir / "hardpoints.json").read_text(encoding="utf-8"))
        cls.offset = np.array(cls.manifest["centroid_offset"])
        cls.sections = {s["name"]: s for s in cls.manifest["sections"]}

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def authored(self, point: list[float]) -> np.ndarray:
        """A built point in the generator's frame (the bow's tip at z 0, the drum's axis on x = y = 0)."""
        return np.array(point) + self.offset

    def test_built_and_covered(self) -> None:
        self.assertEqual(self.out.warnings, (), "the collision covers the hull")
        manifest_io.validate_manifest(self.manifest)
        cover = self.manifest["collision"]["coverage"]
        self.assertEqual((cover["covered"], cover["within_reach"]), (1.0, 1.0))
        shapes = sum(len(entry["shapes"]) for entry in self.manifest["collision"]["pieces"])
        self.assertLessEqual(shapes, SHAPE_BUDGET)

    def test_the_source_model_is_fetched_and_drawn_within_the_budget(self) -> None:
        self.assertEqual(source.missing(), "", "the model is in git under LFS: CI's jobs fetch it")
        ref, labels, _ = source.reference()
        self.assertEqual(len(np.unique(labels)), 537, "the model's 539 shells, the rail's two across the bay's back wall left out")
        drawn = hull.drawn_triangles()
        self.assertGreater(drawn, 0.75 * len(ref), "the model's detail is kept: only its densest shells are thinned")
        self.assertLessEqual(drawn, hull.DRAWN_TRIANGLES)
        (engine,) = [e for e in rcs.entries() if e["name"] == "engine"]
        self.assertEqual(len(hull.shell_triangles(engine)), len(source.shell(engine)), "the bell is drawn at the model's own detail")

    def test_size(self) -> None:
        dims = self.manifest["dimensions_m"]
        self.assertAlmostEqual(dims["length"], LENGTH, delta=0.005 * LENGTH)
        self.assertAlmostEqual(dims["span"], SPAN, delta=0.01 * SPAN)
        self.assertAlmostEqual(dims["height"], HEIGHT, delta=0.01 * HEIGHT)

    def test_the_sections(self) -> None:
        self.assertEqual(tuple(self.sections), SECTIONS)
        self.assertAlmostEqual(sum(s["hull_share"] for s in self.sections.values()), 1.0, places=9)
        self.assertGreater(self.sections["reactor"]["blast_energy_j"], 0.0)
        self.assertGreater(self.sections["fuel"]["blast_energy_j"], 0.0)
        self.assertEqual(list(self.manifest["pieces"]), [cap.HULL_PIECE], "nothing on it turns")

    def test_unarmed_with_one_engine_and_its_lights(self) -> None:
        self.assertEqual(loadout.problems(self.hp, loadout.read(), "raider_strike_carrier"), [])  # the game's carrier's loadout
        self.assertEqual(self.hp["weapons"], [], "no weapons (Q25)")
        (engine,) = self.hp["engines"]
        at = self.authored(engine["position"])
        np.testing.assert_allclose(at[:2], [0.0, 0.0], atol=1e-3)
        self.assertGreater(at[2], 0.95 * LENGTH, "at the stern, on the axis")
        self.assertEqual((engine["exhaust"], engine["share"], engine["section"]), ([0.0, 0.0, 1.0], 1.0, "engine"))
        self.assertEqual(sorted(light["role"] for light in self.hp["lights"]), ["bay", "beacon", "corner_glow", "port", "starboard", "top"])

    def test_the_jump_point_opens_ahead_of_the_bow_and_clears_the_hull(self) -> None:
        jump = self.hp["jump_point"]
        np.testing.assert_allclose(self.authored(jump["position"]), [0.0, 0.0, -rsc.JUMP_AHEAD_M], atol=1e-3)
        self.assertEqual(jump["forward"], [0.0, 0.0, -1.0])
        self.assertGreater(jump["mouth_radius_m"], 2.0 * 0.5 * max(SPAN, HEIGHT), "a mouth twice the hull across")

    # --- the cradles -----------------------------------------------------------------------------------------------------
    def test_eighteen_cradles_on_the_drum_and_the_rings(self) -> None:
        cradles = self.hp["cradles"]
        self.assertEqual(len(cradles), 18)
        self.assertEqual(len({c["name"] for c in cradles}), 18)
        for ring, (count, clocks) in RINGS.items():
            here = [c for c in cradles if c["ring"] == ring]
            self.assertEqual(len(here), count, ring)
            self.assertEqual({c["section"] for c in here}, {"drum" if ring == "drum" else f"ring_{ring}"}, f"{ring}: lost with its ring")
            self.assertEqual(sorted({int(c["name"].split("_")[1]) for c in here}), list(clocks), ring)
            self.assertEqual(len({round(float(np.hypot(*self.authored(c["position"])[:2])), 1) for c in here}), 1, f"{ring}: one radius")
        self.assertEqual({c["craft"] for c in cradles}, {FIGHTER})

    def test_a_cradle_holds_its_fighter_nose_forward_and_back_outward(self) -> None:
        for c in self.hp["cradles"]:
            at, up = self.authored(c["position"]), np.array(c["up"])
            self.assertEqual(c["forward"], [0.0, 0.0, -1.0], c["name"])
            self.assertAlmostEqual(float(np.linalg.norm(up)), 1.0, places=4)
            np.testing.assert_allclose(up[:2], at[:2] / np.hypot(at[0], at[1]), atol=1e-3, err_msg=c["name"])
            clock = abs(round(float(np.degrees(np.arctan2(up[0], up[1])))))
            self.assertEqual(clock, int(c["name"].split("_")[1]), c["name"])
            np.testing.assert_allclose(c["approach"], -up, atol=1e-6)
            np.testing.assert_allclose(c["release"], up, atol=1e-6)
            np.testing.assert_allclose(np.array(c["approach_from"]) - np.array(c["position"]), hull.CRADLE_APPROACH_M * up, atol=1e-3)

    def test_the_cradles_mirror_in_x(self) -> None:
        by_name = {c["name"]: c for c in self.hp["cradles"]}
        for name, c in by_name.items():
            if name.endswith("_r"):
                twin = by_name[cp.left_name(name)]
                np.testing.assert_allclose(twin["position"], np.array(c["position"]) * [-1, 1, 1], atol=1e-4)
                np.testing.assert_allclose(twin["up"], np.array(c["up"]) * [-1, 1, 1], atol=1e-4)
            elif not name.endswith("_l"):
                self.assertAlmostEqual(c["position"][0], 0.0, places=3)

    def _carrier(self, without: tuple[str, ...] = ()) -> cg.Body:
        """Every collision shape of the carrier but ``without``, in the body's frame."""
        names, sets = [], []
        for entry in self.manifest["collision"]["pieces"]:
            for shape in entry["shapes"]:
                if shape["name"] not in without:
                    names.append(shape["name"])
                    sets.append(cg.shape_points(shape))
        return cg.Body(names, sets)

    @staticmethod
    def _craft(craft: str) -> tuple[cg.Body, np.ndarray]:
        """A craft as it docks (its wings folded if it folds them) and the point of it that rests on a pad or the deck."""
        hp_path = CRAFT_DIR / craft / "hardpoints.json"
        fold = json.loads(FOLDS.read_text(encoding="utf-8")).get(craft)
        if fold is None:
            body = cg.craft_body(hp_path)
        else:
            joint = next(c["joint"] for c in json.loads(hp_path.read_text(encoding="utf-8"))["chunks"] if c["name"] == "wing_r")
            body = cg.craft_body(hp_path, (joint[0], joint[1]), float(fold["fold_deg"]))
        lo, hi = body.bounds()
        box = json.loads((CRAFT_DIR / craft / "manifest.json").read_text(encoding="utf-8"))
        belly = float(box["aabb_min"][1])
        return body, np.array([0.5 * (lo[0] + hi[0]), belly - REST_GAP_M, 0.5 * (lo[2] + hi[2])])

    def _need(self, *crafts: str) -> None:
        for craft in crafts:
            if not (CRAFT_DIR / craft / "hardpoints.json").exists():
                self.skipTest(f"{craft} is not built")

    def test_a_raider_reaches_every_cradle_and_rests_on_its_pad(self) -> None:
        """Eighteen raiders dock at once: each comes down its pad's own axis clear of the carrier, rests on the pad, and stands
        clear of the fighters on the pads beside it."""
        self._need(FIGHTER)
        body, rest = self._craft(FIGHTER)
        carrier = self._carrier()
        docked = []
        for c in self.hp["cradles"]:
            axes = cg.nose_along(c["forward"], c["up"])
            up, at = np.array(c["up"]), np.array(c["position"])
            for height in PAD_HEIGHTS_M:
                gap, where = cg.gap(body.moved(axes, at - axes @ rest + height * up), carrier)
                self.assertGreater(gap, 0.3, f"{c['name']} at {height} m ({where})")
            resting = body.moved(axes, at - axes @ rest)
            gap, where = cg.gap(resting, carrier)
            self.assertGreater(gap, -0.05, f"{c['name']}: not sunk in its pad ({where})")
            self.assertLess(gap, 0.3, f"{c['name']}: it rests on the pad ({where})")
            self.assertTrue(where.split(" / ")[1].startswith("pad_"), f"{c['name']} rests on {where}")
            docked.append((c["name"], resting))
        for k, (name, one) in enumerate(docked):
            for other_name, other in docked[k + 1:]:
                self.assertGreater(cg.gap(one, other)[0], 5.0, f"{name} and {other_name}")

    # --- the docking bay -------------------------------------------------------------------------------------------------
    def test_the_docking_bay_is_one_berth_for_visiting_craft(self) -> None:
        (b,) = self.hp["bays"]
        self.assertEqual((b["name"], b["kind"], b["section"]), (hull.BAY_NAME, cp.BAY, "drum"))
        self.assertEqual((b["forward"], b["up"]), ([0.0, 0.0, -1.0], [0.0, 1.0, 0.0]), "it opens at the bow")
        self.assertEqual((b["mouth_m"], b["depth_m"], b["aperture_m"]), (list(HALL_M), DEPTH_M, list(MOUTH_M)))
        self.assertEqual((b["capacity"], b["berths"]), (1, 1))
        self.assertEqual(b["berth_craft"], ["centauri_brezebel", "ea_shuttle", "ea_atmo_shuttle", "centauri_shuttle"])
        self.assertTrue(b["visitors"] and b["visitors_only"], "visiting craft only: the carrier's own fighters ride the cradles")
        hall = bay_interiors.halls(self.hp)[0]
        front = float((hall.centre + hall.axes[2] * hall.half[2] + self.offset)[2])
        self.assertAlmostEqual(abs(front), hull.hall_z()[0], places=2, msg="the hall begins behind the mouth's frame")

    def test_the_bay_has_a_door_that_shuts_the_bore_behind_the_mouths_frame(self) -> None:
        (door,) = self.hp["doors"]
        self.assertEqual((door["name"], door["section"]), (f"{hull.BAY_NAME}_door", "drum"))
        self.assertEqual((door["forward"], door["up"]), ([0.0, 0.0, -1.0], [0.0, 1.0, 0.0]), "it faces out of the mouth and rolls up")
        at = self.authored(door["position"])
        z0, z1 = hull.hall_z()
        self.assertTrue(z0 < at[2] < z0 + 1.0, "just behind the frame's back, ahead of the berth")
        half_w, half_h = hull.hall_half()
        w, h, _thick = door["size_m"]
        self.assertAlmostEqual(w, 2.0 * half_w, places=2, msg="as wide as the bore")
        self.assertAlmostEqual(at[1] - 0.5 * h, hull.deck_y(), places=2, msg="it shuts on the landing deck")
        self.assertAlmostEqual(at[1] + 0.5 * h, half_h, places=2, msg="and reaches the bore's roof")
        self.assertGreater(door["roll_s"], 5.0, "a door this tall takes its time")
        self.assertEqual(door["slats"], round(h / 0.9))
        plating = color.linear_to_srgb(np.asarray(carrier_style().style.material("hull_panel").albedo, dtype=float))
        np.testing.assert_allclose(door["colour"], plating, atol=1e-3, err_msg="the hull's plating colour, not a fighter bay's pale shutter")

    def test_the_hall_has_a_dim_white_lamp_that_stays_lit(self) -> None:
        (lamp,) = [light for light in self.hp["lights"] if light["role"] == "bay"]
        self.assertEqual(lamp["name"], f"{hull.BAY_NAME}_light", "the name the game finds a bay's lamp by")
        r, g, b = lamp["colour"]
        self.assertTrue(min(r, g, b) > 0.9, "white")
        self.assertTrue(0.0 < lamp["energy"] <= 8.0, "dim on the hall's dark steel")
        self.assertLess(lamp["attenuation"], 1.0, "soft: it falls off little across the hall")
        self.assertEqual(lamp["specular"], 0.0, "and leaves no hot spot on a wall")
        steel = carrier_style().style.material("interior")
        self.assertTrue(0.02 < max(steel.albedo) < 0.12, "the hall's walls are dark steel, not black: the lamp shows them")
        self.assertGreater(steel.roughness_value, 0.8, "matte")
        self.assertTrue(lamp["steady"], "lit with the door shut too: the bridge's gallery looks into the hall")
        at = self.authored(lamp["position"])
        z0, z1 = hull.hall_z()
        np.testing.assert_allclose(at, [0.0, 0.5 * (hull.hall_half()[1] + hull.deck_y()), 0.5 * (z0 + z1)], atol=1e-2)
        self.assertGreater(lamp["range_m"], z1 - z0, "it reaches the whole hall")

    def test_the_hall_has_a_dim_red_glow_in_its_four_corners(self) -> None:
        (glow,) = [light for light in self.hp["lights"] if light["role"] == hull.GLOW_ROLE]
        self.assertEqual(glow["name"], f"{hull.BAY_NAME}_glow", "the name the game finds a bay's glow by")
        r, g, b = glow["colour"]
        self.assertTrue(r > 0.9 and max(g, b) < 0.2, "red")
        self.assertLess(glow["level"], 0.4, "dim: no alarm lighting")
        at = self.authored(glow["position"])
        z0, z1 = hull.hall_z()
        half_w, half_h = hull.hall_half()
        np.testing.assert_allclose(at, [0.0, 0.5 * (half_h + hull.deck_y()), 0.5 * (z0 + z1)], atol=1e-2, err_msg="at the hall's middle")
        self.assertAlmostEqual(glow["half_depth_m"], 0.5 * (z1 - z0), places=2)
        outline = np.array(glow["outline"]) + at[:2]
        self.assertAlmostEqual(float(outline[:, 1].min()), hull.deck_y(), places=2, msg="the outline stands on the landing deck")
        self.assertAlmostEqual(float(outline[:, 1].max()), half_h, places=2, msg="and reaches the bore's roof")
        self.assertAlmostEqual(float(np.abs(outline[:, 0]).max()), half_w, places=2)
        x, y = outline[:, 0], outline[:, 1]
        self.assertGreater(float(np.sum(x * np.roll(y, -1) - np.roll(x, -1) * y)), 0.0, "counter-clockwise: the game takes its left as the inside")
        corners = np.array(glow["corners"]) + at[:2]
        self.assertEqual(len(corners), 4)
        self.assertEqual(sorted((bool(cx > 0), bool(cy > 0)) for cx, cy in corners), [(False, False), (False, True), (True, False), (True, True)])
        for corner in corners:
            gaps = [_segment_gap(corner, a, b) for a, b in zip(outline, np.roll(outline, -1, axis=0), strict=True)]
            self.assertLess(min(gaps), 1e-2, "each corner lies on the hall's walls")
        self.assertLess(glow["radius_m"], half_h, "a patch stays in its own corner")

    def test_the_bay_hall_is_on_the_interior_layer_clear_closed_and_as_deep_as_the_spec(self) -> None:
        bay_interiors.check(self, self.dir, self.manifest, self.hp, 1)
        mesh = self.manifest["pieces"]["hull"]["mesh"]
        skin, inner = self._drawn(mesh["file"]), self._drawn(mesh["interior_file"])
        (bay,) = self.hp["bays"]
        self.assertEqual(hull_gates.hall_strays(skin, bay), 0, "hull faces standing in the hall")
        self.assertEqual(hull_gates.hall_leaks(np.concatenate([skin, inner]), bay), [], "space seen through the hall's walls")
        self.assertAlmostEqual(hull_gates.hall_depth(np.concatenate([skin, inner]), bay), DEPTH_M, delta=0.5)

    def _drawn(self, file: str) -> np.ndarray:
        prims = [q for q in read_glb(self.dir / file).primitives if len(q.indices)]
        return np.concatenate([q.positions[q.indices.reshape(-1, 3)].astype(float) for q in prims])

    def _berth(self) -> tuple[np.ndarray, np.ndarray]:
        """The bay's berth as the game reads it (``BayBerths``): its point on the deck and its lane's way out."""
        (b,) = self.hp["bays"]
        forward, up = np.array(b["forward"]), np.array(b["up"])
        return np.array(b["exit"]) - up * (b["mouth_m"][1] / 3.0) - forward * 0.5 * b["depth_m"], forward

    def _lane_gap(self, craft: str, carrier: cg.Body, off: tuple[float, float, float] = (0.0, 0.0, 0.0)) -> tuple[float, str]:
        """The least gap from the craft to the carrier anywhere on the berth's lane, from the berth out past the bow."""
        body, rest = self._craft(craft)
        deck, way = self._berth()
        axes = cg.nose_along(way)

        def placed(out_m: float) -> cg.Body:
            return body.moved(cg.rolled(axes, off[2]), deck - axes @ rest + way * out_m + axes @ np.array([off[0], off[1], 0.0]))

        ends = [placed(t).bounds() for t in (0.0, SWEEP_OUT_M)]
        lane = carrier.near(np.min([e[0] for e in ends], axis=0) - 15.0, np.max([e[1] for e in ends], axis=0) + 15.0)

        def step_gap(t: float) -> tuple[float, str]:
            craft_at = placed(t)
            lo, hi = craft_at.bounds()
            return cg.gap(craft_at, lane.near(lo - 15.0, hi + 15.0))  # only the pieces within 15 m of it at this step

        return min((step_gap(t) for t in np.arange(0.0, SWEEP_OUT_M + 0.5, SWEEP_STEP_M)), key=lambda found: found[0])

    def test_every_visiting_craft_flies_the_lane_through_the_mouth_into_the_berth(self) -> None:
        """The liner the hall is sized for, the crew shuttle and the two shuttles that fold their wings: each one's collision,
        swept down the lane from outside the bow to the berth, stays clear of the mouth's frame, the hall and the rest of the
        hull, also when it is off the lane."""
        self._need(*hull.BAY_CRAFT)
        carrier = self._carrier(DECK_SHAPES)
        deck, way = self._berth()
        for craft in hull.BAY_CRAFT:
            body, rest = self._craft(craft)
            berthed = body.moved(cg.nose_along(way), deck - cg.nose_along(way) @ rest)
            lo, hi = berthed.bounds()
            self.assertGreaterEqual(float(lo[1]), float(deck[1]) - 0.25, f"{craft} stands on the deck (its boxes a hand larger than its skin)")
            self.assertGreater(min(float(lo[2] - (deck[2] - 0.5 * DEPTH_M)), float((deck[2] + 0.5 * DEPTH_M) - hi[2])), 1.0, f"{craft} lies wholly in the hall")
            centred, where = self._lane_gap(craft, carrier)
            self.assertGreaterEqual(centred, 1.0, f"{craft} on the lane ({where}): the deck stands 1.5 m over the frame's lower lip")
            worst = min(self._lane_gap(craft, carrier, off)[0] for off in OFF_LANE)
            self.assertGreaterEqual(worst, 0.3, f"{craft} off by 0.75 m and 2 degrees of roll")

    def test_the_bridge_looks_out_through_the_mouth_from_its_gallery(self) -> None:
        camera = self.hp["cockpit_camera"]
        at = self.authored(camera["position"])
        z0, z1 = hull.hall_z()
        self.assertEqual(camera["forward"], [0.0, 0.0, -1.0])
        self.assertTrue(z1 - 2.0 < at[2] < z1, "just ahead of the back wall's windows")
        self.assertGreater(at[1], hull.hall_half()[1] - (hull.hall_half()[1] - hull.deck_y()) / 3.0, "in the wall's upper third")
        (gallery,) = [m for m in rsc.modules() if m.name == "bridge_gallery"]
        self.assertEqual(gallery.section, "bridge")
        lit = [mat.name for mat in gallery.part.mesh.materials if sum(mat.emissive) > 0.0]
        self.assertTrue(lit, "its windows are lit")

    # --- the budget, the paint and the recipe's final gates --------------------------------------------------------------
    def test_the_hull_is_inside_the_cruiser_budget(self) -> None:
        budget = self.manifest["budget"]
        self.assertEqual(budget["class"], "cruiser")
        self.assertLessEqual(budget["triangles"], read_budgets()["cruiser"].triangles)
        self.assertEqual(over_budget("cruiser", budget["triangles"], texture_mb([4096], 1024), low_set_mb([4096], 1024)), [])

    def test_the_paint_is_steel_grey_with_no_green(self) -> None:
        r, g, b = self.manifest["mesh"]["mean_albedo"]
        self.assertLess(g, b, "a cool grey: never greener than it is blue")
        self.assertLess(max(r, g, b) - min(r, g, b), 0.08, "grey")

    def test_the_hull_is_one_piece_with_no_flicker_or_bleed(self) -> None:
        """The recipe's final gates (docs/howto-capital-ship.md, section 10): nothing stands off the hull, no two faces z-fight on
        the hull as built, on the files the game draws (the hull with the bay's interior layer, the far mesh), no corner is
        shaded round. It has no authored LOD1: the importer thins the hull's own faces."""
        mesh = self.manifest["pieces"]["hull"]["mesh"]
        drawn = [self._drawn(mesh["file"]), self._drawn(mesh["interior_file"])]
        self.assertEqual(hull_gates.one_hull(drawn), [])
        parts = [(m.name, m.part.mesh) for m in cp.with_twins(rsc.modules())]
        self.assertEqual(hull_gates.flicker_scan({"LOD0": parts})["LOD0"], [])
        self.assertEqual(hull_gates.bleed_scan(parts), [])
        far = self._drawn(self.manifest["mesh"]["lods"][0]["file"])
        self.assertEqual(hull_gates.one_hull([far], gap_m=1.0), [], "the far mesh keeps every part")
        files = {"LOD0": [("hull", self._soup(drawn[0])), ("interior", self._soup(drawn[1]))], "far": [("far", self._soup(far))]}
        self.assertEqual(hull_gates.flicker_scan(files), {"LOD0": [], "far": []}, "nor on the files as written")

    @staticmethod
    def _soup(tris: np.ndarray) -> Mesh:
        """Triangles as a mesh the scans read."""
        grey = (Material("grey", (0.5, 0.5, 0.5)),)
        return Mesh(tris.reshape(-1, 3), np.arange(3 * len(tris)).reshape(-1, 3), np.zeros(len(tris), dtype=int), grey)


if __name__ == "__main__":
    unittest.main()
