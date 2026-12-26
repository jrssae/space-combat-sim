# Native core: The pilot kernels (T16, N2).

## The pilot kernels (T16, N2).
```
native/src/kernels/pilot.rs           avoid, fire_lane, context_lists: AvoidanceMath, FireLane and AiContext.refresh's split
native/src/pilot_kernels.rs              ScsPilotKernels: binds the core's rows (or rows loaded from arrays) and hands answers over
```

- **What moved.** The three loops over a thinking ship's contacts: the avoidance filter over its contacts and statics,
  the fire lane, and the hostile and friendly split of `AiContext.refresh`, each a kernel over the core's rows. The first
  two answer the game through one native call per question; the GDScript stays the reference and answers whenever a
  perception is not on the rows. The split (`context_lists`) is not called from GDScript: handing its five lists back
  costs more than `AiContext.refresh`'s own loop, so it waits for T17's native brains.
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
- **The facades.** `AvoidanceMath.filter_seen(p, radius, v_des, exempt_id, seed)` (the driver), `FireLane.clear_seen(p,
  aim, range, target)` (the attack brain and the slash) ask the kernels over the core's rows when the perception is on
  them; otherwise (M4-T42) the kernels read the perception's own lists loaded as rows (`PilotRows`: row i the i-th
  contact, with a faction of its own whose relation is the contact's). `AvoidanceMath.filter` and `FireLane.clear` take a
  plain list the same way. The GDScript loops they matched bit for bit went in M4-T42, their answers recorded first
  (`pilot_kernels.json`, the facades case of `pilot_kernels_in_play.json`). `AiContext.refresh` stays its own GDScript
  loop (faster than taking the kernel's arrays apart).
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
- **Big hulls that move, turn and break up.** The filter alone takes a hull as it stands. Three things go with it:
  - *A hull's pieces go with their ship.* A drum or a hold's gears has a row of its own with no velocity; `Rows::carried` names the
    row of the ship it rides on, and `Rows::moves_at` gives that ship's velocity. One that goes round (`Surface::turns`) is kept off
    as the ring it sweeps, near the player and far off, where its body in Jolt rests at the turn it was built with.
  - *The way out* (`brain_behaviours/way_out.rs`, after the filter in `Brain::think`). About five times a second a ship's way is
    followed 3 to 20 s on (the time it needs to turn its nose and move 150 m aside) against each big hull near it, as that turns.
    It takes over in two cases only: the hull's turn makes the two meet clearly sooner than a still hull would, or the ship already
    does all it can to stop and still meets it. Then it takes the way of 26 with the most room, thrusters at once and mains once the
    nose is round. It waits until the last moment: while some way out would still be clear 0.6 s later the ship flies on, so an attack
    run that breaks off by itself is left alone. A slow ship also sees big hulls sooner
    (`SURFACE_SIGHT_MAX_M`). A docking lane, a wing keeping clear of its carrier (`sweep.rs`) and a rammer's target are left out.
  - *The pieces of a wreck* (`wreckage.rs`). `CapitalWrecks` names its chunks to the brains (`set_wrecks`) when a ship comes apart; each
    launch reads where they are into rows of their own, copied into the job, which only the avoidance reads. From outside its ball a
    piece is gone round as a rock is, inside it its boxes count.
  - Only the native brains have the last two; the plain GDScript brains (`idle`, `patrol` in a scenario) have the filter alone.
- **What it costs.** A look for a way out near a hull of 80 boxes 7 to 18 us, one that has to choose a way up to 515 us, at most every 0.15 s
  (`way_out_cost`, an ignored test); nothing far from big hulls. Per call on a 13-contact perception: avoidance 1.35 us native against 4.0 in GDScript, a lane check
  0.83 against 3.0, the context split 3.8 against 3.4 (its five result arrays cost more than the short loop, hence not
  called). No measurable change in the think stage (Cycle log, M4-T16): the per-ship plumbing costs about what the
  kernels save, and the brains and the scan queries are what a think pays for.
