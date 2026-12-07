# Architecture: Combat

## 15. Combat sandbox (M2)

What M2 adds to §1-§13 (tasks in `docs/milestones/m2-combat-sandbox.md`). Every M1 rule still holds; this section
only lists what is new. Task ids below are M2 tasks.

### §15.1 Decisions

| # | Decision | Rationale (short) |
|---|---|---|
| D20 | Raiders are ordinary `Ship`s (RigidBody3D, `FlightModel`, assist always on, same limits) driven by a `PilotBrain` that writes `FlightCommand` + `CombatCommand`. No kinematic path followers | It is the M3 seam (§14.7): AI obeys the player's physics, and targeting, hits, HUD and destruction have one code path |
| D21 | Projectile hits: one `HitResolver` sweeps each bolt's last tick against each hostile target **in that target's frame** (relative motion): segment vs. bounding sphere, then vs. the target's hardpoints `collision` primitives inflated by the bolt's hit radius. Pure script maths, not Jolt queries | Exact for straight-line relative motion at any closing speed (1 400 m/s is 23 m per tick against hulls about 1 m thick); independent of when Jolt moves the target; rebase-safe, because a bolt stores its last displacement rather than a position; unit-testable; bounded cost (64 bolts × 8 targets of broadphase is well under 1 ms) |
| D22 | No pooled entity enters or leaves the tree during play. Raiders, allies and debris chunks are built at scenario load and switched by visibility (M4-T31: the reason is node churn, not a renderer) | A spawn mid-fight builds nodes, a body and its shapes and reads hardpoints, so it would hitch; a visibility change costs next to nothing. The M2 renderer re-merged all of its data on every register, which made this rule; it outlived that renderer |
| D23 | Damage model: hull points only. No shields (Starfuries and Delta-Vs have none), no subsystems, no collision damage. Bolt damage comes from `WeaponSpec`, hull from `ShipSpec`. `debug.invulnerable` zeroes damage on `Damageable`s with `respects_god_mode` (the player) | Smallest model that gives kills and deaths. Subsystems are M12, ram damage M3 |
| D24 | Destruction = a code-generated explosion (shader, particles, light: meshes) + break-up into the asset's generated `chunks` (pooled chunks, one-shot chunks once the pool is used up; each draws its textured mesh, cut from the hull on the hull's maps, M4-T30d). Debris drifts and spins kinematically, no collisions | Reuses the hull's own look, causes no node churn, stays procedural |
| D25 | Factions: `earth_alliance`, `raiders`, `neutral`, with a fixed rule in `Factions` (M3 turns it into data). Bolts hit only hostiles and never their shooter. `target_next` cycles hostiles first (nearest first), then the rest | Enough IFF for one enemy faction. Hostile-first cycling needs no new button, and the maintainer's pad has none free |
| D26 | The HUD is its own CanvasLayer drawn from a pure `HudLayout` that projects with the camera's matrices (tested against `Camera3D.unproject_position`) | Layout is unit-testable; the debug overlay stays a debug tool |
| D27 | Only the player's components register console providers (`ship`, `targeting`, `weapons`, `hull`) and `assist`. Other ships appear in aggregate providers (`raiders`) | The registry replaces entries by name, so per-ship registration would overwrite the player's entries and drop them when that ship is freed |
| D28 | Control profiles: named binding sets in `user://controls/<name>.cfg`, applied to `InputMap` at run time; `default` is the `project.godot` map and cannot be overwritten | `GodotInputSource` already reads `InputMap` events on every poll, so switching needs no input-layer change |
| D29 | Sound (T12, may slip to M3): `tools/procgen` synthesises WAVs with NumPy (asset kind `audio`); `AudioDirector` plays them through a pooled set of `AudioStreamPlayer3D`s. Space is audible, as in the show | Procedural-only rule; no new dependency (`wave` is in the standard library) |

### §15.2 Layout additions

```
src/combat/factions.gd            RefCounted, pure: faction ids, relation rule, HUD colours
src/combat/hull_health.gd         RefCounted, pure: hull points; destroyed reported exactly once
src/combat/sweep_math.gd          RefCounted, pure statics: segment vs. sphere / box / capsule -> entry fraction
src/combat/hit_shape.gd           RefCounted: one hit volume (box | capsule, body-frame transform) from Hardpoints.collision
src/combat/hit_info.gd            RefCounted: one resolved hit (target, shooter, faction, damage, point, normal, rel. speed)
src/combat/intercept_math.gd      RefCounted, pure: lead solution for bolts that inherit the shooter's velocity (HUD, AI)
src/combat/damageable.gd          Node component, group "damageable": HullHealth + HitShapes, signals
src/combat/hit_resolver.gd        Node: per-tick swept hits, damage, impact flashes; console `combat`, `damage`, `heal`
src/combat/impact_flash.gd        short additive flash, one pooled node on the hit ship at the hit point (sparks: FxPool; §17.21)
src/combat/explosion_pool.gd       every explosion, pooled (M10-T11, L10): fixed slots, two multimeshes (fireball and flash shaders), a light emitter a slot; sparks from the FxPool
src/combat/explosion_fireball.gdshader
src/combat/debris_chunk.tscn|.gd  one chunk: its textured mesh (the OBJ for an entry without one)
src/combat/debris_pool.gd         Node: pooled chunk sets, one-shot chunks and generic shards; drift, spin, shrink-out
src/combat/destruction_director.gd  Node: Damageable.destroyed -> explosion, debris, park the raider / respawn the player
src/weapons/weapon_spec.gd        Resource: muzzle speed, shot interval, damage, lifetime, hit radius, bolt look
src/ai/pilot_brain.gd             RefCounted base: think(Perception, dt) -> PilotCommand; M3's AiPilot extends it
src/ai/perception.gd              RefCounted: one tick's snapshot for a brain
src/ai/pilot_steering.gd          RefCounted, pure: face a direction, seek a velocity -> FlightCommand fields
src/ai/{idle,patrol,attack,aggro}_brain.gd, src/ai/brain_factory.gd   M2 behaviours; scenario dict -> brain
src/ai/raider_tactics.gd          Resource: attack thresholds (ranges, cone, speeds, timings); assets/ai/raider_tactics.tres
src/ai/ai_pilot_driver.gd         Node under an AI ship (physics priority -10): Perception -> brain -> Combatant
src/game/combatant.gd             RefCounted handle: ship, cannon, thrusters, targetable, damageable, driver; apply_commands
src/game/ship_assembly.gd         RefCounted statics: builds a player or AI Combatant from a ShipSpec
src/game/ship_catalog.gd          RefCounted: scenario ship type -> ShipSpec path
src/game/ship_pool.gd             Node: pooled Combatants (D22); acquire at a UniversePos, release
src/game/wave_plan.gd             RefCounted, pure: wave state machine
src/game/wave_director.gd         Node: runs the WavePlan, spawns from the pool, counts kills; console `wave`, `spawn`
src/hud/hud.tscn|.gd              CanvasLayer 40 (below the overlay's 50): draws a HudFrame
src/hud/hud_layout.gd, hud_frame.gd   RefCounted, pure: projection and every HUD element's screen state
src/hud/hud_surface.gd            RefCounted: one surface the HUD draws on and where each instrument goes on it; HudFrame extends it (M3-T29)
src/hud/hud_painter.gd            RefCounted: the one set of drawing code, for the 2D layer and each console screen (M3-T29)
src/hud/cockpit_screens.gd        Node3D: the player's console screens and indicator lamps (M3-T29)
src/input/control_profile.gd      RefCounted, pure: bindings <-> InputMap <-> config text, validation
src/input/control_profile_store.gd RefCounted: built-in and user profiles; list, load, save, delete
src/autoload/control_profiles.gd  Node (autoload): applies the selected profile at start-up; console `controls`, `bind`, `unbind`
data/controls/m1_classic.cfg      built-in profile: the original M1 pad layout (stick yaw, D-pad roll, D-pad Up targets, B assist)
src/audio/audio_director.gd       Node: pooled 3D players, engine hum, volume (T12)
assets/ships/raider_delta_v.tres, assets/weapons/{pulse_cannon_ef,raider_plasma}.tres
data/scenarios/combat_sandbox.json
tools/procgen/assets/raider_fighter.py, styles/raider.py, parts/wing.py, core/chunks.py   (T04)
tools/procgen/assets/sfx_combat.py, core/audio.py                                        (T12)
```

Main scene additions (pausable, like `World`):

```
Main
├── World
│   ├── PlayerShip (+ ThrusterVisuals, PulseCannon, Targetable, Damageable)   built by ShipAssembly
│   ├── Ships (ShipPool)          pooled raiders, each with an AiPilotDriver
│   ├── Effects                   explosions (impact flashes ride on the hit ship)
│   └── Debris (DebrisPool)
├── Combat (Node, PROCESS_MODE_PAUSABLE)
│   ├── HitResolver   ├── DestructionDirector   └── WaveDirector
├── AudioDirector (T12)
└── Hud (CanvasLayer 40)
```

### §15.3 Tick order and data flow

Superseded for M4 and later by §17.13's sync points (the brain batch at -9, the stand-ins at -5, the flight batch at -1,
`SimCoreStep`, `SimCoreOut`) and T24's threaded step; this section keeps M1's order as history.

One physics tick, in order (`process_physics_priority`, then tree order):

1. `AiPilotDriver`s (-10): build a `Perception`, call the brain, `Combatant.apply_commands(flight, combat)`.
   Commands are levels and rates, never positions, so a later rebase in the same tick cannot stale them.
1b. `BrainBatch` (-9; M4-T24, `sim_step`): on the native path the AI step is a job over a snapshot of the core's rows
   (`SimCore` synced them at -11). With `threaded` (the default) or `delayed`, the batch first joins the previous tick's
   job and hands over its results (the commands into the rows, which the flight batch flies at -1; the events to the
   drivers that joined then), then launches this tick's job, on the step's worker thread when threaded. Every AI
   command therefore lands one tick after the rows it was decided on; the player's own command (3) is never behind. Until
   M4-T37 an `inline` schedule thought and applied in the same call (§17.13, "The AI step on a worker thread").
2. `DebugConsole` statements (autoload, so first among the priority-0 nodes; a `rebase` here moves everything
   together).
3. `Main` (0): player `PilotCommand` -> `Combatant.apply_commands` (the same call).
3b. `World` (0, `Main`'s child, so after it and before every node below it; M3-T14): the automatic position rebase when
   the player is more than 5 km from the local origin (§14.1). Commands built before it are levels and rates and stay
   valid; everything after it in the tick works in the new frame.
4. Ships (0): flight model and forces; their `PulseCannon`s spawn bolts (`last_step = 0`).
5. Projectiles (0): move, record `last_step = velocity * delta`, expire.
6. `TargetingController`s (100): the player's refreshes its candidate list (inactive targetables skipped); an AI ship's checks its one selection (§17.2).
7. `HitResolver` (200): sweep, damage, impact flashes. `destroyed` -> `DestructionDirector`, which hides and
   disables the ship in the same tick, so nothing targets or hits it afterwards.
8. `WaveDirector` (300): count the dead, spawn from the pool.
8b. `World`'s `RebaseSettler` (1 000 000, last; M3-T14): in a tick with a rebase, resets the interpolation of every visible
   shiftable node, so that tick is drawn held, all together (§14.1).
9. Jolt steps the bodies.

```
PilotBrain <-Perception- AiPilotDriver --+          InputAdapter (player) --+
                                         +--> Combatant.apply_commands <----+
                                               |- Ship (FlightModel) -> Jolt
                                               |- PulseCannon (WeaponSpec) -> Projectile (shooter, faction, damage, last_step)
                                               '- TargetingController (hostile first)
Projectiles + active Damageables -> HitResolver (SweepMath) -> Damageable.apply_hit -> hit_taken / damaged / destroyed
destroyed -> DestructionDirector -> ExplosionPool, DebrisPool, ShipPool.release | player respawn -> WaveDirector
player ship + selected target + active camera -> HudLayout (InterceptMath) -> Hud
```

### §15.4 Hull and damage

- `HullHealth`: `max_hp`, `hp`; `apply(amount) -> float` (applied, clamped at 0); `destroyed` becomes true once,
  and the call that crossed zero reports it; later hits apply nothing. `restore()` refills.
- `Damageable` (child of a ship, like `Targetable`): `faction`, `hull`, `shapes: Array[HitShape]` from the owner's
  `Hardpoints.collision`, `bounding_radius` from the shapes, `respects_god_mode`. `apply_hit(info: HitInfo)` always
  emits `hit_taken(info)` (effects, HUD flash), then applies damage unless god mode applies, emitting
  `damaged(info, applied)` when applied > 0 and `destroyed(info)` once. `is_active()` = visible in tree and
  processing.
- Starting values (tune in (H)): Starfury hull 300, pulse bolt 10; Delta-V hull 60, raider bolt 6. A raider dies
  to 6 hits, the player to 50.

- **The damage store (M10-T75, Q70, Q94).** Every hull's, section's and part's points live in one native store
  (`native/src/damage_store.rs`, engine-free: `capital.rs` the capitals' Q72/Q78 rules, `station.rs` Babylon 5's sections, grid
  mounts and rules, `landing.rs` the beams' batch; the shell `damage_rows.rs`, `ScsDamageStore`, one a process as
  `DamageStore.store`). `HullHealth`, `CapitalDamage` (with its `CapitalSection`, `CapitalMount`, `CapitalPart`),
  `StationSections`, `GridMountHealth` and `StationDamage` register a ledger there and keep read-only copies: each call that
  changes points (`apply`, `hit`, `hit_part`, `scuttle`, `damage`, `wear`, `heal`, `repair`, `restore`) runs the rules natively
  and answers with its result and a write log (four numbers an entry), which the copy replays in order, raising its signals
  (`section_changed`, `mount_lost`, `part_lost`, `drive_changed`, `disabled`, `blew`, `lost`, a mount knocked out through
  `StationDamage.mount_out`, `destroyed`) where the log says, so a listener sees the state as the rules left it at that point.
  A direct write to a copy's field (a test, the console: `hp`, `state`, `alive`, `health`, the flags) goes through its setter
  to the store (`DamageStore.quiet` keeps the replay's own writes off it). Bolts, rams, the console and every other
  source land one call a hit through `Damageable.apply_hit` as before (beams and blasts in their batches, below and §22.4); the rules are op for op the GDScript ones, recorded before
  the move (`tests/fixtures/parity/damage_rules.json`, `test_damage_rules_parity`, bit for bit).
- **The beams' batch.** Each `Damageable` tells the store how a beam lands on it (`push_landing`, on setup, ready and every
  change of its faction, hull, flags; `set_landing` from the capital, its rotors and the station: route plain, capital by its
  piece's surface volumes' section slots and the rotor's pivot, or station by body). `ScsBeamRows.land` lands a tick's beam
  hits in step order on the store, as the GDScript landing did hit by hit: a hull its side may hurt (friendly fire, hit by
  anyone), god mode and invulnerable hulls taking the hit but no points, a capital on its volume's section and the part there, the
  station by section and grid mount, a fighter's points on its silhouette zone; the point in the hit body's frame by the
  engine's own maths (`v3::affine_inverse_xform`, bit for bit, `test_damage_store`), the turrets' attacker memory natively
  (`note_attacker_pairs`), a disguised shooter's reveal. It hands back the writes coalesced by ledger (`DamageStore.take_writes`),
  the events, and one `HitSummary` a damaged `Damageable` (`hits_landed`: every attacker in the order each first hit, their
  factions, the last shooter, hits, damage and points removed, the last point, each hit's section slot, the zones; the fields
  read the batch's columns when asked) instead of a `hit_taken` and a `damaged` a hit. The AI driver's attacker memory (the last
  hit's shooter), `CarrierJumps` (the last enemy), `CapitalShip.section_hits`, the HUD zones (`Damageable.land_summary`,
  `Station._on_hits_landed`) and the core's hull column (`SimCore`) read it; a rotor passes its summary to the hull's. A hit
  that raises an event (a section's state, a part lost, the drive, a hulk, a blast, a kill, a reveal) ends the batch: GDScript
  takes the writes, replays its events, emits the summaries and the kill's `destroyed` (a `HitInfo` as before), and the next
  batch lands the rest, so a death blast lands before the next beam hit as it did. A hull with no landing, or a capital volume
  with no section, is left to GDScript (`CapitalBeams._land_one`, the old path; `deferred` counts them, 0 in the recordings).
  Tests read the beams' native hit log (`CapitalBeams.set_hit_log`, `hit_log`). Cost: see §22.6. Blasts land on the same
  batch code (`landing::land_more` with `Ctx.blast`: friend or foe alike, no attacker memory, no reveal) from the blast batch,
  §22.4 (M10-T76); `push_landing` also tells the store what a blast needs (`target_blast`: the key a capital's pieces share, the
  body a push moves, the push's box area, the hit volumes), refreshed when the volumes change.

### §15.5 Hit detection

Per projectile P (this tick it moved from `p1 - step` to `p1`; `step = P.last_step`) and per active `Damageable` D
that is hostile to P's faction and not P's shooter. D's body has not been stepped yet, so it is at its
start-of-tick pose `(t0, B)` with velocity `v_t`:

```
a = B^T ((p1 - step) - t0)                 # bolt relative to the target at the start of the tick, body frame
b = B^T (p1 - (t0 + v_t * dt))             # ... and at the end of the tick
if SweepMath.segment_sphere(a, b, Vector3.ZERO, D.bounding_radius + r_hit) < 0: skip
t = min over D.shapes of shape.sweep(a, b, r_hit)          # box: slab test on half extents + r_hit
                                                            # capsule (local +Y axis): exact cylinder + end spheres
hit point (World-local) = t0 + v_t * dt * t + B * (a + t * (b - a))
```

- The target's rotation during the tick is ignored (90 °/s is 1.5° per tick; ≤ 0.2 m at the wing tip).
- The box inflation is conservative at edges and corners (a rounded box would be exact); the bolt's
  `hit_radius_m` (0.25 m, generous next to the 0.05 m visual) dominates anyway.
- The earliest hit over all targets wins; the bolt is spent; an `ImpactFlash` is added to the hit ship at the
  local hit point; `hit_resolved(info)` is emitted for HUD and sound.
- A rebase between ticks changes nothing: positions shift together and `step` is a displacement.

### §15.6 Pools (D22)

- `ShipPool.prepare(type, count)` builds `count` Combatants with `ShipAssembly` at scenario load and spawns them
  through `World.spawn` at a parking position, then parks them: `visible = false`,
  `process_mode = PROCESS_MODE_DISABLED` (`CollisionObject3D.disable_mode` REMOVE takes the body out of the space).
  `acquire(name, at: UniversePos, basis, velocity, brain)` enables the ship first, then sets the pose from
  `World.universe_to_local(at)`, the velocities and a full hull, and calls `reset_physics_interpolation()`.
  `release` parks it again. The M2 raider pool holds 6.
- `DebrisPool` holds 2 chunk sets per chunked asset type (one break-up's worth each); a third simultaneous
  break-up gets one-shot chunks (a Starfury's chunks are held as a staged wreck for about a second first, §15.7). Pools stay
  small: parked nodes still cost memory.

### §15.7 Destruction

`DestructionDirector` listens to every `Damageable.destroyed`. Raider: hide and disable it in the same tick, spawn
an explosion at its position with its velocity (scaled by `bounding_radius`), and `DebrisPool.burst` its chunks
(from hardpoints `chunks[]`) at its pose: velocity = ship velocity + `w × r` + 4-15 m/s outward, spin up to
90 °/s, an RNG seeded from the ship id and the tick (reproducible). The raider goes straight back to the pool;
debris lives 8 s, shrinks to zero over 0.5 s and hides. Assets without `chunks[]` (the Starfury in M2) get the
explosion plus generic generated shards. Player: same effects, controls ignored, respawn at the scenario start
after 3 s of sim time with a full hull, and `WaveDirector.on_player_respawned()` keeps the wave going (surviving
raiders re-target the player; maintainer decision).
`kill` (console) bypasses god mode.

**Pooled explosions (M10-T11, roadmap L10).** Every explosion (a death, a mine, a missile's or torpedo's warhead, a capital's
break-up blasts) is a slot of the world's `ExplosionPool` (`World/Effects/ExplosionPool`, made on first use): 64 slots, drawn
by two `MultiMeshInstance3D`s that share one sphere and one `explosion_fireball.gdshader` material (age and noise seed in each
instance's custom data) and one quad and one `explosion_flash.gdshader` material (a camera-facing additive glow). An explosion
builds no node, mesh or material: two draw calls for any number. Each slot owns one `LightEmitter`, made once, in the rig's
competition for the light's 0.25 s. The physics tick moves the slots (drift and pull), `_process` ages them and draws them a
tick behind between their last two places, as interpolated nodes are. A slot is free again at 1.5 s, when the fireball is
gone (the sparks, fragments and gas are the `FxPool`'s and live on). With all 64 busy, the oldest gives its slot to the new
one (`stolen`). The reduced effect is a slot with no light and the gas shell only. Mines keep their cap of 12 live
explosions, counted by the pool's tag.

**A Starfury dies where it was hit (M3-T28, Q28).** For a ship with the X-fighter damage layout (the player, the allies,
the instructor) the director takes the killing `HitInfo.point` (`World`-local), puts it in the ship's frame with the
transform it read before the ship left play, and `DamageZones.zone_for` names the part: the cabin or one of the four
arms, which are the five chunks. The main explosion (same size, light and sound as before) starts at that chunk's
`joint` (`hardpoints.json` `chunks[].joint`, `docs/assets-starfury.md`) and `DestructionDirector.last_blast_position`
carries the place to `AudioDirector`. A console `kill` has no point: the blast is at the ship's centre and the order
is drawn from the seed alone. A ram is a hit with its contact point. Raiders, buoys and shards break up as before.

`DebrisPool.stage_wreck` replaces `burst` for these ships. `BreakupPlan` (pure) draws, from the seed (ship id and tick),
the order, the release times, the kicks and the tumbles: the first part leaves at once, the other four at about
0.2 + 0.25 k s (k = 0..3, each jittered by up to 0.05 s), so all five are away by about 1.0 s. `StagedWreck` (pure)
holds the chunks as one rigid body on the ship's velocity and spin, integrated exactly, and says when each leaves. A
chunk is held as a `DebrisChunk` (`hold`, `place_held`): drawn and busy, so its set stays taken, but placed by the pool
each physics tick. At its time it is released (`release`) with the wreck's velocity at its centroid (`v + w x r`) plus
a 4-15 m/s kick away from the wreck's centre (11-15 for the first), and the wreck's spin plus its own tumble. After
that it is the old chunk: constant velocity, no damping, 8 s of life, shrink, park. Its debris vent starts at the
release. Every later release also throws a small blast of `FxSpecs.HIT` sparks (24 particles, 0.45 s) at its joint:
no node, no light, no mesh, and the particles come from the hit pool's twelve emitters, never the explosion's, so
a wreck holds at most three at once and `fx.reused` moves only if all twelve are busy. Every set busy means mesh-only
chunks, staged the same way. The wreck copies everything it needs when it is made, so the pooled `Ship` can be
reacquired, or the player respawn, while it is held.

Rebase: the wreck's pose is `World`-local, so `DebrisPool` listens to `WorldFrame.rebased` and shifts every held wreck
by the same offset the shiftable chunks were just shifted by; nothing moves relative to the wreck.

### §15.8 Pilot brains (the M3 seam)

- `PilotBrain.think(p: Perception, dt) -> PilotCommand` (flight + combat; `ui` unused), `describe() ->
  Dictionary` (behaviour, state; console), `reset()`. Deterministic: randomness only from a seed set by the
  spawner.
- `Perception` (built fresh every tick, so it is rebase-safe): sim time, own pose, velocity, angular velocity, hull
  fraction, `ShipSpec`, weapon muzzle speed and lifetime, `frame_origin: UniversePos` (brains keep waypoints as
  `UniversePos` and convert them every tick), the selected target as `TargetInfo` and whether it is hostile.
- `PilotSteering` (pure): `face(dir)` -> `rot` (a P loop on the body-frame angle error that commands rates through
  the assist, gain well below `assist_gain_k`, signs via `FlightModel.AXIS_SIGN`); `seek(v_des)` -> mains when
  aligned with the velocity error, retros when it points aft, RCS strafe for the lateral rest.
- M2 brains: `IdleBrain` (coast, or hold with the brake), `PatrolBrain` (waypoint loop at a cruise speed, slowing
  for arrival), `AttackBrain` (approach -> aim at the `InterceptMath` lead -> fire inside a cone and range -> break
  off -> extend -> re-attack), `AggroBrain` (patrol until a hostile comes within range or it takes damage, then
  attack). `BrainFactory` builds them from scenario `behaviour` dicts.
- `AiPilotDriver` keeps its ship's `TargetingController` on the nearest hostile (`select_next`, hostile first).
  M3 adds `AiPilot extends PilotBrain` (utility selection, evade, formation, wingmen) behind the same interface.

### §15.9 HUD

`HudLayout.compute(input) -> HudFrame` is pure: it takes the camera transform, `Camera3D.get_camera_projection()`
and viewport size, the player's pose, velocity, mean muzzle position, `WeaponSpec`, hull and god flag, and the
selected target (position, velocity, faction, name, range, closing speed, hull fraction or -1, bounding radius).
Elements: boresight (nose axis at 1 km), velocity marker (prograde, or retrograde when prograde is behind) with
speed, target box (at least 24 px, faction colour) with name, range, closing speed and hull bar, an edge arrow when
the target is off-screen or behind, lead reticle (`InterceptMath`, hidden without a solution or beyond bolt
range), own hull bar with a `GOD` tag, and one status line (wave, raiders left, kills). `Hud` only draws it.
Radar (`RadarModel`): inside 25 km as before; a broadcast contact beyond it (M3-T17) sits on the rim in its true direction
as a hollow dot (`Dot.rim`). Navigation targets' diamond and the hold-X bar across the top: §20.5 (M7-T27).
`settings.show_hud` toggles it; while it shows, the debug overlay hides its own bracket. While the overlay shows, the wing roster sits below its text (M3-T29).

Console screens (M3-T29, Q29). In the cockpit camera of a ship with `screens` hardpoints the instruments leave the window. `HudSurface` is one surface the HUD draws on: what it lists (`items`) and
where each goes; `HudFrame` extends it, so the frame is also the 2D layer's layout, and `frame.screens` holds the octagon's, the left's and the right's, all drawn from that one frame by one
`HudPainter`. The window draws only the crosshair, lead marker, target brackets or edge arrow, and waypoint marker (and the prograde marker if `settings.hud_velocity_marker` is on, off by default: it
must line up with the world too). The octagon has the red grid, radar rings named by range, own ship, the same contact dots in the same faction colours as the chase view's radar (with a dark backing, over a dimmed grid), the selected
contact ringed, the grid's marker as a ring on a diagonal stroke, and AUTO-TRACK. The left screen has the damage wireframe, the hull bar with its percentage and GOD, speed, angles, reference, drift
sphere, lights, and fuel while the tank is finite. The right screen has the target's name, range, closing speed, hull bar and outline across its full width, a divider, then at the right edge the
upright charge bar (40/640 of the width, `CHARGE` and the fire mode above it) with the wing roster, acknowledgement and status lines to its left. `CockpitScreens` shows each `SubViewport` (`disable_3d`,
updated once per new frame, disabled while hidden) on an unshaded mesh without mipmaps, on the player's ship only (`console_owner`). Off with `settings.show_hud`. The chase camera, and a cockpit with no
screens, keep the whole 2D HUD. Indicator lamps are surfaces of the interior mesh, lit from `HudFrame.lamps`: assist, guns (the capacitor can pay for a shot), running lights, auto-track.

### §15.10 Scenarios and waves

`ScenarioLoader` gains optional `pools` (`{"raider_fighter": 6}`), `waves[]` and `loop`. A spawn is `{type, name,
anchor: "player" | "origin", offset, velocity, behaviour}`; positions and waypoints are offsets from the anchor's
universe position at wave start (summed as `UniversePos`, never through float32). `origin` is the scenario's origin,
universe (0, 0, 0), where its props are placed, not the World's local origin, which the rebase keeps near the player
(M3-T14). `ShipCatalog` maps `type` to a
`ShipSpec`. `WavePlan` (pure, fake-clock tested): `COUNTDOWN(delay) -> ACTIVE -> CLEARED -> next`, then loop from
`loop.from_wave`, one more attacker per loop up to the pool size. A wave may set `skill` and `aggression` ranges for its AI
raiders and `loop.skill_step` raises the skill range per pass up to an ace (M3-T13); each raider's values are rolled inside
them, seeded by its name and the wave number. `settings.scenario` (`combat_sandbox` by
default, or `free_flight`) picks the file; `Main.scenario_path` overrides it for tests.

Kill credit (M3-T16, Q18): `WaveDirector.kills` counts every raider destroyed, by anyone (rams included). `KillCredit` (pure)
splits out the player's share. A raider whose killing `HitInfo.shooter_id` is the player's ship (a bolt, or a ram: `RamResolver`
puts the other body there) is a player kill. One the player fired at least one shot at while it was the selected target
(the cannon's `projectile_fired`, with `TargetingController.selected_id()` at that moment), and someone else killed, is an
assist, never both. The mark is kept per `Targetable` id until that raider dies or `ShipPool.acquired` hands its ship out
again. The counts last the session, across respawns. Status line: `WAVE 2  PATROL   RAIDERS 2   KILLS 7   YOURS 3   ASSISTS 2`.

### §15.11 `raider_fighter` and chunks

The same output contract as §9 (the textured mesh since M4-T30d). In
`hardpoints.json`: two pods (one per side, each with a main and a small retro nozzle, centre of mass trimmed onto
the thrust line so pod thrust makes no pitch torque), four `muzzles`, `collision` primitives that also serve as hit
volumes (they must cover the hull's surface), `cockpit_camera` and `chase_anchor` (the `Hardpoints` parser requires them),
and `chunks[]`: `{name, obj, offset, mesh}`. `core/chunks.py` groups the hull's parts by part group (wing_l, wing_r, hump,
nacelle_l, nacelle_r); each chunk is re-centred on its own surface samples' centroid; `offset` is that centroid in the body frame.
Style `raider`: worn grey-brown plating, high panel tint jitter, dark canopy, yellow-white engine glow (a `ShipSpec`
tint for the plumes, the nozzle throats in the emissive map).

### §15.12 Control profiles

`ControlProfile` (pure): `{action: [event descriptors], deadzone}` <-> `InputMap` <-> ConfigFile text. A
descriptor is `pad:button:<0-14>`, `pad:axis:<0-5><+|->`, `key:<physical key name>` or `mouse:<button>`. Validation
uses the M1 input rules: every `InputAdapter.ACTIONS` entry present, a pad event on every action except
keyboard-only debug ones, standard indices only, never `KEY_QUOTELEFT`. `default` is a snapshot of the
`project.godot` map taken before any profile is applied. `settings.control_profile` (new schema type `string`)
selects the profile at start-up and on change; an invalid profile warns and falls back to `default`. Bindings
changed with `bind`/`unbind` are session-only until `controls save <name>`. A rebinding menu comes with the M5
front end.

As built (M2-T11): the `ControlProfiles` autoload applies the selection in `_ready`, before the main scene, and
follows `Settings.changed`. `Settings.validators` (key -> Callable) lets it refuse `set settings.control_profile x`
for a name that is not a valid profile; loading from disk does not consult it, so a stale saved name only warns and
falls back. Profiles are ConfigFile text: `[profile]` (`format`, `description`), `[bindings]` (one descriptor list
per action, in event order) and `[deadzones]` (one number per action, the InputMap deadzone); `data/controls/*.cfg`
are the built-ins (`m1_classic`), `user://controls/*.cfg` the user's. `bind` adds a descriptor and `unbind` removes one;
each builds the edited copy, validates it and applies it all at once, so an action can only lose its last pad
binding by binding another first. Applying replaces every game action's events and deadzone in the InputMap, then
`DebugConsole.resync_input_edges()` re-seeds the adapter so a button that now means something else cannot fire an
edge. Per-action shaping beyond the deadzone (ramps, expo, tap-or-hold) stays in `InputAdapter`/`Settings`, so a
profile moves bindings, not feel: under `m1_classic` the stick yaws in proportion and rolls on its diagonals (M3-T15), and
its D-pad rolls at full rate on top.

Saved profiles and new actions (M3-T07): a user profile that does not mention an action at all (neither in `[bindings]`
nor in `[deadzones]`: the action was added to the game after the profile was saved, like the wing orders on keys 1-4)
takes the `default` profile's bindings and deadzone for it when it loads (`ControlProfile.from_config_text`'s
`fill_from`, `ControlProfileStore.load_profile`), and applying it posts a notice naming them (printed, and shown by
`controls use`); `controls save <name>` writes them into the file. An action the file mentions in one section only, or
with bad entries, still makes the profile invalid. The built-in data profiles are not filled: they must be complete.

### §15.13 Console and settings (additions to §6.4)

| Provider | Owner (task) | Keys (w = writable) |
|---|---|---|
| `combat` | HitResolver (T03) | `projectiles`, `hits`, `last_hit`, `pairs_tested`, `resolve_us` (profiling only; the one wall-clock read) |
| `hull` | player Damageable (T03) | `hp`, `max_hp`, `fraction`, `invulnerable` (mirror of `debug.invulnerable`), `destroyed` |
| `raiders` | ShipPool (T05, T07) | `pool_size`, `free`, `alive`, `list` (name, behaviour/state, hull %, range), `selected_brain` |
| `waves` | WaveDirector (T09, M3-T16) | `scenario`, `index`, `name`, `state`, `next_in_s`, `alive`, `kills`, `player_kills`, `player_assists`, `losses` |
| `hud` | Hud (T08) | `visible`, `lead_tof_s`, `lead_on_screen`, `prograde_on_screen`, `target_box` |
| `controls` | ControlProfiles (T11) | `profile`, `profiles`, `unsaved` |
| `audio` | AudioDirector (T12) | `sounds`, `voices_active`, `volume`, `master_peak_db`, `sfx_peak_db` (M8-T12), `tails_fading` (M10-T87) |

| Command | Owner | Does |
|---|---|---|
| `damage <amount> [player\|target]` / `heal [player\|target\|all]` | HitResolver | a hit with no shooter (god mode applies) / restore hull |
| `spawn raider [idle\|patrol\|attack\|aggro] [distance_m] [yaw_deg] [pitch_deg]` | WaveDirector | take a raider from the pool ahead of the player, named `RAIDER <n>`, nose toward the player turned by yaw/pitch (screenshot turntables) |
| `despawn [target\|all]` | ShipPool | return raiders to the pool without effects (screenshots, tests) |
| `kill [target\|all\|player]` | DestructionDirector | destroy now, bypassing god mode |
| `wave [start\|next\|stop\|restart] [index]` | WaveDirector | drive the wave plan |
| `scenario [free_flight\|combat_sandbox]` | Main | set the session setting and reload the scene |
| `controls [list\|use\|save\|show\|delete] [name\|action]`, `bind <action> <descriptor>`, `unbind <action> <descriptor>` | ControlProfiles | profiles |
| `sfx <name>` | AudioDirector | play a sound at the player |

New settings: `show_hud` (bool, true), `scenario` (enum `combat_sandbox`|`free_flight`, `combat_sandbox`),
`control_profile` (string `[a-z0-9_]{1,32}`, `default`), `sfx_volume` (float 0.0-1.0, 0.8).

### §15.14 Testing additions

Unit: `SweepMath` (analytic cases plus a brute-force sampling cross-check), `InterceptMath` (checked by
simulating the bolt and the target), `HullHealth`, `Factions`, `HudLayout`, `PilotSteering`, `WavePlan`,
`ControlProfile`, N-muzzle `PulseCannonGate`, hostile-first `TargetingSystem`. Integration (headless): hits at
closing speeds up to 1 400 m/s, near misses, no self-hit, rebase mid-flight, god mode, destruction in the same
tick, pooling (no pooled ship or chunk enters or leaves the tree during a run), brains in Jolt (patrol
reaches its waypoints, attack hits a drone), a three-wave run, the console smoke runs. Python: `raider_fighter`
(contract, chunks, collision coverage) and `sfx_combat`. (H) with pre-checks through
`scripts/capture.sh` (llvmpipe in xvfb): asset silhouette, HUD layout, effect compositing.

### §15.14b As built (M2 deviations from §15.1-§15.13)

Details per task are in the as-built notes of `docs/milestones/m2-combat-sandbox.md`. The ones that change the design above:

- `ShipAssembly` wires hardpoint-dependent components on the ship's `ready` signal; console ownership is opt-in
  (`Ship.console_owner`, `register_console` flags).
- Guns can converge: `WeaponSpec.convergence_range_m` (0 = parallel). The raider's plasma converges at 700 m; the AI's fire gate is also
  capped by a miss distance (`RaiderTactics.fire_miss_m`).
- Kills count every raider destroyed (the console's `kill` has no shooter). The wave carries on across the player's death.
- The sandbox is the default scenario; free flight has no pool, waves or activity. `Main.scenario_path`, `waves_auto_start` and
  `raider_pool_size` are test overrides.
- `ShipPool` keeps the `spawn` command; `AudioDirector` is `World/Audio` (a `Node3D`); the debris pool and the explosion are built in
  code (no `.tscn` for the chunk); the `scenario` command reloads the scene and the console queue survives it.
- `HudLayout` is pure and agrees with `Camera3D.unproject_position`; the radar sphere is tilted (`RadarModel.TILT_RAD`).
- Sound: manifest `kind` `audio`; engine hum is a child of each ship.

### §15.15 Seams M2 leaves for later

| Seam | Task | Avoids later |
|---|---|---|
| `PilotBrain` / `Perception` / `PilotSteering` / `AiPilotDriver`; brains write only commands | T07 | M3 rewriting how AI ships are driven |
| `InterceptMath` shared by HUD and AI | T01 | Two lead solutions that disagree |
| `Factions` as the one relation query | T01 | Hunting faction string compares when M3/M12 add factions |
| `Combatant` + `ShipAssembly` build player and AI ships the same way | T02 | Special-casing allies, wingmen, the Thunderbolt |
| Hardpoints `chunks[]` via `core/chunks.py` | T04 | Per-asset debris code for every later ship |
| Pools filled at scenario load | T05 | Spawn hitches when missions spawn ships (M5) |
| `ControlProfile` | T11 | HOTAS / keyboard+mouse / menu remapping starting from scratch |


### §15.16 Post-M2 additions

- **Destructible nav buoys.** `NavBuoy` carries a `Damageable` built from its `hardpoints.json` collision list (`Hardpoints.load_collision_only`, a
  prop has no pods or muzzles) with 60 hull points, neutral to every faction but `hit_by_anyone` (`Damageable.can_be_hit_by`: a bolt of its own
  faction still passes). `DestructionDirector.watch_buoy` blows it up (explosion, generic shards, explosion sound) and `NavBuoy.set_destroyed`
  hides and disables it without freeing it (D22); `Main.respawn` restores every buoy.
- **Newtonian invariant.** Every ship, the player's and the AI's, goes through the one `FlightModel`, which only produces nozzle forces and torques.
  Turning (sticks, assist, auto-track, brake-facing) is torque only, so the velocity changes only when pod or RCS nozzles fire (the brake is nozzles
  firing). The only writes to `linear_velocity` in `src/` are pool spawn / release, `reset_to` (respawn) and the 9 999 m/s ceiling clamp.
  Tests: `test_flight_model::test_turning_alone_never_produces_a_net_force`, `test_speed_and_autotrack` (a 180 degree auto-track turn at 250 m/s
  leaves the velocity unchanged to 0.01 m/s).
