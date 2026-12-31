class_name ControlsModel
extends RefCounted
## The words of the mapping pages (architecture §18, D57; M5-T04): what an action and a binding are called, the rows, the
## suggested name for a new profile and what the right panel says. Pure: it reads profiles and names, no InputMap.

## The two sides a binding can be on, one page each: the controller, and the keyboard with the mouse.
const PAD: StringName = &"pad"
const KEYS: StringName = &"keys"
## What the built-in profiles are called on the page.
const PROFILE_TITLES: Dictionary[String, String] = {ControlProfile.DEFAULT_NAME: "Standard", "m1_classic": "Classic"}
## The actions the mouse's movement does by itself, with nothing to bind (the right stick's side of `InputAdapter.sample`).
const MOUSE_MOTION: Array[StringName] = [InputAdapter.PITCH_DOWN, InputAdapter.PITCH_UP, InputAdapter.YAW_LEFT, InputAdapter.YAW_RIGHT]
const MOTION_HELP: String = "Moving the mouse does this too."
## The camera's row names the wheel too, which needs no binding: it moves the camera a place per notch.
const WHEEL_HELP: String = "The mouse wheel does this too: up moves the camera in, down moves it out."
const _STICK_SIDES: Dictionary = {"0-": "left", "0+": "right", "1-": "up", "1+": "down",
		"2-": "left", "2+": "right", "3-": "up", "3+": "down"}


## The actions of a page: every one, but the target button that is there for the other side's hand, unless something is set on it.
static func shows(profile: ControlProfile, action: StringName, device: StringName) -> bool:
	var spare: StringName = InputAdapter.TARGET_NEXT if device == PAD else InputAdapter.TARGET_CYCLE
	return action != spare or not descriptors_on(profile, action, device).is_empty()


## The action whose name and help stand for `action` on a page: the second target button is the target button where the first one
## is not listed.
static func named_as(profile: ControlProfile, action: StringName, device: StringName) -> StringName:
	return InputAdapter.TARGET_CYCLE if action == InputAdapter.TARGET_NEXT and not shows(profile, InputAdapter.TARGET_CYCLE, device) else action


## An action's name on a page.
static func title_of(profile: ControlProfile, action: StringName, device: StringName) -> String:
	return ControlHelp.title_of(named_as(profile, action, device))


## An action's name on its row, with what the mouse does unasked.
static func row_title(profile: ControlProfile, action: StringName, device: StringName) -> String:
	if device == KEYS and MOUSE_MOTION.has(action):
		return "%s (and the mouse)" % ControlHelp.title_of(action)
	if device == KEYS and action == InputAdapter.TOGGLE_CAMERA:
		return "%s (and the mouse wheel)" % ControlHelp.title_of(action)
	return title_of(profile, action, device)


## "Fire", "Fire and Brake", "Fire, Brake, and Pause".
static func titles_of(profile: ControlProfile, actions: Array[StringName], device: StringName) -> String:
	var names: Array = actions.map(func(action: StringName) -> String: return title_of(profile, action, device))
	if names.size() < 3:
		return " and ".join(PackedStringArray(names))
	return "%s, and %s" % [", ".join(PackedStringArray(names.slice(0, -1))), names[-1]]


## The side a binding is on (`PAD` or `KEYS`); one it cannot name counts as the keyboard's, where a hand-edited profile puts it.
static func device_of(descriptor: String) -> StringName:
	return PAD if descriptor.begins_with("pad:") else KEYS


## The action's bindings on one side, in the profile's order.
static func descriptors_on(profile: ControlProfile, action: StringName, device: StringName) -> PackedStringArray:
	var out := PackedStringArray()
	for descriptor: String in profile.descriptors_for(action):
		if device_of(descriptor) == device:
			out.append(descriptor)
	return out


## A binding as the player reads it ("A", "L stick left", "Space"); one it cannot name is shown as it is.
static func binding_text(descriptor: String) -> String:
	var parts: PackedStringArray = descriptor.split(":", true, 2)
	if parts.size() < 2:
		return descriptor
	match parts[0]:
		"pad":
			var widget: StringName = PadLegend.widget_of(descriptor)
			if widget == &"":
				return descriptor
			if parts[1] == "axis" and (widget == &"ls" or widget == &"rs"):
				return "%s %s" % [PadLegend.tag_of(widget), _STICK_SIDES[parts[2]]]
			return PadLegend.tag_of(widget)
		"key":
			return BindingNames.key_text(parts[1])
		"mouse":
			var button: int = parts[1].to_int()
			return BindingNames.MOUSE_BUTTONS[button][1] if BindingNames.MOUSE_BUTTONS.has(button) else descriptor
	return descriptor


## The same as its symbol, marked; one without a symbol in words.
static func binding_mark(descriptor: String) -> String:
	var drawn: String = ControlSymbols.binding(descriptor)
	return drawn if not drawn.is_empty() else binding_text(descriptor)


## Shows the control in place `at` of an action on its page's side in the page's `cell`: its symbol, or that there is none.
static func show_place(cell: SymbolButton, profile: ControlProfile, action: StringName, device: StringName, at: int) -> void:
	var words: String = place_text(profile, action, device, at)
	var side: PackedStringArray = descriptors_on(profile, action, device)
	var drawn: String = ControlSymbols.binding(side[at]) if at < side.size() else ""
	if drawn.is_empty():
		cell.show_words(words)
	else:
		cell.show_control(words, drawn + words.substr(binding_text(side[at]).trim_suffix(" button").length()))


## The control in place `at` of an action on its page's side, short ("Left mouse"), or that there is none. More than the page has
## places for are counted.
static func place_text(profile: ControlProfile, action: StringName, device: StringName, at: int) -> String:
	var side: PackedStringArray = descriptors_on(profile, action, device)
	if at >= side.size():
		return "Not set"
	var more: int = side.size() - ControlEdit.PLACES
	return binding_text(side[at]).trim_suffix(" button") + (" +%d" % more if at == ControlEdit.PLACES - 1 and more > 0 else "")


## What an action does, and what the mouse does for it unasked.
static func help_text(profile: ControlProfile, action: StringName, device: StringName) -> String:
	if device == KEYS and MOUSE_MOTION.has(action):
		return "%s %s" % [ControlHelp.text_of(action), MOTION_HELP]
	if device == KEYS and action == InputAdapter.TOGGLE_CAMERA:
		return "%s %s" % [ControlHelp.text_of(action), WHEEL_HELP]
	return ControlHelp.text_of(named_as(profile, action, device))


## What the buttons of the device in hand do for the control in focus, marked for their symbols: a place for a control takes a press (`changes`), and one that
## is set can be cleared (`clears`).
static func keys_text(used: InputSource.Device, changes: bool, clears: bool) -> String:
	var pad: bool = used == InputSource.Device.PAD
	var parts := PackedStringArray()
	if changes:
		parts.append("%s: change" % (ControlSymbols.menu_button(JOY_BUTTON_A) if pad else _key_or_mouse("ENTER", 1)))
	if clears:
		parts.append("%s: clear" % (ControlSymbols.menu_button(JOY_BUTTON_X) if pad else _key_or_mouse("DELETE", 2)))
	parts.append("%s: other groups" % " / ".join([ControlSymbols.menu_button(JOY_BUTTON_LEFT_SHOULDER),
			ControlSymbols.menu_button(JOY_BUTTON_RIGHT_SHOULDER)] if pad else [ControlSymbols.key("PAGE UP"), ControlSymbols.key("PAGE DOWN")]))
	parts.append("%s: back" % cancel_text(used))
	return "   ".join(parts)


static func _key_or_mouse(key: String, button: int) -> String:
	return "%s / %s" % [ControlSymbols.key(key), ControlSymbols.mark("mouse:%d" % button)]


## What the page asks for while it waits for a press.
static func press_text(profile: ControlProfile, action: StringName, device: StringName) -> String:
	var wanted: String = "Press a button, stick, or trigger" if device == PAD else "Press a key or mouse button"
	return "%s for %s." % [wanted, title_of(profile, action, device)]


## What cancels a wait for a press, on the device in hand, marked.
static func cancel_text(used: InputSource.Device) -> String:
	return ControlSymbols.menu_button(JOY_BUTTON_B) if used == InputSource.Device.PAD else ControlSymbols.key("ESC")


## The first row of the controller's page: the controller layout and, for Auto, what was found.
static func layout_row_text(setting: StringName, detected: StringName) -> String:
	return "Controller layout: %s" % PadLayout.setting_text(setting, detected)


## The row that opens the list of profiles: the one in use, and whether it has changes to save.
static func profile_row_text(profile_name: String, unsaved: bool) -> String:
	return "Profile: %s%s" % [profile_title(profile_name), " (unsaved changes)" if unsaved else ""]


## A profile's name as the page writes it: "Standard", "My controls".
static func profile_title(profile_name: String) -> String:
	return PROFILE_TITLES.get(profile_name, MissionCatalog.readable(profile_name))


## A profile's row in the picker, from its entry in the store, and what is under the list while it has the focus.
static func profile_entry_text(entry: Dictionary, active_name: String) -> String:
	var text: String = profile_title(entry["name"])
	if entry["name"] == active_name:
		text += "  (in use)"
	return text if entry["valid"] else text + "  (cannot be used)"


static func profile_entry_help(entry: Dictionary) -> String:
	return String(entry["description"]) if entry["valid"] else "Its file has a mistake: %s" % (entry["errors"] as PackedStringArray)[0]


## Why the typed `text` cannot name a new profile beside the store's `entries`, in the player's words, or "".
static func name_problem(text: String, entries: Array[Dictionary]) -> String:
	var typed: String = text.strip_edges()
	if typed.is_empty():
		return "Type a name."
	for letter: String in typed:
		if not ControlProfile.is_valid_name(clean_name(letter)) and letter != " ":
			return "A name cannot have \"%s\" in it. Use the letters A to Z, digits, and spaces." % letter
	if typed.length() > ControlProfile.MAX_NAME_LENGTH:
		return "The name is too long: %d characters, and %d is the most." % [typed.length(), ControlProfile.MAX_NAME_LENGTH]
	for entry: Dictionary in entries:
		var theirs: String = profile_title(entry["name"])
		if entry["name"] == clean_name(typed) or theirs.to_lower() == typed.to_lower():
			return "There is already a profile called %s. Type another name." % theirs
	return "" if ControlProfile.is_valid_name(clean_name(typed)) else "The computer keeps this name for itself. Type another name."


## Typed text made into a profile name as far as is certain (case, spaces); anything else invalid is left for the store to refuse.
static func clean_name(text: String) -> String:
	return text.strip_edges().to_lower().replace(" ", "_")

