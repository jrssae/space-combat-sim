"""Every ship that draws main plumes draws one at each nozzle its model shows from astern, in that nozzle's outline, on its middle, and every braking jet
leaves a nozzle that is as wide as its plume (``tools/refview/nozzle_outlines.py``)."""

from __future__ import annotations

import json
import tempfile
import unittest
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
from unittest import mock

import numpy as np

from tools.procgen.core.primitives import box
from tools.procgen.parts.braking_nozzles import BrakingNozzle
from tools.procgen.parts.mouths import mouth, outline
from tools.procgen.styles.ea_civilian import EA_CIVILIAN
from tools.refview import nozzle_outlines as no

SHAPE = 0.84  # how alike a plume's outline and its nozzle's must be at one size, overlap over union: a circle on a two to one slot has 0.6
WIDTH = (0.6, 2.3)  # a plume's width over its throat's: a bell's mouth is up to twice its throat
OFF = 0.2  # how far a plume may stand from its nozzle's middle, in nozzle radii (a cup with a ragged rim, as the Bokmai's, has no sharp middle)
# Ships whose plume is not to copy what the model lights, and why.
KEPT = {
    "isa_victory": "its plume is approved as it is: the rectangle of the plate between the engine's two strips of light",
}
CLOSED, DEEP = 0.95, 0.25  # a braking nozzle's lip runs all round and stands this far ahead of its floor, in nozzle radii
LIP = (0.75, 1.36)  # the lip's radius over the hardpoint's
JET = 1.2  # a braking plume's width over its lip's at most
CLEAR = 0.6  # the share of a braking nozzle's mouth with no hull ahead of it (the Falkosi's booms flare ahead of its own)
# Braking jets of another kind, each with its reason; their plumes are held to the hardpoint's radius instead of a lip.
NO_LIP = {"narn_frazi": "the reference model's toothed round port, flush with the tank's end"}
WIDER = {"ea_thunderbolt": "its large warm braking jets are the maintainer's choice"}


def _report(item: tuple[str, float]) -> no.Report:
    return no.compare(item[0], scale=item[1])


class ModelTests(unittest.TestCase):
    def test_every_plume_has_its_nozzles_outline_and_every_nozzle_its_plume(self) -> None:
        ships = {a: s for a, s in no.ships().items() if a not in KEPT}
        if not ships:
            self.skipTest("no ship is generated (scripts/gen_assets.sh)")
        with ProcessPoolExecutor(max_workers=2) as pool:
            reports = list(pool.map(_report, ships.items()))
        for report in reports:
            with self.subTest(report.asset):
                self.assertEqual(report.bare, [], "a nozzle with no plume: list it in the hardpoints' mouths (parts/mouths.py)")
                for m in report.matches:
                    said = f"{m.plume.name}: {m}"
                    self.assertEqual(m.nozzles, 1, said)
                    self.assertGreaterEqual(m.shape, SHAPE, said)
                    self.assertTrue(WIDTH[0] <= m.size <= WIDTH[1], said)
                    self.assertLessEqual(m.off, OFF, said)

    def test_every_braking_jet_leaves_a_nozzle_no_narrower_than_its_plume(self) -> None:
        ships = no.braking_ships()
        if not ships:
            self.skipTest("no ship is generated (scripts/gen_assets.sh)")
        for asset, scale in ships.items():
            for b in no.brakes(asset, scale=scale):
                with self.subTest(f"{asset} {b.name}"):
                    self.assertGreaterEqual(b.clear, CLEAR, "it burns inside the hull")
                    if asset in NO_LIP:
                        self.assertLessEqual(b.plume, JET)
                        continue
                    self.assertGreaterEqual(b.closed, CLOSED, f"no nozzle: model one (parts/braking_nozzles.py): {b}")
                    self.assertGreaterEqual(b.deep, DEEP, str(b))
                    self.assertTrue(LIP[0] <= b.mouth <= LIP[1], str(b))
                    if asset not in WIDER:
                        self.assertLessEqual(b.width, JET, str(b))


class BrakeTests(unittest.TestCase):
    """The measure itself, on a plate, a nozzle standing on it, half a nozzle, and a nozzle inside a block."""

    def _brake(self, meshes: list, radius: float = 0.3) -> no.Brake:
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder) / "craft"
            root.mkdir()
            points = {"pods": [{"name": "r", "retro": {"position": [1.0, 0.5, -2.0], "radius": radius}}]}
            (root / "hardpoints.json").write_text(json.dumps(points), encoding="utf-8")
            tris = np.concatenate([m.vertices[m.faces] for m in meshes])
            with mock.patch.object(no, "_faces", return_value=(tris, np.array([]))):
                return no.brakes("craft", Path(folder))[0]

    def test_a_modeled_nozzle_passes_and_bare_plate_does_not(self) -> None:
        style = EA_CIVILIAN
        plate = box((2.0, 2.0, 0.2), style.material("hull"), center=(1.0, 0.5, -1.6))
        nozzle = BrakingNozzle((1.0, 0.5, -2.0), 0.3, 0.3).mesh(style)
        good = self._brake([plate, nozzle])
        self.assertGreaterEqual(good.closed, CLOSED)
        self.assertGreaterEqual(good.deep, DEEP)
        self.assertAlmostEqual(good.mouth, 1.0, delta=0.1)
        self.assertLessEqual(good.width, JET)
        self.assertEqual(good.clear, 1.0)
        self.assertLess(self._brake([plate]).closed, 0.1)
        self.assertGreater(self._brake([plate, BrakingNozzle((1.0, 0.5, -2.0), 0.15, 0.3).mesh(style)]).width, 1.5, "a plume wider than its nozzle")
        ahead = box((2.0, 2.0, 0.2), style.material("hull"), center=(1.0, 0.5, -3.0))
        self.assertLess(self._brake([plate, nozzle, ahead]).clear, 0.1)

    def test_the_jets_and_their_widths_are_the_games(self) -> None:
        """As ``ThrusterVisuals.setup``: a pod's own nozzle, or its ports tagged ``retro`` and nothing at the pod."""
        pods = [{"name": n, "retro": {"position": [x, 0.0, -5.0], "radius": 0.1}} for n, x in (("l", -1.0), ("r", 1.0))]
        self.assertEqual([(j[0], round(j[3], 4)) for j in no.jets_of({"pods": pods})], [("l_retro", 0.1053), ("r_retro", 0.1053)])
        port = {"name": "r_brake", "pod": "r", "position": [1.0, 0.0, -5.0], "radius": 0.2, "tags": ["retro"]}
        self.assertEqual([j[0] for j in no.jets_of({"pods": pods, "rcs": [port]})], ["r_brake", "l_retro"])


class OutlineTests(unittest.TestCase):
    def test_the_outlines_are_the_games(self) -> None:
        """The same numbers as ``tests/unit/test_nozzle_mouth.gd``."""
        slot = outline(mouth("slot", (0.0, 0.0, 0.0), (2.0, 0.5), ("r",), corner_m=0.1), 6)
        np.testing.assert_allclose(slot[0], (2.0, 0.4), atol=1e-9)
        np.testing.assert_allclose(slot[5], (1.9, 0.5), atol=1e-9)
        tapered = outline(mouth("slot", (0.0, 0.0, 0.0), (2.0, 0.5), ("r",), corner_m=0.0, taper=0.5), 6)
        np.testing.assert_allclose(tapered[[0, 6]], ((2.0, 1.0 / 3.0), (-2.0, 2.0 / 3.0)), atol=1e-9)
        turned = outline(mouth("slot", (1.0, 0.0, 0.0), (2.0, 0.5), ("r",), corner_m=0.0, taper=0.5, up=(0.0, -1.0, 0.0)), 6)
        np.testing.assert_allclose(turned[0], (-1.0, -1.0 / 3.0), atol=1e-9)

    def test_a_circle_on_a_slot_fails_and_the_slot_itself_does_not(self) -> None:
        x, y = np.meshgrid(np.linspace(-3.0, 3.0, 301), np.linspace(3.0, -3.0, 301))
        slot = outline(mouth("slot", (0.0, 0.0, 0.0), (2.0, 0.7), ("r",), corner_m=0.1))
        mask = (np.abs(x) < 2.0) & (np.abs(y) < 0.7)
        self.assertGreater(no.shape_match(mask, x, y, slot), 0.97)
        self.assertLess(no.shape_match(mask, x, y, outline(mouth("disc", (0.0, 0.0, 0.0), (1.0, 1.0), ("r",)))), 0.65)

    def test_a_ship_with_mouths_draws_only_them(self) -> None:
        pods = [{"name": n, "main": {"position": [x, 0.0, 5.0], "radius": 0.2}} for n, x in (("l", -1.0), ("r", 1.0))]
        self.assertEqual([p.name for p in no.plumes_of({"pods": pods})], ["l", "r"])
        self.assertAlmostEqual(float(np.ptp(no.plumes_of({"pods": pods})[0].outline[:, 0])), 0.8, msg="a small nozzle keeps the Starfury's plume")
        shared = mouth("bell", (0.0, 0.0, 5.0), (0.43, 0.43), ("l", "r"))
        self.assertEqual([p.name for p in no.plumes_of({"pods": pods, "mouths": [shared]})], ["bell"])


if __name__ == "__main__":
    unittest.main()
