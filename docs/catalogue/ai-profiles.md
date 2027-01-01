# AI profiles

Generated from `AiProfile.PATHS`, the resources in `assets/ai/` and the ship catalogue by `AiProfileDoc`. Do not edit by
hand: run `scripts/gen_catalogue_docs.sh`. `tests/unit/test_catalogue_docs.gd` fails while this page is stale.

A scenario or script names a profile in `behaviour: {"type": "ai", "profile": "<id>"}`; a type with no profile of its own
flies the one its catalogue entry names. Weights are 0..1 (an unnamed behaviour weighs 1). Skill and aggression are the
defaults a spawn may override (`AiTemperament`). The fire range and the circle are the attack's gun-run numbers (`RaiderTactics`).
How the numbers are used is in `AiPilot`; a new profile is a `.tres` in `assets/ai/` plus a `PATHS` entry.

| id | flown by (catalogue types) | behaviour weights | retreat | cruise m/s | aim error deg | skill | aggression | flags | fire range m | circles at m |
|---|---|---|---|---|---|---|---|---|---|---|
| `ally_starfury` | `starfury_ally`, `starfury_renegade`, `ea_thunderbolt` | attack 1.0, evade 0.9, idle 1.0, retreat 1.0 | hull < 0.25 | 100.0 | 0.1 | 0.7 | 0.5 | idle holds | 1800.0 | 550.0 to 1100.0 |
| `raider` | `raider_fighter` | attack 1.0, evade 0.8, idle 1.0, retreat 1.0 | hull < 0.0 | 80.0 | 0.2 | 0.45 | 0.75 | - | 1200.0 | 400.0 to 800.0 |
| `instructor` | scenarios only | attack 0.0, evade 0.0, follow_path 1.0, idle 1.0, retreat 0.0 | hull < 0.0 | 60.0 | 0.0 | 0.95 | 0.0 | never fires, no slashing pass, idle holds | 1800.0 | 550.0 to 1100.0 |
| `civilian` | `saturn_3_freighter`, `saturn_4_transport`, `saturn_4_tanker`, `saturn_8_transport`, `saturn_8_tanker`, `skylark_transport`, `narn_transport`, `centauri_brezebel`, `brakiri_bokmai`, `ea_shuttle`, `ea_atmo_shuttle`, `ea_survey_shuttle`, `ea_panama`, `ea_construction_tender`, `centauri_shuttle`, `saturn_4_bait` | attack 0.0, evade 0.0, idle 1.0, retreat 1.0 | hull < 0.25 or hostile < 3000.0 m | 80.0 | 0.0 | 0.2 | 0.0 | never fires, no slashing pass, idle holds | 1200.0 | 400.0 to 800.0 |
| `training_drone` | scenarios only | attack 0.0, evade 0.0, follow_path 1.0, idle 1.0, retreat 0.0 | hull < 0.0 | 60.0 | 0.0 | 0.3 | 0.0 | never fires, no slashing pass, idle holds | 1200.0 | 400.0 to 800.0 |
| `civilian_armed` | `minbari_flyer` | attack 1.0, evade 0.6, idle 1.0, retreat 1.0 | hull < 0.25 or hostile < 3000.0 m | 80.0 | 0.3 | 0.3 | 0.25 | no slashing pass, idle holds, fights back vs <= 1 | 1800.0 | 550.0 to 1100.0 |
| `narn_fighter` | `narn_frazi` | attack 1.0, evade 0.85, idle 1.0, retreat 1.0 | hull < 0.2 | 100.0 | 0.1 | 0.7 | 0.6 | idle holds | 1800.0 | 550.0 to 1100.0 |
| `centauri_fighter` | `centauri_sentri` | attack 1.0, evade 1.0, idle 1.0, retreat 1.0 | hull < 0.25 | 100.0 | 0.1 | 0.7 | 0.5 | idle holds | 1800.0 | 550.0 to 1100.0 |
| `minbari_fighter` | `minbari_nial` | attack 1.0, evade 0.9, idle 1.0, retreat 1.0 | hull < 0.2 | 100.0 | 0.1 | 0.7 | 0.5 | idle holds | 1800.0 | 550.0 to 1100.0 |
| `drazi_fighter` | `drazi_sky_serpent` | attack 1.0, evade 0.85, idle 1.0, retreat 1.0 | hull < 0.2 | 100.0 | 0.1 | 0.7 | 0.65 | idle holds | 1800.0 | 550.0 to 1100.0 |
| `brakiri_fighter` | `brakiri_falkosi` | attack 1.0, evade 1.0, idle 1.0, retreat 1.0 | hull < 0.35 | 100.0 | 0.1 | 0.7 | 0.4 | idle holds | 1800.0 | 550.0 to 1100.0 |
| `vorlon_fighter` | `vorlon_fighter` | attack 1.0, evade 0.9, idle 1.0, retreat 1.0 | hull < 0.15 | 100.0 | 0.1 | 0.7 | 0.7 | idle holds | 1800.0 | 550.0 to 1100.0 |
| `shadow_fighter` | `shadow_fighter` | attack 1.0, evade 0.9, idle 1.0, retreat 1.0 | hull < 0.15 | 100.0 | 0.1 | 0.7 | 0.7 | idle holds | 1800.0 | 550.0 to 1100.0 |
