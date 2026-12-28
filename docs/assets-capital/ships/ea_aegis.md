# The EA Aegis defense platform

`assets/generated/ea_aegis`, its plasma turret `ea_aegis_turret`, and its missile pod `ea_aegis_pod`. Class `cruiser` (its budgets), catalogue role `platform`.
Generators `tools/procgen/assets/ea_aegis.py`, `parts/ea_aegis_{solids,hull,guns}.py`, `styles/ea_aegis.py`.

## Reference

- Outlines and proportions: Badhaircut55's Aegis kit, six STLs in `assets/source/ea_aegis/` (CC BY-NC-SA, [third-party](../../third-party.md)). The hull is
  drawn new from closed solids; `test_the_outlines_are_the_kits` holds body, pod, and exchanger to 90 % of the kit's outlines.
- Three stills of the show, kept out of the repo, gave the parts the kit lacks: the white rods, the lattice booms and what they carry, the gold boxes and
  round tanks, the blue lamps, the exchangers a little farther out, and all colors.
- Size: 400 m through the tips of the three heat exchangers (Q567). The body is 84 m wide.
- The drawing's frame is the kit's: z along the big gun, the foot's ring at 0, one unit 2.374 m. `place` turns it into the ship's, the big gun ahead.

## Parts

| Section | Parts | Share of the hull points |
|---|---|---|
| `gun` | the heavy particle cannon | 0.16 |
| `collar` (bridge) | the dark collar and shoulder, the turrets' seats; the command center that runs it | 0.12 |
| `body` (reactor) | the plated body, the rods, the four sensor heads, the blue lamps | 0.22 |
| `pod_port`, `pod_starboard` (magazines) | the studs the pods turn on | 0.07 each |
| `waist` (fuel) | gold boxes and tanks | 0.08 |
| `foot` | the flared foot, its ring, and three booms with a plate, a dish, and a cluster | 0.10 |
| `exchanger_1` to `exchanger_3` | the blue heat exchangers | 0.06 each |

- **The turrets and pods** are rigs of their own (`capital_gun_rigs.py`). A pod turns all the way round its stud, clear of everything; two of its 24 tubes fire and
  the rest are its store. A turret turns all the way round and tilts from -10 to 85 degrees, no lower than `FLOOR_DEG` where the hull or a pod stands.
- One 2048 px atlas for the hull, 512 px and 1024 px for turret and pod. Far levels from 12 and 40 lengths.

## In the game

| | |
|---|---|
| Hull points | 10,000 |
| Heavy particle cannon | one, fixed ahead: the whole platform turns to aim it |
| Medium plasma guns | three turrets on the shoulder |
| Torpedoes | four tubes, two a pod, 40 rounds in all, none refilled in a fight; a pod turns 30 degrees a second |
| Weapon numbers | the Warlock's, damage scale 2.6 |
| The hull | turns at up to 20 degrees a second, 8 a second faster each second, and rolls so that its pods bear |
| Its place | it keeps a post ([platforms](../../architecture/capital-ships/platforms.md), §22.36); 2 m/s2 to every side |
| Drive | eight small thrusters and no main engine; the spec says `gravitic`, the framework's word for a hull that is pushed without nozzles |
| Heat exchangers | with all three gone the reactor blows after 60 s (§22.36) |
| Crew | none: no voice and no escape pods |

- **Balance** (`P2`, `P3`, and `P3b` of `tests/balance/fights.json`, five fights each): one beats a Hyperion every time with about 70 % of its hull left; an Omega beats
  one every time and keeps about half its hull; two beat an Omega every time. By the scores' rule that is worth about 75, between the Hyperion's 60 and the Omega's 100.
- **In play:** `platform lay ea_aegis` in the console, a scenario's `platforms[]`, and the scenario `ea_aegis_post`.
- **Tests:** `tools/procgen/tests/test_ea_aegis.py`, `tests/integration/test_ea_aegis.gd`, `test_platform_threads.gd`.
