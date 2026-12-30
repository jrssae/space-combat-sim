class_name CheckpointStore
extends RefCounted
## The latest checkpoint of each mission, on disk beside the career, so a mission can be continued after the game was closed:
## `{mission id: {request, checkpoint}}`, the request that started the run and `MissionApi`'s checkpoint. One that no longer
## fits the game (its mission or its step is gone) is dropped as the file is read.

const DEFAULT_PATH: String = "user://checkpoints.json"


## The checkpoints saved in `path`; none when there is no such file or it cannot be read.
static func load_file(path: String = DEFAULT_PATH) -> Dictionary:
	var out: Dictionary = {}
	var saved: Variant = JsonFile.load_saved(path)
	if not (saved is Dictionary):
		return out
	for id: String in saved as Dictionary:
		var entry: Variant = (saved as Dictionary)[id]
		if entry is Dictionary and _problem(id, entry as Dictionary).is_empty():
			out[id] = entry
	return out


## Returns "" or why they could not be written.
static func save_file(checkpoints: Dictionary, path: String = DEFAULT_PATH) -> String:
	return JsonFile.save(checkpoints, path)


# Why the saved `entry` of mission `id` cannot be continued, or "". JSON knows no whole numbers, so the request's seed is made one.
static func _problem(id: String, entry: Dictionary) -> String:
	if not (entry.get("request") is Dictionary) or not (entry.get("checkpoint") is Dictionary):
		return "not a checkpoint"
	var request: Dictionary = entry["request"]
	if request.get("seed") is float:
		request["seed"] = int(request["seed"])
	var problem: String = GameFlow.validate_request(request)
	if not problem.is_empty():
		return problem
	if String(request["scenario_id"]) != id or not GameFlow.is_mission(request) or not FileAccess.file_exists(GameFlow.scenario_path(StringName(id))):
		return "no mission '%s'" % id
	var block: Variant = JsonFile.object_if_any(GameFlow.scenario_path(StringName(id))).get("mission")
	var source := load(String((block as Dictionary).get("script", ""))) as GDScript if block is Dictionary else null
	var script := source.new() as MissionScript if source != null and source.can_instantiate() else null
	if script == null or not script.steps().has(StringName(str((entry["checkpoint"] as Dictionary).get("step", "")))):
		return "the mission has no such step"
	return ""
