class_name BindingNames
extends RefCounted
## Short names of an action's bindings for a HUD prompt (M7-T27): the pad's glyph, the first key and the first mouse button, so
## a pilot on either reads which button to hold (`HOLD X / SHIFT / MOUSE 4`). Read from the live bindings, so a rebind shows.
## The control checks' hints (M8-T04) name triggers and sticks too (`LT`, `L STICK LEFT`).

## The mouse's buttons, by the engine's number: the prompt's short name, and the menu's.
const MOUSE_BUTTONS: Dictionary = {1: ["LMB", "Left mouse button"], 2: ["RMB", "Right mouse button"], 3: ["MMB", "Middle mouse button"],
		8: ["MOUSE 4", "Mouse 4"], 9: ["MOUSE 5", "Mouse 5"]}
## Keys whose engine name does not read as what is printed on them. The mapping pages, their messages and every hint use it.
const KEYS: Dictionary[String, String] = {
	"Escape": "Esc", "PageUp": "Page Up", "PageDown": "Page Down", "CapsLock": "Caps Lock", "NumLock": "Num Lock",
	"ScrollLock": "Scroll Lock", "Print": "Print Screen", "QuoteLeft": "`", "Minus": "-", "Equal": "=", "BracketLeft": "[", "BracketRight": "]",
	"BackSlash": "\\", "Semicolon": ";", "Apostrophe": "'", "Comma": ",", "Period": ".", "Slash": "/", "Less": "<",
	"Kp 0": "Numpad 0", "Kp 1": "Numpad 1", "Kp 2": "Numpad 2", "Kp 3": "Numpad 3", "Kp 4": "Numpad 4", "Kp 5": "Numpad 5",
	"Kp 6": "Numpad 6", "Kp 7": "Numpad 7", "Kp 8": "Numpad 8", "Kp 9": "Numpad 9", "Kp Enter": "Numpad Enter",
	"Kp Multiply": "Numpad *", "Kp Divide": "Numpad /", "Kp Add": "Numpad +", "Kp Subtract": "Numpad -", "Kp Period": "Numpad .",
}
const _STICKS: Array[StringName] = [&"ls", &"rs"]
# The way a stick is pushed, by axis parity (even: sideways, odd: fore and aft) and sign (negative first).
const _WAYS: Array = [["LEFT", "RIGHT"], ["UP", "DOWN"]]


## "X / SHIFT / MOUSE 4" for these events: one pad control, one key and one mouse button at most, in that order; "" for none.
static func short(events: Array[InputEvent]) -> String:
	var names := PackedStringArray()
	for name: String in [first(events, pad_name), first(events, key_name), first(events, mouse_name)]:
		if not name.is_empty():
			names.append(name)
	return " / ".join(names)


## The first name `namer` (`pad_name`, `key_name` or `mouse_name`) gives for one of `events`; "" for none.
static func first(events: Array[InputEvent], namer: Callable) -> String:
	for event: InputEvent in events:
		var name: String = namer.call(event)
		if not name.is_empty():
			return name
	return ""


## The pad's name for an event: a button's glyph (`X`), a trigger (`LT`) or a stick with the way it is pushed
## (`L STICK LEFT`; the stick alone without `with_way`); "" for anything off the pad.
static func pad_name(event: InputEvent, with_way: bool = true) -> String:
	if event is InputEventJoypadButton:
		var widget: StringName = PadLegend.widget_of("pad:button:%d" % (event as InputEventJoypadButton).button_index)
		return PadLegend.tag_of(widget).to_upper() if widget != &"" else ""
	if not (event is InputEventJoypadMotion):
		return ""
	var motion := event as InputEventJoypadMotion
	var part: StringName = PadLegend.widget_of("pad:axis:%d%s" % [motion.axis, "+" if motion.axis_value > 0.0 else "-"])
	if part == &"":
		return ""
	var tag: String = PadLegend.tag_of(part).to_upper()
	if not with_way or not _STICKS.has(part):
		return tag
	var ways: Array = _WAYS[motion.axis % 2]
	return "%s %s" % [tag, ways[1 if motion.axis_value > 0.0 else 0]]


## A key as the player reads it ("[", "Page Down"), from the engine's name for it ("BracketLeft").
static func key_text(engine_name: String) -> String:
	return KEYS.get(engine_name, engine_name)


## The key's name (`SHIFT`); "" for anything but a key.
static func key_name(event: InputEvent) -> String:
	if not (event is InputEventKey):
		return ""
	var k := event as InputEventKey
	return key_text(OS.get_keycode_string(k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode)).to_upper()


## The mouse button's name (`MOUSE 4`); "" for anything else.
static func mouse_name(event: InputEvent) -> String:
	if not (event is InputEventMouseButton):
		return ""
	var names: Array = MOUSE_BUTTONS.get((event as InputEventMouseButton).button_index, [])
	return names[0] if not names.is_empty() else ""


## The same for an action as the input map binds it now.
static func of_action(action: StringName) -> String:
	if not InputMap.has_action(action):
		return ""
	return short(InputMap.action_get_events(action))
