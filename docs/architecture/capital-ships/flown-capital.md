# A capital the player flies

Part of [Factions and capital ships](../capital-ships.md).

### §22.18 The pilot's seat in a capital (T168, Q195)

Free flight offers every finished capital (`FreeFlightShips.SHIPS`); the capital test cruiser stays out.

```
src/capital/flown_capital.gd      FlownCapital, a Ship with no hull of its own that rides a real CapitalShip
src/capital/capital_flight.gd     flies a piloted capital on its pilot's command in place of its helm's
src/capital/flown_weapons.gd      FlownWeapons: which mount fires in which mode of the trigger
src/capital/collapser_aim.gd      CollapserAim: which opening the battlecrab's collapser is fired at, or why it cannot be
native/src/on_trigger.rs          a mount's place on the trigger, for the guns, the beams and the mine layers; the pilot's FireOrder
src/capital/own_ship_orders.gd    OwnShipOrders (Main's child): "Your ship" in the comms menu, `shipcmd`, `own_ship`
src/capital/capital_page.gd       CapitalPage, the rings of orders for the ship they are given
src/capital/wing_page.gd          WingPage, the wings' rings and what the HUD and they read of a wing
src/capital/turret_orders.gd      TurretOrders: the order each ship's turrets are under
src/capital/capital_status.gd     CapitalStatus: the HUD's rows for the ship flown
src/capital/own_jump_point.gd     OwnJumpPoint (OwnShipOrders' child): the ship's own jump point, opened, flown through or closed
src/capital/own_fade.gd           OwnFade (OwnShipOrders' child): the same for a ship that fades instead
src/capital/own_jump_course.gd    OwnJumpCourse: where it opens for a ship that drifts, and when its course leads in
src/capital/own_jump_mark.gd      OwnJumpMark: that point as the pilot's selected target
src/capital/own_jump_wing.gd      OwnJumpWing: the fighters that go along and come out with it
src/capital/own_jump_shots.gd     OwnJumpShots: the takes outside the point, going in and coming out
src/game/game_services.gd         build_player builds the seat for a capital's type
```

- **The seat.** Everything that holds the player's ship is typed on `Ship` (input, camera, HUD, docking, change of ship), so the
  player sits in a `Ship` that is frozen, has no shape and no layer, and copies the capital's pose and velocities first thing every
  tick. The capital beside it in the World is the body the game fights: flight step, sections, turrets, damage, break-up. What asks
  about the *body* (a radar's own ship, the wireframe, who fired a shot, what an AI hunts) uses `Ship.flown_body()`: the capital,
  or the ship itself for any other hull.
- **Flight.** `CapitalFlight` asks the seat for `flight_command_now` and runs the capital's own thrusters on it through the same
  native step, flight assist and all. `set_course` holds its brain: it never steers, withdraws or jumps, and only names targets
  for the weapons that aim themselves.
- **Moving it.** `reset_to` puts the capital at a pose at rest; a velocity written to the seat is handed to the capital on the next
  tick; a velocity rebase reaches both (`frame_boost`).
- **Lights.** The seat's switch (key 5) is the capital's (`CapitalLights`): every outside light of the hull goes out, and its own fighters'.
- **Weak retros.** A hull with no real retros has a tenth of its mains' push as maneuvering thrust (`pod_retro_thrust`). Below
  `CapitalPropulsion.RETRO_BRAKE_SHARE` it is *weak*: an AI's helm turns round to brake just when it did without,
  and the retros push only while it does (`weak_retros` in `native/src/capital_helm.rs`); in gun range it keeps its bow and brakes on them alone
  ([§22.10](brain.md)). The pilot has them at any time.
- **Weapons.** `FlownWeapons` (`src/capital/flown_weapons.gd`) sorts the hull's mounts into modes of one trigger, and the weapon
  button cycles the modes the hull has: **guns** that cannot swing past `LOCKED_SWING_DEG` or that the loadout puts there though they turn (`on_trigger`: the Shadow scout's and the G'Quan's, laid on the
  selected target or its picked part inside the gun's cone, straight ahead outside it; the HUD says `IN ARC` or `OUT OF ARC`), **beams** whose emitter faces the bow (never a small one against fighters),
  **missiles** and torpedoes, **mines**, the **big gun** that takes all of the ship's power ([§22.33](big-gun-and-folding-turrets.md)). Every other mount picks its targets and fires by itself. When the ship joins, each trigger
  mount is told its mode on the native rows (`set_mount_trigger`, `set_beam_trigger`, `set_layer_trigger`); then the seat hands
  them the trigger and the selected target every tick (`pull_trigger`; the beams: `aim_trigger`, `switch_trigger`). `native/src/on_trigger.rs` is the shared state, with the
  guns' part in `capital_gun_kernels/piloted.rs`; an AI's mounts hold none and run as before.
- **A weapon knocked out** (`FlownWeapons.standing`, `watch`). The button skips a mode of which no mount works, and when the last one of the mode chosen
  is lost the next that works is chosen by itself: "GUNS OUT: BEAMS CHOSEN", or "NO WEAPON LEFT". A trigger held then must come up first. The charge
  bar's line says `GUNS  OUT` in red, `GUNS  1/2 LEFT` in amber, `BEAMS  NO POWER` with the reactor gone. Mended, a mode can be chosen again; with none
  left before, it is chosen by itself ("GUNS WORK AGAIN").
- **In turn or linked.** Guns a hull's loadout names `in_sequence` (the exiles' warship's plasma guns) fire one after the other,
  one shot every cycle over the number of them that work and are aboard, on the pilot's trigger and on a captain's, so each keeps its own
  rate. A held trigger runs through them and a tap fires the next one. The weapon button switches to **linked**, all together once all
  are loaded, and back, before it goes on to the hull's next mode; the HUD says `ALTERNATING` or `LINKED`. Neither way, nor a gun lost,
  left or back, loads a gun sooner. The gate is in the native rows (`capital_gun_kernels/turns.rs`), near and far.
- **One point** (Q413). Every gun and beam on the trigger, one that could swing or tilt too (but for the next bullet's), fires through one point on the bow's line, up and down
  as well as side to side: as far ahead as the selected target is away when the shots arrive (Q321, Q333, `Owner::pilots`, `crossing_kernels/pilots.rs`).
  Its own speed toward or away counts, smoothed over 0.3 s, its flight round the ship does not; the guns lead by their mean shot, and a beam is there at once.
  With no target, or one astern, all run parallel to the bow (but for a beam that swings that far, below). A pilot's shots have no spread, or neither would hold. Only the Shadow scout's gun and the G'Quan's, which lay themselves on the target, keep theirs. The lines close and open in
  0.3 s and slide between targets, and the HUD's sight stands on the point (`FlownWeapons.sight_point`), at the end of the shots' reach with none. A mount whose own hull stands in its line to the
  point, or whose arc does not reach it, stays parallel until it is clear: it still fires. An AI's guns keep their spread and cross side to side only
  ([§22.7](weapons.md)). `test_flown_aim` measures the shots in flight.
- **A beam that swings** (Q438; `swinging_beams` in a hull's loadout, `Beam::swings`): every battlecrab's, every Vorlon ship's and the G'Quan's. On the trigger it turns, at its
  own turn rate, onto the selected target itself, astern too, while that is inside the mount's own arc and not behind its own hull; else, and with
  none selected, it runs parallel to the bow. The sight stands on its line, as far away as the target. **A new ship needs one entry:** in its row of
  `data/capitals/loadouts.json`, `"swinging_beams": ["<weapon id>"]`. The arc comes from the mount (`arc_half_deg`) or its weapon; a mount
  locked ahead has none and is left as it is, unless its hull's `aim_cones` give it one. The Vorlon fighter's lance is a gun, not a mount: on the pilot's trigger
  it swings to the selected target within `WeaponSpec.pilot_swing_deg` (15 degrees) of the nose, else it goes straight ahead (Q444, `PulseCannon.swing_to`,
  `TargetingController.aim_point`). The computer's fighters keep it on the nose.
- **A burst is a store of shots** (Q745; `capital_gun_kernels/charged.rs`). A gun that fires bursts on the trigger has its burst's shots in
  store. Each shot takes its share as it leaves, and the store fills by one every `cycle_s` / `burst_shots`, so a full burst costs what it did and the damage a second stays. A
  press fires what is there: all three, or two, or one; with less than one, nothing. A trigger held down waits for the whole burst each time. The
  HUD's bar falls a step a shot, and its guns count as ready with one in store (`FlownWeapons.has_a_shot`). It is one rule for every hull: the Hyperion, Omega,
  Nova, Avioki, Stormfalcon, and both Vorchans. All barrels of a mount fire together as one shot. A computer's guns keep their bursts and pauses. `test_shot_power`.
- **Launchers and mines.** A launcher on
  the trigger has no arc and no range (`capital_gun_kernels/launchers.rs`, `launch_piloted`): its round leaves clear of its own hull,
  comes about at its own turn rate onto a selected enemy, wherever that lies, and with none (or a friend) onto the bow. An AI's launchers
  keep both. A ship's launchers of one weapon fire as one: a press is one round from the next loaded tube, however
  long it is held, `press_apart_s` after the last at the soonest (quicker presses are kept), so quick ones empty every tube; tubes and stock are
  [§22.7](weapons.md)'s. In this mode the HUD's bar says `MISSILES  3/4  37 LEFT` (tubes loaded, tubes standing, rounds left, `FlownWeapons.tubes`), `EMPTY` or
  `TUBES LOST`, and fills up for the next tube. A mine drop needs nobody; every mine drops astern. The HUD's charge bar shows the mode and how ready its mounts are; state provider
  `flown_weapons`.
- **The collapser** (Q427, every size of the battlecrab; [§19.16](../world/vortex-traffic.md) "Shot down from outside") is a mode of its own, no mount of the rows. The pilot selects a
  ship, never an opening. A press fires at the opening that ship is in or goes to (`CollapserAim.opening_of`): the point it was sent into, whoever opened it, its own, or the
  vortex of the gate whose line it stands in. Any ship will do, a friend's too, as for every weapon on the trigger; the rest is `JumpCollapser.fire_at`'s rules. While it is chosen the HUD row COLLAPSER reads READY with
  what it hits and how far off, or why not: NO TARGET, TARGET USES NO JUMP POINT, GATE NOT OPEN, ALREADY HIT, OUT OF REACH, CLOSES TOO SOON (a captain holds
  that shot too), CANNOT FIRE NOW, RECHARGES.
- **The mass driver** (`Mode.DRIVER`) is a mode of its own too, no mount of the rows: a press begins a shot at the planet ahead ([§22.37](mass-driver.md)).
- **Beams go on with a press and off with the next** (Q323, every capital a player flies). `CombatCommand.fire_pressed` is the press.
  Each beam on the trigger holds a `charge` in the rows (`beam_kernels/burning.rs`) and lights at once on any charge at all; empty,
  it goes off until a new press. A full charge does one cycle's damage, drawn as a steady beam, over **5 s, the longest any
  beam burns** (Q344, `BEAM_MAX_ON_S`; a quick emitter's over 5/6 of its cycle). Off it fills in the rest of the cycle, so no way of switching does more
  than holding the trigger did. A change of mode, `set_away`, a respawn, a lost mount and controls out of the pilot's hands
  (`CombatCommand.let_go`: a jump, a dock, a cinematic, a mission's lock) switch them off; a button held all through that is no press. The
  pause menu only freezes them. A small craft's lance fires one beam a press and is never switched
  ([§15.17](../combat/fight-readouts.md)). The HUD's charge bar reads BEAMS ON or OFF (`HudFrame.charge_text`). An AI's beams have no trigger: the White Star's is held, the others run as before.
- **Tap to fire, hold to shield** (Q442, Q443, Q444; every Vorlon ship a player flies, the light fighter too). The trigger is a `TapHold` in `InputAdapter`, with the
  time of the other tap-and-hold buttons (`target_hold_s`). It gives `CombatCommand.fire_tapped` (one tick, as the button comes up) and `fire_held` (from that time
  on until it comes up). A hull whose beams meet (`FlownWeapons.taps()`) switches its beam on the tap in place of the press; a lance with a
  `beam_gather_width_m` fires its one shot on it.
  Held, the green beams stand and the shield with them (`FlownWeapons.hold_shield`, `PulseCannon.holds_gather`), a burning main beam goes off first, and letting go
  never fires. It costs no charge: the beam fills meanwhile. The hull does not heal. The HUD's charge line reads SHIELD UP (`HudInput.shield_up`). Controls out of the
  pilot's hands let the shield down. The computer's captains raise theirs as before ([§22.31](posed-parts.md)). Tests: `test_tap_hold`, `test_vorlon_trigger`.
- **An AI's held beams** (Q356; `held_beams` in a hull's loadout, `Beam::holds`): the White Star's neutron laser alone. By itself it burns the
  same charge, 5 s and one cycle's damage, so it lands what its pulses did. It lights when full and on its target. It goes off when the charge
  is used up, the target is lost or has been out of its line for 0.25 s (`GAP_S`: a gap in an open hull does not cut it), a friend is in the
  line, or its fire is ceased; it keeps what is left and lights again once full. Every other AI beam fires as its kind says ([§22.6](weapons.md)): a pulse a
  cycle, or `beam_on_s` whatever the target does. Tests: Rust `beam_kernels/tests/holding.rs`, `test_isa_whitestar`, `test_beam_threads`.
- **Its orders** (Q207). The comms menu opens on "Your ship" with one entry per system the hull has (`CapitalPage.systems`), and the
  selected station or ally as the last. An entry's payload names its ship, so an ally or a fleet can use the same rings. No button of its own: Y and G stay free for a fleet menu.
- **Turret orders** (`TurretOrders`) go to every gun and beam that fires by itself, as one group, the Omega's aft beams
  included (Q204); a hull with none shows no TURRETS. Interceptors and what is on the trigger never take them.
  - *On my target* follows the selected hostile and the part picked on it, live, through the ship's brain as an ally's attack order does
    (`capital_set_orders`). `FireOrder.on_target` makes every weapon it bears on leave its own target for it: a ready beam at once, an anti-fighter
    gun a warship only while no fighter is in its reach; `on_part` has the light guns aim at the picked part too. What it
    does not bear on, and everything while no hostile is selected, picks its own.
  - *Cease fire* is `FireOrder.cease` in the gun, beam and far-fire kernels: targets are still picked and followed, no shot begins, a burst already begun
    finishes, a beam goes off at once and recharges.
  - *At will* is no order. The kernels' default `FireOrder` changes nothing, so an AI's ship runs as before.
  - An order lasts through a gate jump and ends with another, a respawn (`Main.respawn`) or a change of ship.
  - A respawn first clears the wrecks around the start (`CapitalWrecks.clear_round`), or the ship's own last one would ram it to death.
  - Console: `shipcmd turrets target|cease|will`, provider `own_ship`.
- **Mines** ([weapons.md](weapons.md) §22.9 "Safe mines"). MINES, on a hull that lays some, is one press: it makes every mine the ship
  laid safe, or live when all of them are safe, and says which and how many; with none laid it decides for those to come. A respawn or a
  change of ship leaves the mines as they are. Console: `shipcmd mines safe|live`, `own_ship.mines`.
- **Wings** (`WingPage`; the orders themselves are [A carrier's wings](carrier-wings.md) §22.19). WINGS, on a hull that has fighters: every
  wing at once or one by its callsign, then the order. A hull with one wing skips that ring, a lost wing
  leaves it, and wings past a full ring stand behind MORE.
  - A wing out: ATTACK (the hostile selected, followed live), FORM UP, AT WILL, DEFEND SHIP, RECALL. One aboard is launched straight into
    DEFEND SHIP, ATTACK or AT WILL.
  - ALL WINGS orders them all, or launches them all with none out. While some are aboard it reads ALL LAUNCHED WINGS, orders those that
    are out and has LAUNCH for the others, to defend the ship.
  - The wing keys 1 to 4 and 6 give the same five to all wings that are out (`OwnShipOrders.wing_keys`), and launch nobody; 7 and 8 do nothing
    here. In any other ship the keys and the ring are the player's own wing's.
  - Console: `shipcmd wings attack|form|will|defend|recall|launch [wing]`, `own_ship.wings`.
- **Jump point** (`OwnJumpPoint`; size, time and what it does to ships: [§19.16](../world/vortex-traffic.md)). JUMP POINT, only on a hull
  that opens one (`can_open_jump_point`), is one press: the point opens at the hull's own mark ahead of the bow, where a computer captain's does,
  becomes the selected target (`OwnJumpMark`), and the autopilot flies in at once, the wings behind it. While the drive charges the entry shows the seconds left.
  - *Called* (`OwnJumpCall`, [§22.29](retreat.md) "Calling the jump"). With fighters out that are not in their places yet, or an ally coming, the press calls the jump first: the
    fighters form up whatever their orders, the helm stays free, and the point opens by itself once all are close, after 90 s at most for fighters (`CarrierLeave.wait_s`) and 20 s
    for allies. The HUD row and the menu show CALLED and who is close. Pressed again it opens at once; CLOSE IT calls it off, the drive's charge kept.
  - *Asteroid fields* (`JumpFields.refusal`). In a field, or with one where the point would form, the press opens none and says why. Called already, the point waits until there is room.
  - *Allies* (`OwnJumpEscort`) go in on their own lanes, are out of play while the ship is away, and come out beside it, under their own orders again. One that was retreating does not come back.
  - *Staying.* Holding X (pad X, Tab, Mouse 4) calls the way in off, as on the way to a jumpgate. The helm is free, the wings form up beside the ship, and
    the point stays open and selected for as long as the drive holds it: a hold of X on it goes in after all, as does GO THROUGH in the menu, which also has CLOSE IT. It is no
    target once nothing turns the ship back.
  - *Open.* An order given to a wing meanwhile is the one it goes back to. The drive holds the point 20 to 30 s, by hull (`JumpRun.hold_most_s`,
    [§22.29](retreat.md)), a little longer only while the bow is in the mouth. Fighters far off cannot form up in that time: that is what the call is for. Its hold range leaves the
    ship at least `ROOM_M` (1 km) to drift; the HUD warns with 40 % of that left, or 10 s before it is lost.
    Past the range the point collapses. A gate jump, a docking or a mission that takes the controls closes it.
  - *In time* (`OwnJumpCourse`). A heavy hull takes minutes to stop a sideways drift, so the point opens to the side by as much as the drift will carry the ship on its way (half
    the way ahead at most), and the ship runs in as soon as its course leads through the middle of the mouth, turning or not. All from the hull's own figures.
  - *Through.* GO THROUGH flies the ship in (`GateHullRun`, the drive throwing it forward: the jump run), or the pilot does by hand. Holding X gives the controls back until
    `CarrierLeave.TURN_S` (4 s) before the mouth; from then on nothing turns the ship, and only then do the fighters follow, so none flies into
    a point its ship never enters. A skips the takes; fighters that would have made it come along.
  - *Behind it.* The view stays outside until the last fighter on its way is through or left, `HOLD_MOST_S` (30 s) at most. Then black, and the
    ship comes out where it went in, facing the other way, with those that followed (for now, Q207). Those left behind fly on, clear of
    the mouth. While the chase camera looks at the ship through the funnel, its walls are drawn thinner (`behind_alpha`), the band round
    the mouth less so (`rim_alpha`); from anywhere else it is as solid as ever (`VortexVeil`, `JumpVortex.veil`; a gate's vortex too).
    The drive charged on the way, so opening the point out drains it again.
    The takes (`OwnJumpShots`) go by what the ship does: aimed at it down in the funnel, then, from 0.7 s before its stern leaves the mouth, a still one from the side that
    holds the mouth and its whole way as normal space slows it, from the sunny side when there is time to choose; the last stands ahead of where it comes to its cruise. The hull is
    never cut off (`test_coming_out_shots`).
  - *For a mission*: the signals `went_through` (in hyperspace) and `came_back`.
  - Console: `shipcmd jump open|go|close`, `own_ship.jump`, `own_ship.jumps`; the abort is `autopilot`'s, kind `jump_point`.
- **Fading** (`OwnFade`; the fade itself and its rules are [§22.27](phase-transit.md)). FADE TO HYPERSPACE stands where JUMP POINT does, on a hull that fades: the battlecrabs and the scout.
  - *One press.* It waits for none of its fighters and calls none. (A hull whose `wait_s` is not 0 would call them first: FADE TO HYPERSPACE CALLED, GO NOW, CALL IT OFF.)
    The ship gets away: it fades once it moves away from the nearest enemy warship within 20 km at
    35 m/s, at the latest after 25 s, and at once with none near. The pilot flies all that time, and the same press calls it off.
  - *Fading* takes 3 s. Nothing stops it, nobody flies or fires the ship, and nothing can hit it once it is half faded. Fighters within 1 500 m fade with it and are aboard.
  - *Back*, as by the own jump point: a moment of black, then it fades in where it went, facing the other way, at a carrier's speed (moved up when something stands there now).
    Fighters farther off fly on and are still its own; lost ones grow again, one in five minutes, and its rows count them. There is no drive, so it may fade again at once.
  - A respawn ends it at any moment. For a mission: the signals `went_through` and `came_back`. Console: `shipcmd fade out|stay`, `own_ship.fade`.
- **The hold** of the mining transport ([§22.31](posed-parts.md)). HOLD is one press: open it, or close it. Fire does the same, one press
  each way, and the HUD names it (`OwnShipOrders.hold_prompt`) while the ship lies still or the hold is open.
  While the hold moves the chase camera swings to the ship's port side (`HoldView`, `CameraAside`), 3 s each way, and stands behind the ship again once it
  stops. The pilot who steers, looks round or presses the view button has the view back at once, until the hold moves again. It opens once the ship lies still, no fight is on and no craft
  docks, and the ship cannot fly or jump until it is shut again. Console: `shipcmd hold open|close`, `own_ship.hold`.
- **On the HUD** (`CapitalStatus`), in the wing roster's place at the top left: TURRETS with a bar of what still works, the order, and how many of
  those working hold a target (at will, ENGAGED) or the selected one (on my target, BEARING), named MAIN WEAPON and just ENGAGED or not where they are one gun (`TurretOrders.one_weapon`: the Xill); INTERCEPTORS with its bar and ON;
  one row a wing: its name ("DELTA WING", Q738), a bar of what is left of its full strength and what it does (ABOARD, LAUNCHING 5 OF 12, its order, FORMING UP 5 OF 8, RECALLED 3 OF 11, LOST);
  MINES, once some are laid, with their number, a bar of the most it may have out, and how many are live, arming (not live yet) and safe;
  JUMP POINT, while one is open (the seconds left, fighters formed or coming home) or the drive charges (DRIVE and the seconds);
  FADE TO HYPERSPACE, while the ship fades or is about to; HOLD, amber, unless it is shut and stays so (WAITS and what for, OPENING, OPEN CANNOT FLY, CLOSING);
  COLLAPSER, while a battlecrab's shot into a jump point is the weapon chosen or recharges.
  Amber: a cease fire, an order on a target with no hostile selected or, for a wing, one out of its reach (WAITS FOR), safe mines, a jump point
  about to be lost (COLLAPSES IN, m) or in its last seconds. Red and DOWN: none works; red and LOST: a wing with none left. A hull has a row only for what it has, and
  a fighter none. The counts are the native rows' own (`standing` in `capital_gun_rows.rs` and `beam_rows.rs`), read every
  `OwnShipOrders.STATUS_EVERY_S` and at once after an order. A new system adds one more `{label, share, bar, state, state_color, down}` to
  `CapitalStatus.rows`; `test_hud_text_overlap` holds the room for all of them. A line under the status line
  confirms each order for `NOTICE_S`. Console: `shipcmd status`, `own_ship.status`.
- **A jump stops the launches** (Q737). `JumpLaunchStop.is_jumping` is the one place that says a jump of the player's is on: the gate's from its
  start (`GateJump.is_active`), the ship's own point from the call until it is through (not while the point stands open after an abort), a
  fade from its call. From then on whoever waits in a bay stays aboard, ready, and a launch order is refused: in the ship flown, hangar or
  racks, through its `LaunchStop`, and at Babylon 5 for the wing the player leads and those launched on his word (`LaunchWings.call_off`:
  everyone not on the rail yet; a wingman repaired aboard stays too). Once a jump the wings' rows say LAUNCH CANCELED: JUMPING for
  `SHOWN_S`, and the ship's captain or Control says it. The station's own defense launches on. Any other carrier asks the same
  `LaunchStop`, by its own jump (`CapitalHangar.jumping`), the player's allies among them. Over or called off, all of it is free again.
- **A freighter with guns in its pods** (EAS Jack-in-the-Box; `src/combat/own_gun_pods.gd`, `OwnGunPods`, OwnShipOrders' child). Not a capital but an
  ordinary `Ship`, so it flies, docks and is seen as the Saturn 4 it is; it has two entries under "Your ship": OPEN PODS or SHUT PODS, first in the
  ring, and TURRETS with a warship's three orders for all its guns. HUD rows: TURRETS, INTERCEPTORS, PODS. A change of ship or a respawn ends the
  orders. Console: `shipcmd pods open|shut`, `own_ship.pods`. The pods: [turrets](../combat/turrets-and-target-menu.md), "Guns that hide in cargo pods".
- **Where it starts.** Off Babylon 5's docking sphere, nose on the bay, as every hull too big for the bay (Q122), farther out by its
  own reach (`per_reach_m` in `data/station/docking.json`). A change of ship keeps the place, unless the new hull would stand in
  something solid (`FlownCapital.has_room`): then it starts there too.
- **Third person only.** `Ship.has_cockpit()` is false, so the camera button does nothing and the chase camera takes the hull's own
  `chase_anchor`, moved out along its line until the stern fills no more than 35 degrees (`CameraRig.fit_hull`). A fighter's view comes back with a fighter.
- **Loss.** Its damage is the capital's (`Combatant.damageable`). Disabled, it blows up at once: nobody is left to fly a hulk.
  `CapitalShip` draws its own break-up; the respawn brings the same hull back whole.
- **Jumping through a gate** (Q204). The gate's prompt, abort, skip and shots are every ship's (`JumpgateHost`), acting on
  `flown_body()`; while away the capital is parked as the low-attention tier parks one (`Ship.set_away`), damage and turrets kept.
  - *Does it fit?* `GateFit` (`src/props/gate_fit.gd`) measures the hull's cross-section, turning sections swept round, about its
    middle, against the mouth's ellipse less `MARGIN_M`; `"uses_gates": false` in `data/capitals/loadouts.json` rules gates out
    whatever the size. A hull refused by either is offered no jump, and the HUD says why while the gate is targeted
    (`TargetInteraction.ruled_out`, `JumpgateHost.hull_refusal`, `jump_refusal`).
  - *The way in* is `GateHullRun` (`src/props/gate_hull_run.gd`), since `GateAutopilot` counts on a fighter's thrust: the hull comes to
    rest on the axis first (its middle, not its origin), turning its mains onto the way only when that is quicker than sliding, and then
    runs in on its mains without stopping, so the vortex opens for it on time. If it still passes with no vortex open, the jump ends there.
  - *The takes* that ride with the ship stand off by its size (`GateShotPool.player_scale`), and film the run-in's last
    `HULL_SHOTS_S`. Control comes back once the stern is clear.
- **Its fighters** wait aboard for orders and fly as wings ([A carrier's wings](carrier-wings.md)): the hangar launches and recalls
  nothing by itself, but a badly hurt fighter comes home.
- **The raiders' strike carrier** has its fighters on racks outside the hull; flown by the player they are its hangar's wings too (`HangarRacks`).
- **Not offered:** docking.
- **Tests.** `test_flown_capital`, `test_flown_weapons`, `test_collapser_mode`, `test_collapser_aim`, `test_own_ship_orders`, `test_own_fade`, `test_own_hold`, `test_own_ship_status`, `test_own_ship_mines`, `test_own_ship_wings`, `test_own_jump_point`, `test_own_jump_rules`, `test_wing_page`, `test_capital_page`, `test_capital_status`, `test_turret_order_threads`, `test_flown_gate`, `test_gate_fit`, `test_gate_hull_run`, `test_free_flight_all_ships`, `test_docking_bay_launch` (every start clear of the traffic),
  `capital_helm::tests`.
