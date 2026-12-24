# Architecture: Factions and capital ships, a clear shot

### §22.23 A capital moves for a clear shot (Q239)

```
native/src/capital_brain/clear_shot.rs     when a captain moves for a clear line, where to, and the course there
native/src/capital_brain.rs                the think: the move in place of its own closing (approach and engage only); `Tuning::stand_range_m`,
                                           how far off its target a capital wants to fight, which approach, fight and move all ask
data/capitals/capitals.json                `capital_brain`: `clear_shot_wait_s` (3), `clear_shot_most_m` (9000; 0 switches it off)
```

Since a capital's guns hold for a friendly capital or station in their line ([§22.21](carrier-wings.md)), an AI captain whose line stays
blocked moves until it is clear. Part of the capital brain's think (AI job, 5 Hz, frozen rows); no randomness but the ship's
seeded hash.

- **Who.** A captain in approach (within 1.5 of its main range) or engage, with `friendly_fire` on. Not one on orders to hold or fly,
  screening, launching or withdrawing, nor a ship the player flies. Closing in, it minds only a friend that stands in its own way too.
- **Blocked.** More than half the firepower that bears on its target in reach (its mounts gathered in six parts of the hull) meets a friendly big
  hull's surface. Fighters and wrecks never count. Come round a station for its line, it wants that wholly clear: more than a tenth held, with
  40 m to spare, and it looks again.
- **When.** After 3 to 4.5 s, unless the line clears by itself within 20 s as all fly on. Every move or vain search doubles the wait (at most
  five times), until the line has been clear for 60 s: two ships in each other's lines do not dance.
- **Where.** A place round its target, at its range or, when it is further off than it fights from, at the range it fights at; past a
  station too broad for that at 1.3 or 1.6 of its range. Eight bearings round the line, 75 m to 10 km round, at most 100 degrees and
  9 km of way. It takes the place it reaches soonest, then the nearest on the way there that serves: its line clear with 40 m to spare, out
  of the lines its friends fire along, and its way 80 m clear of every hull (led by its motion for up to 30 s) and rock. Past a
  ship it takes a move of at most 45 s at first, doubled with each try, since ships move on by themselves; a station stays, so there is no limit.
- **How.** Straight, or first square out from its line and then in, past a station it lies before: an Omega turns 1 degree a second and cannot
  hold a bend (it swung kilometers past an arc). A slide or climb with its facing kept when that is sooner, else it turns its mains onto the
  way, lights them once its bow is nearly round, brakes and turns back (a ship that fights broadside keeps that flank to its target). It ends as
  soon as its line is clear. Past a station it then fights from there while its guns reach, and does not close in through it. Blocked, a
  ship does not close into what stands right ahead. It backs off a hull it lies against, or that leaves it no room to turn, at 10 m/s,
  never out of its main range.
- **Others.** A friend on a move counts as where it is and as where it is going; of two that set off at once the one that joined first has its way; one
  closing in lets a friend on its move past. Ships abreast, moving or not, keep room between their hulls ([§22.28](apart.md)).
- **What wins.** The detour round rocks (§22.22) and the withdrawal. The one round stations ([§22.25](stations.md)) waits: the move looks at its own way. Under way it looks at the next 1 km at each think and brakes when that is no longer
  free.
- **Time.** Past a ship 20 to 60 s. Past Babylon 5, from near its hull: 190 to 280 s, so 6 minutes is what `test_clear_shot` allows an Omega (1 degree a
  second, 0.1 m/s2 aside).
- **Cost.** The think per capital and tick: nothing more with nobody in the way, 4 to 7 µs more in a fleet abreast (15 to 22 before), up to 14 µs more at
  Babylon 5. A search may ask for 200 hull surfaces a think and goes on where it stopped at the next one, so the worst ticks (3 to 7 ms)
  stay as they were.
- **Readouts.** `CapitalBrains.brain_state`'s `clear_shot_m` (the way left), and "moves for a clear shot" in `capbrain info`.
- **Tests.** Rust `capital_brain::clear_shot::tests`; GUT `test_clear_shot` (an Omega round Babylon 5; two that fire through each other settle without a
  ram; 1 and 6 threads, threaded and delayed).
- **Known gaps.** A hostile hull or station between a ship and its target is no reason to move (guns do not hold for it): a raider capital still
  flies against Babylon 5.
