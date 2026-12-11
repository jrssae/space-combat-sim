# Architecture: Performance, native flight and the body registry

Part of [Performance](../performance.md): the hit broad phase, body registry, native flight step, far-ship stand-ins and Jolt layers (§17.7 to §17.13).

### §17.7 The hit broad phase and projectile kinds (T08)

- **Before**, `HitResolver` put every projectile against every active hull each tick (a bounding-sphere test, then the shape
  sweep for the few that passed): projectiles times hulls, so about N squared in a fight (3.7 ms of a 17 ms tick at furball 100,
  300 bolts against 100 hulls).
- **Now** the resolver gathers the tick's hulls and projectiles into packed arrays once and asks `HitBroadPhase` (pure,
  `src/combat/hit_broad_phase.gd`) for the pairs that pass the sphere test, as `bolt * hulls + hull` in ascending order, which is
  the old loop's order. Only those pairs reach the faction, shooter and destroyed checks and the shape sweep, unchanged.
- **Any hull size.** Hulls sit in a grid of five levels (cells of 64 m, 256 m, 1 km, 4 km and 16 km); each goes into the finest
  level whose cell is at least twice its reach, at the cell holding its centre, and each level keeps its largest reach. A
  projectile looks, per level, at the cells its reach plus that largest reach can touch, so a 10 m fighter and a 1 km capital
  are both found from anywhere they reach without filling the fine cells. A look that would cover more cells than the level
  has hulls (a 3 km beam), and a hull that fits no cell (not finite, beyond the top level or the grid), test everything instead.
- **Native and GDScript ran the same grid.** `ScsHitSweep` (`native/src/hit_sweep.rs`) answers; the GDScript code was the
  reference until M4-T37 removed it (its work counts are recorded in `tests/fixtures/parity/hit_broad_phase.json`). Both use the same levels, cells and
  fallbacks and the sphere test in 32-bit vectors with 64-bit scalars in the engine's order, so the pairs and the work count
  (`pairs_visited`) are the same bit for bit. The plan named sort and sweep for the fallback; the same grid was chosen so the
  two paths can be compared pair for pair and count for count.
- **Why nothing changes**: the broad phase returns exactly the pairs the old sphere test accepted, in the old order, so the
  resolver sweeps the same pairs and lands the same hits (`test_hit_scale` compares a seeded melee against a broad phase that
  tests every pair, on both paths). A hit handler that retires a later projectile still stops it, as before.
- **Projectile kinds.** `Projectile.kind` is `bolt`, `beam`, `missile` or `mine`, each with a stand-in hit radius
  (`HIT_RADIUS_BY_KIND`, set by `set_kind`) until M10 brings the real weapons. The resolver treats every kind alike: a
  sphere of the projectile's radius swept along the segment it flew this tick, so a beam is a projectile that flies its whole
  length in the tick it fires, and a proximity mine a slow one with a fuse-sized radius.
- **The windowed hit spike (AC6)** was not the sweep: `ImpactFlash` built a quad and two materials for every hit, and in a
  window that creation stalled the tick by about 7 ms on many hits. Flashes now share them per bolt colour; the fade is per
  instance (`transparency`), so the look is unchanged.
- **Not moved**: `ContactScan.incoming_fire` still tests every bolt per querying ship inside the native contact field; T15's
  simulation core unifies the two.

### §17.8 The body registry and entity kinds (M4-T09)

```
native/src/body_registry.rs (removed by M4-T42)
                                ScsBodyRegistry: the scan's bodies, read natively in one refresh a tick
src/ai/body_kind.gd             BodyKind: ship, capital, turret, missile, mine, static, prop; rocks and mines are obstacles
```

- **What it ends.** After cycle 4 the scan's queries were native but the scan itself was still gathered in GDScript every
  tick (`ContactScan.from_tree`: walking the groups and reading about fifteen properties a body), with the broadcast scan
  built the same way and a freed-body check on every `shared` call. On a world with no core, `shared` then came from
  `ContactScan.from_registry`: no per-body GDScript a tick, with `from_tree` as the reference. Since M4-T42 every world
  has a core, so the registry (now the core's own registration, §17.13) is read only through the core; `from_registry`,
  `from_tree`, `from_broadcasters`, `ScsBodyRegistry` and the `gathers` count are gone.
- **Membership** (as built in M4-T09; the core keeps the same rules, §17.13). The registry was told the `targetable` and
  `damageable` groups (`set_members`, the group arrays passed whole) when they changed: `ContactScan` listened to the
  tree's `node_added` and `node_removed` for markers and hulls. A
  pool ship stays in the tree when parked, so play rarely changes the members; spawning and parking do not.
- **The refresh** (the core's first sync since M4-T15). Each tick's first scan called `refresh` once. For every member it asks the engine what
  `Targetable.is_active()` and `Damageable.is_active()` ask (in the tree, visible, processing; a hull's `destroyed` flag only
  for a body with no active marker), then reads the active body's global transform and its `linear_velocity` (a prop's
  marker `velocity`) through the node's own getters, so every value is the one GDScript reads. The plan said
  `PhysicsServer3D` by RID; that differs from the node by a quaternion round trip after any teleport (a spawn, a rebase),
  which breaks bit parity, so the node's getters are used (they are engine calls, not script). The axes are normalised as
  `Vector3.normalized` does it, in 32 bits. Faction, name, kind and radius are read only when a body turns active, when it
  is hidden or shown (each body's `visibility_changed` touches it, which covers the pool's release and acquire in one
  tick), or after `ContactScan.touch(body)` or `invalidate()`. Rows come in group order (markers, then hulls with no
  active marker, deduplicated by body), then the node-less static rows.
- **Hull and selection** are read when a contact is first handed out (`Contact`s are made lazily since cycle 4; the tree
  gather did the same until M4-T42 removed it), so a scan hands out what is true when it is asked, whatever changes between
  its build and its queries (a hit, the console, the player). A driver that changes its ship's selection first calls
  `ContactScan.note_selection`, so this frame's scans still hand out the selection they were built with (M3's behaviour).
- **The broadcast scan** is the core's `select` (the registry's until M4-T42): a row, read now, for each active marker of
  `Targetable.broadcasters()` in that list's order (a body's second marker gets its own row, as `from_broadcasters` gave),
  with each broadcaster's range read in GDScript. A body's hull is its first `Damageable` in group order, which is child
  order, so it is the one `Damageable.of(body)` finds.
- **Kinds** (`BodyKind`). A marker's `kind` property (M4-T07 adds it to `Targetable`) is read as a name or a value; a
  body without one is a ship. `static` and `mine` rows are never contacts: `contacts_for` and `nearest_for` skip them, so a rock field or a mine belt never fills a fighter's twelve. `statics_for(own, at, faction, k)` gives the
  `k` nearest by surface distance (centre distance less radius, equal ones to the earlier row) within the sensor range,
  in scan order; the field searches the cells the range plus the largest static radius reaches. `Perception.statics`
  holds them (setting `ai_nearest_static_k`, 4; 0 = none) and `AiPilotDriver` adds them to avoidance's contacts:
  `AvoidanceMath` treats a contact as an obstacle with its radius and velocity; for a rock or mine its horizon is at least
  the time a sideways RCS burn takes to clear the obstacle's reach (plus `URGENT_SETTLE_S`), so a 150 m rock is seen early
  enough to go round, while ship-sized contacts keep M3's horizon. The fire lane does not read statics.
- **Rows with no node.** `ContactScan.register_static(id, position, radius, kind, faction, world)` adds a rock (by RID) or
  a mine row to the scan, after the bodies, in registration order; `unregister_static`, `clear_statics`. A row belongs to
  the `WorldFrame` it was registered with (its position is in that frame): that world's `rebase` calls
  `shift_statics(shift, self)` and moves only its own rows, once, by the nodes' shift; a row with no world never moves. Ids
  must be unique and not instance ids.
- **NaN radii.** A static whose surface distance is NaN (a NaN radius or position) is never an obstacle.
- **Bad input never panics.** `set_statics` and the field's `set_kinds` check their array lengths, log one error and keep
  nothing; the scan then answers nothing, as for a rejected `load` (it answered from GDScript until M4-T42 removed the
  loops).
- **Still per tick in GDScript:** the bolts' gather for `incoming_fire` (T15 unifies it with the hit sweep's rows).

### §17.9 The native flight step (T10, N4)

```
native/src/flight_step.rs       ScsFlightStep: FlightModel.compute, the SpeedGovernor and the ship's force application for every
                                batched ship in one call, by body RID through PhysicsServer3D
src/ship/flight_batch.gd        FlightBatch: a child of World at physics priority -1; gathers, steps, keeps the outputs; the
                                `flight` console provider
src/ship/ship.gd                a ship is `batched` (every ship but the player's); its _physics_process then only takes the edges
```

- **One call for all AI ships.** After the AI drivers (-10) and before the ships (0), `FlightBatch` packs each batched ship's
  `FlightCommand` (the four group levels, strafe, rot, the track and face directions, the environment acceleration, and the
  flags brake, autotrack, assist and propellant) into packed arrays and calls `ScsFlightStep.step` once. The step reads each
  body's basis and velocities from the physics server (what `RigidBody3D` reads too), runs the model, the governor's gain and
  cap and the hard ceiling, and applies the nozzle forces at their positions, the RCS force and torque, the cap and the
  environment force to the body in the order `Ship._physics_process` applied them. The outputs (the applied force and torque,
  the body-frame forces and torques, the levels, the RCS shares, the flow, the flags) come back as two packed arrays; a ship
  reads its row only when asked (`applied_force()` for the ram resolver, `get_flight_output()` for the glow and the audio),
  and the batch draws the reaction mass when the tank is finite. The per-nozzle `nozzle_forces` of a batched ship's output
  stay empty: nothing reads them for an AI ship.
- **The player's ship never joins** (`console_owner` switches `batched` off in `_ready`), so the GDScript path stays the
  reference and the player's feel is untouched. Any ship can be taken out (`batched = false`). Until M4-T37 a library without
  the class, `perf_native` off or `perf_native_flight` off left every ship on its own model; M4-T37 removed both settings,
  the game refuses to start without the library, and the batch always flies the AI ships.
- **The assist's state follows the ship.** `FlightAssist.pod_yaw_smoothed` is the model's only state; the native slot keeps
  its own copy. When a ship changes path the value is carried over (to native at the next gather, back to the model at the
  next GDScript tick), and `set_assist` and `reset_to` clear both.
- **Parity is bit for bit.** The step repeats GDScript's arithmetic: 32-bit vectors, 64-bit scalars, a scalar rounded to 32
  bits before it scales a vector, Godot's `Vector3` operator order, its `clampf`, `minf`, `maxf` and `signf` comparisons, and
  `exp` and `atan2`. Since M9-T04 the native step takes them from the `libm` crate (pure Rust, the same bits on Linux and
  Windows) while GDScript calls the host's libm, so the two may part by an ULP or so on the fields downstream of those calls.
  `test_flight_step` runs 10 000 seeded commands and states per ship type through both: every field bit for bit except those,
  which hold to a measured ULP tolerance written in the test; `test_flight_batch` flies a batched ship and its GDScript twin
  through one position (collisions off: Jolt rounds the torque of a force at a point against the body's world position, so
  twins at different positions can never match bit for bit) and finds the same velocity, spin, track and applied force.
- **Entity-type-agnostic.** A slot is a spec (mass, thrusts, gains, limits, inertia, maxima) and a layout (any number of
  nozzles in the four groups, their positions and exhausts, the group torque axes), so a capital ship's or any other
  `ShipSpec` and hardpoints register the same way; nothing in the step is sized for a fighter. `register` snapshots the spec,
  mass included: anything that changes a ship's mass or thrust at runtime (burnt fuel, damage, a capital ship's modules) must
  register the ship again (`FlightBatch.join` on a joined ship does that).
- **Bad input never panics.** `register` checks the arrays line up and returns -1 after one error; `step` checks the per-ship
  array sizes and that every slot is known, and on a mismatch logs one error, applies nothing and returns false, so nothing
  flies that tick (M4-T44 removed the GDScript fallback that flew each ship's own model). A body not in a space (a parked pool ship) gives a row of zeros and no force.

### §17.10 Far-ship dots and the node diet for AI ships (T11)

History (M4-T31): the node diet below was measured on the M3 renderer. T31 removed its level nodes, their pose sync and the depth
proxy; a lean ship now draws its hull on one `Hull` node (11 nodes of its own besides its guns, was 16), and the far dot's colour is
the manifest's `mesh.mean_albedo` (M4-T30d). The far dot itself is unchanged.

```
src/ship/ship.gd                 `lean` (AI ships): no cockpit, anchor or fallback node; collision shapes as shape owners;
                                 `set_far_dot` hides the ship's visuals and hands it to the world's FarDots
src/ship/thruster_visuals.gd     `instanced`: every plume of a ship is an instance of one multimesh (cone and core in one surface)
src/ship/running_lights.gd       `instanced`: the three markers are instances of one multimesh (the colour in the custom data)
src/ship/hull_depth_proxy.gd     (removed with the splats, T31) the proxy draws the fallback mesh merged into one surface; on a lean ship it also draws the
                                 fallback mesh itself
src/rendering/lod_switcher.gd    the far level: under settings.far_ship_dot_px on screen an AI ship is a dot (M7-T26)
src/rendering/far_dots.gd        FarDots: one MultiMeshInstance3D under World, a point per far ship, updated each frame
assets/shaders/far_ship_dot.gdshader   the dot: the hull's angular size with a 1 px floor, dimmed by the inverse square under it
```

- **Why.** A pooled AI Starfury was 112 nodes and a raider 74 (the player's 123): a `CollisionShape3D` per hit volume (14 and
  13), a `Node3D` and two mesh instances per plume (24 and 4 plumes), three marker meshes, the cockpit interior and anchor, a
  fallback mesh node. The rebase shifts and resets every one of them, the body sync propagates every transform, and each
  visible surface is a draw call: the depth proxy alone drew the hull's 13 material surfaces (9 on a raider). Measured on the
  GPU, an idle AI ship in view cost about 15 draw calls.
- **The lean set** (`ShipAssembly` option `lean`, on for every pool ship, never the player's): the body; the collision shapes as
  shape owners of the body (`create_shape_owner`, the same shapes, contacts and ray hits, no node); the splat levels and their
  `SplatPoseSync`; one `HullDepthProxy` node that draws the proxy while the splats are drawn and the fallback mesh with its own
  materials when the fallback is on; `ThrusterVisuals` on the body as one multimesh; `RunningLights` as one multimesh; the guns
  (a marker and a flash per muzzle, the weapons' own) and the gameplay components (`Targeting`, `AiPilotDriver`, `Damageable`,
  `Targetable`, `LodSwitcher`). A Starfury ally is 19 nodes (112 before) and a raider 24 (74): 16 and 16 besides
  their guns' muzzles and flashes, the plan's bound. The player's Starfury stays at 123.
- **One surface per part.** The proxy is the fallback mesh merged into one surface of positions and normals (all its shader
  reads), made once per mesh and shared, for every ship (the player's too: the picture is the same). The instanced plume is the
  unit cone and the core disc in one surface with one material: the core texture's radial falloff is baked into the disc's
  vertex colours, the disc sits at a share of the length, and the level is the instance colour's alpha (the nodes used the mesh
  `transparency`). The markers share the quad and the shader of §7.3, the colour read from the instance's custom data
  (`use_instance_tint`). So a near AI ship draws three surfaces; measured on the GPU, 20 idle raiders in view add 45 draw calls
  (the probe counted 2.25 a ship, but it does not count the markers' multimesh, so the real figure is higher; with splats a near AI ship measured about 5 draw calls), against about 15 a ship before. The plan's target of under 3 was not met: each visible splat node adds about 2 calls (T27 looks at it).
- **Far dots** (§14.4's last level). Each frame the `LodSwitcher` measures the ship's size on screen; once its bounding radius
  is under `settings.far_ship_dot_px` (2 px; a fixed 3 000 m before M7-T26) an AI ship is a dot: `Ship.set_far_dot` hides its splat levels, proxy, plumes, markers
  and guns, and `FarDots` (one `MultiMeshInstance3D` under `World`, never culled) draws it as one instance, so every
  far ship together is one draw call. It shows its level again at 90 % of the distance (`LodSwitcherMath.far_dot`), never
  flapping on the line. The dot is the hull's opacity-weighted mean paint from its coarsest level's splats, lit as §7.3's
  lit side (1.2, applied before the sRGB to linear step as GDGS applies it), at the hull's angular size with a 1 px floor
  and dimmed by the inverse square under it, like a running light; alpha-blended and depth-tested, so a nearer hull's proxy
  hides it. Each frame it writes every shown ship's drawn pose in World-local metres. It is shiftable, so a rebase moves the
  dots with everything else (no frame shows one at its old place); on `rebased` it goes back to the World's origin and moves
  the dots instead, so its own offset never grows. A parked ship draws none, a forced level (`lod`) and the player's ship never become dots, and a ship back from the
  pool starts drawn in full. Headless there is a camera too, so dots are taken there as well; it costs the frame, not the tick.
- **What it does not change.** Ships, physics, contacts and the gameplay components are the same; the player's ship keeps
  every node. The plumes' lights stay emitters on the plume positions (the ship's `ThrusterVisuals` is their anchor), and a
  hidden instanced ship's lights go dark. The look of the plumes, markers and dots is the maintainer's (H).
- **Console**: the `lod` provider's `far_dots` counts the ships drawn as dots; setting `far_ship_dot_px` (M7-T26; was `far_ship_dot_m`).

### §17.11 Missile, beam, interceptor and mine stand-ins (T12)

```
src/perf/standins/missile_standin.gd   MissileStandin (RefCounted): a missile's steering, proportional navigation, the launch
src/perf/standins/beam_standin.gd      BeamStandin (Node3D under a capital): fires a 3 km hitscan beam as a one-tick projectile
src/perf/standins/mine_standin.gd      (gone, M10-T15: `MineField`, section 22.9) every mine of the battle as rows
src/weapons/projectile.gd              + `steering` (a guided projectile's hook), `fire_beam` (a beam's one tick)
src/combat/hit_resolver.gd             + a beam is retired after the resolve that swept it
```

- **What they are for.** The rest of Q19's and Q21's weapons, so the hit sweep, the interceptors and the per-entity counters are
  measured with every kind: guided missiles, beam lasers, interceptors that also hunt missiles, and proximity mines. Bench-only
  like T07's stand-ins, built by code with no assets, replaced by M12's weapons.
- **Missiles** are `Projectile`s of kind missile (hit radius 2 m) whose `steering` hook gives the tick's velocity before the
  projectile moves: proportional navigation (gain 4) at a constant 350 m/s, the turn limited to 0.6 rad/s (about 21 g), for 20 s.
  The hook's object rides on the projectile (`guidance`), because a `Callable` does not keep a `RefCounted` alive. The director
  keeps the mix's count in flight (`missile_target`, 0.4 per fighter): at most two launches a tick, from the capitals in turn, each
  at its capital's strike target, the nearest hostile fighter within 6 km (looked up again every 30 ticks), aimed at the lead.
  Without its target a missile flies straight on until its lifetime ends. The hit resolver sweeps it like any projectile.
- **Beams** are two emitters per capital (`BeamStandin`), each firing every 2 s at its capital's strike target when that is within
  3 km. A beam is a `Projectile` of kind beam laid by `fire_beam`: its whole 3 km segment is its one tick of flight (it does not
  move in its own tick), so the resolver sweeps it through the hit broad phase in the tick it fires and the earliest hit along the
  segment, the first hull, takes it. The resolver retires every beam after its resolve, hit or not; beams are fired after the
  scan is built, so they never reach the scan's incoming fire. A 3 km look covers more cells than the grid holds hulls, so the
  broad phase tests a beam against every hull (§17.7); at 0.5 Hz per emitter that is about one beam a tick at battle 300.
- **Interceptors** now take candidates from the hit broad phase: once a tick the director gathers every projectile in flight but
  beams and asks the grid which lie within 1.5 km of each interceptor due (the interceptors as hulls of 1.5 km reach, the
  projectiles as points), then each interceptor shoots down the nearest hostile missile in reach, else the nearest hostile bolt.
- **Mines** (M4-T12; since M10-T15 the `MineField` of section 22.9, with T03's 60 m trigger and falloff blasts, where this note's flat numbers no longer hold) are rows in one node (no node per mine, one `MultiMeshInstance3D` draws them): 50 m trigger, 100 m blast,
  200 hull points. The layout lays the mix's mines (`max(100, N)`, every one) as small groups (M7-T65): each side's share in seeded
  groups of 4 to 8 (sizes adding up to the share), laid only in the fights inside the rock slab, where the fighters were measured
  to fight: 2.5 to 4.4 km out from a fight's centre along a side's direction, 700 m either way across it and 1 km below to 300 m
  above the centre (the knot ahead of each side's capitals, where its fighters come out of their jump points and the others meet
  them). A side's groups lie on the other sides' approaches, in turn. Within a group each mine lies 40 to 70 m from one laid
  before it and 30 m or more from the rest, so every mine is inside a neighbour's blast and a group goes off as a chain; the
  nearest mines of two groups lie at least 250 m apart, so no chain crosses. None inside a starting hull's trigger (the player's
  start too), within 10 m of a rock or within 100 m of the slab's edge. Each tick a third of the mines (by index) ask the grid for a hull hostile to
  their layer whose sphere comes inside the trigger; one that finds one goes off, applies a `HitInfo` with cause `mine` to every
  hull whose sphere lies within the blast (friend or foe) and is removed. During a bench run it is laid again in its place
  after 10 s, so the groups hold the mix over the run (not after it, M7-T59). The hulls are the director's per-tick list of what
  flies (the pool's fighters, the capitals, the player). Mines are not in today's contact scan: they have no `Targetable`, and
  T09's body registry takes them as rows of kind `Targetable.Kind.MINE` (`position_of`, `faction_of`, `kind`,
  `TRIGGER_RADIUS_M`, and the `laid` and `detonated` signals).
- **Mines go off whoever's they are (M7-T64).** Besides the hostile trigger, a mine goes off when anything touches or hits its
  3 m body (`DRAWN_RADIUS_M`), whatever its side and the other's: a hull touching it (checked every tick for every mine, along
  the hull's last move, so a fast ship cannot pass through between checks; a fighter-sized hull by its sphere, a bigger one by
  its hit volumes, since a capital's sphere is far from its box), a bolt, beam or missile reaching it (the hit resolver keeps
  every belt's mines beside the rocks and calls `MineStandin.strike`; it goes off at the mines' next step), or another mine's
  blast reaching it (the same tick, so a dense belt can go off in a chain). Only the 50 m trigger still asks whether the hull
  is hostile to the layer. Mines stay out of the target list: the player aims at the drawn sphere. Making them targets would
  need the targeting system, the HUD, the radar and the target menu to take a row with no node, and would show a side the
  enemy mines Q27 hides. Provider `mines`: `laid`, `in_play`, `set_off`, `by_trigger`, `by_touch`, `by_shot`, `by_blast`,
  `relays` and the nearest mine in play to the player (`nearest_m`, `nearest_side`, `nearest_hostile`); `combat` gains
  `mines_struck`.
- **A mine that goes off explodes (M7-T64 follow-up).** `StandinDirector.add_mines` hands the belt to
  `DestructionDirector.watch_mines`, which draws each `detonated` (shot, touch, trigger or chain, one per mine) at the mine's
  place as a death is drawn (M4-T23's `ExplosionLod`): its fireball grows to the 100 m blast (radius `BLAST_RADIUS_M /
  Explosion.FIREBALL_FINAL_SCALE`), the full `Explosion` near, the reduced one farther, a `FarFlashes` point past that (energy
  `MineStandin.BLAST_ENERGY_J`). At most `MINE_BLASTS_MAX` (12) mine explosions are alive at once and the rest are far flashes,
  so a battle's chains (about 960 per 30 s at 1000 ships) never pile up nodes. A full one plays the ships' `explosion` sound,
  once a tick (`mine_exploded`), so a chain sounds as one blast. `mine_blasts` counts them by level.
- **Counters**: `beams` (emitters), `missiles` (in flight) and `mines` (in play) per tick, beside T07's; a run's summary has
  `weapons` (launches, missiles shot down, beam shots, mines set off over the window) and the director's cost by part
  (`parts_us`: gather, engines and guns, interceptors, beams, missiles, mines, launches) with the missiles' steering, which runs
  in the projectiles' own tick.
- **Tests**: `test_missile_guidance` (a crossing fighter hit within the lifetime at the turn rate and missed at a tenth of it, the
  turn per tick limited, the speed held), `test_mine_trigger` (hostile only, the trigger from a hull's surface, the native and
  GDScript grids agree with the plain definition, the blast's reach) and `test_standins` (a beam hits the first hull and none
  behind it and is gone after its tick, beams at 0.5 Hz within 3 km, an interceptor takes a missile in reach first and never
  anything outside 1.5 km, a missile hits a crossing fighter through the resolver, the count in flight holds, a mine goes off on
  a hostile, never a friend, hurts every hull in its blast and is gone, checks every third tick and is laid again, a rebase moves
  the mines), `test_bench_layout` (the mines hold the mix per side; M7-T65: groups of 4 to 8 of one side, each a chain, no blast
  reaching another group, all in the rock slab on a fight's approach, clear of every ship and rock, seeded) and `test_bench`
  (a battle run counts beams, missiles and mines; M7-T65, slow: in a battle of 300 AI fighters set mines off and their groups
  follow). M7-T64: `test_standins` (a bolt or missile of any side sets off a mine of
  any side and one clear of the body flies on, a touch of any side sets one off on any tick and a fast pass-through too, a
  friend inside the trigger does not, a capital touches with its hull and not its sphere, a blast carries on through the mines
  it reaches), `test_bench` (after a run the player's side shoots and flies into a mine of its own and an enemy's, each taking its
  group with it (M7-T65), and an untouched own group 30 m off stays), the Rust tests in `native/src/mine_kernels/tests.rs` (trigger, touch, swept touch,
  blast reach) and `test_mine_kernel` (a carrier's reach: the mines it reaches all go off, any other only by a blast).
  `test_mine_blast` (a mine that goes off shows one explosion at its place, as big as the blast, and a sound; a chain one per
  mine and one sound; the reduced effect between, a point flash and no node far away; past the cap a flash).

### §17.12 Jolt collision layers and far-ship interpolation (T14)

```
src/ship/collision_layers.gd        CollisionLayers: the layers, the masks by kind, and `collide` (the either-way rule)
src/ship/ship.gd                    layers by kind at `_ready` (the lean AI ship is a fighter, any other ship the player's kind);
                                    a far dot's body is not interpolated
src/perf/standins/capital_standin.gd, asteroid_field.gd   the capitals' and the rocks' layers
src/combat/ram_resolver.gd          a rigid pair whose layers do not meet in Jolt (none today) goes through the swept test at any speed
src/world/world_frame.gd            `last_settle_resets`: the nodes the end-of-tick interpolation reset reached
```

| kind | layer | mask (collides with) |
|---|---|---|
| player (a ship that is not lean, and any body left on the default layer) | 1 | everything |
| AI fighter (a lean ship) | 2 | player, fighter, capital, rock |
| capital | 4 | player, fighter, capital, rock |
| rock (the RID body of T07's field) | 8 | player, fighter, capital |

Two bodies collide when either mask holds the other's layer (Godot's rule; the masks above are symmetric, so it does not
matter). Everything the table does not list is as before: a bolt (a `Node3D` flown by hand, §17.7) and a mine (a row of
`StaticRows`, §17.16) have no Jolt body, so they have no layer.

- **Fighters collide with fighters (Q33).** The first build took AI fighters out of each other's mask and let the ram resolver's
  swept test do their collisions; the maintainer ruled against it: two fighters that pass through each other, with no momentum
  exchanged and only an inelastic ram, break Newtonian motion, and it bought no measured time (the physics stage did not fall).
  So any two AI fighters, allies included, get Jolt's contact response as before layers existed, and the ram resolver is the
  base's for them: Jolt's contacts decide below tunnelling speed, the sweep above it. `_jolt_can_touch` stays as a guard for a
  rigid pair whose layers do not meet, none of which exist today. The player keeps the default layer and collides with everything.
  A ship that is given layers before it enters the tree keeps them. What the layers do now is name the kinds, keep a rock from
  pairing with a rock, and leave room for a later kind (debris, props) to opt out.
- **Capitals and rocks.** Capitals pair with every kind (a fighter into a capital is a Jolt contact as before). T29 made rocks
  rows with no node; they are still RID static bodies in Jolt (their row id is the body's RID id), so a fighter into a rock still
  bounces off it in Jolt and still takes the prop ram of §17.16 from the rock's row. Their layer only keeps rocks out of pairs
  with each other.
- **The settle.** A rebase inside a tick resets the interpolation of every visible, interpolated shiftable node at the end of the
  tick (§10, `WorldFrame._settle`, which wraps `FrameRebases.settle`), and `reset_physics_interpolation` walks the node's whole subtree. A far dot's ship
  (`Ship.set_far_dot`, §17.10) is drawn by `FarDots` from its tick pose, so its body is set to `PHYSICS_INTERPOLATION_MODE_OFF` and
  the settle skips it, subtree and all; back near, the mode returns to inherit and the interpolation is reset once. A dot moves
  at the tick rate, by one tick of travel at most (2.5 m at 150 m/s, 10 m at 600 m/s; a few pixels at the 3 km a dot starts at, (H)). `WorldFrame.last_settle_resets`
  counts the nodes the last settle reached.
- **Settings.** `collision_layers` and `far_ship_interpolation_off` were the switches for measuring either half alone; M4-T37
  removed them, so every body takes its kind's layers and a far dot is never interpolated.
- **Measured** (battle 300 and 500, Cycle log, M4-T14): the physics stage and the tick median are unchanged within noise; the
  rebase shift falls by 1.5 to 2 ms, a third, which is the far ships' interpolation alone.
- **Tests**: `test_collision_layers` (the table, two fighters meeting report a Jolt contact and exchange momentum,
  allied fighters collide, 30 m/s costs each at least half its hull once as a contact ram, 600 m/s takes the swept ram, a 4 m/s
  bump hurts nobody, the player bounces off a fighter, a capital and a rock pair with a fighter, a bolt and a mine have no body,
  the settle walks only the interpolated nodes, a far ship is left out of it and returns) and `test_fighter_melee` (a seeded melee
  of eight fighters, 2 966 contacts and 11 rams, whose digest equals the base's byte for byte; since M6-T18 the melee and
  its contact count are pinned in `test_core_state`).

### §17.13 The native core (T15)

See the [native-core index](../native-core.md) for the overview and split sections.

