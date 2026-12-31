class_name MappingQuestions
extends RefCounted
## The questions a mapping page (`ControlsScreen`) asks on a page of their own: what to do with changes that are not saved when it is
## left, and whether to put it back to its defaults.

const SAVE: StringName = &"save"
const DROP: StringName = &"drop"
const STAY: StringName = &"stay"
const ControlProfilesScript := preload("res://src/autoload/control_profiles.gd")
## What the reset of a page changes and what it leaves, by its side.
const RESET_HELP: Dictionary[StringName, String] = {
	ControlsModel.PAD: "Every control on this page gets its standard buttons back, and the controller layout is Auto again. The keyboard, the mouse, and the other settings stay as they are.",
	ControlsModel.KEYS: "Every control on this page gets its standard keys back, and the mouse settings on it their defaults. The controller and the other settings stay as they are."}


## Asked before the page is left with changes: `chosen` answers with `SAVE`, `DROP` or `STAY`.
static func leave(profiles: ControlProfilesScript) -> ChoiceListScreen:
	var own: bool = profiles.can_save_active()
	var from: String = ControlsModel.profile_title(profiles.active_name)
	var into: String = from if own else ControlsModel.profile_title(profiles.store.free_name())
	var ask := ChoiceListScreen.new()
	ask.setup("Save your changes?", [
		{"id": SAVE, "text": "Save changes" if own else "Save as %s" % into,
				"info": ObjectivesModel.briefing("", "Keeps the controls you have now in %s." % into)},
		{"id": DROP, "text": "Drop changes", "info": ObjectivesModel.briefing("", "Brings back the controls of %s." % from)},
		{"id": STAY, "text": "Stay on this page"}] as Array[Dictionary])
	ask.compact = true
	ask.show_pad = false
	ask.show_right = false
	return ask


## Asked before the page called `named` for the side `device` goes back to its defaults.
static func reset(named: String, device: StringName) -> ConfirmScreen:
	var ask := ConfirmScreen.new()
	ask.setup_confirm("Reset %s to defaults?" % named, RESET_HELP[device])
	return ask


## Saves the changes, over the player's own profile in use or as a new one when it came with the game; or drops them when not
## `save`. `keep` writes the choice for the next start. Returns what went wrong, or "".
static func settle(profiles: ControlProfilesScript, save: bool, keep: bool) -> String:
	var errors: PackedStringArray
	if not save:
		errors = profiles.use(profiles.active_name)["errors"]
	else:
		errors = profiles.save_active() if profiles.can_save_active() else profiles.save_as(profiles.store.free_name())
	if errors.is_empty():
		return profiles.keep_choice() if keep else ""
	return "Not saved: %s" % errors[0] if save else errors[0]
