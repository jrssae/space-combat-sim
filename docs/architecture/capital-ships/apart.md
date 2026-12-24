# Architecture: Factions and capital ships, keeping apart

### §22.28 Capital ships keep apart (Q304)

```
native/src/capital_brain/apart.rs          `keep`: the course a captain picked, cut so that it neither closes on another capital too fast nor turns into it
native/src/capital_brain.rs                the think: called on the captain's course, before the detour round stations (§22.25) and rocks (§22.22)
data/capitals/capitals.json                `capital_brain`: `apart_m` (150; 0 switches it off)
```

Captains of a side fly at the same target and hold the same range from it, so ships abreast come together as they close in, and hulls of over a
kilometer sweep through each other as they turn. A capital is slow to stop aside, and dies of a touch at 6 m/s. So every course is checked in the capital brain's think (AI job, 5 Hz, frozen rows, no
randomness).

- **Who.** Every capital that steers by its brain, against every other capital with a brain within 10 km, friend or foe. Not one on orders to hold or
  fly, one the player flies, or one that has its way out (its own point, a friend's, a gate). Others do not see such a ship as steering either:
  they keep clear of it as it moves.
- **The gap.** Each hull is a round bar along its keel (the clear shot's `Bar`). The gap is the least between two bars as they lie, half way round to
  the headings their helms hold, and there.
- **Closing.** Along the line between the two nearest points a ship comes no faster than half its thrust along that line stops it with `apart_m` to
  spare: its engines for a neighbor ahead or astern, its side thrusters for one abeam. Nearer than `apart_m` it opens the gap, at most at 8 m/s. The rest of
  its course stays as it was. Several neighbors are weighed together.
- **Turning.** A turn that would leave less than 30 m waits. Of two that want to turn at once, the one that joined first goes.
- **Too fast already** on a neighbor beside its way, its bow comes round to point past that one, when it can do so clear of the others, so its mains do not
  push it on. One straight ahead (its target, as a rule) is braked for, the bow held. A gravitic hull needs none of that.
- **What wins.** The detours: with a station, a wreck or a rock in the way, their course is flown and the neighbor is not looked at for as long. A move for
  a clear shot (§22.23) plans its way clear of every hull itself, and is held to this rule under way.
- **Tests.** Rust `capital_brain::apart::tests` (ships abreast close in and turn 100 m apart or more; without the room they touch; one alone or far
  off keeps its course; the same on quick helms; the bow stays on a target ahead); GUT `test_capitals_apart` (two and three Omegas on one target without a ram,
  three battlecrabs 1.3 km apart without a touch; 1 and 6 threads, threaded and delayed).
- **Known gaps.** In a long chase at over 170 m/s, ships need their engines to keep up and cannot also hold each other off. Captains do not spread
  round a target on purpose.
