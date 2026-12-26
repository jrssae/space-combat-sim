"""``ea_panama``, the Panama-class transport, rebuilt to the capital recipe (M10-T97, Q123, Q130): the measured table, the 90 % rule's
silhouettes, a cut through every part, the per-piece fill, the detail checklist's sizes and places, the thinned mesh, the corner
lamps' posts and the accent's liveries. The craft's files, paint, drive and hardpoints are checked in test_ea_work_ships.py.

The checks against the reference are skipped where its model (references/, gitignored) is not in the checkout.
"""

from __future__ import annotations

import dataclasses
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ea_work_ships as ws
from tools.procgen.core import civilian as cv
from tools.procgen.core.budgets import CLASS_BUDGETS
from tools.procgen.core.geometry import Mesh
from tools.procgen.parts import ea_panama as pp
from tools.procgen.styles.ea_work_ships import PANAMA_LIVERIES, panama_band_tint

REPO = Path(__file__).resolve().parents[3]
REFERENCE_STL = REPO / "references" / ws.PANAMA_REFERENCE  # gitignored, on the maintainer's machine
LENGTH_M = 121.6
THINNING_COSTS = 0.01  # the thinned mesh's score against the whole table's
DRAWN_SHARE = 0.7  # the drawn mesh against the whole table's (hidden faces left out, flat sides refilled)
PIECES = 96  # the reference's shells of 0.3 m or more
# Two sets of three crossed vanes (beside the fore body's box and on the spine's flank) are bare planes in the reference, with no
# thickness; the build gives each a plate's (the measure script's PLATE_M or PLATE_THIN_M), and a cut along a plane without
# thickness reads nothing to fill. The waiver (docs/assets-civilian.md, "Panama: the rebuild").
FLAT_M = 1e-3


class EaPanamaRecipeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.style = ws.PANAMA.look.style
        cls.pieces = pp.assemble(cls.style)
        cls.whole = pp.assemble(cls.style, full=True)
        cls.table = pp.measured()
        cls._reference = None

    # --- helpers --------------------------------------------------------------------------------------------------------
    @classmethod
    def reference(cls) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
        """The reference's triangles in the ship's frame, the same with each shell's gaps filled, and its shell labels."""
        if cls._reference is None:
            from tools.refview import ea_shuttle_measure as measure
            from tools.refview import refview

            raw, _ = refview.read_stl(REFERENCE_STL)
            model = refview.to_ship_frame(raw, refview.file_rotation(*ws.PANAMA_REFERENCE_MAPPING), LENGTH_M)[0]
            labels = refview.shells(model)
            cls._reference = (model, np.concatenate([measure.closed(model[labels == i]) for i in np.unique(labels)]), labels)
        return cls._reference

    @staticmethod
    def triangles(pieces) -> np.ndarray:
        hull = Mesh.concatenate(p.part.mesh for p in cv.with_twins(pieces))
        return hull.vertices[hull.faces]

    def by_name(self) -> dict[str, Mesh]:
        return {p.part.name: pp.drawn(p.part.mesh) for p in self.pieces}  # as drawn

    # --- the table ------------------------------------------------------------------------------------------------------
    def test_the_table_holds_slabs_not_a_mesh(self) -> None:
        """The reference as stacks of slabs, each a section's corners where it starts and where it ends: no triangle of it."""
        t = self.table
        self.assertEqual((t["source"], t["length_m"], tuple(t["mapping"])), (REFERENCE_STL.name, LENGTH_M, ws.PANAMA_REFERENCE_MAPPING))
        self.assertEqual(set(t), {"_licence", "source", "mapping", "length_m", "min_piece_m", "shells"})
        self.assertTrue(t["_licence"].startswith("CC BY-NC-SA 4.0"), "the table keeps the reference's licence (Q118)")
        self.assertEqual(len(t["shells"]), PIECES, "every shell of 0.3 m or more")
        self.assertEqual({e["side"] for e in t["shells"]}, {"a"}, "a lopsided hull: every shell measured where it sits")
        for shell in t["shells"]:
            self.assertEqual(set(shell) - {"frame"}, {"name", "side", "axis", "box", "slabs"})
            if "frame" in shell:
                frame = np.array(shell["frame"])
                np.testing.assert_allclose(frame @ frame.T, np.eye(3), atol=1e-6, err_msg="a measured frame is a true rotation")
            for t0, t1, outlines in shell["slabs"]:
                self.assertLessEqual(t0, t1)
                self.assertTrue(all(len(corner) == 4 for outline in outlines for corner in outline))
        named = {s["name"] for s in t["shells"]} - {""}
        self.assertEqual(named, {"hold", "fore_body", "front_wall", "stern_wall", "spine", "tube_nose", "tube_collar", "lower_tube", "fore_box",
                                 "port_band", "port_plate", "port_panel", "roof_slab", "keel_slab", "roof_hatch", "keel_hatch", "core",
                                 "engine_l", "engine_r", "tank_up", "tank_down", "tank_strut", "disc_tank", "disc_arm", "drum_up", "drum_down",
                                 "drum_post", "rail", "rail_end", "strip", "vane"})  # fmt: skip
        self.assertEqual(sum(s["name"] == "rail" for s in t["shells"]), 8, "four rails round each bell")

    # --- the shape against the reference --------------------------------------------------------------------------------
    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_the_silhouettes_score_ninety_percent_against_the_model(self) -> None:
        from tools.refview import compare

        model, _, _ = self.reference()
        result = compare.compare_shapes(model, self.triangles(self.pieces), LENGTH_M)
        self.assertEqual(compare.judge({n: v.iou for n, v in result.views.items()}, result.ratios), [])
        for view, score in result.views.items():
            self.assertGreater(score.iou, 0.99, view)

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_every_part_s_sections_score_ninety_percent_against_the_model(self) -> None:
        """A cut through every part seen up close, each 0.90 or better (read CLOSED where the plane says so); and the thinned mesh
        scores what the whole table does, less the thinning's cost."""
        from tools.refview.sections import PASS_IOU, SectionPlane, section_score

        model, closed, _ = self.reference()
        build, whole = self.triangles(self.pieces), self.triangles(self.whole)
        self.assertEqual({part for part, *_ in ws.PANAMA_SECTION_PLANES},
                         {"bow_spine", "tube_nose", "fore_body", "fore_box", "tube_collar", "lower_tube", "hold", "port_band", "port_panels",
                          "port_plate", "roof_slab", "keel_slab", "roof_hatch", "keel_hatch", "core", "engine_l", "engine_r", "dome_up",
                          "dome_down", "disc_tank", "drum_up", "drum_down", "drum_posts", "profile", "plan"}, "a cut through every part")  # fmt: skip
        self.assertEqual(len(ws.PANAMA_SECTION_PLANES), 64)
        failures = []
        for part, axis, value, window, pixel, flags in ws.PANAMA_SECTION_PLANES:
            plane = SectionPlane(part, axis, value, window)
            against = closed if ws.CLOSED in flags else model
            score, full = section_score(against, build, plane, pixel).iou, section_score(against, whole, plane, pixel).iou
            if score < PASS_IOU or score < full - THINNING_COSTS:
                failures.append(f"{part} at {'xyz'[axis]} {value:.2f}: {score:.3f} (the whole table {full:.3f})")
        self.assertEqual(failures, [])

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_every_piece_of_the_model_is_filled(self) -> None:
        """T97's per-piece check: each shell's cut read as it is, against the reference with its gaps filled and by its outline; the
        best counts. Every shell with a thickness fills; the six bare vanes are the waiver."""
        from tools.refview.piece_fill import shell_planes
        from tools.refview.sections import PASS_IOU, section_score

        model, closed, labels = self.reference()
        build = self.triangles(self.pieces)
        planes = shell_planes(model)
        self.assertEqual(len(planes), PIECES)
        flat = 0
        for i in np.unique(labels):
            points = model[labels == i].reshape(-1, 3)
            flat += float(np.ptp(points, axis=0).max()) >= 0.3 and float(np.ptp(points, axis=0).min()) < FLAT_M
        unfilled, waived = [], 0
        for plane, pixel in planes:
            best = max(section_score(model, build, plane, pixel).iou, section_score(closed, build, plane, pixel).iou,
                       section_score(closed, build, dataclasses.replace(plane, outline=True), pixel).iou)  # fmt: skip
            if best < PASS_IOU:
                sizes = [float(s) for s in plane.name.split(", ")[-1].removesuffix(" m").split(" x ")]
                if min(sizes) < 0.05:
                    waived += 1
                else:
                    unfilled.append(f"{plane.name}: {best:.3f}")
        self.assertEqual(unfilled, [])
        self.assertLessEqual(waived, 6, "only the two sets of crossed vanes")
        self.assertEqual(flat, 8, "the bare planes: the sleeve's two end walls and the six vanes")

    # --- the detail checklist -------------------------------------------------------------------------------------------
    def test_the_parts_are_the_references(self) -> None:
        """The detail checklist's sizes and places (docs/assets-civilian.md, "Panama: the rebuild")."""
        meshes = self.by_name()
        expected = {  # piece: (x from, x to), (y from, y to), (z from, z to)
            "bow_spine": ((-12.74, -5.97), (-4.01, 3.77), (0.0, 28.66)),
            "fore_body": ((-13.39, 12.24), (-5.45, 5.21), (11.42, 88.36)),
            "fore_box": ((-13.23, -8.26), (3.91, 8.10), (27.25, 37.44)),
            "lower_tube": ((-12.96, -10.52), (-8.15, -5.71), (29.06, 65.04)),
            "hold_fore": ((-13.84, 13.02), (-9.0, 8.77), (29.22, 66.2)),
            "hold_aft": ((-13.84, 13.02), (-9.0, 8.77), (66.2, 104.09)),
            "port_plate": ((-15.15, -12.82), (-5.23, 4.99), (88.9, 104.52)),
            "deck_aft": ((-7.5, 11.08), (-7.32, 7.09), (88.86, 105.18)),
            "core": ((-2.83, 2.72), (-2.89, 2.66), (90.07, 114.4)),
            "engine_l": ((-10.93, -4.75), (-3.21, 2.97), (97.66, 121.6)),
            "engine_r": ((4.59, 10.77), (-3.21, 2.97), (97.66, 121.6)),
            "dome_up": ((-5.26, 3.75), (2.19, 6.33), (105.15, 114.64)),
            "dome_down": ((-5.26, 3.75), (-6.57, -2.43), (105.15, 114.64)),
            "disc_tank": ((-14.56, -10.33), (-4.71, 4.39), (100.9, 114.55)),
            "drums": ((-11.31, -5.96), (-6.34, 6.10), (100.58, 110.17)),
        }
        self.assertEqual(set(meshes) - {"kit_fore", "kit_aft", "aerials_fore", "aerials_aft"}, set(expected))
        for name in ("aerials_fore", "aerials_aft"):
            posts = next(p for p in self.pieces if p.name == name)
            self.assertEqual((len(posts.part.collision), meshes[name].vertices.shape[0] > 0), (0, True), f"{name}: drawn, no hit volume")
        for name, spans in expected.items():
            lo, hi = meshes[name].vertices.min(axis=0), meshes[name].vertices.max(axis=0)
            for axis, span in enumerate(spans):
                np.testing.assert_allclose((lo[axis], hi[axis]), span, atol=0.05, err_msg=f"{name} along {'xyz'[axis]}")
        count = lambda name: sum(e["name"] == name for e, _ in pp.shells())  # noqa: E731
        self.assertEqual({n: count(n) for n in ("port_panel", "rail", "rail_end", "tank_strut", "drum_post")},
                         {"port_panel": 4, "rail": 8, "rail_end": 8, "tank_strut": 2, "drum_post": 2})  # fmt: skip

    def test_the_corner_posts_carry_the_red_lamps(self) -> None:
        """Three thin posts at each end of the hold (two on the port edge tubes, one on the starboard edge), a lamp at each tip."""
        tips = pp.post_tips()
        self.assertEqual(len(tips), 6)
        for (tip, way), z in zip(tips, (43.48,) * 3 + (100.45,) * 3, strict=True):
            self.assertAlmostEqual(float(tip[2]), z, delta=0.1)
            self.assertAlmostEqual(float(np.linalg.norm(way)), 1.0, places=6)
            self.assertGreater(float(np.hypot(tip[0], tip[1] - pp.AXIS_Y)), 15.0, "out at the hull's edge")

    def test_the_accent_liveries_follow_the_asimov_s(self) -> None:
        """The band's colours as the Asimov's liveries (Q86, Q130): the show's red first, the atlas painted in it."""
        tint = panama_band_tint()
        self.assertEqual(tint["liveries"], [livery.key for livery in PANAMA_LIVERIES])
        self.assertEqual(tint["liveries"][0], "red")
        self.assertEqual(tint["base"], tint["colours"][0])
        self.assertEqual(len({tuple(c) for c in tint["colours"]}), len(PANAMA_LIVERIES), "each a colour of its own")

    def test_the_hardpoints_sit_on_the_measured_skin(self) -> None:
        """The plumes in the bells' throats, the pilot's eye inside the bow spine's nose."""
        for name, x in zip(("engine_l", "engine_r"), pp.ENGINE_X, strict=True):
            lo, hi = pp.nozzle(name)
            main = next(p for p in self.pieces if p.name == name).part.anchor("main").position
            self.assertTrue(lo[0] < main[0] < hi[0] and lo[1] < main[1] < hi[1], f"{name}: the plume comes out of the bell")
            self.assertAlmostEqual(float(main[0]), x, places=6)
        lo, hi = (np.array(v) for v in (pp.entry_named("spine")[0]["box"][:3], pp.entry_named("spine")[0]["box"][3:]))
        self.assertTrue(np.all(np.array(pp.EYE) > lo) and np.all(np.array(pp.EYE) < hi), "the eye is inside the spine's box")

    # --- the thinned mesh -----------------------------------------------------------------------------------------------
    def test_the_mesh_is_thinned_and_the_mass_is_the_whole_tables(self) -> None:
        """T94: the mesh leaves out the corners and planes the rest stands in for (within a centimetre, the recipe's) and draws
        each flat side in as few triangles as its rim asks for; the mass and the hit volumes come from the whole table."""
        self.assertLessEqual(pp.LEAN_TOL_M, 0.01)
        count = lambda pieces: sum(pp.drawn(p.part.mesh).face_count for p in cv.with_twins(pieces))  # noqa: E731
        thin, whole = count(self.pieces), count(self.whole)
        self.assertLessEqual(thin, CLASS_BUDGETS["cruiser"].triangles)
        self.assertLess(thin, DRAWN_SHARE * whole)
        masses = lambda pieces: {p.part.name: p.part.mass_kg for p in pieces}  # noqa: E731
        self.assertEqual(masses(self.pieces), masses(self.whole))
        self.assertAlmostEqual(sum(p.part.mass_kg for p in self.pieces), pp.HULL_MASS_KG, delta=2.0)
        boxes = lambda pieces: [(c.name, c.center.tolist(), c.size.tolist() if c.size is not None else c.radius) for p in pieces for c in p.part.collision]  # noqa: E731
        self.assertEqual(boxes(self.pieces), boxes(self.whole))
        self.assertLessEqual(sum(len(p.part.collision) for p in self.pieces), 110)

    def test_thinning_keeps_a_shell_s_volume(self) -> None:
        """A thinned shell, its flat sides redrawn, is still closed and holds what the table's does."""
        volume = lambda t: float(np.einsum("ij,ij->i", t[:, 0], np.cross(t[:, 1], t[:, 2])).sum()) / 6.0  # noqa: E731
        open_area = lambda t: 0.5 * np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0]).sum(axis=0)  # nothing for a closed skin  # noqa: E731
        for entry, shell in pp.shells():
            if entry["name"] in ("hold", "fore_body", "spine", "core", "lower_tube", "port_plate", "engine_l", "tank_up"):
                thin, whole = volume(pp.skin(entry, shell)), volume(pp.skin(entry, shell, full=True))
                self.assertAlmostEqual(thin / whole, 1.0, delta=0.01, msg=entry["name"])
                np.testing.assert_allclose(open_area(pp.skin(entry, shell)), open_area(pp.skin(entry, shell, full=True)), atol=0.05,
                                           err_msg=f"{entry['name']}: thinning opens no hole")  # fmt: skip

    def test_the_hull_is_one_piece_with_no_flicker_or_bleed(self) -> None:
        """The recipe's final gates (docs/howto-capital-ship.md, section 10) on the drawn pieces: nothing stands off the hull, no
        two faces z-fight, no texel bleeds across a fold. A civilian craft has no authored LOD1 or far mesh (Godot thins it at
        import, then draws a dot), so LOD0 is the only level to scan."""
        from tools.refview import hull_gates

        drawn = [(p.name, pp.drawn(p.part.mesh)) for p in self.pieces]
        self.assertEqual(hull_gates.one_hull([m.vertices[m.faces] for _, m in drawn]), [])
        self.assertEqual(hull_gates.flicker_scan({"LOD0": drawn})["LOD0"], [])
        self.assertEqual(hull_gates.bleed_scan(drawn), [])

    def test_no_panel_is_seen_through_from_behind(self) -> None:
        """Every overhang has its underside: whichever way the eye looks, the nearest face of the drawn hull is turned to it."""
        from tools.refview import hull_gates

        meshes = [pp.drawn(p.part.mesh) for p in cv.with_twins(self.pieces)]
        self.assertEqual([str(place) for place in hull_gates.see_through(m.vertices[m.faces] for m in meshes)], [])


if __name__ == "__main__":
    unittest.main()
