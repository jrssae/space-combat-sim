"""``skylark_transport``, the Skylark transport, rebuilt to the recipe (M10-T97, Q123, Q130): the measured table, the 90 % rule's
silhouettes, a cut through every part, the per-piece fill, the detail checklist's sizes and places, the thinned mesh and the final
gates. The craft's files, paint, drive and hardpoints are checked in test_skylark_transport.py.

The checks against the reference are skipped where its model (references/, gitignored) is not in the checkout.
"""

from __future__ import annotations

import dataclasses
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import skylark_transport as sky
from tools.procgen.core import civilian as cv
from tools.procgen.core.budgets import CLASS_BUDGETS
from tools.procgen.core.geometry import Mesh
from tools.procgen.parts import skylark as sp

REPO = Path(__file__).resolve().parents[3]
REFERENCE_STL = REPO / "references" / sky.SKYLARK_REFERENCE  # gitignored, on the maintainer's machine
LENGTH_M = 60.0
THINNING_COSTS = 0.07  # the thinned mesh's score against the whole table's (the nacelles' bells lose the most, 0.934 against 1.000)
DRAWN_SHARE = 0.75  # the drawn mesh against the whole table's (hidden faces left out, flat sides refilled)
PIECES = 332  # the reference's shells of 0.3 m or more
PIECES_FILLED = 296  # as built
# The reference is mirrored only to within 0.12 m: a port copy (and a few small parts on the centre plane, 3 cm off it) cannot
# fill better than the reference's own starboard twin turned over does. A shell under the bar is waived when the build fills
# it as well as that mirror image, to this much (docs/assets-civilian.md, "Skylark: the rebuild").
MIRROR_SLACK = 0.04
WAIVED_MAX = 36  # as built: every shell the build does not fill is one of these


class SkylarkRecipeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.pieces = sp.assemble(sky.STYLE)
        cls.whole = sp.assemble(sky.STYLE, full=True)
        cls.table = sp.measured()
        cls._reference = None

    # --- helpers --------------------------------------------------------------------------------------------------------
    @classmethod
    def reference(cls) -> tuple[np.ndarray, np.ndarray]:
        """The reference's triangles in the ship's frame and the same with each shell's gaps filled."""
        if cls._reference is None:
            from tools.refview import ea_shuttle_measure as measure
            from tools.refview import refview

            raw, _ = refview.read_stl(REFERENCE_STL)
            model = refview.to_ship_frame(raw, refview.file_rotation(*sky.SKYLARK_REFERENCE_MAPPING), LENGTH_M)[0]
            labels = refview.shells(model)
            cls._reference = (model, np.concatenate([measure.closed(model[labels == i]) for i in np.unique(labels)]))
        return cls._reference

    @staticmethod
    def triangles(pieces) -> np.ndarray:
        hull = Mesh.concatenate(p.part.mesh for p in cv.with_twins(pieces))
        return hull.vertices[hull.faces]

    def by_name(self) -> dict[str, Mesh]:
        return {p.part.name: sp.drawn(p.part.mesh) for p in self.pieces}  # as drawn

    # --- the table ------------------------------------------------------------------------------------------------------
    def test_the_table_holds_slabs_not_a_mesh(self) -> None:
        """The reference as stacks of slabs, each a section's corners where it starts and where it ends: no triangle of it."""
        t = self.table
        self.assertEqual((t["source"], t["length_m"], tuple(t["mapping"])), (REFERENCE_STL.name, LENGTH_M, sky.SKYLARK_REFERENCE_MAPPING))
        self.assertEqual(set(t), {"_licence", "source", "mapping", "length_m", "min_piece_m", "shells"})
        self.assertTrue(t["_licence"].startswith("CC BY-NC-SA 4.0"), "the table keeps the reference's licence (Q118)")
        sides = {k: sum(s["side"] == k for s in t["shells"]) for k in "cra"}
        self.assertEqual(sides, {"c": 29, "r": 123, "a": 22}, "centre shells, one of each mirrored pair, the lone ones")
        for shell in t["shells"]:
            self.assertEqual(set(shell) - {"frame"}, {"name", "side", "axis", "box", "slabs"})
            if "frame" in shell:
                frame = np.array(shell["frame"])
                np.testing.assert_allclose(frame @ frame.T, np.eye(3), atol=1e-6, err_msg="a measured frame is a true rotation")
            self.assertTrue(shell["slabs"], "a shell with nothing to read is left out")
            for t0, t1, outlines in shell["slabs"]:
                self.assertLessEqual(t0, t1)
                self.assertTrue(all(len(corner) == 4 for outline in outlines for corner in outline))
        named = {s["name"] for s in t["shells"]} - {""}
        self.assertEqual(named, {"capsule", "nose_face", "belly_fin", "dumbbell", "bridge", "tank", "spine_plate", "collar", "front_bar",
                                 "body", "pod", "nacelle", "intake", "dorsal_fin", "drum", "claw_out", "aft_block", "corner_fin", "claw_in",
                                 "cone"})  # fmt: skip

    def test_centre_shells_are_measured_on_their_starboard_half(self) -> None:
        """A shell astride the centre plane is built as its starboard half and that half's mirror image."""
        for entry, shell in sp.shells():
            if entry["side"] == "c":
                self.assertGreater(float(shell.bounds()[0][0]), -0.02, entry["name"] or str(entry["box"]))
        body = self.by_name()["body"].vertices
        right = {tuple(v) for v in np.round(body[body[:, 0] > 1e-6], 5).tolist()}
        left = {tuple(v) for v in np.round(body[body[:, 0] < -1e-6] * sp.MIRROR, 5).tolist()}
        self.assertEqual(right, left)

    # --- the shape against the reference --------------------------------------------------------------------------------
    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_the_silhouettes_score_ninety_percent_against_the_model(self) -> None:
        from tools.refview import compare

        model, _ = self.reference()
        result = compare.compare_shapes(model, self.triangles(self.pieces), LENGTH_M)
        self.assertEqual(compare.judge({n: v.iou for n, v in result.views.items()}, result.ratios), [])
        for view, score in result.views.items():
            self.assertGreater(score.iou, 0.98, view)

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_every_part_s_sections_score_ninety_percent_against_the_model(self) -> None:
        """A cut through every part seen up close, each 0.90 or better (read CLOSED or by OUTLINE where the plane says so); and
        the thinned mesh scores what the whole table does, less the thinning's cost."""
        from tools.refview.sections import PASS_IOU, SectionPlane, section_score

        model, closed = self.reference()
        build, whole = self.triangles(self.pieces), self.triangles(self.whole)
        self.assertEqual({part for part, *_ in sky.SKYLARK_SECTION_PLANES},
                         {"nose", "capsule", "bridge", "belly_fin", "dumbbell", "tank", "spine_vanes", "spine_plate", "collar", "front_bar",
                          "body", "intake", "nacelle", "bell", "pods", "dorsal_fin", "aft_blocks", "pylons", "claw_in", "cone", "claw_out",
                          "profile", "plan"}, "a cut through every part")  # fmt: skip
        failures = []
        for part, axis, value, window, pixel, flags in sky.SKYLARK_SECTION_PLANES:
            plane = SectionPlane(part, axis, value, window, outline=sky.OUTLINE in flags)
            against = closed if sky.CLOSED in flags else model
            score, full = section_score(against, build, plane, pixel).iou, section_score(against, whole, plane, pixel).iou
            if score < PASS_IOU or score < full - THINNING_COSTS:
                failures.append(f"{part} at {'xyz'[axis]} {value:.2f}: {score:.3f} (the whole table {full:.3f})")
        self.assertEqual(failures, [])

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_every_piece_of_the_model_is_filled_or_as_good_as_its_mirror(self) -> None:
        """T97's per-piece check: each shell's cut read as it is, against the reference with its gaps filled and by its outline;
        the best counts. A shell under the bar is waived only where the reference's own mirror image fills it no better."""
        from tools.refview.piece_fill import shell_planes
        from tools.refview.sections import PASS_IOU, section_score

        model, closed = self.reference()
        build = self.triangles(self.pieces)
        turned, turned_closed = ((t * sp.MIRROR)[:, ::-1] for t in (model, closed))

        def best(mesh: np.ndarray, filled: np.ndarray, plane, pixel: float) -> float:
            return max(section_score(model, mesh, plane, pixel).iou, section_score(closed, mesh, plane, pixel).iou,
                       section_score(closed, filled, dataclasses.replace(plane, outline=True), pixel).iou)  # fmt: skip

        planes = shell_planes(model)
        self.assertEqual(len(planes), PIECES)
        filled, waived, unexplained = 0, 0, []
        for plane, pixel in planes:
            score = best(build, build, plane, pixel)
            if score >= PASS_IOU:
                filled += 1
                continue
            mirror = best(turned, turned_closed, plane, pixel)
            if score >= mirror - MIRROR_SLACK:
                waived += 1
            else:
                unexplained.append(f"{plane.name}: {score:.3f} (its mirror image {mirror:.3f})")
        self.assertEqual(unexplained, [])
        self.assertGreaterEqual(filled, PIECES_FILLED)
        self.assertLessEqual(waived, WAIVED_MAX)

    # --- the detail checklist -------------------------------------------------------------------------------------------
    def test_the_parts_are_the_references(self) -> None:
        """The detail checklist's sizes and places, typed in from the reference's shells (docs/assets-civilian.md, "Skylark: the
        rebuild")."""
        meshes = self.by_name()
        expected = {  # piece: (x from, x to), (y from, y to), (z from, z to)
            "capsule": ((-3.70, 3.76), (-4.18, 3.28), (1.72, 29.77)),
            "bridge_a": ((-1.60, 1.64), (3.37, 4.29), (10.44, 16.66)),
            "belly_fin_r": ((2.52, 7.57), (-5.13, -2.65), (6.32, 12.52)),
            "tank_r": ((3.32, 7.57), (-2.58, 1.67), (19.39, 34.71)),
            "collar": ((-3.15, 3.15), (-3.62, 2.72), (29.22, 35.33)),
            "body": ((-11.96, 11.96), (-4.03, 3.12), (32.07, 54.55)),
            "intake_r": ((10.86, 15.19), (-2.42, 1.90), (35.64, 39.10)),
            "nacelle_r": ((10.14, 16.48), (-3.96, 2.91), (39.10, 55.48)),
            "pods_r": ((15.32, 16.77), (-4.31, 3.17), (41.06, 42.71)),
            "dorsal_fin": ((-1.21, 1.21), (1.48, 5.13), (41.65, 54.50)),
            "engine": ((-2.37, 2.37), (-2.83, 1.84), (42.83, 59.20)),
            "claw_out_r": ((16.65, 20.10), (-2.34, 1.46), (49.59, 60.00)),
            "claw_in_r": ((8.10, 10.01), (-1.58, 0.73), (51.15, 57.57)),
        }
        for name, spans in expected.items():
            lo, hi = meshes[name].vertices.min(axis=0), meshes[name].vertices.max(axis=0)
            for axis, span in enumerate(spans):
                np.testing.assert_allclose((lo[axis], hi[axis]), span, atol=0.05, err_msg=f"{name} along {'xyz'[axis]}")
        self.assertEqual({n for n in meshes if n.endswith(("_a", "_port"))}, {"nose_a", "bridge_a", "spine_vanes_a"}, "the lone pieces")
        count = lambda name: sum(e["name"] == name for e, _ in sp.shells())  # noqa: E731
        self.assertEqual({n: count(n) for n in ("pod", "nose_face", "aft_block")}, {"pod": 2, "nose_face": 2, "aft_block": 1})

    def test_the_hardpoints_sit_on_the_measured_skin(self) -> None:
        """The plumes on the nacelles' axes, at the bells' exits and the intakes' mouths; the pilot's eye inside the bridge."""
        nacelle = next(p for p in self.pieces if p.name == "nacelle_r").part
        main, retro = nacelle.anchor("main").position, nacelle.anchor("retro").position
        np.testing.assert_allclose(main[:2], sp.NACELLE_AXIS, atol=1e-6)
        self.assertAlmostEqual(float(main[2]), sp.NACELLE_EXIT_Z, places=6)
        self.assertAlmostEqual(float(retro[2]), sp.NACELLE_FRONT_Z, places=6)
        lo, hi = (np.array(v) for v in (sp.entry_named("bridge")[0]["box"][:3], sp.entry_named("bridge")[0]["box"][3:]))
        self.assertTrue(np.all(np.array(sp.EYE) > lo) and np.all(np.array(sp.EYE) < hi), "the eye is inside the bridge's box")

    # --- the thinned mesh -----------------------------------------------------------------------------------------------
    def test_the_mesh_is_thinned_and_the_mass_is_the_whole_tables(self) -> None:
        """T94: the mesh leaves out the corners and planes the rest stands in for (within 3 cm, the crew shuttle's; the round tanks
        finer, the nacelles and intakes up to 8 cm where their sections allow) and draws each flat side in as few triangles as its rim
        asks for; the mass and the hit volumes come from the whole table."""
        self.assertLessEqual(sp.LEAN_TOL_M, 0.03)
        self.assertLessEqual(max(sp.LEAN_BY_NAME.values()), 0.08)
        self.assertLessEqual(sp.NEEDLE_M, sp.LEAN_TOL_M)
        count = lambda pieces: sum(sp.drawn(p.part.mesh).face_count for p in cv.with_twins(pieces))  # noqa: E731
        thin, whole = count(self.pieces), count(self.whole)
        self.assertLessEqual(thin, CLASS_BUDGETS["small_craft"].triangles)
        self.assertLess(thin, DRAWN_SHARE * whole)
        masses = lambda pieces: {p.part.name: p.part.mass_kg for p in pieces}  # noqa: E731
        self.assertEqual(masses(self.pieces), masses(self.whole))
        total = sum(p.part.mass_kg * (2.0 if p.side == cv.RIGHT else 1.0) for p in self.pieces)
        self.assertAlmostEqual(total, sp.HULL_MASS_KG, delta=2.0)
        boxes = lambda pieces: [(c.name, c.center.tolist(), c.size.tolist() if c.size is not None else c.radius) for p in pieces for c in p.part.collision]  # noqa: E731
        self.assertEqual(boxes(self.pieces), boxes(self.whole))
        self.assertLessEqual(sum(len(p.part.collision) for p in self.pieces), 120)

    def test_thinning_keeps_a_shell_s_volume(self) -> None:
        """A thinned shell, its flat sides redrawn, is still closed and holds what the table's does."""
        volume = lambda t: float(np.einsum("ij,ij->i", t[:, 0], np.cross(t[:, 1], t[:, 2])).sum()) / 6.0  # noqa: E731
        open_area = lambda t: 0.5 * np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0]).sum(axis=0)  # nothing for a closed skin  # noqa: E731
        for entry, shell in sp.shells():
            if entry["name"] in ("capsule", "body", "nacelle", "tank", "dumbbell", "collar", "cone", "claw_out"):  # solid: the fin is hollow
                thin, whole = sp.skin(entry, shell), sp.skin(entry, shell, full=True)
                self.assertAlmostEqual(volume(thin) / volume(whole), 1.0, delta=0.01, msg=entry["name"])
                np.testing.assert_allclose(open_area(thin), open_area(whole), atol=0.05, err_msg=f"{entry['name']}: thinning opens no hole")

    def test_the_hull_is_one_piece_with_no_flicker_or_bleed(self) -> None:
        """The recipe's final gates (docs/howto-capital-ship.md, section 10) on the drawn pieces: nothing stands off the hull, no
        two faces z-fight, no texel bleeds across a fold. A civilian craft has no authored LOD1 or far mesh (Godot thins it at
        import, then draws a dot), so LOD0 is the only level to scan."""
        from tools.refview import hull_gates

        drawn = [(p.name, sp.drawn(p.part.mesh)) for p in self.pieces]
        self.assertEqual(hull_gates.one_hull([m.vertices[m.faces] for _, m in drawn]), [])
        self.assertEqual(hull_gates.flicker_scan({"LOD0": drawn})["LOD0"], [])
        self.assertEqual(hull_gates.bleed_scan(drawn), [])

    def test_no_panel_is_seen_through_from_behind(self) -> None:
        """Every overhang has its underside: whichever way the eye looks, the nearest face of the drawn hull is turned to it."""
        from tools.refview import hull_gates

        meshes = [sp.drawn(p.part.mesh) for p in cv.with_twins(self.pieces)]
        self.assertEqual([str(place) for place in hull_gates.see_through(m.vertices[m.faces] for m in meshes)], [])


if __name__ == "__main__":
    unittest.main()
