class_name ControlDescriptors
extends RefCounted
## The descriptor grammar of control profiles: reads a binding's text into an InputEvent and writes an event back as
## text. Every event is device -1 (any pad). `ControlProfile` forwards to it and holds the profile as a whole.
##
## Descriptors:
##   pad:button:<0-14>      standard SDL button index, Guide (5) excluded
##   pad:axis:<0-5><+|->    standard SDL axis and the direction that counts (triggers, axes 4 and 5, only +)
##   key:<Godot key name>   a physical key: E, Space, Left, F3, "Kp 0" (key:Kp_0 also works); no modifiers
##   mouse:<1|2|3|8|9>      left, right, middle, side buttons (the wheel cannot be held)
## The ` key (KEY_QUOTELEFT) belongs to the console and is rejected everywhere.

const MAX_PAD_BUTTON: int = 14  # D-pad Right; 15 and up are SDL extras (paddles, touchpad, misc)
const GUIDE_BUTTON: int = 5
const MAX_PAD_AXIS: int = 5  # right trigger
const MOUSE_BUTTONS: Array[int] = [1, 2, 3, 8, 9]
const DESCRIPTOR_HELP: String = "pad:button:<0-14>, pad:axis:<0-5><+|->, key:<name>, mouse:<1|2|3|8|9>"


## Reads a descriptor. Returns {"ok", "descriptor" (canonical spelling), "event" (a fresh InputEvent), "error"}.
static func parse_descriptor(text: String) -> Dictionary:
	var raw: String = text.strip_edges()
	var parts: PackedStringArray = raw.split(":", true, 2)
	match parts[0].to_lower():
		"pad":
			if parts.size() < 3:
				return _bad_descriptor("expected pad:button:<0-14> or pad:axis:<0-5><+|->, got '%s'" % raw)
			match parts[1].to_lower():
				"button":
					return _parse_pad_button(parts[2])
				"axis":
					return _parse_pad_axis(parts[2])
			return _bad_descriptor("unknown pad input '%s' (expected pad:button:<n> or pad:axis:<n><+|->)" % raw)
		"key":
			if parts.size() < 2:
				return _bad_descriptor("expected key:<name>, got '%s'" % raw)
			return _parse_key(parts[1])
		"mouse":
			if parts.size() < 2:
				return _bad_descriptor("expected mouse:<button>, got '%s'" % raw)
			return _parse_mouse(parts[1])
	return _bad_descriptor("unknown binding '%s' (expected %s)" % [raw, DESCRIPTOR_HELP])


## The InputEvent for a descriptor, or null if it is not valid.
static func event_from(descriptor: String) -> InputEvent:
	var parsed: Dictionary = parse_descriptor(descriptor)
	return parsed["event"] if parsed["ok"] else null


## The descriptor for an InputMap event, or "" when the grammar cannot express it exactly.
static func descriptor_of(event: InputEvent) -> String:
	if event is InputEventJoypadButton:
		var button := event as InputEventJoypadButton
		return "pad:button:%d" % button.button_index if button.device == -1 else ""
	if event is InputEventJoypadMotion:
		var motion := event as InputEventJoypadMotion
		if motion.device != -1 or absf(motion.axis_value) != 1.0:
			return ""
		return "pad:axis:%d%s" % [motion.axis, "+" if motion.axis_value > 0.0 else "-"]
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.alt_pressed or key.shift_pressed or key.ctrl_pressed or key.meta_pressed:
			return ""
		if key.physical_keycode != KEY_NONE:
			return "key:" + OS.get_keycode_string(key.physical_keycode)
		if key.keycode == KEY_QUOTELEFT:
			return "key:" + OS.get_keycode_string(key.keycode)  # not expressible, but validation names the console key
		return ""
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.alt_pressed or mouse.shift_pressed or mouse.ctrl_pressed or mouse.meta_pressed:
			return ""
		return "mouse:%d" % mouse.button_index
	return ""


## The descriptor of a key the player pressed by itself, or "" for one with another held, and for the keys the system keeps (Alt, and
## the Windows or Command key). Shift and Ctrl report themselves as held while they are pressed, so their own flag does not count.
static func pressed_key(event: InputEventKey) -> String:
	var code: Key = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
	if code == KEY_ALT or code == KEY_META or event.alt_pressed or event.meta_pressed or (event.shift_pressed and code != KEY_SHIFT) \
			or (event.ctrl_pressed and code != KEY_CTRL):
		return ""
	return "key:" + OS.get_keycode_string(code) if event.physical_keycode != KEY_NONE or code == KEY_QUOTELEFT else ""


static func _bad_descriptor(message: String) -> Dictionary:
	return {"ok": false, "descriptor": "", "event": null, "error": message}


static func _good_descriptor(descriptor: String, event: InputEvent) -> Dictionary:
	return {"ok": true, "descriptor": descriptor, "event": event, "error": ""}


static func _parse_pad_button(text: String) -> Dictionary:
	if not text.is_valid_int():
		return _bad_descriptor("pad button index must be a number 0-%d, got '%s'" % [MAX_PAD_BUTTON, text])
	var index: int = text.to_int()
	if index == GUIDE_BUTTON:
		return _bad_descriptor("pad button 5 is Guide, which is not used (standard buttons are 0-%d)" % MAX_PAD_BUTTON)
	if index < 0 or index > MAX_PAD_BUTTON:
		return _bad_descriptor("pad button %d is outside the standard layout (0-%d)" % [index, MAX_PAD_BUTTON])
	var event := InputEventJoypadButton.new()
	event.device = -1
	event.button_index = index as JoyButton
	return _good_descriptor("pad:button:%d" % index, event)


static func _parse_pad_axis(text: String) -> Dictionary:
	var sign_char: String = text.right(1)
	var digits: String = text.left(text.length() - 1)
	if (sign_char != "+" and sign_char != "-") or not digits.is_valid_int():
		return _bad_descriptor("pad axis must be <0-%d>+ or <0-%d>-, got '%s'" % [MAX_PAD_AXIS, MAX_PAD_AXIS, text])
	var index: int = digits.to_int()
	if index < 0 or index > MAX_PAD_AXIS:
		return _bad_descriptor("pad axis %d is outside the standard layout (0-%d)" % [index, MAX_PAD_AXIS])
	if index >= JOY_AXIS_TRIGGER_LEFT and sign_char == "-":
		return _bad_descriptor("pad axis %d is a trigger and only reads in the + direction" % index)
	var event := InputEventJoypadMotion.new()
	event.device = -1
	event.axis = index as JoyAxis
	event.axis_value = 1.0 if sign_char == "+" else -1.0
	return _good_descriptor("pad:axis:%d%s" % [index, sign_char], event)


static func _parse_key(text: String) -> Dictionary:
	var key_name: String = text.strip_edges()
	var code: int = OS.find_keycode_from_string(key_name)
	if code == KEY_NONE:
		code = OS.find_keycode_from_string(key_name.replace("_", " "))
	if code == KEY_NONE:
		return _bad_descriptor("unknown key name '%s' (Godot's names: E, Space, Left, F3, Kp 0 ...)" % key_name)
	if (code & KEY_MODIFIER_MASK) != 0:
		return _bad_descriptor("'%s' uses a modifier; bind one plain key" % key_name)
	if code == KEY_QUOTELEFT or code == KEY_SECTION:  # the console key, on ANSI and ISO boards
		return _bad_descriptor("key:%s is the console key and cannot be bound to an action" % OS.get_keycode_string(code as Key))
	var event := InputEventKey.new()
	event.device = -1
	event.physical_keycode = code as Key
	return _good_descriptor("key:" + OS.get_keycode_string(code as Key), event)


static func _parse_mouse(text: String) -> Dictionary:
	if not text.is_valid_int() or not MOUSE_BUTTONS.has(text.to_int()):
		return _bad_descriptor("mouse button must be 1 (left), 2 (right), 3 (middle), 8 or 9 (side), got '%s'" % text)
	var event := InputEventMouseButton.new()
	event.device = -1
	event.button_index = text.to_int() as MouseButton
	return _good_descriptor("mouse:%d" % text.to_int(), event)
