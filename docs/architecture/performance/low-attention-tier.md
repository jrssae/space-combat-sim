# Architecture: Performance, the low-attention tier

Part of [Performance](../performance.md): the tier that carries far ships as rows (§17.14).

### §17.14 The low-attention tier (T21)

```
native/src/tier.rs               the tier's rows (far fighters and capitals with no body and no node) and the integrator: the
                                 pose advanced every tick, the forces recomputed on the row's beat; the pull from point sources;
                                 the candidate walks; engine-free, under test_sim_core's guard
native/src/tier_rows.rs          the core's shell: types, add, attrs, control, hulk, take, state, period, gravity, the walks
native/src/sim_core/sync_points.rs  the tier stepped inside sync_in and its rows appended after the statics, flagged FLAG_TIER
src/ai/tier_parking.gd           TierParking: parking, restoring and pruning; `held_command` (the director forwards); `tier_console.gd` the console
src/ai/tier_director.gd          TierDirector: a child of World at -12 (before the core's sync); the radius and the hysteresis,
                                 promotion and demotion, the row and body handover; the `tier` console provider
src/game/ship_pool.gd            park_in_tier, return_from_tier; release takes a tiered ship's row with it
src/ship/ship_body.gd            park_for_tier, unpark_from_tier, assist_state, set_assist_state, hulk
src/perf/standins/capital_standin.gd   park_for_tier, unpark_from_tier; the director skips a parked capital's engines and weapons
```

- **Why.** At `battle` 500 half the fighters and most capitals are more than 10 km from the player, out of sensor range of
  anything the player sees, and each still cost Jolt's step, the body sync and the propagation of its transform to fifteen
  child nodes (T19: 2.8 us a ship for the sync alone, about a third of the physics stage), a flight step, a cannon step and a
  slot in every broad phase. The tier takes those ships out of Jolt and out of the scene's processing and keeps them as rows
  the core integrates itself (Q15, Q22), so the tick scales with the near count. T22 gives the rows brains and fire, T23 their
  dots and radar blips.
- **What a tier row is.** One row in the core's tier table: the body's id and its hull's, the kind (a fighter of a registered
  type, or a capital), faction, radius, broadcast reach, hull fraction, name, position, velocity, attitude, spin, a capital's
  cruise velocity, the command a fighter flies when the brains hold none for it, the assist's smoothed pod-yaw state, the hulk
  flag, a stagger ordinal and what the last beat left to apply (acceleration, angular acceleration, the speed ceiling). A
  fighter type is the flight kernel's `Body` (T10's maths: the same spec, nozzles and torque axes `ScsFlightStep` flies) plus the
  centre of mass its nozzles turn it about; the director registers each `ShipSpec` once (`FlightBatch.type_arrays`).
- **The integrator.** Inside every `sync_in`, before the bodies are read, the core steps the tier for the current tick, so a
  tier row in the scan leads the body rows by one tick's motion (a demotion shows two ticks' motion in one scan step, a
  promotion the same pose twice; the steps per tick stay exact, and `test_tier_handover` checks the scan stays within that
  tick of its path). Every row advances semi-implicitly as Jolt does: the velocity by the
  held acceleration, then the position by the new velocity, the spin by the held angular acceleration, the attitude by the
  spin (the axis-angle rotation, re-orthonormalised). On its beat (every `tier_hz` ticks, staggered by ordinal) a fighter's
  held command (the row command the brains wrote, `row_commands` by body id, else the command it was demoted with) goes
  through `kernels::flight::tick` with the beat's dt: the engines' force (nozzles, RCS, the assist's cap; the pull is
  added every tick, below) over the mass is the acceleration; the RCS torque plus each nozzle force's moment about the centre of mass, turned into
  the body frame and divided by the spec's inertia, the angular acceleration; the spec's speed limit clamps every tick. A
  capital follows `CapitalStandin.cruise_force`'s law (toward its cruise at 2 m/s^2 at most, holding off the pull) and keeps
  its attitude. A hulk holds no force and no brain: it coasts on its last motion and is never removed for being idle (M10's
  disabled hulks, `docs/roadmap.md`). The pull (M6-T07) is the World frame's residual, worked out for every row at once from
  the tick's one sample (`Frame::residual_rows`, the bits a ship at the same place gets) and applied every tick on top of the
  held engine acceleration (the beat takes it only as the brake's and the cruise law's feed-forward), so a parked ship falls as
  its body would. Fuel is not drawn in the tier.
- **The rows in the scan.** After the statics the core appends the tier rows to `Rows`, flagged `FLAG_TIER` and `FLAG_HULL`
  (a hulk `FLAG_HULK` too), `rigid` (a ship to the brains' contacts; a hulk is not) but never `FLAG_RIGID` (no Jolt body) and
  never `FLAG_HULL_ACTIVE` (nothing sweeps or rams a tier row in T21; T22 adds the sphere sweep and the fire). So the near
  brains see far ships as contacts, `row_of_id`, the handles (negative for a tier row) and `rows_digest` hold them, while the
  kernels that write to a body or fire from one skip them: the hosted drivers' step holds a tier ship (the tier replaces the
  far think rate for it; T22's tier brains think for it), the cannon kernel fires nothing from it, the weapon rows treat a
  tier capital as having no row (its turrets, beams, launches and strike wait for T22's aggregated fire), the selection check
  leaves its parked controller alone. The scan GDScript builds from the core (`snapshot`, the first `node_count` rows) never
  carries them. A rebase shifts the tier table and the pull's sources with the rows.
- **Promotion and demotion.** `TierDirector` runs at -12, before the core's first sync, so a tick's rows never hold a body
  and its tier row at once. Each tick the core names, from the rows as the last sync left them and the player's position
  (`AiPilotDriver.driver_frame`), the fighters and capitals in Jolt beyond `tier_radius_m` plus 10 % (`tier_far_bodies`;
  the player's own body left out) and the tier rows within `tier_radius_m` (`tier_near_rows`): the hysteresis keeps a ship on
  the line from flipping every tick. The director hands over at most 64 of them a tick, promotions first (a battle's start
  would otherwise park hundreds in one tick); the budget counts successful demotions only, so a far body the director cannot
  demote (a ship outside the pool) never uses one up. A demotion reads the body's pose and motion through the same getters the core
  reads (so the row starts bit for bit where the body was), its held command (`held_command`: the row command when it flies
  one, else the ship's own command and trigger; that fallback carries the ten scalars and the trigger only, so a GDScript-piloted
  ship's `autotrack` and its track and face directions are dropped in the tier, which matters little since native pilots fly row
  commands) and its assist state, adds the row with the ship's attributes, and parks the
  body: hidden and not processing, which takes it out of Jolt (`CollisionObject3D`'s disable mode removes the body from the
  space), out of the scan (its marker inactive) and out of every per-ship pass; its hosted driver is marked not live by the
  same notification the pool's parking sends, its cannon idles, its name, pilot, hull, selection and wing slot state stay.
  A promotion takes the row (`tier_take`) and sets the body's transform, velocities and assist state from it exactly, then
  shows it; the row command stays in the map, so the flight step flies it again at -1 and the ship's own command is what
  it left with. A capital goes with its turrets and emitters (children of its body) and comes back with them where they were.
  With no live player nothing moves tier; with `tier_radius_m` 0, or the core off, every row is promoted (the bodies come
  back where the rows had flown to; with the core gone, where they were parked, re-placed in today's frame from the world's
  origin at park time, since the rebase skipped them). A pooled ship released while tiered takes
  its row with it (`ShipPool.release`); a capital freed by the bench's `clear` loses its row at the next tick.
- **A hulk's promotion** brings the body back as a hulk: `Ship.hulk` (its assist off for good; `set_hulk` clears its command),
  its pilot dropped, its trigger released, so it coasts under Jolt as it drifted in the tier; demoted again it goes back into a
  row as a hulk. The pool clears `hulk` when it hands the ship out again. Since M10-T10 a disabled capital goes in as a hulk row
  (§22.5); no fighter is disabled without being destroyed yet.
- **What a tier ship is not, in T21.** Not hittable (no sweep, no ram, no blast: T22), not drawn (T23: a dot from its row; its
  far dot leaves with its hidden body), not on the player's radar or targetable by the player (both read active markers; T23),
  not fuelled, not heard. It stays a wing member: `WingDirector` counts a tier-parked, undestroyed ship as in play, so a
  wingman keeps its slot and a group leader its lead. Not a GDScript contact either: the contact field attached to the core
  reads only the rows the GDScript scan holds (`Rows.tier_rows` marks the tier rows at the end), so a GDScript pilot never gets
  a tier row's index; native brains still see tier rows. A hosted driver over a tier row (rare: a parked ship's driver is not
  live) counts in its own events slot, `ai.tiered`, not in the far rate's `held`. Its parked node keeps its last pose: readers of a
  tiered ship's node position (the pool's console list) see where it was demoted, not where its row is.
- **Bit for bit.** The handover copies: a demotion's row equals the body's pose, motion, command and assist state, and a
  promotion's body equals the row's (`test_tier_handover`: 100 handovers over a 20 s flight with no handover error at all,
  on both of T24's schedules). Its scan is not a copy check: the core steps the tier for the current tick before it reads the
  bodies, so a tier row leads the body rows by one tick's motion (a demotion shows two ticks' motion in one scan step, a
  promotion the same pose twice), and the test checks every scan step across the handovers stays within a tick's motion of the
  ship's path. The integrator itself is not Jolt (a 20 Hz force update against Jolt's 60 Hz step; the same
  flight maths), so a ship demoted and promoted flies a slightly different path from one that stayed; the near set, which
  is what the player sees and fights, is untouched. One thread and six give the same rows with tier rows among the
  contacts; `threaded` equals `delayed` (the tier runs on the main thread inside the sync; the job only reads its rows).
- **The rebase** (refactor finding 11) walks the shiftable group once: the nodes it moved are kept for the end-of-tick
  interpolation reset, and a body parked for the tier is left where it stands (its row moves with the core and promotion
  places it); a second rebase before the end-of-tick settle keeps the first one's nodes. **Since M6-T21 the walk is a kept
  list**, `ShiftableRegistry`: the group's nodes in play, World by World, kept from the tree's `node_added` and
  `node_removed` (no site registers by hand), with what the pools and the tier park (`ShiftableRegistry.set_out`: the
  tier's and the pool's parked ships, idle debris chunks and effect emitters) out of it until they are back. A node that
  joins the group after entering the tree (test fixtures; `Projectile` now joins in `_init`) is caught by comparing the
  group's size with what is known before each walk, which reads the group again. The velocity rebase walks the same list.
- **Settings and console.** `tier_radius_m` (10 000 since T23; 0 = off, live), `tier_hz` (20, live). Provider `tier`: `radius_m`,
  `period_ticks`, `fighters`, `capitals`, `rows`, `hulks`, `promotions`, `demotions`, `step_us` (the tier's integration inside
  the sync), `director_us`. Provider `perf` and the bench's entity counts gain `tier_fighters` and `tier_capitals`;
  `fighters_far` counts a tiered fighter as far.
- **Tests.** `test_tier` (the integrator on a hand-held tick: coasting keeps the velocity and spin bit for bit, the pull equals
  the stand-in's, a held command pushes and the ceiling holds, the assist's held acceleration, the capital's cap, a hulk drifts
  and stays, the rows join the scan after the statics flagged tier, a rebase shifts rows and pull once, the candidate walks,
  take hands the state back exactly), `test_tier_handover` (above), `test_sim_core` (the tier's guard; `slot_of` bounded over
  spawn and release cycles, an old handle to a reused slot refused), `test_world_frame` (the rebase and the parked body).

**Tier brains and fire (T22).**

```
native/src/tier_fire.rs          the fighter shot's chance, the seeded roll, the soft fire gate, the far capitals' chances and their
                                 nearest hostile fighter; engine-free, under test_sim_core's guard
native/src/brain_step.rs         a hosted driver handed to the tier thinks on the tier's beat in the AI step's job
native/src/cannons.rs            a tier ship's parked cannon fires through its own gate in a pass of its own; each shot a roll
native/src/weapon_rows.rs        a far capital's guns, beams and interceptors once a second, its launches resolved at launch
native/src/sim_core/hits.rs      the hit sweep's rows: the hull rows, then the tier rows (sweep_rows), then the far drums (sweep_columns)
src/ai/tier_director.gd          hands a fighter's driver to the tier, lands the rolled hits, keeps a row's hull, the costs
src/combat/destruction_director.gd   a tier death where its row flew; every death's blast on its killing hit
```

- **Brains.** A tier fighter's hosted driver is handed to the tier (`AiPilotDriver.set_tiered`, `ScsBrains.set_driver_tiered`)
  when it is demoted, so the AI step's job (T24, on the worker thread, one tick behind) keeps thinking for it on the same rows
  and contact grid as the near brains, every `tier_brain_hz` (3 since fix round 2: every 20 ticks, staggered by the driver's ordinal;
  at once when it is handed over). A tier think is lean (fix round 2, Q65): it skips the rocks and mines, the incoming fire
  and the avoidance, which a tier row cannot use (it collides with nothing and dodges no bolt), and its nearest-contacts
  query walks the ships' rows in scan order (`contact::nearest_among`), the same contacts as the grid's gather for fewer rows
  and no sort. A think went from 10.65 to about 2.5 us. A tier think whose follow path is in control raises the settle event a
  near one raises (`brain_step::tier_events`; M8-T17), and the parked driver settles its pilot's mirror: a route's progress
  and end are seen while the ship is a tier row (before, an encounter patrol that ended its route out there was never released). 2 Hz was tried and failed the loose fairness checks (the raiders
  lost half their hits). A hit does not wake a tier think (fix round 1): it waits for its beat, so the thinks stay staggered
  however the far hits fall (every landed hit used to wake one, and a ship hit every tick thought every tick). The job counts
  and times the tier thinks (`ScsBrains.tier_thinks`, `tier_think_us`, on the job's own clock: the worker thread when threaded,
  the main thread on the inline step, until M4-T37 removed it). Its command goes to the core's row commands, which the tier's integrator flies; its driver
  gets no event (its node is parked). A ship whose native pilot the host does not step yet waits in Jolt until it does, so no
  tier ship is left without a brain. A hulk never thinks. The think also writes what the roll reads with the command: the
  target the pilot wants, its aim error and its fire gate (the miss distance and the cone).
- **A new command flies at once** (fix round 1). A row whose command a think wrote since its last beat (`RowCommand.seq`)
  gets its beat in the next tier step rather than at its stagger: waiting for the beat added up to two ticks of steering lag
  on top of the step's one-tick handover, enough to swing a 4 Hz pilot's nose off its gate, and made the tier's fights
  differ between the inline step (removed by M4-T37) and the threaded step (the same seed's raiders held their trigger 62 %
  more ticks on inline).
- **A fighter's fire.** Its parked cannon (`ScsCannons`, T35) keeps its gate and capacitor: in a pass after the near cannons
  (a tier shot makes no bolt, so the bolt order holds) the gate fires on the row command's trigger as on the body, and each
  shot is a seeded roll against the pilot's target, with no bolt row. The chance (`tier_fire::hit_chance`) is a circular
  Gaussian miss against the disc the hull presents (0.78 of its bounding radius plus the bolt's hit radius; 0.7 until M7-T16, and
  still 0.7 for a far capital's gun): the miss spread by
  the gate's miss distance, the nose's wander (0.007 rad), the pilot's aim error (its skill) and the target's manoeuvres over
  the bolt's flight (8 m/s^2, the flight time from the range and the closing speed), and offset by how far outside the gate
  the row's nose points (a 4 Hz brain holds its trigger for a quarter second after a near pilot's gate would have closed),
  then scaled by the shooter hull's term (`ShipSpec.tier_hit_scale`: 2.3 for the allied Starfury, 2.8 for the raider since
  M7-T16, 0.92 and 1.25 before; a 4 Hz brain flown at 20 Hz changes each hull's shots differently, and the term evens the sides). How the constants were found,
  never on the seeds the fairness tests use (fix round 1): the model's by maximum likelihood over every full-fidelity shot of
  six 12 against 12 melees (seeds 11 to 16, 2 853 shots) and of ten rounds of head-on duels (seeds from 50 000, 3 284
  shots), each hit matched to its shot; the hull terms from the tier against full fidelity in the even fight (12 Starfuries
  against 40 raiders, the maintainer's Q63, found by a full-fidelity sweep) on seeds 101 to 103, both schedules (the Cycle
  log has the sweep and the steps). **M7-T16 refit.** The raider's hull became its reference model's: a smaller bounding radius
  (8.4 m, was 8.8) with more hull across a shot's path, so full fidelity hit it 17 % more while the model's size term shrank,
  and the tier had drifted below full fidelity since M4 (the even fight on the test seeds: 449 tier hits against 761 with the old
  hull). Refitted the same way, never on the test seeds: the size share by matching the model's expected hits to the landed ones
  on held-out duels (seeds from 50 000, 3 521 shots: 0.80) and the 12 against 12 melees (seeds 11 to 16, the shots matched to the
  hostile nearest the nose: 0.75), 0.78 taken; the hull terms on the even fight's fit seeds, widened to 101 to 106 because three seeds flipped the win share on margins of a
  few hundredths (2.3 and 2.8: the tier's Starfuries win 4 of 6 against full fidelity's 3; Starfury hits 378 in the tier against
  452, raider hits 930 against 1 227, mean hull loss 1.55 against 2.04 and 1.58 against 1.88; at 2.2 the tier's Starfuries win 1
  of 6, at 2.4 five). The raider's term barely moves its hits (2.6 to 3.8 gave 972, 786 and 868): its close shots already roll
  near certain, and a tier raider takes fewer of them than a full-fidelity one. **M10-T152's target term.** The raider built at its model's scale
  (16 m long, 34.7 m across, a bounding radius of 18.3 m) is a wide flat wing far bigger than the hulls the size share was fitted
  on, and the model over-scored shots at it (the duel: 0.405 against full fidelity's 0.318). A hull may now say how much of its
  bounding radius a far fighter's shot counts (`ShipSpec.tier_target_scale`, 1 by default, handed to the core when the ship
  becomes a tier row: `tier_set_target_scale`); the raider's is 0.85, fitted on held-out duels (seeds from 50 000, 5 590 shots at
  raiders: 1 937 landed, the model expects 1 897). The size share and the shooters' terms are unchanged, and a far capital's
  guns take the bounding radius as before. The draw (`tier_fire::roll`, SplitMix64 over the seed (the bench's,
  `TierDirector.seed_value`), the core's own sync count, the row's ordinal and the muzzle) is the same on every thread count
  and every run of a seeded fight; the beat keys on the core's sync count too (T21 keyed it on the engine's frame). The hits wait in the core
  (`tier_take_hits`) until the director's next tick (-12), which lands each through the target's `Damageable.apply_hit`
  (a `HitInfo` of cause bolt with the shooter's faction), so the hull, `hit_taken`, `damaged`, `destroyed`, the score, the
  wing's losses, the pool's release and the respawns all run as for a near hit; a kill parks its ship before the sync.
- **Hits on a tier row.** The hit sweep tests the tier rows after the hull rows (`sweep_rows`; the resolver reads
  `sweep_columns`, the ram resolver keeps `hull_columns`): a near ship's bolt lands on a tier ship's hit shapes at its row's
  pose and hurts its `Damageable` (no flash on a parked node). The ram phase, the strike target, the mines' blasts and the
  near turrets keep to the hull rows (a tier ship is not rammed, struck or turret-targeted by near ships). The director
  watches each tiered body's `damaged` and writes its hull to the row, which the brains read.
- **A far capital's fire** (`ScsWeaponRows.step`): once a second each (staggered), its guns roll as one group against the
  nearest hostile fighter within 4 km (near or tier; `tier_fire::turret_chance`: the gun's 1.5 degree gate and the fighter's
  manoeuvres over the bolt's flight), its beams (each every 2 s, alternate seconds) against the nearest within the strike
  reach when it is inside 3 km (0.95), and its interceptors remove up to two hostile missiles each within 1.5 km (the near
  interceptors' pick, sharing their spent mask; a removal is certain, as a near interceptor's shot is, not a roll). Its
  launches join the mix's top-up in turn: a far capital's missile is resolved at launch (the hit rolled from the range,
  `missile_chance`), counts in flight until it would arrive (350 m/s), and then is shot down when an interceptor hostile to
  it (on a near or a tier capital) came within its reach of the missile's path (from its capital to the target) with a shot
  to spare that second (two a second each),
  else lands if it rolled a hit and the target still flies, is not a hulk, and is on the hull life it was launched at
  (`Damageable.life`, bumped by every restore: a released and re-used pool ship is not the same target). The standin
  director lands the hits through `land_hits`.
- **Rams** (fix round 1). A committed rammer (its row command's `ram`, which the tier thinks note too) meeting its target
  where one of the two is a tier row, tier against tier or near against tier, lands ram damage once on first contact: the
  core finds the pairs whose straight paths come within 0.7 of their bounding radii summed over the tick
  (`tier_ram_contacts`), and the director lands them by the near swept rule (`RamResolver.ram_pending`, which forwards to `RamMath.ram_pending`: each hull's share of
  the velocity change when the two move on together), through the ram resolver when there is one so `ram_resolved` hears
  them. Two near ships ram through the ram resolver as before.
- **Deaths.** A tier ship destroyed goes through `DestructionDirector` as a near one does (released to the pool, its row
  with it, `ship_destroyed` and `raider_destroyed`), its pose read from its row (`TierDirector.row_pose`), with no explosion
  or debris (since T23 a far death is drawn by the explosion level of detail). Every pooled ship's or the player's killing hit carries the
  death's blast (`HitInfo.blast_energy_j`, `blast_radius_m`, `blast_point`), for T23; since M10-T09 sized by class and cargo
  and landed on whatever is near, a tier row too (§22.4).
- **Cost.** The tier's main-thread work (the integration, the cannons' tier pass, the landing; the far capitals' rolls and
  launches, with their share of the integration) is timed and its means since the bench window began are `tier.cost_us` and
  the bench summary's tier line, beside the tier thinks (count, most in a tick, their time on the step's clock): at `battle`
  500 0.20 us a fighter row on the main thread plus 0.12 us of thinks (on the worker thread; on the main thread under the inline
  step, which existed at the time), 0.31 us a capital row (fix round 2; it was 0.24 plus 0.72). The main thread's share is the integration with
  its flight beats (about 0.1 us), the cannons' tier pass (0.04) and landing the hits through `Damageable` in GDScript
  (about 14 us a hit, 0.06 us a row). The row commands use an id hasher (`CommandMap`), the core keeps a tier row's hull
  from `note_hull` (no per-ship hull signal in the director), and the landing finds hulls through a cache.
- **Settings and console.** `tier_brain_hz` (3, live; 4 until fix round 2). Provider `tier` gains `brain_period_ticks`, `shots`, `hits`,
  `hits_landed`, `land_us`, `capital_rolls`, `capital_hits`, `capital_fire_us`, `cost_us`.
- **What a tier ship still is not, after T22:** drawn, on the player's radar or targetable by the player (all three since T23); struck
  by a near capital's missiles or targeted by its turrets; selected on its parked targeting (its pilot's target rides in its
  row command; the driver selects it again when promoted).
- **Tests.** `test_tier_fire` (the chance's shape, thinks at `tier_brain_hz`, the brain steering, rolled shots through the
  `Damageable` with no bolt row, one thread and six rolling the same hits, a near bolt on a tier row, a tier kill through the
  destruction director with its blast, a near death's blast, a far capital's group rolls, launches resolved at launch and
  counted in flight, interceptors; fix round 2: a tier think does not avoid; fix round 1: thinks timed and kept on their beat, far missiles shot down, the tier's rams,
  the seed, a far missile on a re-used ship, a kill by a roll through the wing, a pending hit after a promotion, a hit on a
  hulk), `test_tier_outcomes` (slow: the duel, the even 12 against 40 for seeds 1 to 3 with the per-side bound reported
  pending, a cruiser against 12 fighters, far missiles' share shot down, each tier against full fidelity on both schedules), `test_sim_core` (the guard on `tier_fire.rs`),
  `test_tier_handover` (a tier ship thinks at the tier's rate).

**Far proxies, the radar and the explosion level of detail (T23).**

```
native/src/tier.rs               adds each row's proxy (a far dot's paint, or a far hull class), fill_dots and
                                 clear_of_statics (a promoted row moved clear of a rock or mine), engine-free
native/src/tier_rows.rs          tier_set_proxy, tier_fill_dots, tier_targets, tier_target, tier_position,
                                 tier_cleared; tier_take clears the row of the statics first
native/src/tier_draw.rs          every far hull's meshes as instances of the batches all ships share (fill), engine-free; tier_draw_rows.rs
                                 is its shell (tier_set_look, tier_set_own, tier_draw)
native/src/sim_core/events.rs, views.rs  radar_contacts (the radar's contacts from the rows); select answers a parked marker from its
                                 tier row (the broadcasts); tier rows carry their ship's selection
native/src/radar_kernel.rs       the radar sphere's plot (RadarModel.plot's maths), engine-free; radar_plot.rs is its shell
                                 (ScsRadarPlot)
native/src/weapon_kernels.rs     a mine's trigger and blast over the sweep's rows, tier rows among them (mine_can_hurt)
src/rendering/far_dots.gd        FarDots: the tier rows a few pixels across as a second source in the same buffer
src/rendering/far_hulls.gd       FarHulls: the tier rows' hulls: the looks, the batches and each frame's upload
src/rendering/far_hull_look.gd   FarHullLook: what a kind of ship shows far away, taken from a body's own picture, as parts of batches
src/rendering/far_hull_batch.gd  FarHullBatch: every far instance of one mesh in one material (and one opacity): one draw call
src/rendering/far_flashes.gd     FarFlashes: far deaths as point flashes in one MultiMesh (far_flash.gdshader)
src/combat/explosion_lod.gd      ExplosionLod: the level from the distance and the hull's size; the flash's maths
src/targeting/tier_targets.gd    TierTargets: tier ships as targets, by marker id, from their rows
```

- **Drawn.** At demotion the director gives a row the class of what its body draws far away (`FarHulls.class_of_ship`: a ship's
  hull and the far mesh that takes over from it; `class_of`: a stand-in's `drawn_mesh()`, the box look sharing one mesh per class; a capital's below) and its paint
  (`FarDots.asset_paint`).
  Since M7-T26 each frame `FarDots.view_rows` tells the core the camera (`tier_set_view`), and a row whose radius covers fewer than
  `settings.far_ship_dot_px` is a dot instead of its hull (back a tenth inside, a visual-only column `dotted`): a fighter beyond
  the tier radius is a dot, a freighter keeps its shape. Each class's bounds follow its instances, so the importer's levels work
  on the far hulls too.
  Each frame `FarDots` writes its near ships' dots and then asks the core to write the tier dots after them into the same
  buffer (one draw call), and `FarHulls` asks the core for every batch's instances (`tier_draw`). A promotion takes the row and shows the body
  in the same tick, and a demotion parks the body and adds the row in the same tick, so a ship is drawn by one of the two in
  every frame. The far proxies' CPU update at `battle` 1 000 is about 0.2 ms a frame (580 dots and 97 hull instances), under
  the 0.5 ms that would have called for a compute pass, so none was built.
- **Capitals (M10-T133).** No far ship has a node of its own. What a body would show out there is taken apart once a type
  (`FarHullLook.of_capital`), and every mesh in one material is one batch for all ships (`FarHullBatch`):
  - **Parts.** Each piece's full meshes and its far mesh, the gun pairs, the bay halls, the marks and the tip lights, each to the
    range its node has on a body. The core places them in one pass over the rows (`tier_draw::fill`): on the row's pose, on a
    section's pivot at the turn the core has for it (`rotors.rs`; `tier_step` turns it on), or on the pose a gun was last held in.
  - **A ship's own** (`FarHulls.take_capital`, at its demotion): its coloring (custom data, `skin_variant` in the shaders), its
    guns' poses and its marks. The letters of one atlas and color share a batch, each with its cell (`far_mark.gdshader`).
  - **The swap.** A `MultiMesh` has one opacity, so a far mesh fades in through `FADE_STEPS` batches over the opaque full hull, which
    goes, with what rides on it, once the far mesh is whole, as `FarMeshRange` has it on a body. A far mesh whose fade would begin
    past the edge begins it there and takes over within 1 km (`FarMeshRange.in_tier`; never nearer than 10 km), so a full hull is
    drawn to about 12 km and not to 15. At the edge a ship looks the same on both sides. The core multiplies the swaps, brought in or
    not, by the lens's scale (`tier_draw`'s `swap_scale`, `FarSwaps`, M10-T136), so a long lens shows a hull whole. A hull with several
    far levels (the Omega) goes through them the same way, each fading in over the one before; only the last is brought in.
  - **Hulks.** A hulk's look is another one, its glow out; `TierDirector.mark_hulk` changes it when a ship is disabled, or whole
    again, out there. Coming back, and at a death in the tier, the sections stand where they were drawn (`TierParking._turn_on`).
  - **Ahead of time.** A type's look and its hidden nodes are built in a frame after its first ship was spawned (`FarHulls.expect`),
    before the shader warm-up for what a mission starts with, so a fleet that goes into the tier builds nothing. Of a tick's 64
    handovers a capital going in takes eight (`TierDirector.CAPITAL_HANDOVERS`), so no tick parks a fleet; the rest are drawn by their
    bodies meanwhile.
  - **Cost:** the table in [T133](../../milestones/m10/T133.md) (`scripts/tier_capitals_probe.sh`). The draws go with the kinds of ship
    out there and not with their number.
- **Radar and targeting.** A tier ship's marker is parked, so the player's candidates, a selection, its readout and the nearest
  hostile read the row by the marker's id (`TierTargets`): the selection names the same `Targetable` before, during and after
  the tier. A controller whose own ship is in the tier reads its own position from its row. A tier think that names or drops a
  target hands it to the parked controller (`EVENT_SELECT`, never the nearest-hostile retarget), and the tier rows carry that
  selection, so a promoted ship holds its brain's target. The broadcast scan hears a parked ally from its row. The radar reads
  its contacts in one pass over the core's rows (`radar_contacts`, markers and tier rows) and plots them in the native kernel,
  in the GDScript's steps and precision; with the tier's ships back on it a `battle` 1 000 frame plots about a thousand
  contacts, and the GDScript walk and plot had cost 73 to 52 FPS (a frame's work comes back about 2.5 times through the extra
  ticks a slower frame runs).
- **Promotion inside a rock.** A row collides with nothing, so `tier_take` first moves it clear of every static row it
  overlaps (rocks and mines) by the shortest way out plus 5 m (fix round 1; first along its velocity, which could carry a
  fighter across a 300 m rock): a fighter as a sphere of its bounding radius, a capital as its hull box (`tier_set_box` at
  demotion), so a grazing rock moves a carrier by the graze, not by its 614 m bounding radius. Eight passes for rocks that
  touch; a row still overlapping after them stays where the last pass put it. `cleared` counts them. A release or a death in
  the tier removes the row with `tier_remove` (no clearance, not a promotion).
- **The explosion level of detail** (fix round 1: from pixels, not fixed radii). The level follows the fireball's final radius
  (1.2 bounding radii) on the current 3D picture (`ExplosionLod.picture_lines`: the window's lines times the 3D scale, 1 080
  headless): the full `Explosion` while it is 8 px or more, a reduced one (no light, the gas shell only, no debris) down to
  2 px, then a point flash in `FarFlashes` with no node and no particle. The flash starts as big as the fireball and as bright
  as the explosion's glow (2.4 / 1.7 / 1.0), so at the switch it delivers the reduced effect's light; it shrinks to its 1 px
  floor at twice the switch distance and then keeps the pixel and dims with the square of its real size (the inverse square of
  distance) until it delivers under a quarter of its peak, at four times the switch distance. Its length grows with the cube
  root of the blast's energy. At 1 080 lines and 70 degrees: a fighter (9.3 m) full to 1.1 km, reduced to 4.3 km, its flash
  reading to 17 km; a destroyer (307 m) 36, 142 and 570 km; a carrier (614 m) 71, 284 and 1 140 km; at 2 160 lines all twice
  as far. The first build switched at 250 and 800 bounding radii and sized the flash from the energy alone (3 m for a raider,
  48 m for a carrier), so the flash took over already under its own visibility bar. A tier death flashes where the row flew. A
  capital stand-in's death (`DestructionDirector.watch_capital`) is drawn the same way, takes the capital out of play and out
  of the tier, and emits `capital_destroyed`; the stand-ins' counts leave a dead capital and its weapons out. Every death's
  killing hit carries its blast's energy, radius and point (M10).
- **Mines on the rows.** A mine's trigger, touch (M7-T64) and blast read the sweep's rows (the near hulls, then the tier rows), so
  a tier ship sets a mine off and is hurt by it, in the core's order; `StandinDirector`'s GDScript walk of the hulls is gone (Q68).
- **The default.** `tier_radius_m` is 10 000 again. The far-ship tests read where a tier ship flies and whether it is in play
  (`TierDirector.flying_position`, `flying_velocity`, the pool's in-play list), not its parked node.
- **Console.** Provider `tier` gains `proxy_dots`, `proxy_hulls`, `proxy_us`, `flashes`, `cleared`; `kill target` destroys any
  selected target with a hull.
- **Tests.** `test_far_hulls` (capitals: at the edge all a body shows and nothing twice, the fade, the sections' turn, hulks, shared draw calls), `test_tier_proxies` (every tier row drawn and on the radar, one multimesh per capital mesh, the handover frame, the
  selection through promotion and demotion, candidates and broadcasts, the rock for a fighter and for a capital by its hull, a
  release or death not counted as a promotion, a mine's blast on a tier row, the bench counts without a dead capital),
  `test_explosion_lod_maths` (the levels from pixels, the switch moving with the lines, the flash visible at the switch with the
  reduced effect's light for a fighter, a destroyer and a carrier at 1 080 and 2 160 lines, the floor and the inverse square,
  the reach), `test_explosion_lod` (near, reduced, far, a tier death, a carrier at 14 km full, a cruiser past its switch as a
  flash, `kill` on a capital), `test_mine_kernel` (the
  core's order), `test_sim_core` (the guards on the new kernels).

