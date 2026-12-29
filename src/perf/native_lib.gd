class_name NativeLib
extends RefCounted
## The only way GDScript reaches the native library (M4-T05a, architecture §17.5). Callers never name a native class in
## code, so a missing or stale library never breaks parsing. The library is required (M4-T37): `Main` refuses to start
## when `refusal` names a missing class or a library built from other sources than the checkout's.

## Every class the game needs from the native library (M4-T37: the library is required, Q57 and Q67).
const REQUIRED: Array[StringName] = [&"ScsSimCore", &"ScsBrains", &"ScsFlightStep", &"ScsCannons", &"ScsBoltSync",
		&"ScsContactField", &"ScsPilotKernels", &"ScsHitSweep", &"ScsRamPhase", &"ScsRamTracker", &"ScsWeaponMaths", &"ScsNativeProbe",
		&"ScsEphemeris", &"ScsStaticRows", &"ScsDamageStore", &"ScsBlastBatch", &"ScsProcessExit", &"ScsVortexWalls"]
## The user argument that adds a class to the required list: the refusal's test seam (`test_native_required`).
const REQUIRE_ARG: String = "--native-require="
## The class that knows the sources the library was built from.
const PROBE: StringName = &"ScsNativeProbe"
## The library's sources, which a source checkout has and an exported game does not.
const SOURCES: String = "res://native"
## The user argument that names another folder of sources to compare with: the out-of-date refusal's test seam.
const SOURCES_ARG: String = "--native-sources="

# What `out_of_date` said for this process; the library cannot change while it runs.
static var _checked: bool = false
static var _out_of_date: String = ""

## The classes of `classes` this process lacks; by default the required ones plus any named by `--native-require=`.
static func missing(classes: Array[StringName] = []) -> PackedStringArray:
	var wanted: Array[StringName] = classes
	if wanted.is_empty():
		wanted = REQUIRED.duplicate()
		for arg: String in OS.get_cmdline_user_args():
			if arg.begins_with(REQUIRE_ARG):
				wanted.append(StringName(arg.trim_prefix(REQUIRE_ARG)))
	var out := PackedStringArray()
	for native_class: StringName in wanted:
		if not has_class(native_class):
			out.append(String(native_class))
	return out


## The native library's file name in bin/ on this OS (cargo names a Windows DLL without the `lib` prefix; macOS uses `.dylib`).
static func library_file() -> String:
	if OS.get_name() == "macOS":
		return "libscs_native.dylib"
	return "scs_native.dll" if OS.get_name() == "Windows" else "libscs_native.so"


## Why the game cannot start (what is wrong with the library and how to build it), or "" when nothing is.
static func refusal(classes: Array[StringName] = []) -> String:
	var lacking: PackedStringArray = missing(classes)
	if lacking.is_empty():
		if not _checked:
			_checked = true
			_out_of_date = out_of_date(_sources())
		return _out_of_date
	return ("The native library bin/%s is missing or out of date (it lacks %s). The game needs it: build it "
			+ "with scripts/build_native.sh (it needs Rust's cargo; install it with rustup, https://rustup.rs), run "
			+ "godot --headless --path . --import once so Godot registers it, then start again.") % [library_file(), ", ".join(lacking)]


## Why the library does not fit the sources in the folder `sources`, or "" when it was built from them or there are none.
## A library from before it knew its sources counts as out of date.
static func out_of_date(sources: String) -> String:
	if sources.is_empty() or not DirAccess.dir_exists_absolute(sources.path_join("src")):
		return ""
	if ClassDB.class_has_method(PROBE, &"source_hash"):
		var built_from: String = String(ClassDB.class_call_static(PROBE, &"source_hash"))
		if built_from == String(ClassDB.class_call_static(PROBE, &"hash_sources", sources)):
			return ""
	return ("The native library bin/%s is out of date: it was not built from the sources in native/, so parts of the game would "
			+ "not work. Run scripts/build_native.sh, then start again.") % library_file()


# The folder of sources to compare the library with, or "" in an exported game: it has none, and must not take those of a
# checkout it happens to be started in.
static func _sources() -> String:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with(SOURCES_ARG):
			return arg.trim_prefix(SOURCES_ARG)
	return ProjectSettings.globalize_path(SOURCES) if OS.has_feature("editor") else ""


## Whether `native_class` is registered in this process.
static func has_class(native_class: StringName) -> bool:
	return ClassDB.class_exists(native_class) and ClassDB.can_instantiate(native_class)


## A new `native_class`, or null when the library does not provide it.
static func instantiate(native_class: StringName) -> Object:
	if not has_class(native_class):
		return null
	return ClassDB.instantiate(native_class)


## The library's version as `native_class` reports it, or "" when the library does not provide that class.
static func version(native_class: StringName) -> String:
	if not has_class(native_class) or not ClassDB.class_has_method(native_class, &"version"):
		return ""
	return String(ClassDB.class_call_static(native_class, &"version"))
