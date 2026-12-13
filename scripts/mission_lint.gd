extends SceneTree
## Runs `MissionLint` over the missions given after `--` (an id of `data/scenarios/`, or a scenario's `res://` path) and prints
## every problem, one per line, then its notes (what it leaves to the dry run); exits 1 when there is any problem.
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
		var run: RefCounted = lint.call(&"of", id)
		var problems: PackedStringArray = run.get(&"problems")
		var notes: PackedStringArray = run.get(&"notes")
		for line: String in problems + notes:
			print(line)
		var verdict: String = "ok" if problems.is_empty() else "%d problem(s)" % problems.size()
		if not notes.is_empty():
			verdict += ", %d note(s) left to the dry run" % notes.size()
		print("mission_lint: %s: %s" % [id.get_file().get_basename(), verdict])
		if not problems.is_empty():
			failed += 1
	quit(1 if failed > 0 else 0)
