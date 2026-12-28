extends GutTest
## The input adapter while a menu has the pad: only the pause edge is read, the comms menu, the radial menu and X's long
## press.

const DT := 1.0 / 60.0

var adapter: InputAdapter
var source: FakeInputSource


func before_each() -> void:
	adapter = InputAdapter.new()
	source = FakeInputSource.new()


# --- While a menu has the pad: only the pause edge is read -----------------------------------------------------------


func test_a_menu_reads_only_the_pause_edge() -> void:
	var ui: UiCommand = adapter.sample_menu(source, DT)
	assert_false(ui.pause)
	source.hold(InputAdapter.PAUSE)
	assert_true(adapter.sample_menu(source, DT).pause, "Start closes the menu")
	assert_false(adapter.sample_menu(source, DT).pause, "an edge, not a level")
	assert_almost_eq(source.polled_dt, DT, 1e-12, "the source is still polled")


func test_buttons_that_move_a_menu_do_not_act_behind_it() -> void:
	for action: StringName in [InputAdapter.RESET_SHIP, InputAdapter.TOGGLE_CAMERA, InputAdapter.TOGGLE_RUNNING_LIGHTS,
			InputAdapter.AUTOTRACK, InputAdapter.TOGGLE_ASSIST, InputAdapter.WEAPON_NEXT, InputAdapter.TARGET_CYCLE,
			InputAdapter.COMMS_MENU]:
		source.hold(action)
	var ui: UiCommand = adapter.sample_menu(source, DT)
	assert_false(ui.comms_open, "D-pad Right does not open the comms menu behind the pause menu")
	assert_false(ui.reset)
	assert_false(ui.toggle_camera)
	assert_false(ui.toggle_running_lights)
	assert_false(adapter.autotrack_on, "X does not switch auto-track on behind the menu")
	# Still held when the menu closes, and then let go: none of it fires.
	var held: PilotCommand = adapter.sample(source, DT)
	assert_false(held.ui.reset or held.ui.toggle_camera or held.ui.toggle_running_lights, "no edge at the first flight tick")
	assert_false(held.flight.toggle_assist or held.combat.weapon_next or held.flight.autotrack or held.ui.comms_open)
	source.release_all()
	var released: PilotCommand = adapter.sample(source, DT)
	assert_false(released.combat.target_nearest or released.ui.target_menu_open, "a target button held through the menu taps nothing")


func test_a_menu_drains_the_mouse_and_the_wheel() -> void:
	source.push_mouse(Vector2(500.0, 300.0))
	source.push_wheel(3)
	adapter.sample_menu(source, DT)
	var cmd: PilotCommand = adapter.sample(source, DT)
	assert_eq(cmd.flight.rot, Vector3.ZERO, "the mouse moved behind the menu does not turn the ship afterwards")
	assert_eq(cmd.ui.camera_steps, 0, "nor does the wheel move the camera")


# --- The comms menu: D-pad Right opens it, and the radial menu owns the pad until it closes ---------------------------------


func test_dpad_right_opens_the_comms_menu_for_one_tick() -> void:
	source.hold(InputAdapter.COMMS_MENU)
	var cmd: PilotCommand = adapter.sample(source, DT)
	assert_true(cmd.ui.comms_open)
	assert_true(cmd.ui.to_dict()["comms_open"])
	assert_false(adapter.sample(source, DT).ui.comms_open, "held is not a second press")


func test_ctrl_closes_the_comms_menu_again_but_not_the_press_that_opened_it_and_the_dpad_never() -> void:
	source.hold(InputAdapter.COMMS_MENU, 1.0, true)
	adapter.begin_radial(source)
	assert_false(adapter.sample_radial(source, DT).comms_open, "the press that opened it is not a close")
	source.release(InputAdapter.COMMS_MENU)
	assert_false(adapter.sample_radial(source, DT).comms_open)
	source.hold(InputAdapter.COMMS_MENU, 1.0, true)
	assert_true(adapter.sample_radial(source, DT).comms_open, "a fresh press is")
	assert_false(adapter.sample_radial(source, DT).comms_open, "an edge, not a level")
	source.release(InputAdapter.COMMS_MENU)
	adapter.sample_radial(source, DT)
	source.hold(InputAdapter.COMMS_MENU)  # D-pad Right: the pad's comms button
	assert_false(adapter.sample_radial(source, DT).comms_open, "the D-pad does nothing in a radial menu")


func test_the_dpad_does_not_point_the_radial_menu() -> void:
	adapter.begin_radial(source)
	for action: StringName in [InputAdapter.TOGGLE_ASSIST, InputAdapter.COMMS_MENU, InputAdapter.WEAPON_NEXT,
			InputAdapter.TOGGLE_RUNNING_LIGHTS]:
		source.hold(action)
	var ui: UiCommand = adapter.sample_radial(source, DT)
	assert_eq(ui.radial_point, Vector2.ZERO, "only the stick, the arrows and the mouse point")
	assert_false(ui.radial_select or ui.radial_back)
	assert_eq(ui.radial_entry, -1, "the flight actions pick nothing: the radial entry actions do (M8-T24)")


func test_the_numbered_keys_pick_entries_by_order_as_edges() -> void:
	# The radial entry actions (keys 1-8) give the place in page order, 0 for key 1.
	adapter.begin_radial(source)
	assert_eq(adapter.sample_radial(source, DT).radial_entry, -1, "nothing pressed")
	for i: int in InputAdapter.RADIAL_ENTRIES.size():
		source.hold(InputAdapter.RADIAL_ENTRIES[i])
		var ui: UiCommand = adapter.sample_radial(source, DT)
		assert_eq(ui.radial_entry, i)
		assert_eq(ui.to_dict()["radial_entry"], i)
		assert_eq(adapter.sample_radial(source, DT).radial_entry, -1, "an edge, not a level")
		source.release(InputAdapter.RADIAL_ENTRIES[i])
	source.hold(InputAdapter.RADIAL_ENTRIES[6])
	source.hold(InputAdapter.RADIAL_ENTRIES[2])
	assert_eq(adapter.sample_radial(source, DT).radial_entry, 2, "two at once: the earlier place")


func test_a_numbered_key_held_as_a_radial_menu_opens_picks_nothing() -> void:
	source.hold(InputAdapter.RADIAL_ENTRIES[1])
	adapter.begin_radial(source)
	assert_eq(adapter.sample_radial(source, DT).radial_entry, -1, "held through the opening")
	source.release_all()
	adapter.sample_radial(source, DT)
	source.hold(InputAdapter.RADIAL_ENTRIES[1])
	assert_eq(adapter.sample_radial(source, DT).radial_entry, 1, "pressed again, it picks")


func test_a_dpad_press_held_through_the_comms_menu_fires_nothing_when_it_closes() -> void:
	adapter.begin_radial(source)
	source.hold(InputAdapter.TOGGLE_ASSIST)
	source.hold(InputAdapter.WEAPON_NEXT)
	adapter.sample_radial(source, DT)
	adapter.end_radial(source)
	var after: PilotCommand = adapter.sample(source, DT)
	assert_false(after.flight.toggle_assist or after.combat.weapon_next, "D-pad Up and Down still held: nothing toggles")


# --- A radial menu: only its stick, select, back and Start are read ---------------------------------------------------


func test_a_radial_menu_reads_its_stick_as_a_direction() -> void:
	adapter.begin_radial(source)
	assert_eq(adapter.sample_radial(source, DT).radial_point, Vector2.ZERO, "a centred stick points at nothing")
	source.hold(InputAdapter.RADIAL_UP, 1.0)
	var up: Vector2 = adapter.sample_radial(source, DT).radial_point
	assert_almost_eq(up, Vector2(0.0, 1.0), Vector2(1e-6, 1e-6), "stick up: y up")
	source.release_all()
	source.hold(InputAdapter.RADIAL_RIGHT, 1.0)
	source.hold(InputAdapter.RADIAL_DOWN, 1.0)
	var v: Vector2 = adapter.sample_radial(source, DT).radial_point
	assert_gt(v.x, 0.5)
	assert_lt(v.y, -0.5, "two arrow keys: the diagonal")
	source.release_all()
	source.hold(InputAdapter.RADIAL_LEFT, adapter.stick_deadzone * 0.5)
	assert_eq(adapter.sample_radial(source, DT).radial_point, Vector2.ZERO, "inside the deadzone: nothing")
	assert_almost_eq(source.polled_dt, DT, 1e-12, "the source is still polled")


func test_a_radial_menus_select_and_back_are_edges_seeded_from_what_is_held() -> void:
	# B opened the menu and is still down: it must not also go back.
	source.hold(InputAdapter.RADIAL_BACK)
	adapter.begin_radial(source)
	assert_false(adapter.sample_radial(source, DT).radial_back, "the press that opened it is not a back")
	source.release(InputAdapter.RADIAL_BACK)
	assert_false(adapter.sample_radial(source, DT).radial_back)
	source.hold(InputAdapter.RADIAL_BACK)
	assert_true(adapter.sample_radial(source, DT).radial_back, "a fresh press is")
	assert_false(adapter.sample_radial(source, DT).radial_back, "an edge, not a level")
	source.hold(InputAdapter.RADIAL_SELECT)
	var ui: UiCommand = adapter.sample_radial(source, DT)
	assert_true(ui.radial_select)
	assert_false(adapter.sample_radial(source, DT).radial_select)
	source.release_all()
	source.hold(InputAdapter.PAUSE)
	assert_true(adapter.sample_radial(source, DT).pause, "Start is read, for the pause menu")
	assert_false(adapter.sample_radial(source, DT).pause)


func test_the_mouse_points_a_radial_menu_by_its_direction_of_travel() -> void:
	adapter.begin_radial(source)
	source.push_mouse(Vector2(0.0, -200.0))  # up the screen
	var up: Vector2 = adapter.sample_radial(source, DT).radial_point
	assert_almost_eq(up, Vector2(0.0, 1.0), Vector2(1e-6, 1e-6), "the mouse pushed away points up, at full reach")
	assert_eq(adapter.sample_radial(source, DT).radial_point, Vector2.ZERO, "a still mouse points at nothing new: the highlight stays")
	source.push_mouse(Vector2(120.0, 240.0))
	var v: Vector2 = adapter.sample_radial(source, DT).radial_point
	assert_gt(v.x, 0.5, "it travels on from where it pointed")
	assert_lt(v.y, 0.0)
	assert_almost_eq(v.length(), 1.0, 1e-6, "never past the rim")
	# The stick wins while it leans.
	source.push_mouse(Vector2(-500.0, 0.0))
	source.hold(InputAdapter.RADIAL_UP, 1.0)
	assert_almost_eq(adapter.sample_radial(source, DT).radial_point, Vector2(0.0, 1.0), Vector2(1e-6, 1e-6))
	# A menu opened again starts from the centre.
	source.release_all()
	adapter.begin_radial(source)
	source.push_mouse(Vector2(30.0, 0.0))
	assert_almost_eq(adapter.sample_radial(source, DT).radial_point.x, 30.0 / InputAdapter.RADIAL_MOUSE_REACH_PX, 1e-6)


func test_nothing_else_is_read_behind_a_radial_menu() -> void:
	adapter.begin_radial(source)
	for action: StringName in [InputAdapter.RESET_SHIP, InputAdapter.TOGGLE_CAMERA, InputAdapter.TOGGLE_RUNNING_LIGHTS,
			InputAdapter.AUTOTRACK, InputAdapter.TOGGLE_ASSIST, InputAdapter.WEAPON_NEXT, InputAdapter.TARGET_CYCLE,
			InputAdapter.TARGET_NEXT, InputAdapter.FIRE, InputAdapter.WING_ATTACK]:
		source.hold(action)
	source.push_wheel(2)
	var ui: UiCommand = adapter.sample_radial(source, DT)
	assert_false(ui.reset or ui.toggle_camera or ui.toggle_running_lights or ui.comms_open or ui.wing_attack or ui.target_menu_open)
	assert_false(adapter.autotrack_on, "X takes no part in the menu")
	assert_false(adapter.last.combat.fire or adapter.last.combat.target_nearest, "the last command holds no flight or combat input")
	assert_eq(adapter.last.ui.camera_steps, 0, "the menu's wheel does not move the camera")
	# The menu closes with all of it still down: nothing fires, taps or steps, then or on the release.
	adapter.end_radial(source)
	for _i: int in 40:
		var held: PilotCommand = adapter.sample(source, DT)
		assert_false(held.combat.fire or held.combat.fire_pressed, "the button that selected is also fire: held over, it does not shoot")
		assert_false(held.ui.reset or held.ui.toggle_camera or held.ui.toggle_running_lights or held.ui.comms_open or held.ui.wing_attack)
		assert_false(held.flight.toggle_assist or held.combat.weapon_next or held.flight.autotrack)
		assert_false(held.combat.target_nearest or held.ui.target_menu_open, "no tap, no reopening")
		assert_eq(held.ui.camera_steps, 0, "no wheel step")
	source.release_all()
	var released: PilotCommand = adapter.sample(source, DT)
	assert_false(released.combat.target_nearest or released.combat.fire)
	source.hold(InputAdapter.FIRE)
	var again: CombatCommand = adapter.sample(source, DT).combat
	assert_true(again.fire and again.fire_pressed, "pressed again, fire fires")
	assert_false(adapter.sample(source, DT).combat.fire_pressed, "a press is one tick")


func test_the_left_stick_that_pointed_does_not_strafe_until_it_centres() -> void:
	adapter.begin_radial(source)
	source.hold(InputAdapter.STRAFE_RIGHT, 1.0)
	adapter.sample_radial(source, DT)
	source.push_mouse(Vector2(900.0, 0.0))
	adapter.end_radial(source)
	for _i: int in 5:
		var held: PilotCommand = adapter.sample(source, DT)
		assert_eq(held.flight.strafe, Vector2.ZERO, "held over from the menu: no strafe from the stick")
		assert_eq(held.flight.rot, Vector3.ZERO, "and the mouse moved over the menu does not turn the ship")
	source.release(InputAdapter.STRAFE_RIGHT)
	assert_eq(adapter.sample(source, DT).flight.strafe, Vector2.ZERO)
	source.hold(InputAdapter.STRAFE_RIGHT, 1.0)
	assert_almost_eq(adapter.sample(source, DT).flight.strafe.x, 1.0, 1e-6, "centred once, the stick strafes again")
	# A stick at rest when the menu closes is not held over at all.
	adapter.reset()
	source.release_all()
	adapter.end_radial(source)
	source.hold(InputAdapter.STRAFE_UP, 1.0)
	assert_almost_eq(adapter.sample(source, DT).flight.strafe.y, 1.0, 1e-6)


func test_a_stick_barely_off_centre_when_the_menu_closes_is_not_held_over() -> void:
	adapter.begin_radial(source)
	source.hold(InputAdapter.STRAFE_LEFT, adapter.stick_deadzone * 0.5)
	adapter.end_radial(source)
	source.hold(InputAdapter.STRAFE_LEFT, 1.0)
	assert_almost_eq(adapter.sample(source, DT).flight.strafe.x, -1.0, 1e-6, "inside the deadzone is centred")


func test_the_right_stick_flies_the_moment_a_radial_menu_closes() -> void:
	# The right stick is not the menu's: the menu does not read it, and nothing waits for it to centre.
	adapter.begin_radial(source)
	source.hold(InputAdapter.YAW_RIGHT, 1.0)
	var ui: UiCommand = adapter.sample_radial(source, DT)
	assert_eq(ui.radial_point, Vector2.ZERO, "the right stick points at nothing")
	assert_eq(adapter.last.flight.rot, Vector3.ZERO, "the ship gets no stick input behind the menu")
	adapter.end_radial(source)
	var after: PilotCommand = adapter.sample(source, DT)
	assert_almost_eq(after.flight.rot.y, 1.0, 1e-6, "back to its flight role at once")


func test_no_left_stick_flight_input_while_a_radial_menu_shows() -> void:
	adapter.begin_radial(source)
	source.hold(InputAdapter.STRAFE_RIGHT, 1.0)
	source.hold(InputAdapter.STRAFE_UP, 1.0)
	adapter.sample_radial(source, DT)
	assert_eq(adapter.last.flight.strafe, Vector2.ZERO, "the stick that points the menu does not also strafe")


func test_a_held_strafe_key_is_not_held_over_by_a_menu() -> void:
	# Keyboard and mouse paths are unchanged: only the pad's stick waits for centre.
	adapter.begin_radial(source)
	source.hold(InputAdapter.STRAFE_RIGHT, 1.0, true)
	adapter.sample_radial(source, DT)
	adapter.end_radial(source)
	assert_almost_eq(adapter.sample(source, DT).flight.strafe.x, 1.0, 1e-6, "the Z/C key still strafes when the menu closes")


# --- X's long press steps a capital's subsystems ------------------------------------------------------------------------------


func _x_for(ticks: int) -> Dictionary:
	var steps: int = 0
	source.hold(InputAdapter.AUTOTRACK)
	for i: int in ticks:
		steps += int(adapter.sample(source, DT).combat.subsystem_next)
	source.release(InputAdapter.AUTOTRACK)
	steps += int(adapter.sample(source, DT).combat.subsystem_next)
	return {"steps": steps}


func test_a_long_press_of_x_steps_subsystems_and_does_not_toggle_auto_track() -> void:
	adapter.subsystems_offered = true
	assert_eq(_x_for(31)["steps"], 1)
	assert_false(adapter.autotrack_on, "a long hold is not a tap")
	assert_eq(_x_for(91)["steps"], 3, "keeping it down repeats every half second")
	_x_for(5)
	assert_true(adapter.autotrack_on, "a tap still toggles auto-track, on the release")


func test_a_long_press_of_x_steps_nothing_without_a_capital_target() -> void:
	adapter.subsystems_offered = false
	assert_eq(_x_for(91)["steps"], 0)


func test_a_long_press_of_x_aborts_instead_while_an_autopilot_runs() -> void:
	adapter.subsystems_offered = false  # Main clears it whenever an interaction or abort is on offer
	adapter.interaction_offered = true
	adapter.hold.hold_s = 1.0
	adapter.taps_blocked = true
	var fired: int = 0
	var steps: int = 0
	source.hold(InputAdapter.AUTOTRACK)
	for i: int in 65:
		var cmd: PilotCommand = adapter.sample(source, DT)
		fired += int(cmd.ui.interact)
		steps += int(cmd.combat.subsystem_next)
	assert_eq(fired, 1, "the abort's hold, unchanged")
	assert_eq(steps, 0)


func test_a_list_in_a_radial_menu_reads_pages_the_stick_alone_the_mouse_and_the_wheel() -> void:
	# The target menu's "more" list (Q176): LB/RB or Page Up/Down page it as edges; the stick (or arrows) apart from the mouse;
	# the mouse's travel and the wheel's notches as they come.
	source.hold(InputAdapter.RADIAL_PAGE_DOWN)
	adapter.begin_radial(source)
	assert_eq(adapter.sample_radial(source, DT).radial_page, 0, "held through the opening: nothing")
	source.release_all()
	adapter.sample_radial(source, DT)
	source.hold(InputAdapter.RADIAL_PAGE_DOWN)
	var ui: UiCommand = adapter.sample_radial(source, DT)
	assert_eq(ui.radial_page, 1, "page down")
	assert_eq(ui.to_dict()["radial_page"], 1)
	assert_eq(adapter.sample_radial(source, DT).radial_page, 0, "an edge, not a level")
	source.release_all()
	source.hold(InputAdapter.RADIAL_PAGE_UP)
	assert_eq(adapter.sample_radial(source, DT).radial_page, -1, "page up")
	source.release_all()
	source.push_mouse(Vector2(3.0, 50.0))
	source.push_wheel(2)
	ui = adapter.sample_radial(source, DT)
	assert_eq(ui.radial_mouse, Vector2(3.0, 50.0), "the travel this tick")
	assert_eq(ui.radial_wheel, 2)
	assert_eq(ui.radial_stick, Vector2.ZERO, "the mouse is not the stick")
	assert_ne(ui.radial_point, Vector2.ZERO, "though it points the ring")
	source.hold(InputAdapter.RADIAL_DOWN)
	ui = adapter.sample_radial(source, DT)
	assert_eq(ui.radial_stick, Vector2(0.0, -1.0), "down on the stick or the arrow key")
	assert_eq(ui.radial_mouse, Vector2.ZERO)
	assert_eq(ui.radial_wheel, 0, "notches are taken once")
