class_name ShaderLedger
extends RefCounted
## Remembers which parts of the game already had their shaders built on this computer, so a first launch can say what it is doing
## from its first second instead of after the wait is noticed. Only a hint for the message: the driver keeps the shaders, and the
## warm-up runs either way. Another engine, system version or graphics card builds everything again, so each needs a new entry. A
## new version of the game does not: the few shaders it changed are built without a message, or with one if they take long.

const MENU: StringName = &"menu"
const FLIGHT: StringName = &"flight"
## Followed by the id of a view behind the menu (`MenuViewPick`), or by `hall` for the bays, which share their shaders.
const MENU_VIEW: String = "menu_view_"
const DEFAULT_PATH: String = "user://shaders_built.cfg"
const _SECTION: String = "built_on"

static var path: String = DEFAULT_PATH


## Whether `part` is still to be built here for the first time.
static func is_first(part: StringName) -> bool:
	var file := ConfigFile.new()
	return file.load(path) != OK or str(file.get_value(_SECTION, part, "")) != this_computer()


static func mark_built(part: StringName) -> void:
	var file := ConfigFile.new()
	file.load(path)  # the other part's entry, when there is a file
	file.set_value(_SECTION, part, this_computer())
	var problem: Error = file.save(path)
	if problem != OK:
		push_warning("ShaderLedger: %s not saved: %s" % [path, error_string(problem)])


## What the built shaders depend on. The editor and the released game share `user://` but not the driver's shaders.
static func this_computer() -> String:
	return " | ".join(PackedStringArray(["game" if OS.has_feature("template") else "editor", str(Engine.get_version_info()["string"]),
			OS.get_version(), RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_api_version()]))
