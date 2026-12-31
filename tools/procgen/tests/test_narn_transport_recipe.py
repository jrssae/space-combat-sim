"""``narn_transport`` rebuilt to the fighter recipe (M10-T97): the measured table, the 90 % rule's silhouettes, a cut through
every part, the per-piece fill, the detail checklist's spans, the drawn mesh against its budget, the hull gates and every
nozzle on the skin. The craft's files, paint, drive and hardpoints are checked in test_narn_transport.py.

The checks against the reference are skipped where its model (references/, gitignored) is not in the checkout.
"""

from __future__ import annotations

import dataclasses
import json
import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import narn_transport as narn
from tools.procgen.core import civilian as cv
from tools.procgen.core.budgets import CLASS_BUDGETS
from tools.procgen.core.context import BuildContext
from tools.procgen.core.geometry import Mesh
from tools.procgen.core.obj import read_obj
from tools.procgen.core.textured_mesh import TexturedPart, phase_steps
from tools.procgen.parts import narn_transport as nt
from tools.procgen.parts.braking_nozzles import BrakingNozzle
from tools.procgen.tests.mesh_checks import TEST_OPTIONS

REPO = Path(__file__).resolve().parents[3]
REFERENCE_STL = REPO / "references" / "Narn_Transport.stl"  # gitignored, on the maintainer's machine
DRAWN_TRIANGLES = 3_534  # as built
TEXEL_M = 0.0742  # as built, the hull on the default 2 048 px atlas
PIECES = 18  # cuts through the reference's shells of 0.3 m or more
SILHOUETTE_FLOOR = 0.99
FULL_TABLE_SLACK = 0.05  # the thinned build against the table as measured (the bent vanes kept to 6 cm lose up to 0.041)
PROBE_M = 0.05  # how far out the ray back to the skin starts
ON_SKIN_M = 0.01


def ray_hits(origin: np.ndarray, direction: np.ndarray, vertices: np.ndarray, faces: np.ndarray) -> np.ndarray:
    """Distances along the ray to every triangle it crosses (Moller-Trumbore), ahead of the origin only."""
    a, b, c = vertices[faces[:, 0]], vertices[faces[:, 1]], vertices[faces[:, 2]]
    e1, e2 = b - a, c - a
    p = np.cross(direction, e2)
    det = np.einsum("ij,ij->i", e1, p)
    ok = np.abs(det) > 1e-12
    inv = np.where(ok, 1.0 / np.where(ok, det, 1.0), 0.0)
    s = origin - a
    u = np.einsum("ij,ij->i", s, p) * inv
    q = np.cross(s, e1)
    v = (q @ direction) * inv
    t = np.einsum("ij,ij->i", e2, q) * inv
    return t[ok & (u >= 0.0) & (v >= 0.0) & (u + v <= 1.0) & (t > 0.0)]


class NarnTransportRecipeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.pieces = cv.with_twins(narn.pieces())
        cls.table = nt.measured()
        cls._reference = None

    # --- helpers --------------------------------------------------------------------------------------------------------
    @classmethod
    def reference(cls) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
        """The reference in the ship's frame, the same symmetrised as the build is, and that with each shell's gaps filled."""
        if cls._reference is None:
            from tools.refview import ea_shuttle_measure as em
            from tools.refview import narn_transport_measure as measure
            from tools.refview import refview

            raw, _ = refview.read_stl(REFERENCE_STL)
            model = refview.to_ship_frame(raw, refview.file_rotation(*measure.MAPPING), measure.LENGTH_M)[0]
            labels = refview.shells(model)
            even = measure.symmetrised(model, labels)
            closed = np.concatenate([em.closed(even[labels == i]) for i in np.unique(labels)])
            cls._reference = (model, even, closed)
        return cls._reference

    @staticmethod
    def triangles(pieces) -> np.ndarray:
        """The whole build, hidden faces kept so every shell is closed for the cuts."""
        hull = Mesh.concatenate(p.part.mesh for p in pieces)
        return hull.vertices[hull.faces]

    def drawn(self) -> dict[str, Mesh]:
        return {p.part.name: nt.drawn(p.part.mesh) for p in self.pieces}

    # --- the table ------------------------------------------------------------------------------------------------------
    def test_the_table_holds_slabs_not_a_mesh(self) -> None:
        t = self.table
        self.assertEqual((t["source"], t["length_m"], t["min_piece_m"]), (REFERENCE_STL.name, 70.0, 0.3))
        self.assertEqual(set(t), {"_licence", "source", "mapping", "length_m", "min_piece_m", "shells"})
        self.assertTrue(t["_licence"].startswith("CC BY-NC-SA 4.0"), "the table keeps the reference's licence (Q118)")
        sides = {s["name"]: s["side"] for s in t["shells"]}
        self.assertEqual(sides, {**dict.fromkeys(("crescent", "cockpit", "canopy", "dorsal", "bar", "box"), "c"),
                                 **dict.fromkeys(("fin", "plate", "vane_in", "vane_mid", "vane_out", "tower"), "r")})  # fmt: skip
        for shell in t["shells"]:
            self.assertEqual(set(shell), {"name", "side", "axis", "box", "slabs"})
            for t0, t1, outlines in shell["slabs"]:
                self.assertLessEqual(t0, t1)
                self.assertTrue(all(len(corner) == 4 for outline in outlines for corner in outline))
            if shell["side"] == "c":
                self.assertAlmostEqual(shell["box"][0], -shell["box"][3], places=2, msg=f"{shell['name']} on the centre plane")

    # --- the shape against the reference --------------------------------------------------------------------------------
    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_the_silhouettes_score_ninety_percent_against_the_model(self) -> None:
        from tools.refview import compare

        model, _, _ = self.reference()
        result = compare.compare_shapes(model, self.triangles(self.pieces), 70.0)
        self.assertEqual(compare.judge({n: v.iou for n, v in result.views.items()}, result.ratios), [])
        for view, score in result.views.items():
            self.assertGreater(score.iou, SILHOUETTE_FLOOR, view)

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_every_part_s_sections_score_ninety_percent_against_the_model(self) -> None:
        """A cut through every part seen up close, scored against the symmetrised reference; the thinned build stays within
        ``FULL_TABLE_SLACK`` of the table as measured."""
        from tools.refview.sections import PASS_IOU, SectionPlane, section_score

        _, even, _ = self.reference()
        build, full = self.triangles(self.pieces), self.triangles(cv.with_twins(narn.pieces(full=True)))
        self.assertEqual({part for part, *_ in narn.SECTION_PLANES},
                         {"prong", "crescent", "crescent_profile", "crescent_plan", "cockpit", "cockpit_profile", "canopy",
                          "canopy_plan", "dorsal", "dorsal_profile", "bar", "plate", "fin", "fin_profile", "tower",
                          "tower_profile", "crown", "vane", "vane_plan", "vane_profile", "box", "box_profile", "grilles",
                          "grille"}, "a cut through every part")  # fmt: skip
        self.assertEqual(len(narn.SECTION_PLANES), 94)
        failures = []
        for part, axis, value, window, pixel in narn.SECTION_PLANES:
            plane = SectionPlane(part, axis, value, window)
            score = section_score(even, build, plane, pixel).iou
            measured = section_score(even, full, plane, pixel).iou
            if score < PASS_IOU or score < measured - FULL_TABLE_SLACK:
                failures.append(f"{part} at {'xyz'[axis]} {value:.2f}: {score:.3f} (as measured {measured:.3f})")
        self.assertEqual(failures, [])

    @unittest.skipUnless(REFERENCE_STL.is_file(), "the reference model is not in this checkout")
    def test_the_pieces_of_the_model_are_filled(self) -> None:
        """T97's per-piece check: each shell's cut read as it is, gap-filled and by its outline, its best counting."""
        from tools.refview.piece_fill import shell_planes
        from tools.refview.sections import PASS_IOU, section_score

        _, even, closed = self.reference()
        build = self.triangles(self.pieces)
        planes = shell_planes(even)
        self.assertEqual(len(planes), PIECES)
        low = []
        for plane, pixel in planes:
            best = max(section_score(even, build, plane, pixel).iou, section_score(closed, build, plane, pixel).iou,
                       section_score(closed, build, dataclasses.replace(plane, outline=True), pixel).iou)  # fmt: skip
            if best < PASS_IOU:
                low.append(f"{plane.name}: {best:.3f}")
        self.assertEqual(low, [])

    # --- the detail checklist -------------------------------------------------------------------------------------------
    def test_the_parts_are_the_references(self) -> None:
        """The detail checklist's spans (docs/assets-civilian.md, "Narn transport: the rebuild")."""
        meshes = self.drawn()
        expected = {  # piece: (x from, x to), (y from, y to), (z from, z to)
            "crescent_centre": ((-13.2, 13.2), (-4.04, 3.76), (15.0, 51.32)),
            "crescent_r": ((0.0, 23.0), (-2.8, 2.52), (0.0, 46.78)),
            "cockpit": ((-8.5, 8.5), (-2.85, 2.02), (2.79, 15.78)),
            "dorsal": ((-3.43, 3.43), (2.25, 4.78), (20.32, 35.28)),
            "fin_r": ((16.79, 17.33), (-8.55, 8.12), (28.37, 44.13)),
            "plate_r": ((0.8, 2.84), (4.14, 4.58), (30.86, 35.29)),
            "box": ((-12.84, 12.84), (-9.03, 5.01), (31.2, 70.0)),
            "tower_r": ((13.04, 16.94), (0.81, 9.03), (33.91, 44.72)),
        }
        for name, spans in expected.items():
            lo, hi = meshes[name].vertices.min(axis=0), meshes[name].vertices.max(axis=0)
            for axis, span in enumerate(spans):
                np.testing.assert_allclose((lo[axis], hi[axis]), span, atol=0.05, err_msg=f"{name} along {'xyz'[axis]}")
        vanes = meshes["tower_r"]
        fronts = vanes.vertices[(vanes.vertices[:, 1] > 3.0) & (vanes.vertices[:, 1] < 4.0)][:, 0]
        for x in (14.11, 15.06, 16.01):
            self.assertTrue(np.any(np.abs(fronts - x) < 0.3), f"a vane at x {x}")

    def test_the_drawn_mesh_fits_the_small_craft_budget(self) -> None:
        drawn = sum(m.face_count for m in self.drawn().values())
        self.assertEqual(drawn, DRAWN_TRIANGLES)
        self.assertLessEqual(drawn, CLASS_BUDGETS["small_craft"].triangles)
        hidden = sum(p.part.mesh.face_count for p in self.pieces) - drawn
        self.assertGreater(hidden, 0, "buried faces are kept for the cuts but never drawn")

    def test_the_texel_is_as_built(self) -> None:
        placed, _ = narn.centre(narn.build_parts(narn.NARN, BuildContext(Path("unused"), seed=42), 1.0))
        parts = [TexturedPart(p.part.mesh, phase_steps(p.part.name, False), (), p.part.name) for p in placed if p.hull]
        self.assertAlmostEqual(cv.texel_of(parts, cv.HULL_ATLAS_PX), TEXEL_M, delta=0.001)

    def test_the_hull_is_one_piece_with_no_flicker_or_bleed(self) -> None:
        """The recipe's final gates (docs/howto-capital-ship.md, section 10) on the drawn pieces: nothing stands off the hull, no
        two faces z-fight, no corner shaded round. A civilian craft has no authored LOD1, so LOD0 is the only level to scan."""
        from tools.refview import hull_gates

        drawn = list(self.drawn().items())
        self.assertEqual(hull_gates.one_hull([m.vertices[m.faces] for _, m in drawn]), [])
        self.assertEqual(hull_gates.flicker_scan({"LOD0": drawn})["LOD0"], [])
        self.assertEqual(hull_gates.bleed_scan(drawn), [])

    # --- the nozzles ----------------------------------------------------------------------------------------------------
    def test_every_nozzle_sits_on_the_skin(self) -> None:
        """T108's plume audit: a plume starts at the hull's surface, never inside it. The RCS ports sit on the skin
        and fire clear of it; the retros sit in their small nozzles' mouths and the mains in their bells' mouths with nothing behind them but the bell."""
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)
            narn.build(BuildContext(out, seed=42, options=TEST_OPTIONS))
            hp = json.loads((out / narn.HARDPOINTS_NAME).read_text(encoding="utf-8"))
            obj = read_obj(out / narn.OBJ_NAME)
        v, f = obj.vertices, obj.faces
        ports = [(f"{p['name']}_{k}", p[k]) for p in hp["pods"] for k in ("main", "retro")]
        ports += [(r["name"], r) for r in hp["rcs"]]
        self.assertEqual(len(ports), 18)
        for name, port in ports:
            at, out_dir = np.array(port["position"]), np.array(port["exhaust"])
            ahead = ray_hits(at, out_dir, v, f)
            self.assertEqual(len(ahead[ahead > 1e-3]), 0, f"{name} fires clear")
            behind = ray_hits(at + PROBE_M * out_dir, -out_dir, v, f)
            self.assertGreater(len(behind), 0, name)
            if name.endswith("_main"):
                continue  # down the bell to its throat
            floor = BrakingNozzle.deep * port["radius"] if name.endswith("_retro") else 0.0
            self.assertAlmostEqual(float(behind.min()), PROBE_M + floor, delta=ON_SKIN_M, msg=f"{name} on the skin, or its nozzle's floor behind it")


if __name__ == "__main__":
    unittest.main()
