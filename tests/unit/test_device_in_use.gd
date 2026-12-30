extends GutTest
## `DeviceInUse`: the menus name the buttons of the device the player last pressed.


func after_each() -> void:
	DeviceInUse.forget()


func _pad_button() -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.pressed = true
	return event


func _stick(value: float) -> InputEventJoypadMotion:
	var event := InputEventJoypadMotion.new()
	event.axis = JOY_AXIS_LEFT_X
	event.axis_value = value
	return event


func _mouse(relative: Vector2) -> InputEventMouseMotion:
	var event := InputEventMouseMotion.new()
	event.relative = relative
	return event


func test_the_last_press_decides() -> void:
	DeviceInUse.note(InputEventKey.new())
	assert_eq(DeviceInUse.current(), InputSource.Device.KEYS)
	assert_true(DeviceInUse.note(_pad_button()), "a change")
	assert_eq(DeviceInUse.current(), InputSource.Device.PAD)
	assert_false(DeviceInUse.note(_pad_button()), "no change")
	assert_true(DeviceInUse.note(InputEventMouseButton.new()))
	assert_eq(DeviceInUse.current(), InputSource.Device.KEYS)


func test_a_drifting_stick_and_a_bumped_mouse_do_not_count() -> void:
	DeviceInUse.note(InputEventKey.new())
	assert_false(DeviceInUse.note(_stick(GodotInputSource.PAD_WAKE * 0.5)))
	assert_eq(DeviceInUse.current(), InputSource.Device.KEYS)
	assert_true(DeviceInUse.note(_stick(1.0)))
	assert_false(DeviceInUse.note(_mouse(Vector2.ONE * GodotInputSource.MOUSE_WAKE_PX * 0.3)))
	assert_eq(DeviceInUse.current(), InputSource.Device.PAD)
	assert_true(DeviceInUse.note(_mouse(Vector2.RIGHT * GodotInputSource.MOUSE_WAKE_PX * 2.0)))


func test_a_menu_action_from_a_test_or_the_console_is_no_device() -> void:
	DeviceInUse.note(_pad_button())
	assert_false(DeviceInUse.note(InputEventAction.new()))
	assert_eq(DeviceInUse.current(), InputSource.Device.PAD)
