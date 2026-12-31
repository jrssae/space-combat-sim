class_name CareerStore
extends RefCounted
## Keeps the `Career` on disk beside the settings (M8 D79), so a rank survives a restart (`JsonFile.save`, which never leaves a
## save half written).

const DEFAULT_PATH: String = "user://career.json"
const TMP_SUFFIX: String = JsonFile.TMP_SUFFIX
## The mission whose win gives the first rank.
const RANK_MISSION: StringName = &"tutorial"


## The career saved at `path`; a fresh one when none reads.
static func load_file(path: String = DEFAULT_PATH) -> Career:
	var saved: Variant = JsonFile.load_saved(path)
	var career: Career = Career.from_dict(saved)
	if saved is Dictionary and not (saved as Dictionary).has("won") and career.rank != Career.UNASSIGNED:
		career.win(RANK_MISSION, _primaries(RANK_MISSION))  # saved before wins were kept: the rank tells of this one
	return career


## Returns "" or why it could not be written.
static func save_file(career: Career, path: String = DEFAULT_PATH) -> String:
	return JsonFile.save(career.to_dict(), path)


# The objectives a win of mission `id` cannot do without.
static func _primaries(id: StringName) -> PackedStringArray:
	var out := PackedStringArray()
	var block: Variant = JsonFile.object_if_any(GameFlow.scenario_path(id)).get("mission")
	for objective: Dictionary in (block as Dictionary).get("objectives", []) if block is Dictionary else []:
		if bool(objective.get("primary", true)):
			out.append(String(objective["id"]))
	return out
