# Architecture: long-term seams and scale

Part of [World and long-term architecture](../world.md): scale and units (§10), the long-term architecture (§14) and the raider strike carrier delivery (§19.18).

## 10. Scale, units, world frame

1 unit = 1 m, SI. Ship ≈ 10 m long; M1 play area ≈ ±20 km (float32 error ≈ 2 mm there; fine). Sky radius 20 km
around the camera, independent of ship position. M1 already routes all world content through `World`
(`WorldFrame`): spawns take a `UniversePos` (64-bit) and are converted with `universe_to_local()` (not `to_local`, which would clash with Node3D's native method); `rebase(offset)` exists
and is tested. Automatic rebasing was off in M1 (threshold 0 = disabled, still the default of a bare `WorldFrame`) because
the M1 play area does not need it; since M3-T14 the main scene rebases at 5 km (maintainer Q13: far from the launch point,
float32 positions made the ship jump visibly).
The full large-world design is §14.1.



## 14. Long-term architecture

Design for the user's vision (true-scale Epsilon system, Babylon 5 station, jumpgates, hyperspace, missions,
factions; see `docs/roadmap.md`). Nothing here is built in M1 except the seams listed in §14.9.

### §14.1 Coordinates and frames at solar-system scale

Verified for Godot 4.7.2 (details in `docs/research-notes.md`):
- No official double-precision binaries exist (`…4.7.2-stable_linux.x86_64.double.zip` -> 404). A double build
  means compiling the editor *and* export templates from source with `scons precision=double` (binaries get a
  `.double` suffix): feasible, but it adds a full engine toolchain and a long cached build to setup and CI.
- The Jolt module supports it (`modules/jolt_physics/SCsub` adds `JPH_DOUBLE_PRECISION` when `precision=double`).
- The GPU would not benefit: vertex positions and matrices reach it as float32 in any build, so large coordinates lose precision
  there unless every renderer path were camera-relative.
- Jolt clamps body speed at 500 m/s by default; orbital speeds near Epsilon III are several km/s. A moving local
  frame is needed whatever the precision.
- GDScript `float` is 64-bit in every build, so double-precision universe positions in script cost nothing.

**Decision:** official single-precision engine; no double build.
- `UniversePos`: 3 × 64-bit floats, metres, in the inertial frame of the current star system (barycentric), plus
  `system_id`. Never stored in `Vector3`.
- `WorldFrame` (the `World` node): the local Jolt/render space. **As built (M6, D64):** it has one **anchor**, a free-falling
  point in 64-bit (a place on a Kepler rail such as the station, or a test particle in orbit), and a `UniversePos` is relative
  to that anchor in axes that do not rotate (barycentric numbers live only in the ephemeris, so stored places never fall
  behind). The frame's origin rides the anchor and moves by position rebases; after a velocity rebase it falls freely itself.
  Either way local physics only feels the tidal residual `g(x) - g(anchor)`, so a ship near the orbiting station is effectively
  weightless, which is physically right. `SimClock` stays at 0 at the start; the World holds the scenario's epoch and
  `system_time()` = epoch + sim time is what the ephemeris is asked (§19.3, §19.6).
- **Position rebase** when the focus object is > 5 km from the local origin: every `world_shiftable` node moves
  by `-offset` (`global_translate`); `origin += offset`; interpolation is reset at the end of that tick (below). **On in play since M3-T14**
  (maintainer Q13: at 900 km a float32 coordinate steps in 6.25 cm, and the ship's hull jumped while thrusting):
  `main.tscn` sets `World.auto_rebase_distance_m` to 5 000 with the player as `focus`; a bare `WorldFrame` keeps 0.
  - Where in the tick: `World._physics_process` (priority 0; §15.3), after the AI drivers (-10), the console and `Main`,
    whose commands are levels and rates and stay valid, and before every node below `World` (ships, bolts, props, effects)
    and the late systems, which all see the new frame. Jolt's contacts of the last step are still in the old frame
    (`RamResolver` takes the rebase off them).
  - Rules: places that outlive a tick are `UniversePos` (wave anchors, waypoints, the wing's leader link, the HUD's
    reference point, the respawn point) or are rebuilt from the live nodes each tick (contacts, perceptions, targets,
    hit sweeps, slots). The two things a rebase cannot reach by itself listen to `World.rebased`: the cockpit pivot's
    interpolation (`Main`; it follows the ship through a `RemoteTransform3D`) and the points of open ram contact windows
    (`ScsRamTracker.shift`). Parked pool ships and debris are shifted
    with the rest (harmless: they are placed again from a `UniversePos` when taken out). Particles stay in their node's
    frame (`local_coords`), never in global space, or a rebase would leave them behind (the explosion's sparks; since M3-T23 the `FxPool`'s emitters, which are `top_level` and `world_shiftable`).
  - Physics interpolation: **the world stalls together for the rebase tick.** A rebase inside a tick leaves interpolation
    alone; `World`'s internal `RebaseSettler` (physics priority 1 000 000, last in the tick, §15.3) then resets every visible,
    interpolated shiftable node, after everything has moved. The frames until the next tick draw every body, bolt, piece of
    debris, effect and both cameras at their tick pose, unblended: nothing blends across the jump, view-relative motion is
    kept (a bolt beside the ship stays beside it), and the HUD, which projects tick positions, matches what is drawn. The
    cost is at most one tick of held motion per rebase (one repeated frame; AC22 (H)). Hidden (parked) nodes and silent
    voices are skipped (`acquire`, `launch`, `play` reset them when they come back); a rebase outside a tick (the console
    between frames) resets at once. Measured at 5 000 m/s through a 5 km rebase (`test_rebase_in_play`, per rendered frame):
    resetting at the rebase itself (the first M3-T14 build) drew the bodies held while bolts and debris blended on, so a
    bolt's offset from the ship jumped 83 m off its motion in the frames of the rebase tick; not resetting at all draws
    everything sweeping by the offset over that tick (view-relative motion exact), but the HUD's markers through the chase
    camera were then 3.4 km off what is drawn (and the sky in the cockpit view, and anything spawned in that tick, would be
    too), so that was rejected. Now: 0.001 m and 0.000 m.
  - Cost: one rebase of the full sandbox (the player and 10 pooled ships, 20 parked debris chunks, 16 sound voices, 5 buoys
    and the chase camera: 53 nodes, plus bolts and effects in flight) costs about 0.28-0.30 ms idle (the median of a fight's
    rebases, from run to run; min about 0.12 ms, wall-clock spikes to about 0.6 ms), the shift, the `rebased` handlers and
    the end-of-tick reset together; the ships dominate it (a Starfury is 108 nodes, which the shift and the reset both walk).
    `world.rebases` and `world.rebase_us` watch it. Tests: `tests/integration/test_rebase_in_play.gd` and the `RebaseFight`
    fixture (`tests/fixtures/rebase_fight.gd`), which runs any live scene with the threshold forced low.
- **Velocity rebase** (on since M6-T05/T08, as built in §19.3): when the focus speed against the frame passes 2 000 m/s
  (`World.auto_boost_speed_mps`; Q8 chose 2 000 over this section's first draft of 200 because the frame rides its anchor below it)
  the frame is boosted onto the focus: `dv` comes off every body's `linear_velocity`, every core row, bolt and projectile,
  and `origin_velocity += dv`. The frame is then off its anchor and falls freely; back under 1 000 m/s it is boosted back onto
  the anchor and rides again. The boost is taken at the end of the tick and moves no position. Keeps Jolt well under its cap and
  float32 velocities small.
- Local space radius ~10 km. Anything farther (planets, sun, distant ships and stations) is not in Jolt: it is
  propagated in universe coordinates and rendered in scaled space (§14.4). B5's ~8 km length fits: at ±8 km
  float32 resolution is ~1 mm.

### §14.2 Gravity

**Decision:** celestial bodies (sun, planets, moons) move on analytic Kepler orbits ("on rails", deterministic,
seekable in time). Ships, projectiles, debris and (later) comets are massless test particles. No patched
conics for actual motion: sphere-of-influence switching makes flybys discontinuous. Patched conics may still be used for UI orbit previews.

**As built (M6, D66, §19.4): not a full n-body sum.** The maintainer chose that **only the strongest body inside its zone pulls**
(2026-11-10). A body's zone is the radius where its pull is at least `a_min` (0.5 m/s^2 in `data/star_systems.json`; 18 300 km
for Epsilon III), and the pull eases to zero over the outer fifth, so crossing a zone's edge is no jolt. Outside every zone nothing
pulls, inside a moon's zone the moon takes over from its planet, and nothing smaller than a moon pulls (`CLAUDE.md`). The star
does not pull near a planet: the frame falls with it. The n-body sum (`gravity::tidal`) stays in the kernel for tests only.

Coexistence with Jolt: project gravity stays 0 forever. Each tick every mover gets the residual `g(x_mover) - g(x_anchor)`
(off the anchor, `g(x_mover) - g(x_origin)`), taken from the tick's one sample of the frame (`frame.rs`), applied as a central
force on a ship, as an added velocity on a tier row or bolt (`bolt_kernels::advance`, `tier::step`) and through `HeldPull` on
debris, wrecks, explosions and projectile nodes. The brake and the AI's idle hold receive the residual as feed-forward
(`env_accel_b`). `WorldFrame.environment_accel` is that residual alone (the World's own field and M4's `GravityStandin` are
gone). Babylon 5's orbit (27 500 km, a pull of 0.22 m/s^2) is outside Epsilon III's zone, so the space around the station has no
pull; gravity is felt closer in. Expectation to communicate to
players: a solar flyby alone does not add heliocentric energy (that is physics); gains come from an Oberth burn at
perihelion or from flybys of moving planets (M9), and the sim does both correctly because it is honest.

### §14.3 Time acceleration

- `SimClock` owns sim time (64-bit seconds since epoch) and `warp`. Two regimes, KSP-style:
  - **Physics warp**, 2× and 4× only: Jolt keeps stepping at 60 Hz sim time with more steps per frame; controls
    stay live and thrust is allowed. It stays low because Jolt and the flight model are tuned for 60 Hz steps.
  - **On-rails warp**, 10×, 100×, 1 000×, 10 000× and 100 000× (cap ≈ 100 000×, configurable), only while
    coasting: no thrust input, no hostiles nearby. Jolt bodies are frozen; every ship is propagated by the gravity
    integrator (symplectic leapfrog, adaptive substeps bounded by the local gravity gradient). One 100 000× frame
    is ≈ 1 670 s of sim time, which is cheap for tens of ships. No collisions. At the cap, 1 AU at 30 km/s takes
    ≈ 50 s of real time.
- Entry rules: on-rails warp is refused while thrusting, with a hostile within 50 km or any AI in a combat state,
  during scripted mission sequences, and above a per-body altitude band's limit (the closer to a body, the lower the
  highest allowed level, as in KSP).
- **Automatic drop-back** when anything interesting happens: thrust or weapon input (straight to 1×), a hostile
  or unknown contact entering sensor range, a comms/dialog event or mission trigger, a proximity or
  collision-course alarm, crossing into a lower altitude band, arriving at a target or waypoint. Events are
  predicted: each frame the propagator looks ahead several warp steps and steps the warp down early enough that
  the event happens at 1×, so nothing (a periapsis, an encounter, a gate) is overshot at 100 000×.
- Leaving warp: the `WorldFrame` re-centres on the player, nearby objects are re-materialised from universe state
  into Jolt bodies.

### §14.4 Far-field rendering and LOD ("model blurring")

Decisions (M4-T31: the hulls are textured meshes, §7):
- Every hull mesh gets its levels of detail from Godot's scene importer (the manifest's `mesh.lods` stays empty; M4-T30d measured
  that a generated far level has nothing to win at the 500 battle). The importer's levels switch by screen size inside the renderer,
  with no node of ours.
- An AI ship keeps its mesh until it is **a few pixels across** (M7-T26): the importer's levels of detail, picked by the renderer
  so their error stays under a pixel, thin it out as it shrinks (a Saturn 3's 41 902 triangles fall to 834, a Starfury's 34 352 to
  1 650), so its shape holds all the way. Once its bounding radius covers fewer than `settings.far_ship_dot_px` (2 px) it is a
  **far dot** (§17.10): its hull, plumes and markers hidden and one point in the world's `FarDots` multimesh drawn instead, sized
  by its angular size with a 1-px floor (the user's model blurring). The switch is by size on screen, not distance: at 1 080 lines
  and 75 degrees a Starfury turns at 3.5 km, a Narn transport at 15 km, a Saturn 3 at 25 km and a Saturn 8 at 49 km, farther on a
  taller window. A `LodSwitcher` per ship decides with hysteresis (back a tenth inside). Before T26 the switch was a fixed 3 km,
  so a freighter turned into a dot 20 px across: the grey sphere the maintainer saw. A tier row (§17.14) follows the same rule: its
  far hull (`FarHulls`) until a few pixels across, then a far dot.
- Objects beyond the near field need not be resident at all, only their far representation; paging them in and out is later
  (the low-attention tier, §17.14, is the first step).
- **Scaled space** for the sun, Epsilon III, moons and anything beyond ~50 km: **as built (M6-T10, D68, §19.8)** not a separate
  camera or viewport but a layer of stand-in spheres in the near world's own pass, a few km from the camera at the body's true
  angular size, each pixel's depth pinned in the vertex shader to a slab in front of the far plane (a SubViewport cost 221 MB more
  at 3200x1800), lit from the true sun direction. Planets and the sun are procedural-shader meshes (sphere + atmosphere scattering + generated
  textures), because they are huge smooth bodies needing day/night lighting and limb effects; their near-field
  features (cloud layers, rings, belts) get their own meshes or particles.
- The starfield stays camera-relative (one per star system, generated).
- **Big props (M6-T15, D70, §19.9):** the jumpgate and the station's stand-in keep their own meshes out to the far plane (less their
  radius and 500 m), then are drawn shrunk toward the eye (the same angle, a continuous hand-off), and become a far dot once their
  bounding radius is under 4 px (`FarPropMath.DOT_PX`; the dot's size comes from a silhouette table the generators write). The
  planet hands over to the same dot when its disc is under 4 px. M4's rule (the 1 px floor, the square dimming, a tenth of
  hysteresis) is kept.

### §14.5 Hyperspace

A separate `Space` with its own `WorldFrame`, scene and environment, entered through jumpgates (or a capital
ship's jump engine later). It has no celestial gravity; instead the space provides `environment_accel`:
- **Gravitational incline**: a field that pulls ships away from the beacon lane, growing with distance from it;
  flying hyperspace means constantly working against it.
- **Currents**: a spatially varying flow field that accelerates ships toward the local flow velocity.
- **Beacons**: navigation nodes with lock range. Lose lock and you drift: a mission-failure condition and a
  gameplay hazard.

Same ship, same `FlightModel`; only the environment differs, which is exactly the D18 hook. Mapping between normal
and hyperspace positions is a per-system scale table (hyperspace distances are shorter). Rendered with red/orange
volumetric shaders and a shader backdrop. Combat in hyperspace reuses everything.

### §14.6 Scenes and the mission framework

- `Game` autoload state machine: `FrontEnd -> Loading -> InSpace(scenario) -> Debrief`. The front end is UI over a
  generated Babylon 5 interior scene (slow camera); mission select or free flight (encounters on/off).
- **Scenario** = data (`data/scenarios/*.json`: spawns in `UniversePos`, actors, factions, start state such as
  "in launch bay 3") + an optional **mission script** in GDScript with a small coroutine API: `await say(speaker,
  text)`, `await until(condition)`, `spawn(...)`, `objective_add/complete(...)`, `waypoint(...)`,
  `cinematic(path)`, `lock_controls(bool)`, `await player_did("roll_right")` (tutorial checks per DOF).
- **Triggers**: proximity/area, timer, target destroyed/disabled, dialog finished, input performed, actor
  arrived. **Objectives** with success/fail states feed the debrief.
- **Launch bays**: station hardpoints with a launch rail; the launch is a scripted state with a `CINEMATIC`
  camera mode (Path3D + look-at), then hand-off to the player with the bay's velocity.
- **Dialog**: subtitles + comms panel first (M5, used by the M8 tutorial). Voiced dialog comes later from an
  offline TTS generator run on the user's machine (candidate: Piper, see `docs/third-party.md`). Voices are produced
  by code, so they satisfy the procedural-only rule; generated audio stays out of git like every other generated
  asset. Dialog lines are data (speaker, text, voice id), so adding voices changes no mission scripts.
- M1 seam: the free-flight scene is already driven by `data/scenarios/free_flight.json` through `ScenarioLoader`.
- **As built (M6-T09, §19.6):** a scenario names its place in the system with `anchor` (the station's rail with `at` the station's
  position in the scenario's coordinates, a body and altitude, or any orbit) and its `epoch` (system seconds, or `"seeded"`).

### §14.7 AI, allies, towing, capital ships

- `AiPilot` = pure brain (`RefCounted`) + node adapter. Input: a perception snapshot (targeting candidates with
  faction relations, own state, orders). Output: `FlightCommand` + `CombatCommand`, the same interface as the
  player, so AI obeys the same physics and limits. Behaviours are utility-scored: attack, evade, escort, formation,
  follow path (the instructor's tour), guard, flee; Newtonian intercept maths shared with a future lead reticle.
- Factions and a relations table (Earth Alliance, raiders, Earthforce renegades, Narn, Centauri, Minbari, Drazi
  and other non-aligned worlds, Shadows, Vorlons). M1 seam: `TargetInfo.faction`.
- **Towing**: a custom tether force (spring-damper with rest length, max length and breaking strain, applied at
  hardpoints on both bodies), not a Jolt joint: robust under frame rebases and large mass ratios. A "tow" assist
  mode in `FlightAssist` damps oscillation.
- **Capital ships and stations**: `RigidBody3D` with large mass (stations: kinematic in the free-falling frame),
  compound collision generated from parts, turrets as child nodes with AI gunners, subsystem damage. B5: a
  non-rotating hub with docking/launch bays and a rotating drum as a separate `AnimatableBody3D`; defense-grid
  emplacements as hardpoints the tour can point out.

### §14.8 Procedural asset framework

`tools/procgen` (§9) grows, it is not rewritten:
- **core**: the textured mesh writer (M4-T30a: UV atlas, the four maps, the glb) is the one exporter every asset uses; add SDF
  sampling, impostor and scaled-space texture bakers, a generated far level where one earns its place, a collision builder
  (convex pieces from parts).
- **parts**: hard-surface library (hull sections, panels, greebles, nozzles, trusses, docking bays, turrets,
  rotating drums, solar panels) and organic library (SDF/metaball and spline-swept bodies, noise surface detail)
  for Shadow and Vorlon designs.
- **styles**: one design language per faction as a parameter set: palette, panel density, curvature, symmetry,
  greeble set, surface finish. View-dependent sheen (a shader layer over the maps, as the liveries are) for Vorlon and
  Shadow iridescence.
- **assets**: parametric families, not one-offs: `starfury_aurora`, `starfury_thunderbolt`, `raider_fighter`,
  `raider_control_ship`, faction fighters and capitals, `babylon5_station` (~8 km, hub + rotating drum + bays +
  defense grid), `jumpgate`, planets (shader parameters + generated textures), `asteroid_field` (noise-displaced
  bodies), `comet` (nucleus + coma/tail volumetric shading), interiors (front-end B5 interior), per-system skies,
  and later voice lines rendered from dialog data by an offline TTS tool.
- Every asset emits the same contract: the textured mesh and its maps, the OBJ, collision primitives, hardpoints, manifest. Large
  assets (the station) may take minutes, so CI caches outputs keyed by a hash of the generator sources and seed.
  Outputs stay out of git (D9).

### §14.9 Seams already in M1 (and what is deliberately not)

Built in M1 because each is cheap and avoids a later rewrite:

| Seam | M1 task | Avoids later |
|---|---|---|
| `UniversePos` + `World`/`WorldFrame` parent for all world objects, `rebase()` tested, auto-rebase off (on in play since M3-T14, §14.1) | T09 | Re-parenting every scene and auditing raw `Vector3` positions when large worlds arrive |
| `World.environment_accel()` applied by the Ship each tick (returns zero); `env_accel_b` feed-forward in the brake | T08, T10 | Retrofitting gravity and hyperspace fields into the flight path |
| `SimClock` autoload; rule: no wall-clock time in gameplay | T01 | Hunting timers when time warp lands |
| Flight/Combat/Ui command split | T06 | Untangling player-only input from what AI pilots write |
| `TargetInfo.faction` | T14 | Changing the targeting data model for IFF, allies and enemies |
| `ShipSpec` per ship class with `asset_id`; `mass_flow` in `FlightOutput` (unlimited reaction mass) | T08, T10 | Ship-class hard-coding (Thunderbolt) and a flight-model change for finite fuel |
| Scenario JSON for free flight, spawns in universe coordinates | T14, T15 | A second spawn path when the mission framework arrives |
| `tools/procgen` framework layout, per-asset output dirs (the manifest's `lods` array was the seam until T31 removed it; `mesh.lods` stays empty, Q45, and its validator stays for M6's generated far levels) | T02, T04 | Moving files and rewriting import paths for every later asset |
| Camera mode enum | T12 | Reworking the rig for cinematic and free-look modes |
| Debug console registry, whitelisted state providers, `debug.invulnerable` flag | T07 (+ each subsystem's task) | Bolting debug tooling onto every subsystem later; M2 hull damage only has to read the flag |

Deliberately **not** seams in M1, because they cannot be made cheap: the moving (velocity-rebased) frame and tidal
gravity (§14.1-14.2), on-rails warp (§14.3), the LOD/scaled-space render layers (§14.4) and the hyperspace space
(§14.5). Each is its own roadmap milestone.

### §19.18 The raider strike carrier, early delivery (M12-T19, now M10-T19; merged into M8 by M8-T07)

The first real capital hull, built ahead of M10's framework (M10-T05, T07) and moved onto it when that lands. The asset is in
`docs/assets-capital.md`; this is the game side.

- **The body.** A `CapitalShip` on the capital framework since M10-T122 (Q155; until then the class `strike_carrier` of
  `CapitalStandin`, which now builds the bench's boxes only): sections and subsystems, hulk and break-up, engine and light
  nodes, the far swap and the native helm and brain as any capital (`docs/architecture/capital-ships.md`). `CarrierPool.HULLS`
  names the hull a raid's class is built from. Its numbers are a `ShipSpec` (`assets/ships/raider_strike_carrier.tres`: mass,
  thrust, turn rate and torque, hull points, `can_open_jump_point`): a reaction drive with no retros, so it turns about to
  brake, and side thrusters of 2 m/s2. A 180-degree turn takes about 6.0 s and ends 9.8 degrees past its heading, within 5
  degrees after 6.2 s. It has no weapons. Raid and mission code read `CapitalBody` (`pads`, `set_course`, `course_heading`,
  `carrier_class`, `enter_play`, `stow`), never the hull's class. A carrier left a hulk is a kill: its raid ends
  (`CarrierJumps.carrier_disabled`), the wreck stays until it is shot apart.
- **Docking** (`CarrierDock`, a child of the carrier; `CarrierCradles` is the bookkeeping, `CarrierPads` the pads). A docked fighter is a pooled ship
  kept out of play (hidden, out of Jolt, its pilot held with `AiPilotDriver.in_passage`) and drawn on its cradle as one instance
  of the dock's multimesh, so riding costs nothing per tick. A launch brings the ship back at its cradle and pushes it 30 m
  straight out over 2 s before its pilot is let go. A fighter called back is flown round the hull to its cradle's approach
  point 60 m out, then drawn in onto the pad over 4 s. While it is launched or drawn in it does not collide with the carrier.
  The paths are native: `native/src/dock_kernels.rs` (engine-free, a row's result depends on that row alone, so 1 and 6 threads
  agree; it runs on the main thread, since it writes poses the same tick) behind `ScsDockRows`; GDScript applies the poses and
  turns a wanted velocity into a `FlightCommand` through `PilotSteering`, as the vortex passages do.
- **The raid** (`CarrierJumps`, `CarrierTactics`). A raiders' raid `via: "carrier"` comes behind the strike carrier
  (`CarrierJumps.class_for`); other factions keep the cruiser stand-in. The raid's `carrier` data picks how its fighters arrive
  (`arrival`: `docked` on its cradles, launched once it is clear of its point, or `beside` it out of its point as M6-T23 did)
  and tunes it (`standoff_m`, `recall_left`, `fighter_return_hull`, `retreat_hull`, `wait_s`, `raid_s`, `flee_mps`, `name`). Its run goes arriving, holding (it
  launches; a raid whose `then` is `stay` launches too, then stays), `standoff` (every 0.5 s it asks the pilots' shared
  contact scan, `ContactScan.contacts_for`, a native query, for the nearest enemy ship or capital; inside its stand-off it backs
  away with its stern to it; a fighter under its hull share is called back), `fleeing` (the retreat rules below), then
  leaving through a point it opens at its hull's `jump_point` anchor (it holds that point to a length past the anchor, since
  the anchor is beyond the usual two lengths). Fighters still on their way home as it crosses its point's mouth follow it
  through when they can reach the mouth while it takes them in (§19.16) and are left behind otherwise (below);
  the docked ones leave with it and go back to their pool. Destroyed, its docked fighters are destroyed with it
  (`HitInfo.CAUSE_CARRIER_LOST`, no credit) and the points it holds collapse (§19.16).
- **The retreat rules** (M8-T08, D83, the maintainer 2026-11-18; they replace M10-T19's thresholds). The numbers are data:
  `data/capitals/capitals.json` holds each faction's carrier doctrine (`CapitalData.doctrine`; the raiders': `recall_left` 3,
  `fighter_return_hull` 0.2, `retreat_hull` 0.5, `wait_s` 90, `flee_mps` 60, `standoff_m` 2500), a raid's `carrier` options
  lie over it and `CarrierTactics.DEFAULTS` under it. Standing off, every 0.5 s: a fighter under 20 % hull is called home
  alone; when only 3 of the raid are left in the fight (flying on their own; a raid that came with 3 or fewer goes home at
  its first loss) all are called home, and it stands off until they are aboard, however far the fight has moved from it.
  The carrier flees (`CarrierTactics.flee_reason`) when its hull is down to 50 % (`hurt`), its raid is over (`raid_over`: its
  script, the console, `raid_s`) or every surviving fighter has docked (`all_docked`, also with none left alive); on `hurt`
  and `raid_over` it calls everyone home first; attacked or with an enemy near, fighters with a pilot form up and go out after it
  instead ([§22.20](../capital-ships/carrier-wings.md)). Fleeing (`flee_move`, state `fleeing`): with its drive recharged (§19.16) it
  holds still for the fighters on their way (`wait`), then slows onto its bow and jumps through its own point (`jump`); with
  the drive still recharging it runs at `flee_mps` for the nearest jumpgate (`gate`: round the gate's side, onto its axis and
  through the mouth, `CarrierTactics.gate_run_target`; it asks the gate's traffic control and holds short on the axis while
  told to hold; the gate's departure vortex opens for it and it is gone at the ring, `gate_departures`), or with no gate away
  from the nearest enemy (`run`) until the drive is ready. `wait_s` only bounds how long it holds still for its fighters
  before it jumps. M10-T116 (M9.6-T21, Q11): as the carrier crosses the mouth of its way out (its own point or the gate) its
  fighters still on their way home are taken off the dock; those with an AI pilot that can reach that mouth within
  the gate's `GateJump.FOLLOW_WINDOW_S` (20 s) or its own point's time (§19.16), at their own run-in speed (`GateWingJump.run_s`), follow it as one group with it (at the
  gate each on its own lane, lined up and held short until in line, not paced, since they come off their way home fast and
  facing anywhere; at its own point flying its way in, spared by the point from the moment they are sent, so their pilots do
  not keep clear of its funnel), and the way out is held for them that long at most; its own point takes the carrier from the
  mouth to the ring in `CarrierJumps.SWALLOW_S`, as its arrival brought it out, so it is not in their way; the rest, and
  any not through by then, are let go and are the carrier's no longer (`left_behind`). Those through go back to their pool
  (`followed`, the `carriers.followed` key). So a carrier whose raid fails early cannot jump at once: it can be run down,
  and gets away if the pursuit breaks off. Tests: `test_carrier_logic.gd` (the rules, the doctrine and the drives as data),
  `test_jump_capability.gd` and `test_jump_holds.gd` (the drive, the pool's refusal), `test_strike_carrier.gd` (home at 3
  left and under 20 %, flight at 50 % and with every survivor docked, the jump, the gate, the run, a cradle-less carrier, its
  craft following it through its point and the gate within the window).
- **The play-test rules of 2026-11-20** (M8-T08; all per carrier at 2 Hz in GDScript: `CarrierTactics` pure, `CarrierManeuvers`
  the decisions, `CarrierJumps` the glue; the doctrine's keys in `data/capitals/capitals.json`). It never sits still: `CarrierTactics.weave` adds a velocity
  of `weave_mps` whose direction turns once in `weave_period_s`, on a plane and phase from the run's own seed (a hash of
  the carrier's name and its raid's number; sim time), while it stands off and while it waits for its fighters. It keeps out
  (`keep_out`) of every hostile station's guns (`StationGrid.reach_m`, the furthest any mount fires from the station's
  centre, plus `grid_margin_m`) and of groups of hostile fighters (`wing_size` within `wing_span_m`, seen within `watch_m`,
  kept `wing_keepout_m` off). Hit within `attack_memory_s` it is under attack: it turns its stern to whoever hit it and
  opens the distance at `flee_mps`. Cornered (`cornered`: under attack with its drive empty) it launches every docked
  fighter in one tick (`CarrierDock.scramble`), turns round those on their way home and calls nobody home until it can
  jump or the attack stops. Its run for the gate steers at `route_via`: the gate, or a point beside a keep-out when a way
  round costs less (flying time plus `danger_weight` times the time inside keep-outs), so with every way dangerous it
  still goes. A carrier's fighters are exempt from the low-attention tier while they are its own (parked there they read
  as lost, and a carrier far from the player called the rest home or fled at once: the bug the maintainer saw).
- **In a mission** (M8-T08). A spawn's `carrier.name` names the raid's carrier while the raid lasts and makes it a mission
  actor (`MissionStage`): a `destroyed` trigger on it holds only when it was destroyed, not when it got away
  (`MissionWorld.set_left`). A fighter riding in docked counts as in play (`CarrierJumps.RIDING_META`), one back on a cradle
  after a recall as out of it, so a wave is down once every raider is dead or home. A mission's docked fighter keeps its
  tier exemption through its launch (`CarrierDock` remembers it). The civilian escort's three waves (six, eight and ten raiders) ride in docked on
  `RAIDER CARRIER 1` to `3` (`data/missions/civilian_escort.gd`, `WAVES`), and destroying any of them is its optional
  objective `carrier`. Its progress marks use NAV BETA's place, not the buoy (which a stray bolt can take), and it has
  arrived once the civilian has flown its route to the end, wherever a raid has chased it since.
- **Per tick and per event.** Native: the docking paths. GDScript per tick: the carrier's engine and helm forces (as every
  capital stand-in's), and applying the dock's poses. GDScript per event or at 2 Hz: the stand-off decision, recalls, the run's
  state changes.
- **Console.** Command `carrier [status|launch|recall|hurt|kill|charge]`; `transit docked`; provider `carriers` gains `docked`,
  `returning`, `launched`, `recovered`, `left_behind`, `hull`, and with M8-T08 `flee`, `move`, `drive_left_s`,
  `gate_departures` (`carrier charge` readies its drive). No new setting.
- **Tests.** Rust: `dock_kernels` (8). GUT: `tests/unit/test_carrier_logic.gd` (collision, cradles, tactics, the native rows),
  `tests/integration/test_strike_carrier.gd` (the body, engines and helm, docked arrival and launch, recall and jump out, a
  fighter left behind, the retreat threshold, backing away stern-on from an attacker, a badly hurt fighter called back alone, a
  staying carrier launching, death with docked fighters, the console), and M6-T23's raid test in
  `tests/integration/test_encounters.gd`, now on the strike carrier, with a docked raid flown by AI pilots beside it.
- **Known gaps.** The carrier is not in the low-attention tier (a raid carrier is exempt, as M6-T23's was). Its break-up
  chunks are generated but its death is the whole-hull explosion (M10's staged break-up comes later). A returning fighter is
  steered by the dock, not by its own brain, and does not avoid other ships on the way. It plans its braking with what it
  sheds nose first (`CarrierPads.brake_mps2`: its retros, a third of a raider's mains), so it reaches its approach point slow
  enough to be taken; planned on its mains it arrived too fast to stop and flew on into the hull.
