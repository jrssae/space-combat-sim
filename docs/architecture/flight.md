# Architecture: Flight model

## 5. Newtonian flight model

### §5.1 State, units, parameters

Owned by Jolt via `RigidBody3D`: position (m), orientation (`Basis`), linear velocity `v` (m/s), angular velocity
`w` (rad/s, world frame), all relative to the `World` frame. Parameters from `ShipSpec`:

| Parameter | Default | Note |
|---|---|---|
| `mass` | 48 000 kg | tune for feel |
| `inertia` (body, diagonal) | (6.0e5, 6.0e5, 5.0e5) kg·m² | x pitch, y yaw, z roll; four heavy pods at 4.5 m radius dominate |
| `center_of_mass` | hardpoints `center_of_mass` | `center_of_mass_mode = CUSTOM` |
| `pod_main_thrust` | 0.36 MN per pod | 4 pods = 1.44 MN = 30 m/s² (~3 g) with both triggers |
| `pod_retro_thrust` | 0.36 MN per pod | 4 pods = 1.44 MN = 30 m/s² with both bumpers: reverse = forward (M3-T15, Q20; was 0.18) |
| `rcs_force_max` | (0.72 MN, 0.72 MN, 0) | sway / heave, 15 m/s², half the forward thrust (M3-T15, Q20; was 0.48); no axial RCS: fore/aft is the pods' job |
| `rcs_torque_max` | (9.4e5, 9.4e5, 1.57e6) N·m | = inertia × (1.57, 1.57, 3.14) rad/s² |
| `rate_max` | (60, 60, 90) deg/s | assist target at full deflection |
| `assist_gain_k` | 6.0 s⁻¹ | rate controller P gain |
| `pod_yaw_gain` | 0.5 | assist on: full one-sided trigger = 0.5 × `rate_max.y` = 30 °/s yaw |
| `pod_yaw_deadzone` | 0.10 | assist on: trigger differences below 10 % fly straight |
| `pod_yaw_smoothing_s` | 0.15 s | assist on: first-order smoothing of the pod-yaw command |
| `brake_gain_k` | 2.0 s⁻¹ | translational brake P gain |
| `exhaust_velocity` | 30 000 m/s | the reaction-mass flow: `mass_flow = Σ thrust / v_e` |
| `fuel_capacity_kg` | 28 800 kg | M2-T14 tank (`FuelTank`): 10 minutes of the four mains at full (48 kg/s). Only drawn down when `settings.fuel_unlimited` is off |

Pod geometry comes from hardpoints: pod centres at (±3.18, ±3.18) m (4.5 m radius at 45°), so the yaw lever arm
is ≈ 3.18 m. Derived numbers (tests always compute these from spec + hardpoints, never hard-code them):

- One side's mains at full, assist off: yaw torque `2 × 3.18 m × 0.36 MN ≈ 2.29 MN·m`, i.e. 3.8 rad/s²
  (≈ 220 °/s², ≈ 109 °/s after 0.5 s). Deliberately violent: pod steering is the Starfury trick. Tune pod
  thrust or inertia after first flight, not the model.
- With assist on, one trigger alone commands `pod_yaw_gain × rate_max.y` = 30 °/s (simulated: within 5 % after
  0.73 s; stops < 1 °/s 0.82 s after release). Holding that rate needs ≈ zero net torque, but one side's pods make
  2.29 MN·m and RCS (0.94 MN·m) can cancel only `0.94 / 3.18 ≈ 0.30 MN` of imbalance, so the flight computer trims
  that side to ≈ 41 % (≈ 6.2 m/s² forward) while turning: POD TRIM ≈ 59 %.

### §5.2 From command to forces

Pods: `ur`, `lr` = right side (x > 0); `ul`, `ll` = left side. Each pod has a main nozzle (exhaust +Z, so
thrust is -Z, forward) and a retro nozzle (exhaust -Z). RT drives both right mains, LT both left mains, RB both
right retros, LB both left retros. Nozzle positions `p_i` come from hardpoints relative to the body origin;
`r_i = p_i - center_of_mass`. Nozzle groups: `R_MAIN, L_MAIN, R_RETRO, L_RETRO`.

**A load.** `spec` below is `ShipBody.flown_spec()`: the type's own `ShipSpec`, or its copy with the mass and inertia the ship has with
its cargo (`ShipSpec.loaded`, shared by every ship with that load). `ShipBody.set_load` is the one way in (`CargoPods` and
`CargoHull` call it on every change): the body, the GDScript model, the native step's slot (`ScsFlightStep.set_load`), the ship's tier row
(`tier_set_type`) and `ShipBody.capability()` follow. That `ShipCapability` is one object per ship, read again in place, so
pilots, gates and docking plan with the acceleration the ship has now (the native brain's copy follows by its `changed` signal). The
thrust stays, so a load costs acceleration. Never plan a ship's flight from `ship.spec.mass`.
`data/ships/cargo_weights.json` has the weight of one box per hull, the model generator's own. A Bokmai's spec is the bare hull and its
pods add to it; a Saturn's is the ship full, and each box or tank off it (`FreighterCargo`) takes its weight and inertia away.

```
# inputs: c (FlightCommand), v_b, w_b (body frame), env_accel_b (body frame, ZERO in M1), assist_on, dt
#         layout (ThrusterLayout), spec (ShipSpec); state: d_s (smoothed pod-yaw command, in FlightAssist)

# 1. pilot demand per nozzle group (levels 0..1) and RCS translation
level[R_MAIN]  = c.main_right      level[L_MAIN]  = c.main_left
level[R_RETRO] = c.retro_right     level[L_RETRO] = c.retro_left
rcs_force      = Vector3(c.strafe.x * rcs_force_max.x, c.strafe.y * rcs_force_max.y, 0)

# 2. brake (hold X) overrides all translational demand, assist on or off (its rotation half is 4c)
if c.brake:
    a_des = -brake_gain_k * v_b - env_accel_b                     # env term: gravity hook (zero in M1)
    f_z   = clamp(mass * a_des.z, -main_total, retro_total)       # totals = 4 x per-pod thrust; -Z is forward
    level[R_MAIN]  = level[L_MAIN]  = max(0, -f_z) / main_total   # symmetric sides => zero pod torque
    level[R_RETRO] = level[L_RETRO] = max(0,  f_z) / retro_total
    rcs_force = clamp(mass * Vector3(a_des.x, a_des.y, 0), -rcs_force_max, rcs_force_max)

# 3. pod forces and their torque about the CoM: physics, not a yaw term
F_i      = level[group(i)] * thrust(i) * -exhaust_i                # each of the 8 pod nozzles
F_pods   = Σ F_i
tau_g    = Σ_{i in g} r_i × F_i                                    # per group;  tau_pods = Σ_g tau_g
# right mains: tau_y = +Σ x_i·T > 0 => nose LEFT.  left mains => nose RIGHT.  retros: the reverse.

# 4. rotation
if assist_on:
    # 4a. pod steering: the side difference is a yaw command (pilot terms, + = yaw right). LT or RB => right.
    d_raw = 0 if c.brake else (c.main_left - c.main_right) + (c.retro_right - c.retro_left)
    d_dz  = sign(d_raw) * max(0, |d_raw| - pod_yaw_deadzone) / (1 - pod_yaw_deadzone)
    d_s  += (clamp(d_dz, -1, 1) - d_s) * (1 - exp(-dt / pod_yaw_smoothing_s))   # reset on assist toggle / reset
if c.brake:
    # 4c. brake = all stop, assist on or off: sticks and D-pad ignored, d_s decays unused, nothing is trimmed
    w_target = face_rate(c.face_dir_b)                              # ZERO when face_dir_b is zero (no target)
    tau_rcs  = clamp(inertia * assist_gain_k * (w_target - w_b) - tau_pods, -rcs_torque_max, rcs_torque_max)
elif assist_on:
    rot   = Vector3(c.rot.x, clamp(c.rot.y + pod_yaw_gain * d_s, -1, 1), c.rot.z)
    # 4b. rate controller with pod feed-forward and trim
    w_target = rot * AXIS_SIGN * deg_to_rad(rate_max)
    tau_des  = inertia * assist_gain_k * (w_target - w_b)          # diagonal inertia, per axis
    residual = tau_des - tau_pods
    overflow = residual - clamp(residual, -rcs_torque_max, rcs_torque_max)
    if overflow.y != 0 and trims:  # more yaw is needed than RCS has: trim the groups fighting it (never raise any)
        cause = groups g with sign(tau_g.y) == -sign(overflow.y)   # empty when the stick alone asks too much
        lam   = 1 if cause is empty else max(0, 1 - |overflow.y| / Σ_{g in cause} |tau_g.y|)
        level[g] *= lam for g in cause;  recompute F_pods, tau_pods;  residual = tau_des - tau_pods
    tau_rcs = clamp(residual, -rcs_torque_max, rcs_torque_max)
else:
    tau_rcs = c.rot * AXIS_SIGN * rcs_torque_max                    # raw: stick / D-pad command torque

# face_rate(d): the brake's attitude controller, a stateless outer loop around the 4b rate loop (FlightAssist)
#   e     = (d.y, -d.x, 0) / sin(θ) * θ   for d = normalize(d), θ = angle(-Z, d)    # FORWARD × d: pitch + yaw only
#                                         # e = (θ, 0, 0) dead astern (pitch up through it); zero dead ahead
#   K     = assist_gain_k / 4             # critical damping of the cascade θ'' + k θ' + k K θ = 0
#   a     = 0.5 * min(rcs_torque_max.x / inertia.x, rcs_torque_max.y / inertia.y)   # planned deceleration
#   w     = e / θ * min(K θ, sqrt(2 a θ)), then scaled as a whole to fit rate_max per axis;  w.z = 0

# 5. outputs (body frame)
nozzle_forces = [(p_i, F_i)]              # Ship: apply_force(B·F_i, B·p_i) for each
rcs_force, tau_rcs                        # Ship: apply_central_force(B·rcs_force), apply_torque(B·tau_rcs)
force_b  = F_pods + rcs_force             # predicted totals, for tests and the overlay
torque_b = tau_pods + tau_rcs
trim     = 1 - lam                        # 0 when nothing was trimmed
pod_yaw_cmd = pod_yaw_gain * d_s          # for the overlay (POD YAW); 0 while braking or with assist off
rate_target_b = w_target                  # 0 with assist off unless braking
facing, face_error_rad                    # braking with a face_dir_b; the angle off the nose
mass_flow = (Σ |F_i| + |rcs_force|) / exhaust_velocity     # the Ship draws it from the FuelTank (M2-T14)
```

Reaction mass (M2-T14). `FuelTank` (pure) starts full at `fuel_capacity_kg`; the Ship calls `draw(mass_flow, dt)`
after each `compute`. `settings.fuel_unlimited` (default true, the M1 decision) makes the tank read full and never
draws it down. When a finite tank is empty the Ship passes `Drive.DRY` to `compute`: every pod nozzle and
the RCS translation force are cut to zero (`FlightOutput.propellant_empty`), whatever the mode or the brake asks.
RCS torque is not reaction-mass limited (it was never in `mass_flow`), so an empty ship can still turn but not thrust.
`Drive.DEAD` is a ship whose engines are shot out or that nobody flies: no force and no torque, so it drifts and turns on as it did.
The ship's `mass` stays constant as the tank empties; `reset_to` (respawn) refuels.

The Ship also applies `apply_central_force(mass * World.environment_accel(position))` every tick (zero in M1).
Gravity is an environmental force, not a flight-model concern; `env_accel_b` enters the model only as
feed-forward for the brake (and later velocity-hold assists).

Which ships are trimmed (`FlightModel.trims`): those with a side whose engines at full thrust turn the ship at least
`FlightAssist.TRIM_LEAST_SHARE` (15 %) as hard as the RCS does. It is worked out once from the spec and the layout. Pods far out steer the ship, so
the Starfury, the Thunderbolt and most fighters are trimmed. Engines close to the middle of a long hull barely turn it (0.4 % to 11 % on
the capitals, about 2 % on the freighters): trimming them cost half the thrust, helped the turn by next to nothing, and
the engines went dark and came back as each turn started and stopped. Those ships keep both sides burning.

Why trim only yaw: with one command per side, a side's upper and lower pods fire equally, so their pitch torques
cancel and axial nozzles produce no roll. A unit test asserts `|tau_pods.x|, |tau_pods.z| < 1e-6` for every
demand. If a future layout breaks that symmetry, generalise the trim per axis.

Sign conventions. `c.rot` is in **pilot terms**: `x` pitch up, `y` yaw right, `z` roll right (clockwise as seen
by the pilot). With Godot's right-handed axes and -Z forward, +X rotation pitches the nose up, +Y yaws it left,
+Z rolls left, so `AXIS_SIGN = Vector3(+1, -1, -1)`. `FlightModel` is the only place that applies it; pin it with
one unit test per axis. `c.face_dir_b` is not in pilot terms but already a body-frame direction, so no sign map.

What the player must experience:

| Input | Assist OFF (raw) | Assist ON (default) |
|---|---|---|
| RT + LT equal | straight acceleration, zero net torque | same; differences under 10 % also fly straight (RCS cancels the small imbalance) |
| RT alone | accelerate and yaw nose **left** (right pods push); the spin keeps building | accelerate and turn nose **left** at a steady ≈ 30 °/s; at that rate the right pods are trimmed (POD TRIM); release and the turn stops |
| LT alone | accelerate and yaw nose **right** | mirror of RT alone |
| RB + LB | straight deceleration (retros) | same |
| RB alone | decelerate and yaw nose **right** | decelerate and turn nose **right** at ≈ 30 °/s |
| Right stick right + LT | (raw torque + pod yaw) | stick yaw and pod yaw add, capped at `rate_max`; left-pod torque speeds the turn-in |
| Right stick back / right / up-right diagonal | nose up / yaw right / roll right (torque) | nose up / yaw right / roll right (rate); stops when centred |
| Left stick right / up | translate right / up; nose does not turn | same |
| Release everything (or even out the triggers) | velocity unchanged; spin unchanged | velocity unchanged; rotation stops |
| X held | all stop: velocity → 0 with symmetric pods + RCS, rotation → 0; sticks, triggers ignored | same |
| X held, target selected | velocity → 0 while the nose swings onto the target and holds there (no roll) | same |

### §5.3 Integration

Jolt integrates at `physics/common/physics_ticks_per_second = 60` (semi-implicit Euler, constant force across the
tick). Rendering runs unlocked with `physics/common/physics_interpolation = true`. Forces are applied in
`Ship._physics_process` (not `_integrate_forces`; we do not override the integrator).

Expected test behaviour (verified headless): with F applied for n ticks from rest and zero damping,
`|v| = F / m · n / 60` within 1e-3 relative, and `|v|` stays constant after the force stops.

### §5.4 Mandatory project/body settings for true Newtonian motion

- `project.godot`: `physics/3d/physics_engine = "Jolt Physics"`, `physics/3d/default_gravity = 0.0`,
  `physics/3d/default_linear_damp = 0.0`, `physics/3d/default_angular_damp = 0.0`.
- Body: `gravity_scale = 0`, `linear_damp_mode = DAMP_MODE_REPLACE`, `linear_damp = 0`,
  `angular_damp_mode = DAMP_MODE_REPLACE`, `angular_damp = 0`, `can_sleep = false`, `continuous_cd = false`.
- The default damping is *combined* with the body value; forgetting either side gives a 10 %/s silent decay
  (measured: 4.76 -> 4.32 m/s over one second). An integration test guards this.

### §5.5 Flight assist semantics

- **Assist ON** (toggle B, persisted in `Settings`, default on): the flight computer owns attitude and commands
  angular *rates*. Pitch, yaw and roll come from the right stick (one axis by direction, §6.1) **plus the pod-yaw
  command**: the left/right difference of the triggers (and of the bumpers), with a 10 % deadzone, smoothed over
  0.15 s, scaled by `pod_yaw_gain` (one full trigger = 30 °/s) and capped together with the stick's yaw at `rate_max`.
  Stick centred and sides even means "stop rotating". The flight computer knows the pods' torque
  exactly (from hardpoints) and treats it as feed-forward: it lets pod torque drive the turn-in, cancels the
  excess with RCS once the commanded rate is reached, and trims (only ever reduces) the side causing it when RCS
  authority is not enough, on ships whose engines steer them (§5.2). The pilot's trigger and bumper levels are a ceiling, never exceeded. Translation is
  untouched except by that trim and by the brake.
- **Assist OFF**: raw Newtonian. Pods fire exactly as demanded and their r × F torque acts in full, so uneven
  triggers tank-steer the ship. The stick commands raw RCS torque. Nothing damps rotation. This is the
  flip-and-burn mode.
- **Brake** (hold X), both modes: **all stop**. The flight computer takes over translation and rotation.
  Translation: pods fire symmetrically (no torque) plus RCS sway/heave, nulling velocity relative to the `World`
  frame (later: relative to a chosen reference such as the station). Rotation: the rate target is zero and the P
  rate controller (gain `assist_gain_k`, RCS only, pods symmetric so nothing to trim) nulls any spin, with assist
  off too. Triggers, bumpers and both sticks are ignored while held. Measured in Jolt (both modes): a
  60 °/s tumble plus 50 m/s of drift is below 0.5 °/s after 0.87 s and below 0.5 m/s after 4.3 s (RCS sway/heave
  at 10 m/s² is the slow part); AC5f.
- **Brake with a target selected**: rotation tracks `face_rate(face_dir_b)` (§5.2) instead of zero, so the nose
  swings onto the target along the shortest arc and stays there; facing a point has no roll requirement, so the
  roll target is zero and any roll rate is nulled. `FlightCommand.face_dir_b` is the body-frame line of sight,
  which the Ship writes every tick from its `TargetingController` (zero without a selection); an AI pilot gets the
  same behaviour by selecting a target. The controller is a stateless outer loop on the angle off the nose around
  the rate loop: `|w| = min(K θ, sqrt(2 a θ))`. `K = assist_gain_k / 4` makes the small-angle cascade
  `θ'' + k θ' + k K θ = 0` critically damped (double pole at `-k / 2` = -3 s⁻¹: no overshoot, no hunting on the
  target). The `sqrt(2 a θ)` branch, with `a` half the RCS pitch/yaw angular acceleration, guarantees the turn can
  be stopped within RCS authority with margin for the rate loop's lag and cross-axis nulling (for the Starfury it
  never binds: `rate_max` does first). The vector is scaled as a whole to fit `rate_max`, so the nose still swings
  straight at the target. Measured in Jolt (both modes): 90° off the nose to within 2° in 2.6 s, no overshoot,
  0.002° after 5.5 s; in the pure model 150° off takes 3.2 s.
- **Why the brake owns rotation** (maintainer's M1 play test: "expected behavior is to get to an all stop with the
  brake on", and to "center the nose on the target when a target is selected"). X is the panic button: one input
  that leaves the ship motionless whatever it was doing, in either mode, instead of a brake that stops drift but
  leaves a tumble running with assist off. Facing the selected target is the natural next step (stop, then point
  the guns) and costs nothing when no target is selected.
- **Why this rule** (user decision: pod steering must work with assist on too). (1) Pod steering is the Starfury
  identity in both modes; assist off is the raw tank-steer, assist on is the same gesture made controllable: a
  bounded, predictable turn rate instead of ≈ 220 °/s² of runaway, which stops when the sides are evened out.
  (2) The deadzone exists because generic-pad triggers rarely read exactly equal at full squeeze; the smoothing
  removes jerk from noisy analog triggers. (3) Gain 0.5 keeps one trigger below the stick yaw's authority while
  trigger plus stick still reach full rate. (4) The "never above the trigger" rule still holds: the commanded yaw
  points the same way as the pods' own torque, so the flight computer only ever needs to cancel or trim, never to
  add thrust; the pilot's throttle stays a ceiling. (5) One closed-form rule plus one first-order filter:
  deterministic, unit-testable, and identical for AI pilots, which write the same `FlightCommand`. All three
  tunables live in `ShipSpec`.
- Rate controller: pure P with clamp. A 60 °/s stop takes ≈ 0.9 s (simulated). Add D only if human testing shows
  oscillation.

### §5.6 Limits and later work

- Jolt clamps body speed: `physics/jolt_physics_3d/limits/max_linear_velocity` (default 500 m/s) and
  `max_angular_velocity` (default 2700 °/s). M1 speeds stayed under 200 m/s; after the M2 play test the project sets the
  linear limit to 10 000 m/s, just above the ship's own ceiling (next bullet).
- Speed ceilings (post-M2, `SpeedGovernor`, `ShipSpec.speed_limit_mps` = 9 999 and `assist_speed_max_mps` = 5 000): relativity
  does not exist, but inertia grows with speed, so the thrust that reaches the hull is scaled by `sqrt(1 - (v / v_max)²)`
  (effective mass `m / sqrt(1 - (v / v_max)²)`): full at rest, 87 % at 5 000 m/s, 0 at 9 999 m/s. Flight assist is a "maximum
  safe speed": with assist on, thrust that would push the speed past 5 000 m/s is cancelled along the velocity (sideways thrust
  stays, so the ship can still turn its velocity; coasting faster is left alone). `Ship` applies both to the force each
  tick (never to torque) and clamps the speed at the limit as a last resort. Bolts leave at 1 000 m/s relative to the ship.
  **As built (M6-T08, D67, §19.5):** these speeds are read against the ship's reference (`v - v_rest`: a place's velocity, or the
  circular orbit's at the ship near a body), not against the frame, so a ship in a steady low orbit reads about 0 and the ceiling
  and the assist's limit apply on top of the orbit.
- If Jolt ever becomes the obstacle, the fallback is a custom integrator driving a `Node3D`; the pure-class split
  (D5) keeps that contained.
