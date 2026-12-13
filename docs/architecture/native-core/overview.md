# Native core: overview

## §17.13 The native core (T15)

```
native/src/sim_core.rs           ScsSimCore (its parts in native/src/sim_core/): one store of rows for every simulated entity, filled from the engine at the tick's
                                 sync points and read by every native kernel
native/src/rows.rs               Rows, Bolts and the row flags: the plain row tables, the only thing the kernels import from the crate
native/src/kernels.rs            the kernels' module list; one file each in native/src/kernels/ (contact, sweep, ram, flight, pilot, statics,
                                 rock_stream): every query and step over the rows, no way to the engine
native/src/ram_phase.rs          ScsRamPhase: the ram resolver's broad phase on the core's rows (the GDScript `RamBroadPhase` is gone; `kernels/tests.rs` holds its checks)
native/src/body_registry.rs (removed by M4-T42)
                                 ScsBodyRegistry: the core without its facade, for the scan's registry path
src/perf/sim_core.gd             SimCore: the facade; a node under World at priority -11 (sync_in) with an internal child at
                                 2 000 000 (sync_out); the `core` console provider is `sim_core_console.gd`
src/ai/contact_scan.gd, src/combat/hit_broad_phase.gd, src/combat/hit_resolver.gd, src/combat/ram_resolver.gd,
src/ship/flight_batch.gd         the four classes read the core (their own loads, for a world with no core, went with M4-T42)
```

- **What it is.** Phase 1 left four native classes, each loading its own copy of the world every tick: the registry's
  snapshot copied into the scan (1 000 rock rows included) and then into the contact field, the hit resolver's two gathers
  (hulls and bolts) packed and handed to the sweep, the flight step's direct-state read per ship, and the ram resolver's
  Dictionary per hull. The core is one struct-of-arrays store in the crate: a row per body (kind, radius, faction, flags,
  position, velocity, basis, angular velocity, name, hull, a handle), the static rows after them, the bolts in a table of
  their own (position, velocity, last step, faction, shooter, kind, hit radius), and rows with no node for what T20 adds
  (`add_row`, `row`: kind, id, faction, radius, flags, position, velocity, basis, angular, command, state). The kernels
  (`ScsContactField` queries, `ScsHitSweep.pairs_core` and `kept_pairs_core`, `ScsRamPhase.pairs`, `ScsFlightStep.step_core`)
  read the rows through `bind()` and never call the engine; T16 to T18 and T20 put their kernels beside them.
- **The tick's sync points** (§15.3's order with the core): `SimCore` at -11 does `sync_in` before the first driver (-10)
  builds the scan: every member body read once through the nodes' own getters (the registry's reads, M4-T09, plus the
  angular velocity), the static rows taken again from `StaticRows` when its version changed, the bolts read. The flight
  batch (-1) reads each ship's basis and velocities from its row (nothing moves a body between -11 and -1) and applies the
  forces through the physics server as before: the one write per ship per tick, kept at -1 because Jolt rounds the torque
  of a force at a point against the body's world position, so applying after the World's rebase (0) would change the bits
  on a rebase tick. The hit resolver (200) asks for the bolts again (`ensure_bolts_synced`), since they moved at 0, and the
  bodies touched since the first sync are read again then: a ship back from the pool gets its row (flagged late, at the
  end, so the scan's indices hold), a parked or destroyed one loses its hull flag. The ram resolver (210) reads the same
  rows. `SimCoreOut` at 2 000 000 does `sync_out`: it closes the tick's engine-call count and is the seam where T17's
  commands and T21's tier rows write back. A rebase shifts the node and bolt rows once (`rebased`, the same 32-bit add
  `global_translate` does); the static rows follow `StaticRows`' own shift at the next sync.
- **Lifecycle.** Members are registered once (`set_members`, when the `targetable` or `damageable` group changes) and keep
  a slot; a row's handle is its slot and a generation that grows each time the body turns active, so a ship back from the
  pool is a new row to anything holding the old handle (`row_of` answers -1 for it). Faction, name, kind, radius and the
  destroyed flag are read on activation and on `touch` (the facade touches a body when it is hidden or shown and when its
  hull emits `destroyed`); a hull-only body reads its destroyed flag every tick, as the tree gather does.
- **Parity is bit for bit** with each class's own load (the loads went in M4-T42; their outputs are recorded): the scan's
  rows equal the tree gather's (the registry's rule; `TreeRows` in the tests reads the tree the same way), the
  field reads the same values from the rows, the sweep and the ram phase build the same spheres and boxes from the rows
  in GDScript's precision and order (the hull rows in the `damageable` group's order, so ties fall the same way), the
  flight step reads the basis Jolt wrote back to the node after its last step, which is what the direct state holds too
  (`test_sim_core`, the seeded melee's digest, now in `test_core_state`, the seeded outcome runs in the Cycle log). What differs: a ship
  teleported without a visibility change between -11 and 200 (the console only) is swept at its -11 pose that tick, and the
  flight step reads a launched ship from the physics server on its launch tick (`fallback_reads`), as before.
- **The kernels hold no way to the engine.** Every query and step over the rows lives in `native/src/kernels/`
  (`contact.rs`, `sweep.rs`, `ram.rs`, `flight.rs`), and the row tables they read in `native/src/rows.rs` (`Rows`, `Bolts`, the row
  flags: plain columns of value types). The four classes are shells that bind the core and hand the results over; the
  flight step applies what its kernel gives through the physics server, the one engine write outside the sync points.
  `test_sim_core` reads both files line by line and fails on: a forbidden token (`Gd<`, `Variant`, `InstanceId`,
  `singleton`, `PhysicsServer`, a `godot_*` macro, `#[func]`, `GodotClass`, a property read `.get(&` or `.call(`, `Node`,
  `RigidBody`, the `Scs` classes, `pub use`, a block comment, `unsafe`; in rows.rs also `Object`, `Array` and `Packed`), a
  `use` outside the allow-list (`std::`, `godot::builtin::Vector3` or `{Basis, Vector3}` and `crate::rows::{Bolts,
  FLAG_RIGID, Rows}` for the kernels; `std::` and `godot::builtin::{Basis, GString, Vector3}` for the rows), and any
  `crate::`, `super::` or `godot::` path on a line that is not such a `use`. The task's report shows it failing on an
  injected `Gd<Node>`, an inline `crate::sim_core::ScsSimCore` call, a `super::` path and a `godot::meta::` path. What the
  test does not do: run the kernels under a call tracer; the claim rests on the source check and on the shells being the
  only callers. The engine seam test also checks that a tick full of queries and steps costs the sync points the same
  engine calls as a quiet tick (the sync reads nothing again for them) and that the flight step read no ship from the
  physics server. What is counted: the sync points' calls (`core.sync_calls`, one per engine getter, so they grow with the
  bodies and bolts) and the flight step's fallback reads for ships without a row (`core.fallback_calls`,
  `flight.fallback_reads`, 0 outside launch ticks). T18's threads rest on the same property: a kernel takes its rows and
  its own scratch (the flight kernel writes its nozzle forces into the buffer the caller passes) and shares nothing.
- **Settings and console.** `perf_native_core` (off = each class loaded its own copy) went with M4-T37: a world with a
  core always uses it. Provider `core` (`path`, `rows`, `bodies`, `statics`, `bolts`, `syncs`, `sync_us`, `bolts_us`,
  `core_sync_us`, `snapshot_us`, `select_us` (M5-T35), `sync_calls`, `fallback_calls`, `attribute_reads`, `touched`); `combat.source` and `combat.gather_us`, `ram.source` and
  `ram.gather_us`, `flight.source` and `flight.fallback_reads` say what each class read.
- **Tests**: `test_sim_core` (the lifecycle, the rebase, the round trip, the four classes' parity against the recorded
  loads, the engine seam) and the files of the four classes.
- **Every world attaches the core, one hull read (M4-T42).** Until M4-T42 only a world with batched ships had a core
  (`FlightBatch.attach` made it), so free flight (no ship pools), bare test worlds and their resolvers each read the tree
  their own way. Now `WorldFrame` attaches its `SimCore` as it becomes ready, and the stand-ins attach it when they get
  capitals or mines. One world per tree (the game only ever has one): a second world, while the first world's core is
  live, is refused its core with one error, and nothing takes over when the core's world leaves. The paths for a world
  with no core are gone: the body registry with `from_registry` and `from_tree`, the hit
  resolver's walk of hulls and bolts, the ram resolver's walk and its contact read per hull, the flight batch's server
  read, the contact field's GDScript query loops, and the resolvers' `use_core` and the scan's `use_native` switches. A
  tree with no world has no core: its scan sees nothing, its resolvers resolve nothing (`source` none) and its flight
  batch lets every ship fly its own model; the first ask about bodies there warns once a run
  (`SimCore.no_world_warnings`). The flight step still reads a ship with no row (back from the pool on its launch tick)
  from the physics server. What differs from the old walks: a hull that enters the tree after the core's sync at -11 has
  no row in that tick's hit sweep or ram rows (the walks at 200 and 210 saw it at once); battles have run this way since
  T15, it lasts one tick, and pooled ships come back through `touch`. The tests compare
  the core's rows with `TreeRows` (a node-by-node read of the tree kept in `tests/fixtures/`), and the removed paths'
  recorders are stored reads of `tests/fixtures/parity/` (`test_every_world_core`).
