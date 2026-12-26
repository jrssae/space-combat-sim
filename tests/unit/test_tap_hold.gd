extends GutTest
## One button that taps on its release or holds until it comes up (`TapHold`), and the fire button through it, by the mouse and by a pad.

const DT: float = 1.0 / 60.0
const HOLD_S: float = 0.35


class OnePadSource:
	extends GodotInputSource

	## Past any id a real pad gets, so a pad on the desk cannot feed the test.
	const DEVICE: int = 15

	func _pad_ids() -> Array[int]:
		return [DEVICE] as Array[int]

	func _pad_guid(_pad: int) -> String:
		return "fakepad0"

	func _pad_name(_pad: int) -> String:
		return "Fake Pad"


func before_all() -> void:
	ControlProfiles.store.default_profile().apply_to_input_map()


func after_each() -> void:
	for pad: bool in [false, true]:
		_fire(pad, false)


func _fire(pad: bool, down: bool) -> void:
	var event: InputEvent = null
	if pad:
		event = InputEventJoypadButton.new()
		event.device = OnePadSource.DEVICE
		(event as InputEventJoypadButton).button_index = JOY_BUTTON_A
		(event as InputEventJoypadButton).pressed = down
	else:
		event = InputEventMouseButton.new()
		(event as InputEventMouseButton).button_index = MOUSE_BUTTON_LEFT
		(event as InputEventMouseButton).pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


# A press of `ticks` and two ticks after it: how many ticks tapped, how many held, and whether the last tick of the press held.
func _press(button: TapHold, ticks: int) -> Array[int]:
	var out: Array[int] = [0, 0, 0]
	for i: int in ticks + 2:
		button.step(i < ticks, DT, HOLD_S)
		out[0] += int(button.tapped)
		out[1] += int(button.held)
		if i == ticks - 1:
			out[2] = int(button.held)
	return out


func test_a_short_press_taps_once_as_it_comes_up_and_a_long_one_holds_until_then() -> void:
	var button := TapHold.new()
	assert_eq(_press(button, 1), [1, 0, 0] as Array[int])
	assert_eq(_press(button, 20), [1, 0, 0] as Array[int], "just under the time")
	assert_eq(_press(button, 21), [0, 1, 1] as Array[int], "0.35 s")
	assert_eq(_press(button, 60), [0, 40, 1] as Array[int], "it holds from then on, and its release is no tap")


func test_a_dropped_press_does_nothing_until_the_button_comes_up() -> void:
	var button := TapHold.new()
	for at: int in [5, 40]:
		for i: int in at:
			button.step(true, DT, HOLD_S)
		button.drop(true)
		assert_false(button.held)
		assert_eq(_press(button, 60), [0, 0, 0] as Array[int], "dropped after %d ticks" % at)
		assert_eq(_press(button, 3), [1, 0, 0] as Array[int], "the next one counts")


## The table of what the fire button gives, the same on every device.
func test_the_fire_button_taps_and_holds_alike_on_the_mouse_and_on_the_pad(pad: bool = use_parameters([false, true])) -> void:
	var source := OnePadSource.new()
	source.keyboard_mouse_enabled = true
	var adapter := InputAdapter.new()
	adapter.sample(source, DT)
	for row: Array in [[5, 1, 0], [21, 0, 1], [50, 0, 30]]:
		var got: Array[int] = [0, 0, 0]
		for i: int in int(row[0]) + 2:
			_fire(pad, i < int(row[0]))
			var cmd: CombatCommand = adapter.sample(source, DT).combat
			assert_eq(cmd.fire, i < int(row[0]), "the trigger of every other ship is as it was")
			assert_eq(cmd.fire_pressed, i == 0)
			got[0] += int(cmd.fire_tapped)
			got[1] += int(cmd.fire_held)
		assert_eq([got[0], got[1]], [row[1], row[2]], "%d ticks: taps, ticks held" % row[0])
	_fire(pad, true)
	for i: int in 30:
		adapter.sample(source, DT)
	assert_true(adapter.last.combat.fire_held)
	adapter.sample_menu(source, DT)
	assert_false(adapter.sample(source, DT).combat.fire_held, "a menu over it ends the press")
	_fire(pad, false)
	assert_false(adapter.sample(source, DT).combat.fire_tapped)
