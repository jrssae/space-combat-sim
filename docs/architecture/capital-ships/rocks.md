# Architecture: Factions and capital ships, rocks

### §22.22 Capital ships round rocks (Q148)

```
native/src/capital_brain/rocks.rs          the detour round the rocks ahead of whatever course the helm holds
native/src/capital_brain.rs                `steer_clear`: the detour, on top of the one round stations (§22.25), in every think's answer, orders or not
native/src/capital_helm.rs                 `Helm.detour`: flown in place of the heading and velocity until it runs out
```

A rock is a lethal ram for any hull, so every capital steers round the rocks in its path, whoever steers it (§22.10).

- **Where.** In the capital brain's think (the AI job, 5 Hz, frozen rows). The course the helm will hold after the join (the
  brain's, or `set_course` orders) goes through the fighters' avoidance filter (`pilot::avoid`) over the rocks (not mines)
  whose surface comes within the hull's sphere, a 60 m pad and the filter's 15 m margin of its line over its look-ahead,
  found with one query of the job's broad phase. A bent course is the answer's detour, applied at the join against the
  entry's stamp; the helm flies it level, in place of its heading and velocity, until two beats on unless the next think
  renews or drops it (a ship gone to the tier lets it run out). The tie on a dead-on rock is the ship's seeded hash, so 1 and
  6 threads and threaded or delayed steps agree.
- **Look-ahead.** A quarter turn from rest, a slide aside past a 150 m rock on its better thrust, and 5 s, held to 20 to 90 s
  (the strike carrier: 22 s, 1.3 km at 60 m/s).
- **Turn, not slow.** The course is weighed at the speed it already has and the detour keeps it: a hull with no retros would
  have to turn its stern to the rocks to brake. Its bow leans into the bend (`lean_toward`, up to 60 degrees) so the mains help
  the side thrusters; a gravitic hull keeps its told bow. When the summed dodges among close rocks still meet one, it keeps the
  detour it flies while that is clear, else takes the line nearest its way clear of every rock in its look-ahead (cones of 6
  to 90 degrees, 8 bearings each from its tie).
- **Readouts.** `capital_helm_state`'s fifth entry, `CapitalShip.helm_state()["detour"]`, and `on a detour` in the `capital`
  and `capbrain` helm lines.
- **Cost.** About 1.6 us a think a capital (0.13 us a tick at 5 Hz), 75 us at worst when the search runs in a cluster (release
  build, the Rust model's belts).
- **Missions.** A field is still best kept out of a raid's way: the civilian escort's waves jump in 2.4 km above or below the
  3 km thick fields, so their carriers hang back and flee clear of them.
- **Tests.** Rust `capital_brain::rocks::tests` (a rock ahead bent round without slowing; rocks off the line, behind or past the
  look-ahead, and mines changing nothing; a gravitic bow and the lean; a rock on the bent line; 18 seeded crossings, by a model
  of the strike carrier's helm, of belts four times as dense as the escort's densest field: 48 rams flying straight, none
  steering); GUT `test_capital_rocks` (five strike carriers on orders across a seeded belt: none rams, all reach its far side;
  two rammed before) and `test_civilian_escort_waves` (the carrier that gets away flies without a ram-safe flag).
- **Known gaps.** Turning alone cannot take a kilometer-long hull (an Omega turns 1 degree a second) through a belt whose
  rocks lie 200 m apart; nothing yet slows a hull with retros or routes one round a field.
