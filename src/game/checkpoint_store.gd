class_name CheckpointStore
extends RefCounted
## Every checkpoint reached in each mission, on disk beside the career, so a mission can be continued from any of them after the game
## was closed: `{mission id: [{version, request, checkpoint}, ...]}` in the order of the mission's steps, one for a step: the request
## that started the run and `MissionApi`'s checkpoint. A file from before that holds one entry a mission, not in a list. One that does
## not fit the game (its mission was changed since, or the entry is damaged) is dropped as the file is read: it could only be
## put back in part.

const DEFAULT_PATH: String = "user://checkpoints.json"
## The form of what `MissionCheckpoint` keeps: raise it when that changes, so no older save is read as the new form.
const FORMAT: int = 2


## The entry to save for a run that `request` started, at `checkpoint`.
static func entry(request: Dictionary, checkpoint: Dictionary) -> Dictionary:
	return {"version": version_of(StringName(str(request.get("scenario_id", "")))), "request": request.duplicate(true),
			"checkpoint": checkpoint.duplicate(true)}


## `kept`, the entries of a mission, with `next` among them: in place of the one of the same step, and in the order of the steps.
static func with_entry(kept: Array, next: Dictionary) -> Array:
	var script: MissionScript = _script_of(str((next["request"] as Dictionary).get("scenario_id", "")))
	var steps: Array[StringName] = script.steps() if script != null else ([] as Array[StringName])
	var out: Array = kept.filter(func(entry: Dictionary) -> bool: return step_of(entry) != step_of(next))
	var at: int = 0
	while at < out.size() and steps.find(step_of(out[at])) <= steps.find(step_of(next)):
		at += 1
	out.insert(at, next)
	return out


## The step the checkpoint of `entry` begins at.
static func step_of(entry: Dictionary) -> StringName:
	return StringName(str((entry["checkpoint"] as Dictionary).get("step", "")))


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
		var found: Variant = (saved as Dictionary)[id]
		for kept: Variant in (found if found is Array else [found]):
			var problem: String = _problem(id, kept as Dictionary) if kept is Dictionary else "not a checkpoint"
			if problem.is_empty():
				out[id] = with_entry(out.get(id, []), kept)
			else:
				print("[checkpoints] one of '%s' dropped: %s" % [id, problem])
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
