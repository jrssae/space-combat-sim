extends SceneTree
## Runs `MissionLint` over the mission ids given after `--` and prints every problem, one per line; exits 1 when there is any.
## Run through `scripts/mission_check.sh`. The lint is loaded here, not named, so the game's scripts it reaches compile after
## the autoloads they use exist.

const LINT_PATH: String = "res://src/mission/mission_lint.gd"


func _initialize() -> void:
	var ids: PackedStringArray = OS.get_cmdline_user_args()
	if ids.is_empty():
		printerr("mission_lint: name the mission ids after --")
		quit(2)
		return
	var lint: GDScript = load(LINT_PATH) as GDScript
	var failed: int = 0
	for id: String in ids:
		var problems: PackedStringArray = lint.call(&"check_mission", StringName(id))
		for problem: String in problems:
			print(problem)
		print("mission_lint: %s: %s" % [id, "ok" if problems.is_empty() else "%d problem(s)" % problems.size()])
		if not problems.is_empty():
			failed += 1
	quit(1 if failed > 0 else 0)
