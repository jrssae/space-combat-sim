"""The Shadow craft's skin numbers: no light of the drive, and a wide clear middle in the pilot's view."""

import dataclasses
import unittest

from tools.procgen.styles import shadow_craft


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


if __name__ == "__main__":
    unittest.main()
