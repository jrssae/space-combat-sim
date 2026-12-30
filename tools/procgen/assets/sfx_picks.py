"""``sfx_picks``: the sounds picked by ear for the ships, weapons, engines, jump points, bays and menus. Each is a committed source
file (``tools/procgen/sources/sound_picks/``, whose README says where it comes from), brought to the reference loudness and
changed in no other way. Most are clips of the show: they are not the project's own work and its license does not cover them
(``docs/third-party.md``), so they are kept in this one set.

The manifest has ``kind`` ``audio`` and a ``sounds`` object, with loop points for the engines and a jump point held open.
"""

from __future__ import annotations

from ..core import loudness
from ..core.context import AssetOutputs, BuildContext
from ..core.source_sounds import PICKS_DIR, source

ASSET_ID = "sfx_picks"
GENERATOR_VERSION = 1

LOOPS = (
    "engine_capital_burning", "engine_falkosi", "engine_frazi", "engine_freighter", "engine_gravitic_large",
    "engine_gravitic_medium", "engine_gravitic_small", "engine_maneuvering_jets", "engine_minbari_fighter", "engine_raider_fighter",
    "engine_sentri", "engine_shadow_battlecrab", "engine_shadow_fighter", "engine_shuttle", "engine_sky_serpent_vorlon_fighter",
    "engine_starfury", "engine_victory", "engine_whitestar", "jump_point_held_open",
)  # fmt: skip
ONE_SHOTS = (
    "claw_grip", "claw_release", "cobra_bay_arm_retracts", "cobra_bay_doors_close", "cobra_bay_doors_open",
    "cobra_bay_fighter_launch", "drakh_beam", "drakh_pulse_gun", "drazi_beam", "earth_beam", "exile_heavy_plasma_gun",
    "exile_light_gun", "explosion", "explosion_capital", "frazi_gun", "freighter_turret_gun", "hangar_bay_doors",
    "hangar_fighter_launch", "hit_hull", "hyperion_heavy_plasma_gun", "hyperspace_enter", "hyperspace_leave", "interceptor_fire",
    "jump_point_close", "jump_point_open", "jumpgate_lights", "mass_driver_charge", "minbari_fighter_gun", "missile_launch",
    "narn_heavy_laser", "narn_particle_gun", "nova_pulse_gun", "omega_heavy_gun", "primus_gun", "raider_fighter_gun",
    "shadow_fighter_gun", "shadow_scout_gun", "shadow_slicer_beam", "sharlin_beam", "sky_serpent_gun", "station_grid_heavy_gun",
    "station_grid_light_gun", "target_blip", "ui_accept", "ui_back", "ui_move", "victory_fusion_beam", "victory_main_gun_charge",
    "victory_main_gun_fire", "vorchan_gun", "vorlon_fighter_gun", "vorlon_lightning_beam", "warlock_beam", "warlock_railgun",
    "warning_beep", "whitestar_neutron_laser", "whitestar_pulse_gun", "xill_gun",
)  # fmt: skip

SOUNDS = {name: source(name, PICKS_DIR) for name in LOOPS + ONE_SHOTS}


def build(ctx: BuildContext) -> AssetOutputs:
    """Write every pick into ``ctx.out_dir`` at the reference loudness (``loudness.TARGET_LUFS``)."""
    return loudness.write_sound_set(ctx, ASSET_ID, GENERATOR_VERSION, SOUNDS, LOOPS)
