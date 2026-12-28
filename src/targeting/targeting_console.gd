class_name TargetingConsole
extends RefCounted
## The player's targeting console (architecture §6.4): provider `targeting`, registered by the `TargetingController` that owns it.


static func register(controller: TargetingController) -> void:
	DebugConsole.registry.register_provider(&"targeting", ConsoleVars.new({
		&"selected": {"get": func() -> String: return _selected(controller),
				"set": func(value: Variant) -> String: return _set_selected(controller, value), "type": TYPE_STRING,
				"choices": func() -> PackedStringArray: return _choices(controller), "doc": "Selected target by display name, or none"},
		&"range_m": {"get": func() -> Variant: return _range(controller), "unit": "m", "doc": "Range to the selected target; a station's nearest hull"},
		&"faction": {"get": func() -> Variant: return _faction(controller), "doc": "The selected target's transponder: the faction id it shows, or none"},
		&"true_faction": {"get": func() -> Variant: return _true_faction(controller), "doc": "The selected target's real faction id (a disguised renegade shows another), or none"},
		&"revealed": {"get": func() -> Variant: return _revealed(controller), "type": TYPE_BOOL,
				"doc": "The selected target's faction broadcasts another's transponder and this ship has already given itself away (M10-T02)"},
		&"closing_mps": {"get": func() -> Variant: return _closing(controller), "unit": "m/s",
				"doc": "Closing speed of the selected target (positive = closing), null without a lock on it"},
		&"lock": {"get": func() -> String: return _lock(controller), "doc": "The lock on the selected target: not needed, locked, no lock, or none selected"},
		&"lock_giver": {"get": func() -> String: return _lock_giver(controller),
				"doc": "What the HUD says of who gives that lock, none when it is only this ship's"},
		&"candidates": {"get": func() -> PackedStringArray: return _candidates(controller), "doc": "Targets in sensor range, nearest first"},
		&"subsystem": {"get": func() -> String: return _subsystem(controller),
				"set": func(value: Variant) -> String: return _set_subsystem(controller, value), "type": TYPE_STRING,
				"doc": "The selected capital's aimed subsystem kind (whole when the whole ship); set a kind, next or whole (Q60)"},
		&"subsystems": {"get": func() -> PackedStringArray: return _subsystems(controller),
				"doc": "The selected capital's subsystem kinds: kind, parts standing, the part aimed at and its state"},
	}), controller)


static func _selected(controller: TargetingController) -> String:
	return controller.selected_name() if controller.system.has_selection() else "none"


static func _set_selected(controller: TargetingController, value: Variant) -> String:
	var wanted: String = String(value)
	if wanted.to_lower() == "none":
		controller.clear_selection()
		return ""
	if not controller.select_by_name(wanted):
		return "no target named '%s' in sensor range" % wanted
	return ""


static func _choices(controller: TargetingController) -> PackedStringArray:
	var out := PackedStringArray(["none"])
	for info: TargetInfo in controller.candidates():
		out.append(info.display_name)
	return out


static func _range(controller: TargetingController) -> Variant:
	var readout: TargetReadout = controller.selected_readout()
	return readout.range_m if readout != null else null


static func _faction(controller: TargetingController) -> Variant:
	var readout: TargetReadout = controller.selected_readout()
	return String(readout.faction) if readout != null else "none"


static func _selected_targetable(controller: TargetingController) -> Targetable:
	var id: int = controller.selected_id()
	return instance_from_id(id) as Targetable if id != 0 and is_instance_id_valid(id) else null


static func _true_faction(controller: TargetingController) -> Variant:
	var targetable: Targetable = _selected_targetable(controller)
	return String(targetable.faction) if targetable != null else "none"


static func _revealed(controller: TargetingController) -> Variant:
	var targetable: Targetable = _selected_targetable(controller)
	return targetable != null and not Factions.table().transponder(targetable.faction).is_empty() and not targetable.is_disguised()


static func _closing(controller: TargetingController) -> Variant:
	var readout: TargetReadout = controller.selected_readout()
	return readout.closing_mps if readout != null and readout.is_locked() else null


static func _lock(controller: TargetingController) -> String:
	var readout: TargetReadout = controller.selected_readout()
	if readout == null:
		return "none selected"
	if readout.lock[Stealth.Lock.NEEDED] == 0:
		return "not needed"
	return "locked" if readout.is_locked() else "no lock"


static func _lock_giver(controller: TargetingController) -> String:
	var readout: TargetReadout = controller.selected_readout()
	var text: String = HudLockNote.giver_text(readout.lock, controller.body_id()) if readout != null else ""
	return text if not text.is_empty() else "none"


static func _subsystem(controller: TargetingController) -> String:
	return controller.subsystem_key if not controller.subsystem_key.is_empty() else "whole"


static func _set_subsystem(controller: TargetingController, value: Variant) -> String:
	var wanted: String = String(value).strip_edges()
	if wanted == "next":
		controller.cycle_subsystem()
		return "" if controller.selected_capital() != null else "the target is not an identified capital"
	if wanted == "whole" or wanted == "none":
		controller.select_subsystem("")
		return ""
	return "" if controller.select_subsystem(wanted) else "no subsystem '%s' on the selected capital (targeting.subsystems lists them)" % wanted


static func _subsystems(controller: TargetingController) -> PackedStringArray:
	var out := PackedStringArray()
	for entry: Dictionary in controller.subsystem_entries():
		var part: String = str(entry["part"])
		out.append("%s %d/%d %s %s" % [entry["key"], int(entry["live"]), int(entry["total"]), part if not part.is_empty() else "none",
				CapitalSubsystems.state_text(entry)])
	return out


static func _candidates(controller: TargetingController) -> PackedStringArray:
	var out := PackedStringArray()
	var infos: Array[TargetInfo] = controller.candidates()  # empty without a body
	for info: TargetInfo in infos:
		out.append("%s %.0f m" % [info.display_name, TargetingSystem.range_between(controller.ship_position(), info.position)])
	return out
