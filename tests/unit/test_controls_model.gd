extends GutTest
## ControlsModel (architecture §18, D57; M5-T04): the words the controls page uses. Pure: handcrafted profiles, no InputMap.


func _profile(table: Dictionary) -> ControlProfile:
	var profile := ControlProfile.new()
	profile.name = "test"
	for action: StringName in table:
		profile.bindings[action] = table[action]
		profile.deadzones[action] = 0.5
	return profile


# --- Bindings in words -------------------------------------------------------------------------------------------


func test_pad_buttons_are_named_as_printed_on_the_pad() -> void:
	assert_eq(ControlsModel.binding_text("pad:button:0"), "A")
	assert_eq(ControlsModel.binding_text("pad:button:9"), "LB")
	assert_eq(ControlsModel.binding_text("pad:button:11"), "D-pad up")
	assert_eq(ControlsModel.binding_text("pad:button:6"), "Start")


func test_sticks_and_triggers_are_named_with_their_direction() -> void:
	assert_eq(ControlsModel.binding_text("pad:axis:0-"), "L stick left")
	assert_eq(ControlsModel.binding_text("pad:axis:0+"), "L stick right")
	assert_eq(ControlsModel.binding_text("pad:axis:1-"), "L stick up")
	assert_eq(ControlsModel.binding_text("pad:axis:3+"), "R stick down")
	assert_eq(ControlsModel.binding_text("pad:axis:4+"), "LT")
	assert_eq(ControlsModel.binding_text("pad:axis:5+"), "RT")


func test_keys_and_mouse_buttons_are_named() -> void:
	assert_eq(ControlsModel.binding_text("key:Space"), "Space")
	assert_eq(ControlsModel.binding_text("key:BracketLeft"), "[")
	assert_eq(ControlsModel.binding_text("key:PageDown"), "Page Down")
	assert_eq(ControlsModel.binding_text("key:Apostrophe"), "'")
	assert_eq(ControlsModel.binding_text("key:Escape"), "Esc")
	assert_eq(ControlsModel.binding_text("key:Print"), "Print Screen")
	assert_eq(ControlsModel.binding_text("mouse:1"), "Left mouse button")
	assert_eq(ControlsModel.binding_text("mouse:2"), "Right mouse button")
	assert_eq(ControlsModel.binding_text("mouse:3"), "Middle mouse button")
	assert_eq(ControlsModel.binding_text("mouse:8"), "Mouse 4")
	assert_eq(ControlsModel.binding_text("mouse:9"), "Mouse 5")


func test_a_binding_it_cannot_name_is_shown_as_it_is() -> void:
	assert_eq(ControlsModel.binding_text("?Shift+E"), "?Shift+E")
	assert_eq(ControlsModel.binding_text("pad:button:99"), "pad:button:99")


func test_a_place_shows_its_control_or_that_there_is_none() -> void:
	var profile: ControlProfile = _profile({&"fire": ["pad:button:0", "key:Space", "mouse:1", "key:F"], &"brake": []})
	assert_eq(ControlsModel.place_text(profile, InputAdapter.FIRE, ControlsModel.PAD, 0), "A")
	assert_eq(ControlsModel.place_text(profile, InputAdapter.FIRE, ControlsModel.PAD, 1), "Not set")
	assert_eq(ControlsModel.place_text(profile, InputAdapter.FIRE, ControlsModel.KEYS, 0), "Space")
	assert_eq(ControlsModel.place_text(profile, InputAdapter.FIRE, ControlsModel.KEYS, 1), "Left mouse +1", "a third one counts")
	assert_eq(ControlsModel.place_text(profile, InputAdapter.AUTOTRACK, ControlsModel.KEYS, 0), "Not set", "an action the profile lacks")


func test_the_mouses_movement_and_wheel_are_named_where_they_work_unasked() -> void:
	var profile: ControlProfile = _profile({})
	assert_eq(ControlsModel.row_title(profile, InputAdapter.PITCH_UP, ControlsModel.KEYS), "Pitch up (and the mouse)")
	assert_eq(ControlsModel.row_title(profile, InputAdapter.PITCH_UP, ControlsModel.PAD), "Pitch up")
	assert_eq(ControlsModel.row_title(profile, InputAdapter.TOGGLE_CAMERA, ControlsModel.KEYS), "Camera (and the mouse wheel)")
	assert_string_contains(ControlsModel.help_text(profile, InputAdapter.PITCH_UP, ControlsModel.KEYS), ControlsModel.MOTION_HELP)
	assert_string_contains(ControlsModel.help_text(profile, InputAdapter.TOGGLE_CAMERA, ControlsModel.KEYS), ControlsModel.WHEEL_HELP)
	assert_eq(ControlsModel.help_text(profile, InputAdapter.TOGGLE_CAMERA, ControlsModel.PAD), ControlHelp.text_of(InputAdapter.TOGGLE_CAMERA))


func test_the_target_button_for_the_other_hand_is_listed_only_when_set() -> void:
	var profile: ControlProfile = _profile({&"target_cycle": ["pad:button:1"], &"target_next": ["key:T"]})
	assert_true(ControlsModel.shows(profile, InputAdapter.TARGET_CYCLE, ControlsModel.PAD))
	assert_false(ControlsModel.shows(profile, InputAdapter.TARGET_NEXT, ControlsModel.PAD))
	assert_false(ControlsModel.shows(profile, InputAdapter.TARGET_CYCLE, ControlsModel.KEYS))
	profile.bindings[InputAdapter.TARGET_CYCLE] = ["pad:button:1", "key:Y"]
	assert_true(ControlsModel.shows(profile, InputAdapter.TARGET_CYCLE, ControlsModel.KEYS), "one that is set never hides")


func test_the_only_target_button_of_a_page_says_what_a_tap_and_a_hold_do() -> void:
	var standard: ControlProfile = ControlProfiles.store.default_profile()
	assert_eq(ControlsModel.row_title(standard, InputAdapter.TARGET_NEXT, ControlsModel.KEYS), "Target / target menu")
	assert_eq(ControlsModel.help_text(standard, InputAdapter.TARGET_NEXT, ControlsModel.KEYS), ControlHelp.text_of(InputAdapter.TARGET_CYCLE))
	standard.bindings[InputAdapter.TARGET_CYCLE] = ["pad:button:1", "key:Y"]
	assert_eq(ControlsModel.row_title(standard, InputAdapter.TARGET_NEXT, ControlsModel.KEYS), "Target / target menu (second button)",
			"told apart where both are listed")


func test_a_list_of_actions_reads_as_a_sentence() -> void:
	assert_eq(ControlsModel.titles_of(_profile({}), [InputAdapter.FIRE] as Array[StringName], ControlsModel.KEYS), "Fire")
	assert_eq(ControlsModel.titles_of(_profile({}), [InputAdapter.FIRE, InputAdapter.BRAKE] as Array[StringName], ControlsModel.KEYS), "Fire and Brake")
	assert_eq(ControlsModel.titles_of(_profile({}), [InputAdapter.FIRE, InputAdapter.BRAKE, InputAdapter.PAUSE] as Array[StringName], ControlsModel.KEYS), "Fire, Brake, and Pause")


func test_the_way_to_change_a_control_shows_the_buttons_of_the_device_in_hand() -> void:
	var pad: InputSource.Device = InputSource.Device.PAD
	var keys: InputSource.Device = InputSource.Device.KEYS
	assert_eq(_keys_text(pad, true, true), "A: change   X: clear   LB / RB: other groups   B: back")
	assert_eq(_keys_text(keys, true, true),
			"ENTER / LMB: change   DELETE / RMB: clear   PAGE UP / PAGE DOWN: other groups   ESC: back")
	assert_eq(_keys_text(pad, true, false), "A: change   LB / RB: other groups   B: back", "nothing set to clear")
	assert_eq(_keys_text(keys, false, false), "PAGE UP / PAGE DOWN: other groups   ESC: back", "on a Reset")
	assert_eq(ControlsModel.cancel_text(pad), ControlSymbols.mark("pad:b"))
	assert_eq(ControlsModel.cancel_text(keys), ControlSymbols.key("ESC"))


func _keys_text(used: InputSource.Device, changes: bool, clears: bool) -> String:
	return ControlSymbols.plain(ControlsModel.keys_text(used, changes, clears))


func test_every_binding_is_on_exactly_one_side() -> void:
	var profile: ControlProfile = ControlProfiles.store.default_profile()
	for action: StringName in InputAdapter.ACTIONS:
		var both: PackedStringArray = ControlsModel.descriptors_on(profile, action, ControlsModel.PAD)
		both.append_array(ControlsModel.descriptors_on(profile, action, ControlsModel.KEYS))
		var all: PackedStringArray = profile.descriptors_for(action)
		both.sort()
		all.sort()
		assert_eq(both, all, "%s shows every binding on one of the two pages" % action)
	assert_eq(ControlsModel.device_of("?Shift+E"), ControlsModel.KEYS, "one it cannot name still shows somewhere")


func test_the_profile_row_names_the_profile_in_words() -> void:
	assert_eq(ControlsModel.profile_row_text("default", false), "Profile: Standard")
	assert_eq(ControlsModel.profile_row_text("my_controls", true), "Profile: My controls (unsaved changes)")
	assert_eq(ControlsModel.profile_title("m1_classic"), "Classic")


# --- Profile names -----------------------------------------------------------------------------------------------


func test_a_typed_name_is_tidied_into_a_profile_name() -> void:
	assert_eq(ControlsModel.clean_name("  Pilot One "), "pilot_one")
	assert_eq(ControlsModel.clean_name("ace_1"), "ace_1")
	assert_eq(ControlsModel.clean_name(""), "")


func test_a_name_that_cannot_be_used_says_why() -> void:
	var entries: Array[Dictionary] = [{"name": "default"}, {"name": "pilot_one"}]
	var cases: Dictionary[String, String] = {"": "Type a name.", "a/b": "cannot have \"/\"", "Zo\u00eb": "cannot have \"\u00eb\"",
			"n".repeat(33): "33 characters, and 32 is the most", "PILOT one": "already a profile called Pilot one",
			"standard": "already a profile called Standard", "nul": "keeps this name", "Pilot two": "", "n".repeat(32): ""}
	for typed: String in cases:
		var why: String = ControlsModel.name_problem(typed, entries)
		if cases[typed].is_empty():
			assert_eq(why, "", typed)
			assert_true(ControlProfile.is_valid_name(ControlsModel.clean_name(typed)), typed)
		else:
			assert_string_contains(why, cases[typed])
