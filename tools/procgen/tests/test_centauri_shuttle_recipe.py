"""``centauri_shuttle`` rebuilt to the fighter recipe (M10-T97): the measured table, the 90 % rule's silhouettes, a cut through
every part, the per-piece fill, the detail checklist's counts and sizes, the thinned mesh, and the wings folded clear of the
hull. The craft's files, paint, drive and hardpoints are checked in test_centauri_minbari_craft.py.

The checks against the reference are skipped where its model (references/, gitignored) is not in the checkout.
"""

from __future__ import annotations

import dataclasses
import json
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import centauri_shuttle as cs
from tools.procgen.core import civilian as cv
from tools.procgen.core.budgets import CLASS_BUDGETS
from tools.procgen.core.geometry import Mesh
from tools.procgen.core.textured_mesh import TexturedPart, phase_steps
from tools.procgen.parts import centauri_shuttle as cp
from tools.procgen.tests.test_ea_craft_bay_clearance import hull2d

REPO = Path(__file__).resolve().parents[3]
REFERENCE_STL = REPO / "references" / "Centauri_Shuttle.stl"  # gitignored, on the maintainer's machine
FOLD_DEG = float(json.loads((REPO / "data" / "ships" / "wing_folds.json").read_text(encoding="utf-8"))["centauri_shuttle"]["fold_deg"])
# One cut scores under the bar, for a reason of the reference's own (docs/assets-civilian.md, "Centauri shuttle: the rebuild"):
# the middle nozzle's collar shares its window with two stern thrusters, whose 0.05 m fins and hollow tubes the build draws as
# three-cornered blades and solid tubes, and its own fins stand 0.08 m tall. The whole table scores 0.895 there.
WAIVED_PLANES = {("collar", 2, 32.7): 0.85}
THINNING_COSTS = 0.03  # the thinned mesh's score against the whole table's (the radiators' 0.1 m slats lose the most, 0.028)
PIECES = 274  # the reference's shells of 0.3 m or more
PIECES_FILLED = 169


def piece_waiver(name: str) -> str | None:
    """Why a reference shell that is not filled to 0.90 is let through: its kind, from its place and size in its name
    (``shell at (x, y, z), a x b x c m``); none for a shell that has no such reason."""
    at, size = name.removeprefix("shell at (").split("), ")
    x, y, z = (float(v) for v in at.split(", "))
    a, b, c = sorted(float(v) for v in size.removesuffix(" m").split(" x "))
    if z > 32.0 and c <= 0.35 and b <= 0.15:
        return "a stern thruster's fin, 0.05 m thick: built as a three-cornered blade"
    if z > 32.0 and (np.allclose((a, b, c), (0.5, 0.5, 0.8), atol=0.06) or np.allclose((a, b, c), (0.2, 0.2, 0.3), atol=0.06)):
        return "a stern thruster's tube or the stud beside it: hollow in the reference, 0.02 m walls, solid in the build"
    if 13.3 < z < 14.1 and 1.9 < abs(x) < 5.4 and y > -1.9:
        return "the frame at a blister's front: five open sheets with 0.1 m slots, built as one solid frame"
    if 11.3 < z < 13.1 and c > 1.5 and b < 0.25:
        return "a rod ahead of a blister: built, but scored inside the blister's open sheet, which the reference leaves unfilled"
    if z > 32.9 and a <= 0.11 and c > 1.2:
        return "a nozzle's throat ring: a single sheet in the reference, a 0.04 m ring in the build"
    if abs(x) > 25.0:
        return "a wing's tip pod, 0.3 x 0.5 m and lying aslant with the wing: its loft is read across at six points, which rounds its upper and lower shoulders off by 0.05 m (0.78; the whole table 0.81)"
    return None


# Shells within four points of the bar, each a bar or a stud a few pixels thick in its own window.
NEAR_MISSES = {
    "shell at (+0.0, -0.5, 7.0), 3.0 x 0.1 x 0.1 m": "the canopy's fore bar, 0.1 m thick",
    "shell at (+0.0, +0.1, 7.9), 3.0 x 0.1 x 0.1 m": "the canopy's aft bar, 0.1 m thick",
    "shell at (+1.8, -2.3, 1.5), 0.4 x 0.2 x 0.6 m": "a stud beside a retro housing",
    "shell at (-1.8, -2.3, 1.5), 0.4 x 0.2 x 0.6 m": "a stud beside a retro housing",
    "shell at (+1.4, +0.1, 16.6), 0.2 x 0.2 x 0.6 m": "a post on a spine rail",
    "shell at (-1.4, +0.1, 16.6), 0.2 x 0.2 x 0.6 m": "a post on a spine rail",
    "shell at (-0.0, -4.7, 19.9), 0.9 x 0.2 x 1.0 m": "the belly's dome plate, 0.2 m deep",
    "shell at (+3.7, -2.3, 33.1), 3.4 x 4.2 x 1.9 m": "a main nozzle's collar: its fins stand 0.08 m tall",
    "shell at (-3.7, -2.3, 33.1), 3.4 x 4.2 x 1.9 m": "a main nozzle's collar: its fins stand 0.08 m tall",
}
NEAR_MISS_FLOOR = 0.86


def surface_points(mesh: Mesh, spacing: float = 0.25) -> np.ndarray:
    """Points over a mesh's faces: its corners and, on a face larger than ``spacing``, a grid inside it."""
    tris = mesh.vertices[mesh.faces]
    out = [tris.reshape(-1, 3)]
    for t in tris:
        n = int(np.ceil(max(np.linalg.norm(t[1] - t[0]), np.linalg.norm(t[2] - t[0])) / spacing))
        if n > 1:
            u, v = np.meshgrid(np.arange(n + 1) / n, np.arange(n + 1) / n)
            keep = u + v <= 1.0
            out.append(t[0] + u[keep][:, None] * (t[1] - t[0]) + v[keep][:, None] * (t[2] - t[0]))
    return np.concatenate(out)


def depth_inside(points: np.ndarray, polygon: np.ndarray) -> np.ndarray:
    """How far inside a convex polygon (counter-clockwise) each point lies; negative outside."""
    edges = np.roll(polygon, -1, axis=0) - polygon
    normals = np.stack([-edges[:, 1], edges[:, 0]], axis=1) / np.linalg.norm(edges, axis=1)[:, None]
    return ((points[:, None, :] - polygon[None]) * normals[None]).sum(axis=2).min(axis=1)


class CentauriShuttleRecipeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.style = cs.CRAFT.look.style
        cls.pieces = cp.assemble(cls.style)
        cls.whole = cp.assemble(cls.style, full=True)
        cls.table = cp.measured()
        cls._reference = None

    # --- helpers --------------------------------------------------------------------------------------------------------
    @classmethod
    def reference(cls) -> tuple[np.ndarray, np.ndarray]:
        """The reference's triangles in the ship's frame, and each one's shell."""
        if cls._reference is None:
            from tools.refview import refview

            raw, _ = refview.read_stl(REFERENCE_STL)
            model = refview.to_ship_frame(raw, refview.file_rotation(*cs.REFERENCE_MAPPING), cs.REFERENCE_LENGTH_M)[0]
            cls._reference = (model, refview.shells(model))
        return cls._reference

    @staticmethod
    def triangles(pieces) -> np.ndarray:
        hull = Mesh.concatenate(p.part.mesh for p in cv.with_twins(pieces))
        return hull.vertices[hull.faces]

    def by_name(self) -> dict[str, Mesh]:
        return {p.part.name: p.part.mesh for p in self.pieces}

    # --- the table ------------------------------------------------------------------------------------------------------
    def test_the_table_holds_numbers_not_a_mesh(self) -> None:
        """The reference as sections, lofts, bodies of revolution and counts: no triangle of it is copied."""
        t = self.table
        self.assertEqual((t["source"], t["length_m"], tuple(t["mapping"])), (REFERENCE_STL.name, cs.REFERENCE_LENGTH_M, cs.REFERENCE_MAPPING))
        self.assertEqual(set(t), {"_licence", "source", "mapping", "length_m", "body", "recess", "lofts", "nozzles", "thrusters", "skin", "pieces"})
        self.assertTrue(t["_licence"].startswith("CC BY-NC-SA 4.0"), "the table keeps the reference's licence (Q118)")
        self.assertEqual(set(t["lofts"]), {"spine", "column", "keel", "wing", "blister", "strap"})
        for name, loft in t["lofts"].items():
            self.assertGreaterEqual(len(loft["stations"]), 3, name)
            self.assertLess(loft["span"][0], loft["span"][1], name)
        self.assertGreaterEqual(len(t["body"]["stations"]), 40, "the hull's sections")
        self.assertEqual(len(t["pieces"]), 94, "every other shell of 0.3 m or more, starboard and centre")
        self.assertNotIn("triangles", t)

    def test_the_table_counts_the_engines_parts(self) -> None:
        """Three nozzles a side, largest inboard: each a bell, a dished throat ring, 24 teeth in its mouth, a collar of three
        housings with eleven fins each and two pipes; four small thrusters a side, eight fins round each."""
        nozzles = self.table["nozzles"]
        self.assertEqual([n["axis"] for n in nozzles], [[3.29, -2.28], [6.81, -2.28], [9.44, -2.28]])
        exits = [n["bell"]["outer"][-1][1] for n in nozzles]
        np.testing.assert_allclose(exits, [1.91, 1.29, 0.89], atol=0.02)
        self.assertEqual([n["bell"]["z"][1] for n in nozzles], sorted((n["bell"]["z"][1] for n in nozzles), reverse=True), "the inboard bell is the longest")
        for n in nozzles:
            self.assertEqual((len(n["housings"]), [h["fins"] for h in n["housings"]], len(n["pipes"]), n["teeth"]["count"]), (3, [11, 11, 11], 2, 24))
            self.assertLess(n["teeth"]["size"], 0.3, "the teeth are under the checklist's bar")
            self.assertLess(n["plate"]["hole"], n["plate"]["radius"])
        self.assertEqual([len(t["fins_deg"]) for t in self.table["thrusters"]], [8, 8, 8, 8])

    # --- the shape against the reference --------------------------------------------------------------------------------
    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_the_silhouettes_score_ninety_percent_against_the_model(self) -> None:
        from tools.refview import compare

        model, _ = self.reference()
        result = compare.compare_shapes(model, self.triangles(self.pieces), cs.REFERENCE_LENGTH_M)
        self.assertEqual(compare.judge({n: v.iou for n, v in result.views.items()}, result.ratios), [])
        for view, score in result.views.items():
            self.assertGreater(score.iou, 0.99, view)

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_every_part_s_sections_score_ninety_percent_against_the_model(self) -> None:
        """A cut through every part seen up close, each 0.90 or better but the one waived; and the thinned mesh scores what
        the whole table does, less the thinning's cost."""
        from tools.refview.sections import PASS_IOU, SectionPlane, section_score

        model, labels = self.reference()
        wingless = cs.without_wings(model, labels)
        build, whole = self.triangles(self.pieces), self.triangles(self.whole)
        self.assertEqual({part for part, *_ in cs.SECTION_PLANES},
                         {"fuselage", "spine", "nose_fin", "blister", "deck_fins", "stern_recess", "radiators", "stern_column", "keel", "nozzle",
                          "collar", "stern_thrusters", "wing", "wing_tip"}, "a cut through every part")  # fmt: skip
        self.assertEqual(len(cs.SECTION_PLANES), 64)
        failures = []
        for part, axis, value, window, pixel, flags in cs.SECTION_PLANES:
            plane = SectionPlane(part, axis, value, window, turn_deg=90.0 if cs.TURNED in flags else 0.0, outline=cs.OUTLINE in flags)
            against = wingless if cs.NO_WINGS in flags else model
            score, full = section_score(against, build, plane, pixel).iou, section_score(against, whole, plane, pixel).iou
            if score < WAIVED_PLANES.get((part, axis, value), PASS_IOU) or score < full - THINNING_COSTS:
                failures.append(f"{part} at {'xyz'[axis]} {value:.2f}: {score:.3f} (the whole table {full:.3f})")
        self.assertEqual(failures, [])

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_every_piece_of_the_model_is_filled_or_waived_by_kind(self) -> None:
        """T97's per-piece check. The reference is 420 shells, nearly all open (a skin with no floor, a sheet, a hollow tube),
        so each shell's cut is read three ways and its best counts: as it is, against the reference without its open wing
        skins, and by its outline. A shell under 0.90 must be of a kind named in ``piece_waiver`` or a named near miss."""
        from tools.refview.piece_fill import shell_planes
        from tools.refview.sections import PASS_IOU, section_score

        model, labels = self.reference()
        wingless = cs.without_wings(model, labels)
        build = self.triangles(self.pieces)
        planes = shell_planes(model)
        self.assertEqual(len(planes), PIECES)
        filled, unexplained = 0, []
        for plane, pixel in planes:
            best = max(section_score(model, build, plane, pixel).iou, section_score(wingless, build, plane, pixel).iou,
                       section_score(wingless, build, dataclasses.replace(plane, outline=True), pixel).iou)  # fmt: skip
            if best >= PASS_IOU:
                filled += 1
            elif plane.name in NEAR_MISSES:
                self.assertGreater(best, NEAR_MISS_FLOOR, plane.name)
            elif piece_waiver(plane.name) is None:
                unexplained.append(f"{plane.name}: {best:.3f}")
        self.assertEqual(unexplained, [])
        self.assertGreaterEqual(filled, PIECES_FILLED)

    # --- the detail checklist -------------------------------------------------------------------------------------------
    def test_the_parts_are_the_references(self) -> None:
        """The detail checklist's sizes, places and counts (docs/assets-civilian.md, "Centauri shuttle: the rebuild")."""
        meshes = self.by_name()

        def box(name: str) -> tuple[np.ndarray, np.ndarray]:
            return meshes[name].vertices.min(axis=0), meshes[name].vertices.max(axis=0)

        expected = {  # piece: (x from, x to), (y from, y to), (z from, z to)
            "body": ((-14.0, 14.0), (-5.97, 1.41), (0.0, 33.71)),
            "blister_r": ((1.95, 5.36), None, (11.85, 23.86)),
            "wing_r": ((14.0, 25.98), (-2.98, 6.75), (25.88, 36.0)),
            "engine_r": ((1.29, 10.41), None, (32.07, 35.53)),
            "canopy": ((-1.5, 1.5), None, (7.1, 7.9)),
        }
        for name, spans in expected.items():
            lo, hi = box(name)
            for axis, span in enumerate(spans):
                if span is not None:
                    np.testing.assert_allclose((lo[axis], hi[axis]), span, atol=0.12, err_msg=f"{name} along {'xyz'[axis]}")
        self.assertEqual({p.part.name for p in self.pieces},
                         {"body", "blister_r", "spine", "canopy", "column", "keel", "strake_r", "wing_r", "engine_r", "nose_fit", "nose_fit_r",
                          "spine_fit", "spine_fit_r", "deck_fit_r", "belly_fit", "fins_fit_r", "stern_fit", "stern_fit_r", "keel_fit_r"})  # fmt: skip
        fittings = cp.fittings()
        size = lambda f: np.asarray(f.box[3:]) - np.asarray(f.box[:3])  # noqa: E731
        # Five fins a side on the stern's deck, each a body, a rail along its crest and posts.
        fins = [f for f in fittings if f.region == "fins"]
        bodies = sorted(round(0.5 * (f.box[0] + f.box[3]), 1) for f in fins if size(f)[2] > 4.5)
        self.assertEqual(bodies, [2.4, 4.0, 5.5, 7.0, 8.6])
        self.assertEqual(len([f for f in fins if cp._is_rail(f)]), 5)
        # The radiator stacks either side of the stern's column: 28 slats a side.
        slats = [f for f in fittings if f.region == "stern" and np.allclose(size(f), (1.0, 0.07, 1.8), atol=0.12)]
        self.assertEqual(len(slats), 28)
        # The stern thrusters, four a side, 0.53 m across.
        tubes = [f for f in fittings if f.region == "stern" and np.allclose(size(f), (0.53, 0.53, 0.82), atol=0.06)]
        self.assertEqual(len(tubes), 4)
        # A pod on each wing's tip.
        (pod,) = [f for f in fittings if f.region == "tip"]
        np.testing.assert_allclose(0.5 * (np.asarray(pod.box[:3]) + np.asarray(pod.box[3:])), (25.63, 5.49, 35.39), atol=0.05)
        self.assertEqual({f.region for f in fittings}, {"nose", "spine", "deck", "belly", "fins", "stern", "keel", "tip"})

    def test_the_wings_are_as_thick_as_the_references(self) -> None:
        """Both skins, not a sheet: the wing's section at the fold and half way out."""
        for x, least in ((cp.JOINT_X, 0.6), (20.0, 0.3)):
            _, lower, upper = cp.wing_section(x)
            self.assertGreater(float((upper - lower).max()), least, f"the wing at x {x}")

    def test_the_canopy_is_dark_glass(self) -> None:
        """Three panes between the canopy's bars, near black and not the hull's violet."""
        canopy = self.by_name()["canopy"]
        (glass,) = canopy.materials
        self.assertEqual(glass.name, self.style.material("canopy_glass").name)
        self.assertLess(max(glass.albedo), 0.02)
        self.assertEqual(canopy.face_count, 48)
        lo, hi = canopy.vertices.min(axis=0), canopy.vertices.max(axis=0)
        self.assertTrue(7.0 < lo[2] < hi[2] < 8.0, "the panes lie between the canopy's two bars")
        self.assertTrue(0.1 < cp.EYE[2] - hi[2] < 0.5, "the pilot's eye in the cabin right behind them")
        self.assertGreater(hi[0] - lo[0], 2.5, "across the canopy's whole width")

    def test_six_nozzles_stand_in_the_stern_s_pocket_with_their_collars(self) -> None:
        """Each bell lathed from its measured profile, its throat glowing, its collar's housings finned."""
        engine = self.by_name()["engine_r"]
        names = {m.name for m in engine.materials}
        self.assertEqual(names, {self.style.material(r).name for r in ("hull_dark", "nozzle", "nozzle_throat")})
        for nozzle in self.table["nozzles"]:
            x, y = nozzle["axis"]
            r = np.hypot(engine.vertices[:, 0] - x, engine.vertices[:, 1] - y)
            lip = engine.vertices[(r < nozzle["bell"]["outer"][-1][1] * 1.02) & (np.abs(engine.vertices[:, 2] - nozzle["bell"]["z"][1]) < 1e-6)]
            self.assertGreaterEqual(len(lip), 2 * cp.BELL_SIDES, f"the bell at x {x}: a lip with an outside and an inside")
        self.assertEqual((cp.NOZZLE_X, cp.NOZZLE_Y), tuple(self.table["nozzles"][0]["axis"]), "the plumes come from the main nozzles")

    def test_the_lamps_show_on_both_faces_of_each_wing(self) -> None:
        """Q89: nine round lamps a side along the trailing edge. The wing is a metre thick, so each is a low lens on the upper
        face and another on the lower, and the row reads from above, below, ahead and abeam."""
        wing = self.by_name()["wing_r"]
        lamp = wing.material_index(self.style.material("running_light").name)
        points = wing.vertices[np.unique(wing.faces[wing.face_material == lamp])]
        spans = np.linspace(cp.JOINT_X + 1.2, cp.WING_SPANS[-1] - 1.0, cp.LIGHTS)
        self.assertEqual(cp.LIGHTS, 9)
        for x in spans:
            near = points[np.abs(points[:, 0] - x) < 2.0 * cp.LIGHT_R]
            z, lower, upper = cp.wing_section(float(x))
            self.assertGreater(float(z[-1] - near[:, 2].mean()), 0.0, "its middle ahead of the trailing edge")
            self.assertLess(float(z[-1] - near[:, 2].min()), 1.5, "and near it")
            faces = [cp.wing_section(float(q[0])) for q in near]  # the wing rises to its tip: each point against its own span
            over = np.array([q[1] - np.interp(q[2], c, top) for q, (c, _, top) in zip(near, faces, strict=True)])
            under = np.array([np.interp(q[2], c, low) - q[1] for q, (c, low, _) in zip(near, faces, strict=True)])
            for proud, face in ((over, "upper"), (under, "lower")):
                self.assertGreater(float(proud.max()), 0.05, f"the lamp at x {x:.1f} stands out of the {face} face")
                self.assertLess(float(proud.max()), 0.25, f"a low lens on the {face} face, not a ball of {cp.LIGHT_R} m (measured upright on a sloping face)")

    def test_the_skin_s_outlines_are_scribed_where_the_reference_has_them(self) -> None:
        """The checklist's belly and canopy detail: two six-sided hatches and a split panel a side, the nose's panel astride the
        centre, four nested frames under the keel, three dimples in each of the canopy's flanks; each drawn in the skin."""
        skin = self.table["skin"]
        self.assertEqual([len(h) for h in skin["hatches"]], [6, 6])
        for hatch in skin["hatches"]:
            size = np.ptp(np.asarray(hatch), axis=0)
            self.assertTrue(np.all((size > 1.5) & (size < 3.0)), "a hatch is 1.5 to 3 m")
        nose, aft = skin["panels"]
        self.assertEqual((nose["box"][0], nose["split"]), (0.0, None), "the nose's panel lies astride the centre plane")
        self.assertTrue(aft["box"][0] < aft["split"] < aft["box"][1], "the aft panel is split along its length")
        self.assertEqual((len(skin["keel_grid"]), len(skin["ovals"])), (4, 3))
        down, up, out = np.array([[0.0, -1.0, 0.0]]), np.array([[0.0, 1.0, 0.0]]), np.array([[1.0, 0.0, 0.0]])
        for x, z in (*skin["hatches"][0][:2], *skin["hatches"][1][:2], (aft["split"], 27.0), (nose["box"][1], 7.0)):
            for side in (1.0, -1.0):
                at = np.array([[side * x, -3.0, z]])
                self.assertGreater(float(cs.belly_cover(at, down)[0]), 0.5, f"a line at x {side * x:.2f}, z {z:.2f}")
                self.assertEqual(float(cs.belly_cover(at, up)[0]), 0.0, "not on the deck")
        self.assertEqual(float(cs.belly_cover(np.array([[3.0, -3.0, 19.0]]), down)[0]), 0.0, "the skin between the hatches is clear")
        for half, z0, z1 in skin["keel_grid"]:
            self.assertGreater(float(cs.keel_cover(np.array([[half, -6.5, 0.5 * (z0 + z1)]]), down)[0]), 0.5)
        for oval in skin["ovals"]:
            y0, y1, z0, z1 = oval["box"]
            at = np.array([[oval["x"][1], 0.5 * (y0 + y1), 0.5 * (z0 + z1)]])
            self.assertGreater(float(cs.canopy_cover(at, out)[0]), 0.5)
            self.assertGreater(float(cs.canopy_cover(at * [-1.0, 1.0, 1.0], -out)[0]), 0.5)
        marks = cs.dress(self.pieces, cs.CRAFT.look)[1]
        self.assertEqual({name for name in ("body", "keel", "canopy") if any(m.kind == "paint" for m in marks[name])}, {"body", "keel", "canopy"})

    # --- the thinned mesh -----------------------------------------------------------------------------------------------
    def test_the_mesh_is_thinned_and_the_mass_is_the_whole_tables(self) -> None:
        """T94: the mesh keeps the stations and columns that carry shape; the mass and the hit volumes come from every one."""
        count = lambda pieces: sum(p.part.mesh.face_count for p in cv.with_twins(pieces))  # noqa: E731
        thin, whole = count(self.pieces), count(self.whole)
        self.assertLessEqual(thin, CLASS_BUDGETS["small_craft"].triangles)
        self.assertLess(thin, 0.4 * whole)
        self.assertGreater(thin, 25_000, "the detail is there")
        masses = lambda pieces: {p.part.name: p.part.mass_kg for p in pieces}  # noqa: E731
        self.assertEqual(masses(self.pieces), masses(self.whole))
        self.assertAlmostEqual(sum(p.part.mass_kg for p in cv.with_twins(self.pieces)), cp.HULL_MASS_KG, delta=1.0)
        boxes = lambda pieces: [(c.name, c.center.tolist(), c.size.tolist()) for p in pieces for c in p.part.collision]  # noqa: E731
        self.assertEqual(boxes(self.pieces), boxes(self.whole))

    def test_the_default_atlas_lands_under_five_centimetres_a_texel(self) -> None:
        """Three and a half times the first build's skin (both wing skins, the pocket, the engines) on the same atlas."""
        parts = [TexturedPart(p.part.mesh, phase_steps(p.name, False), (), p.name) for p in cv.with_twins(self.pieces)]
        self.assertLess(cv.texel_of(parts, cv.HULL_ATLAS_PX), 0.05)

    # --- the fold -------------------------------------------------------------------------------------------------------
    def test_the_folded_wings_clear_the_hull_and_each_other(self) -> None:
        """Q99: turned 110 degrees up about its joint (`WingFold.wing_turn`), a wing lies nowhere inside the hull, slab by slab
        along its length, and stays on its own side of the centre plane."""
        wing = [p for p in self.pieces if p.part.group == "wing_r"]
        rest = [p for p in cv.with_twins(self.pieces) if not p.part.group.startswith("wing_")]
        self.assertEqual([p.part.name for p in wing], ["wing_r"])
        joint = np.asarray(wing[0].part.anchor("joint").position)
        np.testing.assert_allclose(joint, cp.JOINT)
        a = np.radians(FOLD_DEG)
        turn = np.array([[np.cos(a), -np.sin(a)], [np.sin(a), np.cos(a)]])
        points = surface_points(wing[0].part.mesh)
        folded = np.column_stack([(points[:, :2] - joint[:2]) @ turn.T + joint[:2], points[:, 2]])
        self.assertGreater(float(folded[:, 0].min()), 3.0, "the wings lean in over the hull, each short of the centre plane and the other")
        self.assertGreater(float(folded[:, 1].min()), joint[1] - 0.05, "all of the wing stands above its joint")
        hull = np.concatenate([surface_points(p.part.mesh) for p in rest])
        deepest = 0.0
        for z in np.arange(float(folded[:, 2].min()), float(folded[:, 2].max()), 0.5):
            mine = folded[np.abs(folded[:, 2] - z - 0.25) <= 0.25][:, :2]
            theirs = hull[np.abs(hull[:, 2] - z - 0.25) <= 0.25][:, :2]
            if len(mine) < 3 or not len(theirs):
                continue
            deepest = max(deepest, float(depth_inside(theirs, hull2d(mine)).max()))
        self.assertLess(deepest, 0.05, "no part of the hull lies inside a folded wing")


if __name__ == "__main__":
    unittest.main()
