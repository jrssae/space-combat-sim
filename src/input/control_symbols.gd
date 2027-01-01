class_name ControlSymbols
extends RefCounted
## Which symbols stand for a control in a line of text (M10): the pad's part, the key or the mouse button it is bound to now, on
## the device the pilot used last. What comes out is the text with a mark where `ControlText` writes a name; `SymbolText` draws the marks and
## `plain` turns them back into words. A text with marks may be wrapped at its spaces and set in capitals like any other. Pure: tests hand
## in the events.
##
## A symbol's id: `pad:<part>` with `PadLegend`'s parts (`pad:x`, `pad:l3`), a stick or the D-pad with the ways it is pushed after
## another colon (`pad:rs:ud`, `pad:dpad:r`; none: the whole stick, `x`: its diagonals), `key:<name>`, `mouse:<1 to 5>`, `mouse:wheel:u`,
## `mouse:move`.

## A mark in the text is an id between these two characters (Unicode's private use: no line has them).
const OPEN: String = "\uE000"
const CLOSE: String = "\uE001"
const DIAGONALS: String = "x"
# A space inside a mark (`PAGE UP`), so nobody wraps a line in the middle of one.
const _HARD_SPACE: String = "\u00A0"
## The names `ControlCheck`'s `pad_extra` and `keys_extra` give to what no action binds.
const NAMED: Dictionary[String, String] = {
	"L STICK": "pad:ls", "R STICK": "pad:rs", "L STICK DIAGONAL": "pad:ls:x", "R STICK DIAGONAL": "pad:rs:x",
	"MOUSE": "mouse:move", "MOUSE WHEEL": "mouse:wheel", "MOUSE WHEEL UP": "mouse:wheel:u", "MOUSE WHEEL DOWN": "mouse:wheel:d",
}
const _STICKS: Array[StringName] = [&"ls", &"rs"]
# The way a stick is pushed, by axis parity (even: sideways, odd: fore and aft) and sign (negative first).
const _WAYS: Array[Array] = [["l", "r"], ["u", "d"]]
const _DPAD: Dictionary[StringName, String] = {&"dpad_up": "pad:dpad:u", &"dpad_down": "pad:dpad:d",
		&"dpad_left": "pad:dpad:l", &"dpad_right": "pad:dpad:r"}
# The engine's button to the number a mouse's maker gives it, and that number's name in words.
const _MOUSE_NUMBERS: Dictionary[int, int] = {MOUSE_BUTTON_LEFT: 1, MOUSE_BUTTON_RIGHT: 2, MOUSE_BUTTON_MIDDLE: 3, MOUSE_BUTTON_XBUTTON1: 4,
		MOUSE_BUTTON_XBUTTON2: 5}
const _WAY_ORDER: String = "lrudx"
const _WAY_WORDS: Dictionary[String, String] = {"l": "LEFT", "r": "RIGHT", "u": "UP", "d": "DOWN", "x": "DIAGONAL"}
const _PRESS_WORDS: Dictionary[StringName, String] = {&"hold": "HOLD ", &"tap": "TAP "}


static func mark(id: String) -> String:
	return OPEN + id.replace(" ", _HARD_SPACE) + CLOSE


## The mark of the key with this name (`PAGE UP`).
static func key(named: String) -> String:
	return mark("key:" + named)


## The mark of a profile's binding (`key:Space`, `pad:axis:3-`), "" for one without a symbol.
static func binding(descriptor: String) -> String:
	var event: InputEvent = ControlDescriptors.event_from(descriptor)
	var id: String = of_event(event) if event != null else ""
	return mark(id) if not id.is_empty() else ""


## The mark of the pad's button that does `button`'s work in the menus (`ui_accept` is `JOY_BUTTON_A`), which on a pad that reports by label is
## not where the game's own bindings have it.
static func menu_button(button: JoyButton) -> String:
	return mark(of_widget(PadLegend.widget_of_button(PadLayout.button_index(PadLayout.active, button))))


## `text` with every `{action:...}` placeholder replaced by its control's symbol on `device`. `events_of` (action -> Array[InputEvent])
## replaces the live `InputMap`.
static func resolve(text: String, device: InputSource.Device, events_of: Callable = Callable()) -> String:
	var out: String = ""
	var at: int = 0
	while true:
		var open: int = text.find(ControlText.OPEN, at)
		var close: int = text.find(ControlText.CLOSE, open) if open >= 0 else -1
		if close < 0:
			break
		var from: int = open + ControlText.OPEN.length()
		out += text.substr(at, open - at) + of_actions(text.substr(from, close - from).split(",", false), device, events_of)
		at = close + ControlText.CLOSE.length()
	return out + text.substr(at)


## The symbol for `actions` on `device`: the first of them that device binds, a key and a mouse button side by side. With none, the
## other device's; with none at all, `ControlText.UNBOUND`.
static func of_actions(actions: PackedStringArray, device: InputSource.Device, events_of: Callable = Callable()) -> String:
	var other: InputSource.Device = InputSource.Device.KEYS if device == InputSource.Device.PAD else InputSource.Device.PAD
	for wanted: InputSource.Device in [device, other]:
		for action: String in actions:
			var events: Array = _events(StringName(action.strip_edges()), events_of)
			var found := PackedStringArray()
			for prefix: String in _prefixes(wanted):
				var ids: PackedStringArray = _ids(events, prefix)
				if not ids.is_empty():
					found.append(mark(ids[0]))
			if not found.is_empty():
				return " / ".join(found)
	return ControlText.UNBOUND


## What to press for `check` on `device` alone (`HOLD` and the symbols). What no action binds is another way to do it, or for a check
## with something held what goes with it (free look: the button and the stick). With nothing on the device, the other device's, else
## `ControlText.UNBOUND`.
static func for_check(check: ControlCheck, device: InputSource.Device, events_of: Callable = Callable()) -> String:
	var other: InputSource.Device = InputSource.Device.KEYS if device == InputSource.Device.PAD else InputSource.Device.PAD
	for wanted: InputSource.Device in [device, other]:
		var sides := PackedStringArray()
		var extra: String = check.pad_extra if wanted == InputSource.Device.PAD else check.keys_extra
		var extra_id: String = NAMED.get(extra, "key:" + extra) if not extra.is_empty() else ""
		for prefix: String in _prefixes(wanted):
			var beside: String = extra_id if prefix != "key:" and not check.held else ""
			var side: String = _check_side(check, prefix, beside, events_of)
			if not side.is_empty():
				sides.append(side)
		if not sides.is_empty():
			var along: String = " + " + mark(extra_id) if check.held and not extra_id.is_empty() else ""
			return _PRESS_WORDS.get(check.press, "") + " / ".join(sides) + along
	return ControlText.UNBOUND


## The symbol an event is; "" for one no control of the game uses (the Guide button).
static func of_event(event: InputEvent) -> String:
	if event is InputEventKey:
		return "key:" + BindingNames.key_name(event)
	if event is InputEventMouseButton:
		var button: int = (event as InputEventMouseButton).button_index
		if button == MOUSE_BUTTON_WHEEL_UP or button == MOUSE_BUTTON_WHEEL_DOWN:
			return "mouse:wheel:" + ("u" if button == MOUSE_BUTTON_WHEEL_UP else "d")
		return "mouse:%d" % _MOUSE_NUMBERS[button] if _MOUSE_NUMBERS.has(button) else ""
	if event is InputEventJoypadButton:
		return of_widget(PadLegend.widget_of_button((event as InputEventJoypadButton).button_index))
	if event is InputEventJoypadMotion:
		var motion := event as InputEventJoypadMotion
		var part: StringName = PadLegend.widget_of_axis(motion.axis)
		if _STICKS.has(part):
			return "pad:%s:%s" % [part, _WAYS[motion.axis % 2][1 if motion.axis_value > 0.0 else 0]]
		return of_widget(part)
	return ""


## The symbol of a part of the pad (`PadLegend.WIDGETS`), "" for none.
static func of_widget(widget: StringName) -> String:
	if widget == &"":
		return ""
	return _DPAD.get(widget, "pad:%s" % widget)


## `ids` with the ways of one stick, or of the D-pad, drawn together: stick up and stick down are one stick with two arrows.
static func merged(ids: PackedStringArray) -> PackedStringArray:
	var ways: Dictionary[String, String] = {}
	var out := PackedStringArray()
	for id: String in ids:
		var parts: PackedStringArray = id.split(":")
		var whole: String = ":".join(parts.slice(0, 2)) if parts[0] == "pad" and parts.size() == 3 else id
		if whole != id:
			ways[whole] = ways.get(whole, "") + parts[2]
		if not out.has(whole):
			out.append(whole)
	for i: int in out.size():
		if ways.has(out[i]):
			var sorted: String = ""
			for way: String in _WAY_ORDER:
				if ways[out[i]].contains(way):
					sorted += way
			out[i] += ":" + sorted
	return out


## `text` with every mark written out as the game names that control in words: what the console and a test read.
static func plain(text: String) -> String:
	var out: String = ""
	for piece: PackedStringArray in pieces(text):
		out += name_of(piece[1]) if not piece[1].is_empty() else piece[0]
	return out


## `text` cut at its marks, in order: `[words, ""]` or `["", id]`.
static func pieces(text: String) -> Array[PackedStringArray]:
	var out: Array[PackedStringArray] = []
	var at: int = 0
	while at < text.length():
		var open: int = text.find(OPEN, at)
		var close: int = text.find(CLOSE, open) if open >= 0 else -1
		if close < 0:
			out.append(PackedStringArray([text.substr(at), ""]))
			break
		if open > at:
			out.append(PackedStringArray([text.substr(at, open - at), ""]))
		out.append(PackedStringArray(["", _id_in(text.substr(open + 1, close - open - 1))]))
		at = close + 1
	return out


## `text` in words as the menus write them (`Left mouse button`, `L stick up`, `Page Up`): what a screen reader says of a page.
static func in_menu_words(text: String) -> String:
	var out: String = ""
	for piece: PackedStringArray in pieces(text):
		out += _menu_name_of(piece[1]) if not piece[1].is_empty() else piece[0]
	return out


static func _menu_name_of(id: String) -> String:
	var parts: PackedStringArray = id.split(":", true, 1)
	if parts[0] == "key":
		return " ".join(Array(parts[1].split(" ")).map(func(word: String) -> String: return word.left(1) + word.substr(1).to_lower()))
	parts = id.split(":")
	var ways: String = " " + "/".join(Array(parts[2].split("")).map(func(way: String) -> String: return _WAY_WORDS[way].to_lower())) if parts.size() == 3 else ""
	if parts[0] == "mouse":
		if parts[1].is_valid_int():
			return BindingNames.MOUSE_BUTTONS[_MOUSE_NUMBERS.find_key(parts[1].to_int())][1]
		return "Mouse" if parts[1] == "move" else "Mouse wheel" + ways
	return ("D-pad" if parts[1] == "dpad" else PadLegend.tag_of(StringName(parts[1]))) + ways


## The words for a symbol: `X`, `R STICK UP/DOWN`, `SHIFT`, `MOUSE 4`.
static func name_of(id: String) -> String:
	var parts: PackedStringArray = id.split(":", true, 1)
	if parts[0] == "key":
		return parts[1]
	parts = id.split(":")
	var way: String = ""
	if parts.size() == 3:
		var words := PackedStringArray()
		for letter: String in parts[2]:
			words.append(_WAY_WORDS[letter])
		way = " " + "/".join(words)
	if parts[0] == "mouse":
		if parts[1].is_valid_int():
			return BindingNames.MOUSE_BUTTONS[_MOUSE_NUMBERS.find_key(parts[1].to_int())][0]
		return "MOUSE" if parts[1] == "move" else "MOUSE WHEEL" + way
	return ("D-PAD" if parts[1] == "dpad" else PadLegend.tag_of(StringName(parts[1])).to_upper()) + way


## Whether the player can do `check` at all: something is bound to it, or it names an input no action binds.
static func is_bound(check: ControlCheck, events_of: Callable = Callable()) -> bool:
	return for_check(check, InputSource.Device.PAD, events_of) != ControlText.UNBOUND


## The whole of a check in words, for the console: what to press on either device, then what to do (`LT + RT / W: FIRE BOTH MAIN PODS`).
static func line_of(check: ControlCheck, events_of: Callable = Callable()) -> String:
	var on_pad: String = for_check(check, InputSource.Device.PAD, events_of)
	var on_keys: String = for_check(check, InputSource.Device.KEYS, events_of)
	var press: String = _PRESS_WORDS.get(check.press, "")
	return "%s: %s" % [plain(on_pad if on_keys == on_pad else on_pad + " / " + on_keys.trim_prefix(press)), check.title()]


# A mark's id as it was made: its spaces plain again, and its capitals right however the line around it was set.
static func _id_in(marked: String) -> String:
	var id: String = marked.replace(_HARD_SPACE, " ")
	return "key:" + id.substr(4).to_upper() if id.substr(0, 4).to_lower() == "key:" else id.to_lower()


# One kind of control's part of a check: the one that does it all (W for both main pods), or each action's joined with +; where any
# action will do, each action's first, and `beside`.
static func _check_side(check: ControlCheck, prefix: String, beside: String, events_of: Callable) -> String:
	var firsts := PackedStringArray()
	var shared: Array = []
	for i: int in check.actions.size():
		var ids: PackedStringArray = _ids(_events(check.actions[i], events_of), prefix)
		shared = Array(ids) if i == 0 else shared.filter(func(id: String) -> bool: return ids.has(id))
		if ids.is_empty():
			if check.need_all:
				firsts.clear()  # this device cannot press them all
				break
		elif not firsts.has(ids[0]):
			firsts.append(ids[0])
	if check.need_all and not firsts.is_empty():
		return mark(shared[0]) if not shared.is_empty() else " + ".join(Array(firsts).map(mark))
	if not beside.is_empty():
		firsts.append(beside)
	return " or ".join(Array(merged(firsts)).map(mark))


static func _prefixes(device: InputSource.Device) -> PackedStringArray:
	return PackedStringArray(["pad:"]) if device == InputSource.Device.PAD else PackedStringArray(["key:", "mouse:"])


# The symbols of `events` whose id begins with `prefix`, each once.
static func _ids(events: Array, prefix: String) -> PackedStringArray:
	var out := PackedStringArray()
	for event: InputEvent in events:
		var id: String = of_event(event)
		if id.begins_with(prefix) and not out.has(id):
			out.append(id)
	return out


static func _events(action: StringName, events_of: Callable) -> Array:
	if events_of.is_valid():
		return events_of.call(action)
	return InputMap.action_get_events(action) if InputMap.has_action(action) else []
