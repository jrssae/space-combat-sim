class_name ConsoleProviders
extends RefCounted
## The console's own state providers' keys: `settings` (every SettingsSchema key) and `input` (the pads, the keyboard mask and
## the last command's fields). Static; the input source and adapter come in as Callables, so the console keeps them weakly.

const SettingsScript := preload("res://src/autoload/settings.gd")
## `InputSource.Device`'s names, in its order.
const DEVICES: Array[StringName] = [&"pad", &"keys"]


## The `settings` provider: every SettingsSchema key, typed and ranged, writable and resettable, `*` when unsaved.
static func settings_vars(source: SettingsScript) -> ConsoleVars:
	var schema: SettingsSchema = source.schema
	var entries: Dictionary = {}
	for key: StringName in schema.keys():
		var entry: Dictionary = schema.get_entry(key)
		var spec: Dictionary = {
			"get": func() -> Variant: return source.get_value(key),
			"set": func(value: Variant) -> String: return "" if source.set_value(key, value) == OK else source.get_last_error(),
			"reset": func() -> String: return "" if source.reset(key) == OK else source.get_last_error(),
			"modified": func() -> bool: return source.is_unsaved(key),
			"doc": entry.get("doc", ""),
		}
		match schema.get_type(key):
			TYPE_BOOL:
				spec["type"] = TYPE_BOOL
			TYPE_FLOAT, TYPE_INT:
				spec["type"] = schema.get_type(key)
				spec["min"] = entry["min"]
				spec["max"] = entry["max"]
			SettingsSchema.TYPE_ENUM:
				spec["type"] = TYPE_STRING_NAME
				spec["choices"] = entry["choices"]
			TYPE_STRING:
				spec["type"] = TYPE_STRING
		entries[key] = spec
	return ConsoleVars.new(entries)


## The `input` provider; `source_of` and `adapter_of` return the console's current input source and adapter (or null).
static func input_vars(with_adapter: bool, source_of: Callable, adapter_of: Callable) -> ConsoleVars:
	var entries: Dictionary = {
		&"pads": {"get": func() -> Array: return _read_pads(source_of),
				"doc": "Connected pads: name, GUID, trigger rest, raw axes 0-5"},
		&"keyboard_masked": {"get": func() -> bool: return _read_keyboard_masked(source_of),
				"doc": "Key and mouse bindings are ignored (the console is open)"},
		&"device": {"get": func() -> StringName: return _read_device(source_of), "set": func(value: StringName) -> void: _write_device(source_of, value),
				"type": TYPE_STRING_NAME, "choices": DEVICES, "doc": "What the pilot used last: prompts name their controls for it"},
	}
	if with_adapter:
		for group: String in ["flight", "combat", "ui"]:
			for field: String in _command_fields(group):
				entries[StringName(field)] = {"get": func() -> Variant: return _last_command_field(adapter_of, group, field),
						"doc": "Last %s command: %s" % [group, field]}
	return ConsoleVars.new(entries)


static func _read_pads(source_of: Callable) -> Array:
	var source: InputSource = source_of.call()
	return source.pad_info() if source != null else []


static func _read_device(source_of: Callable) -> StringName:
	var source: InputSource = source_of.call()
	return DEVICES[source.device] if source != null else &""


static func _write_device(source_of: Callable, value: StringName) -> void:
	var source: InputSource = source_of.call()
	if source != null:
		source.device = DEVICES.find(value) as InputSource.Device


static func _read_keyboard_masked(source_of: Callable) -> bool:
	var source: InputSource = source_of.call()
	return source != null and not source.keyboard_mouse_enabled


static func _command_fields(group: String) -> PackedStringArray:
	var sample := PilotCommand.new()
	var fields: Dictionary = {}
	match group:
		"flight":
			fields = sample.flight.to_dict()
		"combat":
			fields = sample.combat.to_dict()
		"ui":
			fields = sample.ui.to_dict()
	var out := PackedStringArray()
	for field: Variant in fields.keys():
		out.append(String(field))
	return out


static func _last_command_field(adapter_of: Callable, group: String, field: String) -> Variant:
	var adapter: InputAdapter = adapter_of.call()
	if adapter == null or adapter.last == null:
		return null
	match group:
		"flight":
			return adapter.last.flight.to_dict().get(field)
		"combat":
			return adapter.last.combat.to_dict().get(field)
		"ui":
			return adapter.last.ui.to_dict().get(field)
	return null
