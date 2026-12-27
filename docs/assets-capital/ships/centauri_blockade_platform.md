# The Centauri blockade platform

`assets/generated/centauri_blockade_platform` and its guns, `centauri_blockade_platform_ring`. Class `cruiser` (its budgets), catalogue role `platform`.
Generators `tools/procgen/assets/centauri_blockade_platform.py`, `parts/centauri_platform_{solids,hull,guns}.py`, `styles/centauri_platform.py`.

## Reference

- Four stills of one shot of the show, kept out of the repo. No model of it was found, so the hull is drawn from them by the generator, and all of it is ours.
- Size: 100 m from one gun pod's outer face to the other's (Q569). The stills give no scale.
- The drawing's frame: ring radii (`RING_M`, 30.9 m), x ahead, y to port, z up, from the middle of the guns' ring. `place` turns it into the ship's.

## Parts

| Section | Parts | Share of the hull points |
|---|---|---|
| `cap` (bridge) | the mauve dome, its skirt, the pale rim and dark groove the ring turns in, the aerial | 0.36 |
| `stern` (fuel) | the block behind the cap with its fairing, tanks, boom and ball, and spikes | 0.24 |
| `body` (reactor) | the eight-sided dark body below, its violet slits, the framed port ahead, the long spikes | 0.40 |

- **The guns** are a rig of their own (`capital_gun_rigs.py`): a ring with an arm to either side that turns all the way round, and a pod at each arm's end
  that tilts 60 degrees up and down, one cannon above its axle and one below. They are one mount, `ring_guns`.
- **Room to turn.** Nothing of the hull comes within 15 cm of a pod or an arm at any bearing and tilt (`test_the_pods_and_arms_clear_the_body_at_every_bearing_and_tilt`).
  For that the stern block and the skirt's stern are a little shorter than in the stills, and the block's spikes leave its lower edge and point down.
- One 2048 px atlas for the hull, 1024 px for the guns. Far levels: 3,000 triangles from 12 lengths, 600 from 40.

## Paint

A mauve cap worn brown in blotches, a pale rim, a near black body with violet slits, and warm windows: `styles/centauri_platform.py`. The finish is dull, with a
broad, dim highlight on the cap and none on the body.

## In the game

| | |
|---|---|
| Hull points | 2,100 |
| Guns | four pulse cannons, all together every 0.45 s, 5 a bolt (44 a second), 1,800 m/s, 5,000 m, capitals first |
| Ring and pods | 40 degrees a second round, and as fast up and down |
| The hull | turns at up to 8 degrees a second, 4 a second faster each second, to keep a target near the middle of the pods' tilt |
| Its place | it keeps a post ([platforms](../../architecture/capital-ships/platforms.md), §22.36); 2.5 m/s2 to every side |
| Drive | gravitic, no nozzles and no glow |
| Crew | none: no voice and no escape pods |

- **Balance:** a platform counts 16 points ([scores](../shared.md#scores)). Four, against a ship without its fighters that starts 8,000 m off and flies as its captain
  likes: 3 of 5 against an Avioki (`P1` of `tests/balance/fights.json`), 5 of 5 against a Sunhawk (`P2`), 0 of 5 against a G'Quan (`P3`); six win 3 of 5
  against a G'Quan (`P3b`). A ship whose captain stays beyond 5 km, such as a Vorchan (its accelerators reach 7 km), is never hit.
- **In play:** `platform lay centauri_blockade_platform` in the console, a scenario's `platforms[]`, and the scenario `centauri_blockade`.
- **Tests:** `tools/procgen/tests/test_centauri_blockade_platform.py`, `tests/integration/test_centauri_blockade_platform.gd`, `tests/unit/test_platform_mesh.gd`.
