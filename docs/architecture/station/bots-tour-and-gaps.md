# Architecture: Babylon 5 station, bots, the tour, changes and gaps

Part of [Babylon 5 station](../station.md): maintenance bots, the exterior tour, player moves, what M7 changed, measurements and known gaps (§20.9 to §20.14).

### §20.9 Maintenance bots and cargo pods (Q11, D78; T11, T33 to T36)

```
src/props/bot_fleet.gd           BotFleet: the crew's pool of 12 in the cargo bay, the alarms, command and provider `bots`
src/props/bot_crew.gd            BotCrew (pure): who goes out, where and when; repairs from a working bot's time
src/props/bot_trip_planner.gd    BotTripPlanner, BotTrip, BotCrewMotion, BotFrames, BotRepairAreas, BotAlert (pure)
src/props/maintenance_bot.gd     MaintenanceBot: the generated mesh on a node that follows its mover
src/props/cargo_pod_fleet.gd     CargoPodFleet: the cargo pods (CargoPodCraft, CargoPodRig, CargoPodPose, CargoPodMotion), `pods`
data/station/bot_points.json     the crew's tunables, roads, patrol areas and work spots
```

- **Ambient only.** Bots and pods have no body, `Targetable` or row: nothing targets, shoots or rams them. They hang from the
  station's node in its frame, so rebases and the drift change nothing; crew bots are not drawn past 20 km.
- **Peace.** Three to six bots out, one an area at a time (the spine, the vanes port and starboard, the drum riding its turn, the
  jumpgate out 50 km at 250 m/s), each area's next trip after a wait hashed from the area and its trip number (no shared RNG).
  Every trip leaves the cargo bay down the trunk and takes the high road over the spine or the low road under the drum; its
  return mirrors its way out, so a bot called home turns where it is. The drum is boarded from under it, the bot's turn rate
  ramped to the drum's.
- **Battle (T35).** Fighting near the station (the `BotAlert` log) sends one bot per damaged area, most urgent first (a knocked-out
  mount or a lost section before a worn one); each adds 10 HP/s (`StationMend.put_back`), backing off
  while hits land within 100 m. The hull's total rises with the work by what the part's hits took from it, never past full; what
  hits on a lost section took from the total alone comes back last, worked off at the first structure section. A hulk's total stays.
  A part that a tender welds is left to it ([§15.18](../combat/tender-welder.md)).
- **Cargo pods (T33, T34).** The 6 m craft (`cargo_pod_craft`, built to its STL at the 90% rule) with arms posed from three numbers;
  they launch from the cargo bay's back wall and carry every freighter's cargo (§20.4) and heed the crew's alarm.
- **The bot (T36)** is rebuilt to its reference sheet's top, side and front silhouettes (90% overlap).
- Tests: `test_bot_crew`, `test_bot_routes_clear_of_hull` (clearance from the drawn hull, the drum's over a whole turn),
  `test_cargo_pod_grip`, `test_cargo_carry_clearance`; Python `test_maintenance_bot`, `test_cargo_pod_craft`.

### §20.10 The exterior tour and the station scenarios (T12, T57)

- `data/tour/station_tour.json` (`TourBook`, pure; `TourDirector`, Main's child, command and provider `tour`): eight stops in order,
  `bow`, `main_docking_bay`, `cobra_arm`, `defense_grid`, `heavy_cannons`, `drum`, `vanes`, `cargo_bay`, one shot each on the
  cinematic camera, captioned in the lower letterbox bar, never under 1 s. A stop is a tour hardpoint or a view of its own; its
  move is one of five templates in fractions of the camera-to-subject distance, drawn per stop from a seeded shuffle bag. Shots
  are placed from the station's pose every frame, so they are rebase-proof, and the Cobra arm's stop rides the drum.
- **Defense stops (M7-T57, moved to Q164's mounts in M10-T150).** `defense_grid` films the bow deck's S2 rapid guns and
  interceptor from high off its port bow; `heavy_cannons` the ramp's heavy turret and S3 twins from high off its starboard bow,
  lit by `StationGridLights` (§20.3). Captions say
  "Defense". Tests: `test_tour_book`, `test_tour_defense`, `test_station_tour`.
- **Scenarios.** `station_launch` (the player on Alpha 3 with three wingmen, launched from the bay) and `station_showcase` (the
  same launch, then free flight with the bots, a Saturn at the cargo bay and `tour`; in the New game list), and
  `station_season_1` (the showcase with the season 1 defense grid, §20.3).

### §20.11 Moving the player near the station (T63, T67; the frame's part is §19.3)

- **`goto <nav point>` (M7-T67).** `NavGoto` (Main's child, console only) lists the target menu's places (Babylon 5, its two bays,
  the jumpgate, the scenario's NAV buoys, the system's bodies) and takes any case or a unique prefix. Stand-offs: Babylon 5 4 km
  off its bow, a bay 2 km in front of its mouth, the gate 6 km in front, a buoy 1 km off, a body on a circular orbit over its
  atmosphere on its day side. The player rests against the place and faces it, the wing placed in formation beside it; the frame
  goes back on the station's rail first (`WorldFrame.return_home`). Refused in a mission; during a launch the launch is skipped
  and the move waits for the release. Test: `test_nav_goto`.
- **`station goto` during a launch (M7-T63).** It waits for the release (`StationTourGoto`, which `Station._place_at_tour_point` still places for; the last goto asked wins,
  dropped if the player dies first), and a point on the turning drum takes the drum's velocity there, so no goto point leaves the
  player in the drum's sweep. Test: `test_station_goto` (each of the eight points 30 s after the real launch: no ram, no damage).
- Every move into the station's region (`station goto`, `gate approach`, `respawn`, `launch`, `tour`, `goto`, `mines view`, `far
  view`, `bots goto`, the bench) calls `WorldFrame.return_home` first (M7-T71, §19.3).

### §20.12 What M7 changed in earlier systems

- **Hero hulls (T15 to T17).** The Starfury and the raider have low and high texture sets for `settings.texture_detail` (§18.30); the
  raider is rebuilt to its STL (its hit disc refit, §17.14, and its turrets' spread, §18.10); the Starfury's metal, roughness and normal maps make
  it read metallic.
- **Far models (T26).** An AI ship keeps its mesh until a few pixels across (§14.4, §17.10).
- **The jumpgate (T23, T28).** The GIF's opening sequence, the blue vortex and one shared flash flare (`FlashFlare`, §19.10); the
  player's jump only within 2 km (`GateJumpRequest`), and a second entry opens one vortex.
- **Civilians (T29, T55).** Fleeing that reads and Babylon 5 as a port for every civilian (§18.11, `Surface.port`).
- **Menus and input (T31, T37, T39).** Compact menus and Quit with a `ConfirmScreen` (§18.34); the radial menus on the left stick
  (§6.1); the console key in play (§6.4).
- **One sun (T44, T72).** Close to the star `scaled_star.gdshader`'s disc coordinate keeps growing past 90 degrees off the centre
  (`SunLook.disc_radii`), so the far side of its glow sphere draws no second disc (`test_sun_look`); the flare's core is aimed from
  the camera's turn alone (§19.8).
- **Radar dots under motion vectors (T45, T49).** Godot 4.7.2 swaps a multimesh's GPU buffer the first time it is written with
  motion vectors on and keeps the 2D binding on the freed one (the dots vanished; `uniform_set` is null printed each frame).
  `RadarDotBatch` notes the buffer each draw used and resizes the multimesh once when Godot moved it (`test_radar_dot_batch`).
- **FSR 2.2 and the blur (T46).** Under FSR 2.2 Godot writes motion only for what moved and marks still pixels (-1, -1);
  `motion_blur.glsl` works their vector out from depth as Godot's FSR 2.2 does, so still hulls are no longer smeared
  (`test_motion_blur_upscaled_gpu`).
- **Defaults (T47).** Friendly fire and motion blur on; tests never read the player's settings (§7.5, §12, D31).
- **The bench (T48, T50, T59, T64, T65).** Generated asteroids; the battle flies on after a run with its capitals, rocks and mines,
  every capital and pooled ship then mortal; every ship the pool builds is watched, its debris prepared (`GameServices.look_after_pool`), so a bench fighter
  that dies leaves play; mines can be shot and set off by touch, laid in small chained groups (§17.11).
- **Bolts (T51 to T53).** Teardrops whose tail grows out of the muzzle (§7.1, §7.6); the heavy pulse's 40 m cap (§20.3).
  `MultiMeshUpload` clears Godot's multimesh interpolation before every upload of the batched draws that interpolate their own
  instances (bolts, plumes, muzzle flashes, far dots, flashes and hulls, door and airlock leaves, the mine stand-in), so no
  interpolation warning prints (`test_multimesh_upload`).
- **The civilian escort (T54).** A later wave waits for the one before it to be down, a breather (150 s before the second, 120 s before the third) and the civilian's progress
  mark; holding X (Shift, Mouse 4) for 2 s skips the opening to `MissionScript.opening_until()` with a `SkipPrompt` layer above the
  letterbox and the HUD, and runs no target interaction; `MissionApi.show_hull(name)` puts a ship's hull bar under the objectives
  (`test_civilian_escort`, `test_mission_sequencer`, `test_hud_layout`).
- **Encounters (T56).** Events one to three minutes apart, substitutes when one cannot start, station raids and the gate-station
  run (§18.11, §20.4); non-hostile civilians drawn in the civilian colour.
- **The spelling and the overlay (T60).** "Defense" in every identifier, file, data id and doc; `overlay [on|off]` beside `fps`.
- **The REF line (T73).** `HudReadouts.readout_lines` (`HudPainter.readout_lines` forwards) splits a REF text wider than `speed_text_width` into its name (wrapped by
  words) and its distance and speed, then ALT, 16 layout px apart, the readouts moved up to make room, so it never covers the
  drift sphere (`test_hud_readout_layout`).
- **Formations (T74).** `Formation.offset` carries the finger-four on as a V: pairs one step further back and out, starting on
  alternate arms (#5 #6 left, #7 #8 right, ...), and a wing of more than three slots with an odd count puts its last slot on the
  centreline 80 m behind the leader. Only that slot depends on the wing's size, so growing a wing moves nobody; wings of up to
  three slots keep their slots. Newcomers take `Wing.fill_order`'s first slot (`test_formation`, `test_wing`, `test_launch_bay`).
- **Closing up after losses (M8-T13, roadmap M7-6).** When `WingDirector.refresh` drops a member that was destroyed, it calls
  `Wing.close_gaps`, and the offsets it sends out that tick are the new slots'. Only a loss closes the wing up (maintainer,
  2026-11-18): a member released, a slot whose ship took the lead of an AI wing and a change of shape leave the slots as they
  are, and a wingman away docking keeps its own (M8-T06, `Wing.set_away`). The rule, for any wing size and shape: first the
  members behind an empty slot move up their own arm, in order, so nobody crosses the V for a hole on its side; then, while a
  ship would be better placed in the slot `fill_order` gives a newcomer (an arm two ships longer than the other, the centre
  slot flown beside an open arm slot), the worst placed one (the centre ship, else the last of the longer arm) moves there.
  Mirror slots count as equal, so a wing that is even stays as it is (a flight of three's last wingman keeps its side). The
  result is the shape that many newcomers would have built, or its mirror. A hole left open earlier (a released member's)
  closes with the next loss.
  - **Flying it.** No native change: a wingman's slot is only the offset in its `AiContext`, so the core flies the new one
    as any slot, with T76's avoidance (`kept_apart`, coming round a slot across the leader). `test_wing_gaps`: Alpha's eleven
    shot at by seeded raiders, and scheduled losses (the first of an arm, several at once, a finger-four's last ship crossing
    to the empty arm): no ram inside the wing, no two centres within 50 m, every survivor on its slot after.
  - **Names.** A pilot keeps its callsign and its painted number when it moves. The callsign of the one that went down goes
    with the hole to the back (`Wing.lost_callsign`, `mark_lost(slot, name)`); the replacement that fills it takes that
    callsign (`callsign_for`) and is painted with its number. The HUD roster (`hud_roster`) stays in slot order (the
    formation's places): the wingmen as they now fly, the lost slot at the back reading the downed pilot's callsign.
- **Transit (T75).** `transit carrier` and `transit arrive` grow the raider pool when too few are free (`Main.ensure_free`), so they
  work in free flight with encounters off (`test_bench`).

### §20.13 Measurements and tests (AC10; T13)

- On the RX 6950 XT, the station in view from a bay, from 10 km and from 1 000 km: `forward_plus` in every view; 1920x1080 with vsync
  off 453 to 830 fps, GPU 0.5 to 1.4 ms, 66 to 237 draw calls, 927 MB in the renderer; 3840x2160 279 to 767 fps, GPU 1.0 to 3.4 ms,
  1 314 MB. With 39 allied Starfuries, the grid firing and 12 raiders the tick ran p50 2.9 ms and p99 6.8 ms at 60 fps; the
  one-off ticks of pools grown by a raid or a wing launch were moved to the scenario's load.
- Threaded equals `delayed` and one thread equals six for the station, its grid and the wing at the station
  (`test_station_threads`, `test_station_grid_threads`, `test_station_wing_follow`); no parity recording moved for the station
  (`weapon_rows_battle` was re-recorded once, for T48's generated rocks).

### §20.14 Known gaps (carried to later milestones)

- The roadmap's "Carried from M7": an interceptor pulse leaves about 1.3 m beside its drawn barrel within about 30 m (M7-2), the
  walls beside the cargo bay flicker (M7-3), sawtooth Cobra-bay doors (M7-4), the audio rework (M7-5); all done in M8 (T10, T11,
  T02, T12; §21).
- A wing following a leader that glances along the drum's flank at 250 m/s or more sits at the edge of a Starfury's stop: one in five
  starts still lost a wingman at 200 m/s (M7-T76).
- The cargo bay's `cargo` interaction is a placeholder that answers "not available" (the docking bay's `dock` runs since M8-T06, §21.1).
- A lone fleeing Saturn rarely beats two raiders and never three; it survives by reaching shelter (accepted, M7-T55).
