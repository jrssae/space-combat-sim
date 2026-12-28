# Ship catalogue

Generated from `data/ships/catalogue.json`, each type's `ShipSpec` and its generated manifest and hardpoints by
`ShipCatalogDoc` (M10-T61). Do not edit by hand: after a change run `scripts/gen_assets.sh` (if a hull changed) and
`scripts/gen_ship_catalog.sh`. `tests/unit/test_ship_catalog_doc.gd` fails while this page is stale.

Adding a hull: one entry in the catalogue (keys in `src/game/ship_catalog_data.gd`) and one `ShipSpec` `.tres` in
`assets/ships/`. Scenarios name ships by `id`; never rename one (recordings and saved careers hold them).

## Hulls

| id | faction | role | size L x W x H (m) | hull points | weapons | jump capable | carries fighters |
|---|---|---|---|---|---|---|---|
| `starfury_aurora` | earth_alliance | fighter | 9.8 x 15.4 x 7.5 | 300 | fixed `pulse_cannon_ef` | no | no |
| `starfury_ally` | earth_alliance | fighter | 9.8 x 15.4 x 7.5 | 300 | fixed `pulse_cannon_ef` | no | no |
| `raider_fighter` | raiders | fighter | 16.0 x 34.7 x 3.3 | 60 | fixed `raider_plasma` | no | no |
| `saturn_3_freighter` | earth_alliance | civilian | 96.8 x 94.9 x 35.8 | 640 | none | no | no |
| `saturn_4_transport` | earth_alliance | civilian | 158.5 x 106.2 x 25.2 | 540 | none | no | no |
| `saturn_4_tanker` | earth_alliance | civilian | 158.5 x 50.6 x 31.6 | 440 | none | no | no |
| `saturn_8_transport` | earth_alliance | civilian | 258.5 x 106.2 x 24.7 | 715 | none | no | no |
| `saturn_8_tanker` | earth_alliance | civilian | 258.5 x 51.3 x 31.3 | 380 | none | no | no |
| `skylark_transport` | earth_alliance | civilian | 60.0 x 40.2 x 10.3 | 440 | none | no | no |
| `narn_transport` | narn | civilian | 70.0 x 46.0 x 18.1 | 340 | none | no | no |
| `centauri_brezebel` | centauri | civilian | 60.0 x 39.1 x 25.4 | 300 | none | no | no |
| `brakiri_bokmai` | brakiri | civilian | 80.0 x 31.6 x 30.9 | 330 | turrets `turret_light_brakiri` | no | no |
| `raider_strike_carrier` | raiders | capital (strike_carrier) | 293.2 x 224.2 x 221.2 | 11000 | none | yes | yes (18 cradles) |
| `capital_test_cruiser` | earth_alliance | capital (cruiser) | 300.0 x 60.0 x 45.6 | 20000 | none | yes | no |
| `ea_omega` | earth_alliance | capital (destroyer) | 1714.3 x 272.5 x 619.6 | 30000 | none | yes | no |
| `ea_nova` | earth_alliance | capital (dreadnought) | 1455.0 x 275.4 x 432.1 | 37000 | none | no | no |
| `ea_hyperion` | earth_alliance | capital (destroyer) | 1188.1 x 307.8 x 340.6 | 17000 | none | yes | no |
| `ea_explorer` | earth_alliance | capital (dreadnought) | 6103.0 x 845.6 x 2525.8 | 60000 | none | yes | no |
| `ea_aegis` | earth_alliance | platform (cruiser) | 219.4 x 347.8 x 378.0 | 10000 | none | no | no |
| `ea_warlock` | earth_alliance | capital (dreadnought) | 1992.5 x 576.3 x 319.5 | 53000 | none | yes | no |
| `ea_asimov` | earth_alliance | capital (cruiser, civilian) | 600.0 x 347.4 x 347.4 | 9000 | none | no | no |
| `io_transfer_station` | earth_alliance | station (station, civilian) | 178.0 x 422.7 x 421.9 | 10000 | none | no | no |
| `ea_mining_transport` | earth_alliance | capital (cruiser, civilian) | 632.4 x 347.4 x 347.4 | 9000 | none | no | no |
| `ea_asteroid_base` | earth_alliance | station (station) | 157.4 x 185.1 x 168.1 | 14000 | none | no | no |
| `ea_asteroid_colony` | earth_alliance | station (station, civilian) | 136.1 x 185.1 x 168.1 | 7000 | none | no | no |
| `ea_earthforce_one` | earth_alliance | capital (cruiser, civilian) | 410.0 x 442.6 x 442.6 | 9000 | none | no | no |
| `ea_shuttle` | earth_alliance | civilian | 38.0 x 18.8 x 10.7 | 400 | none | no | no |
| `ea_atmo_shuttle` | earth_alliance | civilian | 29.0 x 51.6 x 9.7 | 300 | none | no | no |
| `ea_survey_shuttle` | earth_alliance | civilian | 47.5 x 27.3 x 22.5 | 400 | none | no | no |
| `ea_panama` | earth_alliance | civilian | 121.6 x 30.3 x 19.9 | 185 | none | no | no |
| `ea_construction_tender` | earth_alliance | civilian | 8.0 x 11.2 x 3.8 | 50 | none | no | no |
| `starfury_renegade` | renegades | fighter | 9.8 x 15.4 x 7.5 | 300 | fixed `pulse_cannon_ef` | no | no |
| `ea_thunderbolt` | earth_alliance | fighter | 15.5 x 11.7 x 6.2 | 330 | fixed `thunderbolt_guns` | no | no |
| `centauri_shuttle` | centauri | civilian | 36.0 x 52.0 x 13.5 | 250 | none | no | no |
| `minbari_flyer` | minbari | civilian | 40.0 x 18.4 x 8.2 | 300 | fixed `minbari_flyer_plasma` | no | no |
| `narn_frazi` | narn | fighter | 22.0 x 11.0 x 4.6 | 420 | fixed `frazi_gun` | no | no |
| `centauri_sentri` | centauri | fighter | 15.5 x 25.0 x 6.6 | 430 | fixed `sentri_gun` | no | no |
| `minbari_nial` | minbari | fighter | 16.0 x 7.4 x 6.9 | 380 | fixed `nial_fusion` | no | no |
| `drazi_sky_serpent` | drazi | fighter | 19.1 x 13.1 x 4.7 | 300 | fixed `sky_serpent_gun` | no | no |
| `brakiri_falkosi` | brakiri | fighter | 15.0 x 12.1 x 8.7 | 220 | fixed `falkosi_bolt` | no | no |
| `vorlon_fighter` | vorlons | fighter | 36.0 x 26.1 x 26.0 | 600 | fixed `vorlon_fighter_lance` | no | no |
| `shadow_fighter` | shadows | fighter | 40.0 x 23.1 x 10.2 | 400 | fixed `shadow_fighter_ball` | no | no |
| `centauri_vorchan` | centauri | capital (cruiser) | 303.9 x 392.4 x 253.6 | 9000 | none | no | no |
| `centauri_vorchan_ii` | centauri | capital (cruiser) | 607.9 x 784.7 x 507.2 | 16200 | none | yes | no |
| `centauri_blockade_platform` | centauri | platform (platform) | 96.3 x 80.4 x 102.5 | 2100 | none | no | no |
| `centauri_primus` | centauri | capital (destroyer) | 1670.0 x 935.1 x 299.3 | 44000 | none | yes | no |
| `centauri_primus_driver` | centauri | capital (destroyer) | 1670.0 x 935.1 x 299.3 | 47000 | none | yes | no |
| `minbari_sharlin` | minbari | capital (destroyer) | 1600.0 x 557.4 x 1952.1 | 90000 | none | yes | no |
| `narn_defense_platform` | narn | platform (platform) | 36.6 x 38.7 x 41.3 | 12000 | none | no | no |
| `narn_gquan` | narn | capital (destroyer) | 1200.0 x 754.3 x 164.7 | 33000 | none | yes | no |
| `narn_jadul` | narn | station (station) | 2717.7 x 3096.3 x 1858.0 | 160000 | none | no | no |
| `narn_jastat` | narn | station (station) | 1878.6 x 1975.3 x 284.8 | 70000 | none | no | no |
| `isa_whitestar` | isa | capital (cruiser) | 268.3 x 129.3 x 46.3 | 19500 | none | yes | no |
| `drakh_raider` | drakh | capital (cruiser) | 199.9 x 102.0 x 97.2 | 12000 | none | no | no |
| `drazi_sunhawk` | drazi | capital (cruiser) | 350.0 x 252.1 x 79.9 | 5000 | none | no | no |
| `drazi_warbird` | drazi | capital (cruiser) | 350.0 x 252.1 x 79.3 | 8000 | none | no | no |
| `drazi_stormfalcon` | drazi | capital (destroyer) | 820.0 x 705.9 x 200.2 | 20000 | none | yes | no |
| `isa_victory` | isa | capital (dreadnought) | 2990.0 x 1577.1 x 1474.5 | 75000 | none | yes | no |
| `brakiri_avioki` | brakiri | capital (destroyer) | 999.9 x 696.1 x 1307.9 | 19000 | none | yes | no |
| `centauri_station` | centauri | station (station, civilian) | 530.1 x 530.1 x 861.4 | 30000 | none | no | no |
| `vree_xill` | vree | capital (cruiser) | 502.1 x 502.0 x 139.5 | 21500 | none | no | no |
| `shadow_battlecrab` | shadows | capital (destroyer) | 425.9 x 996.0 x 205.0 | 52000 | none | no | no |
| `shadow_battlecrab_1500` | shadows | capital (dreadnought) | 638.8 x 1494.0 x 307.5 | 61000 | none | no | no |
| `shadow_battlecrab_2000` | shadows | capital (dreadnought) | 851.8 x 1992.0 x 410.0 | 79000 | none | no | no |
| `shadow_scout` | shadows | capital (cruiser) | 199.3 x 167.3 x 119.1 | 20000 | none | no | no |
| `drakh_carrier` | drakh | capital (dreadnought) | 6881.6 x 2155.0 x 1039.0 | 24000 | none | yes | yes (40 cradles) |
| `varn_exile` | exiles | capital (destroyer) | 950.0 x 928.1 x 812.9 | 80000 | none | yes | yes (2 cradles) |
| `varn_exile_corner` | exiles | capital (cruiser) | 950.0 x 270.0 x 411.7 | 16000 | none | no | no |
| `varn_exile_bridge` | exiles | capital (cruiser) | 950.0 x 681.0 x 411.7 | 24000 | none | no | no |
| `vorlon_destroyer` | vorlons | capital (cruiser) | 100.0 x 64.6 x 64.6 | 30000 | none | yes | no |
| `vorlon_heavy_cruiser` | vorlons | capital (capital) | 1528.5 x 461.0 x 302.3 | 120000 | none | yes | no |
| `saturn_4_bait` | earth_alliance | civilian | 158.5 x 106.2 x 25.2 | 720 | turrets `saturn_bait_flank` | no | no |

## What other code reads from each entry

`pooled`: `ShipPool` builds it by type. `random_pool`: whether random traffic, encounters and `random_civilian` spawns
may draw a civilian (`no`: only a mission that names it places it; `traffic`: the traffic and encounters of a scenario
that pools it, never a mission's `random_civilian`). `docking`: `tunnel` (the main docking bay) or
`cargo_bay`. `look_sheet`: what `sheet <asset>` parks. `name`: the target preview's class line. `callsign`: a
civilian's radio name when no list in `data/ships/names.json` names its type (M10-T109). `wing`: it flies in a
Starfury wing (Q120); the player leads a wing only in such a hull, and a wing that holds one takes no other kind.

| id | spec | ai_profile | pooled | random_pool | docking | look_sheet | name | callsign | wing |
|---|---|---|---|---|---|---|---|---|---|
| `starfury_aurora` | `res://assets/ships/starfury_aurora.tres` | - | yes | - | - | - | Aurora Starfury | - | yes |
| `starfury_ally` | `res://assets/ships/starfury_ally.tres` | ally_starfury | yes | - | - | pool | - | - | yes |
| `raider_fighter` | `res://assets/ships/raider_delta_v.tres` | raider | yes | - | - | pool | Delta-V raider | - | - |
| `saturn_3_freighter` | `res://assets/ships/saturn_3_freighter.tres` | civilian | yes | yes | cargo_bay | pool | Saturn 3 freighter | SATURN | - |
| `saturn_4_transport` | `res://assets/ships/saturn_4_transport.tres` | civilian | yes | yes | cargo_bay | pool | Saturn 4 transport | SATURN | - |
| `saturn_4_tanker` | `res://assets/ships/saturn_4_tanker.tres` | civilian | yes | yes | cargo_bay | pool | Saturn 4 tanker | SATURN | - |
| `saturn_8_transport` | `res://assets/ships/saturn_8_transport.tres` | civilian | yes | yes | cargo_bay | pool | Saturn 8 transport | SATURN | - |
| `saturn_8_tanker` | `res://assets/ships/saturn_8_tanker.tres` | civilian | yes | yes | cargo_bay | pool | Saturn 8 tanker | SATURN | - |
| `skylark_transport` | `res://assets/ships/skylark_transport.tres` | civilian | yes | yes | tunnel | pool | Skylark transport | SKYLARK | - |
| `narn_transport` | `res://assets/ships/narn_transport.tres` | civilian | yes | yes | tunnel | pool | Narn transport | NARN | - |
| `centauri_brezebel` | `res://assets/ships/centauri_brezebel.tres` | civilian | yes | yes | tunnel | pool | Brezebel transport | BREZEBEL | - |
| `brakiri_bokmai` | `res://assets/ships/brakiri_bokmai.tres` | civilian | yes | yes | - | pool | Bokmai hauler | BOKMAI | - |
| `raider_strike_carrier` | `res://assets/ships/raider_strike_carrier.tres` | - | no | - | - | hull | Raider strike carrier | - | - |
| `capital_test_cruiser` | `res://assets/ships/capital_test_cruiser.tres` | - | no | - | - | - | Test cruiser | - | - |
| `ea_omega` | `res://assets/ships/ea_omega.tres` | - | no | - | - | - | Omega-class destroyer | - | - |
| `ea_nova` | `res://assets/ships/ea_nova.tres` | - | no | - | - | - | Nova-class dreadnought | - | - |
| `ea_hyperion` | `res://assets/ships/ea_hyperion.tres` | - | no | - | - | - | Hyperion-class heavy cruiser | - | - |
| `ea_explorer` | `res://assets/ships/ea_explorer.tres` | - | no | - | - | - | Explorer-class exploration vessel | - | - |
| `ea_aegis` | `res://assets/ships/ea_aegis.tres` | - | no | - | - | - | Aegis defense platform | - | - |
| `ea_warlock` | `res://assets/ships/ea_warlock.tres` | - | no | - | - | - | Warlock-class destroyer | - | - |
| `ea_asimov` | `res://assets/ships/ea_asimov.tres` | - | no | - | - | - | Asimov-class liner | - | - |
| `io_transfer_station` | `res://assets/ships/io_transfer_station.tres` | - | no | - | - | - | Io transfer station | - | - |
| `ea_mining_transport` | `res://assets/ships/ea_mining_transport.tres` | - | no | - | - | - | Mining transport | - | - |
| `ea_asteroid_base` | `res://assets/ships/ea_asteroid_base.tres` | - | no | - | - | - | Asteroid base | - | - |
| `ea_asteroid_colony` | `res://assets/ships/ea_asteroid_colony.tres` | - | no | - | - | - | Mining colony | - | - |
| `ea_earthforce_one` | `res://assets/ships/ea_earthforce_one.tres` | - | no | - | - | - | Earthforce One | - | - |
| `ea_shuttle` | `res://assets/ships/ea_shuttle.tres` | civilian | yes | no | - | pool | EA shuttle | SHUTTLE | - |
| `ea_atmo_shuttle` | `res://assets/ships/ea_atmo_shuttle.tres` | civilian | yes | no | - | pool | EA atmospheric shuttle | KESTREL | - |
| `ea_survey_shuttle` | `res://assets/ships/ea_survey_shuttle.tres` | civilian | yes | traffic | tunnel | pool | Survey shuttle | SURVEY | - |
| `ea_panama` | `res://assets/ships/ea_panama.tres` | civilian | yes | no | - | pool | Panama transport | PANAMA | - |
| `ea_construction_tender` | `res://assets/ships/ea_construction_tender.tres` | civilian | yes | no | - | pool | EA construction tender | TENDER | - |
| `starfury_renegade` | `res://assets/ships/starfury_renegade.tres` | ally_starfury | yes | - | - | pool | - | - | yes |
| `ea_thunderbolt` | `res://assets/ships/ea_thunderbolt.tres` | ally_starfury | yes | - | - | pool | Thunderbolt | - | yes |
| `centauri_shuttle` | `res://assets/ships/centauri_shuttle.tres` | civilian | yes | traffic | tunnel | pool | Centauri shuttle | CENTAURI SHUTTLE | - |
| `minbari_flyer` | `res://assets/ships/minbari_flyer.tres` | civilian_armed | yes | traffic | tunnel | pool | Minbari Flyer | FLYER | - |
| `narn_frazi` | `res://assets/ships/narn_frazi.tres` | narn_fighter | yes | - | - | pool | Frazi | - | - |
| `centauri_sentri` | `res://assets/ships/centauri_sentri.tres` | centauri_fighter | yes | - | - | pool | Sentri | - | - |
| `minbari_nial` | `res://assets/ships/minbari_nial.tres` | minbari_fighter | yes | - | - | pool | Nial | - | - |
| `drazi_sky_serpent` | `res://assets/ships/drazi_sky_serpent.tres` | drazi_fighter | yes | - | - | pool | Sky Serpent | - | - |
| `brakiri_falkosi` | `res://assets/ships/brakiri_falkosi.tres` | brakiri_fighter | yes | - | - | pool | Falkosi | - | - |
| `vorlon_fighter` | `res://assets/ships/vorlon_fighter.tres` | vorlon_fighter | yes | - | - | pool | Vorlon fighter | - | - |
| `shadow_fighter` | `res://assets/ships/shadow_fighter.tres` | shadow_fighter | yes | - | - | pool | Shadow fighter | - | - |
| `centauri_vorchan` | `res://assets/ships/centauri_vorchan.tres` | - | no | - | - | - | Vorchan-class warship | - | - |
| `centauri_vorchan_ii` | `res://assets/ships/centauri_vorchan_ii.tres` | - | no | - | - | - | Vorchan II-class warship | - | - |
| `centauri_blockade_platform` | `res://assets/ships/centauri_blockade_platform.tres` | - | no | - | - | - | Blockade platform | - | - |
| `centauri_primus` | `res://assets/ships/centauri_primus.tres` | - | no | - | - | - | Primus-class battlecruiser | - | - |
| `centauri_primus_driver` | `res://assets/ships/centauri_primus_driver.tres` | - | no | - | - | - | Primus-class battlecruiser with mass driver | - | - |
| `minbari_sharlin` | `res://assets/ships/minbari_sharlin.tres` | - | no | - | - | - | Sharlin-class warcruiser | - | - |
| `narn_defense_platform` | `res://assets/ships/narn_defense_platform.tres` | - | no | - | - | - | Defense platform | - | - |
| `narn_gquan` | `res://assets/ships/narn_gquan.tres` | - | no | - | - | - | G'Quan-class heavy cruiser | - | - |
| `narn_jadul` | `res://assets/ships/narn_jadul.tres` | - | no | - | - | - | Jadul station | - | - |
| `narn_jastat` | `res://assets/ships/narn_jastat.tres` | - | no | - | - | - | Jastat station | - | - |
| `isa_whitestar` | `res://assets/ships/isa_whitestar.tres` | - | no | - | - | - | White Star-class cruiser | - | - |
| `drakh_raider` | `res://assets/ships/drakh_raider.tres` | - | no | - | - | - | Drakh raider | - | - |
| `drazi_sunhawk` | `res://assets/ships/drazi_sunhawk.tres` | - | no | - | - | - | Sunhawk-class cruiser | - | - |
| `drazi_warbird` | `res://assets/ships/drazi_warbird.tres` | - | no | - | - | - | Warbird-class cruiser | - | - |
| `drazi_stormfalcon` | `res://assets/ships/drazi_stormfalcon.tres` | - | no | - | - | - | Stormfalcon-class heavy cruiser | - | - |
| `isa_victory` | `res://assets/ships/isa_victory.tres` | - | no | - | - | - | Victory-class destroyer | - | - |
| `brakiri_avioki` | `res://assets/ships/brakiri_avioki.tres` | - | no | - | - | - | Avioki-class cruiser | - | - |
| `centauri_station` | `res://assets/ships/centauri_station.tres` | - | no | - | - | - | Civilian station | - | - |
| `vree_xill` | `res://assets/ships/vree_xill.tres` | - | no | - | - | - | Xill-class saucer | - | - |
| `shadow_battlecrab` | `res://assets/ships/shadow_battlecrab.tres` | - | no | - | - | - | Shadow battlecrab | - | - |
| `shadow_battlecrab_1500` | `res://assets/ships/shadow_battlecrab_1500.tres` | - | no | - | - | - | Shadow battlecrab (1 500 m) | - | - |
| `shadow_battlecrab_2000` | `res://assets/ships/shadow_battlecrab_2000.tres` | - | no | - | - | - | Shadow battlecrab (2 000 m) | - | - |
| `shadow_scout` | `res://assets/ships/shadow_scout.tres` | - | no | - | - | - | Shadow scout | - | - |
| `drakh_carrier` | `res://assets/ships/drakh_carrier.tres` | - | no | - | - | - | Drakh carrier | - | - |
| `varn_exile` | `res://assets/ships/varn_exile.tres` | - | no | - | - | - | Exile warship | - | - |
| `varn_exile_corner` | `res://assets/ships/varn_exile_corner.tres` | - | no | - | - | - | Exile warship, lower starboard ship | - | - |
| `varn_exile_bridge` | `res://assets/ships/varn_exile_bridge.tres` | - | no | - | - | - | Exile warship, lower port ship | - | - |
| `vorlon_destroyer` | `res://assets/ships/vorlon_destroyer.tres` | - | no | - | - | - | Vorlon transport | - | - |
| `vorlon_heavy_cruiser` | `res://assets/ships/vorlon_heavy_cruiser.tres` | - | no | - | - | - | Vorlon heavy cruiser | - | - |
| `saturn_4_bait` | `res://assets/ships/saturn_4_bait.tres` | civilian | yes | no | - | pool | Jack-in-the-Box | SATURN | - |
