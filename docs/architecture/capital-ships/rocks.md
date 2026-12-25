# Architecture: Factions and capital ships, rocks

### §22.22 Capital ships round rocks (Q148)

```
native/src/capital_brain/rocks.rs          the detour round the rocks ahead of whatever course the helm holds
native/src/capital_brain/fields.rs         whole fields: which hulls keep out of one, the edge they wait at, the way out of one they stand in
native/src/capital_brain/gaps.rs           a long hull among rocks with no clear line: slow down, turn onto a gap, go on through it bow first
src/world/asteroid_belt.gd                 `build` registers the field's box and spacing (`StaticRows.register_field`, `SimCore.set_rock_fields`)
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
- **Whole fields (Q220).** A hull whose sphere with its pad is wider than the usual space between a field's rocks (the cube root
  of the box's volume a rock) does not thread it: the Omega, the Nova and the Hyperion at every density the game has, the strike
  carrier at none. The field's box counts as one more hull in the detour round stations (§22.25), so a course that crosses it,
  an order's or the brain's own, goes round it past the nearest edge that is clear. The box is told once, from one rock's place,
  whose row says where the field is now: a rebase or a drift needs no push. A rock is found by its row id, not by its body: it
  has none.
  - **Its enemy or its charge is inside:** it goes to the field's edge nearest the place it wants (its stand range off the enemy,
    its post beside the charge), waits there and lets its guns and fighters reach in. It never enters.
  - **Its way out is inside** (a gate, a jump point): it has to go in, by gaps from four of its radii off the edge on.
  - **It stands inside already:** bound for a place in the same field it stays, among the gaps; bound elsewhere it takes a short
    way out where that is much shorter than its own way.
  - **Left alone:** a held ship told to close in, a run through its own opened point, a move for a clear shot, and the ship the
    player flies, by hand or by autopilot (neither uses the orders' path).
- **Slowing (Q220).** A hull with real retros (`HelmSpec.retros`; not the strike carrier or the G'Quan) inside such a field, or
  anywhere its sphere has no clear line, flies by its girth instead of its sphere: it holds the speed its retros can stop in the
  free run ahead, stops before it turns from one gap onto another, turns only where its bow and stern sweep clear, backs out of
  a pocket and goes on when a line opens. Sliding, it is judged by the box round its hull, not by the round its girth sweeps.
  Bound for a place among the rocks it takes the gap that brings it nearest there. Too fast to stop short, it slides aside while
  it brakes.
- **Readouts.** `capital_helm_state`'s fifth entry, `CapitalShip.helm_state()["detour"]`, and `on a detour` in the `capital`
  and `capbrain` helm lines.
- **Cost.** About 1.6 us a think a capital (0.13 us a tick at 5 Hz), 75 us at worst when the search runs in a cluster (release
  build, the Rust model's belts). Not measured for fields and gaps. By reasoning: a field costs a big hull one box test a think,
  and a smaller hull one comparison. The gap search runs only for a big hull among rocks: at most nine passes over up to 98 lines
  against the rock spheres within four radii (about 100 in the test field), so by estimate a few tenths of a millisecond in the
  worker at the very worst; most thinks are settled by its own way or the line it keeps.
- **Missions.** A field is still best kept out of a raid's way: the civilian escort's waves jump in 2.4 km above or below the
  3 km thick fields, so their carriers hang back and flee clear of them.
- **Tests.** Rust `capital_brain::rocks::tests` (a rock ahead bent round without slowing; rocks off the line, behind or past the
  look-ahead, and mines changing nothing; a gravitic bow and the lean; a rock on the bent line; 18 seeded crossings, by a model
  of the strike carrier's helm, of belts four times as dense as the escort's densest field: 48 rams flying straight, none
  steering); GUT `test_capital_rocks` (five strike carriers on orders across a seeded belt: none rams, all reach its far side;
  two rammed before) and `test_civilian_escort_waves` (the carrier that gets away flies without a ram-safe flag).
  `capital_brain::fields::tests` and `gaps::tests` (the three big hulls round, out of and into seeded fields; a fight at a
  field's edge and one inside); GUT `test_capital_fields` (the three round a field and out of one, three seeds each, and alike
  with 1 and 6 threads and on the delayed step).
- **Known gaps.** A big hull that finds itself among the rocks at 60 m/s can still ram one that lies nearer than it can stop. A
  big hull with weak retros (the G'Quan) goes round fields but does not slow inside one. Fields say nothing to where a jump
  point opens.
