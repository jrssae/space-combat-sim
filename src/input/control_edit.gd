class_name ControlEdit
extends RefCounted
## Changes to a control profile as the mapping pages make them: an action has places on each side (the controller, or the keyboard
## with the mouse), the first its primary control and the second its alternate. Every change answers with a new profile, or with why
## not in the player's words. Pure: `ControlProfiles.change` applies the result.

const PLACES: int = 2


## The controls `action` has on one side, in order.
static func on_side(profile: ControlProfile, action: StringName, device: StringName) -> PackedStringArray:
	return ControlsModel.descriptors_on(profile, action, device)


## The other actions `descriptor` works for, in the order the pages list them.
static func users(profile: ControlProfile, descriptor: String, but: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for group: Dictionary in ControlHelp.GROUPS:
		for action: StringName in group["actions"]:
			if action != but and profile.descriptors_for(action).has(descriptor):
				out.append(action)
	return out


## Why no action can have this control, or "".
static func refusal(descriptor: String) -> String:
	var parsed: Dictionary = ControlProfile.parse_descriptor(descriptor)
	if parsed["ok"]:
		return ""
	return "That key opens the console." if String(parsed["error"]).contains("console key") else "The game cannot use that one."


## Whether `event` on a control takes it away: Delete, the pad's left face button, or a right click.
static func asks_clear(event: InputEvent) -> bool:
	var key := event as InputEventKey
	var pad := event as InputEventJoypadButton
	var mouse := event as InputEventMouseButton
	return (key != null and key.pressed and not key.echo and key.keycode == KEY_DELETE) \
			or (pad != null and pad.pressed and pad.button_index == JOY_BUTTON_X) \
			or (mouse != null and mouse.pressed and mouse.button_index == MOUSE_BUTTON_RIGHT)


## Puts `descriptor` in place `at` of `action`, in place of what was there. With `move` the actions that had it lose it; one that the
## controller must reach and that would be left without takes the control that was replaced here.
static func put(profile: ControlProfile, action: StringName, at: int, descriptor: String, move: bool = false) -> Dictionary:
	var refused: String = refusal(descriptor)
	if not refused.is_empty():
		return _failed(refused)
	var device: StringName = ControlsModel.device_of(descriptor)
	var side: PackedStringArray = on_side(profile, action, device)
	var old: String = side[at] if at < side.size() else ""
	var copy: ControlProfile = profile.duplicate_profile()
	var had: int = side.find(descriptor)
	if had >= 0 and at < side.size():
		side[had] = old  # it was in the other place: they trade
		side[at] = descriptor
	elif had < 0 and at < side.size():
		side[at] = descriptor
	elif had < 0:
		side.append(descriptor)
	_set_side(copy, action, device, side)
	if move:
		for other: StringName in users(profile, descriptor, action):
			var left: PackedStringArray = on_side(copy, other, device)
			left.remove_at(left.find(descriptor))
			if left.is_empty() and not old.is_empty() and _needs(other, device):
				left.append(old)
			_set_side(copy, other, device, left)
	return _checked(copy)


## Takes the control in place `at` away; an alternate moves up.
static func clear(profile: ControlProfile, action: StringName, device: StringName, at: int) -> Dictionary:
	var side: PackedStringArray = on_side(profile, action, device)
	var copy: ControlProfile = profile.duplicate_profile()
	if at < side.size():
		side.remove_at(at)
	_set_side(copy, action, device, side)
	return _checked(copy)


## Whether there is a control in place `at` that can be taken away.
static func can_clear(profile: ControlProfile, action: StringName, device: StringName, at: int) -> bool:
	return at >= 0 and at < on_side(profile, action, device).size() and bool(clear(profile, action, device, at)["ok"])


## Gives `action` the controls `standard` has for it on this side.
static func reset(profile: ControlProfile, standard: ControlProfile, action: StringName, device: StringName) -> Dictionary:
	var copy: ControlProfile = profile.duplicate_profile()
	_set_side(copy, action, device, on_side(standard, action, device))
	return _checked(copy)


## Gives every action the controls `standard` has for it on this side; the other side keeps its own.
static func reset_side(profile: ControlProfile, standard: ControlProfile, device: StringName) -> Dictionary:
	var copy: ControlProfile = profile.duplicate_profile()
	for action: StringName in InputAdapter.ACTIONS:
		_set_side(copy, action, device, on_side(standard, action, device))
	return _checked(copy)


## Whether `action` has other controls on this side than `standard` gives it.
static func differs(profile: ControlProfile, standard: ControlProfile, action: StringName, device: StringName) -> bool:
	return on_side(profile, action, device) != on_side(standard, action, device)


# The controller must reach most actions; the keyboard page may leave any without a key.
static func _needs(action: StringName, device: StringName) -> bool:
	return device == ControlsModel.PAD and not ControlProfile.KEYBOARD_ONLY.has(action)


# The controller's controls stand first in a profile, as in the standard one.
static func _set_side(profile: ControlProfile, action: StringName, device: StringName, side: PackedStringArray) -> void:
	var pad: PackedStringArray = side if device == ControlsModel.PAD else on_side(profile, action, ControlsModel.PAD)
	var keys: PackedStringArray = side if device == ControlsModel.KEYS else on_side(profile, action, ControlsModel.KEYS)
	profile.bindings[action] = Array(pad + keys)


static func _checked(profile: ControlProfile) -> Dictionary:
	for action: StringName in InputAdapter.ACTIONS:
		if _needs(action, ControlsModel.PAD) and on_side(profile, action, ControlsModel.PAD).is_empty():
			return _failed("%s must keep a control on the controller." % ControlHelp.title_of(action))
	var errors: PackedStringArray = profile.validate()
	return {"ok": true, "profile": profile, "error": ""} if errors.is_empty() else _failed(errors[0])


static func _failed(why: String) -> Dictionary:
	return {"ok": false, "profile": null, "error": why}
