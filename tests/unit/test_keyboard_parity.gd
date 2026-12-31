extends GutTest
## Keyboard parity (maintainer, M7-T27): anything the pad can do, the keyboard and mouse can do too. Every action with a pad
## binding has a key or mouse binding in each built-in layout; the auto-track key splits into tap and hold exactly as the pad's
## X does; and the HUD names the one in use (`HOLD X`, `HOLD TAB / MOUSE 4`).

const DT: float = 1.0 / 60.0
## Pad bindings the mouse stands in for: the right stick turns the ship, the mouse's motion does the same (`InputAdapter`).
const MOUSE_MOTION: Array[StringName] = [InputAdapter.PITCH_DOWN, InputAdapter.PITCH_UP, InputAdapter.YAW_LEFT,
		InputAdapter.YAW_RIGHT]
const BUILTIN: Array[String] = ["default", "m1_classic"]
## Pad actions whose keyboard side is a twin action with the same behaviour: pad B's target button and keyboard T / Mouse 2 are
## separate actions on one tap-or-hold rule (`InputAdapter.TAP_HOLD`), each on its own timer.
const KEYBOARD_TWIN: Dictionary = {InputAdapter.TARGET_CYCLE: InputAdapter.TARGET_NEXT}

var _source: GodotInputSource = null


func before_all() -> void:
	ControlProfiles.store.default_profile().apply_to_input_map()


func after_each() -> void:
	_release_tab()
	_source = null


func _profile(profile_name: String) -> ControlProfile:
	var loaded: Dictionary = ControlProfiles.store.load_profile(profile_name)
	assert_true(bool(loaded.get("ok", false)), "%s loads: %s" % [profile_name, loaded.get("errors", [])])
	return loaded.get("profile") as ControlProfile


func test_every_pad_action_has_a_key_or_mouse_binding_in_each_layout() -> void:
	for profile_name: String in BUILTIN:
		var profile: ControlProfile = _profile(profile_name)
		if profile == null:
			continue
		for action: StringName in InputAdapter.ACTIONS:
			var descriptors: PackedStringArray = profile.descriptors_for(action)
			var on_pad: bool = false
			var off_pad: bool = false
			for d: String in descriptors:
				on_pad = on_pad or d.begins_with("pad:")
				off_pad = off_pad or d.begins_with("key:") or d.begins_with("mouse:")
			if on_pad and KEYBOARD_TWIN.has(action):
				var twin: StringName = KEYBOARD_TWIN[action]
				assert_true(InputAdapter.TAP_HOLD.has(action) and InputAdapter.TAP_HOLD.has(twin), "%s and %s share one rule" % [action, twin])
				off_pad = false
				for d: String in profile.descriptors_for(twin):
					off_pad = off_pad or d.begins_with("key:") or d.begins_with("mouse:")
				assert_true(off_pad, "%s: %s's keyboard twin %s has a key or mouse button" % [profile_name, action, twin])
			elif on_pad and not MOUSE_MOTION.has(action):
				assert_true(off_pad, "%s: %s is on the pad (%s) but has no key or mouse button" % [profile_name, action,
						", ".join(descriptors)])


func test_the_radial_menus_are_driven_from_the_keyboard_too() -> void:
	for action: StringName in InputAdapter.RADIAL_ACTIONS:
		var key: bool = false
		for event: InputEvent in InputMap.action_get_events(action):
			key = key or event is InputEventKey
		assert_true(key, "%s has a key (arrows, Enter, Backspace)" % action)


func test_binding_names_name_the_pad_the_key_and_the_mouse() -> void:
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_X
	var key := InputEventKey.new()
	key.physical_keycode = KEY_TAB
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_XBUTTON1
	var events: Array[InputEvent] = [pad, key, mouse]
	assert_eq(BindingNames.short(events), "X / TAB / MOUSE 4")
	var keys_only: Array[InputEvent] = [key]
	assert_eq(BindingNames.short(keys_only), "TAB", "a layout with no pad button names only its key")
	assert_eq(BindingNames.of_action(InputAdapter.AUTOTRACK), "X / TAB / MOUSE 4", "the default layout")


# --- the auto-track key through the real input source -----------------------------------------------------------------


func _tab(pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_TAB
	event.keycode = KEY_TAB
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _release_tab() -> void:
	if Input.is_physical_key_pressed(KEY_TAB):
		_tab(false)


# Holds Tab for `ticks` samples, then lets go for one; returns how often the interaction fired and the bar's peak.
func _press_tab(adapter: InputAdapter, ticks: int) -> Dictionary:
	var fired: int = 0
	var peak: float = 0.0
	_tab(true)
	for i: int in ticks:
		var cmd: PilotCommand = adapter.sample(_source, DT)
		fired += int(cmd.ui.interact)
		peak = maxf(peak, cmd.ui.interact_progress)
	_tab(false)
	var last: PilotCommand = adapter.sample(_source, DT)
	fired += int(last.ui.interact)
	return {"fired": fired, "peak": peak, "after": last.ui.interact_progress}


func test_the_keyboard_taps_and_holds_like_the_pads_x() -> void:
	_source = GodotInputSource.new()
	_source.keyboard_mouse_enabled = true
	var adapter := InputAdapter.new()
	_tab(true)
	assert_true(_source.is_pressed(InputAdapter.AUTOTRACK), "Tab is the auto-track key (M10-T104; the pad's X)")
	_tab(false)
	adapter.interaction_offered = true
	var tap: Dictionary = _press_tab(adapter, 5)
	assert_true(adapter.autotrack_on, "a tap of Tab toggles auto-track, on the release")
	assert_eq(tap["fired"], 0)
	assert_eq(tap["peak"], 0.0, "a tap never shows the bar")
	var hold: Dictionary = _press_tab(adapter, 125)
	assert_eq(hold["fired"], 1, "a 2 s hold of Tab runs the interaction once")
	assert_true(adapter.autotrack_on, "and leaves auto-track as it was")
	assert_gt(hold["peak"], 0.9, "the bar filled")
	var half: Dictionary = _press_tab(adapter, 60)
	assert_eq(half["fired"], 0, "let go halfway, it is cancelled")
	assert_eq(half["after"], 0.0, "and the bar empties")
	adapter.interaction_offered = false
	_press_tab(adapter, 3)
	assert_false(adapter.autotrack_on, "with nothing offered Tab toggles at once, as before")


# --- the left-hand remap (M10-T104, Q125) through the real input source --------------------------------------------------------


func _key(key: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.keycode = key
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


# One sample with `key` held, then lets it go.
func _sample_with(adapter: InputAdapter, key: Key) -> PilotCommand:
	_key(key, true)
	var cmd: PilotCommand = adapter.sample(_source, DT)
	_key(key, false)
	return cmd


func test_t_taps_and_holds_like_the_pads_b() -> void:
	_source = GodotInputSource.new()
	_source.keyboard_mouse_enabled = true
	var adapter := InputAdapter.new()
	_key(KEY_T, true)
	var tapped: bool = false
	for i: int in 5:
		tapped = tapped or adapter.sample(_source, DT).combat.target_nearest
	_key(KEY_T, false)
	tapped = tapped or adapter.sample(_source, DT).combat.target_nearest
	assert_true(tapped, "a tap of T picks the nearest enemy, as pad B does")
	_key(KEY_T, true)
	var menu: bool = false
	for i: int in 30:
		menu = menu or adapter.sample(_source, DT).ui.target_menu_open
	_key(KEY_T, false)
	adapter.sample(_source, DT)
	assert_true(menu, "a hold of T opens the target menu, as pad B does")


func test_each_flight_key_gives_its_command() -> void:
	_source = GodotInputSource.new()
	_source.keyboard_mouse_enabled = true
	var adapter := InputAdapter.new()
	var f: FlightCommand = _sample_with(adapter, KEY_W).flight
	assert_true(f.main_left == 1.0 and f.main_right == 1.0, "W: both mains")
	f = _sample_with(adapter, KEY_S).flight
	assert_true(f.retro_left == 1.0 and f.retro_right == 1.0, "S: both retros")
	assert_lt(_sample_with(adapter, KEY_A).flight.strafe.x, -0.9, "A: strafe left")
	assert_gt(_sample_with(adapter, KEY_D).flight.strafe.x, 0.9, "D: strafe right")
	assert_gt(_sample_with(adapter, KEY_SPACE).flight.strafe.y, 0.9, "Space: ascend")
	assert_lt(_sample_with(adapter, KEY_CTRL).flight.strafe.y, -0.9, "Ctrl: descend")
	assert_true(_sample_with(adapter, KEY_X).flight.brake, "X: full stop")
	assert_true(_sample_with(adapter, KEY_R).flight.toggle_assist, "R: flight assist")
	assert_true(_sample_with(adapter, KEY_G).ui.toggle_camera, "G: the camera")
	assert_true(_sample_with(adapter, KEY_F).ui.comms_open, "F: the comms menu")
	assert_false(_sample_with(adapter, KEY_SPACE).combat.fire, "Space no longer fires: the left mouse button does")
	# Banked rolls: (pitch, roll), + is nose up and roll right.
	var banks: Dictionary = {KEY_Q: Vector2(1.0, -1.0), KEY_E: Vector2(1.0, 1.0), KEY_Z: Vector2(-1.0, -1.0), KEY_C: Vector2(-1.0, 1.0)}
	for key: Key in banks:
		var rot: Vector3 = _sample_with(adapter, key).flight.rot
		var want: Vector2 = banks[key]
		assert_almost_eq(rot.x, want.x * InputAdapter.BANK_PITCH, 1e-6, "%s pitch" % OS.get_keycode_string(key))
		assert_almost_eq(rot.z, want.y, 1e-6, "%s roll" % OS.get_keycode_string(key))
		assert_almost_eq(rot.y, 0.0, 1e-6, "%s: no yaw" % OS.get_keycode_string(key))


# --- the skip on an autopilot leg (M10-T110, Q136) --------------------------------------------------------------------------


func _mouse_button(button: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


# The shot skip's key (the left mouse button, A's) skips an autopilot leg with no shot on screen as A does and fires nothing;
# Esc (Start's key) still opens the pause menu there.
func test_the_skip_key_skips_a_shotless_autopilot_leg_and_esc_still_pauses() -> void:
	_source = GodotInputSource.new()
	_source.keyboard_mouse_enabled = true
	var adapter := InputAdapter.new()
	adapter.autopilot_look = true  # as `Main` sets them while an autopilot flies the ship
	adapter.taps_blocked = true
	var lock := ControlLock.new()
	assert_false(lock.apply(adapter.sample(_source, DT), true, false, true), "nothing pressed")
	_mouse_button(MOUSE_BUTTON_LEFT, true)
	var pc: PilotCommand = adapter.sample(_source, DT)
	_mouse_button(MOUSE_BUTTON_LEFT, false)
	assert_true(pc.combat.fire, "the left mouse button is A's key")
	assert_true(lock.apply(pc, true, false, true), "it skips the leg")
	assert_false(pc.combat.fire, "and fires nothing")
	pc = _sample_with(adapter, KEY_ESCAPE)
	assert_true(pc.ui.pause, "Esc is Start's key")
	assert_false(lock.apply(pc, true, false, true), "it does not skip the leg")
	assert_true(pc.ui.pause, "it opens the pause menu")


# --- the target menu's "more" list through the real keys (Q176) -------------------------------------------------------


# One radial sample with `key` held, then lets it go.
func _radial_with(adapter: InputAdapter, key: Key) -> UiCommand:
	_key(key, true)
	var ui: UiCommand = adapter.sample_radial(_source, DT)
	_key(key, false)
	adapter.sample_radial(_source, DT)
	return ui


func test_the_more_list_is_driven_by_the_keys_as_by_the_pad() -> void:
	# Arrows step rows and groups (as the stick), Page Down and Page Up page (as RB and LB), Enter picks (A), Backspace goes
	# back (B): each through the real key, into the list as the director applies it.
	_source = GodotInputSource.new()
	_source.keyboard_mouse_enabled = true
	var adapter := InputAdapter.new()
	var menu := TargetMenu.new()
	var candidates: Array[TargetInfo] = []
	for i: int in 30:
		candidates.append(TargetInfo.new(100 + i, "Raider %d" % i, Factions.RAIDERS, Vector3(0.0, 0.0, -300.0 - 100.0 * float(i))))
	candidates.append(TargetInfo.new(300, "Alpha 2", Factions.EARTH_ALLIANCE, Vector3(0.0, 0.0, -400.0)))
	menu.open(candidates, Vector3.ZERO, Factions.EARTH_ALLIANCE)
	adapter.begin_radial(_source)
	assert_true(_radial_with(adapter, KEY_ENTER).radial_select, "Enter selects")
	menu.select()
	menu.radial.set_highlight(menu.radial.slice_count() - 1)
	menu.select()
	assert_true(menu.is_listing(), "MORE opened the list")
	var driver := ListDriver.new()
	driver.begin()
	driver.steps(Vector2.ZERO, Vector2.ZERO, 0, DT)
	var at: int = menu.list.highlight()
	var down: UiCommand = _radial_with(adapter, KEY_DOWN)
	menu.list.step(driver.steps(down.radial_stick, down.radial_mouse, down.radial_wheel, DT).y)
	assert_eq(menu.list.highlight(), at + 1, "Down: the next row")
	driver.steps(Vector2.ZERO, Vector2.ZERO, 0, DT)
	var right: UiCommand = _radial_with(adapter, KEY_RIGHT)
	menu.list.jump_group(driver.steps(right.radial_stick, right.radial_mouse, right.radial_wheel, DT).x)
	assert_eq(menu.list.highlighted()["label"], "ALPHA 2", "Right: the next group")
	var page_down: UiCommand = _radial_with(adapter, KEY_PAGEDOWN)
	assert_eq(page_down.radial_page, 1, "Page Down pages down")
	assert_eq(_radial_with(adapter, KEY_PAGEUP).radial_page, -1, "Page Up pages up")
	assert_true(_radial_with(adapter, KEY_BACKSPACE).radial_back, "Backspace goes back")
	adapter.end_radial(_source)
