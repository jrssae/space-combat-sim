# Architecture: Babylon 5 station, the views behind the main menu

Part of [Babylon 5 station](../station.md): the Cobra hall and the two station flybys behind the main menu, and how one is drawn at
launch (§20.8).

### §20.8 The views behind the main menu (D77, Q182, Q183, Q670, Q706)

- Six views (`MenuViewPick.IDS`): a walk through each wing's Cobra bay (`hall_alpha`, `hall_beta`, `hall_delta`, `hall_zeta`) and two
  station flybys (`season3`, `season4`). The launch draws the first (`Game.boot`) with a generator of its own, never the game's
  random numbers: a bay as often as a flyby (Q706), so one of the bays in 12.5 % of launches each and one of the flybys in 25 % each.
- `MenuViewTurns` says what follows: bays and flybys alternate, so two bays never follow each other. The bays come in rounds of all
  four, shuffled at each launch and anew for each round, and a round never begins with the bay the last one ended with; the flybys
  take turns, either of them first. The draw's own generator shuffles. The next view is always known, for the reading ahead. A view that cannot be built is passed over for
  another of its kind. `Game.menu_turns` outlives the menu: a player back from a mission finds the next view in turn.
  `--menu-view=<id>` or the console's `menuview <id>` keeps to one, which starts itself again at its end; `hall` is short for Alpha's.
  `MenuViews` (the front end's `%Backdrop`) builds it: a `MenuView` says how it is built, where its camera is, how it lights itself
  and how dark the picture is shaded behind the menu's text, and gives back the light it took (`release`). A new view is a line
  in `BAYS` or `FLYBYS` and a class in `MenuViews.make`. A change of view, or a jump of the camera, blanks the motion blur (`cut`).
- A change (`MenuViews.drive`, a stage a time): the last 1.5 s of the camera's way fade to black (`%Dark`, between the picture and
  the menu, deaf to the mouse), the camera still flying; the old view is freed, the next built, its shaders waited for, and it is
  drawn 0.3 s unseen while its textures stream in; then 1 s of fading in. A view that cannot be built is passed over; with none left the
  sky drifts. The menu runs on through it: `MenuViewLoader` has the engine's threads read a view's `files()` 20 s
  ahead and then runs its `build_steps()` for about 5 ms a frame. The menu's shader warm-up also covers the views to come, the first
  time on a computer (`ShaderLedger.MENU_VIEW`); the four bays share their shaders and count as one.
- `StationFlyby` (`season3`), after the third season's title sequence: the station's drawn pieces with the drum turning
  (`StationPieces`), its outside lights (`StationLights.over`), and the true sky of its place at a chosen moment without a World
  (`ScaledSpace.stand_at`), the station turned so that the planet and the star stand where the flight wants them.
  `StationFlybyPath` (a `KeyedFlight`: key poses joined by a cubic, pure): 13 key poses, 122 s, reactor, spine between the solar
  fins, the drum's port flank, under the forward sphere, round the bow to the docking bay, still flying at its end. No part of
  the hull comes within 300 m of the camera at any angle of the drum (tested on the collision shapes; 500 m on the drawn mesh).
- `StationDive` (`season4`), after the fourth season's titles (Q694), is a `StationFlyby` with its own flight, moment, planet and
  star: planet to starboard, low and aft, the nebula behind the stern, the star to port. `StationDivePath`: 13 key poses, 76 s;
  a dive from ahead of the bow with a roll until the spine runs up the picture, a skim along the spine from side to side between
  the solar fins with up to 26 degrees of bank, over the truss and the ring, out past the reactor still flying.
  `PACE` (1.35) sets its mean speed as a multiple of `season3`'s and stretches the keys' times. Nothing within 120 m of the
  camera (tested on the collision shapes; 150 m on the drawn mesh).
- `HangarBackdrop` (`hall_<wing>`) draws the reference station's Cobra hall under the top arm (`babylon5_station_ref`'s drum props, doors
  down) with its `wing`'s twelve real `starfury_aurora` in their livery and numbers at the carriages (`<wing>_<door>_<wave>`). The
  station's four arms are the same hall turned a quarter each, without signs that name the wing, so one hall serves for all. Lit dark like the show's
  bay: seven lamps in the light rig's seven omni slots (warm white over the row, red by the walls), a faint fill, the ambient
  capped (`SpaceEnvironment.hold_ambient`, given back when the menu goes); the blue and green panel lights dimmed on the
  backdrop's own material copy, the station in play keeping the shared one.
- `HangarCamera` (pure): one slow loop, about 7 minutes; a view ends after one time round. All four bays begin at the
  start of the catwalk. The catwalk past the last fighter, looking 28 degrees in at the
  row; a descent beside that fighter; across the hall over the metal aft of the last bay door, close under its nose, the camera
  turning left round it and on to the row; the walk back 1.8 m up, on the metal between the doors'
  caution stripes and the wall, never over a door; a climb in front of the first fighter's nose. Toward its end a walk turns with
  the last fighter it passes. Keys (the pans' from a search over heading and pitch) joined by a closed cubic: place, speed and turn
  rate meet at the seam, turns under 6 deg/s, no fighter within 3 m, and a Starfury within 30 m always well in the frame's clear
  part. The Starfury nearest the camera is never behind the menu's column (568 px, so 30 % of a full HD window and 44 % of a
  1280 px one): a turn to the left takes it out by the frame's right edge. Those farther off may (tested on each
  Starfury's body and arm halves, for both windows). Console `backdrop [time_s]`, provider `backdrop`.
- Without the generated station the front end keeps M5's sky drift. Tests: `test_menu_view_pick`, `test_menu_view_turns`, `test_station_flyby_path`,
  `test_station_dive_path`, `test_station_flyby`, `test_menu_view_changes`, `test_hangar_camera`, `test_hangar_backdrop`,
  `test_front_end`, `test_environment`.
