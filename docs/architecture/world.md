# Architecture: World and long-term architecture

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
    (`RamTracker.shift`). Parked pool ships and debris are shifted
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



## 19. Epsilon space at true scale (M6)

What M6 adds to §1-§18 (tasks in `docs/milestones/m6-epsilon-space-at-true-scale.md`; evidence for the frame in
`docs/research/m6-moving-frame.md`). The game now sits in the real Epsilon Eridani system at true scale: the local space is a
moving, free-falling frame, bodies move on Kepler rails, one gravity rule acts on every mover, the planet and the sun are drawn in
a scaled-space layer, and the first jumpgate has its vortex. Decision numbers D64 to D71 are M6's. The kernels are engine-free
Rust under `native/src/` (`test_the_kernels_hold_no_engine_type` and its two M6 siblings); the rest is statically typed
GDScript. Task ids below are M6 tasks.

| Part | Read | Replaced or changed by |
|---|---|---|
| The moving frame, the anchor, the velocity rebase | D64, §19.3 | the 200 m/s threshold of §14.1's first draft: 2 000 m/s (Q8) |
| Ephemeris and gravity | D65, D66, §19.4 | M4's `GravityStandin` and the World's own field: gone |
| Flying under gravity | D67, §19.5 | the 9 999 m/s clamp as an absolute speed (§5.6): now against the reference |
| Scenarios at true scale | §19.6 | - |
| The rebase's cost (L4) | §19.7 | AC2 restated |
| Scaled space, the planet, the sun | D68, §19.8, §9.4 | - |
| Far representations | D70, §19.9 | §14.4 |
| The jumpgate and the vortex | D69, §19.10 | M5's `JumpArrival` and its pool (§18.1 D51, §18.12) |
| Seams for M9 and M11 | D71, §19.11 | - |
| Vortex detail by distance, mass arrivals | §19.14 | M6-T20 |
| Ships fly the vortex funnel | §19.15 | M6-T22 |
| Who may open a jump point | §19.16 | M6-T23 |

### §19.1 Decisions

| # | Decision | Rationale (short) |
|---|---|---|
| D64 | Each `WorldFrame` has one **anchor**, a free-falling point in 64-bit (a place on a rail, or a test particle in orbit), and a `UniversePos` is relative to it. The frame **rides its anchor** (`origin_velocity` 0) and moves only by position rebases until the focus passes **2 000 m/s** against it; the **velocity rebase** then boosts the frame onto the focus and it falls on its own until the focus is back under 1 000 m/s. One gravity sample per tick; the frame's step is last in the tick | Stored places and static rows stay valid with no change; float32 speeds stay small; Jolt stays far under its cap; a boost moves no position |
| D65 | One ephemeris in the native core: Kepler orbits, one element set per body around its parent, evaluated directly at any time (seekable, no state between ticks), answering in 64-bit **relative to a point it is given**. The station and the gate are on rails like bodies | Seekable for M9's warp; no barycentric subtraction of 1e11 m numbers |
| D66 | **Only the strongest body inside its zone pulls.** A zone is the radius where a body's pull is at least `a_min` (0.5 m/s^2; `sqrt(GM / a_min)`, 18 300 km for Epsilon III); the pull eases to zero over the outer fifth. Outside every zone nothing pulls; nothing smaller than a moon pulls. A mover feels `g(x) - g(anchor)` (the tidal residual), both under the same rule | A frame that falls with its anchor feels almost nothing; the station's orbit (27 500 km) is outside the zone, so station keeping costs nothing |
| D67 | Speed is read against the ship's **reference** (a place's velocity, or the circular orbit's at the ship near a body), never against the frame. The brake, assist, thrust fade and the 9 999 m/s ceiling read `v - v_rest`; against a body the brake **settles the ship into the circular orbit** at its altitude. Hitting a body or its atmosphere's top destroys the ship | A ship in a steady orbit reads about 0 and can hold the orbit; escaping is just thrust |
| D68 | The star, the planets and (for the far station and gate) other big things are drawn in a **scaled-space layer** in the near world's own pass: a small stand-in per body a few km from the camera at its true angular size, its depth pinned in the vertex shader to a slab in front of the far plane | No second camera or viewport (a SubViewport cost 221 MB more at 3200x1800); the near world, dots and effects draw over it by the ordinary depth test |
| D69 | The jumpgate is a generated prop with collision and a `Targetable` broadcasting to 1 000 km, with a stand-alone **vortex** (meshes and shaders only): orange/yellow for a departure, blue for an arrival. **The same vortex everywhere**: open jump points of ships use it too, and it replaced `JumpArrival` | One effect, one set of tests (Q12, revised) |
| D70 | Big props (the gate, the station's stand-in) have three draw paths by distance: their own meshes, the same meshes **shrunk toward the eye** past the far plane, then a **far dot** under 4 px. The planet keeps the scaled layer, then the dot | No pop: size and direction are continuous by construction |
| D71 | M6's state (anchor, sample, rest velocity) lives on the `WorldFrame` and its core, never in an autoload or a static; the ephemeris is seekable and the integrator takes any step | M9 reuses both; M11 adds a second frame |

### §19.2 Layout additions

```
native/src/ephemeris.rs        Kepler elements, the body tree, add_on_orbit (T02)
native/src/gravity.rs          the zone rule (pull_at, dominant, residual, residual_rows), kick, drift, step (T02)
native/src/ephemeris_binding.rs ScsEphemeris: state, relative_state, zone_radius, dominant (T03)
native/src/frame.rs            Frame: anchor (Rail or Particle), origin, origin_velocity, the tick's sample (T04, T05)
native/src/frame_rows.rs       ScsSimCore.frame_*: the frame's shell; game axes (x, y, z) -> kernel (x, -z, y)
native/src/static_rows.rs      the statics' in-place shift (T06)
native/src/rock_stream.rs      ScsRockStream: which rocks are live in Jolt (T21)
data/star_systems.json         a_min, bodies (Epsilon III), places (babylon5, the gate on its orbit) (T03)
src/world/star_system.gd       StarSystem: load, validate, build ScsEphemeris, impact radii, orbit_state
src/world/star_system_host.gd  StarSystemHost: the `system` provider, DEFAULT_ANCHOR
src/world/world_frame.gd       WorldFrame: anchor, sample and frame-step slots, boost, riding, system_time()
src/world/scenario_frame.gd    ScenarioFrame (pure): a scenario's anchor and epoch
src/world/reference_frame.gd   ReferenceFrame (pure): the reference pick, rest velocity, altitude rule
src/world/flight_reference.gd  FlightReference: the shell that feeds the player's ship (priority -5)
src/world/planet_impact.gd     PlanetImpact (priority 205)
src/world/held_pull.gd         HeldPull: a mover's pull, read once a second of its life
src/world/rock_bodies.gd       RockBodies: dormant and live rock bodies
src/world/shiftable_registry.gd ShiftableRegistry: the shiftables in play
src/environment/scaled_placement.gd, eclipse_math.gd   pure: placement, the star's lit part
src/environment/scaled_space.gd, planet_look.gd, sun_look.gd   the layer, the planet's and the star's look
assets/shaders/scaled_body.gdshader, scaled_planet.gdshader, scaled_atmosphere.gdshader, scaled_star.gdshader
src/rendering/far_prop_math.gd, far_prop.gd, far_prop_host.gd   far representations (T15)
src/props/jumpgate.gd, jumpgate_host.gd, jump_vortex.gd(+shader), jump_point_pool.gd, vortex_timing.gd, vortex_fit.gd,
  vortex_swirl.gd, gate_activation.gd, gate_jump.gd, gate_jump_prompt.gd, gate_autopilot.gd
tools/procgen/assets/planet.py, jumpgate.py; tools/procgen/core/silhouette.py   generators (§9.4 for the planet)
```

### §19.3 The moving frame (D64, T04, T05)

**The anchor.** `Frame` (`native/src/frame.rs`, 64-bit, kernel axes) holds a copy of the star system, the anchor, the local
origin against the anchor and the tick's sample. The anchor is a `Rail` (a place on its orbit: the station) or a `Particle` (a
test particle in orbit about a body, started half a kick back). `WorldFrame.anchor_on_rail(place)`, `anchor_in_orbit(body,
altitude)` and `clear_anchor()` set it; `anchor_offset` (T09) is the scenario's origin from the place the World rides. A
`UniversePos` is relative to the anchor in axes that do not rotate; barycentric numbers exist only inside the ephemeris. The frame
is **quiet** (a residual of exactly zero, nothing read) when the anchor feels no pull and every zone stays more than 1 000 km
(`QUIET_MARGIN_M`) from the local origin, which is the station's case and keeps the parity recordings' bits.

**The console carries the player, not the world (M7-T66).** `frame orbit`, `drop` and `rail` (`WorldFrame.orbit_focus`,
`drop_toward`, `rail_focus`) put the frame on a new anchor at the player's new place: a position rebase the focus sits out (the
shift's float32 remainder goes onto the focus, so it lands to the millimetre), a velocity rebase by the new anchor's velocity taken
at once (the focus never holds it: Jolt caps a body at 10 km/s), then the new anchor under the frame, riding it
(`ScsSimCore.frame_set_origin_velocity`). Every other object keeps its universe position and velocity. `anchor_on_rail` records the
**home rail** the world was laid out on; while the anchor is anything else, the anchor-tied things (`world_anchored`) ride the home
rail instead (`_follow_home`, each sample) and `anchored_velocity()` gives their velocity to the targeting and the rams. Far from
the origin a float32 place steps in metres (2 m at 27 500 km), so each anchor-tied node carries its own sub-step remainder per
drift (`_scs_drift_owed`), and leaving the home rail notes every anchor-tied node and static row against it in 64-bit: back on it,
they go back exactly. Babylon 5 is then 27 000 km from a player 400 km over Epsilon III, as in real space; D66 still holds there:
the station's region feels no pull while the station follows its Kepler rail, a 0.22 m/s^2 mismatch nobody is near to see.

**Where round the body, and the atmosphere floor (M7-T68).** `orbit_focus` and `drop_toward` take `around_deg`, counted round the
orbit plane (XZ, the way the orbit travels, about +Y) from the sub-solar point, with the star where the scaled layer draws it
(`sunward_deg`, `scaled epoch` included): `day` 0 (the default), `dusk` 90, `night` 180, `dawn` 270, or any angle; round the star
an angle from +X. An altitude at or below the body's atmosphere top (Epsilon III's 100 km, the impact rule's line) is refused with
the floor named (`test_frame_position`).

**Every move goes home first (M7-T71).** `WorldFrame.return_home()` puts the frame back on the home rail when the console moved it
(`rail_focus`); every command that moves the player into the scenario's region calls it first (§20.11), so the pull, REF, the
readings and the assist follow the new place. The scaled layer reads the bodies straight from the ephemeris whenever the frame
rides a rail, a place's or a body's (`on_rail()`), so the planet is drawn at its true distance after `frame drop`
(`test_frame_return`).

**One sample, the step last.** The tick's slots, around the order of §15.3:

| Priority | Who | What |
|---|---|---|
| -100 (`SAMPLE_PRIORITY`) | `WorldFrame` | takes the tick's time once: bodies placed against the anchor, the zones, the anchor's pull and the origin's own pull. Every mover reads this one sample |
| -12 to -1 | tier, drivers, brains, the flight batch | the movers; the flight step adds the residual natively |
| -5 | `FlightReference` | hands the player's ship its rest velocity |
| 0 | `World` | position rebase; decides whether a velocity rebase is wanted (`_auto_boost`), does not take it |
| 1, 100 to 400 | bolts, hits, rams, missions | |
| 205 | `PlanetImpact` | ships and capitals inside a body's impact radius die |
| `SimCore.OUT_PRIORITY` + 1 (`FRAME_STEP_PRIORITY`) | `WorldFrame` | takes a wanted boost, then steps the anchor and the origin |
| 1 000 000 | `RebaseSettler` | resets interpolation after a rebase |

**The integrator** is kick, then drift, once per physics tick in 64-bit (`gravity::kick`, `drift`, `step`): leapfrog with the
velocity half a step behind, the step Jolt and the tier already take. One fixed step and operation order, so the same bits on
every run; M9's warp composes the same two with its own step. Budgets (measured): an empty frame follows a 400 km circular orbit
within 0.005 m over a whole orbit (budget 0.05 m) and an `e` 0.3 orbit ends within 0.1 m; a ship coasting along the track from the
station's point stays within 0.08 m of a 64-bit run at 1 km, 0.05 m at 3 km (tier) and 0.025 to 0.06 m in Jolt over a whole orbit
(budget 0.5 m).

**The velocity rebase.** When the focus passes `auto_boost_speed_mps` (2 000 in `main.tscn`; 0 turns it off) against the frame,
`WorldFrame.boost(dv)` is asked for; the frame's last slot takes it. **It is taken at the end of the tick, not in `World`'s slot**
(a change to D64's first draft): bolts, debris and the tier step themselves inside the tick and the bodies in Jolt's step after
it, so a boost at priority 0 put the bolts one step ahead of the bodies (33 m at 2 000 m/s). A boost takes `dv` off every body's
`linear_velocity`, every core row (`Rows.boost`, `Bolts.boost`, `TierRows.boost` with a capital's `cruise`), the ram tracker's
remembered velocities and open windows (`Tracker.boost`), and every projectile, chunk, wreck, explosion, emitter and far flash
(`frame_boost(dv)` or a `boosted` listener: `DebrisPool`, `FxPool`, `FarFlashes`, `RamResolver`); `origin_velocity += dv`, and
`TierDirector` settles the boosts a parked body sat out (`boost_sum`). The frame is then **off its anchor**: it falls freely and a
mover feels `g(mover) - g(origin)` (`origin_pull` fixed at the sample), exactly zero at the local origin; the anchor-tied things
(group `world_anchored`: buoys, the gate, a stand-alone vortex, the station's stand-in, belts and fields, mines) and the static
rows move with the anchor each tick (`drifted(shift)`). When the focus is under half the threshold the boost goes back onto the
anchor and the frame rides again. A boost moves no position, so it needs no interpolation reset. Particles stay in their node's
frame.

**Rest velocity.** Speeds are read against `v_rest`, never against the frame (§19.5). While the frame rides its anchor and the
anchor is the reference, it is zero and every result is bit-identical to before M6.

### §19.4 The ephemeris and gravity (D65, D66, T02, T03, T07)

- **Ephemeris** (`ephemeris.rs`): elliptic orbits (e up to 0.99), Kepler's equation by Newton with a fixed 24 steps, a body tree
  evaluated at any time (`state`, `relative_state` against a body or place), `add_on_orbit` for a point sharing an orbit at a phase
  offset (the gate on the station's orbit, 50 km ahead). GDScript reads it through `ScsEphemeris` only (`StarSystem`); no second
  implementation. `data/star_systems.json` holds `a_min`, the bodies (Epsilon III: `gm` 1.68e14, radius 4 780 km, atmosphere top
  100 km, a 0.6 AU circular orbit; no moon, Q1) and the places (Babylon 5 on a 27 500 km circular orbit, period 19.4 h; the gate).
  Metres, seconds, degrees; `gm` is authoritative; every refusal on load names the key.
- **Gravity** (`gravity.rs`): `pull_at`, `dominant`, `residual` and `residual_rows` implement D66; the n-body sum and `tidal` stay
  beside it for tests. `Frame::residual_rows` gives a batch the bits one `residual` per mover gives, in 1 and 6 parts.
- **Who feels it.** Ships: the native flight step adds the residual to every ship it flies, as `env_accel` and the brake's
  feed-forward (`env_b`); a ship on its own model (the player's) reads `WorldFrame.environment_accel`, which is the residual alone
  (the World's own field and `GravityStandin` are gone). Tier rows: `tier::step` takes the pull per row on top of the engines' held
  acceleration; a hulk falls, a capital's engines hold its cruise against the pull. Bolts: `bolt_kernels::advance` adds the pull times
  the 32-bit delta before the move (a bolt launched this tick neither moves nor falls). Debris, wrecks, explosions and projectile
  nodes: `HeldPull` reads the pull once per second of the mover's life and after a boost (0.0027 m off a per-tick read over an 8 s
  chunk, cheaper than a per-tick read). With no pull every step is the old one bit for bit.
- **The bench.** `battle` and `typical` fly in a 400 km circular orbit of Epsilon III (`BenchLayout.gravity_orbit`); the runner
  anchors the frame there and puts the rail back after. The seeded weapon battle's recording (`weapon_rows_battle.json`) is that
  orbit with the tier off (comparison table in `tests/fixtures/parity/README.md`).

### §19.5 Flying under gravity (D67, T08)

- **Rest.** `kernels::flight::Rest` goes into `flight::tick` beside `env_accel`: the brake gets `v - v_rest` and the feed-forward
  `env - a_rest`; the thrust fade, the assist's safe speed and the 9 999 m/s ceiling read `|v - v_rest|` (the pull itself is
  applied in full). The flight step gives each ship the World's rest (`frame_rest`: minus the frame's velocity and its origin's
  pull) or a ship's own (`set_rest`, `clear_rest`); the tier's step does the same for fighters. `Ship` does it in GDScript for the
  player (`rest_velocity()`, `set_reference_rest`, `SpeedGovernor.clamp_against`); `ship.speed` is the speed against it. A zero
  rest is a branch that keeps the old expressions.
- **The reference** (`ReferenceFrame`, pure, `FlightReference`, its shell): the mission's reference if it names a candidate; else
  the nearest place whose broadcast holds the ship (`settings.reference_place_range_km`, 1 000, held to a tenth beyond); else the
  dominant body; else none (the World's anchor). A body's rest is the **circular orbit's velocity at the ship**, prograde in the
  plane of the ship's motion, `sqrt(pull r)` from the zone rule, falling with the ship's own pull so the brake's feed-forward cancels:
  holding the brake settles the ship into that circle, and holding it far from any place is an orbit, not a stop against the
  planet. Console `reference [auto|<id>]`, provider `reference`.
- **HUD** (`HudLayout.relative_velocity`): `REF <name>  <range>  <closing>`; the speed, the velocity marker, the drift sphere and
  the angles read against the reference; `ALT <km>` on a line under it while a body is the reference or the ship is within
  `settings.hud_altitude_radii` (1.0) radii of its surface. `Main.reference_point()` is the reference's universe position.
- **Brains** get their snapshot (`snapshot_into`) with the World's rest taken off every local velocity (bodies, tier rows, missiles,
  bolts), so cruise, stop and run-up speeds mean speed against the place with no brain changed. Spawn velocities in data, waves,
  missions, gate arrivals and encounters are against the place. GDScript-only brains (`perceive()`) still read frame velocities.
- **Planet impact.** `PlanetImpact` asks the core each tick for rows (tier rows and the player included) inside a body's radius
  plus `atmosphere_top_m` (`frame_set_impact_radii`) and kills each with `HitInfo.CAUSE_PLANET`; god mode does not hold a ship up.
- Held under assist in a 400 km orbit with the brake held 20 s: within 0.000 m / 0.0011 m/s riding, 0.029 m / 0.0027 m/s in a frame
  boosted 2 500 m/s (`test_low_orbit_flight.gd`).

### §19.6 Scenarios at true scale (T09)

- **`anchor`** in a scenario file (`ScenarioFrame`, parsed by `ScenarioLoader`): `{"place": "babylon5", "at": [x, y, z]}` (the
  World rides the place's rail; `at` is where the place stands in the scenario's coordinates, so every layout keeps its numbers;
  `standin` puts the station's stand-in there), `{"body", "altitude_m", "phase_deg", "inclination_deg"}` (a circle that high) or
  `{"orbit": {...}}` (any orbit; the start state comes from the ephemeris on a copy of the system, `StarSystem.orbit_state`).
  With no `anchor` the scenario's origin is on the station's rail with no stand-in. The anchor is the scenario's origin: for the
  place form the World rides the rail with `anchor_offset`, and the few readers that took the anchor for the place subtract it
  (`ScaledSpace.body_from_anchor`, `FlightReference.places`), so no scenario position moved.
- **`epoch`**: seconds of system time at the start, or `"seeded"`. **The sim clock still starts at 0**; the World holds `epoch_s`
  and `system_time()` = epoch + `SimClock.now()` is what every ephemeris reader asks. A seeded epoch (`ScenarioFrame.seeded_epoch`)
  takes a lit start with the planet's centre within 25 degrees of the player's forward and its disc at least half lit.
- All seven scenarios place the station 6.6 to 9.6 km from the start (`[5500, -1200, -6000]`; `belt_showcase` `[2000, 4500,
  -9000]`) with an epoch (free flight seeded; the sandbox, showcases and escort 540 148 s; the instructor's route 3 267 594 s; the
  dogfight 7 482 671 s). `Main._anchor_world` resolves the frame (a frame the system cannot place falls back to the station's rail
  with a warning); `FarPropHost.place_station` builds and dresses the stand-in; the gate stands on its rail 50 km ahead on the
  station's orbit, facing the station (`JumpgateHost.place`). Encounters take planned velocities against the player's reference.
- Console: `system` gains `epoch_h`, `time_h` and `anchor`; `scaled epoch <hours>` offsets the World's system time for captures;
  `frame [status|orbit <km> [body] [position]|drop <km> [body] [position]|rail <place>|off]` (orbit, drop and rail carry the
  player; M7-T14, T66; the position and the atmosphere floor M7-T68).

### §19.7 The rebase's cost (L4, AC2; T06, T21)

- **A shift is not a new version** (T06): `StaticRows.shift` moves a world's rows in one native call (`ScsStaticRows.shift`) and
  bumps `moves`, not `version`; the cached `Solid` shifts in place; the resolvers' kept grids take the new places by a native
  `keep`; `ScsSimCore.move_statics` updates the core's copy. Parked pool ships are skipped (`WorldFrame.PARKED_META`).
- **Live rocks** (T21): each rock keeps its RID body, but only rocks a rigid hull could reach soon are live; the rest have layer
  and mask 0 and are never moved. `ScsRockStream` looks the core's rigid rows up in a dense grid of the rocks in their owner's frame
  every tick (before `sync_out`); a rock within 0.25 s of motion plus 20 m comes to life, and is demoted once no hull has been within
  that reach plus 10 % for 30 ticks. Bodies stay in Jolt (never made again), which keeps Jolt's contact order and the recordings'
  bits. Bolts, rams and the scan read the rows, never the bodies.
- **`ShiftableRegistry`** keeps the shiftables in play from `node_added` and `node_removed`; `set_out` parks a node out of it
  (the pool's and the tier's parked ships, idle debris chunks and effect emitters). A rebase walks about 450 nodes instead of 1 130.
- **Numbers**, `bench battle 1000 20 warmup=3 seed=1` (headless, pinned 0-11): the rebase tick's median extra over the tick median
  2.25 ms (before L4) -> 1.77 (T06) -> about 1.2 (T21); the off-anchor tick's extra 1.21 -> 0.64 -> 0.28 ms. **AC2 is restated
  (maintainer, 2026-11-12)**: the original bar (worst rebase tick within 10 % of the median) sits inside the tick's own spread (p90
  is +14 %), so AC2 asks for the cascade's removal and the median extra measured before and after. Left: the resolvers' kept rock
  grids are rebuilt on every rebase and off-anchor tick (about 45 us each).

### §19.8 Scaled space, the planet and the sun (D68, T10 to T12; the planet's maps are §9.4)

- **Depth.** One pass: `assets/shaders/scaled_body.gdshader` gives every pixel of a body one reversed depth from a slab just in
  front of the far plane (2e-9 to 1e-8, the nearer body the larger): behind everything nearer than about 49.5 km and in front of the
  star points (1e-9) and the sky. Measured on the RX 6950 XT: the pinned depth is inside the noise of no layer at all (1 200x675
  0.31 to 0.75 ms against 0.31 to 0.66); a SubViewport cost +36 MB (+221 MB at 3200x1800) and bypassed anti-aliasing and motion
  vectors. It relies on a 32-bit float depth buffer.
- **Placement** (`ScaledPlacement.place`, pure): from two 64-bit places against the anchor gives the direction, the true distance,
  the angular radius, and the stand-in's offset and radius (distance and radius shrunk by one factor: 1:1000 while that fits, else
  onto a 20 km shell), so the angle and the limb's perspective are exact and everything stays inside the 50 km far plane. No
  position beyond the local space reaches the GPU as a world coordinate. `ScaledSpace` makes one sphere per body of **the World the
  current camera is in** (`WorldFrame.of(camera)`), re-placed every frame from the ephemeris at `system_time()` and the camera's
  drawn pose; a rail anchor sees a body through `relative_state(body, place)`, a free-falling one through `anchor_state()` against
  its home body. A World with no star system draws nothing.
- **Light.** `SpaceEnvironment.follow_sun()` turns the `KeyStar` to the true star each frame (what `PostEffects` reads, so the lens
  flare follows) and multiplies its energy by `ScaledSpace.key_light()`, the smallest lit part over the planets (`EclipseMath`, the
  overlap of the two discs). The planet's shadow is a key-light factor, not a shadow map. `hold_key_star(true)` gives the light to
  a look sheet. The flare fades with `ScaledSpace.flare_strength()` (`SunLook.flare_factor`: from 0.02 of the disc showing to all).
  `PostEffects` aims the flare after the cameras have moved and the key star has turned, from the camera's turn alone
  (`LensFlareAim.sun_uv`), so its core sits on the disc however far from the origin the camera is (M7-T72).
  One patch to the vendored flare's shader source (`SceneLensFlareEffect.SHADER_PATCHES`) reads a depth of 2e-8 or less as open sky,
  so the star's own disc does not hide the flare.
- **The planet** (`scaled_planet.gdshader`, `PlanetLook`): the surface on a 64x32 sphere pushed out to enclose the true one, each
  pixel finding its own point on the true sphere (a round limb at any distance), maps sampled with seam-safe gradients; relief lit
  only where the sun is up, a hard terminator, the night side 0.004 of the albedo with no lights; full sun is 1.5 against the Filmic
  tonemap. `scaled_atmosphere.gdshader` is a shell to the atmosphere's top, added over it (16 samples of sunlit air per view ray):
  a faint warm rim and glow on the lit limb, none on the night limb. No tilt or spin (the data has none). A body without built maps
  keeps the plain stand-in, with a warning. Cost with the planet filling the view: +0.08 ms from the rail and +0.24 ms looking
  down from 1 000 km at 1200x675.
- **The sun** (`scaled_star.gdshader`, `SunLook`): a sphere ten times the disc, each pixel working out its distance from the centre
  in disc radii, so the disc is the true size, with limb darkening (0.7) and a corona out to 9.5 radii; the colour from the star's
  temperature (`StarColor`: 5 084 K, orange-white); disc brightness 2.4. 0.025 ms with the star filling the view. Brightness,
  corona and haze strengths are look choices (H).
- Console: `scaled [status|epoch <hours>|show|hide]` and provider `scaled`; `scripts/planet_sheet.sh` makes the look sheets.

### §19.9 Far representations (D70, T15; changes §14.4)

`FarPropMath` (pure) and `FarProp` (the node) give a big prop three draw paths:

1. **near**: the prop's own mesh, out to `pull_m` = the far plane less 1.02 bounding radii and 500 m (48.1 km for the gate, bounding
   radius 1 408 m; 45.4 km for the station's stand-in, 4 028 m);
2. **shrunk**: the same nodes under one `Look` node, drawn shrunk toward the eye by `pull / distance`, so they cover exactly the same
   angle in the same direction with the same materials and levels (a continuous hand-off, so no hysteresis); the meshes take
   `lod_bias` 100. The cost: something truly in front of the prop but between the pull distance and 50 km is drawn behind it;
3. **dot**: once the bounding radius is under `DOT_PX` = 4 px a far dot (`far_prop_dot.gdshader`: M4's rule, the angular size with
   a 1 px floor and the square dimming under it) takes over with M4's hysteresis (back a tenth inside) and a 0.35 s cross-fade. Its
   area comes from a silhouette table the generators write (`tools/procgen/core/silhouette.py`, manifest `far`: the outline's area
   along 227 directions, blended by Shepard's rule; 3 % mean error), because a gate seen end on covers a sixteenth of its side
   view. Its light follows the mesh's (mean albedo times ambient, the hull's own glow, the key star's energy times `hull_phase`),
   and is 0 in the planet's shadow. The hand-off is at about 248 km for the gate and 709 km for the station at 1 080 lines.

The **planet** keeps the scaled layer at every distance and hands over to the same dot once its disc is under 4 px (about 841 000 km
at 1 080 lines; `ScaledSpace.dot_of`, `is_dotted`). Per the maintainer (2026-11-12): the station's stand-in keeps a **1 000 km**
range (`FarPropHost.STATION_RANGE_M`; it has no `Targetable`) and a far dot keeps M4's honest dimming (the gate at 1 000 km is a faint
point; the HUD and radar find it). `FarPropHost.dress_station` is called where the stand-in is placed for good. Nothing here is
`top_level`: a rebase or a drift moves the look and the dot with the prop. Drawn size across each hand-off is within 0.5 % of what
the distance alone explains (`test_far_prop_math.gd`). Console `far [status|station|view <gate|station> <km>|off]`, provider `far`.
At 1 000 km (GPU): the gate 23 draw calls, 145 fps (the display's cap), 379 MB; the station 26 to 30 draw calls, 410 MB.

### §19.10 The jumpgate and the vortex (D69, Q12, T13, T14, T19)

- **The gate** (`tools/procgen/assets/jumpgate.py`, generator v5; shape and colours in `docs/design-references.md`, "Jumpgate
  (M6)"): four arms **parallel to the vortex's axis**, round it like the corner rails of a square tube, 1 200 m long, the top and
  bottom arms 800 m from the axis and the side arms 1 240 m (an elliptical mouth, `mouth_aspect` 1.55), 2 562 m wide, 44 collision
  boxes on the rock layer, no hull (bolts pass through), 40 lamps, four tip emitters, 2 048 px maps. The manifest and
  `hardpoints.json` carry the `vortex` marker: the mouth's semi-axes (`mouth_semi_axes` draws them within 1 m of the arms: 1 198 m by
  753.9 m), depth 1 200 m, the arrival and departure points and the colours. `Jumpgate` (`src/props/jumpgate.gd`) is a `Targetable`
  (`PROP`) broadcasting to 1 000 km (`BROADCAST_RANGE_M` 1.0e6, so the radar, targeting and the AI see it at that range).
- **The vortex** (`JumpVortex`, `jump_vortex.tscn`, `jump_vortex.gdshader`) is its own logic and scene, sized and placed by whoever
  opens it: `JumpVortex.create(colours, standalone)`, then `open_at(transform, VortexFit, direction, hold_s, lead_s)` (origin at the
  mouth's centre, -Z the way out). `VortexFit` holds the mouth's semi-axes and depth: `for_gate` from the marker, `for_ship` for an
  open point (mouth radius 4 bounding radii, never under 60 m, depth 1.6 radii, one ship radius behind the ship, facing its
  heading; widened to hold a group). The funnel's triangles run from the base out to the rim, the base drawn first with the walls
  (72 % opaque) blending over it, so the walls hide the dark circle on the base from oblique views; from the side or behind the base
  glows white. Meshes and shaders only (D22).
- **Timing** (`VortexTiming`, pure, a function of the age in sim seconds): an optional lead-in belonging to the opener, then the
  phases `activate`, `flash` (1.4 s), `grow` (1.2 s, the funnel unfolds from the centre point to the rim), `open` (4 s by default,
  `extend` while a ship is on its way, `close_now`), `closing` (1 s, folding back to the point), `end_flash` (1 s, a white flash like
  the opening one, in both directions and at every point) and `closed`. Nothing passes from `closing` on (`is_open` false, `open_in_s`
  INF); a departing ship counts as through at half grown. A gate's lead-in is `GateActivation` (2 s: the 40 lamps flash from the
  front ends to the back ends along all four arms in 1.2 s, then the back ends throb twice into the flash).
- **Data, and the two ways to open (M7-T23, the maintainer's GIF; `docs/design-references.md`, "The GIF's sequence").** Every
  timing, colour and look value is in `data/jump/vortex_look.json` (`VortexLook`; sections `timing`, `gate`, `point`, `colours`,
  `look`, whose keys are the funnel shader's uniforms). `VortexTiming`'s and `GateActivation`'s seconds are static values read
  from it, so nothing may use them in a `const`. A **gate's** vortex bursts at once (peak 0.15 into the flash) into a round flash
  3.2 mouth radii across, **with no white-out** (the maintainer; the glow shader's `bloom`, a flat white disc over the quad, stays
  for data but is 0), and falls fast to a pink-red spark (`gate.flash_colour`, also the arm ends' glows; the ship's ring flash and the player's screen
  fade keep `flash_colour`). It opens as a disc with a small eye. **Every flash is round, with a lens flare, no star rays**
  (the maintainer): the glow shader draws a core, a soft halo and a thin lens ring (`flash_halo`, `flash_ring`; `rays` is 0
  for the centre flashes, the gate's lamps and arm ends and the ships' ring flashes), and the brightest centre flash in view
  drives a lens flare. The add-on's effect takes one light, so `PostEffects` adds a **second pass of the same effect**
  (`SceneLensFlareEffect`, a copy of the star's with its settings, appended to the Compositor the first time a flash needs it
  and disabled whenever none does) and feeds it from `FlashFlare`: each vortex offers its flash every frame with a weight
  (`flare_level` x the flash's level x its size on screen, nothing under `flare.from_px` 40 px of mouth radius, whole from 160),
  and the brightest offer gets the flare in its own colour. One pass at most however many points flash; a battle's far points
  offer nothing. The pass reads depth at the flash as the star's does, so a hull in front hides the flare. A **ship's own point** (`JumpVortex.own_point`, every
  stand-alone vortex) starts as a blue-purple star that swells to its flare late in the flash (0.7; `timing.spark`), with **no
  pause** (`point.lead_s` 0, the maintainer; a value would hold the star that long as the point's lead-in, phase `activate`).
  Its funnel springs out as a blue ring a third of the mouth across (`ring_start`), wide and shallow (`eye_share`, `shallow`),
  and grows and deepens to the full funnel and the settled eye once open. While a funnel unfolds its look is laid out over what
  has unfolded, so a small disc or ring is as blue as the open funnel. A point is open 2.6 s after it is asked for
  (`VortexTiming.point_forming_s()`; 2.5 s before), a gate 4.6 s (3.5 s). The funnel's pale layer is **feathers**: short
  tongues along the spiral in two sizes, in the patch layer's place in `VortexLod`, so the detail levels and their cost are M6's.
  The amber hyperspace side of the GIF is recorded for M11, not built.
- **Swirl** (`VortexSwirl`): seen from in front, an **arrival** turns counter-clockwise and its patches travel out; a **departure**
  turns clockwise and travels in, along one spiral (checked frame by frame). Colours: arrival blue, dark sky blue; departure
  orange/yellow. The rim fades over a soft wisped edge measured against `references/jumpgate/jumpgate.png`.
- **Open points** (`JumpPointPool`, replacing `JumpArrival` and `JumpArrivalPool`, which are gone): `open_for(at, forward,
  ship_radius, ..., opener)` sizes a point for the ship (only a jump-capable opener, §19.16); a group arriving within 600 m (`SHARE_M`) in the first second (`SHARE_S`) shares
  one point; the pool (`DEFAULT_COUNT` 4 until M6-T20) takes back its oldest point when none is free. The ship is placed as before
  (the pool opens after the ship is acquired), so missions and encounters keep their outcomes. Missions use `arrival: "jump"` (an
  open point) or `arrival: "gate"` (through the gate) and `m.depart(name)`; an encounter pool's `gate` table sends a share of arrivals
  or departures through the gate while the player is within 25 km (free flight has one).
- **The player's jump** (`GateJumpPrompt`, `GateJump`, `GateAutopilot`, `JumpgateHost`): within 10 km with the gate targeted the HUD
  shows `HOLD X / SHIFT / MOUSE 4: JUMP` within 2 km (a 2 s hold since M7-T27, §20.5; a tap is auto-track); the controls lock, the autopilot lines up 1 440 m out (around the arms
  if behind) and runs in at 250 m/s under a `CinematicShot`, a flash, a fade and 2 s of black, then the ship comes **back out through
  the blue vortex** at 200 m/s and control returns after 3 s or 500 m. In M6 the trip is a round trip; hyperspace (M11) replaces it.
  The run-in (and with it the vortex and the shot) starts only once the ship is at the departure point and no longer flying away
  from the gate: a ship just back from a jump crosses that point outbound and turns round first (M7-T28). The gate takes the
  request only from within 2 km (`GateJumpRequest`, `data/jump/gate_request.json`; `JumpgateHost.jump_refusal` and
  `can_request_jump` are the one rule for the hold of X and the console, and the refusal reads `out of range`). The autopilot
  leaves the ship's roll alone unless the ship is too wide for the mouth (`GateAutopilot.roll_up`), and the debug readout's
  target square is not drawn during a cinematic.
- **At speed (M8-T18, D84).** The request range grows with the closing speed: `GateJumpRequest.range_m(closing, decel)` is the
  base 2 km plus the 2 s hold flown at that speed plus the autopilot's slowdown to its 250 m/s run-in (planned at
  `StoppingDistance.PLAN_MARGIN`), capped at 10 km (`data/jump/gate_request.json`); `JumpgateHost.request_range_m` feeds it the
  ship's speed toward the gate against the anchor's velocity and its mains, and the gate's `TargetInteraction.reach` is that live
  range. `GateAutopilot` takes the ship as it comes: the line-up brakes from any speed (up to `APPROACH_MPS`, 1.5 km/s, on the way
  back from an overshoot), and a ship already lined up with the mouth (`lined_up`: in front of the departure point, within 150 m of
  the axis, heading in within 15 degrees) arrives at the point at the run-in's speed instead of 80 m/s. The run-in starts only below
  300 m/s (`GateJump.RUN_IN_ENTRY_MAX_MPS`): a faster ship passes the point, turns and comes back round the arms as M7-T28's does,
  and the line-up's limit grows with the speed at the request (`GateJump.line_up_timeout_for`). The departure shot's keys come from
  the predicted arrival at the mouth (`GateAutopilot.predicted_arrival_s` flies the run-in's pacing from the ship's speed, no sooner
  than the vortex opens; `departure_shot_keys` closes in 2 s before it); `gate.run_in_eta_s` shows it, `gate.shot_eta_s` the
  prediction the takes are cut from once they start on the final run (Q135).
- **Camera takes and the jump's beats (M8-T29, maintainer and a show-likeness review, 2026-11-19).** The jump is cut into short
  takes from pools in `data/jump/gate_shots.json` (`GateShotPool`, pure; `GateShotDirector`, the glue `JumpgateHost` drives):
  approach takes from the run-in's straight final run (Q135, `GateAutopilot.on_final_run`: within 150 m of the axis, heading in,
  the nose within 30 degrees of it and turning slower than 0.1 rad/s, since the run-in flies its nose on the burn; a run that never
  straightens gets its takes 3.5 s out; before it, through the turn and the line-up, the pilot's free look, M10-T110, which the
  first take must cut away from to a new angle, Q136; A there skips through the gate, `JumpgateHost.skip`) until 3.5 s
  before the predicted arrival at the mouth (T18), mouth takes to the ring (a take tagged `entry` holds
  the entry, one tagged `before` never runs past it), then on the way back `arrival_open` takes (one tagged `after` waits 1.5 s for
  the blue vortex) and `arrival_out` takes from the moment the ship comes out of the ring until control returns. Each take is
  picked at random per jump (seeded, the session's sim time in the seed), never the same twice in a row, never the last jump's
  opening, and only if its camera stays clear of the gate, the station and the planet along the predicted path and can see the ship
  (physics queries once per stage). Every take lasts 1 s or more and under 3 s, or under 5 s when marked `"feature": true` (the
  guard test over all shot data checks the data; the director shares a stage out in even takes and lets the last one run on to its
  limit when the stage ends late). The beats are data (`data/jump/player_jump.json`, `GateJump`): the ship is swallowed from the mouth
  to the ring in 1.2 s (`VortexTransits` carries it at the speed that takes), the ring's flash shows 0.3 s, a hard cut to 0.75 s of
  black (M28's hyperspace goes there), a hard cut to the arrival side, where the departure vortex is ended so the arrival opens at
  once on the pylons' glow, and the ship bursts out of the ring in 1.0 s with the core glowing white-blue behind it, its running
  lights on and its mains glowing (`ThrusterVisuals.main_glow_floor`). No fades. During the shots the player's ship carries the
  shared `CinematicKeyLight` (`src/camera/cinematic_key_light.gd`, `data/camera/key_light.json`: a key from the sun's side and a rim
  from behind; `attach(ship, to_sun)`, `update(to_sun)`, `detach()`), which other shot sequencers reuse. `stop_shots()` ends every
  take in one call. Console `gate shots <approach>,<mouth>|arrive:<id>|auto` pins the opening takes for captures; provider `gate.shots`
  lists the last jump's takes.
- **Aborting an autopilot (M8-T32, maintainer 2026-11-19).** One rule for every autopilot, `AutopilotAbort` (Main's child): while
  the gate jump lines up and runs in (`JumpgateHost.abort_offered`, until the ship is in the vortex's funnel) or docking approaches
  and flies the lane (`DockingDirector.abort_offered`, until the inner doors), X's hold runs the abort at
  `data/controls/autopilot_abort.json`'s 1 s instead of the interaction's 2 s; its prompt (`HOLD X / SHIFT / MOUSE 4: ABORT`, the
  live bindings) and bar sit on their own layer over the cinematic (`SkipPrompt`). The abort cancels the jump or the visit where
  the ship is, at its velocity; the shots stop through the director's own `stop_shots()`. While the controls are held a tap of X
  toggles nothing (`InputAdapter.taps_blocked`). Console `autopilot [status|abort]`, provider `autopilot`.
- **Jump points kill (M8-T17, maintainer 2026-11-19).** When a vortex forms (its flash, after the opener's lead-in), every ship in
  the space it forms in is destroyed; when its funnel folds away, every ship still in it is. The space is the funnel from the
  mouth's plane to its base, as wide as the funnel at each depth, a hull counting from its edge (`VortexHazard.inside`). It holds
  at the gate and at every point a ship opens (`JumpVortex.advance` sweeps once as it forms and once as it closes), for the player
  too; spared are the point's opener and the ships it carries (`VortexTransits.is_passing`). Kills go through `Damageable.kill`
  with `HitInfo.CAUSE_VORTEX`, credited to no one. The HUD's acknowledgement line warns a pilot sitting where a vortex is about to
  form (`VortexHazard.warning`). Ships waiting in the low-attention tier have no body in the world and are not reached. Console
  `gate trap [raider|player]`; `gate.vortex_kills`.
  Fix (2026-11-20): each opening keeps the ships it brings through or takes away (`JumpVortex.spare`/`spares`): every arrival,
  seen or placed unseen, even one lingering in its mouth; fighters docked on the carrier that opened it; ships the gate opened its
  departure for. Its sweeps spare them.
- **AI keep-out (M8-T17, maintainer 2026-11-20).** From a vortex's announcement until it folds, every AI pilot but its spared ships
  treats a capsule round its axis (mouth to base, the mouth's larger semi-axis plus 300 m) as no-go: inside it leaves at once, coming
  in too fast it stops short, a wish through it is turned round it. Per think in the native brains (`keep_out.rs`, after the
  avoidance filter in `Brain::think`), the volumes in universe positions so a rebase never moves them; `VortexKeepOuts` sends them
  (`ScsBrains.set_keep_outs`) only when a vortex opens, folds, spares a ship or drifts. Provider `keep_out`.
- **The player's wing at a jump (M8-T17, maintainer 2026-11-20; `GateWingJump`).** Under FORM ON ME or FORM UP, HOLD FIRE the
  wingmen are spared by the departure vortex, sent in by the gate once the player is in the funnel, taken away in the black (a
  straggler within 4 km too) and burst out of the arrival beside the player. Under any other order the wing breaks off
  (`Wing.leader_away`, as while docking), keeps clear like every AI pilot and rejoins when the jump ends. Other flights only keep clear.
  Maintainer, 2026-11-20: the departure vortex is held open for them. Followers within `follow_range_m` (3 km, data/jump/
  player_jump.json) of the mouth as the run-in starts are handed to the gate, paced to cross the mouth `follow_trail_s` (3 s)
  after the player and `follow_spacing_s` (1.5 s) apart; the others are let go (`JumpVortex.unspare`). At the ring flash's peak
  `GateJump` cuts to `HOLD` (no black; never past `follow_hold_max_s`, 20 s): `hold` takes from data/jump/gate_shots.json watch
  the follower nearest the mouth (actor `wingman`), chosen by the moment (`exterior` outside the gate first, `follow_in` 40 m
  behind the last as it enters, the close takes only on a ship still closing), until the last is through; the vortex folds behind it and its closing sweep comes
  before the arrival opens; then the black and the arrival as before (about 4.5 s of hold for two wingmen in formation).
  The wingmen a hold take watches carry the cinematic key light (its `wing` section, from the camera's side) and their mains
  glow (`HOLD_ENGINE_GLOW`).
  Maintainer's play-test, 2026-11-20 (jumps back to back): followers are flown in on their own lanes across the mouth (70 m
  apart, handed out in the order they lie across the axis, each at its own height) and do not collide with each other while
  the gate flies them (two met on the axis, and a lost follower called the hold off); a follower at or inside the mouth when a
  hold is called off goes through with the player instead of being left in the arrival's way.
- **Every AI pilot clears an opening jump point (M8-T17, maintainer 2026-11-20).** The keep-out is in force from `open()`; an
  opening does not form while an AI pilot it does not spare is still in its funnel (`VortexHazard.strays`): its lead-in waits
  (`VortexTiming.delay`) up to `clear_wait_s` (6 s, data/jump/vortex_look.json), gates and ship-opened points alike; a ship
  inside leaves at 150 m/s, out of the mouth when it is near it (`keep_out.rs`). Pilotless ships, ships in a passage and the
  player are not waited for.
- **The gate's arbitration and a committed jump (M8-T17, maintainer 2026-11-20).** Arrival wins: while an arrival is asked for
  or running (`Jumpgate.arrival_first`) the gate flies no departing ship in, lets go of any it was flying (its own pilot and the
  keep-out keep it clear of the mouth and the way out) and flies it in again once the arrival is through. A ship the gate
  flies in, and the player from its jump's start to its end, does not collide with the gate's own arms (a jump asked at speed
  from the side flew the player into the far arm). A follower that cannot stop short of the mouth when its hold is called off
  goes through with the player. On respawn the player's wing drops any jump state and flies back to its slots round the player
  (`WingDirector.regroup`: no teleport).
- **A long rejoin (M8-T17, maintainer 2026-11-20).** A ship in formation (the player's wing or a flight) farther than
  `catch_up_beyond_m` (5 km) from its slot closes at up to `catch_up_mps` (1 000 m/s, never past its ShipSpec), braking on a
  curve back to formation's own far closure (cruise plus 100 m/s) at 1.5 km, on three quarters of its stronger engines, so it
  does not overshoot (data/wings/flights.json; `catch_up_cap` in the native formation, `AiContext.catch_up_m`, `catch_up_mps`
  set by `WingDirector` for every slot). From the gate to the home spawn, 54 km, a Starfury (30 m/s^2) takes about 100 s;
  accelerating to 1 000 m/s and braking back already take some 60 s of that. A
  follower dying or the order changing calls the hold off at once and the vortex folds. Gate only: the player opens no point of
  its own.
- Console `gate [status|open|close|jump|cancel|target|approach|view]` (`gate open <dir> <hold_s>`; `gate view reference` is the
  acceptance pose of the still), `vortex [status|open|close|view]`; providers `gate`, `vortex`.
- GPU (RX 6950 XT, headless gamescope): the vortex costs about 0.23 ms and one draw call, even filling the screen from inside; the
  cost is fill (about 0.1 ms per covered megapixel). An open point at 300 m: 0.70 ms open, 15 draw calls. Frame rate in a visible
  window is (H).

### §19.11 Seams for M9 and M11 (D71)

- The ephemeris is seekable and the integrator takes any step, so M9's on-rails warp calls the same `kick` and `drift`. M9 changes
  the anchor when the player travels: a hand-over that converts or drops the places held against the old one.
- One `WorldFrame` per space, each with its own anchor, sample and rest velocity; M11's hyperspace adds a second one. Statics that
  still assume one frame (found by T01; M6 adds none and fixes none): `SimCore._current`, `StaticRows`, `ContactScan._shared`, the
  directors' `_current`, the `_live` lists, the console's `world` provider. M11 fixes them.
- The station is a stand-in (M4's look-only `StationStandin`, no collision, no `Targetable`) on a rail; M7 replaces it.

### §19.12 Console and settings

Commands: `frame`, `boost`, `ride`, `reference`, `scaled`, `far`, `gate`, `vortex` (listed in `info.md`). Providers: `system`, `world`
(anchor, `origin_velocity`, `riding`, `boosts`, `planet_impacts`), `reference`, `scaled`, `far`, `gate`, `vortex`, `core`
(`gravity_rows`, `gravity_us`). New settings: `hud_altitude_radii` (1.0) and `reference_place_range_km` (1 000). The automatic
velocity rebase is `World.auto_boost_speed_mps`, an export of `main.tscn`, not a setting.

### §19.13 Tests and measurements

- **Tiers (T17, T18).** `scripts/run_tests.sh` has `--quick`, `--standard`, `--balance`, `--full` (§12). A test names its tier: quick
  for pure or fast files (under about 5 s, no `SlowTests` gate; listed in `tests/quick_suite.txt`), standard for scene-booting fights,
  whole-asset builds and anything slow-gated, GPU files (`*_gpu.gd`) standard and Pending headless (green on the RX 6950 XT). T18
  removed 9 files and 27 GUT tests the review confirmed as duplicates; the parity recordings, the damping guard and the
  engine-free guards were kept.
- **Frame and gravity:** Rust `frame::tests`, `gravity`, `ephemeris` (138 Rust tests at T21); GUT `test_free_fall` (the whole low
  orbit through the binding), `test_velocity_rebase` (27 movers through a boost: universe positions unchanged, velocities within
  6e-5 m/s), `test_gravity_movers`, `test_gravity_orbit` (standard: a whole orbit in the tier and in Jolt, a curved bolt),
  `test_flight_reference`, `test_low_orbit_flight`, `RebaseFight` with `boost_every_s`
  (`test_rebase_in_play`: 168 boosts and 201 position rebases in a 90 s fight, no jump over 41 878 tick checks).
- **Scenarios, scaled space, props:** `test_scenario_frame`, `test_scenario_anchor`, `test_true_scale_start`, `test_scaled_placement`,
  `test_eclipse_math`, `test_scaled_space`, `test_planet_look`, `test_sun_look`, `test_far_prop_math`, `test_far_props`,
  `test_vortex_timing`, `test_vortex_fit`, `test_vortex_swirl`, `test_gate_activation`, `test_gate_jump`, `test_jumpgate_broadcast`,
  `test_jumpgate_in_play` (standard), Python `test_planet`, `test_jumpgate` (standard), their helpers (quick) and `test_silhouette`.
- **Cost (AC10),** `bench battle 1000` (pinned 0-11, idle): tick median 5.74 and 5.67 ms before gravity, 5.73 and 5.70 after (within
  1 %, 5 % allowed); gravity reaches about 270 ships, 680 tier rows and 1 100 bolts a tick for about 35 us. `test_ai_think_time`
  passes (AiPilot median 185 us for 13 ships). The velocity rebase adds nothing while riding (one boost: 0.45 to 0.64 ms).
- **Full tier (T16), `scripts/run_tests.sh --full`, at `b75e0785` (2026-11-13):** passed in 4 886 s. Python 925 tests OK (2
  skipped), 679 s. Rust kernels 138 passed, 0 failed. GUT with `GUT_SLOW` and the balance tests: 344 scripts, 3 705 tests, 3 680
  passing, 25 risky or pending, 170 142 asserts, 4 040 s. The pending ones are the GPU files ("needs the real renderer, no
  RenderingDevice headless") and two balance fights under the maintainer's review (AC12: 5 of 5 seeds did not finish in 360 s, and
  waves [1] cleared in 900 s with no wingman left). Every console smoke passed; CI is green for that commit.
- **GPU check and acceptance.** GPU numbers so far are in the tasks' notes (T10 to T12, T15, T19, T20, T22; §19.14 has T20's: a
  hundred points cost 0.1 to 0.3 ms of GPU time). The agents' runs were headless gamescope with a 60 fps cap, so the frame rate in a
  visible window on the maintainer's desktop is an (H) item, with the rest of the checklist in `docs/playtest.md`.

### §19.14 Vortex detail by distance and mass arrivals (M6-T20)

- **Detail by distance** (`VortexLod`, `src/props/vortex_lod.gd`, pure). Six layers drop out as the mouth's projected radius in
  pixels falls, finest first, each fading over a band whose top is 1.5 times its bottom (no pop): finest hairs 240 to 160 px, fine
  hairs 120 to 80, broad hairs 54 to 36, patches and rim wisps 24 to 16, fine cloud octave 12 to 8, coarse cloud 6 to 4. That gives
  seven levels (0 everything, 6 the soft disc of the base colour with its band, rim fade and dark throat). A fading layer blends
  toward its mean so the tone does not shift, and a layer at weight 0 is not computed. Under 10 px the funnel uses a 24 x 10 mesh
  instead of 96 x 40 (back above 14 px). The centre flashes are not layers and keep their timing at every level.
- **Per instance.** Vortexes of one set of colours share one funnel material per direction and one flash material; growth, the
  base's view, swirl time and layer weights are instance uniforms (`vortex_state`, `vortex_lod_a`, `vortex_lod_b`). A closed vortex
  does not process. A pool lights its 3 nearest open points (`VortexLod.lit`) and starts at most 4 arrival sounds a second.
- **`JumpPointPool`.** Up to 100 points (`MAX_POINTS`), driven by one `_process`; opening fills the point's fit and timing in place
  (`VortexTiming.reset`); a free point comes from a cursor, else the oldest is taken back. Opening and drawing 100 points makes no
  node or object but a few sound playbacks. `open_for(..., share = false)` and `join` let a caller that grouped its ships open one
  point per group.
- **Battle arrivals** (`BattleArrivals`, pure, and `BenchRunner`). In `bench battle` and `bench typical` every ship comes out of a
  jump point. Ships of one side and one fight within 600 m share the group's first point; a capital opens its own, sized by cross-section.
  Waves bring whole fights (the player's first), 100 points a wave, each later wave a point's life plus 1.5 s (10 s) after the last,
  the points spread over 1 s. `battle 1000`: 353 points in 4 waves (100, 100, 100, 53; the last at 31 s), never more than 100 open.
  The warm-up stretches until the last wave is in (32 s). A battle of one wave places every ship at the start as before
  (`test_weapon_rows_battle` unchanged). `arrive=placed` places every ship at the start. The report gains `arrivals`, `engine_ticks`
  and `render`.
- **Measured.** GPU (RX 6950 XT, 1920x1080, `battle 1000`, headless gamescope, 60 fps cap so GPU time is the measure): chase view
  0.98 ms median with 100 points forming against 0.86 placed, 1.11 against 0.82 with 100 open; overview 0.82 against 0.69 and 0.93
  against 0.72; about one draw call per point in view; renderer VRAM 461 to 462 MB in all runs. Tick (headless): arriving median
  5.10 and 6.31 ms at battle 500 and 1 000, p99 6.87 and 8.48 (placed 4.61 and 5.74; 6.17 and 7.72). While the waves come in the
  engine tick p99 is 14.8 ms against 10.2 placed, and one tick's arrivals cost up to 4.8 ms.
- **Console.** `vortex lod <auto|0-6>` forces one level on every vortex, `vortex view [mouth radii]` holds the camera on a point;
  provider `vortex` gains `lod`, `radius_px`, `forced_lod`, `lit`.

### §19.15 Ships fly the vortex funnel (M6-T22)

- **The passage** (`VortexTransits`, one per World; rules in the pure `VortexTransit`, scaling in `TransitScale`, the record in
  `VortexPassage`). It serves any ship through any open point or gate, whoever opened it: `begin_arrival(body, vortex, exit_position,
  exit_velocity)` and `begin_departure(body, vortex, on_through)`. An arriving ship waits on the funnel's base through the opening
  flash, comes out of the black ring in its own white flash, shrunk, and flies out to its place in the mouth, growing to exactly 1.0
  there with the velocity its spawn asked for. A departing ship flies on down the axis, shrinking, and flashes and vanishes when its
  nose touches the base. The vortex is held open for each passage; a gate closes after its last ship is through.
- **Scale law** (`VortexTransit.scale_at`). The ship keeps its share of the funnel's width as it narrows, at most `MARGIN` (0.8) of it
  and never above 1; every ship reaches the ring's share of the mouth (0.24) at the base, and one too big for that shrinks further.
  The size used is the radius across the line of flight. In a ship-made point the funnel keeps T19's depth and the passage takes
  `MIN_TRANSIT_S` (2.5 s) to `MAX_TRANSIT_S` (6 s) instead, the ship's own speed held between them.
- **Normal, scaled, in transit** (`TransitScale`). The body is never scaled; its children and Jolt shapes are, and so are the hit
  volumes (`Damageable.set_hull_scale`), so the ship stays targetable and collides at its scaled size. Mass, inertia and zero damping
  are kept. Ships in one funnel do not collide with each other. Rebuilds are throttled (6 a tick, exactly 1 at the end).
- **Pilots and flashes.** An AI pilot is held for the passage (`AiPilotDriver.in_passage`) and decides afresh afterward. Ring flashes
  are one pooled multimesh of up to 256 (`transit_flash.gdshader`), a rendering-server instance placed in global coordinates every
  tick so the rebase guard holds. An arrival under 2 px on screen comes out in place with the flash (`VortexTransit.worth_flying`),
  which keeps a far battle wave as cheap as T20's.
- **The player's jump** (`JumpgateHost`, `GateJump`) is always an outside shot, whatever view was active: it follows the ship down
  the funnel to the ring's flash, fades to black, and on arrival watches the ship come out and grow, then hands the controls back.
- **Every path:** missions, encounters, the battle's waves, the gate's departures and the player's jump. Console `transit`, provider
  `transit` (`info.md`). Costs: `battle 1000` window tick median 5.94 ms, p99 7.81 against T20's 6.31 and 8.48.

### §19.16 Who may open a jump point (M6-T23)

- **The rule** (`JumpCapability`, pure; the maintainer, 2026-11-13): only a jump-capable ship opens a point. `ShipSpec` has
  `can_open_jump_point` (false for every designed hull: the Starfuries, the raider, the nine civilian ships) and `jump_hold_range_m`
  (0: twice the ship's length); `CapitalStandin.CLASSES` gives every class `can_open_jump_point: true`. Any other ship arrives or
  leaves through a gate or through an open point a capable ship holds, of any side. `JumpPointPool.open_for` / `open_with` take the
  `opener` and refuse one that cannot (`refused`); a point with no opener is a debug tool's (`vortex open`, a fighter's
  `transit arrive point`) or a test's, held by nothing.
- **Holding** (`JumpPointPool._physics_process`, its held points only, a hundred at most): a point holds while its opener is within
  `hold_range_m` of the mouth (the opener's position, or its tier row's). Out of range, destroyed, disabled (a hulk) or gone, it
  collapses at once (`JumpVortex.collapse`, `VortexTiming.collapse_now`: no fold, the closing flash at its peak) and every ship in
  its funnel, arriving or departing, is destroyed (`VortexTransits.kill_in`, `HitInfo.CAUSE_VORTEX_COLLAPSE`, no shooter, no kill
  credit). An opener that touches the black ring of its own point holds it `OWN_DEPARTURE_HOLD_S` (3 s) more, then it collapses on
  whatever is still inside. Gates are exempt: their vortex closes by its timing and waits for its ships (T22).
- **Raids and missions, by data.** A mission spawn says `arrival: "jump"` with `via: "carrier"` or `via: "gate"` (`arrival: "gate"`
  is the same as `via: "gate"`; a `jump` with no `via` is only for a capable ship, else an error), and optionally
  `carrier: {"class", "then"}`. An encounter pools file has `via: {"raid": "carrier" | "gate"}` and `carrier`; its `gate` share still
  sends raids through the gate while the player is within 25 km of it. `CarrierJumps` (one per World, the carriers pooled at load,
  D22: 3 for a mission, 3 for the encounters) brings a capital stand-in (a cruiser by default) out of its own point where the raid
  comes in; fighters of one side arriving within 2 km in that second come out of the same point, each at 0.6 mouth radii round its
  axis. Once they are out the carrier waits 2 s, lets its arrival point close, opens a departure point 3 s of its 20 m/s ahead of
  its bow and leaves through it (or stays, `then: "stay"`), back to the pool at the ring. Its guns are silent; it can be shot. A
  departing AI ship with no gate (`MissionStage.depart`) routes to the nearest departure point a capable ship holds
  (`CarrierJumps.send_departure`).
- **The battle** (`BattleArrivals`, `BenchRunner`): units and waves as T20 (the same 353 units in 4 waves at `battle 1000`); each
  fighter group then rides the nearest capital point of its side in its wave within 6 km (its own fight's capitals) that has room
  (one group per capital) and comes in with that capital, at its point's mouth; any other group comes through the battle's own
  jumpgate (`BENCH GATE`, 14 km below the first fight, beyond the tier's reach from the player, facing up, made for the run and
  freed after), on a spiral across its mouth at its 200 m/s, 4 a tick (`Jumpgate.arrivals_per_tick`; 0, all at once, elsewhere).
  Only capitals open points: `battle 1000` 150 points (46 open at most), 138 groups (713 fighters) through capital points, 65
  groups (137 fighters) through the gate. A later wave's capitals open two to a tick, evenly over its second
  (`CAPITALS_PER_SLOT`), and once the battle runs their riders come out 8 a tick in the ticks between (`RIDERS_PER_TICK`), inside
  their point's opening flash. The warm-up waits `ARRIVAL_SETTLE_S` (14.5 s, the gate's lead-in included) past the last wave.
  Measured (after T23's follow-up): window tick median 4.55 and 5.76 ms at 500 and 1 000, p99 7.20 and 7.80; engine tick while
  the waves come in p99 14.4 to 15.1 ms (T22 14.9).
- **The drive's recharge** (M8-T08, D83; `JumpDrive`, pure). Opening a point empties its opener's jump drive, and the ship
  opens no other until its class's recharge has passed: `JumpPointPool.open_for` / `open_with` refuse it until then
  (`refused_charging`). The recharge per class is data (`data/capitals/capitals.json`, `CapitalData.jump_recharge_s`: cruiser
  60 s, destroyer 90 s, carrier and dreadnought 120 s, the raiders' strike carrier 240 s, the longest). A jumpgate is no pool's point and needs
  no drive: a ship leaves through it whatever its drive's state. A pooled carrier comes into a raid charged (the jump in is
  the one that empties it); one with no cradles (the cruiser stand-in) holds its course once its fighters are out, its
  arrival point let go to close by its timing, and opens its point out when the drive is ready.
- **Console.** `vortex collapse` (destroys the newest held point's opener), `transit carrier [-] [-] [none|follow]`; provider `vortex`
  gains `opener`, `hold_range_m`, `opener_distance_m`, `held`, `collapses`, `collapse_kills`, `last_collapse`; provider `carriers`.

### §19.17 Known gaps (carried to later milestones)

- Arrival-tick spike: while the battle's waves come in, the engine tick p99 is 14.4 to 15.1 ms against 10.2 placed. What is left
  is a capital joining play, about 7 ms in its tick whatever the number (the core's member rebuild when a hull enters the tree,
  the stand-ins' native capital set); pooling the later waves' capitals, or adding members to the core one by one, would flatten it.
- A stand-alone jump point beyond the 50 km far plane is not drawn; it has no far stand-in like the gate's.
- The gate is placed on its rail at the start and then holds still in the frame, while its true place turns round the station once
  an orbit (the chord between them moves about 4.5 m/s, 16 km an hour); M7 or a moving prop row carries it.
- The station's stand-in has no collision and no `Targetable`; M7 replaces it (done: M7-T06, §20.1).
- GDScript-only brains (`perceive()`, the few pilots not native-capable) read frame velocities; a turret marker on a moving capital
  keeps its row velocity; the rocks' broad phase in the hit sweep takes the bolt's own segment off the anchor.
- The resolvers' kept rock grids are rebuilt on every rebase and off-anchor tick; a ship spawned in a tick right beside a dormant
  rock meets it one Jolt step late (the row-based ram still lands).
- The planet has no tilt, spin or detail layer (the map is soft from 400 km straight down); the shells' and dots' motion vectors
  under TAA and FSR 2 are not checked.
- Doppler is out: voices stay in the local frame.

### §19.18 The raider strike carrier, early delivery (M12-T19, now M10-T19; merged into M8 by M8-T07)

The first real capital hull, built ahead of M10's framework (M10-T05, T07) and moved onto it when that lands. The asset is in
`docs/assets-capital.md`; this is the game side.

- **The body.** `CapitalStandin` gains the class `strike_carrier`: the same rigid body as the bench's capitals (zero damping,
  `DAMP_MODE_REPLACE`, the engines' force re-applied every tick, `Targetable` of kind capital, hull points only, today's capital
  explosion and far flash through `DestructionDirector.watch_capital`), but built from the generated hull. Its numbers are a
  `ShipSpec` (`assets/ships/raider_strike_carrier.tres`: mass, thrust, turn rate and torque, hull points, `can_open_jump_point`).
  `CompoundCollision` reads the manifest's `collision` section through M7's `CollisionPieces` (one format and one builder,
  `core/collision.py`, for the station and the carrier since M8-T07, §20.7): every shape becomes a `CollisionShape3D` on the one
  body, named by its piece (Jolt's compound), hulls as `ConvexPolygonShape3D`; the hit volumes are the section's `hit_volumes`,
  each hull's fitted box, because the hit sweeps and the ram resolver know boxes and capsules only. It has no weapons. A helm turns it:
  `heading` (World), a torque toward it limited by the spec, applied with the engines in `step_engines`.
- **Docking** (`CarrierDock`, a child of the carrier; `CarrierCradles` is the bookkeeping). A docked fighter is a pooled ship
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
  the anchor is beyond the usual two lengths). Fighters not docked by then are let go and left behind;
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
  and `raid_over` it calls everyone home first. Fleeing (`flee_move`, state `fleeing`): with its drive recharged (§19.16) it
  holds still for the fighters on their way (`wait`), then slows onto its bow and jumps through its own point (`jump`); with
  the drive still recharging it runs at `flee_mps` for the nearest jumpgate (`gate`: round the gate's side, onto its axis and
  through the mouth, `CarrierTactics.gate_run_target`; the gate's departure vortex opens for it and it is gone at the ring,
  `gate_departures`), or with no gate away from the nearest enemy (`run`) until the drive is ready. A fighter not aboard `wait_s`
  after it began to flee, or when it enters the gate's funnel, is let go and is the carrier's no longer. So a carrier whose raid fails early cannot jump at once: it can be run down,
  and gets away if the pursuit breaks off. Tests: `test_carrier_logic.gd` (the rules, the doctrine and the drives as data),
  `test_jump_capability.gd` and `test_jump_holds.gd` (the drive, the pool's refusal), `test_strike_carrier.gd` (home at 3
  left and under 20 %, flight at 50 % and with every survivor docked, the jump, the gate, the run, a cradle-less carrier).
- **The play-test rules of 2026-11-20** (M8-T08; all per carrier at 2 Hz in GDScript: `CarrierTactics` pure, `CarrierJumps`
  the glue; the doctrine's keys in `data/capitals/capitals.json`). It never sits still: `CarrierTactics.weave` adds a velocity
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
  steered by the dock, not by its own brain, and does not avoid other ships on the way.
