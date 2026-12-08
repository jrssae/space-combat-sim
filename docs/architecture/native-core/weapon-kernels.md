# Native core: The weapon kernels (T20).

## The weapon kernels (T20).
```
native/src/weapon_kernels.rs      the kernels: a gun's pick, aim and gate, an interceptor's pick, a capital's strike target,
                                  a missile's guidance, a mine's trigger and blast; plain data in and out, no engine type
native/src/weapon_rows.rs         ScsWeaponRows: the turrets, strike state and mines as rows with no node, stepped over the
                                  core's rows once a tick (`step`, `mine_step`, `blast`, `mines_in_blast`) and per missile
                                  (`steer_missile`)
src/perf/native_weapons.gd        NativeWeapons: binds the stand-ins to the rows, keeps the hostility table, hands state back
src/perf/standins/                the director, turret, missile and mine stand-ins: the native path beside the reference
```

- **What moved.** Every per-tick loop of the battle's non-fighter weapons: each gun's pick (every sixth tick, staggered),
  aim step and fire gate, each interceptor's pick among the projectiles in reach, each capital's strike target and the
  beams and missile launches that use it, the mines' trigger checks and a blast's hulls, and a missile's proportional
  navigation. The director's two gathers (every flying hull and every projectile, 2.5 ms at `battle` 500) go too: the
  kernels read the core's rows and bolts. Until M4-T37 the GDScript stand-ins stayed the reference behind
  `perf_native_weapons`, and either path carried on from the other's state. M4-T37 removed the setting and the GDScript
  step; the stand-ins step only on the native rows, and their parity tests compare with recordings in `tests/fixtures/parity/`.
- **Who does what.** One `ScsWeaponRows.step` a tick decides, in the GDScript's order, which guns fire (with each bolt's
  start and velocity), which projectiles the interceptors shoot down, which beams fire at what, and which capitals launch
  at whom. The director then does it: it spawns the bolts, beams and missiles with the stand-ins' own code, spends the
  projectiles, and steps the capitals' engines and the carriers' launches as before. `MineStandin.step_native` asks
  `mine_step` for the mines set off (triggered, or touched by a fighter-sized hull; a bigger hull's candidates come back for
  its hit volumes, M7-T64), `blast` for each one's hulls and `mines_in_blast` for the mines its blast sets off, and still
  lays, retires and hurts. A missile's
  steering hook asks `steer_missile` for its velocity from its target's row. Every engine write stays in GDScript.
- **When the rows step.** Every tick the core synced: a body touched since the sync (hidden, shown or destroyed, so its row
  is stale) is read again first (`resync_touched_now`); with no core nothing steps. A missile
  whose target was touched reads the touched rows again and asks once more (M4-T44); with no core to read it flies
  straight on. In the game's tick order the director runs at -5,
  after the sync and before anything moves or is touched, so the rows step every tick of a battle.
- **Frozen rows.** The kernels keep no index into the rows between calls and cache nothing across a sync: each call looks
  its capitals and targets up by body id in the rows as they are, and the mines' grid is over their offsets from the belt's
  node, which no sync or rebase changes. A resync or a rebase between the sync and a call therefore leaves the answers
  equal to the GDScript's (the rows move with the nodes, `test_turret_kernel` rebases between the two). `rows_version` is
  not needed for that; a touched body is what makes a row stale, and the director checks for it.
- **Bit for bit.** The kernels repeat the stand-ins' arithmetic: `InterceptMath.solve` in 64 bits, the limited turn as the
  engine's `angle_to` (`atan2f`) and axis-angle `rotated`, the gate as `PulseCannonGate.update` with one muzzle, a turret's
  place as the engine composes a child's transform (`basis.rows[i].dot(offset) + origin`), proportional navigation with
  a scalar rounded to 32 bits before it scales a vector, and the same comparisons (`<` and `<=`) and tie-breaks. Hostility
  comes in as a table by the core's faction indices, built in GDScript from `Factions` when another table is active, the
  core knows a new faction or the active table changed a relation (`FactionTable.revision`, which the console's `relation`
  bumps). A blast's hulls come back in the core's `damageable` order; `MineStandin.step_native` then hurts them in the
  order the GDScript's mines walk them (the pool's ships, the capitals, the player, gathered only on a tick a mine goes
  off), and only those, so hit signals and kills fall in the same order on both paths. What differs: a capital's strike
  target walks the hulls in the core's order, which only matters for two hostile fighters at exactly the same squared
  distance; a target that leaves the tree (not hidden: removed) between the sync and the missile's step keeps its row for
  that tick.
- **Thread-ready (for T18).** Each kernel is a pure function: `retarget`, `aim_gun`, `gate`, `intercept_candidates`,
  `strike_target`, `steer`, `mine_hits`, `mine_touches`, `mines_in_blast` and `blast` read the frozen rows (or a turret's,
  mine's or missile's own inputs) and
  return a value or fill the output their caller passes. No statics, no interior mutability, no caches written during a
  pass. Two steps are sequential by nature and stay in the shell: the interceptors' resolve (each takes the best candidate
  not yet shot down this tick, `intercept_pick` over a per-tick spent mask) and the launches' turn round the capitals; T18
  runs the per-row parts in parallel and those two walks after. The shell's scratch (fighter rows, candidates, the spent
  mask, the mines' hits) is per shell.
- **Tests**: `test_turret_kernel` (the aim maths on seeded inputs, a seeded miniature battle logged tick by tick on both
  paths: picks, axes, aim errors, gate times, bolts, kills, beams and launches byte for byte, also across a rebase between
  the sync and the step and across native, GDScript, native in one run), `test_missile_kernel` (the guidance on seeded
  inputs, seeded flights at a weaving target side by side, a target hidden after the sync, no core), `test_mine_kernel`
  (hulls within a millimetre of a trigger's edge, a carrier's reach across the grid's slabs, a blast on pooled ships in
  the pool's order, a belt that goes off and is laid again on the same ticks, hits compared in the order they land),
  `test_weapon_rows_battle` (a seeded 30 s `battle` at 100: hits within 10 %; in one process the numbers follow the run's
  place, not the path: the first run gives the same counts on either path, and so does the second), and `test_sim_core`'s engine-free check
  of `weapon_kernels.rs`.
