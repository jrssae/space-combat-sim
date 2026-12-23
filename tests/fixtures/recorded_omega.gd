class_name RecordedOmega
extends ShipSpec
## The Omega the beam and blast landing recordings were made with (`omega_recorded_hardpoints.json`): its fore beams swinging over
## the forward half, two interceptors on the bow pods and no gun there, and the center of mass of that build. The recordings hold
## how hits land, so they keep their ship when the Omega's own mounts change. Everything else is the built Omega's.

const SPEC: String = "res://assets/ships/ea_omega.tres"
const RECORDED: String = "res://tests/fixtures/omega_recorded_hardpoints.json"
const WRITTEN: String = "user://recorded_omega_hardpoints.json"


## The spec to pass to `CapitalShip.create`.
static func spec() -> ShipSpec:
	var built: ShipSpec = load(SPEC) as ShipSpec
	var out := RecordedOmega.new()
	for property: Dictionary in built.get_property_list():
		if int(property["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE != 0:
			out.set(property["name"], built.get(property["name"]))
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
