# Ship lengths from the craft comparison chart

The maintainer's source of truth for ship lengths (Q188): https://meshweaver.com/b5-craft-comparison-study2.html, its figures as the maintainer
gave them on 2026-12-23 (Q214). The site refuses automated visits. Where [M10 lengths (T01)](shared.md) or a task page gives another figure,
this table wins. A built hull takes its length when it is next rebuilt; a hull not built yet takes it from the start.

| Ship | Id | Chart (m) | In the game (m) | Taken by |
|---|---|---|---|---|
| White Star | `isa_whitestar` | **268** | 268 | done (T33) |
| Hyperion | `ea_hyperion` | **1 188** | 1 188 | done (T22, Q213) |
| Omega | `ea_omega` | **1 717** | 1 714.3 | its next rebuild |
| Nova | `ea_nova` | **1 455** | 1 455 | done |
| Starfury | `starfury_aurora` | **9.56** | 9.83 | T129 |
| Thunderbolt | `ea_thunderbolt` | **15.54** | 16.24 | T50 |
| Io transfer station | `io_transfer_station` | **400**, over its ring | 400 | built (T298) |
| Drazi Sunhawk | `drazi_sunhawk` | **350** | 350 | built (T29) |
| Drazi Sky Serpent | `drazi_sky_serpent` | **15.3** | 19.1 | T93 |
| Narn G'Quan | `narn_gquan` | **1 200** | 1 200 | done (T25) |
| Narn Jadul station | `narn_jadul` | **3 100**, arm tip to arm tip | 3 096 | built (T289) |
| Narn Jastat station | `narn_jastat` | **2 000**, across the blade tips | 1 975 | built (T290) |
| EA Explorer | `ea_explorer` | **6 103** | 6 103 | built (T52) |
| Narn Frazi | `narn_frazi` | **22** | 22 | done (T38) |
| Narn cargo freighter | `narn_transport` | 30 | **70** | stays 70: 30 is too small (Q215) |
| Minbari Sharlin | `minbari_sharlin` | **1 600** | not built | T28 |
| Minbari Nial | `minbari_nial` | **16** | 16 | done |
| Centauri Vorchan | `centauri_vorchan`, `centauri_vorchan_ii` | **304** and **608** | 303.9 and 607.9 | done |
| Centauri Primus | `centauri_primus`, `centauri_primus_driver` | **1 670** | 1 670 | done |
| Centauri atmospheric shuttle | `centauri_shuttle` | **36** | 36 | done |
| Centauri Brezebel | `centauri_brezebel` | **60** | 60 | done |
| Centauri Sentri | `centauri_sentri` | **15.45** | 15.45 | done (T38) |
| Centauri blockade platform (not on the chart) | `centauri_blockade_platform` | **100** across its guns | 100.0 | the maintainer's size (Q569) |
| EA Aegis platform (not on the chart) | `ea_aegis` | **400** over its heat exchangers | 400.0 | the maintainer's size (Q567) |
| Narn defense platform (not on the chart) | `narn_defense_platform` | **100** across its crescent | 100.0 | the maintainer's size (Q561) |
| Brakiri Avioki | `brakiri_avioki` | **1 000** | 1 000 | done |
| Vorlon transport | `vorlon_destroyer` | **100** | 100.0 | T36: it is the Vorlon transport (Q215) |
| Vorlon heavy cruiser | `vorlon_heavy_cruiser` | **1 528** | 1 528 | T60: the model's file calls it a dreadnought (Q49) |
| Drakh raider | `drakh_raider` | **200** | 200 | done (T40) |
| Vorlon fighter | `vorlon_fighter` | **36** | 36.0 | T42 |
| Shadow fighter | `shadow_fighter` | **40** | 40.0 | T41 |
| Shadow scout | `shadow_scout` | **200** | 199.3 | T41 |
| Shadow battlecrab | `shadow_battlecrab` | **1 000**, 1 500, 2 000 | 996, 1 494, 1 993 | T35: one model in three sizes, 1 000 the most common and the standard (Q215) |

A new length moves mass, collision, hardpoints and how hard a fighter is to hit: its task reruns the hull's balance fights.
