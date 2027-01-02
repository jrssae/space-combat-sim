"""Asset registry: one entry per buildable asset id.

To add an asset, create ``assets/<asset_id>.py`` exposing ``build(ctx: BuildContext) ->
AssetOutputs`` and register it below (see tools/procgen/README.md).
"""

from __future__ import annotations

from collections.abc import Callable

from ..core.context import AssetOutputs, BuildContext
from . import app_icon, asteroids, babylon5_station_ref, brakiri_avioki, brakiri_bokmai, brakiri_falkosi, capital_test_cruiser
from . import cargo_pod_craft, centauri_blockade_platform, centauri_brezebel, centauri_primus, centauri_primus_driver, centauri_sentri, centauri_shuttle, centauri_station, centauri_vorchan, drakh_carrier, drakh_raider, drazi_sky_serpent
from . import drazi_sunhawk
from . import drazi_warbird
from . import drazi_stormfalcon
from . import docking_collar
from . import ea_aegis, ea_asimov, ea_asteroid_base, ea_asteroid_colony, ea_earthforce_one, ea_explorer, ea_hyperion, ea_mining_transport, ea_nova, ea_omega, ea_shuttles, ea_survey_shuttle, ea_thunderbolt, ea_warlock, ea_work_ships
from . import grid_heavy_cannon, grid_heavy_turret, grid_interceptor_turret, grid_ramp_deck, grid_rapid_gun, grid_small_turret
from . import grid_interceptor_battery, io_transfer_station, isa_victory, isa_whitestar, jumpgate, planet, saturn_bait_turrets, saturn_family, skylark_transport
from . import maintenance_bot, minbari_flyer, minbari_nial, minbari_sharlin, narn_defense_platform, narn_frazi, narn_gquan, narn_jadul, narn_jastat, narn_transport, nav_buoy, organic_test_hull
from . import raider_fighter, raider_strike_carrier, shadow_battlecrab, shadow_fighter, shadow_scout
from . import sfx_combat, sfx_picks, sfx_ui, sky_default, space_mines
from . import starfury_aurora, varn_exile, vorlon_destroyer, vorlon_fighter, vorlon_heavy_cruiser, vree_xill

ASSETS: dict[str, Callable[[BuildContext], AssetOutputs]] = {
    "app_icon": app_icon.build,
    "asteroids": asteroids.build,
    "babylon5_station_ref": babylon5_station_ref.build,
    "brakiri_avioki": brakiri_avioki.build,
    "brakiri_bokmai": brakiri_bokmai.build,
    "brakiri_falkosi": brakiri_falkosi.build,
    "capital_test_cruiser": capital_test_cruiser.build,
    "cargo_pod_craft": cargo_pod_craft.build,
    "centauri_blockade_platform": centauri_blockade_platform.build,
    "centauri_blockade_platform_ring": centauri_blockade_platform.build_ring,
    "centauri_brezebel": centauri_brezebel.build,
    "centauri_sentri": centauri_sentri.build,
    "centauri_shuttle": centauri_shuttle.build,
    "centauri_primus": centauri_primus.build,
    "centauri_primus_big_turret": centauri_primus.build_big_turret,
    "centauri_primus_driver": centauri_primus_driver.build,
    "centauri_primus_small_turret": centauri_primus.build_small_turret,
    "centauri_station": centauri_station.build,
    "centauri_vorchan": centauri_vorchan.build,
    "centauri_vorchan_ii": centauri_vorchan.build_ii,
    "docking_collar": docking_collar.build,
    "drakh_raider": drakh_raider.build,
    "drakh_carrier": drakh_carrier.build,
    "drakh_carrier_pod_bow": drakh_carrier.build_pod_bow,
    "drakh_carrier_pod_stern_lower": drakh_carrier.build_pod_stern_lower,
    "drakh_carrier_pod_stern_upper": drakh_carrier.build_pod_stern_upper,
    "drazi_sky_serpent": drazi_sky_serpent.build,
    "drazi_sunhawk": drazi_sunhawk.build,
    "drazi_warbird": drazi_warbird.build,
    "drazi_stormfalcon": drazi_stormfalcon.build,
    "ea_atmo_shuttle": ea_shuttles.build_atmo,
    "ea_construction_tender": ea_work_ships.build_tender,
    "ea_earthforce_one": ea_earthforce_one.build,
    "ea_explorer": ea_explorer.build,
    "ea_hyperion": ea_hyperion.build,
    "ea_hyperion_cannon": ea_hyperion.build_cannon,
    "ea_hyperion_dome_small": ea_hyperion.build_dome_small,
    "ea_hyperion_dome_deck": ea_hyperion.build_dome_deck,
    "ea_hyperion_dome_flank": ea_hyperion.build_dome_flank,
    "ea_aegis": ea_aegis.build,
    "ea_aegis_pod": ea_aegis.build_pod,
    "ea_aegis_turret": ea_aegis.build_turret,
    "ea_asimov": ea_asimov.build,
    "ea_asteroid_base": ea_asteroid_base.build,
    "ea_asteroid_base_turret": ea_asteroid_base.build_turret,
    "ea_asteroid_colony": ea_asteroid_colony.build,
    "ea_asteroid_colony_turret": ea_asteroid_colony.build_turret,
    "ea_mining_transport": ea_mining_transport.build,
    "ea_nova": ea_nova.build,
    "ea_nova_hangar_pair": ea_nova.build_hangar_pair,
    "ea_nova_interceptor_pair": ea_nova.build_interceptor_pair,
    "ea_nova_swivel_pair": ea_nova.build_swivel_pair,
    "ea_omega": ea_omega.build,
    "ea_omega_turret_r": ea_omega.build_turret_r,
    "ea_omega_turret_l": ea_omega.build_turret_l,
    "ea_panama": ea_work_ships.build_panama,
    "ea_warlock": ea_warlock.build,
    "ea_warlock_big_turret": ea_warlock.build_big_turret,
    "ea_warlock_torpedo": ea_warlock.build_torpedo,
    "ea_warlock_small_turret_l": ea_warlock.build_small_turret_l,
    "ea_warlock_small_turret_r": ea_warlock.build_small_turret_r,
    "ea_shuttle": ea_shuttles.build_shuttle,
    "ea_survey_shuttle": ea_survey_shuttle.build,
    "ea_thunderbolt": ea_thunderbolt.build,
    "grid_heavy_cannon": grid_heavy_cannon.build,
    "grid_heavy_turret": grid_heavy_turret.build,
    "grid_interceptor_battery": grid_interceptor_battery.build,
    "grid_interceptor_turret": grid_interceptor_turret.build,
    "grid_ramp_deck": grid_ramp_deck.build,
    "grid_rapid_gun": grid_rapid_gun.build,
    "grid_small_turret": grid_small_turret.build,
    "io_transfer_station": io_transfer_station.build,
    "isa_victory": isa_victory.build,
    "isa_victory_turret": isa_victory.build_turret,
    "isa_whitestar": isa_whitestar.build,
    "jumpgate": jumpgate.build,
    "maintenance_bot": maintenance_bot.build,
    "minbari_flyer": minbari_flyer.build,
    "minbari_nial": minbari_nial.build,
    "minbari_sharlin": minbari_sharlin.build,
    "narn_defense_platform": narn_defense_platform.build,
    "narn_defense_platform_guns": narn_defense_platform.build_guns,
    "narn_frazi": narn_frazi.build,
    "narn_gquan": narn_gquan.build,
    "narn_jadul": narn_jadul.build,
    "narn_jadul_turret": narn_jadul.build_turret,
    "narn_jastat": narn_jastat.build,
    "narn_jastat_turret": narn_jastat.build_turret,
    "narn_transport": narn_transport.build,
    "nav_buoy": nav_buoy.build,
    "organic_test_hull": organic_test_hull.build,
    "raider_fighter": raider_fighter.build,
    "raider_strike_carrier": raider_strike_carrier.build,
    "shadow_battlecrab": shadow_battlecrab.build,
    "shadow_battlecrab_1500": shadow_battlecrab.build_1500,
    "shadow_battlecrab_2000": shadow_battlecrab.build_2000,
    "shadow_fighter": shadow_fighter.build,
    "shadow_scout": shadow_scout.build,
    "sfx_combat": sfx_combat.build,
    "sfx_picks": sfx_picks.build,
    "sfx_ui": sfx_ui.build,
    "sky_default": sky_default.build,
    "space_mines": space_mines.build,
    "skylark_transport": skylark_transport.build,
    "starfury_aurora": starfury_aurora.build,
    "varn_exile": varn_exile.build,
    "vorlon_destroyer": vorlon_destroyer.build,
    "vorlon_fighter": vorlon_fighter.build,
    "vree_xill": vree_xill.build,
    "vorlon_heavy_cruiser": vorlon_heavy_cruiser.build,
    **saturn_family.BUILDERS,
    **saturn_bait_turrets.BUILDERS,
    **planet.BUILDERS,
}

# Assets built from a source that may be missing here (a Git LFS file not fetched) or that another build leaves, each with what says why it is left out here (an
# empty string: it is not). ``list`` and ``build all`` leave such an asset out and say so; building it by name still tries.
NEEDS_SOURCE: dict[str, Callable[[], str]] = {
    "babylon5_station_ref": babylon5_station_ref.missing,
    "brakiri_avioki": brakiri_avioki.missing,
    "brakiri_falkosi": brakiri_falkosi.missing,
    "centauri_primus": centauri_primus.missing,
    "centauri_primus_big_turret": centauri_primus.missing,
    "centauri_primus_driver": centauri_primus_driver.missing,
    "centauri_primus_small_turret": centauri_primus.missing,
    "centauri_sentri": centauri_sentri.missing,
    "centauri_station": centauri_station.missing,
    "centauri_vorchan": centauri_vorchan.missing,
    "centauri_vorchan_ii": centauri_vorchan.missing,
    "drakh_raider": drakh_raider.missing,
    "drazi_sunhawk": drazi_sunhawk.missing,
    "drazi_warbird": drazi_warbird.missing,
    "drazi_stormfalcon": drazi_stormfalcon.missing,
    "ea_earthforce_one": ea_earthforce_one.missing,
    "ea_explorer": ea_explorer.missing,
    "ea_asimov": ea_asimov.missing,
    "ea_asteroid_base": ea_asteroid_base.missing,
    "ea_asteroid_colony": ea_asteroid_colony.missing,
    "drakh_carrier": drakh_carrier.missing,
    "drakh_carrier_pod_bow": drakh_carrier.missing,
    "drakh_carrier_pod_stern_lower": drakh_carrier.missing,
    "drakh_carrier_pod_stern_upper": drakh_carrier.missing,
    "ea_mining_transport": ea_mining_transport.missing,
    "ea_nova": ea_nova.missing,
    "ea_survey_shuttle": ea_survey_shuttle.missing,
    "isa_victory": isa_victory.missing,
    "isa_victory_turret": isa_victory.missing,
    "ea_thunderbolt": ea_thunderbolt.missing,
    "ea_warlock": ea_warlock.missing,
    "ea_warlock_big_turret": ea_warlock.missing,
    "ea_warlock_torpedo": ea_warlock.missing,
    "ea_warlock_small_turret_l": ea_warlock.missing,
    "ea_warlock_small_turret_r": ea_warlock.missing,
    "isa_whitestar": isa_whitestar.missing,
    "minbari_nial": minbari_nial.missing,
    "minbari_sharlin": minbari_sharlin.missing,
    "narn_frazi": narn_frazi.missing,
    "narn_gquan": narn_gquan.missing,
    "narn_jastat": narn_jastat.missing,
    "raider_fighter": raider_fighter.missing,
    "raider_strike_carrier": raider_strike_carrier.missing,
    "shadow_battlecrab": shadow_battlecrab.missing,
    "shadow_battlecrab_1500": shadow_battlecrab.missing,
    "shadow_battlecrab_2000": shadow_battlecrab.missing,
    "shadow_fighter": shadow_fighter.missing,
    "shadow_scout": shadow_scout.missing,
    "varn_exile": varn_exile.missing,
    "vorlon_destroyer": vorlon_destroyer.missing,
    "vorlon_fighter": vorlon_fighter.missing,
    "vree_xill": vree_xill.missing,
    "vorlon_heavy_cruiser": vorlon_heavy_cruiser.missing,
}


def buildable() -> tuple[list[str], dict[str, str]]:
    """The assets this machine can build, sorted, and why each of the others cannot be."""
    left_out = {a: reason for a, check in NEEDS_SOURCE.items() if a in ASSETS and (reason := check())}
    return sorted(a for a in ASSETS if a not in left_out), left_out


# Assets whose bake needs the machine's memory to itself (the big capitals' atlases peak near 7 GB): with --jobs
# they are built after the pool, one at a time, so a 16 GB machine never holds them beside other bakes.
BUILD_ALONE: frozenset[str] = frozenset({"centauri_primus", "centauri_primus_driver", "centauri_station", "drakh_carrier", "drazi_stormfalcon", "ea_asimov", "ea_earthforce_one", "ea_explorer", "ea_hyperion", "ea_mining_transport", "ea_nova", "ea_omega", "ea_warlock", "io_transfer_station", "isa_victory", "isa_whitestar", "minbari_sharlin", "narn_gquan", "narn_jadul", "narn_jastat", "organic_test_hull",
                                    "shadow_battlecrab", "shadow_battlecrab_1500", "shadow_battlecrab_2000"})

# Each heavy asset's measured peak memory in MB (M10-T21: one build alone, /usr/bin/time, 4 096 px atlases), so ``--jobs`` only
# starts builds that fit the memory left: CI's 16 GB runner was killed running two 6 GB bakes beside each other.
PEAK_MB: dict[str, int] = {
    "babylon5_station_ref": 3000, "brakiri_avioki": 4900, "varn_exile": 7500, "vree_xill": 5000, "centauri_station": 8200, "centauri_primus": 5500, "centauri_primus_driver": 5700, "centauri_vorchan": 5400, "centauri_vorchan_ii": 5400,
    "brakiri_falkosi": 2000, "drakh_raider": 4500, "drazi_sunhawk": 4500, "drazi_warbird": 4500, "drazi_stormfalcon": 6500, "drakh_carrier": 9400, "minbari_sharlin": 5500, "io_transfer_station": 6000, "isa_victory": 7000, "isa_whitestar": 6100, "shadow_battlecrab": 5300, "shadow_battlecrab_1500": 5300, "shadow_battlecrab_2000": 5300, "narn_gquan": 6700, "narn_jadul": 7000, "narn_jastat": 7000, "ea_earthforce_one": 5000, "ea_explorer": 7500, "ea_asimov": 5300, "ea_mining_transport": 5500, "ea_hyperion": 7200, "ea_nova": 5900, "ea_nova_hangar_pair": 1700, "ea_nova_interceptor_pair": 1700,
    "ea_nova_swivel_pair": 1700, "ea_omega": 6200, "ea_panama": 6500, "ea_warlock": 6300,
    "raider_strike_carrier": 7400, "organic_test_hull": 4100, "epsilon_iii": 2300, "gamma_leporis_ii": 2300,
    "ea_thunderbolt": 2200, "starfury_aurora": 1900, "ea_shuttle": 1900, "capital_test_cruiser": 1800,
    "skylark_transport": 1800, "ea_construction_tender": 1700, "saturn_4_tanker": 1700, "saturn_8_tanker": 1700,
    "saturn_4_transport": 1700, "saturn_4_bait": 1700, "saturn_bait_pod_turret": 1700, "saturn_bait_interceptor": 1700, "saturn_8_transport": 1700, "grid_heavy_cannon": 1700, "raider_fighter": 1700,
    "narn_transport": 1600, "saturn_3_freighter": 1600, "grid_interceptor_battery": 1500,
    "grid_heavy_turret": 1700, "grid_interceptor_turret": 1700, "grid_ramp_deck": 1300, "grid_rapid_gun": 1700, "grid_small_turret": 1700,
    "ea_aegis": 3000, "centauri_blockade_platform": 1500, "narn_defense_platform": 1500, "narn_defense_platform_guns": 1500, "centauri_brezebel": 1400, "jumpgate": 1300, "ea_atmo_shuttle": 1300, "brakiri_bokmai": 1300,
}
DEFAULT_PEAK_MB = 1300  # an asset not measured yet: about the lighter textured hulls
