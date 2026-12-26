class_name RecordedOmega
extends ShipSpec
## The Omega the beam and blast landing recordings were made with (`omega_recorded_hardpoints.json`): its fore beams swinging over
## the forward half, two interceptors on the bow pods and no gun there, and the center of mass of that build. The recordings hold
## how hits land, so they keep their ship when the Omega's own mounts or its handling (`HANDLING`) change, and its sections' points
## when theirs do (`plain_sections`). Everything else is the built Omega's.

const SPEC: String = "res://assets/ships/ea_omega.tres"
const RECORDED: String = "res://tests/fixtures/omega_recorded_hardpoints.json"
const WRITTEN: String = "user://recorded_omega_hardpoints.json"

## How the recorded Omega turned and sped up.
const HANDLING: Dictionary[StringName, Variant] = {
	&"pod_main_thrust": 1.155e+09, &"pod_retro_thrust": 5.775e+08, &"rcs_force_max": Vector3(1.785e+09, 1.785e+09, 0.0),
	&"rcs_torque_max": Vector3(1.918e+14, 1.28e+14, 4.626e+13), &"rate_max": Vector3(30.6, 30.6, 30.6),
}

static var _toughness: Variant = null


## Every section holds its plain hull share, as in the recordings, until `restore_sections` gives the game's toughness back.
static func plain_sections() -> void:
	var rules: Dictionary = CapitalData.table("section_damage")
	_toughness = rules.get("section_toughness")
	rules.erase("section_toughness")


static func restore_sections() -> void:
	if _toughness != null:
		CapitalData.table("section_damage")["section_toughness"] = _toughness
		_toughness = null


## The spec to pass to `CapitalShip.create`.
static func spec() -> ShipSpec:
	var built: ShipSpec = load(SPEC) as ShipSpec
	var out := RecordedOmega.new()
	for property: Dictionary in built.get_property_list():
		if int(property["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE != 0:
			out.set(property["name"], built.get(property["name"]))
	for property: StringName in HANDLING:
		out.set(property, HANDLING[property])
	var hardpoints: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(built.hardpoints_path()))
	hardpoints.merge(JSON.parse_string(FileAccess.get_file_as_string(RECORDED)), true)
	var text: String = JSON.stringify(hardpoints, "", true, true)
	if FileAccess.get_file_as_string(WRITTEN) != text:  # test processes side by side share it
		var file: FileAccess = FileAccess.open(WRITTEN, FileAccess.WRITE)
		file.store_string(text)
		file.close()
	return out


func hardpoints_path() -> String:
	return WRITTEN
