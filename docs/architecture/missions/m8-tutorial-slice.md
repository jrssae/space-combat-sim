# Architecture: the M8 tutorial slice

Part of [the mission framework](../missions.md): M8's chapter (§21) with its map of parts and the camera rules for cuts, and the
tutorial's measurements (§21.4). The sections it names are on several pages; the heading lookup in `docs/architecture.md` finds
each.

## 21. The tutorial vertical slice (M8)

M8 as built (tasks T01 to T34 in `docs/milestones/m8-tutorial-vertical-slice.md`, decisions D79 to D90 there). The game's first
mission, the tutorial (D79), and what it needed, plus the items carried from M7 and a few features the maintainer added on the way.
This chapter holds the parts that are new systems; the rest went into the section of the system it changed, listed here.

- **The tutorial (D79, T01, T05, T33):** §21.3. Two ships fly until the raid (the instructor and the player, T33); at the alarm the
  whole wing launches in play and the player commands a flight of two wingmen. The raid is six raiders through the gate, then the
  strike carrier with eight more (settled before T05). The course remark, the qualification and `Career` are §21.3's.
- **Control checks (D80, T04):** §21.5.
- **Launches (D81, T02, T03, T30):** the sawtooth doors and the squadron launch are §20.2 (`SquadronLaunch`, `launch squadron`);
  T30 cut every launch into short takes from shot pools (§20.2, "Camera variety and the quicker hand-off").
- **Docking, repair and relaunch (D82, T06, T31):** §21.1, with home docks and the roll match before the mouth.
- **The raider capitals (D83, T07, T08, T09, T27):** the strike carrier (M10-T19, merged by T07) is §19.18, with the jump drive's
  recharge and the retreat rules (T08). The civilian escort's three waves all ride strike carriers. **The Raider Battle Wagon
  (T09) was removed by T27** (not from the show, and its source image's creator would not want it used this way): no hull, no
  missile racks, no `transit wagon`; D83's lines about it are history.
- **Approach cues and the gate at speed (D84, T18):** §20.5 (`ApproachCue`) and §19.10 ("At speed"); the gate jump's takes (T29)
  and the hold-X abort for every autopilot (T32, `AutopilotAbort`) are §19.10 too.
- **Flights of three and the hold-fire orders (D85, T19):** §21.2. Wingmen closing gaps after losses (T13) is §20.12.
- **GPU memory on the overlay (D86, T20):** `VramReading` (§3 layout, the `render` provider in §6.4).
- **Fonts (D87, T21):** `GameFonts` and `src/ui/game_theme.tres` (§18.2's layout); the console keeps a monospace font.
- **Gamepad detection (D88, T22):** the cause was the pad's receiver, not the game (D88); the `Joypads` autoload, its toasts and
  `joypads` are in §6.1 ("Which pads the game sees").
- **The escort's own system (D89, T23, T26):** Gamma Leporis, no station and no nebula (§7.5, "A system's sky"); the escort's longer
  route and Control's brief (T26) are mission data.
- **Radial menus fit their entries (D90, T24):** §18.19 ("One slice per entry") and §18.22; Babylon 5's comms page (T34,
  `StationCommands`) is §20.3 ("Control's orders").
- **Smaller items:** the interceptor muzzle (T10, §20.3), the cargo bay's flicker (T11, the section skirts in the generator,
  §20.7), the audio rework (T12, one loudness reference and the engines' steady level, §18.32), the bench in an export (T14,
  `BenchPaths`, §17.1), free flight's three encounter switches (T28, §18.12), the Linux release build (T15, `scripts/build_release.sh`
  and `release_smoke.sh`, §21.6). T25 found no frame-rate regression (a measuring mistake: `wait` counts ticks).
- **Shot lengths (maintainer, 2026-11-19):** every cinematic camera angle lasts 1 s to under 3 s, up to 5 s for a take flagged
  `feature`; the launch, gate and docking pools never repeat a take back to back (`ShotPool`, `ShotSequencer`;
  `test_cinematic_shot_lengths` reads every shot in the data).
- **No same angle after a cut (maintainer, 2026-12-03):** a cut never lands on the same or nearly the same camera angle as
  the shot before it, even from a different take: consecutive shots differ clearly in camera position and direction. Applies to
  every cinematic sequence (launches, docking, gates, missions). **The margin** (`src/camera/cut_angle.gd`, M10-T100): the view
  turns at least 30 degrees (`TURN_DEG`) **and** the camera moves at least half the nearer camera's distance to the subject
  (`MOVE_SHARE`, about 30 degrees round it), the subject being the ship when it is in the new view's picture, else the point the
  view aims at. So a pull-back along the same line, a turn on the spot and a few degrees round the ship are all the same angle.
  Each picker places a candidate take's opening pose against the camera on screen and plays only one on a new angle, across stage
  boundaries too (a cut from the pilot's own camera in free flight is exempt: it is no shot; from the free camera under an
  autopilot it is not, Q136: `CameraRig.view_before_cut`, measured where the pilot has turned it); the rule gives way only
  when no take of the stage
  (the gate: of the slice) keeps it, and it outranks the clearance test: `ShotSequencer` (docking), `GateShotDirector` (run-in, arrival, hold; the arrival
  side's first take is another place and exempt) and `LaunchDirector` (another variant of the cut's phase, a filler on a new
  angle first). `CameraRig.cuts` (`CutLog`) logs every cut with the views either side (`set camera.cut_log true` prints them,
  `set camera.cut_frames <dir>` saves the frames either side for review sheets); `test_shot_sequencer` (the margin, a toy pool's
  refusal, docking on a stand-in lane over many seeds), `test_gate_shots` (eight jumps), `test_launch_bay` (four seeded launches)
  and `test_docking` assert no logged cut is within it.
- **No all-black or all-white frame (Q149, M10-T159):** no frame of a cinematic take is all black (nothing lit, not even a lamp),
  all white (nothing showing through) or dead (one flat lit colour: 87.5% of it within 0.06 of its middle colour, a funnel wall
  whose streaks have gone), with exactly **two exceptions**, both in the player's gate jump: the **white ring
  flash** as the ship goes through the black ring (`GateJump`'s `flash` state, `ring_flash_s` 0.3 s) and the **0.75 s hard cut to
  black** after it (`away`, `black_s`; it will be replaced by hyperspace). `src/camera/shot_rules.gd` (`ShotRules`) judges a frame
  (`kind_of`, `broken`) and says which exception the jump is in (`exception_of`); the shot reviews' captures judge every frame by
  it, and `test_shot_rules` pins the two exceptions to those states and lengths and every other moment of a jump to none. A
  dead frame is allowed only on the way into or out of either exception.
- **No camera in the inner void (maintainer, 2026-12-03):** no cinematic camera ever stands in the void behind the docking bay's
  inner doors, the hidden space where ships are loaded and unloaded. `BayVoid.take_enters` checks a take's camera over its length
  (the ship flying on) against `StationAirlock.holds`; the docking director sets it as `ShotSequencer.barred`, a rule no fallback
  relaxes (when it bars every take of a docking's stage, the `tunnel` takes of the bay stand in, Q648); while the ship is in the void the
  takes film the bay from outside or the doors from the tunnel. `test_no_camera_in_void`
  checks every pool (docking, departure, Cobra launch) and cut sequences on a stand-in lane, `test_launch_by_hull` every frame.
- §21.4 has the measurements (T16).

### §21.4 Measurements (AC11; T16)

- On the RX 6950 XT through the tutorial: `forward_plus` throughout. Windowed (the monitor at 60 Hz) the launch, the tour and
  the raid hold 56 to 60 fps at 1920x1080 and 3840x2160, GPU 0.7 to 2.8 ms, 17 to 201 draw calls, 1 189 to 1 482 MB in the
  renderer (the game about 1.0 to 1.9 GB of 16). Uncapped (X11 fullscreen 6144x3456) 106 to 242 fps, GPU 3.1 to 6.7 ms, 2 249 MB,
  except about 60 fps for the launch's first 4 s inside the bay (tick and GPU both well under the frame there).
- The raid at its busiest (14 raiders, 22 to 32 ships, up to 71 bolts, the grid and station traffic): tick p50 2.1 to 2.4 ms,
  p99 5.0 to 6.0 ms, max 10.9 ms; inside the 60 Hz budget, close to M7's p50 2.9, p99 6.8 ms (§20.13).
