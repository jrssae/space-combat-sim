# Architecture: true-scale space

Part of [World and long-term architecture](../world.md): the M6 intro and decisions (§19, §19.1 to §19.9, §19.11 to §19.13, §19.17).

## 19. Epsilon space at true scale (M6)

What M6 adds to §1-§18 (tasks in `docs/milestones/m6-epsilon-space-at-true-scale.md`; evidence for the frame in
`docs/history/research/m6-moving-frame.md`). The game now sits in the real Epsilon Eridani system at true scale: the local space is a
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
| Seams for time warp and hyperspace | D71, §19.11 | - |
| Vortex detail by distance, mass arrivals | §19.14 | M6-T20 |
| Ships fly the vortex funnel | §19.15 | M6-T22 |
| Who may open a jump point | §19.16 | M6-T23 |

### §19.1 Decisions

| # | Decision | Rationale (short) |
|---|---|---|
| D64 | Each `WorldFrame` has one **anchor**, a free-falling point in 64-bit (a place on a rail, or a test particle in orbit), and a `UniversePos` is relative to it. The frame **rides its anchor** (`origin_velocity` 0) and moves only by position rebases until the focus passes **2 000 m/s** against it; the **velocity rebase** then boosts the frame onto the focus and it falls on its own until the focus is back under 1 000 m/s. One gravity sample per tick; the frame's step is last in the tick | Stored places and static rows stay valid with no change; float32 speeds stay small; Jolt stays far under its cap; a boost moves no position |
| D65 | One ephemeris in the native core: Kepler orbits, one element set per body around its parent, evaluated directly at any time (seekable, no state between ticks), answering in 64-bit **relative to a point it is given**. The station and the gate are on rails like bodies | Seekable for time warp (M102); no barycentric subtraction of 1e11 m numbers |
| D66 | **Only the strongest body inside its zone pulls.** A zone is the radius where a body's pull is at least `a_min` (0.5 m/s^2; `sqrt(GM / a_min)`, 18 300 km for Epsilon III); the pull eases to zero over the outer fifth. Outside every zone nothing pulls; nothing smaller than a moon pulls. A mover feels `g(x) - g(anchor)` (the tidal residual), both under the same rule | A frame that falls with its anchor feels almost nothing; the station's orbit (27 500 km) is outside the zone, so station keeping costs nothing |
| D67 | Speed is read against the ship's **reference** (a place's velocity, or the circular orbit's at the ship near a body), never against the frame. The brake, assist, thrust fade and the 9 999 m/s ceiling read `v - v_rest`; against a body the brake **settles the ship into the circular orbit** at its altitude. Hitting a body or its atmosphere's top destroys the ship | A ship in a steady orbit reads about 0 and can hold the orbit; escaping is just thrust |
| D68 | The star, the planets and (for the far station and gate) other big things are drawn in a **scaled-space layer** in the near world's own pass: a small stand-in per body a few km from the camera at its true angular size, its depth pinned in the vertex shader to a slab in front of the far plane | No second camera or viewport (a SubViewport cost 221 MB more at 3200x1800); the near world, dots and effects draw over it by the ordinary depth test |
| D69 | The jumpgate is a generated prop with collision and a `Targetable` broadcasting to 1 000 km, with a stand-alone **vortex** (meshes and shaders only): orange/yellow for a departure, blue for an arrival. **The same vortex everywhere**: open jump points of ships use it too, and it replaced `JumpArrival` | One effect, one set of tests (Q12, revised) |
| D70 | Big props (the gate, the station's stand-in) have three draw paths by distance: their own meshes, the same meshes **shrunk toward the eye** past the far plane, then a **far dot** under 4 px. The planet keeps the scaled layer, then the dot | No pop: size and direction are continuous by construction |
| D71 | M6's state (anchor, sample, rest velocity) lives on the `WorldFrame` and its core, never in an autoload or a static; the ephemeris is seekable and the integrator takes any step | Time warp (M102) reuses both; hyperspace (M22) adds a second frame |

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
src/world/frame_anchor.gd, frame_rebases.gd, frame_travel.gd, world_console.gd   its parts: the anchor's follow, the rebases' settle,
                               the console's orbit, drop and rail moves, the console `frame`, `rebase`, `boost`, `ride`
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
  vortex_swirl.gd, gate_activation.gd, gate_jump.gd, gate_jump_prompt.gd, gate_autopilot.gd, jumpgate_camera.gd, jumpgate_console.gd,
  vortex_parts.gd, carrier_pool.gd, carrier_maneuvers.gd, carrier_jumps_console.gd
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

**The console carries the player, not the world (M7-T66).** `frame orbit`, `drop` and `rail` (`FrameTravel.orbit_focus`,
`drop_toward`, `rail_focus`; the World forwards `orbit_focus` and `sunward_deg`) put the frame on a new anchor at the player's new place: a position rebase the focus sits out (the
shift's float32 remainder goes onto the focus, so it lands to the millimetre), a velocity rebase by the new anchor's velocity taken
at once (the focus never holds it: Jolt caps a body at 10 km/s), then the new anchor under the frame, riding it
(`ScsSimCore.frame_set_origin_velocity`). Every other object keeps its universe position and velocity. `anchor_on_rail` records the
**home rail** the world was laid out on; while the anchor is anything else, the anchor-tied things (`world_anchored`) ride the home
rail instead (`_follow_home` through `FrameAnchor.follow`, each sample) and `anchored_velocity()` gives their velocity to the targeting.
The battle's mines (`world_falling`) stay at rest against whatever the frame falls with, beside the ships that lay them. The core's rows of
anchored bodies hold it too (`frame_set_home_velocity`, `read_member`), so the contacts, hit sweeps and rams need no rule of their own. Far from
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
(group `world_anchored`: buoys, the gate, a stand-alone vortex, the station's stand-in, belts and fields, placed mines; `world_falling`: the battle's) and the static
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
- **HUD** (`HudLayout.relative_velocity`): `REF <name>  <range>  <closing>` (a station's range is to its nearest hull); the speed, the velocity marker, the drift sphere and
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
  dogfight 7 482 671 s). `MainWorldSetup._anchor_world` resolves the frame (a frame the system cannot place falls back to the station's rail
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
   view. Its light follows the mesh's (mean albedo times ambient, the hull's own glow, the key star's energy times `hull_phase`,
   which is 0 in the planet's shadow, and `lamp_light`: the gate's lamps, about as bright as its sunlit hull). The hand-off is at
   about 248 km for the gate and 709 km for the station at 1 080 lines.

The **planet** keeps the scaled layer at every distance and hands over to the same dot once its disc is under 4 px (about 841 000 km
at 1 080 lines; `ScaledSpace.dot_of`, `is_dotted`). Per the maintainer (2026-11-12): the station's stand-in keeps a **1 000 km**
range (`FarPropHost.STATION_RANGE_M`; it has no `Targetable`) and a far dot keeps M4's honest dimming (the gate at 1 000 km is a faint
point; the HUD and radar find it). `FarPropHost.dress_station` is called where the stand-in is placed for good. Nothing here is
`top_level`: a rebase or a drift moves the look and the dot with the prop. Drawn size across each hand-off is within 0.5 % of what
the distance alone explains (`test_far_prop_math.gd`). Console `far [status|station|view <gate|station> <km>|off]`, provider `far`.
At 1 000 km (GPU): the gate 23 draw calls, 145 fps (the display's cap), 379 MB; the station 26 to 30 draw calls, 410 MB.

### §19.11 Seams for time warp and hyperspace (D71)

- The ephemeris is seekable and the integrator takes any step, so M9's on-rails warp calls the same `kick` and `drift`. M9 changes
  the anchor when the player travels: a hand-over that converts or drops the places held against the old one.
- One `WorldFrame` per space, each with its own anchor, sample and rest velocity; hyperspace (M22) adds a second one. Statics that
  still assume one frame (found by T01; M6 adds none and fixes none): `SimCore._current`, `StaticRows`, `ContactScan._shared`, the
  directors' `_current`, the `_live` lists, the console's `world` provider. M22 fixes them.
- The station was a look-only stand-in on a rail (no collision, no `Targetable`); M7 replaced it.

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
  1 %, 5 % allowed); gravity reaches about 270 ships, 680 tier rows and 1 100 bolts a tick for about 35 us. `test_ai_think_time` (gone since)
  passed (AiPilot median 185 us for 13 ships). The velocity rebase adds nothing while riding (one boost: 0.45 to 0.64 ms).
- **Full tier (T16), `scripts/run_tests.sh --full`, at `b75e0785` (2026-11-13):** passed in 4 886 s. Python 925 tests OK (2
  skipped), 679 s. Rust kernels 138 passed, 0 failed. GUT with `GUT_SLOW` and the balance tests: 344 scripts, 3 705 tests, 3 680
  passing, 25 risky or pending, 170 142 asserts, 4 040 s. The pending ones are the GPU files ("needs the real renderer, no
  RenderingDevice headless") and two balance fights under the maintainer's review (AC12: 5 of 5 seeds did not finish in 360 s, and
  waves [1] cleared in 900 s with no wingman left). Every console smoke passed; CI is green for that commit.
- **GPU check and acceptance.** GPU numbers so far are in the tasks' notes (T10 to T12, T15, T19, T20, T22; §19.14 has T20's: a
  hundred points cost 0.1 to 0.3 ms of GPU time). The agents' runs were headless gamescope with a 60 fps cap, so the frame rate in a
  visible window on the maintainer's desktop is an (H) item, with the rest of the checklist in `docs/history/playtest-accepted.md` (M6).

### §19.17 Known gaps (carried to later milestones)

- Arrival-tick spike: while the battle's waves come in, the engine tick p99 is 14.4 to 15.1 ms against 10.2 placed. What is left
  is a capital joining play, about 7 ms in its tick whatever the number (the core's member rebuild when a hull enters the tree); pooling the later waves' capitals, or adding members to the core one by one, would flatten it.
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
