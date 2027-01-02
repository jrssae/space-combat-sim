# Native core: The pilot kernels (T16, N2).

## The pilot kernels (T16, N2).
```
native/src/kernels/pilot.rs           avoid, fire_lane, context_lists: the avoidance filter, the fire lane, a pilot's hostiles, friends and leader
native/src/kernels/round.rs           steer: the way round a big hull that stands in a pilot's way
native/src/surface/way.rs             where a straight way meets a hull, and the corners a way round clears
native/src/pilot_kernels.rs              ScsPilotKernels: binds the core's rows (or rows loaded from arrays) and hands answers over
```

- **What moved.** The three loops over a thinking ship's contacts: the avoidance filter over its contacts and statics,
  the fire lane, and the split of its hostiles and friends, each a kernel over the core's rows. The native brains call all
  three; GDScript asks only the avoidance, for a brain that thinks there (`IdleBrain`).
- **How a ship reaches its rows.** A core scan's rows are the core's, in the same order, so the indices the scan picked a
  list from name the core rows of its contacts: `ContactScan.picked_rows` holds those of the latest list handed out. The
  driver puts them in the perception beside `contacts` and `statics` (`contact_rows`, `static_rows`), with the scan's
  `pilot_kernels()` and the ship's `relation_row` (its `Factions.Relation` to each faction of the core's table, made once
  per faction per scan, since the kernels never call `Factions`). `Perception.on_rows()` is true when the kernels are there
  and both row lists line up with their lists.
- **The rows are frozen from the sync to the last driver** (the contract the kernels, T17 and T18 rest on). The scan's
  contacts are copies of the rows as of the scan; the kernels read the live rows. `ScsSimCore.rows_version` grows on every
  sync, resync of touched bodies and rebase shift, the scan notes it when taken, and `pilot_kernels()` gives nothing once
  it moved (asked on every call), so a resync or rebase later in the same frame (a test, the console, a bench hook) sends
  that tick's remaining questions to the perception's own lists (the GDScript until M4-T42). In the game's tick order
  nothing changes the rows between -11 and the drivers' end. `ContactScan.pilot_kernels_on`, the test seam that paired
  the kernels alone against the GDScript, went in M4-T42.
- **The facades.** `AvoidanceMath.filter_seen(p, radius, v_des, exempt_id, seed)` (the driver) and, in the tests,
  `FireLane.clear_seen(p, aim, range, target)` (`tests/fixtures/fire_lane.gd`) ask the kernels over the core's rows when the perception is on
  them; otherwise (M4-T42) the kernels read the perception's own lists loaded as rows (`PilotRows`: row i the i-th
  contact, with a faction of its own whose relation is the contact's). `AvoidanceMath.filter` and `FireLane.clear` take a
  plain list the same way. The GDScript loops they matched bit for bit went in M4-T42, their answers recorded first
  (`pilot_kernels.json`, the facades case of `pilot_kernels_in_play.json`).
- **Bit for bit.** The kernels repeat the GDScript's arithmetic: 32-bit vectors, 64-bit scalars, a scalar rounded to 32
  bits before it scales a vector, division where the engine divides, the engine's `Basis(axis, angle)` for the tie's turn
  (`cosf` and `sinf`, as the engine calls them), and the tie angle in the engine's `deg_to_rad` form (`x * (PI / 180)`,
  checked bit for bit through `ScsPilotKernels.tie_angle`). The tie-break is passed in as `hash(seed)` from GDScript, so the kernel
  holds no hash of its own. `test_pilot_kernels` compares the kernels with the recorded GDScript answers on seeded contacts (ties on top of the ship and on a dead
  centre course, the margin, matched velocities, rocks and mines, lanes grazed at their edge), and
  `test_pilot_kernels_in_play` on the core's rows and through the driver.
- **Thread-ready (for T18).** Each kernel is a pure function of the frozen rows and one ship's inputs: no statics, no
  caches written during a pass, any tie-break passed in; `context_lists` writes only the output struct its caller owns.
  The module is `kernels/pilot.rs`, under the same engine-free guard as the other kernels. The shell's
  `ScsPilotKernels.context_lists` shares one scratch per shell (one shell per scan), so T18 calls the kernel with a
  `Lists` per ship, never that method from several threads.
- **Two heavy ships.** The filter asks where a ship means to go. One too weak to be on that way in time to dodge meets a civilian by how it
  drifts, so it is asked that way too: two freighters that turn onto their lanes beside a station see each other some 10 s ahead.
- **Round a big hull** (`kernels/round.rs`, before the filter in `Brain::think`). The filter keeps a ship off each volume of a hull, but head-on those dodges
  cancel out and it would hang in front. So one rule turns the way itself, for every pilot and every hull larger than its own ship:
  - *When.* The straight way to where the pilot is bound (`Wish.goal`: a waypoint, a place in the formation, a target; with no such
    place, the next 8 s of its wish) is tested against the volumes of the hulls it sees, as each of them sees it, moving. A drum or a
    turning ring counts by all it sweeps, however it stands. Of a hull with one part in sight all parts are seen
    (`contact::see_whole_hulls`): a pilot that planned its way round Babylon 5's frame alone would meet the drum behind it. A way that
    meets none is never turned, so a bay, a ring or a gap wide enough is flown through, and a goal beside the skin or on it is
    reached from its own side.
  - *Which way.* Of 16 sides all round its course, laid out by the hull's own axes so that ships abreast go round abreast, the one with
    the least turn that clears every corner ahead, at up to 25 m more than its keep-off. Dead center the ship's own hash settles it. A
    wall that lies aslant across the way counts to its end, also where that is behind the ship. Another hull that stands in that way, or
    a wreck's next piece, joins the first, and both are gone round as one.
  - *It keeps to it.* The side (`round::Side`, in the brain) shifts by at most 15 degrees twice a second to follow a hull that turns,
    and is forgotten 4 s after the way is free.
  - *No faster than it can.* A ship that could not get aside in time at its speed slows toward the hull as it goes round, with every
    engine that helps (`Side::tight`; its mains only once the nose is near the way they are to push); then it keeps its side, and the
    way out below steps in only for a hull that swings. The filter keeps it off the hulls by the way it turns onto, not by the way it
    still drifts (`pilot::avoid_on_course`). Past the hull its nose stays on the burn back until it is on course.
  - *With a berth* (civilians that run, a wing changing sides) everybody bound for the far side goes the same way round the long axis.
  - *Not for* a docking lane, a rammer, a wing keeping clear of its carrier (`sweep.rs`), a captain (§22.25), nor a far-off ship on the
    lean think unless it attacks. The player's hands are never on it. No guns are fired while going round.
- **Big hulls that move, turn and break up.** The filter alone takes a hull as it stands. Six things go with it:
  - *A hull turns about its center of mass*, which is not where its body lies (342 m aft of it in the Drakh carrier, 81 m in the Nova):
    `capital_surfaces.gd` tells the core with the hull's volumes, and `hull_ahead::turns_about` gives the point.
  - *In the box but not in the hull.* The boxes the filter goes by stand up to 100 m off the skin, and a turn can put a ship inside one. In there
    it goes by the convex hull the box was fitted to (`surface/inside.rs`), and a ship in the solid itself is shown one way: the shortest out of
    all the volumes it is in.
  - *A hull's pieces go with their ship.* A drum or a hold's gears has a row of its own with no velocity; `Rows::carried` names the
    row of the ship it rides on, and `Rows::moves_at` gives that ship's velocity. One that goes round (`Surface::turns`) is kept off
    as the ring it sweeps, near the player and far off, where its body in Jolt rests at the turn it was built with.
  - *The way out* (`brain_behaviours/way_out.rs`, after the filter in `Brain::think`). About five times a second a ship's way is
    followed 3 to 20 s on (the time it needs to turn its nose and move 150 m aside) against each big hull near it, as that turns. It
    takes over in two cases only: the hull's turn makes the two meet clearly sooner than a still hull would, or the ship already does
    all it can to stop, or to get round a hull that swings, and still meets it. Then it takes the way of 26 with the most room,
    thrusters at once and mains once the nose is round. It waits until the last moment: while some way out would still be clear 0.6 s
    later the ship flies on, so an attack run that breaks off by itself is left alone. A slow ship also sees big hulls sooner
    (`SURFACE_SIGHT_MAX_M`). A way that would bring it within 15 m of another small ship near it in the next 5 s is no way out; only
    when no other keeps off the hulls is one of those flown, for a hull is worse than a wingmate. With no way clear at all it stays on the
    one it is on unless another gives it half a second more: each change costs it a turn of the nose. A hull kilometers long counts as
    turning, and its turn as growing or going over into another, by what its ends do (20 m/s, 30 m/s2), not by its rate alone. The hull is followed by
    `hull_ahead.rs`, which the docks use too ([§22.11](../capital-ships/carrier-launch.md)). A docking lane, a wing keeping clear of its
    carrier (`sweep.rs`) and a rammer's target are left out.
  - *The pieces of a wreck* (`wreckage.rs`). `CapitalWrecks` names its chunks to the brains (`set_wrecks`) when a ship comes apart; each
    launch reads where they are and their speeds against the World's rest into rows of their own, copied into the job, which only the
    avoidance and the way round read. Each piece is its boxes, as a living hull is; pieces too close together to fly between are gone round as one.
  - *The arms of a jumpgate* (`kernels/bars.rs`, `gate_rows.rs`). `GateArms` tells the core of every gate's body and its four arms, each the
    box round the gate's own collision shapes named after it, whenever the gates in the World change. Each launch reads where the gates are into
    rows of their own, one a gate, so a pilot farther than 2 km from a gate's bounds pays one distance. Nearer, an arm in its way is gone
    round as a bar: aside by the way that passes it nearest, soon enough that it need not brake; close to it its skin counts as any
    hull's. The way out knows the arms too. A ship on the traffic control's orders goes round them while it waits or lines up; on its
    run-in through the mouth only when it dodges somebody. Captains go round them as round a station (§22.25).
  - Only the native brains have the last three; the GDScript `idle` brain has the filter alone.
- **What it costs.** A look for a way out near a hull of 80 boxes 7 to 18 us, one that has to choose a way up to 515 us, at most every 0.15 s
  (`way_out_cost`, an ignored test); nothing far from big hulls. Per call on a 13-contact perception: avoidance 1.35 us native against 4.0 in GDScript, a lane check
  0.83 against 3.0, the context split 3.8 against 3.4 (its five result arrays cost more than the short loop, hence not
  called). No measurable change in the think stage (Cycle log, M4-T16): the per-ship plumbing costs about what the
  kernels save, and the brains and the scan queries are what a think pays for.
