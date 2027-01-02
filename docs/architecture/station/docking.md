# Architecture: docking for repair and relaunch

Part of [Babylon 5 station](../station.md): docking for repair and relaunch (§21.1).

### §21.1 Docking for repair and relaunch (D82, T06)

```
src/world/docking_director.gd    DockingDirector (Main's child, priority -44): the visits, the bay's `dock` interaction, the
                                 player's autopilot, the wingmen's docking pilot, repair, relaunch; command and provider `dock`
src/world/docking_camera.gd      DockingCamera: the player's docking shots (`take_clear`)
src/world/docking_console.gd     DockingConsole: command and provider `dock`
src/world/docking_lane.gd        DockingLane: the bay's lane and the way round the station to it
src/world/docking_passage.gd     DockingPassage: the ships docking and their way through the bay
src/world/docking_player_leg.gd  DockingPlayerLeg: the player's docking, the autopilot's flight to the lane
src/world/docking_tuning.gd      DockingTuning: the numbers from `data/station/docking.json`
src/world/docking_wing_clear.gd  DockingWingClear: the player's wing while the player docks
src/world/docking_wingmen.gd     DockingWingmen: fighters docking under AI, kept off their flight until they are at the lane
src/world/dock_visit.gd          DockVisit (pure): one ship's visit as a state (approach, lane, inside, repair, relaunch, launching,
                                 undock: out by the docking bay, M10-T100)
src/world/docking_bay_fit.gd     DockingBayFit (pure, M10-T100): the bay's size rule per hull and how each hull launches
src/world/docking_bay_launch.gd  DockingBayLaunch (pure, M10-T100): the start in the void, the hand-over point, the oversize start
src/world/dock_autopilot.gd      DockAutopilot (pure): the approach to the lane and the flight along it, one FlightCommand a tick
src/world/dock_keep_out.gd       DockKeepOut (pure): the station's solids near the bay as boxes, the next clear point toward the lane
src/world/dock_repair.gd         DockRepair (pure): the time in the bay from the hull, charge and reaction mass missing
src/ship/stopping_distance.gd    StoppingDistance (pure): stopping distance and the speed that still stops in a distance (shared with D84)
assets/ai/docking.tres           the docking pilot's profile: a route and nothing else (no attack, evade or retreat)
data/station/docking.json        speeds, the corridor, the keep-out boxes, the repair's times, the wingmen's hull threshold, the
                                 offer's threshold and line, the relaunch bay, the shots
data/scenarios/station_dock.json the player 1.2 km off the bay with two wingmen, all with `home: "babylon5"`
```

- **The interaction.** `DockingDirector` fills the docking bay's `TargetInteraction` (§20.5): its action is `start_player`, offered
  while the player has no visit. The reach stays `Station.BAY_REACH_M` (2 km). The cargo bay's `cargo` is still a placeholder.
- **The player's way in.** `Main.controls_locked()` holds while a visit runs, and `step_player` gives the tick's command (after the
  gate's, before the launch's). **Approach:** `DockKeepOut.next_target` in the station's frame: the goal is the lane's line
  `join_out_m` (400 m) off the mouth; the boxes (the drum and the spine, in the station's frame: the drum's pivot is 1000 m forward of the
  station's middle, so the mouth is at z -3519.6 and the ring round it lies inside the drum's box) grown by `clear_m` block lines,
  their corners grown by `via_m` are turning points with their shortest clear way to the goal worked out once (Dijkstra), and a ship
  inside a grown box is sent straight out of it. `DockAutopilot.approach` closes on the target no faster than `approach_mps` and
  than `StoppingDistance.speed_for_mps` on the mains allows, so a ship handed over at any speed is first braked (the nose turns
  onto the velocity error above 30 m/s). **Lane:** once within `corridor_m` of the line, slower than `join_max_mps` and with the
  tunnel free, `DockAutopilot.lane` holds the nose on the axis and flies every thruster: `lane_mps` to the mouth, `inner_mps`
  inside, and never faster than the retros can stop it short of the inner doors until they stand open (then short of the lane's
  end in the void). The doors are asked and let go as the traffic's ships do it (§20.4), and the ship is `inside_station` in the void.
- **Follow-ups (maintainer, 2026-11-18).** *Repair times:* an AI wingman waits a fixed `repair.wingman_s` (30 s) inside; the
  player waits `repair.player_s` (0): docked, it is restored and handed to a Cobra bay in the same tick, so the docking's
  shots run straight into the launch's (`dock_wait` plays only while no arm can take the ship). This replaces the
  damage-scaled clock below. *AI flights:* `_watch_wing` goes through every wing, so Babylon 5's own flights (M8-T19) dock
  by themselves below the threshold with their home in range; a flight's lead first hands the flight to its first wingman
  (`WingDirector.hand_lead`) and docks as one of its wingmen, so the flight flies on and its place is kept. *The evasion's
  leash:* `AiContext.leash_m` (the flights' cohesion distance, 2.5 km, for an AI flight's wingmen and a wing told to form
  up; `ScsBrains.set_leash`) makes the evasion (`EvadeState`) ride its jinks on a course back toward the
  lead (its row, else the wing's link; the lead's velocity plus 150 m/s toward it) once the ship is past the leash, until it
  is within half of it, so a chaser is drawn into the wing's guns instead of dragging the wingman off. An evasion with a leash
  also keeps off its wingmates (`FormationState::kept_apart`): it jinks among its wing now,
  where before it drifted off. With no leash the arithmetic is untouched (parity recordings unchanged; `test_brain_think_parity` flies leashed pilots, `test_evade_leash` states the rule).
- **Inside.** When the doors have shut the ship leaves play: hidden, no collision layers, `custom_integrator`, `clamped`,
  `inside_station` (M7-T62), held at the lane's end against the station each tick, so a rebase moves it with the station. It is let out only while no big ship
  or wreck lies across its first 15 s (`DockingLane.is_way_out_open`). The
  repair clock is `DockRepair.time_s` of what it came in with (`base_s` + `hull_s` x hull missing + `rearm_s` x charge missing +
  `refuel_s` x reaction mass missing, at most `max_s`); when it ends the hull and its damage zones are restored, the cannon's
  gate and capacitor reset and the tank filled. A fighter has its missiles again (`MissileRack.docked`).
- **Relaunch.** The ship is given back its layers and handed to `LaunchDirector`: `launch_player(wing, door, false)` for the
  player (the launch's own camera, skip, hand-off and burn), `launch_ships` for a wingman; the arm in `relaunch`, else the next
  arm that is not launching, tried every `retry_s`; after `give_up_s` the ship is put off the bow at rest instead.
- **By hull (M10-T100, Q122).** Only Starfuries and Thunderbolts (the catalogue's `wing` hulls) relaunch from a Cobra bay. Any
  other hull leaves by the docking bay (`UNDOCK`): it lies in the void nose out, wholly behind the inner doors
  (`DockingBayLaunch.start_pose`), waits while the tunnel is taken (it claims the bay meanwhile, so the traffic starts nothing),
  asks the doors open, flies the lane out at `inner_mps` then `lane_mps` turning with the drum while any of it is in the mouth,
  lets the doors go once its stern is past them and is handed back 300 m out. **Size rule** (`DockingBayFit`, the one source):
  a hull's collision shapes seen from ahead, lying square to the opening (its top along the manifest's `up`, which the reference
  model turns 45 degrees from the drum's), stay 2 m inside the manifest's `main_docking_bay_opening` (folded
  for a craft that folds for the station) and it lies wholly in the void with 10 m to spare at each end; a hull that fits only
  level (the Panama) is rolled to the opening's top or bottom, never its sides; a bigger hull (the Saturns, the Bokmai)
  may not dock: the bay's dock interaction and Control's repair offer are not offered to it, so nothing shows on the HUD (Q124:
  an expected case, not an error); `dock player` still answers why (`player_refusal`). A long hull stops deep enough for the
  doors to shut behind it (`stop_depth`). On another station model a hull must also fit today's station's bay
  (`DockingBayFit.list_bay`), so the list of ships that dock stays the same (M10-T140: the reference model's wider mouth would
  take the Bokmai and the Saturn 4 tanker). **Free flight** from the front end (`Main.start_by_hull`) starts, and respawns, with
  the hull's launch (`GameServices.start_with_hull_launch`): a Cobra bay (the `relaunch` arm, no wingmen), the docking bay, or off the
  docking sphere for an oversize hull (`docking.json` `outside_start`: 1.5 km off the mouth, 1.2 km aside, 300 m toward the
  spine, nose on the mouth, clear of the lanes and waiting points). The pause menu's change of ship stays in place.
- **Camera and skip.** T06's three fixed shots (`dock_approach`, `dock_entry`, `dock_wait`) were replaced by T31's takes (the
  last bullet of this section). `Main`'s shot skip (A or Start) calls `skip`: to the bay,
  then to the end of the repair, then the launch's own skip. With no shot on screen (the way to the lane, the way out past the
  mouth) A alone does the same (Q136, `skip_offered`); Start pauses there.
  A visit that has not reached the bay in `timeout_s` jumps there too.
- **Cancel.** `dock cancel` (and a respawn, whatever the state) ends a visit; from the console only while the ship is outside
  the inner doors.
- **Home docks (maintainer, 2026-11-18).** Every fighter docks only at its own home: `Combatant.home` is a dock's id, a
  station's (`Station.home_id`, `babylon5`) or its parent capital ship's name, &"" for none. It comes from the scenario
  (`home` on the player, on a wing for its members, or on a spawn, whose own word stands: `"none"` assigns it to nothing;
  `ScenarioLoader`, `home_set`), from a launch out of a station's Cobra bays (`LaunchDirector._start`; a station wing's and the
  launched player's wing get it too), or with the wing's on a replenish (`WingDirector.give_home`); the pool clears it. A dock
  is any `NavPoint` whose interaction is `dock` (`NavPoint.DOCKS_GROUP`, its `home_id`), so later stations and carriers are
  docks the same way; `DockingDirector.home_dock` finds a fighter's. `dock_refusal` is the one rule: a home, its dock in the
  scene, the dock's bay within `dock_range_m` (60 km from the fighter: the station's space out to its jumpgate), and a dock
  this director flies ships into (today the station's bay; a carrier's recall stays M8-T08's `CarrierDock`). Otherwise the
  fighter stays and fights. The bay's DOCK is offered to the player only when the bay is its home.
- **Wingmen.** `order_wing` (`UiCommand.wing_dock`, key 6; the comms menu's DOCK, the fifth entry, one equal slice since D90) sends every damaged wingman of the player's wing that may dock; the order exists only while
  `order_available()` (a wingman has its home dock in range): otherwise the comms menu leaves DOCK out of the ring
  (`CommsMenu.wing_orders(false)`, set at each opening; D90) and the key does nothing. One below `wingman.hull_below` (0.25: maintainer,
  2026-11-18; free flight included) goes by itself. The wingman's own `AiPilot` is set aside and a docking pilot flies it natively (§17.13): faster than
  `peel_above_mps` it first swings `peel_out_m` out of its formation, on along its course at the speed it has (braking where it
  flew put it in the way of the ships behind it: M8-T13's seeded fight lost a wingman to that), then a route with avoidance on,
  round the station by `DockKeepOut.way` (from farther than 5 km at `wingman.far_cruise_mps`, 400 m/s, the last 5 km at `cruise_mps`; straight at the point, a ship just out of a Cobra bay hung between the drum's arms),
  to its holding place off the bow (below), a lane route that stops there, then `DockingPlan`'s lane. Inside, `Wing.set_away` marks it:
  `WingDirector.refresh` neither drops nor briefs an away member, so its slot is kept and it is not lost; `Wing.close_gaps` (M8-T13)
  never moves an away member or puts a ship in its place (the ones behind it move up past it), so it comes back to the slot it left. The rosters (`WingDirector.hud_roster`, `roster`) read `docking` while it flies in
  (`Wing.set_docking`) and `docked` while it is inside or on the rack (`Wing.dock_status`; the HUD's DOCKING and DOCKED), then
  its pilot's behaviour again. After its launch its own pilot is put back and the wing briefs it at the next refresh.
- **Holding places and turns** (Q728). `DockingLane.hold_directions`: a shell of places `hold_radius_m` (700 m) round the lane's first point, 130 m
  apart, below the line that ships leave the bay by, so each fighter has a straight way to the lane past nobody's place, whoever goes first; a
  place is a fighter's own until it takes the lane. It comes to its place from `HOLD_FROM_M` (350 m) outside the shell, so it crosses nobody else's. Their ways round the station turn its corners at eight distances (`WAYS`). Fighters
  follow each other through the bay (`BayTraffic.may_follow`: the one before is `follow_gap_m` ahead, no civilian or player in the tunnel) at
  `wingman.inner_mps` without braking inside, the doors open for all of them; a craft leaves play at the lane's end. One every 2.5 s, so
  the 47 of all four wings are in after about four minutes (before: one every 100 s, and after 480 s the rest were taken in where they were).
- **The recall's count** (Q728; `RecallCount`, one for a carrier's wing, a wing of a ship's racks, and a wing of Babylon 5). The wing's HUD row says "RECALLED 3 OF 11" as
  it says "LAUNCHING 3 OF 12": home since the recall, of those home or still on their way, so one lost or called off shrinks the total at once and the count ends; it
  stands 4 s more (`SHOWN_S`). Nobody is counted who has no way home: with the last bay of a warship shot away, or no free rack for a ship that
  carries fighters outside, the wing's recall is over, it defends the ship, and its row says "3 OUT, NO BAY LEFT" in amber. A bay mended, they can be recalled again. The comms menu's wing and RECALL entries say the same. The station's count reads `LaunchWings.returning`, the sitrep's "docking". In any
  ship the HUD adds rows for Babylon 5's wings and an allied carrier's that launch or come home on the player's word (`CapitalStatus.called_rows`,
  each naming its ship, "BABYLON 5: RECALLED 3 OF 11", when more than one ship's wings are on the HUD). A wing whose launch a jump stopped says so there
  ([flown-capital.md](../capital-ships/flown-capital.md) "A jump stops the launches").
- **Recall** (Control's, Q728; `DockingDirector.recall_all`). A recalled fighter that docks is `DockingPassage.stow`ed: it leaves its wing
  (`WingDirector.leave`, so no slot reads down), goes back to the pool, and `LaunchWings.came_home` has it ready after `MADE_READY_S` (4 s).
  The HUD says "ALPHA 3 DOCKED" for the player's wingmen, "BETA WING DOCKED" when the last of another wing is in. An AI flight is no flight any more from
  the order on (nobody who launches meanwhile forms on a craft on its way in); called off (no power), its craft take places in the wing's
  flights again. One on its launch rack starts when its bay lets it go (`DockingWingmen.called`), and one still among the drum's arms flies straight
  out first (the stage `out`, `DockKeepOut.way_clear`): the drum turns, and a way laid from the rack led through it. One under repair stays in; one far off in the low-attention tier gets its body back.
  `LaunchWings.tally` says where a wing's twelve are (out, docking, arming, ready; the player's own ship among them): it always adds up, since a fighter shot
  down has its successor aboard at once; the player's lost wingman reads down until that successor launches.
- **The wing breaks off while the player docks (maintainer, 2026-11-20).** `start_player` sets `Wing.leader_away` on the
  wing the player leads; `WingDirector.refresh` then gives its members no leader, slot or link and the order
  `Wing.away_order()`: FORM UP, HOLD FIRE under either hold-fire order (no shot), ENGAGE AT WILL under any other. Each
  wingman not docking itself gets a route to its own stand-off (`wing_wait` in the data: 1.5 km to its side of the lane,
  700 m below it, 800 m off the mouth, 150 m apart), which it holds; under a fighting order the route stands aside for an
  attack (`Route.yield_to_attack`). The rosters read `holding` or `standing_by` meanwhile. When the visit ends (the launch's
  hand-off, an abort, a respawn) `_drop` clears the flag and the routes and the wing is briefed as before, in the same tick.
- **Taking turns, fighters first (maintainer, 2026-11-19).** A fighter cleared to dock claims the bay
  (`DockingDirector.claims_bay`: on the lane or through the doors, or on its approach within `priority.claim_within_m`, 3 km,
  of the mouth). While one does, no civilian takes the lane from its entry point (`TrafficShips.lane_busy`), and a docking
  civilian on the lane farther out than `commit_out_m` (700 m) leaves it for a point `yield_off_m` (300 m) to its own side
  and waits (`yield`, each at its own distance), then goes round to an entry point off the lane's start and comes in again
  in its turn, as any arrival does (resuming the lane from the middle flew it badly); nobody stalls for good. A wingman at
  its waiting point lets the player take the lane first. A fighter waits only for a ship it cannot ask aside (`TrafficBay.bay_busy()`, which `StationTraffic` forwards: a
  civilian on the lane's last stretch, in the tunnel or the void, or one coming out, and another fighter on the lane), and it
  waits `wait_off_m` (150 m) below the lane, never on it; the wingmen's waiting points off the bow lie below the lane's line
  too. Before this the waiting fighter stood on the lane's line at the join point: a transport already on the lane could
  not pass it, wandered off the lane and was lost beside the mouth, while the fighter waited for that same transport
  (the play-test's failed second dock).
- **Control's offer (D79 beat 13).** A player whose hull falls below `offer.hull_below` gets `dock_offered` once per damage
  (re-armed above the threshold) and, unless a mission turns `offer_line` off to speak its own, the data's line on the HUD's
  acknowledgement line (`notice_text`, which also carries the wing's docking answers).
- **Tests.** `test_stopping_distance`, `test_dock_keep_out` (a grid of starts through the 2 km sphere arrives without entering a
  solid), `test_dock_autopilot`, `test_dock_repair`, `test_dock_visit`, `test_wing_away`, `test_docking` (the hold, the flight in,
  the state inside, repair, relaunch, a 450 m/s start, skip, cancel, respawn, rebase, the reach, wingmen by order and threshold),
  `test_docking_holds` (the places), `test_recall_wings` (docked is not down, ready in seconds, the counts), `test_recall_all_wings` (slow: all 47 home, nobody touched).
- **Camera variety and the roll match (M8-T31, maintainer and a show-likeness review, 2026-11-19).** The player's docking is cut
  into short takes from `data/station/docking_shots.json` by the shared `ShotPool` and `ShotSequencer` (`src/camera/`: stages that
  last as long as the action, each take held to its longest, a new stage once the take on screen has had its second, a feature
  take its 2.5 s; seeded per visit, never the same take twice in a row, never the last visit's opening): `lane`, `roll`,
  `entry`, `wait`. They start as the ship takes the lane (Q135: the autopilot's jog to it is the pilot's free look, M10-T110; the
  `approach` takes went). Once begun they hold until the whole hull is clear of the bay it leaves from (Q648, M10-T331): a
  ship pushed off the lane is filmed while it lines up again, and deep in the tunnel, where every `entry` take's camera would
  enter the void, the `tunnel` takes stand in (`ShotSequencer.stand_in`). Then `exit` ends at the mouth, or the Cobra launch's
  shots end with its burn. The player's skip still ends them, and so does the ship's loss. A take must keep its camera 12 m off the station's hull
  with the ship in sight (`DockingCamera.take_clear`, physics
  queries per pick); the actors are `player`, `bay` (the mouth, station frame) and `drum` (the mouth turning with the drum). The
  Fury carries the shared `CinematicKeyLight`; `stop_shots()` aborts the takes in one call. The autopilot holds the Fury 300 m
  short of the mouth (`ROLL_GATE_M`) and only there turns it with the drum: `DockAutopilot.roll_with` feeds the drum's turn forward
  about the nose and rolls it onto the nearest of the opening's four square sides (`DockingLane.square_ups`) at no more than 0.4 rad/s, so the match is seen; it
  goes on in once `rolls_with` has held for 0.5 s and it has waited at least 3.5 s, and keeps turning with the drum down the tunnel.
- **The departure's shots (M10-T100, Q124).** A hull that leaves by the docking bay (`UNDOCK`: free flight's start, or a relaunch
  after docking) is filmed from the same pool and sequencer in two more stages: `undock` while it lies in the void and comes
  up to the opening inner doors (the doors from the tunnel, the sphere from outside: no camera in the void, §21), `exit` once its
  origin is past the doors' plane, until its stern is out of the mouth. There, once the take on screen has had its second
  (`ShotSequencer.take_held`), `stop_shots()` gives the camera to the pilot's free look, aimed out along the lane, until the
  hand-over 300 m out (Q135; the `away` takes went); the shot skip (A or Start) jumps to the hand-over as before (`skip`,
  `_undock_done`). The new-angle rule holds across them (§21, "No same angle after a cut"):
  `test_shot_sequencer` flies them on its stand-in lane over many seeds, `test_launch_by_hull` checks four departures' logged cuts.
