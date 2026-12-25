# Architecture: Factions and capital ships, rocks

### §22.22 Capital ships round rocks (Q148)

```
native/src/capital_brain/rocks.rs          the detour round the rocks ahead of whatever course the helm holds
native/src/capital_brain/bends.rs          a hull whose sphere has no room between the rocks: at speed onto the line its cross-section fits through
native/src/capital_brain/gaps.rs           the same where no such line is to be had: slow down, turn onto a gap, go on through it bow first
native/src/capital_brain/fields.rs         whole fields: which are too dense for a hull, the edge it waits at, the way out of one it stands in
src/world/asteroid_belt.gd                 `build` registers the field's box, spacing and rock size (`StaticRows.register_field`, `SimCore.set_rock_fields`)
native/src/capital_brain.rs                `steer_clear`: the detour, on top of the one round stations (§22.25), in every think's answer, orders or not
native/src/capital_helm.rs                 `Helm.detour`: flown in place of the heading and velocity until it runs out
```

A rock is a lethal ram for any hull, so every capital steers round the rocks in its path, whoever steers it (§22.10). It flies into
and through asteroid fields and round their rocks one by one; it goes round a whole field only when that is too dense for its hull.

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
- **Through a field by its cross-section** (`bends`). Where a field's rocks usually lie closer than one and a half times the width of the
  hull's sphere (the Omega, the Nova, the Hyperion and the G'Quan in every field of the game), it looks at all rocks within four of its
  radii, or its look-ahead if that is more, and flies bow first and level, so that only its width and height, each with a 60 m pad,
  have to pass.
  - **A line counts** when the hull, turning its bow onto it and sliding its motion over meanwhile, meets no rock, and has room to stop
    beyond.
  - **Which one:** its own way as soon as that is open; else the line it flies, edging off it by up to 20 degrees where it gets tight;
    else, in cones round its way and no more than 90 degrees off its bow, the first that is free as far as it
    looks, or failing that one with room to stop.
  - **How fast:** as it is told; at 70 and 45 % of that only when no line is to be had.
  - **Not bow first:** told to move more than 60 degrees off the bow it is to hold (backing off or sliding in a fight), it does that,
    as far and as fast as the box round its hull has room that way.
- **Slowing** (`gaps`). With no such line a hull with real retros (`HelmSpec.retros`) holds the speed they can stop in the free run
  ahead, stops before it turns from one gap onto another, turns only where its bow and stern sweep clear, backs out of a pocket and
  goes on when a line opens. Sliding, it is judged by the box round its hull. Too fast to stop short, it slides aside while it brakes.
  A hull with weak retros (the strike carrier, the G'Quan) would have to turn end for end: it keeps its speed and takes the bend that
  keeps it off the rocks longest.
- **A field too dense for the hull** (`fields::too_dense`). Between two rocks in its way a hull flies on average
  `spacing^3 / (4 (w + 60 + rock) (h + 60 + rock))` m: `spacing` the cube root of the field's volume a rock, `w` and `h` how far the hull
  reaches to its side and up, `rock` the root mean square of the rocks' radii. A field is too dense when that is less than 1.2 of the
  hull's radii and 0.3 of the way it stops in from 60 m/s, turning about included; with weak retros, 1.2 radii and the whole of that
  way. The shares are measured, on the safe side of where rams and stuck ships begin ([T154.md](../../milestones/m10/T154.md)). Of the
  capitals only the Sharlin, the Avioki and a Battlecrab grown to 2 km go round the game's fields. Such a
  field's box counts as one more hull in the detour round stations (§22.25), so a course that crosses it goes round it past the nearest
  edge that is clear.
  - **Its enemy or its charge is inside:** it goes to the field's edge nearest the place it wants (its stand range off the enemy,
    its post beside the charge), waits there and lets its guns and fighters reach in.
  - **Its way out is inside** (a gate, a jump point): it has to go in, by gaps.
  - **It stands inside already:** bound for a place in the same field it stays, among the gaps; bound elsewhere it takes a short
    way out where that is much shorter than its own way.
- **Where a field is.** Its box is told once, from one rock's place, whose row says where the field is now: a rebase or a drift needs no
  push. A rock is found by its row id, not by its body: it has none.
- **Left alone.** A held ship told to close in, a run through its own opened point and a move for a clear shot do not go round a dense
  field; the ship the player flies, by hand or by autopilot, uses none of this.
- **Readouts.** `capital_helm_state`'s fifth entry, `CapitalShip.helm_state()["detour"]`, and `on a detour` in the `capital`
  and `capbrain` helm lines.
- **Cost.** About 1.6 us a think a capital (0.13 us a tick at 5 Hz), 75 us at worst when the search runs in a cluster (release
  build, the Rust model's belts). Not measured for fields and gaps. By reasoning: a field costs a hull two comparisons and a few
  products a think. A big hull at a field looks at up to 400 rock spheres (about 280 at the game's density) for each line it weighs. Most
  thinks weigh one or two, its own way and the line it flies: a few microseconds. A search weighs up to 34 lines a cone set, pad, range
  and speed, a few hundred at worst, by estimate about a millisecond in the worker for that one think.
- **Missions.** A field is still best kept out of a raid's way: the civilian escort's waves jump in 2.4 km above or below the
  3 km thick fields, so their carriers hang back and flee clear of them.
- **Tests.** Rust `capital_brain::rocks::tests` (a rock ahead bent round without slowing; rocks off the line, behind or past the
  look-ahead, and mines changing nothing; a gravitic bow and the lean; a rock on the bent line; 18 seeded crossings, by a model
  of the strike carrier's helm, of belts four times as dense as the escort's densest field: 48 rams flying straight, none
  steering); GUT `test_capital_rocks` (five strike carriers on orders across a seeded belt: none rams, all reach its far side;
  two rammed before) and `test_civilian_escort_waves` (the carrier that gets away flies without a ram-safe flag).
  `capital_brain::fields::tests`, `bends::tests` and `gaps::tests` (the three big hulls through seeded fields, after an enemy inside, out
  of a field and round one too dense; which field is too dense for which hull); GUT `test_capital_fields` (the three and a G'Quan the
  same way, and alike with 1 and 6 threads and on the delayed step).
- **Known gaps.** A ship that finds itself at 60 m/s among rocks three times as dense as the game's can still ram one that lies nearer than
  it can bend or stop (3 of 120 flights). A hull with weak retros can miss a goal among rocks twice the game's size and come back to it
  in long loops, or graze one there. Fields say nothing to where a jump point opens.
