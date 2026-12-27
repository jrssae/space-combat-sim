# Architecture: the jumpgate and the vortex

Part of [World and long-term architecture](../world.md): §19.10. Vortex detail by distance, ships in the funnel and who may open a jump point (§19.14 to §19.16) are in [vortex-traffic.md](vortex-traffic.md).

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
  open point (four times as wide as the ship is wide or high, §19.16; half that width behind the ship, facing its heading; never
  widened). The funnel's triangles run from the base out to the rim, the base drawn first with the walls
  (72 % opaque) blending over it, so the walls hide the dark circle on the base from oblique views; from the side or behind the base
  glows white. Meshes and shaders only (D22).
- **Timing** (`VortexTiming`, pure, a function of the age in sim seconds): an optional lead-in belonging to the opener, then the
  phases `activate`, `flash` (1.4 s), `grow` (1.2 s, the funnel unfolds from the centre point to the rim), `open` (4 s by default, a ship's own point 20 s or more,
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
  The amber hyperspace side of the GIF is recorded for hyperspace (M22), not built.
- **The opening starburst (Q149, M10-T159).** Every jump point, gate or ship-made, arriving or departing, opens on one common
  **starburst** in place of the round opening flash above (`jump_burst.gdshader`, data `burst` in `vortex_look.json`), after
  `references/show/jump_point/Jump_Point_Form.jpg`. A small star appears at the mouth's centre (`burst.from_size` 0.03 mouth
  radii): 14 soft blue-violet wedges and 23 thinner ones, each of its own seeded length and strength, narrowing and fading
  toward their tips, in a faint violet haze, feathered to nothing past the tips and turning slowly; round a white heart with a
  pink fringe (`core_size` 0.15 of its radius; the heart `core_white` 1.4 against the wedges' `ray_gain` 0.35, so a few pixels
  may clip). The wedges stay uneven by seed. It swells (`VortexTiming.burst_swell`) to `burst.start_share` (0.5) of its whole
  size as the funnel starts to unfold and to its whole size, `burst.max_size` (0.3 mouth radii), `swell_share` (0.3) into the
  unfolding; its level holds at the peak until then, and it grows by as much as its way back shrinks it, so on screen it never
  shrinks. Then its **rays shoot forward and become the funnel's walls**: the funnel starts at the star's size, and in
  `handover_s` (0.15 s) the wedges pass from the star onto the walls (`jump_burst_rays.gdshaderinc`, shared by both shaders, so
  the same seeded wedges line up head-on; `wall_gain` 2 times as strong there), running from the base out to the widening rim.
  At first the funnel is the rays alone; from `fill_from` (0.3) into the unfolding its walls fill in round them (`burst_fill`),
  every ray reaching the rim, and once the tunnel has formed, `out_share` (0.7) into the unfolding
  (`VortexTiming.burst_out_at`), the rays have faded out into it. Meanwhile the rim widens in the mouth's plane while the core
  goes back along the axis to the funnel's base, the base going back with it (`VortexTiming.burst_travel`, done `travel_share`
  0.45 into the unfolding; the shader's `vortex_mouth`), so star and funnel stay one shape from any side, with no parallax
  between the star and a funnel seeded behind it. The core holds `core_hold_s` (0.45 s) into the unfolding, then fades into
  the throat by `out_share`; it is drawn one radius nearer the camera so it does not sink into the base. No lens flare: its
  haze is its glow. The **closing** flash keeps the opener's round flash, colour and flare (`flash_size`, `centre_colour`,
  `flare_level`).
- **A camera deep down the funnel** (`vortex_near`, from 0.45 to 0.85 of its depth, inside the mouth) sees the walls lit and
  streaked to the base rather than the dark throat filling the picture; where the spiral's lines meet at the base's centre its
  patterns melt into their mean (antialiased by how many turns a pixel covers) rather than freezing into spokes. A departing
  ship's one ring flash starts `VortexTransit.FLASH_LEAD_S` (0.25 s) before it reaches the ring, easing in, and peaks as it does,
  so a shot following it whitens into the flash rather than holding on the base.
- **Swirl** (`VortexSwirl`): seen from in front, an **arrival** turns counter-clockwise and its patches travel out; a **departure**
  turns clockwise and travels in, along one spiral (checked frame by frame). Colours: arrival blue, dark sky blue; departure
  orange/yellow. The rim fades over a soft wisped edge measured against `references/jumpgate/jumpgate.png`.
- **Open points** (`JumpPointPool`, replacing `JumpArrival` and `JumpArrivalPool`, which are gone): `open_for(at, forward,
  ship_radius, ..., opener)` sizes a point for the ship (only a jump-capable opener, §19.16); a group arriving within 600 m (`SHARE_M`) in the first second (`SHARE_S`) shares
  one point, which keeps its size; the pool (`DEFAULT_COUNT` 4 until M6-T20) takes back its oldest point when none is free. The ship is placed as before
  (the pool opens after the ship is acquired), so missions and encounters keep their outcomes. Missions use `arrival: "jump"` (an
  open point) or `arrival: "gate"` (through the gate) and `m.depart(name)`; an encounter pool's `gate` table sends a share of arrivals
  or departures through the gate while the player is within 25 km (free flight has one).
- **The player's jump** (`GateJumpPrompt`, `GateJump`, `GateAutopilot`, `JumpgateHost`): within 10 km with the gate targeted the HUD
  shows `HOLD X / SHIFT / MOUSE 4: JUMP` within 2 km (a 2 s hold since M7-T27, §20.5; a tap is auto-track); the controls lock, the autopilot lines up 1 440 m out (around the arms
  if behind) and runs in at 250 m/s under a `CinematicShot`, a flash, a fade and 2 s of black, then the ship comes **back out through
  the blue vortex** at 200 m/s and control returns after 3 s or 500 m. In M6 the trip is a round trip; hyperspace (M22) replaces it.
  The run-in (and with it the vortex and the shot) starts only once the ship is at the departure point and no longer flying away
  from the gate: a ship just back from a jump crosses that point outbound and turns round first (M7-T28). The gate takes the
  request only from within 2 km (`GateJumpRequest`, `data/jump/gate_request.json`; `JumpgateHost.jump_refusal` and
  `can_request_jump` are the one rule for the hold of X and the console, and the refusal reads `out of range`). The autopilot
  leaves the ship's roll alone unless the ship is too wide for the mouth (`GateAutopilot.roll_up`), and the debug readout's
  target square is not drawn during a cinematic. A capital the player flies is measured against the mouth first (`GateFit`) and has
  its own line-up and run-in (`GateHullRun`): [§22.18](../capital-ships/flown-capital.md).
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
  takes from pools in `data/jump/gate_shots.json` (`GateShotPool`, pure; `GateShotDirector`, with `GateShotClearance` and `GateShotForming`; the glue is `JumpgateCamera`, which `JumpgateHost` drives):
  approach takes from the run-in's straight final run (Q135, `GateAutopilot.on_final_run`: within 150 m of the axis, heading in,
  the jump-facing axis within 5 degrees of it and turning slower than 0.1 rad/s, Q14; a run that never straightens gets its
  takes 3.5 s out; before it, through the turn and the line-up, the pilot's free look, M10-T110, which the
  first take must cut away from to a new angle, Q136; A there skips through the gate, `JumpgateHost.skip`) until 3.5 s
  before the predicted arrival at the mouth (T18), mouth takes to the ring (a take tagged `entry` holds
  the entry, one tagged `before` never runs past it; Q156: the mouth opens on a feature take of the gate activating,
  `depart_*`, picked per jump: gate-wide, the ship small, or (Q159, `depart_low`) riding low behind the ship, its hull 8% of
  the picture's height or more; from the arms' first glow 6.6 s before the mouth until the vortex is open 2 s before it, cut
  in and out on a new angle; when none keeps clear, the mouth keeps its usual timing), then on the way back `arrival_open` takes (one tagged `after` waits 1.5 s for
  the blue vortex) and `arrival_out` takes from the moment the ship comes out of the ring until control returns: those that ride with it, then, once it has been out of the
  mouth 0.6 s, one tagged `slows` that stands still by the place where it comes to its cruise (the actor `slowed`), so the speed is seen to go (`test_coming_out_shots`). Of
  those `GateShotSun` plays one that shows the hull's sunlit side, the sun out of the picture and nothing before the hull (`test_gate_sunlit_take`). Each take is
  picked at random per jump (seeded, the session's sim time in the seed), never the same twice in a row, never the last jump's
  opening, and only if its camera stays clear of the gate, the station and the planet along the predicted path and can see the ship
  (physics queries once per stage). Every take lasts 1 s or more and under 3 s, or under 5 s when marked `"feature": true` (the
  guard test over all shot data checks the data; the director shares a stage out in even takes and lets the last one run on to its
  limit when the stage ends late). The beats are data (`data/jump/player_jump.json`, `GateJump`): the ship is swallowed from the mouth
  to the ring in 1.2 s (`VortexTransits` carries it at the speed that takes), the ring's flash shows 0.3 s, a hard cut to 0.75 s of
  black (hyperspace, M22, goes there), a hard cut to the arrival side, where the departure vortex is ended so the arrival opens at
  once on the pylons' glow, and the ship bursts out of the ring at 300 m/s (§19.15; control returns once normal space has slowed it down) with the core glowing behind it in its one ring flash, held
  at its peak until the ship is out (`VortexTransits.flash`'s `hold_s`; never a train of flashes, M10-T159), its running
  lights on and its mains glowing until it leaves the mouth (`ThrusterVisuals.main_glow_floor`). No fades. During the shots the player's ship carries the
  shared `CinematicKeyLight` (`src/camera/cinematic_key_light.gd`, `data/camera/key_light.json`: a key from the sun's side and a rim
  from behind; `attach(ship, to_sun)`, `update(to_sun)`, `detach()`), which other shot sequencers reuse. `stop_shots()` ends every
  take in one call. Console `gate shots <approach>,<mouth>[,<entry>]|arrive:<id>|auto` pins the opening takes for captures (the mouth's pins play after its forming take, Q156); provider `gate.shots`
  lists the last jump's takes.
- **Aborting an autopilot (M8-T32, maintainer 2026-11-19).** One rule for every autopilot, `AutopilotAbort` (Main's child): while
  the gate jump lines up and runs in (`JumpgateHost.abort_offered`, until `ABORT_QUIET_S`, 1 s, before the ship reaches the mouth: the abort ends with its prompt and a hold under way lapses, Q154) or docking approaches
  and flies the lane (`DockingDirector.abort_offered`, until the inner doors), X's hold runs the abort at
  `data/controls/autopilot_abort.json`'s 1 s instead of the interaction's 2 s; its prompt (`HOLD X / SHIFT / MOUSE 4: ABORT`, the
  live bindings) and bar sit on their own layer over the cinematic (`SkipPrompt`). The abort cancels the jump or the visit where
  the ship is, at its velocity; the shots stop through the director's own `stop_shots()`. While the controls are held a tap of X
  toggles nothing (`InputAdapter.taps_blocked`). Console `autopilot [status|abort]`, provider `autopilot`.
- **Jump points kill (M8-T17, maintainer 2026-11-19).** When a vortex forms (its flash, after the opener's lead-in), every ship in
  the space it forms in is destroyed; when its funnel folds away, every ship still in it is. The space is the funnel from the
  mouth's plane to its base, as wide as the funnel at each depth, a hull counting from its edge (`VortexHazard.inside`). It holds
  at the gate and at every point a ship opens (`JumpVortex.advance` sweeps once as it forms and once as it closes), for the player
  too; spared are the point's opener and the ships it carries (`VortexTransits.is_passing`). A captain therefore opens its point only where no
  other capital, station or wreck lies (`CapitalRetreat.refusal`, [§22.29](../capital-ships/retreat.md)). Kills go through `Damageable.kill`
  with `HitInfo.CAUSE_VORTEX`, credited to no one. The HUD's acknowledgement line warns a pilot sitting where a vortex is about to
  form (`VortexHazard.warning`). Ships waiting in the low-attention tier have no body in the world and are not reached. Console
  `gate trap [raider|player]`; `gate.vortex_kills`.
  Fix (2026-11-20): each opening keeps the ships it brings through or takes away (`JumpVortex.spare`/`spares`): every arrival,
  seen or placed unseen, even one lingering in its mouth; fighters docked on the carrier that opened it; ships the gate opened its
  departure for. Its sweeps spare them.
- **Deadly walls** (`VortexWalls`, one per World; the kernel is `native/src/vortex_walls.rs`). While a vortex stands, its wall destroys whoever flies through it, from inside or
  outside, the player and computer pilots, at a gate and at a ship's own point (`HitInfo.CAUSE_VORTEX`). Every tick the core takes each ship's way since the last one, in the vortex's
  frame, against the wall as it is drawn (`VortexShape.wall_m`), so no speed skips it; a wall that opens or folds over a ship does not count, nor a ship put elsewhere. A hull over 40 m
  is followed at its bow and stern too. The mouth is open. Let off are a ship in its passage, one the jump's autopilot flies, and a computer pilot on its way in through its own vortex
  (counted). A docked craft is out of play. Missiles and bolts pass. Provider `vortex_walls`; `test_vortex_walls`.
- **AI keep-out (M8-T17, maintainer 2026-11-20).** From a vortex's announcement until it folds, every AI pilot but its spared ships
  treats a capsule round its axis (mouth to base, the mouth's larger semi-axis plus 300 m) as no-go: inside it leaves at once, coming
  in too fast it stops short, a wish through it is turned round it. Per think in the native brains (`keep_out.rs`, after the
  avoidance filter in `Brain::think`), the volumes in universe positions so a rebase never moves them; `VortexKeepOuts` sends them
  (`ScsBrains.set_keep_outs`) only when a vortex opens, folds, spares a ship or drifts. A ship that has come out keeps out of the funnel alone, up to the mouth's plane
  and its rim (`volume_behind`, a volume with a flat end). A carrier launches nobody while a funnel carries it. Provider `keep_out`.
- **The player's wing at a jump (M8-T17, maintainer 2026-11-20; `GateWingJump`).** Whatever their order (Q355) the
  wingmen form up, say so in one line, have that order again after the jump, and are spared by the departure vortex, sent in by the gate once the player is in the funnel, taken away in the black (a
  straggler within 4 km too) and burst out of the arrival beside the player. An order to fight given during the jump
  calls the followers off. The fighters of a carrier the player flies follow it the same way (`GateCrewJump`): called up, in its group after it, out of the arrival round it;
  one too far off to follow stays, unhurt. Allied warships do not follow the player through a gate. Other flights only keep clear.
  Maintainer, 2026-11-20: the departure vortex is held open for them. Followers whose run to the mouth, at their own run-in speed, ends within
  `follow_window_s` (20 s, data/jump/player_jump.json) of the player's as the run-in starts ask the gate's traffic control with
  the player as one group (M10-T115, Q11), paced to cross the mouth `follow_trail_s` (3 s) after the player and
  `follow_spacing_s` (1.5 s) apart (with an arrival through first, the pace counts the time it takes, and the followers keep
  their line-up held short instead of the holding row; only the departure vortex is held for them); the others stay (`JumpVortex.unspare`, and the wing breaks off while the player is away,
  `Wing.leader_away`, so nobody flies formation on the hidden player behind the gate). At the ring flash's peak
  `GateJump` cuts to `HOLD` (no black; never past `follow_hold_max_s`, 20 s): `hold` takes from data/jump/gate_shots.json watch
  the follower nearest the mouth (actor `wingman`), chosen by the moment (`exterior` outside the gate first on a new angle
  from the mouth's last take, else `beside_pair`, Q154; then `beside_pair`, `long_lens` or `wing_trail` by the next one's
  distance; Q161: always 300 m or more from every wingman, no wingman's hull over 5% of the picture's height,
  `GateShotPool.HOLD_WINGMAN_*`), until the last is through; the vortex folds behind it and its closing sweep comes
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
  or running (`Jumpgate.arrival_first`) no departing ship lines up: everybody waits in its place (the line at a gate, below),
  and the first in line goes once the arrival is through. Only a player already cleared, or a capital that has the way and is within
  `LINE_UP_ZONE_M`, goes before it, and an arrival waits up to 120 s for a waiting capital to leave the axis. Departure goes first
  (M9.6 Q12): an arrival asked for does not open while a departure within `LINE_UP_ZONE_M`, its course meeting the plane
  inside the mouth, can no longer stop short of the plane at its speed and braking (`GateDepartureOrder`,
  `GateLineUp.stop_speed_mps` at the planning margin); it waits for that ship to go through, at most the ship's time to the
  plane plus its swallow, so it is not flown into the forming vortex. A running arrival is not stopped for one, and the
  player's own arrival (coming back through the gate, in the black) is never held. A ship the gate
  flies in, and the player from its jump's start to its end, does not collide with the gate's own arms (a jump asked at speed
  from the side flew the player into the far arm). The computer's pilots and captains steer round the arms all the same
  ([pilot-kernels.md](../native-core/pilot-kernels.md), "The arms of a jumpgate"). A follower that cannot stop short of the mouth when its hold is called off
  goes through with the player. On respawn the player's wing drops any jump state and flies back to its slots round the player
  (`WingDirector.regroup`: no teleport).
- **The gate's traffic control lines up departing AI ships (M8-T17; line-up M9.6-T14, Q10; M10-T115, T116).** Every gate
  user asks the gate's `TrafficControl` (`Jumpgate.traffic`, rules `GateTraffic`) and nothing else hands a ship to a gate
  (`test_traffic_control.gd` greps `src/` for it): `ask_departure` for a group leaving (its leader first, a lone ship a group
  of one), `ask_arrivals` for a group coming out of one opening, `join` and `join_arrival` for a group gathered over a tick.
  The groups: the player's jump with its followers; a station traffic civilian (a group of one); an encounter event's ships,
  one group each way; a mission script's spawns or departures made in one tick; a station raid's raiders (one arrival); a
  liner; a fleeing carrier with its craft; a native capital withdrawing; the transit console's and the bench's ships. A
  group's opening is held at most `GateJump.FOLLOW_WINDOW_S` (20 s) past its leader's crossing (Q11): a member still out then
  goes through a later opening, or, asked with `on_stay` (a carrier's craft), is told `STAY` and let go. A group's ships
  asked without a lane get their own (`GateTraffic.group_lane`: the first on the axis, the others on alternating sides, 70 m apart or,
  for wide hulls, as far as two of them need side by side), so ships going through together never share a line. A ship asked through
  is kept out of the low-attention tier until it is let go, and one the tier parked before it asked is brought back at once,
  so a departure is never lost to parking. A ship that is a `Ship` with an AI pilot (fighters and civilians;
  capitals have their own helm, the player its autopilot) is told to line up once it is in front within `LINE_UP_ZONE_M`
  (a follower paced to trail the player from anywhere; one that flies across the axis too fast to straighten out,
  `GateLineUp.straightens_out`, from as far out as it needs to stop), and from then on wherever it drifts: the control writes a lane
  order, `TrafficCenter` hands every order to the native brains, and the pilot flies it in the brains' job one tick behind,
  its own behaviours paused (`native/src/lane_run.rs`, the same maths the player's `GateAutopilot` calls through
  `ScsLaneRun`). `GateLineUp` lines it up onto its lane at a join point 1 200 m ahead of it and no nearer the mouth than 300 m,
  arriving no faster across the lane than `GateLineUp.mouth_brake_mps` (`arrival_mps`) and, unless it is already heading in
  along its lane (`GateLineUp.flows_in`), no faster than it could still stop at that last join point
  (`GateLineUp.stop_speed_mps`, its turn counted). At that last join point beside its lane it latches onto the
  run-in at any sideways drift, and the run-in (`GateAutopilot.follow_axis`) brakes the drift: a sideways-speed cap there
  left fast ships circling the point. A ship that flies into the mouth and can no longer stop short of the plane latches as it is
  (`goes_through`): the line-up would only turn a heavy hull's nose off the axis. The mouth guard, `GateLineUp.brakes_inside_mouth`, keeps a latch only while braking the
  drift (`GateLineUp.stop_m`: its RCS or retros while it turns, a quarter turn at the hull's turn rate, then its mains)
  leaves the ship inside the mouth's `fit`. The run-in reaches the plane no sooner than the vortex can take it, and creeps in
  and holds short of it (`GateAutopilot.WAIT_SHORT_M`) while the vortex is closing, or shut with the ship near enough to open
  it. A departing ship that still crosses the plane near the gate (within `LINE_UP_ZONE_M`) without being swallowed, lined up
  or held back, counts in `Jumpgate.missed` and goes to the back of the line; one with an AI pilot is lined up from then on: it goes out
  past the arms behind the gate, round to the front out there and in again, never back through the mouth (its own route
  ends past the plane). The player and capitals get no lane order; their helm brings them round.
- **The line at a gate: one group at a time (M10-T217).** Of all who leave through a gate, one group has the way in, from its place
  to the mouth; everybody else waits clear of it (`GateLine`, asked by `GateTraffic`).
  - *The order.* A group is in line from when it has asked and one of its ships is within 6 km (its stopping distance on top); the
    player from when it asks. So a ship that asked from far off does not hold up those already here. Nobody is put ahead, but for a
    ship that can no longer stop short of the plane, however far out, while nobody has the way (`GateDepartureOrder.committed`, Q12).
  - *The way.* The first in line is cleared (`has_way`) once the ship before is through and no hull is near its path, its turn onto the axis
    included, by the sizes of both hulls. Capitals, the player, civilians, and all who asked count as in the way; a fighter on its own pilot
    does not. A ship more than 3 km behind the
    first of its group takes a turn of its own later. A group on its own helm is also not cleared into a vortex that is still open for the one before: it could not stop if that folds.
  - *Waiting.* Each ship has a place of its own, kept until it is cleared (`place_of`): beside the approach, at least 1.3 km off the axis and
    1.5 km in front of the plane, far enough from every other place, hull, and way in for both hulls' reach, and where possible reached
    without meeting anybody (a small ship rather takes one of the 12 nearest and dodges). AI pilots fly there on their lane order (`lane_run::hold`: they stop there on their retros, or turn about for their mains as early as the hull's own
    turn needs, whichever stops them, `stopping.rs`),
    capitals, liners, and fleeing carriers on their helm by the gate, the player's ship by `GatePlayerLine`.
  - *Small ships keep off each other.* A ship on a lane order dodges the others as its own pilot would (`lane_run::keep_clear`, the same `avoid` kernel, big hulls left
    out): on its way to its place, while it lines up, and on its run-in; only one paced to its leader keeps its line.
    Two arrivals through one opening come out 4 s apart (`ARRIVAL_GAP_S`), all asked in the same instant (a raid) together, and the gate does not open for one while a civilian lies in front of it (`way_out_taken`, 2 minutes at most).
  - *Giving it up.* A ship that misses, or takes longer than 120 s and its distance at 30 m/s, goes to the back of the line, without the
    rest of its group, and round the outside of the arms.
  - *Big ships* keep a lane of their own, clear of the small ships' (`BigLane`, in the gate's frame): warships 2.4 km above the axis, liners 1.5 km below it (or
    above it, for a spot over the docking lane), at up to 100 m/s far out and down a slope of 1 in 3 onto the axis 3.5 km before the plane, so they come to the mouth
    already in line. They are in line from 18 km on, though ships behind them still go until they are within 13 km, and have the last 10 km to themselves. One that comes out has an opening of its own, asked for with its
    way out (`ask_big_arrival`): it waits until that is clear of small ships, 2 minutes at most, and nobody comes out after it before it is 3 km on. A waiting one
    stands above or below the row. `on_leaving` tells the asker 25 s before it crosses the plane.
  - *Room round a hull* (`HullRoom`): a big ship that is told what to fly (by the gate, a fleet on its way to its places, one that passes, a liner) looks 60 s ahead over
    the civilians, the player, and other big ships within 7 km. It slows down for one ahead, slides off one alongside, and begins no turn that would sweep its bow or
    stern through one. Civilians it would meet are told to fly out of its way and wait (`StandAside`, the control `clear way` in `atc`), but for those a gate or the
    station flies already and those with an enemy near. A wreck makes no room (`FleetGroup.is_in_the_way`): it slides past one ahead, across the
    wreck's keel, and off one that bars its turn. A gathering fleet's own ships are left out (their ways are planned together), and a warship in a fight
    flies by its brain and is not held by this.
  - *The player* joins the line when the jump starts. The prompt line reads `GATE: HOLD, 2 AHEAD`, `GATE: HOLD, YOU ARE NEXT`, then
    `GATE: CLEARED TO JUMP`; from then on nobody overtakes it, and its way has no time limit (the jump has its own). It can give up while it
    waits; the skip is offered once it is cleared, not past the others. Nobody is cleared until it has come back out.
  - *The vortex stays open for a heavy ship that starts from rest.* One held short of the plane opens the vortex and then needs longer to
    roll in than the lead allows; the gate keeps it open for that ship up to 40 s (`GateTraffic.OPEN_FOR_S`, `GateFacing.slow_from_rest`). It
    folded before, and the ship crossed unswallowed.
- **The jump facing (M9.6 Q14, maintainer 2026-12-12).** Every ship crosses the gate's plane with its jump-facing axis
  within 5 degrees of the gate's axis (`GateFacing.JUMP_FACING_DEG`): the nose, or the tail for a hull listed under
  `jump_facing.reverse` in `data/capitals/capitals.json` (the Vorlons go through tail first; `CapitalData.jump_reverse`,
  `GateFacing.jump_axis`). The run-in (`GateAutopilot.follow_axis`, the player's `run_in`, the gate's
  `GateLineUp.run_in_command`, the funnel) holds that axis on the gate's whatever it burns: the mains or retros push along
  the axis and the RCS slides the ship onto it, never faster sideways than the RCS alone can brake before the axis
  (`GateFacing.lateral_pull`: a Saturn 8 pulled at 60 m/s overshot and drifted out of the mouth); it never flips onto the
  velocity error. The line-up flies every thruster (`all_axes`) and, in front of the gate with only a small change left,
  holds the jump axis on the gate's too, so a ship reaches its lane already facing through. A ship coming down the route
  already heading into the mouth latches as it is (`GateLineUp.heads_into_mouth`), and the mouth guard
  (`brakes_inside_mouth`) counts the RCS alone, since the run-in never turns the mains onto the drift. The gate takes a ship
  only inside the mouth with its axis within 5 degrees; anything else crossing is a miss and goes round. Until the axis is
  within 3 degrees the run-in is no faster than lets the ship finish its turn before the plane (`GateFacing.turn_s`: the
  turn at its slower pitch or yaw rate and the face loop's settling, with a margin) and no faster than it could still stop
  150 m short of the plane (`GateFacing.run_in_cap_mps`), so a ship that cannot be in line holds short and turns rather than
  cross off the axis. The gate opens its vortex for a departure only once that ship is ready and due
  (`GateFacing.lined_up_to_open`, `due_to_open`): within 5 degrees, latched onto its lane (a ship the gate flies) or inside
  the mouth (the player, a capital), within `DEPARTURE_OPEN_M`, and due: at the plane, on its mains up to the run-in's
  speed, within the opening lead plus 2 s, or held short and all but stopped within 650 m; a ship in line does not creep, so
  it is through within the open time instead of holding the vortex open while it crawls in. A ship latched far off its lane
  runs in no faster than its RCS can bring it onto the lane (`GateFacing.onto_lane_cap_mps`). A capital on its own helm
  flies the same course on its final leg (`GateFacing.helm_course`: the liner on the axis, a fleeing carrier on its run-in,
  within `LINE_UP_ZONE_M` only). A native capital withdrawing through the gate is flown by the control on its helm
  (`cruise_mps` in its entry; `CapitalShip.set_course` holds its brain's helm): round the gate to the axis in front
  (`CarrierTactics.gate_run_target`), then in on `GateFacing.helm_course`. Told `HOLD`, the withdrawing capital, the liner, and a
  fleeing carrier wait in their places off the axis. Such a hull's side
  thrusters are weak (the Nova's give 0.1 m/s^2, its mains 2), so it turns its bow onto a sideways drift and burns it off on its
  mains (`GateFacing.helm_heading`): on the way round for any drift its side thrusters need more than 30 s for; on the run-in only
  for one that would carry it out of the clear part of the mouth (`clear_m`: 70 % of the room between hull and rim), and only with
  the time to turn there and back before the plane (the liner has not: it slides). It slows for the turn onto the axis early
  enough to come about and brake (`turn_in_mps`), and once running in it is not sent round again while it still fits the mouth
  (`running_in` in its entry): turning beside the gate swings the hull into the arms. Getting into line has no time limit (Q14 supersedes Q10's bounds): a slow turner takes
  minutes; only the open time and the 20 s hold for followers are timed. Every hull's run-in turn is checked in
  `test_gate_facing.gd`; `test_gate_line_up_hulls.gd` flies one hull per turn-rate class.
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
