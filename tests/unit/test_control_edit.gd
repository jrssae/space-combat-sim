extends GutTest
## ControlEdit (architecture §18.31): the mapping pages' changes to a profile. Pure: the standard profile, no InputMap.

const PAD: StringName = ControlsModel.PAD
const KEYS: StringName = ControlsModel.KEYS

var profile: ControlProfile


func before_each() -> void:
	profile = ControlProfiles.store.default_profile()


func _side(edit: Dictionary, action: StringName, device: StringName) -> PackedStringArray:
	assert_true(edit["ok"], String(edit["error"]))
	return ControlEdit.on_side(edit["profile"], action, device) if edit["ok"] else PackedStringArray()


func test_a_press_goes_in_the_place_it_was_made_for() -> void:
	var primary: Dictionary = ControlEdit.put(profile, InputAdapter.BRAKE, 0, "key:J")
	assert_eq(_side(primary, InputAdapter.BRAKE, KEYS)[0], "key:J")
	var both: Dictionary = ControlEdit.put(primary["profile"], InputAdapter.BRAKE, 1, "key:K")
	assert_eq(_side(both, InputAdapter.BRAKE, KEYS).slice(0, 2), PackedStringArray(["key:J", "key:K"]))
	assert_eq(_side(both, InputAdapter.BRAKE, PAD), ControlEdit.on_side(profile, InputAdapter.BRAKE, PAD), "the other side stays")
	assert_ne(ControlEdit.on_side(profile, InputAdapter.BRAKE, KEYS)[0], "key:J", "and the profile it was given")


func test_the_two_places_trade_when_the_other_ones_control_is_pressed() -> void:
	var both: ControlProfile = ControlEdit.put(ControlEdit.put(profile, InputAdapter.BRAKE, 0, "key:J")["profile"], InputAdapter.BRAKE, 1, "key:K")["profile"]
	assert_eq(_side(ControlEdit.put(both, InputAdapter.BRAKE, 0, "key:K"), InputAdapter.BRAKE, KEYS).slice(0, 2), PackedStringArray(["key:K", "key:J"]))


func test_use_for_both_leaves_the_other_action_its_control() -> void:
	var fire: String = ControlEdit.on_side(profile, InputAdapter.FIRE, PAD)[0]
	var shared: Dictionary = ControlEdit.put(profile, InputAdapter.BRAKE, 0, fire)
	assert_has(_side(shared, InputAdapter.BRAKE, PAD), fire)
	assert_has(_side(shared, InputAdapter.FIRE, PAD), fire)
	assert_has(ControlEdit.users(shared["profile"], fire, InputAdapter.BRAKE), InputAdapter.FIRE)


func test_move_here_takes_it_from_the_other_action_which_keeps_one_on_the_controller() -> void:
	var fire: String = ControlEdit.on_side(profile, InputAdapter.FIRE, PAD)[0]
	var brake: String = ControlEdit.on_side(profile, InputAdapter.BRAKE, PAD)[0]
	var moved: Dictionary = ControlEdit.put(profile, InputAdapter.BRAKE, 0, fire, true)
	assert_eq(_side(moved, InputAdapter.BRAKE, PAD)[0], fire)
	assert_eq(_side(moved, InputAdapter.FIRE, PAD), PackedStringArray([brake]), "fire takes what the brake had, else it had none")
	var key: String = ControlEdit.on_side(profile, InputAdapter.FIRE, KEYS)[0]
	assert_does_not_have(_side(ControlEdit.put(profile, InputAdapter.BRAKE, 0, key, true), InputAdapter.FIRE, KEYS), key)


func test_clear_empties_a_place_but_not_the_controllers_last() -> void:
	var before: PackedStringArray = ControlEdit.on_side(profile, InputAdapter.FIRE, KEYS)
	var after: PackedStringArray = _side(ControlEdit.clear(profile, InputAdapter.FIRE, KEYS, 0), InputAdapter.FIRE, KEYS)
	assert_eq(after, before.slice(1))
	var refused: Dictionary = ControlEdit.clear(profile, InputAdapter.FIRE, PAD, 0)
	assert_false(refused["ok"])
	assert_eq(refused["error"], "Fire must keep a control on the controller.")


func test_reset_gives_one_action_its_standard_controls_back() -> void:
	var edited: ControlProfile = ControlEdit.put(profile, InputAdapter.BRAKE, 0, "key:J")["profile"]
	edited = ControlEdit.put(edited, InputAdapter.FIRE, 0, "key:K")["profile"]
	assert_true(ControlEdit.differs(edited, profile, InputAdapter.BRAKE, KEYS))
	assert_false(ControlEdit.differs(edited, profile, InputAdapter.BRAKE, PAD))
	var back: Dictionary = ControlEdit.reset(edited, profile, InputAdapter.BRAKE, KEYS)
	assert_eq(_side(back, InputAdapter.BRAKE, KEYS), ControlEdit.on_side(profile, InputAdapter.BRAKE, KEYS))
	assert_eq(_side(back, InputAdapter.FIRE, KEYS)[0], "key:K", "the others keep theirs")


func test_the_reset_of_one_side_gives_every_action_its_standard_controls_there_alone() -> void:
	var edited: ControlProfile = ControlEdit.put(profile, InputAdapter.BRAKE, 0, "key:J")["profile"]
	edited = ControlEdit.put(edited, InputAdapter.FIRE, 0, "key:K")["profile"]
	edited = ControlEdit.put(edited, InputAdapter.FIRE, 1, "pad:button:3")["profile"]
	var back: Dictionary = ControlEdit.reset_side(edited, profile, KEYS)
	assert_true(back["ok"], String(back["error"]))
	for action: StringName in InputAdapter.ACTIONS:
		assert_false(ControlEdit.differs(back["profile"], profile, action, KEYS), String(action))
	assert_eq(_side(back, InputAdapter.FIRE, PAD), ControlEdit.on_side(edited, InputAdapter.FIRE, PAD), "the controller keeps its own")
	assert_true(ControlEdit.differs(back["profile"], profile, InputAdapter.FIRE, PAD))


func test_the_console_key_is_refused_in_plain_words() -> void:
	assert_eq(ControlEdit.refusal("key:QuoteLeft"), "That key opens the console.")
	assert_eq(ControlEdit.refusal("key:Shift"), "")
	assert_eq(ControlEdit.refusal("key:Ctrl"), "")
	assert_false(ControlEdit.put(profile, InputAdapter.BRAKE, 0, "key:QuoteLeft")["ok"])
