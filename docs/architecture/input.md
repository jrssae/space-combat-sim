# Architecture: Input and debug console

## 6. Input and the debug console

### §6.1 Gamepad mapping (user-chosen layout)

```
RT  right main pods (analog)      LT  left main pods (analog)
RB  right retros (hold)           LB  left retros (hold)
R-stick  up/down pitch, left/right yaw, diagonals roll       L-stick  strafe L/R + up/down; points the radial menus while one is open (M7-T37)
D-pad Up  flight assist           D-pad Down  next weapon           D-pad Left  running lights        D-pad Right  comms menu (radial)
A  fire       B  tap: next target, hold (0.35 s): previous target
Radial menu open (comms, target): the left stick points, A picks, B backs out; keys 1-N pick the ring's entries in page order
  (M8-T24); the whole D-pad and the target button do nothing meanwhile (D-pad Right does not close the comms menu)
X  auto-track (toggle): the nose follows the lead point of the selected target; hold 2 s on a target that offers an
   interaction (a gate's jump, a station bay; M7-T27, §20.5) to run it instead
Y  camera 1st/3rd
R3  brake (hold): all stop; faces the target if one is selected
L3  free look (hold): the right stick turns the camera, not the ship; the view stays where it is left until L3 is released
Under an autopilot (M10-T110): the right stick looks with nothing held, the view resting on the destination; L3 or R3 puts it
  back there, and neither brakes nor aborts
Back  reset                       Start  pause
```

Revised after the M2 play test: X toggles the auto-track (`FlightCommand.autotrack`: pitch and yaw go to the attitude controller
that swings the nose onto `track_dir_b`, the lead point of the selected target, plus `track_rate_b`, the rate at which that
direction is turning, fed forward so a crossing target is followed without the standing lag of a position-only controller; thrust
and drift are untouched; with no target it takes the nearest hostile, and `Main` switches it off when none is left), R3 is the
brake, L3 is free look (`CameraLook`: cockpit head turn up to 135° / 80°, chase orbit round and round the ship with no stop, up to
straight above and below it; let go, it goes back the shorter way; the right stick turns the
view at up to 180°/s and a centred stick holds it (M3-T15; it was an absolute direction), the mouse turns it by its travel; only
releasing the button eases the view back to centre). While an autopilot flies the ship (M10-T110, Q133: the docking bay's approach
and departure, the cargo visit, the gate jump, docking at a ship, a Cobra-bay launch) the right stick and the mouse look with no
button held (`InputAdapter.autopilot_look`, `AutopilotLook`): the resting view is the autopilot's destination
(`Main.autopilot_look_point`, each host's `autopilot_look_point`), the chase camera orbiting the ship to look past it and the
cockpit head turning toward it within 135° / 80°, following as both move; once the pilot turns it the view stays put; a press of
L3 or R3 (middle mouse or X, `UiCommand.look_reset`) puts it back on the destination and neither brakes nor aborts. Shots play as
before, but only on the docking bay's lane and the gate's straight final run (Q135): the free look has the way to the lane, the
gate's turn and line-up and, leaving the bay, the way out past the mouth. A shot or a change of view starts the pilot's camera on
the destination again, and the hand-back eases it to the nose. Q136: the cut from that camera into the first shot keeps the
new-angle rule against wherever the pilot has turned it (`CameraRig.view_before_cut`, §21), and on a leg with no shot on screen a
fresh A (the left mouse button) skips the leg as it skips a shot (`ControlLock.apply`'s `leg_skippable`, `PlayerControls._leg_skip`): the
docking bay's way to the lane and in (into the bay) or out past the mouth (to the hand-over), the gate's line-up and run-in
(straight through: `GateJump.skip_through`, the black, then the arrival) and the cargo visit's way to the hold point (put there,
the pods start). Start still opens the pause menu there; the A that skipped fires nothing until released. Docking at a ship and a
launch's burn have no such skip. While any of them flies the ship and the player looks through the cockpit or the chase camera, the
top of the screen says so (`AutopilotNotice`, its own layer): `AUTOPILOT ENGAGED: CONTROL IN 7 S`, then `YOU HAVE CONTROL`. A filmed
shot shows none of it; the view after it has the time that is left, or hears then that control is back. The seconds are the autopilot's own plan run ahead
(`LaunchForecast`, `DockAutopilot.lane_time_s`), so they are there on the ways out (a Cobra bay, the docking bay, a
ship's collar or berth) and left out where the end is not known (the ways in, the gate, the cargo lane). An autopilot's own lines never
repeat it. The debug overlay is F3
only. The mouse flies (its speed, smoothed over a few ticks, is the pitch and yaw rate command, scaled by `settings.mouse_sensitivity`),
mouse 1 fires, mouse 2 is the tap-or-hold target button, the wheel moves the camera (below), the middle button is free look.
The mouse is captured while flying and freed by holding Alt, the console, the pause or a lost window focus
(`GodotInputSource.mouse_free` then reads it as idle).

Keyboard layout B (M3-T01, maintainer answer Q9). The M2.1 keyboard put pitch, yaw, strafe and targets on the right side, under
the hand that holds the mouse. Layout B puts every flight key under the left hand and none right of the G / B column; physical
keys, US positions. Pods are by position: Q / E drive the left / right main pod and W both, A / D the left / right retro and S
both. R / F strafe up / down, Z / C strafe left / right, Caps Lock / G roll left / right, X brake (hold), Shift auto-track
(toggle), Space fire, V fire mode, T flight assist, B the tap-or-hold target button (as mouse 2: tap next, hold nearest the nose), Tab camera. The
housekeeping keys stay where they were (Esc, Backspace, N and Print, F3). There are no keys for pitch, yaw, `target_prev`
or `target_ahead`: the mouse flies, and a hold of B or mouse 2 is target-ahead. Mouse 4 / 5
(the side buttons, `mouse:8` / `mouse:9`) are auto-track and fire mode. Ctrl, Alt (frees the mouse), the number row (keys 1-4
are the wing orders of M3-T07) and ` (console) are not bound to flight. Caps Lock is read as a held key by polling
`Input.is_physical_key_pressed(KEY_CAPSLOCK)` like any other; a desktop that delivers it as a toggle would need Ctrl instead.
Saved user profiles in `user://controls/` keep the keys they were saved with; `controls use default` loads layout B.

**The wheel: the camera's places.** In flight a notch moves the camera one place (`UiCommand.camera_steps`,
`CameraPlaces.step`). The places in order are the cockpit, then the chase camera nearer, normal and farther (the values of
`chase_distance`). Up goes one place in and stops at the cockpit, or at the nearest chase camera on a hull with no cockpit view;
down goes one place out and stops at the farthest. Several notches in one tick count one by one. The pick is kept for the next
flight: a chase place sets `chase_distance`, and on a hull with a cockpit view the pick also sets `camera_default`. Between chase
distances the camera glides (`CameraPlaces.GLIDE_S`, 0.3 s); into and out of the cockpit is a change of view, as with G. During a
filmed shot the wheel does nothing. In menus, lists and the target menu it steps rows. It does not step through targets.
For `PlayerActions` a notch is `toggle_camera`, so the tutorial's view lesson passes by the wheel too, and its hints name it.

**Left-hand remap (M10-T104, maintainer Q125).** The default keyboard is now:

| Keys | Action |
|---|---|
| W / S | thrust forward / back (both mains, both retros) |
| A / D | strafe left / right |
| Space / Ctrl | strafe up / down (ascend / descend) |
| Q / E | roll left / right while pitching up (`roll_left_climb`, `roll_right_climb`) |
| Z / C | roll left / right while pitching down (`roll_left_dive`, `roll_right_dive`) |
| X | brake (full stop, hold) |
| Tab | auto-track, the pad's X: tap toggles, hold runs the target's interaction, a long press steps subsystems |
| T | the target button, the pad's B: tap the nearest enemy, hold the target menu (with Mouse 2) |
| R | flight assist |
| F | comms menu (F again closes it) |
| G | cockpit / chase camera |
| 1-4, 6 (in a carrier you fly) | attack, form up, at will, defend the ship, recall: all its wings that are out; 7 and 8 do nothing |
| V, 1-9, Backspace, Esc, N, Print, F3 | fire mode, wing orders, lights (5), subsystem (9), reset, pause, screenshot, overlay: unchanged |
| Mouse 1 | fire (the only fire key: Space ascends) |

A banked-roll key gives full roll toward its side and `InputAdapter.BANK_PITCH` (0.5) of pitch, up for Q/E and down for Z/C,
not flipped by `invert_y` (the keys name where the nose goes); keys held together add and clamp (Q + E climbs without rolling).
The single-pod keys (Q/E one main, A/D one retro) went; yaw stays on the mouse. `roll_left` / `roll_right` stay as actions with
no default key (the stick's diagonals roll on the pad), so a profile can still bind a plain roll. Caps Lock, Shift and B are free.
Ctrl is bound as a plain key (`key:Ctrl`, no modifier mask; `GodotInputSource` polls the physical key, so it never blocks another
key). The named `m1_classic` profile keeps layout B's keys. A user profile saved before the remap keeps its keys: the four
banked-roll actions are filled from the default only with keys the profile does not already use (`ControlProfile.from_config`),
so no key does two things.

Revised after the M1 play test on the maintainer's generic pad: yaw and roll swapped places (right stick X was
yaw, the D-pad was roll), and because that pad has no stick clicks, `target_ahead` moved onto a D-pad Up hold
(R3 still works where it exists). Revised again after the M3 play test (M3-T15, Q15): the right stick flies all three
axes by direction (pitch on up/down, yaw on left/right, roll on the diagonals), B cycles targets (tap next, hold
previous), D-pad Up toggles assist and D-pad Left / Right are left free; the pad has no
`target_ahead` (keyboard B, a Mouse 2 hold or the console give it). A saved profile with the old default pad layout
is moved onto the new one when it loads (its keys and mouse kept; `ControlProfile.PAD_LAYOUT_BEFORE_T15`); one with
its own pad bindings is left alone, with a warning. D-pad Left became the running lights (M3-T27, Q27), with key 5, the free key beside the
wing orders. A saved profile gets the action when it loads, like any new action; one that already uses D-pad Left keeps it, and its lights
are key 5 alone (m1_classic, which rolls on the D-pad, is the same). D-pad Right became the comms menu (M5-T07, D54), with Ctrl, the left
hand's free key; a saved profile gets it like any new action, and one that rolls on D-pad Right keeps that and gets Ctrl alone.

All via `InputMap` actions in `project.godot`; `device = -1` (any pad). Names are the Xbox-style names Godot/SDL3
use for the standard layout; any pad SDL3 recognises, generic XInput clones included, presents it.

| Action | Pad (Godot enum, index) | Keyboard | Type | Deadzone | Curve |
|---|---|---|---|---|---|
| `main_right` | RT `JOY_AXIS_TRIGGER_RIGHT` (axis 5, +) | W | analog 0..1 via `get_trigger` | 0.05 | linear |
| `main_left` | LT `JOY_AXIS_TRIGGER_LEFT` (axis 4, +) | W | analog 0..1 via `get_trigger` | 0.05 | linear |
| `retro_right` | RB `JOY_BUTTON_RIGHT_SHOULDER` (10) | S | hold | - | - |
| `retro_left` | LB `JOY_BUTTON_LEFT_SHOULDER` (9) | S | hold | - | - |
| `pitch_down` / `pitch_up` | Right stick Y `JOY_AXIS_RIGHT_Y` (axis 3, -/+): stick back = nose up; `Settings.invert_y` flips | none (the mouse's Y) | analog pair, split by direction (below) | radial 0.15 | expo 1.5 |
| `yaw_left` / `yaw_right` | Right stick X `JOY_AXIS_RIGHT_X` (axis 2, -/+): stick right = yaw right; the diagonals roll | none (the mouse's X) | analog pair with pitch, split by direction | radial 0.15 (one deadzone with pitch) | expo 1.5 |
| `roll_left` / `roll_right` | none (the right stick's diagonals) | none (M10-T104; m1_classic: Caps Lock / G) | hold, full roll, added to the stick's | - | - |
| `roll_left_climb` / `roll_right_climb` | none | Q / E | hold: full roll and `BANK_PITCH` (0.5) pitch up, added to the stick's (M10-T104) | - | - |
| `roll_left_dive` / `roll_right_dive` | none | Z / C | hold: full roll and `BANK_PITCH` (0.5) pitch down (M10-T104) | - | - |
| `strafe_left` / `strafe_right` | Left stick X `JOY_AXIS_LEFT_X` (axis 0, -/+) | A / D | analog pair | radial 0.15 | linear |
| `strafe_down` / `strafe_up` | Left stick Y `JOY_AXIS_LEFT_Y` (axis 1, +/-) | Ctrl / Space | analog pair | radial 0.15 | linear |
| `radial_up` / `radial_down` / `radial_left` / `radial_right` | **Left** stick `JOY_AXIS_LEFT_Y` / `JOY_AXIS_LEFT_X` (axes 1 and 0, M7-T37; the right stick is not read) | arrow keys | analog, a radial menu's pointer; read only while one is open, outside the control profiles | radial 0.15 | linear |
| `target_cycle` | B `JOY_BUTTON_B` (1) | none | tap or hold: a tap targets the nearest enemy (`target_nearest`) on release; a hold of 0.35 s opens the target menu | - | - |
| `target_next` | none (pad B, `target_cycle`) | T, mouse 2 | tap or hold, as `target_cycle` | - | - |
| `target_prev` | none | none | edge (bindable: the previous target) | - | - |
| `weapon_next` | D-pad `JOY_BUTTON_DPAD_DOWN` (12) | V, mouse 5 | edge | - | - |
| `target_ahead` | none | none (the B / mouse 2 hold) | edge | - | - |
| `fire` | A `JOY_BUTTON_A` (0) | mouse 1 | hold | - | - |
| `toggle_flight_assist` | D-pad `JOY_BUTTON_DPAD_UP` (11) | R | edge | - | - |
| `toggle_running_lights` | D-pad `JOY_BUTTON_DPAD_LEFT` (13) | 5 | edge (M3-T27) | - | - |
| `subsystem_next` | none: a long press (0.5 s, repeating) of `autotrack` (X) steps it, `HoldInteract.cycled` | 9 | edge (M10-T18: the targeted capital's next subsystem, the whole ship after the last) | - | - |
| `comms_menu` | D-pad `JOY_BUTTON_DPAD_RIGHT` (14) | F | edge (opens the comms menu, M5-T07; while it is open the same press closes it, M5-T46) | - | - |
| `brake` | R3 `JOY_BUTTON_RIGHT_STICK` (8) | X | hold; under an autopilot a press puts the view back on its destination instead (M10-T110) | - | - |
| `autotrack` | X `JOY_BUTTON_X` (2) | Tab, mouse 4 | edge (toggles auto-track; `InputAdapter.autotrack_on`); on a target that offers an interaction, tap (on release, under `target_hold_s`) or hold `interact_hold_s` (M7-T27, `HoldInteract`), the same on every binding; the HUD prompt names them all | - | - |
| `camera_look` | L3 `JOY_BUTTON_LEFT_STICK` (7) | mouse 3 (middle) | hold; under an autopilot free look needs no hold and a press puts the view back on its destination (M10-T110) | - | - |
| `toggle_camera` | Y `JOY_BUTTON_Y` (3) | G | edge | - | - |
| `reset_ship` | Back `JOY_BUTTON_BACK` (4) | Backspace | edge | - | - |
| `pause` | Start `JOY_BUTTON_START` (6) | Esc | edge | - | - |
| `debug_toggle_overlay` | none | F3 | edge (toggles `settings.show_overlay`) | - | - |
| `screenshot` | none | N, Print | edge (saves `user://screenshots/shot_<time>.png`) | - | - |
| *(console toggle, not an action)* | none | ` (physical `KEY_QUOTELEFT`, 96) | handled in `DebugConsole._input` | - | - |

Notes:
- Only axes 0-5 and buttons 0-14 are used. Guide (5) and SDL extras (paddles, misc, touchpad, ≥ 15) are not.
  No rumble, no impulse triggers, no light bar, no motion sensors.
- W and S are "both sides" keys: the same key is an event on two actions (W the two main pods, S the two retros). The mouse wheel is not an action (it cannot be held):
  `Main._input` (through `PlayerControls.input`) feeds wheel notches and mouse motion to `GodotInputSource`, which hands them to `InputAdapter` once per tick.
- The ` key belongs to the console alone: it is not an `InputMap` action and must never be bound to one (a test
  enforces it). While the console is open, Esc closes it instead of pausing (keyboard gameplay bindings are
  masked, §6.4).
- The fullscreen chord (the engine's `ui_toggle_fullscreen`: Alt+Enter, Ctrl+Cmd+F) belongs to `FullscreenChord`: it
  marks the chord's key handled before GUI and gameplay, and `GodotInputSource` reads that key as released until let go.
- `GodotInputSource` evaluates every action itself from its `InputMap` events by polling devices
  (`Input.get_joy_axis`, `is_joy_button_pressed`, `is_physical_key_pressed`, `is_mouse_button_pressed`), never via
  `Input.is_action_pressed`. That is what lets it mask keyboard and mouse per device class while the console is
  open: `Input` action state would still report keys typed into the prompt.
- Tap or hold (in `InputAdapter`): two buttons, on separate timers. Pad B (`target_cycle`) and keyboard B / Mouse 2
  (`target_next`): a press released before `Settings.target_hold_s` (default 0.35 s, counted in physics ticks) targets
  the nearest enemy (`target_nearest`) on the release tick; a press still held when it crosses the threshold opens the
  target menu once, on that tick, and its release gives nothing, so a hold never also taps and never repeats. A tap
  therefore acts on release, which costs nothing when picking a target.
  A console open/close (`resync_edges`) or `reset()` drops a press in progress on either. Many generic pads have no
  stick clicks (the maintainer's has neither R3 nor L3), so nothing needed to fly sits on them: R3 is the brake (also
  X on the keyboard) and the overlay toggle is F3.
- `target_ahead` samples the boresight when it fires, so the small stick jolt of an R3 click does not matter.
- The right stick by direction (`InputAdapter.split_stick`, M3-T15): within `STICK_SECTOR_HALF_DEG` (22.5°) of straight
  up or down it pitches, within it of straight left or right it yaws, and on the four diagonals between it rolls toward
  the side the stick leans (up-right and down-right roll right). One axis at a time, at the stick's deflection after
  deadzone and expo. The D-pad yaw ramp (`yaw_ramp_s`) went with it; `Settings` reads only schema keys, so an old
  file's line is ignored and dropped on the next `save`.
- Sticks: `Input.get_vector(neg_x, pos_x, neg_y, pos_y, Settings.stick_deadzone)` (radial deadzone with
  rescaling), then `sign(r)·|r|^1.5` on the right stick's length in `InputAdapter`. The right stick is one vector (x yaw,
  y pitch, split as above), so its three axes share the radial deadzone. The keyboard's roll keys (Q/E/Z/C by default) give full roll
  at once (no ramp), added to the stick's roll and clamped; yaw and pitch have no keys (the mouse flies them, §16 D38).

Generic-pad quirks, handled in the input layer (never in gameplay code):

- **Trigger range.** SDL3 normally reports triggers as 0..1; some generic pads or driver paths report -1..1
  (rest = -1), and some have digital triggers. `InputSource.get_trigger(action)` reads every
  `InputEventJoypadMotion` bound to the action from `InputMap` (so rebinding still works), takes the raw
  `Input.get_joy_axis(device, axis)` per connected pad and normalises it with that pad's calibrated rest through
  the pure `TriggerCalibration`: `clamp((raw - rest) / (1 - rest), 0, 1)`, then the trigger deadzone. Bound keys
  count as 1.0; the result is the max. Calibration samples 0.5 s of idle input at start-up and on
  `Input.joy_connection_changed`, snaps rest to 0 or -1, and stores it per pad GUID in `Settings`. Digital
  triggers simply report 0 or 1 (full side thrust).
- **Stick drift.** `Settings.stick_deadzone` default 0.15, adjustable to 0.30; radial with rescaling.
- **Wrong layout / D-pad as hat.** SDL3 maps recognised pads (hats included) to the standard enums. Otherwise the
  fix is an SDL mapping string, not code: `Settings` applies lines from `user://gamecontrollerdb.txt` with
  `Input.add_joy_mapping(line, true)` before the first frame. The overlay shows pad name, GUID and raw axes so a
  user can author that line.
- **Hot-plug.** Godot handles it; the input layer re-runs trigger calibration and the overlay updates.

Example serialised action (so the format is unambiguous):

```
[input]
main_right={
"deadzone": 0.05,
"events": [Object(InputEventJoypadMotion,"resource_local_to_scene":false,"resource_name":"","device":-1,"axis":5,"axis_value":1.0,"script":null), Object(InputEventKey,"resource_local_to_scene":false,"resource_name":"","device":-1,"window_id":0,"alt_pressed":false,"shift_pressed":false,"ctrl_pressed":false,"meta_pressed":false,"pressed":false,"keycode":0,"physical_keycode":69,"key_label":0,"unicode":0,"location":0,"echo":false,"script":null), Object(InputEventKey,"resource_local_to_scene":false,"resource_name":"","device":-1,"window_id":0,"alt_pressed":false,"shift_pressed":false,"ctrl_pressed":false,"meta_pressed":false,"pressed":false,"keycode":0,"physical_keycode":87,"key_label":0,"unicode":0,"location":0,"echo":false,"script":null)]
}
```

**Which pads the game sees (M8-T22).** The `Joypads` autoload reports the connected gamepads; it is diagnostics and never feeds
flight. `JoypadReport` (pure) holds the pads and the last events and words the log, the toast (`JoypadToast`), the front end's
"no gamepad" notice (under the main menu's list) and the `joypads` command; `JoypadDevices` is the seam over `Input` that tests replace, and in a test run no
hardware is read. In the menus `PadPresses` (pure) follows the joypad events `MenuFrame._input` receives and `PadDiagram` lights
those parts, so a player sees which button is which.

**Pad layout (M10-T63).** Bindings are positional (the Xbox 360 layout: `a` bottom, `b` right, `x` left, `y` top). `PadLayout`
(pure) names the layout in force (setting `pad_layout`: auto, xbox360, xbox_one, switch, playstation, generic; `Joypads` keeps
`PadLayout.active` current from the setting and the first pad's name and GUID) and words each pad part through
`PadLegend.tag_of`, so prompts, comms lines, hints and the mapping pages show the printed labels. SDL3 reports a Nintendo pad's
face buttons by label, so under the Switch layout A/B and X/Y are swapped where buttons are read, captured and lit, and on the
menus' `ui_*` pad actions (`PadUiBindings`).

### §6.2 Commands

```
class_name FlightCommand extends RefCounted   # consumed by the flight model; written by the player or an AI
var main_left: float    # 0..1  LT -> both left main nozzles
var main_right: float   # 0..1  RT -> both right main nozzles
var retro_left: float   # 0..1  LB (0 or 1 from a button; float keeps AI/HOTAS analog-ready)
var retro_right: float  # 0..1  RB
var strafe: Vector2     # x sway right, y heave up, -1..1 (radial)
var rot: Vector3        # pilot terms: x pitch up, y yaw right, z roll right; -1..1
var brake: bool         # held: all stop, and face face_dir_b if set (§5.5)
var toggle_assist: bool # edge, true for one tick
var face_dir_b: Vector3 # body frame (+X right, +Y up, -Z forward), any length, zero = none: what the brake
                        # turns the nose onto. Not a pilot input: the Ship writes it every tick from its
                        # TargetingController (line of sight to the selected target).

class_name CombatCommand extends RefCounted   # weapons + targeting; written by the player or an AI
var fire: bool          # held
var weapon_next: bool   # edge
var target_nearest: bool # edge (a tap of the target button, on release)
var target_prev: bool   # edge
var target_ahead: bool  # edge

class_name UiCommand extends RefCounted       # player-only
var toggle_camera: bool # edges, all of them
var camera_steps: int   # the wheel's notches this tick (+ out, - in)
var reset: bool
var pause: bool
var toggle_overlay: bool

class_name PilotCommand extends RefCounted
var flight: FlightCommand
var combat: CombatCommand
var ui: UiCommand
```

`InputAdapter.sample(source: InputSource, dt: float) -> PilotCommand` is the only place that knows action names.
Tests use `FakeInputSource` with scripted values; the real `GodotInputSource` is a thin wrapper over `Input` and
`InputMap`.

Why `face_dir_b` lives in `FlightCommand` (and is body-frame): the pure `FlightModel` sees only the command and
body-frame state, so the direction must arrive in the body frame, and the Ship is the one that knows its basis and
owns the `TargetingController`. Putting it in the command rather than a `compute` argument keeps one input type
for every pilot: an AI pilot selects a target and brakes exactly like the player, and pure tests or other hosts can
set it directly.

### §6.3 Combat functions behind the buttons (M1)

- **TargetingSystem** (pure). Candidates are `Array[TargetInfo]` (`id`, `display_name`, `faction`, `position`,
  `velocity`, `broadcast_range_m`), sensor range 25 km. Broadcasts (M3-T17, Q21): a candidate is within reach inside the
  sensor range or inside its own `Targetable.broadcast_range_m` (0 = none; nav buoys 1 000 km, allied ships 100 km, `INF`
  for hyperspace's gates), so it can be cycled to, selected and read out from there. Ranges are taken from this tick's
  World-local positions in 64-bit; the rebase keeps the World origin near the player, so they equal the universe distances
  to float32 rounding at that range (6 cm at 900 km, 64 m at 1e9 m).
  - `cycle_order(ship_pos)`: candidates in range, hostile ones first, each group nearest first; `select_prev` steps
    back through it, wrapping.
  - `select_ahead(ship_pos, forward)`: smallest angle between `forward` and the direction to the target, forward
    hemisphere only (< 90°), ties to the nearer; if none, the selection is unchanged.
  - `readout(ship_pos, ship_vel) -> TargetReadout`: `range_m`, `closing_mps = -(v_t - v_s)·(p_t - p_s) / range`
    (positive = closing), `angle_off_deg`. The selection clears when the target leaves the list or sensor range.
- **TargetingController** (node under the ship) gathers group `targetable` each physics tick, feeds the system,
  applies `CombatCommand` edges, emits `target_changed(id)`. `selected_offset()` is the live World-frame line of
  sight to the selection (zero without one); the Ship turns it into `FlightCommand.face_dir_b` every tick.
- **NavBuoy**: inert marker with a textured body (one shared mesh, so every buoy instances), a steady beacon mesh with a slow fade over it, a 10 °/s spin about its long axis, optional constant drift. No collision; cannot be shot. Five are spawned
  from `data/scenarios/free_flight.json` at 0.5-5 km; faction `neutral`.
- **Pulse cannon modes** (`PulseCannonGate`, pure): `ALTERNATING` (4 Hz, muzzles alternate) and `LINKED`
  (2 Hz, both muzzles together). `weapon_next` cycles and wraps; the cooldown carries over, so switching cannot
  raise the rate of fire. A craft with one muzzle has no modes (`has_modes`): the key does nothing and the HUD names none.
- **Capacitor** (`WeaponCapacitor`, pure, M2-T14): each projectile costs `cost_per_shot` (a linked volley is two),
  the store recharges at `recharge_per_s` up to `capacity`. Defaults 100 / 14 / 25 per s: empty to full in 4 s;
  a full store pays for 12 alternating shots (3 s) or 5 linked volleys at the full rates, after which sustained fire is
  held to 1.8 projectiles per second. The gate asks the capacitor before it commits a shot; a refused shot leaves the
  cooldown and the muzzle turn untouched. `PulseCannonGate.capacitor` is null (unlimited, as in M1) unless set;
  `PulseCannon` builds one from its `WeaponSpec` (`capacitor_capacity`, `capacitor_cost_per_shot`,
  `capacitor_recharge_per_s`, M2-T02).

### §6.4 Debug console (` key)

**Availability.** Always on, in every build and every scene (`settings.console_enabled`, default true). It is a
single-user personal project, so usefulness wins over gating. With `console_enabled = false` the ` key does nothing,
but startup scripts (`--console-exec`, autoexec) still run, so headless automation keeps working.

**Opening.** The physical ` key (`KEY_QUOTELEFT`, 96; physical so it stays the same key on non-US layouts) toggles
the console; so does the same position on an ISO board, which Wayland reports as `KEY_SECTION` (167) even when the layout types a
backtick there (M7-T39). Neither can be bound to an action. It is handled in `DebugConsole._input` before GUI and gameplay, marked handled (so the character never
reaches the prompt), and is never an `InputMap` action. Esc also closes it.

```
DebugConsole (autoload Node, PROCESS_MODE_ALWAYS so it works while paused)
├─ registry: ConsoleRegistry   pure: commands, state providers, parse / validate / execute, help, completion
├─ ConsoleUI (CanvasLayer 100) log + prompt; keyboard only; history; Tab completion
├─ FpsCounter (CanvasLayer 99) top-right: FPS + frame time (ms) + watched values; follows settings.show_fps
├─ ConsoleLogger (Logger)      OS.add_logger(): engine errors/warnings into the log. Called off the main
│                              thread, so it only appends to a Mutex-guarded queue that the console drains
└─ flags: DebugFlags           session-only cheats, never saved. M1: invulnerable
```

Pure, unit-tested pieces: `ConsoleTokenizer` (whitespace, "double quotes", `;` separates commands, `#` starts a
comment), `ConsoleCommand` + `ConsoleArg` (typed arguments: bool, int, float, string, enum, path, vec3; optional
with default; summary and usage strings), `ConsoleRegistry`, `ConsoleStateProvider` with the `ConsoleVars` helper,
`ConsoleHistory` (100 entries, persisted to `user://console_history.txt`), `ConsoleCompleter`, `ConsoleFormat`,
`ConsoleResult` (ok flag + output lines).

**Registration.** Subsystems register in `_ready` with themselves as owner; the registry drops an owner's entries
when it calls `unregister_owner(self)` in `_exit_tree`, and prunes freed owners on access. The console never
imports a subsystem: later milestones extend it only by registering.

```
func _ready() -> void:
    DebugConsole.registry.register_command(ConsoleCommand.new(&"assist", "Toggle or set flight assist",
        [ConsoleArg.bool_optional(&"state")]), _cmd_assist, self)
    DebugConsole.registry.register_provider(&"ship", ConsoleVars.new({
        &"speed":     {"get": func() -> float: return linear_velocity.length(), "type": TYPE_FLOAT, "unit": "m/s"},
        &"assist_on": {"get": func() -> bool: return assist_on, "set": set_assist, "type": TYPE_BOOL},
    }), self)
```

**State, not reflection.** State is read through `provider.key` paths from whitelisted providers only.
`get ship.queue_free` is "unknown key", never a call. Writable keys declare a setter, type and range; `set`
validates before calling. Values are formatted consistently (vectors to 2 decimals, units appended).

| Provider | Owner (task) | Keys (w = writable) |
|---|---|---|
| `settings` | Settings (T01/T07) | every schema key (w, typed, ranged) |
| `debug` | DebugConsole (T07) | `invulnerable` (w) |
| `time` | SimClock (T07) | `sim_time_s`, `warp`, `timescale` |
| `input` | GodotInputSource (T07) | `pads` (name, GUID, trigger rest, raw axes), `keyboard_masked`, last command fields |
| `ship` | Ship (T10) | `position`, `universe_position`, `velocity`, `speed`, `body_velocity`, `angular_rate_dps`, `assist_on` (w), `trim`, `pod_yaw`, `main_levels`, `retro_levels`, `mass_flow`, `fuel_kg` (w; M2-T14), `fuel_fraction` (0..1; 1 while `fuel_unlimited`) |
| `world` | WorldFrame (T09) | `origin`, `origin_velocity`, `auto_rebase_distance_m` (5 000 in the main scene), `rebases` (count, automatic and console), `rebase_us` (the last one's wall-clock cost, shift, handlers and end-of-tick reset; M3-T14) |
| `camera` | CameraRig (T12) | `mode` (w), `fov` |
| `weapons` | PulseCannon (T13) | `mode` (w), `cooldown_s`, `charge` (w, 0..1 capacitor; M2-T14) |
| `targeting` | `TargetingConsole` (`targeting_console.gd`, T14) | `selected` (w: display name or `none`), `range_m`, `closing_mps`, `candidates` |
| `render` | RenderStatus (M4-T31) | `renderer` (`forward_plus`, or `headless`), `fps`, `frame_ms`, `draw_calls`, `triangles`, `vram_mb` (the game's own), `vram_used_gb`, `vram_total_gb`, `vram_pct` (the whole card, from the driver's `mem_info_vram_*` files through `VramReading`, sampled at most every 0.5 s and only when asked; -1 where the driver reports none; M8-T20), `far_dots`, `gpu`, `gpu_ms`, `display`, `window` (M4-T41) |
| `lights` | LightRig (M3-T21) | `picked`, `candidates`, `active`, `cost_us` (§7.3) |

M1 commands:

| Command | Owner | Does |
|---|---|---|
| `help [command]` | console | list commands, or one command's usage |
| `clear` | console | clear the log |
| `state [provider]` | console | list providers, or every `key = value` of one |
| `get <path>` | console | one value, e.g. `get ship.speed` |
| `set <path> <value>` | console | type-checked write; for `settings.*` it applies now and is session-only until `save` |
| `toggle <path>` | console | flip a writable bool |
| `default <path>` | console | reset a setting to its default (session) |
| `save` / `revert` | console -> Settings | persist all settings to `user://settings.cfg` / reload them from disk |
| `watch <path>` / `unwatch <path\|all>` | console | live values under the FPS counter (max 8, session) |
| `fps [on\|off]` | console | shorthand for `toggle settings.show_fps` |
| `god [on\|off]` | console | shorthand for `toggle debug.invulnerable`; session-only, never saved. M1 has no damage; M2 hull damage on the player skips while it is set |
| `timescale <0.05..1>` | console | debug slow motion via `Engine.time_scale`, which scales physics delta and therefore `SimClock`. Capped at 1 in M1; real warp is `SimClock`'s job (M9 adds a `warp` command) |
| `exec <file>` | console | run commands from a `res://` or `user://` file |
| `wait <frames>` | console | delay the rest of the queue by N physics frames (scripts, headless runs) |
| `quit [code]` | console | quit with an exit code |
| `assist [on\|off]` | Ship | flight assist |
| `refuel [kg]` | Ship | refill the reaction-mass tank, or add `kg` (M2-T14) |
| `camera [cockpit\|chase]` | CameraRig | set, or toggle with no argument |
| `respawn` | Main | ship reset (same as Back) |
| `pause [on\|off]` | Main | tree pause (same as Start) |
| `rebase <dx> <dy> <dz>` | WorldFrame | manual `World.rebase()`. Since M3-T14 the main scene's automatic rebase brings the player back to the origin in the same tick, so `rebase -900000 0 0` ends with `world.origin` on the player and `world.rebases` up by two |

Weapon mode and target selection are reached with `set weapons.mode linked` and `set targeting.selected "NAV
BRAVO"` rather than extra commands.

**Settings.** `Settings` is schema-driven (`SettingsSchema`): every key has a type, default and range or choices.
`Settings.get_value(key)`, `Settings.set_value(key, value) -> Error` (validated, applies immediately, marks the key
unsaved, emits `changed(key, value)`), `reset(key)`, `save()`, `revert()`. Nothing is written to disk except by
`save` (an entry marked `"saved": false` lives for one run); `state settings` marks unsaved keys with `*`. M1 schema:

| Key | Type | Default | Range / choices |
|---|---|---|---|
| `mouse_sensitivity` | float | 1.0 | 0.1-12.0; higher is more sensitive, for the ship and the free look alike (`MouseFeel`: 1 is 1200 px/s for the full turn rate and 0.12 degrees of look per pixel). A file with the older `mouse_full_rate_px_s` and `mouse_look_deg_per_px` loads with the same feel (`SettingsSchema.converted`) |
| `mouse_look_ratio` | float | 1.0 | 0.005-70; console only: the free look's share of the sensitivity, other than 1 when an older file had tuned the two apart; the page's Defaults resets it too |
| `invert_y` | bool | false | the ship's pitch, by the right stick and the mouse |
| `invert_look_y` | bool | false | the free look's up and down, by the same; a file from before it takes the value of `invert_y`, which turned both |
| `stick_deadzone` | float | 0.15 | 0.0-0.30 |
| `trigger_deadzone` | float | 0.05 | 0.0-0.20 |
| `target_hold_s` | float | 0.35 | 0.15-1.0 |
| `interact_hold_s` | float | 2.0 | 0.5-5.0 | M7-T27: how long X is held to run the selected target's interaction (§20.5) |
| `target_menu_blur` | float | 0.35 | 0.0-1.0 | M5-T44: focus pull strength while a radial menu is open; 0 is off |
| `assist_default` | bool | true | |
| `fuel_unlimited` | bool | true | M2-T14: reaction mass is never drawn down and the fuel gauge stays full; off = finite tank |
| `camera_default` | enum | `chase` | `chase`, `cockpit` |
| `chase_distance` | enum | `normal` | `nearer` (0.75), `normal`, `farther` (1.5 times the ship's own distance): the chase camera in every ship, at once, at the same angle; the mouse wheel picks it too, with a glide |
| `camera_chase_smoothing_s` | float | 0.0 | 0.0-0.5 (0 = rigid chase camera) |
| `show_overlay` | bool | false | For the run only: not saved, a value in the file ignored; `--show-overlay` |
| `show_fps` | bool | false | |
| `console_enabled` | bool | true | |
| `console_pause_on_open` | bool | false | |

Pad calibration (`[pads]`, trigger rest per GUID) is data, not a setting: read-only through `state input`.

**Input and time while open.**
- Keyboard and mouse gameplay input are masked: `GodotInputSource` drops key and mouse bindings while
  `DebugConsole.captures_keyboard()` (§6.1), so typing `w` never thrusts. On open and close, `InputAdapter`
  re-seeds its edge state from the current state, so nothing fires on the transition.
- The gamepad keeps flying. It is never used for typing, and the console's main job is watching live state
  (`watch ship.speed`) while you fly. The console UI swallows joypad *events*, so pad buttons cannot navigate or
  activate the prompt; gameplay polls devices and is unaffected.
- Sim time keeps running: the ship simply coasts (Newtonian) while your hands are on the keyboard.
  `settings.console_pause_on_open` pauses the tree while the console is open, and `pause` works either way.

**FPS counter vs overlay.** The debug overlay (F3, `settings.show_overlay`; no pad button) is the full readout and keeps its FPS
line. The FPS counter is a separate minimal label owned by `DebugConsole`, so it works in every scene and while
the overlay is hidden; watched values are drawn under it.

**Output and automation.**
- Every command line and its output go to the log and to stdout (`[console] > get ship.speed`,
  `[console] ship.speed = 42.10 m/s`); errors go to stderr (`[console] error: unknown key 'ship.sped' (did you
  mean ship.speed?)`). Headless tests and agents grep these lines.
- Startup scripts run one physics frame after the current scene's `_ready`, so its providers exist: first
  `user://autoexec.cfg` (one command per line, if present), then the command-line user arguments
  `--console-file=<path>` and `--console-exec="cmd; cmd"`. With `--console-strict`, the first error quits with exit
  code 1. Example: `godot --headless --path . -- --console-exec="wait 60; state ship; quit"`.

**Command list.** `info.md` (repository root) lists every console command and state provider with its arguments and where it exists; `tests/integration/test_console_command_list.gd` fails when a registered one is missing from it, so a task that adds a command updates `info.md` in the same commit.

**UI.** Top 40 % of the screen, translucent panel, monospace (the one place that is not in the game's fonts, M8-T21), prompt `>`, Up/Down history, Tab completion (command
names, then provider paths, setting keys and enum values; repeated Tab cycles), PageUp/PageDown scroll, 1000-line
ring buffer; engine errors in red and warnings in yellow from `ConsoleLogger`.
