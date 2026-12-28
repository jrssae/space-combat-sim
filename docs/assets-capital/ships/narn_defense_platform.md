# The Narn defense platform

`assets/generated/narn_defense_platform` and its gun house, `narn_defense_platform_guns`. Class `cruiser` (its budgets), catalogue role `platform`.
Generators `tools/procgen/assets/narn_defense_platform.py`, `parts/narn_platform_{hull,guns}.py`, `styles/narn_platform.py`.

## Reference

- One still of the show, kept out of the repo. No model of it was found, so it is drawn from that still by the generator, and all of it is ours.
- Size: 100 m from tip to tip of the crescent (Q561). The still gives no scale.
- Guesses: that the round red ends about the barrels are rockets, how many missiles there are, the whole back, and the middle of the underside.
- The drawing's unit is 100 / 4.76 m (`UNIT_M`), x ahead, y to port, z up, from the middle of the deck. `place` turns it into the ship's frame.

## Parts

| Section | Parts | Share of the hull points |
|---|---|---|
| `mount` (bridge) | the round post on the deck, and all that turns on it: the gun house and the crescent | 0.36 |
| `foot` (fuel) | the lower slope, the machines about the foot, the spikes that hang down | 0.24 |
| `body` (reactor) | the diamond deck with its slots and ribs, and the red slopes below | 0.40 |

- **The gun house** is a model of its own (`capital_gun_rigs.py`) and one turning mount, `guns`, with four weapons that ride on it
  ([§22.17](../../architecture/capital-ships/turning-guns.md), "A housing with several weapons"): two lasers side by side, one muzzle 14 m farther ahead,
  the rockets about their roots, and the missiles' rack at the other end.
- **The crescent** is a sensor. It goes round on the gun house by itself, a turn every two minutes, with shapes of its own.
- **Room to turn.** Nothing of the gun house comes within 15 cm of the body at any bearing within its 8 degrees of tilt
  (`test_the_gun_house_clears_the_body_at_every_bearing_and_tilt`).
- One 2048 px atlas for the hull and one for the gun house. Far levels of the hull: 1,500 triangles from 12 lengths, 800 from 40.

## Paint

Dark red plates between dark joints, some nearly black, under a gray deck; pale barrels with red clamps; red missiles with pale bands; the crescent's red and
black fields between pale lines: `styles/narn_platform.py`, on the Narn stations' plating.

## In the game

| | |
|---|---|
| Hull points | 12,000 |
| Lasers | two `narn_heavy_laser`, the G'Quan's, with its figures |
| Missiles | 16 `narn_tactical_missile`, one every 3 s: 213 at the target, 50 to 250 m/s in 6 s, 6,000 m. They leave backward and swing round |
| Rockets | 10 `narn_rocket`, one every 1.5 s: 156 at the target, 500 m/s, 3,000 m, warships only, for they cannot steer |
| Rounds | none comes back in a fight. Each one fired is gone from the model |
| Targets | warships first, fighters while none is in reach |
| Gun house | 15 degrees a second round, 8 up and down, 8 degrees of tilt each way |
| The hull | keeps the way it was put and leans, 6 degrees a second, for a target more than 6 degrees above or below |
| Its place | it keeps a post ([platforms](../../architecture/capital-ships/platforms.md), §22.36); 2.5 m/s2 to every side |
| Drive | gravitic, no nozzles and no glow |
| Crew | none: no voice and no escape pods |

- **Balance:** one alone loses narrowly to a Vorchan (1 of 5, the Vorchan left with 0.10 to 0.47 of its hull) and drives off a Drakh carrier, a Shadow
  scout, and a Primus (5 of 5 each), all without fighters: `PN1` to `PN4` of `tests/balance/fights.json`.
- **In play:** `platform lay narn_defense_platform` in the console, a scenario's `platforms[]`, and the scenario `narn_defense`.
- **Tests:** `tools/procgen/tests/test_narn_defense_platform.py`, `tests/integration/test_narn_defense_platform.gd`, `test_narn_platform_threads.gd`.
