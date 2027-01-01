# Sound picks (source files)

The sounds the maintainer picked by ear for the game's hulls, weapons, engines, jump points, bays and menus. Most are short clips
of *Babylon 5*, some cleaned, pitched or shortened. **They are not this project's work.** Their rights belong to their owners (see
`DISCLAIMER.md`), the project's GPL-3.0 license does not cover them, and nothing here grants any right to them. The maintainer
decided to use them in this free, non-commercial fan project on 2026-12-30. To take them out, remove this folder and the
`sfx_picks` asset, and name other sounds in `data/ships/catalogue.json`.

Seven are the project's own, made from sounds `tools/procgen` generates; the table says which.

Each file was converted once to mono 16-bit 48 kHz WAV. The engines and the held jump point were also made to loop: their held
middle, its end crossfaded into its start over 0.5 s. `victory_main_gun_fire` has a 20 ms fade at its cut end; its peaks are rounded off, so that it can play 5 dB louder than any other sound without clipping.
`victory_main_gun_charge` is stretched from 2.1 to 4.6 s, the time from the press to the shot, and swells by 7 dB on the way; its last half second is as it was.
`tools/procgen/assets/sfx_picks.py` brings each to the reference loudness and changes nothing else. `.gdignore` keeps Godot from
importing this folder; the game plays the built copies in `assets/generated/sfx_picks/`.

| File | Plays for | Where it comes from |
|------|-----------|---------------------|
| `claw_grip` | Tender grapple grips | Made from the game's own claw sound and a synthesized actuator |
| `claw_release` | Tender grapple lets go | Made from the game's own claw sound and a synthesized actuator |
| `cobra_bay_arm_retracts` | Cobra bay: launch arm retracts | A clip of the show |
| `cobra_bay_doors_close` | Cobra bay: doors close | A clip of the show |
| `cobra_bay_doors_open` | Cobra bay: doors open | A clip of the show |
| `cobra_bay_fighter_launch` | Cobra bay: fighter launches | A clip of the show |
| `drakh_beam` | Drakh beams | A clip of the show |
| `drazi_beam` | Drazi beams | A clip of the show |
| `earth_beam` | Earth beam weapon | A clip of the show |
| `engine_capital_burning` | Burning capital ship engines | Made from the game's own `main_burst` |
| `engine_falkosi` | Falkosi gravitic drive | A clip of the show |
| `engine_frazi` | Narn Frazi engines | A clip of the show |
| `engine_freighter` | Freighter and transport engines | Made from the game's own `main_burst` |
| `engine_gravitic_large` | Largest gravitic drives, Vorchan and Avioki | A clip of the show |
| `engine_gravitic_medium` | Medium warships’ gravitic drive | A clip of the show |
| `engine_gravitic_small` | Small cruisers’ gravitic drive | A clip of the show |
| `engine_maneuvering_jets` | Maneuvering jets | A clip of the show |
| `engine_minbari_fighter` | Minbari Nial and Flyer engines | A clip of the show |
| `engine_raider_fighter` | Raider fighter engines | Made from the game's own `main_burst` |
| `engine_sentri` | Centauri Sentri engines | A clip of the show |
| `engine_shadow_battlecrab` | Shadow battlecrab passing by | A clip of the show |
| `engine_shadow_fighter` | Shadow fighter passing by | A clip of the show |
| `engine_shuttle` | Earth and Centauri shuttle engines | A clip of the show |
| `engine_sky_serpent_vorlon_fighter` | Sky Serpent and Vorlon fighter engines | A clip of the show |
| `engine_starfury` | Starfury main engines | A clip of the show |
| `engine_victory` | Victory engines | A clip of the show |
| `engine_whitestar` | Whitestar gravitic drive | A clip of the show |
| `exile_heavy_plasma_gun` | Varn Exile heavy plasma gun | A clip of the show |
| `exile_light_gun` | Varn Exile light gun | A clip of the show |
| `explosion` | Fighter or small ship explodes | A clip of the show |
| `explosion_capital` | Capital ship explodes | Made from the game's own capital explosion and a synthesized rumble |
| `frazi_gun` | Narn Frazi gun | A clip of the show |
| `freighter_turret_gun` | Freighter defense turret | A clip of the show |
| `hangar_bay_doors` | Hangar doors move | A clip of the show |
| `hangar_fighter_launch` | Fighter leaves a carrier | A clip of the show |
| `hit_hull` | Shot hits a hull | A clip of the show |
| `hyperion_heavy_plasma_gun` | Hyperion heavy plasma cannon | A clip of the show |
| `hyperspace_enter` | Ship enters hyperspace | A clip of the show |
| `hyperspace_leave` | Ship leaves hyperspace | A clip of the show |
| `interceptor_fire` | Interceptor battery | A clip of the show |
| `jump_point_close` | Jump point: closing | A clip of the show |
| `jump_point_held_open` | Jump point or gate: held open | A clip of the show |
| `jump_point_open` | Jump point: opening | A clip of the show |
| `jumpgate_lights` | Jumpgate: lights activate | A clip of the show |
| `mass_driver_charge` | Mass driver charging | A clip of the show |
| `minbari_fighter_gun` | Minbari Nial and Flyer guns | A clip of the show |
| `missile_launch` | Missile and torpedo launch | A clip of the show |
| `narn_heavy_laser` | Narn heavy laser | A clip of the show |
| `narn_particle_gun` | Narn particle guns | A clip of the show |
| `nova_pulse_gun` | Nova pulse cannons | A clip of the show |
| `omega_heavy_gun` | Omega heavy cannon | A clip of the show |
| `primus_gun` | Centauri Primus guns | A clip of the show |
| `raider_fighter_gun` | Raider fighter gun | A clip of the show |
| `shadow_fighter_gun` | Shadow fighter gun | A clip of the show |
| `shadow_scout_gun` | Shadow scout bolts | A clip of the show |
| `shadow_slicer_beam` | Shadow slicer beam | A clip of the show |
| `sharlin_beam` | Minbari Sharlin beams | A clip of the show |
| `sky_serpent_gun` | Drazi Sky Serpent gun | Made from the game's own Starfury shot |
| `station_grid_heavy_gun` | Defense grid heavy cannon | A clip of the show |
| `station_grid_light_gun` | Defense grid light and rapid turrets | A clip of the show |
| `target_blip` | New target selected | A clip the maintainer supplied |
| `ui_accept` | Menu: accept | A clip the maintainer supplied |
| `ui_back` | Menu: back | A clip the maintainer supplied |
| `ui_move` | Menu: move | A clip the maintainer supplied |
| `victory_fusion_beam` | Victory fusion and turret beams | A clip of the show |
| `victory_main_gun_charge` | Victory main gun charging | A clip of the show |
| `victory_main_gun_fire` | Victory main gun fires | A clip of the show |
| `vorchan_gun` | Centauri Vorchan guns | A clip of the show |
| `vorlon_fighter_gun` | Vorlon fighter lance | A clip of the show |
| `vorlon_lightning_beam` | Vorlon lightning beam | A clip of the show |
| `warlock_beam` | Warlock particle beams | A clip of the show |
| `warlock_railgun` | Warlock railgun | A clip of the show |
| `warning_beep` | Hull low warning | A clip the maintainer supplied |
| `whitestar_neutron_laser` | Whitestar neutron laser | A clip of the show |
| `whitestar_pulse_gun` | Whitestar pulse cannon | A clip of the show |
| `xill_gun` | Vree Xill antimatter guns | A clip of the show |
