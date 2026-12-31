"""parts/starfury.py: the section loft and plate outlines, and the Starfury's pod, claw, strut, guns and fittings."""

from __future__ import annotations

import dataclasses
import unittest

import numpy as np

from tools.procgen.assets import starfury_aurora as ship
from tools.procgen.core import floating
from tools.procgen.core import geometry as g
from tools.procgen.parts import starfury as sf
from tools.procgen.styles.earthforce import EARTHFORCE

S = EARTHFORCE
HULL, DARK = S.material("hull"), S.material("hull_dark")


def closed(mesh: g.Mesh) -> bool:
    """Every edge is shared by exactly two faces (vertices compared by position)."""
    keys = {tuple(v): i for i, v in enumerate(np.round(mesh.vertices, 9))}
    ids = np.array([keys[tuple(v)] for v in np.round(mesh.vertices, 9)])
    edges: dict[tuple[int, int], int] = {}
    for f in ids[mesh.faces]:
        for a, b in ((f[0], f[1]), (f[1], f[2]), (f[2], f[0])):
            key = (min(a, b), max(a, b))
            edges[key] = edges.get(key, 0) + 1
    return all(n == 2 for n in edges.values())


class SectionLoftTests(unittest.TestCase):
    def square(self, z: float, size: float = 1.0) -> np.ndarray:
        h = 0.5 * size
        return np.array([[-h, -h, z], [h, -h, z], [h, h, z], [-h, h, z]])

    def test_a_closed_box_winds_outwards_whatever_the_ring_order(self) -> None:
        for rings in ([self.square(0.0), self.square(2.0)], [self.square(2.0), self.square(0.0)],
                      [self.square(0.0)[::-1], self.square(2.0)[::-1]]):  # fmt: skip
            mesh = sf.section_loft(rings, [HULL] * 4, DARK)
            self.assertTrue(closed(mesh))
            self.assertAlmostEqual(sf.signed_volume(mesh), 2.0, places=9)

    def test_edges_carry_their_materials_and_creases_split_vertices(self) -> None:
        rings = [self.square(0.0), self.square(1.0)]
        mesh = sf.section_loft(rings, [HULL, DARK, HULL, DARK], HULL)
        dark = mesh.face_material == mesh.material_index(DARK.name)
        self.assertEqual(int(dark.sum()), 2 * 2 + 0)  # two quads, two triangles each; the caps are hull
        self.assertTrue(np.allclose(np.abs(mesh.face_normals()[dark][:, 0]), 1.0))  # the x faces
        flat = sf.section_loft(rings, [HULL] * 4, DARK)  # every point a crease: four columns per point
        smooth = sf.section_loft(rings, [HULL] * 4, DARK, creases=())
        self.assertGreater(flat.vertex_count, smooth.vertex_count)
        self.assertAlmostEqual(sf.signed_volume(flat), sf.signed_volume(smooth), places=9)

    def test_strip_caps_stay_inside_a_bent_section(self) -> None:
        bent = sf.thick_polyline(np.array([[0.0, 1.0], [1.0, 0.0], [1.0, -1.0]]), 0.1)
        rings = [np.column_stack([bent, np.full(len(bent), z)]) for z in (0.0, 1.0)]
        mesh = sf.section_loft(rings, [HULL] * len(bent), DARK, strip_caps=True)
        self.assertTrue(closed(mesh))
        # A thin bent plate: about its centre line's length times the thickness, nothing bridging the bend.
        self.assertAlmostEqual(sf.signed_volume(mesh), (np.sqrt(2.0) + 1.0) * 0.1, delta=0.02)


class OutlineTests(unittest.TestCase):
    def test_plate_ring_is_flat_between_chamfered_edges(self) -> None:
        ring = sf.plate_ring(-2.0, 1.0, 0.4, points=10)
        self.assertEqual(ring.shape, (20, 2))
        top, bottom = ring[:10], ring[10:]
        self.assertTrue(np.allclose(top[1:-1, 1], 0.2) and np.allclose(bottom[1:-1, 1], -0.2))
        self.assertAlmostEqual(float(top[0, 0]), -2.0)
        self.assertAlmostEqual(float(top[-1, 0]), 1.0)
        self.assertAlmostEqual(float(top[1, 0] - top[0, 0]), 0.6 * 0.4)  # the chamfer
        self.assertEqual(sf.plate_creases(10), [0, 1, 8, 9, 10, 11, 18, 19])

    def test_thick_polyline_keeps_its_thickness_round_a_bend(self) -> None:
        outline = sf.thick_polyline(np.array([[0.0, 0.0], [1.0, 0.0], [1.0, 1.0]]), 0.2)
        self.assertEqual(len(outline), 6)
        self.assertTrue(np.allclose(outline[0], [0.0, 0.1]) and np.allclose(outline[-1], [0.0, -0.1]))
        self.assertTrue(np.allclose(outline[1], [0.9, 0.1]))  # the inner mitre corner


class StarfuryPartTests(unittest.TestCase):
    spec = ship.DEFAULT_SPEC

    def test_pod_exits_are_its_ends_and_it_contains_its_axis(self) -> None:
        pod = sf.fury_pod(self.spec.pod, S)
        lo, hi = pod.mesh.bounds()
        self.assertAlmostEqual(float(pod.anchor("main").position[2]), self.spec.pod.rear_z)
        self.assertAlmostEqual(float(pod.anchor("retro").position[2]), self.spec.pod.front_z)
        self.assertAlmostEqual(float(hi[2]), self.spec.pod.rear_z, places=6)
        self.assertAlmostEqual(float(lo[2]), self.spec.pod.front_z, places=6)
        np.testing.assert_allclose(pod.anchor("main").direction, [0.0, 0.0, 1.0])
        np.testing.assert_allclose(pod.anchor("retro").direction, [0.0, 0.0, -1.0])
        self.assertTrue(self.spec.pod.contains(np.array([[0.0, 0.0, 0.0]]))[0])
        self.assertFalse(self.spec.pod.contains(np.array([[0.0, 1.0, 0.0]]))[0])
        # The knuckle's dome and bulb stand out of the body: up and outboard, 1.44 m from the axis.
        self.assertGreater(float(hi[1]), 1.4)
        self.assertGreater(float(hi[0]), 1.4)
        self.assertLess(float(lo[0]), -0.9)  # inboard only the body and clamps
        cap = pod.collision[0]
        self.assertAlmostEqual(cap.radius, self.spec.pod.radius)
        self.assertGreater(cap.height, self.spec.pod.length)

    def test_the_knuckles_are_the_pods_side_nozzles(self) -> None:
        pod = sf.fury_pod(self.spec.pod, S)
        for k, axis in ((0, 1), (1, 0)):  # up, then outboard
            a = pod.anchor(f"side_{k}")
            self.assertEqual(a.direction.tolist(), np.eye(3)[axis].tolist())
            self.assertAlmostEqual(float(a.position[axis]), float(pod.mesh.bounds()[1][axis]), places=6, msg="the bell's lip is outermost")
            self.assertAlmostEqual(float(a.position[2]), self.spec.pod.knuckles[k].z)
            # As at the pod's own ends: a light ring round a recessed dark disc with the bell in it, whose throat is dark.
            spec = self.spec.pod.knuckles[k]
            tris = pod.mesh.vertices[pod.mesh.faces] - a.position
            out = tris @ a.direction
            across = np.linalg.norm(tris - out[..., None] * a.direction, axis=2)
            seen = (across < spec.mouth_r + 1e-6).all(axis=1) & (pod.mesh.face_normals() @ a.direction > 0.05) & (out > -spec.bell.length - 1e-6).all(axis=1)
            inside = {pod.mesh.materials[i].name for i in pod.mesh.face_material[seen]}
            self.assertEqual(inside, {"ef_nozzle_throat_cold"})
            self.assertEqual(next(m for m in pod.mesh.materials if m.name == "ef_nozzle_throat_cold").emissive_strength, 0.0)
            ring = (across > spec.ring_r - 1e-6).all(axis=1) & (np.abs(out + spec.proud) < 1e-6).all(axis=1)
            self.assertEqual({pod.mesh.materials[i].name for i in pod.mesh.face_material[ring]}, {"ef_hull"})
            self.assertLess(spec.mouth_r, self.spec.pod.retro.exit_r, "smaller than the front engine")
        burner, main = pod.anchor("main_burner"), pod.anchor("main")
        self.assertTrue(self.spec.pod.rear_z - self.spec.pod.main.length < burner.position[2] < main.position[2], "inside the main bell")

    def test_the_claw_blades_are_closed_and_their_mounts_reach_the_pod(self) -> None:
        claw = sf.fury_claw(self.spec.claw, self.spec.pod, S)
        self.assertFalse([k for k in claw.anchors if k.startswith("rcs_")], "the thrusters stand on the pod")
        pod = sf.fury_pod(self.spec.pod, S).mesh

        def loose(piece: sf.Part) -> int:
            tris = np.concatenate([m.vertices[m.faces] for m in (pod, piece.mesh)])
            return len(floating.loose_groups(tris, 0.01))

        self.assertEqual(loose(claw), 0)
        bare = dataclasses.replace(self.spec.claw, mounts=())
        self.assertGreater(loose(sf.fury_claw(bare, self.spec.pod, S)), 0, "the mounts are what holds the blades")
        for blade in self.spec.claw.blades:
            rings = blade.rings()
            mesh = sf.section_loft(rings, [HULL] * len(rings[0]), DARK, strip_caps=True)
            self.assertTrue(closed(mesh))
            self.assertGreater(sf.signed_volume(mesh), 0.0)
        box = claw.collision[0]
        self.assertGreater(float(box.basis[2, 0]), 0.9)  # along the pincer: aft

    def test_struts_are_closed_plates_with_hazard_bands_and_a_box_along_the_beam(self) -> None:
        # Since M4-T30b (Q41) the Starfury's struts carry no hazard bands; the part still paints bands when a spec asks for them.
        banded = sf.FuryStrutSpec(deck=self.spec.strut.deck, brace=self.spec.strut.brace, bands=((2.3, 2.6, "hazard"),))
        self.assertIn("ef_hazard", {m.name for m in sf.fury_strut(banded, S).mesh.materials})
        for spec in (self.spec.strut, self.spec.lower_strut):
            strut = sf.fury_strut(spec, S)
            names = {m.name for m in strut.mesh.materials}
            self.assertNotIn("ef_hazard", names)
            box = strut.collision[0]
            local = (strut.mesh.vertices - box.center) @ box.basis
            self.assertTrue(np.all(np.abs(local) <= 0.5 * box.size + 1e-6))
            self.assertTrue(np.all(np.abs(box.basis[:, 0]) > 0.15))  # out, up and aft
            lo, hi = strut.mesh.bounds()
            self.assertAlmostEqual(float(lo[0]), 0.0)  # the deck reaches the centre line
            self.assertAlmostEqual(float(hi[0]), spec.deck[-1].x, places=6)  # and runs into the pod
        # The lower brace is rooted higher than the upper one, close under its deck.
        self.assertGreater(self.spec.lower_strut.brace[0].y, self.spec.strut.brace[0].y + 0.5)

    def test_guns_put_the_muzzles_at_the_barrel_tips(self) -> None:
        guns = sf.fury_guns(self.spec.gun_mount, S)
        for name, sign in (("right", 1.0), ("left", -1.0)):
            a = guns.anchor(f"muzzle_{name}")
            np.testing.assert_allclose(
                a.position, [sign * self.spec.gun_mount.barrel_x, self.spec.gun_mount.barrel_y, self.spec.gun_mount.muzzle_z]
            )
            np.testing.assert_allclose(a.direction, [0.0, 0.0, -1.0])
        lo, _ = guns.mesh.bounds()
        self.assertAlmostEqual(float(lo[2]), self.spec.gun_mount.keel[3])  # the keel box's prow is foremost

    def test_fittings_are_mirror_symmetric(self) -> None:
        mesh = sf.fury_fittings(self.spec.fittings, S).mesh
        v = np.round(mesh.vertices, 6)
        mirrored = v * np.array([-1.0, 1.0, 1.0])
        self.assertEqual(sorted(map(tuple, v)), sorted(map(tuple, np.round(mirrored, 6) + 0.0)))


if __name__ == "__main__":
    unittest.main()
