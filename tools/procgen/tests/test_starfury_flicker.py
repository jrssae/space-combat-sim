"""No Starfury face may z-fight (M10-T79): the cockpit interior, the hull round it and the struts hold no two faces in one plane,
facing the same way, one over the other. The pilot's eye is under a metre from the interior, so there the plane is a millimetre
thick; the cockpit's deliberate reliefs (2 mm and up) stay clear of it."""

from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import starfury_aurora as ship
from tools.procgen.core import coplanar
from tools.procgen.core.context import BuildContext
from tools.procgen.parts import starfury as sf
from tools.procgen.parts.cockpit import cockpit_interior
from tools.procgen.tests.coplanar_checks import coplanar_overlaps, describe, mesh_triangles

COCKPIT_GAP_M = 0.001  # faces nearer one plane than this fight at the pilot's eye
AROUND_M = 0.3  # how far round the interior the hull counts as the cockpit's


class CockpitTests(unittest.TestCase):
    def test_the_interior_has_no_faces_in_one_plane(self) -> None:
        mesh = cockpit_interior(ship.STARFURY_COCKPIT, ship.DEFAULT_SPEC.fuselage.eye, ship.STYLE)
        found = coplanar_overlaps(mesh_triangles(mesh), gap_m=COCKPIT_GAP_M)
        self.assertEqual(found, [], describe(found))

    def test_the_interior_shares_no_plane_with_the_hull_round_it(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            placed, offset = ship.centre(ship.build_parts(ship.DEFAULT_SPEC, ship.STYLE, BuildContext(Path(tmp), seed=42),
                                                          ship.DEFAULT_SPACING_M, ship.COCKPIT_SPACING_FACTOR * ship.DEFAULT_SPACING_M))
        drawn = [(p.part.name, p.part.mesh) for p in placed]
        lo, hi = dict(drawn)["cockpit_interior"].bounds()
        self.assertEqual(coplanar.coplanar_overlaps(drawn, lo - AROUND_M, hi + AROUND_M), {})
        fuselage = dict(drawn)["fuselage"]  # its canopy and cabin sides, ahead of the first station
        cockpit = fuselage.face_subset(fuselage.face_centroids()[:, 2] < ship.DEFAULT_SPEC.fuselage.stations[0].z - offset[2])
        both = np.concatenate([mesh_triangles(cockpit), mesh_triangles(dict(drawn)["cockpit_interior"])])
        found = coplanar_overlaps(both, gap_m=COCKPIT_GAP_M)
        self.assertEqual(found, [], describe(found))


class StrutTests(unittest.TestCase):
    def test_no_strut_overlaps_itself(self) -> None:
        for spec in (ship.STARFURY_STRUT, ship.STARFURY_LOWER_STRUT):
            found = coplanar_overlaps(mesh_triangles(sf.fury_strut(spec, ship.STYLE).mesh))
            self.assertEqual(found, [], describe(found))

    def test_a_slotted_cap_covers_its_section_once(self) -> None:
        spec = ship.STARFURY_STRUT
        ring = sf._beam_ring(sf._interp_station(spec.deck, spec.merge_x), sf._interp_station(spec.brace, spec.merge_x), spec.slot_depth)
        flat = ring[:, [2, 1]]
        area = 0.5 * abs(float(np.sum(flat[:, 0] * np.roll(flat[:, 1], -1) - flat[:, 1] * np.roll(flat[:, 0], -1))))
        tris = flat[np.array(sf._ear_cap(ring))]
        u, v = tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]
        covered = 0.5 * float(np.abs(u[:, 0] * v[:, 1] - u[:, 1] * v[:, 0]).sum())
        self.assertAlmostEqual(covered, area, places=6, msg="every triangle inside, none over another")


if __name__ == "__main__":
    unittest.main()
