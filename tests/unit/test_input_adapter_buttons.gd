extends GutTest
## The input adapter's buttons: the target button's tap and hold, held actions, auto-track, camera look, the mouse, the
## wheel and pad B's tap and hold.

const DT := 1.0 / 60.0

var adapter: InputAdapter
var source: FakeInputSource


func before_each() -> void:
	adapter = InputAdapter.new()
	source = FakeInputSource.new()


# --- The target button: tap = the nearest enemy (on release), hold = the target menu (once, at the threshold) -----------


## Holds the tap-or-hold button for `ticks` samples of `dt`, then releases it for one more. Returns the ticks its tap
## (`next`: `CombatCommand.target_nearest`) and its hold (`ahead`: `UiCommand.target_menu_open`) fired on, and whether
## anything of the old behaviour (cycling, nearest the nose) fired at all.
func _press_for(ticks: int, dt: float = DT) -> Dictionary:
	var next_ticks: Array[int] = []
	var ahead_ticks: Array[int] = []
	var old: bool = false
	source.hold(InputAdapter.TARGET_NEXT)
	for i: int in ticks + 1:
		if i == ticks:
			source.release(InputAdapter.TARGET_NEXT)
		var cmd: PilotCommand = adapter.sample(source, dt)
		if cmd.combat.target_nearest:
			next_ticks.append(i)
		if cmd.ui.target_menu_open:
			ahead_ticks.append(i)
		old = old or cmd.combat.target_next or cmd.combat.target_ahead or cmd.combat.target_prev
	return {"next": next_ticks, "ahead": ahead_ticks, "old": old}


func test_target_hold_default_matches_the_setting() -> void:
	assert_almost_eq(adapter.target_hold_s, InputAdapter.TARGET_HOLD_S, 1e-9)
	assert_almost_eq(float(SettingsSchema.new().get_default(&"target_hold_s")), InputAdapter.TARGET_HOLD_S, 1e-9)


func test_short_tap_selects_next_target_on_release() -> void:
	var r: Dictionary = _press_for(3)
	assert_eq(r["next"], [3] as Array[int], "target_nearest once, on the release tick")
	assert_eq(r["ahead"], [] as Array[int], "a tap never opens the menu")
	assert_false(r["old"], "the button no longer cycles or picks the target nearest the nose")


func test_tap_just_under_the_threshold_is_still_a_tap() -> void:
	var ticks: int = ceili(adapter.target_hold_s / DT - 1e-6) - 1  # 20 ticks = 0.333 s at 60 Hz
	var r: Dictionary = _press_for(ticks)
	assert_eq(r["next"], [ticks] as Array[int])
	assert_eq(r["ahead"], [] as Array[int])


func test_hold_targets_ahead_once_at_the_threshold_and_never_cycles() -> void:
	var crossing: int = ceili(adapter.target_hold_s / DT - 1e-6) - 1  # tick index 20: the 21st tick held = 0.35 s
	var r: Dictionary = _press_for(60)
	assert_eq(r["ahead"], [crossing] as Array[int], "the target menu once, when the hold crosses %.2f s" % adapter.target_hold_s)
	assert_eq(r["next"], [] as Array[int], "the release after a hold does not tap")
	assert_false(r["old"], "a hold is no longer the target nearest the nose")


func test_hold_threshold_is_tunable() -> void:
	adapter.target_hold_s = 0.5
	var r: Dictionary = _press_for(40, 0.05)
	assert_eq(r["ahead"], [9] as Array[int], "10 ticks of 0.05 s")
	assert_eq(r["next"], [] as Array[int])
	adapter.target_hold_s = 0.15
	r = _press_for(2, 0.05)
	assert_eq(r["next"], [2] as Array[int], "0.10 s held: a tap (the release tick does not count as held)")
	assert_eq(r["ahead"], [] as Array[int])
	r = _press_for(3, 0.05)
	assert_eq(r["ahead"], [2] as Array[int], "0.15 s held: the hold")
	assert_eq(r["next"], [] as Array[int])


func test_the_target_ahead_key_targets_ahead_on_the_press() -> void:
	source.hold(InputAdapter.TARGET_AHEAD)
	var cmd: PilotCommand = adapter.sample(source, DT)
	assert_true(cmd.combat.target_ahead)
	assert_false(cmd.combat.target_next)


func test_console_transition_drops_a_press_in_progress() -> void:
	source.hold(InputAdapter.TARGET_NEXT, 1.0, true)  # B held on the keyboard
	adapter.sample(source, DT)
	source.keyboard_mouse_enabled = false  # console opens: B now reads released
	adapter.resync_edges(source)
	var cmd: PilotCommand = adapter.sample(source, DT)
	assert_false(cmd.combat.target_nearest, "no phantom tap from the mask")
	source.keyboard_mouse_enabled = true  # console closes with B still down
	adapter.resync_edges(source)
	var fired: bool = false
	for i: int in 60:
		var held: PilotCommand = adapter.sample(source, DT)
		fired = fired or held.combat.target_nearest or held.ui.target_menu_open
	source.release_all()
	var released: PilotCommand = adapter.sample(source, DT)
	assert_false(fired or released.combat.target_nearest or released.ui.target_menu_open, "a press already down at the transition never fires")


func test_reset_drops_a_press_in_progress() -> void:
	source.hold(InputAdapter.TARGET_NEXT)
	adapter.sample(source, DT)
	adapter.reset()
	source.release_all()
	assert_false(adapter.sample(source, DT).combat.target_nearest)


func test_held_actions() -> void:
	source.hold(InputAdapter.FIRE)
	source.hold(InputAdapter.BRAKE)
	for i: int in 3:
		var cmd: PilotCommand = adapter.sample(source, DT)
		assert_true(cmd.combat.fire)
		assert_true(cmd.flight.brake)


func test_keyboard_mask_drops_keys_but_not_pad() -> void:
	source.hold(InputAdapter.MAIN_RIGHT, 1.0, true)  # E on the keyboard
	source.hold(InputAdapter.MAIN_LEFT, 0.6)  # LT on the pad
	source.keyboard_mouse_enabled = false
	var flight: FlightCommand = adapter.sample(source, DT).flight
	assert_eq(flight.main_right, 0.0, "typing w in the console never thrusts")
	assert_almost_eq(flight.main_left, 0.6, 1e-9, "the pad keeps flying")


func test_mask_toggle_with_key_held_fires_no_edge() -> void:
	source.hold(InputAdapter.TOGGLE_CAMERA, 1.0, true)  # Tab held
	adapter.sample(source, DT)  # edge consumed
	source.keyboard_mouse_enabled = false  # console opens
	adapter.resync_edges(source)
	assert_false(adapter.sample(source, DT).ui.toggle_camera)
	source.keyboard_mouse_enabled = true  # console closes, Tab still down
	adapter.resync_edges(source)
	assert_false(adapter.sample(source, DT).ui.toggle_camera, "no phantom edge on unmask")


func test_last_command_is_kept() -> void:
	source.hold(InputAdapter.MAIN_RIGHT, 0.4)
	var cmd: PilotCommand = adapter.sample(source, DT)
	assert_eq(adapter.last, cmd)
	assert_almost_eq(float(cmd.flight.to_dict()["main_right"]), 0.4, 1e-9)


# --- Auto-track, camera look, mouse, wheel ------------------------------------------------------------------------


func test_autotrack_is_a_toggle_and_brake_is_separate() -> void:
	source.hold(InputAdapter.AUTOTRACK)
	var cmd: PilotCommand = adapter.sample(source, DT)
	assert_true(cmd.flight.autotrack, "first press: on")
	assert_false(cmd.flight.brake, "X no longer brakes")
	assert_true(adapter.sample(source, DT).flight.autotrack, "holding it does not toggle again")
	source.release(InputAdapter.AUTOTRACK)
	assert_true(adapter.sample(source, DT).flight.autotrack, "letting go leaves it on")
	source.hold(InputAdapter.AUTOTRACK)
	assert_false(adapter.sample(source, DT).flight.autotrack, "second press: off")
	source.release(InputAdapter.AUTOTRACK)
	source.hold(InputAdapter.BRAKE)
	cmd = adapter.sample(source, DT)
	assert_true(cmd.flight.brake)
	assert_false(cmd.flight.autotrack)


func test_reset_switches_autotrack_off() -> void:
	source.hold(InputAdapter.AUTOTRACK)
	adapter.sample(source, DT)
	assert_true(adapter.autotrack_on)
	adapter.reset()
	assert_false(adapter.autotrack_on)


func test_the_mouse_speed_is_the_turn_rate_and_stopping_the_mouse_stops_the_turn() -> void:
	adapter.mouse_full_rate_px_s = 1200.0
	# 20 px in a 1/60 s tick is 1200 px/s: a full-rate command once the smoothing has caught up.
	var yaw: float = 0.0
	for i: int in 30:
		source.push_mouse(Vector2(20.0, 0.0))
		yaw = adapter.sample(source, DT).flight.rot.y
	assert_almost_eq(yaw, 1.0, 0.01, "mouse right = yaw right at full rate")
	var cmd: PilotCommand
	for i: int in 30:
		cmd = adapter.sample(source, DT)
	assert_eq(cmd.flight.rot.y, 0.0, "a still mouse is no turn")


func test_the_mouse_pulled_back_pitches_up_and_invert_flips_it() -> void:
	adapter.mouse_full_rate_px_s = 1200.0
	var pitch: float = 0.0
	for i: int in 30:
		source.push_mouse(Vector2(0.0, 10.0))  # toward the user (screen down)
		pitch = adapter.sample(source, DT).flight.rot.x
	assert_gt(pitch, 0.4, "pulled back = nose up")
	adapter.reset()
	adapter.invert_y = true
	for i: int in 30:
		source.push_mouse(Vector2(0.0, 10.0))
		pitch = adapter.sample(source, DT).flight.rot.x
	assert_lt(pitch, -0.4, "inverted")


func test_camera_look_gives_the_stick_and_mouse_to_the_camera() -> void:
	adapter.stick_deadzone = 0.0
	source.hold(InputAdapter.CAMERA_LOOK)
	source.hold(InputAdapter.YAW_RIGHT, 1.0)
	source.hold(InputAdapter.PITCH_UP, 1.0)  # stick pulled back
	source.push_mouse(Vector2(30.0, -10.0))
	var cmd: PilotCommand = adapter.sample(source, DT)
	assert_true(cmd.ui.look_active)
	assert_eq(cmd.flight.rot.x, 0.0, "no pitch while looking")
	assert_eq(cmd.flight.rot.z, 0.0, "no roll while looking")
	assert_eq(cmd.flight.rot.y, 0.0, "no yaw while looking")
	assert_gt(cmd.ui.look_stick.x, 0.6, "stick right = look right (a full diagonal is 0.707 each)")
	assert_lt(cmd.ui.look_stick.y, -0.6, "stick pulled back = look down, as on a camera stick")
	assert_eq(cmd.ui.look_mouse_px, Vector2(30.0, 10.0), "the mouse up is look up")
	source.release_all()
	cmd = adapter.sample(source, DT)
	assert_false(cmd.ui.look_active)
	assert_eq(cmd.ui.look_stick, Vector2.ZERO)


func test_each_inversion_turns_its_own_and_not_the_others() -> void:
	adapter.stick_deadzone = 0.0
	for under_autopilot: bool in [false, true]:
		adapter.reset()
		adapter.autopilot_look = under_autopilot
		source.release_all()
		if not under_autopilot:
			source.hold(InputAdapter.CAMERA_LOOK)
		source.hold(InputAdapter.PITCH_UP, 1.0)  # stick pulled back
		for ship: bool in [false, true]:
			adapter.invert_y = ship
			adapter.invert_look_y = false
			source.push_mouse(Vector2(30.0, -10.0))
			var ui: UiCommand = adapter.sample(source, DT).ui
			assert_almost_eq(ui.look_stick.y, -1.0, 1e-6, "Invert pitch leaves the look alone")
			assert_eq(ui.look_mouse_px, Vector2(30.0, 10.0))
			adapter.invert_look_y = true
			source.push_mouse(Vector2(30.0, -10.0))
			ui = adapter.sample(source, DT).ui
			assert_almost_eq(ui.look_stick.y, 1.0, 1e-6, "the stick pulled back looks up")
			assert_eq(ui.look_mouse_px, Vector2(30.0, -10.0), "the mouse pushed forward looks down; left and right stay")
	adapter.reset()
	adapter.autopilot_look = false
	adapter.invert_y = false
	source.release_all()
	source.hold(InputAdapter.PITCH_UP, 1.0)
	assert_almost_eq(adapter.sample(source, DT).flight.rot.x, 1.0, 1e-6, "and Invert free look leaves the ship's pitch alone")


func test_the_mouse_does_not_turn_the_ship_while_looking() -> void:
	source.hold(InputAdapter.CAMERA_LOOK)
	var cmd: PilotCommand
	for i: int in 10:
		source.push_mouse(Vector2(50.0, 50.0))
		cmd = adapter.sample(source, DT)
	assert_eq(cmd.flight.rot, Vector3.ZERO)


func test_under_an_autopilot_the_stick_and_mouse_look_with_no_button_held() -> void:
	adapter.stick_deadzone = 0.0
	adapter.autopilot_look = true  # the autopilot's free look
	source.hold(InputAdapter.YAW_RIGHT, 1.0)
	source.push_mouse(Vector2(20.0, 0.0))
	var cmd: PilotCommand = adapter.sample(source, DT)
	assert_eq(cmd.flight.rot, Vector3.ZERO, "the ship is not steered")
	assert_almost_eq(cmd.ui.look_stick.x, 1.0, 1e-6, "the stick looks right")
	assert_eq(cmd.ui.look_mouse_px, Vector2(20.0, 0.0))
	assert_false(cmd.ui.look_active, "L3 is not held")
	assert_false(cmd.ui.look_reset)


func test_under_an_autopilot_l3_and_r3_reset_the_view_and_r3_does_not_brake() -> void:
	adapter.autopilot_look = true
	for case: Array in [[InputAdapter.CAMERA_LOOK, false], [InputAdapter.BRAKE, false], [InputAdapter.CAMERA_LOOK, true],
			[InputAdapter.BRAKE, true]]:
		var action: StringName = case[0]
		source.hold(action, 1.0, case[1])  # the pad's L3 / R3, or the middle mouse / X on the keyboard side
		var cmd: PilotCommand = adapter.sample(source, DT)
		assert_true(cmd.ui.look_reset, "%s resets the view" % action)
		assert_false(cmd.flight.brake, "%s does not brake" % action)
		assert_false(cmd.ui.interact, "nor abort")
		assert_false(adapter.sample(source, DT).ui.look_reset, "once per press")
		source.release_all()
		adapter.sample(source, DT)


func test_a_button_held_as_the_autopilot_takes_over_does_not_reset() -> void:
	source.hold(InputAdapter.BRAKE)
	assert_true(adapter.sample(source, DT).flight.brake, "flying by hand, R3 brakes")
	adapter.autopilot_look = true
	var cmd: PilotCommand = adapter.sample(source, DT)
	assert_false(cmd.ui.look_reset, "held from before: no reset")
	assert_false(cmd.flight.brake)
	adapter.autopilot_look = false
	assert_true(adapter.sample(source, DT).flight.brake, "handed back: R3 brakes again")
	assert_false(adapter.last.ui.look_reset)


func test_the_wheel_cycles_targets() -> void:
	source.push_wheel(1)
	var cmd: PilotCommand = adapter.sample(source, DT)
	assert_true(cmd.combat.target_next, "wheel toward the user = next")
	assert_false(cmd.combat.target_prev)
	source.push_wheel(-1)
	cmd = adapter.sample(source, DT)
	assert_true(cmd.combat.target_prev, "wheel away = previous")
	assert_false(cmd.combat.target_next)
	cmd = adapter.sample(source, DT)
	assert_false(cmd.combat.target_prev, "one notch, one step")


# --- pad B: tap the nearest enemy, hold the target menu ---------------------------------------------------------------


func _press_cycle_for(ticks: int) -> Dictionary:
	var seen: Dictionary = {"tap": 0, "menu": 0, "old": 0}
	for i: int in ticks + 3:
		if i == 0:
			source.hold(InputAdapter.TARGET_CYCLE)
		elif i == ticks:
			source.release(InputAdapter.TARGET_CYCLE)
		var cmd: PilotCommand = adapter.sample(source, DT)
		seen["tap"] += int(cmd.combat.target_nearest)
		seen["menu"] += int(cmd.ui.target_menu_open)
		seen["old"] += int(cmd.combat.target_next) + int(cmd.combat.target_prev) + int(cmd.combat.target_ahead)
	return seen


func test_pad_b_tapped_picks_the_nearest_enemy_on_release() -> void:
	assert_eq(_press_cycle_for(5), {"tap": 1, "menu": 0, "old": 0})


func test_pad_b_held_opens_the_target_menu_once_and_never_repeats() -> void:
	assert_eq(_press_cycle_for(int(InputAdapter.TARGET_HOLD_S / DT) + 120), {"tap": 0, "menu": 1, "old": 0},
			"a long press asks for the menu once; it no longer steps back a target")


func test_the_two_tap_or_hold_buttons_run_on_separate_timers() -> void:
	source.hold(InputAdapter.TARGET_NEXT, 1.0, true)  # keyboard B
	for i: int in 15:
		adapter.sample(source, DT)
	source.hold(InputAdapter.TARGET_CYCLE)  # pad B, pressed later
	var holds: int = 0
	for i: int in 15:
		holds += int(adapter.sample(source, DT).ui.target_menu_open)
	assert_eq(holds, 1, "keyboard B reached its hold; pad B has not yet")
	for i: int in 15:
		holds += int(adapter.sample(source, DT).ui.target_menu_open)
	assert_eq(holds, 2, "pad B reaches its own later")


func test_reset_and_focus_changes_drop_a_pad_b_press() -> void:
	source.hold(InputAdapter.TARGET_CYCLE)
	adapter.sample(source, DT)
	adapter.reset()
	source.release(InputAdapter.TARGET_CYCLE)
	assert_false(adapter.sample(source, DT).combat.target_nearest, "reset: no tap on the release")
	source.hold(InputAdapter.TARGET_CYCLE)
	adapter.sample(source, DT)
	adapter.resync_edges(source)
	for i: int in 60:
		assert_false(adapter.sample(source, DT).ui.target_menu_open, "resync: the press in progress never fires")
