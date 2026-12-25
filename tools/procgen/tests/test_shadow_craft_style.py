"""The Shadow craft's skin numbers: no light of the drive, a wide clear middle in the pilot's view, and a violet net."""

import dataclasses
import unittest
from pathlib import Path

from tools.procgen.styles import shadow_craft
from tools.procgen.styles.shadow_battlecrab import SKIN


class ShadowCraftStyle(unittest.TestCase):
    def test_the_skin_has_no_light_for_the_drive(self) -> None:
        names = [field.name for field in dataclasses.fields(shadow_craft.CraftSkin)]
        self.assertEqual([name for name in names if name.startswith("drive")], [])

    def test_the_pilots_view_is_clear_to_25_degrees_and_a_tenth_opaque_from_40(self) -> None:
        skins = [value for value in vars(shadow_craft).values() if isinstance(value, shadow_craft.CraftSkin)]
        self.assertGreater(len(skins), 0)
        for skin in skins:
            self.assertEqual((skin.inside_clear, skin.inside_clear_deg), (0.0, 25.0))
            self.assertEqual((skin.inside_opacity, skin.inside_full_deg), (0.10, 40.0))

    def test_the_nets_are_violet_and_darker_than_the_shine(self) -> None:
        for skin in (shadow_craft.FIGHTER, shadow_craft.SCOUT):
            red, green, blue = skin.web_colour
            self.assertLess(green, red)
            self.assertLess(red, blue)
            self.assertLess(max(skin.web_colour), 0.02)

    def test_only_the_fighters_shine_turns_to_pearl(self) -> None:
        self.assertGreater(shadow_craft.FIGHTER.pearl, 0.0)
        self.assertNotIn("pearl", shadow_craft.SCOUT.to_json())
        self.assertNotIn("pearl", SKIN.to_json())
        shader = Path(__file__).resolve().parents[3] / "assets/shaders/hull_shadow_skin.gdshaderinc"
        self.assertIn("uniform float pearl = 0.0;", shader.read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
