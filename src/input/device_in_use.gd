class_name DeviceInUse
extends RefCounted
## The device the player last used in the menus, so a page names the button they are holding (`ControlText`). `MenuFrame` hands
## it every input event; in flight the input source keeps its own.

static var _device: InputSource.Device = InputSource.Device.PAD
static var _known: bool = false


## The pad or the keyboard and mouse; before any press, the pad if one is connected.
static func current() -> InputSource.Device:
	if not _known:
		return InputSource.Device.KEYS if Input.get_connected_joypads().is_empty() else InputSource.Device.PAD
	return _device


## Takes one input event. True when the player changed device; a bumped mouse and a drifting stick do not count.
static func note(event: InputEvent) -> bool:
	var used: InputSource.Device = InputSource.Device.KEYS
	if event is InputEventJoypadButton:
		used = InputSource.Device.PAD
	elif event is InputEventJoypadMotion:
		if absf((event as InputEventJoypadMotion).axis_value) < GodotInputSource.PAD_WAKE:
			return false
		used = InputSource.Device.PAD
	elif event is InputEventMouseMotion:
		if (event as InputEventMouseMotion).relative.length() < GodotInputSource.MOUSE_WAKE_PX:
			return false
	elif not (event is InputEventKey or event is InputEventMouseButton):
		return false
	var changed: bool = used != current()
	_device = used
	_known = true
	return changed


## Back to before any press, for tests.
static func forget() -> void:
	_known = false
