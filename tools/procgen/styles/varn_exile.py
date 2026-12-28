"""The exile ship's paint (docs/assets-capital/ships/varn_exile.md): violet-gray hulls and tanks, near-black struts, gun metal with a
breath of green, and pale mint light.

The colors are read off stills that are not in the repository (nothing of them is copied), as sRGB. The show lights the ship in violet, so
the paint is grayer than a still shows it, and bluer than it looks in the game, whose sun is warm.
``capture_albedo`` turns a color seen into the paint that shows it in the game.
"""

from __future__ import annotations

from ..core.color import capture_albedo
from ..core.geometry import Material
from ..core.sheen import Sheen
from ..parts.varn_exile_paint import Lights
from . import Style
from .brakiri import _lin
from .capital import CapitalStyle, PanelMosaic

MINT_SRGB, SOOT_SRGB = 0x9CF2DC, 0x2C2937
WINDOW_SRGB, WINDOW_STRENGTH, SLOT_STRENGTH = 0x74E6CE, 1.1, 1.1  # stronger, the picture burns the mint out to white
BALL_STRENGTH, CAGE_STRENGTH = 2.6, 0.7  # a soft drive: the show's ship has no bright stern
SOOT_SHARE = 0.5
MATTE = Sheen(coat=0.4)
ROUGHNESS = 0.82
# The paints by role: the color seen, and how much brighter than ``capture_albedo`` the paint is (that rule is for a face in full light).
# The dark ones hold more blue than is seen: the warm star's gloss outweighs so dark a paint, and would turn it brown.
GAIN = 1.5
PAINT: dict[str, int] = {
    "hull": 0x606087, "hull_panel": 0x55557A, "tank": 0x535377, "small_tank": 0x474766, "pale": 0x6F6E98, "steel": 0x262A62, "hood": 0x5C7980, "barrel": 0x466064,
    "hull_dark": 0x282836, "nozzle_rim": 0x42415A, "nozzle": 0x262A62,
}  # fmt: skip


def painted(role: str) -> tuple[float, float, float]:
    """A role's paint."""
    r, g, b = (min(1.0, GAIN * v) for v in capture_albedo(PAINT[role]))
    return r, g, b


def lights() -> Lights:
    return Lights(_lin(MINT_SRGB), _lin(WINDOW_SRGB), WINDOW_STRENGTH, SLOT_STRENGTH, BALL_STRENGTH, CAGE_STRENGTH, _lin(SOOT_SRGB), SOOT_SHARE)


def exile_style() -> CapitalStyle:
    """The exile ship's capital style."""
    coat = lambda role, metal=0.1, rough=ROUGHNESS: Material(f"ve_{role}", painted(role), paneled=True, metallic=metal, roughness=rough)  # noqa: E731
    dark = capture_albedo(0x101012)
    materials = {
        **{role: coat(role) for role in ("hull", "hull_panel", "tank", "small_tank", "pale")},
        "hull_dark": coat("hull_dark", 0.15), "steel": coat("steel", 0.2, 0.76), "hood": coat("hood", 0.25, 0.7), "barrel": coat("barrel", 0.35, 0.62),
        "stripe": Material("ve_stripe", painted("pale")), "hazard": Material("ve_hazard", painted("pale")), "hazard_dark": Material("ve_recess", dark, roughness=0.8),
        "canopy_glass": Material("ve_canopy", (0.006, 0.007, 0.009)), "canopy_frame": Material("ve_canopy_frame", painted("steel"), metallic=0.5),
        # The cage, its rods and the ball hold the drive's light.
        "nozzle": Material("ve_nozzle", painted("nozzle"), metallic=0.4, roughness=0.8, drive=True),
        "nozzle_rim": Material("ve_rim", painted("nozzle_rim"), metallic=0.4, roughness=0.8, drive=True),
        "nozzle_throat": Material("ve_throat", dark, metallic=1.0, roughness=0.95, drive=True),
        "bore": Material("ve_bore", dark, roughness=0.95), "gun_glow": Material("ve_gun_glow", dark, roughness=0.95),
        "interior": Material("ve_interior", dark), "rcs": Material("ve_rcs", painted("steel"), metallic=0.35),
    }  # fmt: skip
    style = Style(
        name="varn_exile",
        materials=materials,
        panel_size_m=0.5,
        panel_line_width_m=0.035,
        panel_tint_jitter=0.05,
        edge_wear=0.12,
        streaks=0.05,
        grime=0.06,
        extra={"bare_metal": 0.0, "smudge": 0.08, "smudge_scale_m": 0.8, "speckle": 0.03, "streak_length_m": 0.5, "rivets": 0.0, "mottle": 0.12, "mottle_m": 45.0, "clean_edges": 1.0},
    )
    skin = PanelMosaic(plate_m=(38.0, 16.0), splits=2, tone=0.12, frames_m=38.0, hatches=0.05, patches=0.08, darkest=0.4, tile_soft=0.4)
    return CapitalStyle("varn_exile", style, skin, surface={"sheen": MATTE.to_json()})


__all__ = ["PAINT", "exile_style", "lights", "painted"]
