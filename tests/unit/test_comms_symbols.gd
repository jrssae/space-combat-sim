extends GutTest
## The radio panel draws the controls a line names as symbols, and follows another device, a rebind and another pad while the line is up,
## without drawing itself again in between.

const LINE: String = "Tap {action:autotrack}. Auto-track me."

var panel: CommsPanel = null
var _device: InputSource.Device = InputSource.Device.PAD
var _saved: ControlProfile = null
var _layout: StringName = &""
var _window: Vector2i


func before_each() -> void:
	_saved = ControlProfile.from_input_map("saved")
	_layout = PadLayout.active
	_window = get_window().size
	get_window().size = Vector2i(1920, 1080)  # a headless run opens a 64x64 window
	PadLayout.active = PadLayout.XBOX_360
	ControlProfiles.store.default_profile().apply_to_input_map()
	_device = InputSource.Device.PAD
	panel = CommsPanel.new()
	panel.device_source = func() -> InputSource.Device: return _device
	add_child_autofree(panel)
	panel.bind(DialogQueue.new(), null, null)


func after_each() -> void:
	_saved.apply_to_input_map()
	PadLayout.active = _layout
	get_window().size = _window


func _say(text: String) -> void:
	panel.queue.say(DialogBook.Line.new(&"line", &"", text, &"", 60.0), true)
	await wait_process_frames(3)


func test_the_line_follows_the_device_the_mapping_and_the_pad() -> void:
	await _say(LINE)
	assert_eq(panel.drawn_text, "Tap X. Auto-track me.")
	_device = InputSource.Device.KEYS
	await wait_process_frames(3)
	assert_eq(panel.drawn_text, "Tap TAB / MOUSE 4. Auto-track me.")
	var profile: ControlProfile = ControlProfile.from_input_map("edit")
	profile.bindings[InputAdapter.AUTOTRACK] = ["pad:button:%d" % JOY_BUTTON_Y, "key:K"]
	assert_eq(profile.apply_to_input_map(), PackedStringArray())
	await wait_process_frames(3)
	assert_eq(panel.drawn_text, "Tap K. Auto-track me.")
	_device = InputSource.Device.PAD
	await wait_process_frames(3)
	assert_eq(panel.drawn_text, "Tap Y. Auto-track me.")
	PadLayout.active = PadLayout.PLAYSTATION
	await wait_process_frames(3)
	assert_eq(panel.drawn_text, "Tap TRIANGLE. Auto-track me.")


func test_a_line_that_stands_is_drawn_once() -> void:
	await _say(LINE)
	var draws: int = panel.draws
	await wait_process_frames(12)
	assert_eq(panel.draws, draws)


func test_the_plate_is_as_high_as_its_symbols_need() -> void:
	await _say("Auto-track me.")
	var plain: Rect2 = panel.drawn_plate
	await _say(LINE)
	assert_gt(panel.drawn_plate.size.y, plain.size.y)
	assert_almost_eq(panel.drawn_plate.end.y, plain.end.y, 0.5, "it grows upward")
