"""``ea_thunderbolt``'s paint: the white, the red stripes, the gray plates, and the wings' colors on the stripes. Its shape and its
hardpoints are ``test_ea_thunderbolt.py``'s."""

from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

import numpy as np

from tools.procgen.assets import ea_thunderbolt as bolt
from tools.procgen.core import manifest as manifest_io
from tools.procgen.core.context import BuildContext
from tools.procgen.core.image import read_png
from tools.procgen.core.livery import LIVERIES
from tools.procgen.parts import thunderbolt_paint as paint
from tools.procgen.styles.earthforce import EARTHFORCE_FIGHTER
from tools.procgen.tests.test_ea_thunderbolt import MISSING, PODS, SMALL


@unittest.skipIf(MISSING, MISSING)
class ThunderboltPaintTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls._tmp = tempfile.TemporaryDirectory()
        cls.dir_a = Path(cls._tmp.name) / "a"
        bolt.build(BuildContext(cls.dir_a, seed=42, options=SMALL))
        cls.manifest = manifest_io.read_manifest(cls.dir_a)
        cls.placed, cls.offset = bolt.centre(bolt.build_parts(bolt.STYLE, BuildContext(cls.dir_a, seed=42), SMALL["spacing"]))

    @classmethod
    def tearDownClass(cls) -> None:
        cls._tmp.cleanup()

    def test_the_look_is_a_clean_white_with_long_red_stripes(self) -> None:
        style = bolt.STYLE
        white, fleet = np.array(style.material("hull").albedo), np.array(EARTHFORCE_FIGHTER.material("hull").albedo)
        self.assertGreater(float(white.mean()), 1.5 * float(fleet.mean()), "far lighter than the Starfury's fleet gray")
        self.assertTrue(white[2] > white[1] > white[0] and white[2] < 1.5 * white[0], "cool, so the warm sun shows it white, not beige")
        self.assertLess(style.material("canopy_glass").emissive_strength, EARTHFORCE_FIGHTER.material("canopy_glass").emissive_strength)
        self.assertEqual(style.material("nozzle").emissive_strength, 0.0, "no glow at rest")
        marks = paint.markings_for(self.placed, self.offset)
        for pod in PODS:
            self.assertTrue(any(m.kind == "soot" for m in marks[f"pod_{pod}"]) and any(m.kind == "soot" for m in marks[f"tail_{pod}"]), pod)
        up = np.array([[0.0, 1.0, 0.0]])

        def red(part: str, x: float, z: float, y: float = 1.0) -> float:
            at = np.array([[x, y, z]]) - np.asarray(self.offset)
            covers = [m for m in marks[part] if m.kind == "paint" and m.params.get("livery")]
            self.assertTrue(all(m.colour == style.material("stripe").albedo for m in covers), "red")
            return max((float(m.params["cover"](at, up)[0]) for m in covers), default=0.0)

        self.assertEqual(red("pod_ur", 5.0, 7.0), 1.0, "a pod's whole nose")
        self.assertEqual(red("pod_ur", 5.0, 9.0), 0.0)
        self.assertEqual(red("fuselage", 0.0, 1.0), 1.0, "the nose's top")
        self.assertEqual(red("canopy", 0.0, 3.0), 0.0)
        for x, z in ((1.5, 8.42), (2.5, 9.98), (4.2, 9.92)):
            for part in ("wing_ur", "wing_lr"):
                self.assertEqual(red(part, x, z), 1.0, f"{part}: the stripe at x {x}")
                self.assertEqual(red(part[:-1] + "l", -x, z), 1.0, "and on the port side")
        self.assertEqual(red("wing_ur", 2.5, 11.0), 0.0)
        self.assertEqual(red("wing_ur", 3.4, 10.9), 0.0, "the block at the bend stays white")
        self.assertEqual(red("deck_upper", 0.6, 7.7), 1.0, "the stripe turns in over the deck")
        self.assertEqual(red("deck_upper", 0.95, 9.6), 1.0, "a block beside the hatch")
        self.assertEqual(red("deck_upper", 0.95, 9.99), 0.0, "with a gray plate in it")
        for x, z in ((3.25, 13.88), (2.35, 14.42), (1.8, 14.7)):
            self.assertEqual(red("tail_lr", x, z), 1.0, f"the fin's stripe at x {x}")
        self.assertEqual(red("tail_ur", 5.03, 12.6, y=2.36), 1.0, "the engine's collar behind the pod")
        self.assertEqual(red("tail_ur", 5.03, 13.2, y=2.36), 0.0, "and the bare bell behind it")

    def test_a_wings_livery_is_the_color_of_the_ships_own_stripes(self) -> None:
        section = self.manifest["mesh"]["livery"]
        self.assertEqual({name: stripes for name, stripes in section["patterns"].items()}, {"plain": [], "stripe": []}, "no Starfury pattern")
        self.assertEqual(section["stripe_paint"], [round(c, 5) for c in bolt.STYLE.material("stripe").albedo])
        self.assertEqual(set(section["liveries"]), set(LIVERIES), "every wing a Starfury has")
        self.assertTrue(all(row["pattern"] == "stripe" and row["numbers"] for row in section["liveries"].values()))
        self.assertEqual(section["fallback"]["patterns"], ["stripe"])
        player = {"wing": "alpha", "number": 1}
        self.assertEqual(section["player"], player, "Alpha's by default")
        for name, livery in LIVERIES.items():
            np.testing.assert_allclose(section["liveries"][name]["primary"], livery.linear("primary"), atol=1e-5,
                                       err_msg=f"{name}: the color its Starfuries wear")
        white = np.array(bolt.STYLE.material("hull").albedo)
        plain = section["plain"]
        self.assertEqual((plain["pattern"], plain["numbers"]), ("stripe", []), "in no wing: the stripes painted over, and no number")
        np.testing.assert_allclose(plain["primary"], white, atol=1e-5)
        for row in [*section["liveries"].values(), *section["fallback"]["palettes"]]:
            color = np.array(row["primary"])
            self.assertTrue(float(color.mean()) < 0.7 * float(white.mean()) or float(np.ptp(color)) > 0.1, f"{color} shows on the white hull")
        self.assertEqual(paint.stripe_color((230.0, 230.0, 222.0), (44.0, 46.0, 50.0)), (44.0, 46.0, 50.0), "white gives way to its second color")

    def test_the_paint_mask_is_the_red_and_nothing_else(self) -> None:
        for name in ("ea_thunderbolt_albedo.png", "ea_thunderbolt_albedo_low.png"):
            image = read_png(self.dir_a / name).astype(float)
            rgb, mask = image[..., :3], image[..., 3]
            self.assertIn("compress/high_quality=true", (self.dir_a / f"{name}.import").read_text(encoding="utf-8"), name)
            on, off = mask > 250.0, mask < 5.0
            self.assertGreater(float(on.mean()), 0.02, name)
            self.assertGreater(float((rgb[on][:, 0] > 2.0 * rgb[on][:, 1]).mean()), 0.99, f"{name}: red under the mask")
            self.assertLess(float((rgb[off][:, 0] > 2.0 * rgb[off][:, 1] + 10.0).mean()), 0.001, f"{name}: none outside it")


if __name__ == "__main__":
    unittest.main()
