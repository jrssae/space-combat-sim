"""The small modeled nozzle of a braking jet (``parts/braking_nozzles.py``): a closed hollow in the ship's own paint, dark at rest."""

from __future__ import annotations

import unittest

import numpy as np

from tools.procgen.assets import centauri_brezebel, centauri_shuttle, ea_shuttles, ea_survey_shuttle, ea_work_ships
from tools.procgen.parts import centauri_sentri_hull, narn_transport, raider_fighter_hull, saturn
from tools.procgen.parts.braking_nozzles import BrakingNozzle, DrumNozzle
from tools.procgen.styles.centauri import CENTAURI
from tools.procgen.styles.centauri_sentri import SENTRI
from tools.procgen.styles.ea_civilian import EA_CIVILIAN
from tools.procgen.styles.narn import NARN
from tools.procgen.styles.raider import FIGHTER


class BrakingNozzleTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.found = cls.nozzles()

    @staticmethod
    def nozzles() -> dict:
        craft = {c.asset_id: c for c in (ea_shuttles.SHUTTLE, ea_shuttles.ATMO, ea_survey_shuttle.SURVEY, ea_work_ships.PANAMA, centauri_shuttle.CRAFT)}
        out = {name: (c.brake, c.look.style) for name, c in craft.items()}
        out |= {"narn_transport": (narn_transport.BRAKE, NARN), "raider_fighter": (raider_fighter_hull.BRAKE, FIGHTER), "saturns": (saturn.BRAKE, EA_CIVILIAN)}
        out |= {f"centauri_sentri {k}": (brake, SENTRI) for k, brake in enumerate(centauri_sentri_hull.BRAKES)}
        spec = centauri_brezebel.DEFAULT_SPEC
        parts = {p.part.name: p.part for p in centauri_brezebel.assemble(spec, CENTAURI)}
        out["centauri_brezebel"] = (centauri_brezebel.brake(spec, parts), CENTAURI)
        return out

    def test_the_bore_is_dark_and_the_paint_the_ships_own(self) -> None:
        for name, (brake, style) in self.found.items():
            for role in (brake.housing, brake.bell, brake.bore):
                material = style.material(role)
                self.assertEqual(max(material.emissive), 0.0, f"{name}: {role} shines at rest")
                self.assertFalse(material.drive, f"{name}: {role} burns with the main engines")

    def test_the_pair_mirrors_and_opens_ahead(self) -> None:
        for name, (brake, style) in self.found.items():
            right, left = brake.parts(style, "hull_r")
            self.assertEqual((right.group, left.group), ("hull_r", "hull_l"), name)
            np.testing.assert_allclose(left.mesh.vertices * (-1.0, 1.0, 1.0), right.mesh.vertices, atol=1e-12, err_msg=name)
            self.assertAlmostEqual(float(right.mesh.vertices[:, 2].min()), brake.at[2], places=9, msg=f"{name}: nothing of it ahead of its mouth")
            bore = right.mesh.vertices[right.mesh.faces[right.mesh.face_material == right.mesh.material_index(style.material(brake.bore).name)]]
            self.assertAlmostEqual(float(bore[:, :, 2].max()), brake.at[2] + brake.deep * brake.radius, places=9, msg=f"{name}: its floor")
            normal = np.cross(bore[:, 1] - bore[:, 0], bore[:, 2] - bore[:, 0])
            self.assertLessEqual(float(normal[:, 2].max()), 1e-9, f"{name}: its inside is seen from ahead")

    def test_the_hardpoint_is_the_mouth(self) -> None:
        brake = BrakingNozzle((2.0, 0.5, -3.0), 0.25, 1.0)
        port = brake.hardpoint(-1.0, np.array([0.0, 0.5, 4.0]))
        self.assertEqual(port, {"position": [-2.0, 0.0, -7.0], "exhaust": [0.0, 0.0, -1.0], "radius": 0.25})
        self.assertEqual(brake.port, (2.0, 0.5, -3.0, 0.25))

    def test_a_hulls_nozzles_weigh_nothing(self) -> None:
        for part in DrumNozzle((2.0, 0.0, 0.0), 0.5, 0.0, drum_r=1.0).hull_parts(EA_CIVILIAN, "bow", np.zeros(3)):
            self.assertEqual(len(part.points), 0)


if __name__ == "__main__":
    unittest.main()
