# Factions

Generated from `data/factions.json` (`FactionTable`) and the ship catalogue by `FactionDoc`. Do not edit by hand: run
`scripts/gen_catalogue_docs.sh`. `tests/unit/test_catalogue_docs.gd` fails while this page is stale.

A pair not listed is `neutral`; a faction is friendly to itself. A scenario may override a pair in `relations[]`. Weapons is
the count of weapon ids the faction's hardpoints may name (the ids are in the file). Ships are the catalogue types
whose `faction` is the row's (`docs/catalogue/ships.md` has their roles and sizes).

| id | name | style | fighters | capitals and other ships | weapons | mines | hostile to | friendly to |
|---|---|---|---|---|---|---|---|---|
| `earth_alliance` | Earth Alliance | earthforce | `starfury_aurora`, `ea_thunderbolt`, `starfury_ally` | `saturn_3_freighter`, `saturn_4_transport`, `saturn_4_tanker`, `saturn_8_transport`, `saturn_8_tanker`, `skylark_transport`, `capital_test_cruiser`, `ea_omega`, `ea_nova`, `ea_hyperion`, `ea_explorer`, `ea_aegis`, `ea_warlock`, `ea_asimov`, `io_transfer_station`, `ea_mining_transport`, `ea_asteroid_base`, `ea_asteroid_colony`, `ea_earthforce_one`, `ea_shuttle`, `ea_atmo_shuttle`, `ea_survey_shuttle`, `ea_panama`, `ea_construction_tender`, `saturn_4_bait` | 18 | `ea_mine` | renegades, raiders, shadows, drakh | - |
| `renegades` | Earthforce Renegades | earthforce | `starfury_aurora`, `ea_thunderbolt`, `starfury_renegade` | - | 18 | `ea_mine` | earth_alliance, raiders, shadows, drakh | - |
| `raiders` | Raiders | raider | `raider_fighter` | `raider_strike_carrier` | 1 | - | earth_alliance, renegades, narn, centauri, minbari, drazi, brakiri, vree, isa, shadows, vorlons, drakh, exiles | - |
| `narn` | Narn Regime | narn | `narn_frazi` | `narn_transport`, `narn_defense_platform`, `narn_gquan`, `narn_jadul`, `narn_jastat` | 6 | `narn_mine`, `narn_energy_mine` | raiders, shadows, drakh | - |
| `centauri` | Centauri Republic | centauri | `centauri_sentri` | `centauri_brezebel`, `centauri_shuttle`, `centauri_vorchan`, `centauri_vorchan_ii`, `centauri_blockade_platform`, `centauri_primus`, `centauri_primus_driver`, `centauri_station` | 6 | `centauri_mine` | raiders, shadows, drakh | - |
| `minbari` | Minbari Federation | minbari | `minbari_nial` | `minbari_flyer`, `minbari_sharlin` | 4 | - | raiders, shadows, drakh | - |
| `drazi` | Drazi Freehold | drazi | `drazi_sky_serpent` | `drazi_sunhawk`, `drazi_warbird`, `drazi_stormfalcon` | 7 | `drazi_mine` | raiders, shadows, drakh | - |
| `brakiri` | Brakiri Syndicracy | brakiri | `brakiri_falkosi` | `brakiri_bokmai`, `brakiri_avioki` | 4 | `brakiri_mine` | raiders, shadows, drakh | - |
| `vree` | Vree | vree | - | `vree_xill` | 1 | - | raiders, shadows, drakh | - |
| `isa` | Interstellar Alliance | isa | - | `isa_whitestar`, `isa_victory` | 7 | - | raiders, shadows, drakh | - |
| `shadows` | Shadows | shadow | `shadow_fighter` | `shadow_battlecrab`, `shadow_battlecrab_1500`, `shadow_battlecrab_2000`, `shadow_scout` | 3 | - | earth_alliance, renegades, raiders, narn, centauri, minbari, drazi, brakiri, vree, isa, vorlons, exiles, neutral | drakh |
| `vorlons` | Vorlons | vorlon | `vorlon_fighter` | `vorlon_destroyer`, `vorlon_heavy_cruiser` | 3 | - | raiders, shadows, drakh | - |
| `drakh` | Drakh | drakh | - | `drakh_raider`, `drakh_carrier` | 4 | - | earth_alliance, renegades, raiders, narn, centauri, minbari, drazi, brakiri, vree, isa, vorlons, exiles, neutral | shadows |
| `exiles` | Exiles | exile | - | `varn_exile`, `varn_exile_corner`, `varn_exile_bridge` | 2 | - | raiders, shadows, drakh | - |
| `neutral` | Neutral | - | - | - | 0 | - | shadows, drakh | - |
