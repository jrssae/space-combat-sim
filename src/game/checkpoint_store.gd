class_name CheckpointStore
extends RefCounted
## The latest checkpoint of each mission, on disk beside the career, so a mission can be continued after the game was closed:
## `{mission id: {version, request, checkpoint}}`, the request that started the run and `MissionApi`'s checkpoint. One that does
## not fit the game (its mission was changed since, or the entry is damaged) is dropped as the file is read: it could only be
## put back in part.

const DEFAULT_PATH: String = "user://checkpoints.json"
## The form of what `MissionCheckpoint` keeps: raise it when that changes, so no older save is read as the new form.
const FORMAT: int = 2


## The entry to save for a run that `request` started, at `checkpoint`.
static func entry(request: Dictionary, checkpoint: Dictionary) -> Dictionary:
	return {"version": version_of(StringName(str(request.get("scenario_id", "")))), "request": request.duplicate(true),
			"checkpoint": checkpoint.duplicate(true)}


## What a checkpoint of mission `id` must have been saved under to fit: the form of the save, the mission's script and its scenario.
static func version_of(id: StringName) -> String:
	var scenario: String = GameFlow.scenario_path(id)
	var block: Variant = JsonFile.object_if_any(scenario).get("mission")
	var script: String = str((block as Dictionary).get("script", "")) if block is Dictionary else ""
	var code: String = FileAccess.get_md5(script)
	if code.is_empty():
		code = FileAccess.get_md5(script + "c")  # an exported game holds the script compiled
	return ("%d %s %s" % [FORMAT, code, FileAccess.get_md5(scenario)]).md5_text()


## The checkpoints saved in `path`; none when there is no such file or it cannot be read.
static func load_file(path: String = DEFAULT_PATH) -> Dictionary:
	var out: Dictionary = {}
	var saved: Variant = JsonFile.load_saved(path)
	if not (saved is Dictionary):
		return out
	for id: String in saved as Dictionary:
		var kept: Variant = (saved as Dictionary)[id]
		var problem: String = _problem(id, kept as Dictionary) if kept is Dictionary else "not a checkpoint"
		if problem.is_empty():
			out[id] = kept
		else:
			print("[checkpoints] '%s' dropped: %s" % [id, problem])
	return out


## Returns "" or why they could not be written.
static func save_file(checkpoints: Dictionary, path: String = DEFAULT_PATH) -> String:
	return JsonFile.save(checkpoints, path)


# Why the saved `kept` of mission `id` cannot be continued, or "". JSON knows no whole numbers, so the request's seed is made one.
static func _problem(id: String, kept: Dictionary) -> String:
	if not (kept.get("request") is Dictionary) or not (kept.get("checkpoint") is Dictionary):
		return "not a checkpoint"
	var request: Dictionary = kept["request"]
	if request.get("seed") is float:
		request["seed"] = int(request["seed"])
	var problem: String = GameFlow.validate_request(request)
	if not problem.is_empty():
		return problem
	if String(request["scenario_id"]) != id or not GameFlow.is_mission(request) or not FileAccess.file_exists(GameFlow.scenario_path(StringName(id))):
		return "no mission '%s'" % id
	if str(kept.get("version", "")) != version_of(StringName(id)):
		return "saved by another version of the mission"
	var checkpoint: Dictionary = kept["checkpoint"]
	var script := _script_of(id)
	if script == null or not script.steps().has(StringName(str(checkpoint.get("step", "")))):
		return "the mission has no such step"
	return MissionCheckpoint.problem(checkpoint)


static func _script_of(id: String) -> MissionScript:
	var block: Variant = JsonFile.object_if_any(GameFlow.scenario_path(StringName(id))).get("mission")
	var source := load(str((block as Dictionary).get("script", ""))) as GDScript if block is Dictionary else null
	return source.new() as MissionScript if source != null and source.can_instantiate() else null
