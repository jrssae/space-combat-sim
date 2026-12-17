"""The 8 km station's bays as parts (M7-T05, M7-T25): the main docking bay's mouth scaled from the STL, its doors on a sawtooth that
slide clear, the black void behind them, and the zero-gravity cargo bay between the bow's forks, roofed and red-lit."""

from __future__ import annotations

import math
import unittest

import numpy as np

from tools.procgen.parts import station as st
from tools.procgen.parts import station_detail as sd
from tools.procgen.parts import station_props as sp
from tools.procgen.parts import station_layouts as sl
from tools.procgen.styles.earth_alliance_station import EARTH_ALLIANCE_STATION as STYLE


def ray_hit(tris: np.ndarray, origin: np.ndarray, direction: np.ndarray) -> float:
    """The distance along a ray to the nearest triangle it meets (inf if none)."""
    d = np.asarray(direction, dtype=float)
    e1, e2 = tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
    p = np.cross(d, e2)
    det = np.einsum("ij,ij->i", e1, p)
    ok = np.abs(det) > 1e-12
    inv = np.where(ok, 1.0 / np.where(ok, det, 1.0), 0.0)
    s = origin - tris[:, 0]
    u = np.einsum("ij,ij->i", s, p) * inv
    q = np.cross(s, e1)
    v = (q @ d) * inv
    t = np.einsum("ij,ij->i", e2, q) * inv
    hit = ok & (u >= 0.0) & (v >= 0.0) & (u + v <= 1.0) & (t > 1e-6)
    return float(t[hit].min()) if hit.any() else math.inf


class BayShapeTests(unittest.TestCase):
    """The docking bay's geometry without a bake."""

    @classmethod
    def setUpClass(cls) -> None:
        mats = STYLE.materials
        cls.bay = sd.main_docking_bay(mats)
        cls.cargo = sd.cargo_bay(mats)

    def test_the_mouth_is_the_stls_scaled_to_80_m(self) -> None:
        # The STL's mouth (its band across a taller core, 45 m wide in the block's face) scaled with its block by 80/45 (M7-T25).
        self.assertAlmostEqual(sd.BAY_SCALE * 45.0, 80.0)
        hw, hh = sd.opening_half()
        self.assertAlmostEqual(hw, 20.6 * sd.BAY_SCALE)
        self.assertAlmostEqual(hh, 8.45 * sd.BAY_SCALE)
        outline = np.array(sd.opening())
        np.testing.assert_allclose(sorted(map(tuple, np.round(outline, 6))), sorted(map(tuple, np.round(outline * [-1.0, 1.0], 6))))
        np.testing.assert_allclose(sorted(map(tuple, np.round(outline, 6))), sorted(map(tuple, np.round(outline * [1.0, -1.0], 6))))
        self.assertTrue(sd.contains(outline, hw - 1.0, 0.0) and not sd.contains(outline, hw - 1.0, hh - 1.0), "the band is low")
        self.assertTrue(sd.contains(outline, 0.0, hh - 1.0), "the core is tall")
        self.assertAlmostEqual(sd.DOORS_Z - sd.FACE_Z, 40.5 * sd.BAY_SCALE, msg="the mouth's depth scaled with it")
        oct_ = np.array(sd.octagon())
        self.assertAlmostEqual(float(oct_[:, 0].max()), 47.5 * sd.BAY_SCALE)
        self.assertAlmostEqual(float(oct_[:, 1].max()), 25.5 * sd.BAY_SCALE)

    def test_no_self_lit_red_rings_round_the_mouth_only_lamps(self) -> None:
        # The maintainer (2026-11-14): the red is the lamps' light on grey metal, not glowing rings or bands. Of the bay's faces only
        # small lamps glow red more than the plating's faint tint; the frames are the plating.
        mats = STYLE.materials
        tint = mats["bay_tunnel"].emissive_strength
        tris = self.bay.vertices[self.bay.faces]
        area = 0.5 * np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1)
        red = np.array([m.emissive_strength > tint and m.emissive[0] > 4.0 * m.emissive[1] for m in self.bay.materials])
        glowing = red[self.bay.face_material]
        self.assertLess(float(area[glowing].max()), 4.0, "only lamp-sized faces glow red")
        self.assertLess(float(area[glowing].sum()), 200.0, "a few lamps (every side of their boxes), no rings")
        used = {m.name for m in self.bay.materials}
        for role in ("bay_tunnel", "bay_void", "bay_frame", "lamp"):
            self.assertIn(mats[role].name, used, role)
        for role in ("bay_red_0", "bay_red_1", "bay_red_3", "bay_red_4", "bay_red_5", "bay_pink", "bay_dark", "bay_wall"):
            self.assertNotIn(mats[role].name, used, f"{role}: no red strips, no black walls")
        void = mats["bay_void"]
        self.assertLess(max(void.albedo), 0.01, "the void behind the doors stays black")
        self.assertEqual(void.emissive_strength, 0.0)

    def test_the_doors_are_the_tunnels_grey_metal(self) -> None:
        swatch = sp.TUNNEL_SWATCH
        np.testing.assert_allclose(swatch.albedo, STYLE.materials["bay_tunnel"].albedo, atol=1e-6, err_msg="the plating's grey")
        self.assertEqual((swatch.metal, swatch.rough), (STYLE.materials["bay_tunnel"].metallic,
                                                         STYLE.materials["bay_tunnel"].roughness))
        self.assertLess(max(swatch.glow), 0.05, "only the faint tint, no glowing seam")
        v0, v1 = sp.PLATING_CELL * sp.CELL_H / sp.ATLAS_H, (sp.PLATING_CELL + 1) * sp.CELL_H / sp.ATLAS_H
        for upper in (True, False):
            uv = sp.airlock_leaf(upper).face_uv.reshape(-1, 2)
            self.assertTrue(np.all((uv[:, 1] > v0) & (uv[:, 1] < v1)), "every face of a leaf on the plating cell")
            self.assertGreater(float(np.ptp(uv[:, 0])), 0.9, "laid flat across it, not squeezed")
        cell = sp._plating_cell(7)
        np.testing.assert_allclose(np.median(cell["albedo"].reshape(-1, 3), axis=0), swatch.albedo, rtol=0.12, err_msg="the plating's grey")
        self.assertGreater(float(np.std(cell["albedo"][..., 0])), 0.003, "its tone drifts as the walls' does")
        self.assertTrue(all(k.world_detail for k in sp.kinds() if k.name.startswith("airlock_leaf")), "the walls' detail tile over it")
        self.assertFalse(any(k.world_detail for k in sp.kinds() if not k.name.startswith("airlock_leaf")), "and over nothing else")

    def test_the_mouth_is_metallic_grey_plating_with_a_faint_red_glow(self) -> None:
        # The show's look (the maintainer, 2026-11-14): grey metal lit red, not black walls with red strips. The lamps light it up
        # close; the faint glow is what it keeps at range.
        tunnel = STYLE.materials["bay_tunnel"]
        r, g, b = tunnel.albedo
        self.assertGreater(min(r, g, b), 0.15, "grey, not black")
        self.assertLess(max(r, g, b) - min(r, g, b), 0.05, "a neutral grey")
        self.assertGreaterEqual(tunnel.metallic, 0.6)
        self.assertLessEqual(tunnel.roughness, 0.4, "low roughness: the red lamps show in it")
        self.assertTrue(tunnel.paneled)
        self.assertGreater(tunnel.emissive[0], 4.0 * tunnel.emissive[1], "its glow is red")
        self.assertLess(tunnel.emissive_strength, STYLE.materials["bay_red_5"].emissive_strength, "and fainter than any frame")
        tris = self.bay.vertices[self.bay.faces]
        mats = [self.bay.materials[k].name for k in self.bay.face_material]
        centre = tris.mean(axis=1)
        inside = (centre[:, 2] > sd.FACE_Z + sd.LIP_M) & (centre[:, 2] < sd.DOORS_Z)
        grey = sum(1 for k in np.flatnonzero(inside) if mats[k] == tunnel.name)
        self.assertGreater(grey, 0.5 * int(inside.sum()), "most of the mouth's faces are the grey plating")

    def test_the_inner_doors_close_the_doorway_on_a_sawtooth_and_slide_clear(self) -> None:
        xs = np.linspace(-40.0, 40.0, 801)
        edge = sd.saw_edge(xs)
        height, period, gap = sd.SAW
        self.assertAlmostEqual(float(edge.max() - edge.min()), height, places=6)
        self.assertGreaterEqual(int(np.sum(np.diff(np.sign(np.diff(edge))) != 0)), 2 * int(70.0 / period), "teeth across the doorway")
        hw, hh = sd.opening_half()
        upper, lower = sd.door_leaf_outline(True), sd.door_leaf_outline(False)

        def covered(strips, x: float, y: float, shift: float = 0.0) -> bool:
            for a, b, ya, yb, far in strips:
                if a <= x <= b:
                    seam = ya + (yb - ya) * (x - a) / (b - a) + shift
                    return min(seam, far + shift) <= y <= max(seam, far + shift)
            return False

        outline = sd.opening()
        for x in np.linspace(-hw + 0.2, hw - 0.2, 61):
            for y in np.linspace(-hh + 0.2, hh - 0.2, 31):
                if not sd.contains(outline, x, y):
                    continue
                seam = float(sd.saw_edge(x))
                if seam - gap < y < seam:
                    continue  # the lit seam between the leaves
                self.assertTrue(covered(upper, x, y) or covered(lower, x, y), f"closed, ({x:.1f}, {y:.1f}) is behind a leaf")
                self.assertFalse(covered(upper, x, y, sd.DOOR_OPEN_M) or covered(lower, x, y, -sd.DOOR_OPEN_M),
                                 f"open, ({x:.1f}, {y:.1f}) is clear")
        # Through the doorway, with the doors open (they are props), the eye meets the black void's back wall.
        tris = self.bay.vertices[self.bay.faces]
        ray = np.array([0.5, float(sd.saw_edge(0.5)) - 0.5 * gap, sd.FACE_Z - 10.0])
        self.assertAlmostEqual(ray_hit(tris, ray, np.array([0.0, 0.0, 1.0])) + ray[2], sd.VOID_BACK_Z, delta=0.01)

    def test_the_void_holds_the_longest_tunnel_hull_behind_the_doors(self) -> None:
        depth = sd.VOID_BACK_Z - (sd.DOORS_Z + sd.DOOR_SLAB_M)
        self.assertGreaterEqual(depth, 70.0 + 20.0, "a 70 m hull wholly behind the doors with room fore and aft")
        hw, hh = sd.opening_half()
        self.assertGreater(sd.VOID_HALF[0], hw)
        self.assertGreater(sd.VOID_HALF[1], hh)

    def test_the_cargo_bay_is_a_roofed_compartment_in_red_lit_grey_metal(self) -> None:
        p = self.cargo.vertices
        self.assertLess(float(np.abs(p[:, 0]).max()), sd.ZG_HALF_X + 0.01, "inside the spine")
        self.assertTrue(np.all((p[:, 2] >= sd.ZG_FRONT_Z - sd.ZG_RING[1] - 1e-6) & (p[:, 2] <= sd.ZG_BACK_Z + 1e-6)))
        used = {m.name for m in self.cargo.materials}
        mats = STYLE.materials
        for role in ("bay_frame", "bay_tunnel", "machinery", "lamp"):
            self.assertIn(mats[role].name, used, role)
        for role in ("bay_wall", "bay_red_2", "bay_pink"):
            self.assertNotIn(mats[role].name, used, f"{role}: the docking bay's red-lit grey metal, no red strips (M7-T32)")
        tint = mats["bay_tunnel"].emissive_strength
        tris = self.cargo.vertices[self.cargo.faces]
        area = 0.5 * np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1)
        red = np.array([m.emissive_strength > tint and m.emissive[0] > 4.0 * m.emissive[1] for m in self.cargo.materials])
        self.assertLess(float(area[red[self.cargo.face_material]].max()), 4.0, "only lamp-sized faces glow red")
        spine = next(s.mesh for s in st.frame_shapes(mats) if s.name == "spine")
        names = np.array([spine.materials[k].name for k in spine.face_material])
        centre = spine.vertices[spine.faces].mean(axis=1)
        inside = sl.frame_interior(centre, spine.face_normals())
        self.assertTrue(np.all(names[inside] == mats["bay_tunnel"].name), "the walls, roof, floor and back wall inside lined with the grey metal")
        self.assertFalse(np.any(names[~inside] == mats["bay_tunnel"].name), "the spine outside keeps its paint")
        back = inside & (np.abs(centre[:, 2] - sd.ZG_BACK_Z) < 0.1)
        self.assertGreater(int(back.sum()), 0, "the back wall is lined too")
        walls = sd.cargo_bay_walls(mats["spine"]).vertices
        self.assertGreaterEqual(float(walls[:, 1].min()), 290.0 - 1e-6, "nothing under the keel (the STL's, down to the bow's pylon)")
        outline = np.array(sd.throat_outline())
        self.assertEqual(len(outline), 8, "the STL's octagonal throat")
        self.assertGreaterEqual(2.0 * sd.ZG_THROAT[0] - 31.1, 10.0, "a pod square-on through the throat")

    def test_the_drum_turns_inside_the_frames_ring(self) -> None:
        # In front of the ring's back face everything of the drum stays inside its bore, with room; the ring (frame) stays out of it.
        mats = STYLE.materials
        drum = np.concatenate([s.mesh.vertices for s in st.drum_shapes(mats)])
        ahead = drum[drum[:, 2] < st.RING_BACK_Z + 1.0]
        self.assertLessEqual(float(np.hypot(ahead[:, 0], ahead[:, 1]).max()), st.DRUM_FRONT_R + 1e-6)
        self.assertGreaterEqual(st.RING_INNER_R - st.DRUM_FRONT_R, 5.0)
        ring = next(s.mesh for s in st.frame_shapes(mats) if s.name == "bow").vertices
        near = ring[(ring[:, 2] > st.RING_FRONT_Z - 7.0) & (ring[:, 2] < st.RING_BACK_Z + 1.0) & (np.hypot(ring[:, 0], ring[:, 1]) < 150.0)]
        self.assertGreaterEqual(float(np.hypot(near[:, 0], near[:, 1]).min()), st.RING_INNER_R - 1e-6)


if __name__ == "__main__":
    unittest.main()
