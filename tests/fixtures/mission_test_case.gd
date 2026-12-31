class_name MissionTestCase
extends TestSteps
## The base of a mission's test file: the real Main flying one mission as the flow starts it, with the game's flow and career
## put aside for each test, and the steps that drive and read the run. A new mission's test can be this short:
##
##     extends MissionTestCase
##
##     func test_it_plays_to_its_debrief() -> void:
##         await fly(&"my_mission", 1)
##         await goto(&"fight")
##         assert_true(journal_has("spawn RAIDER 1"))
##         await skip_to_end()
##         assert_ended(true)
##
## `dry_run` plays a mission's script without the game, every step skipped, in milliseconds. A mission id is a scenario in
## `data/scenarios/` or a template under `TEMPLATE_DIR`.

## The mission templates, each `<id>/<id>.json` beside its script, dialog and test: the suite plays them, Campaign never
## lists them.
const TEMPLATE_DIR: String = MissionLint.TEMPLATE_DIR
## Where the career goes while a test runs, so a mission won in a test never touches the player's own. One file per process:
## every Godot run of the project shares `user://`, and two runs at once must not delete each other's.
static var career_file: String = "user://test_mission_career_%d.json" % OS.get_process_id()
static var checkpoints_file: String = "user://test_mission_checkpoints_%d.json" % OS.get_process_id()
## The beat before the debrief, shortened so a test does not wait three seconds (a closing line still holds it).
const BEAT_S: float = 0.25
## How long a step may take to come up after `goto`, and the debrief after `skip_to_end`, in ticks.
const STEP_TICKS: int = 600
const DEBRIEF_TICKS: int = 1200

var main: Main
var holder: Node
var source: FakeInputSource
var _saved: Dictionary = {}
var _last_api: MissionApi = null
var _flown: String = ""
var _run: Dictionary = {}  # the mission id and seed of the latest `fly`


func before_each() -> void:
	get_tree().paused = false
	source = FakeInputSource.new()
	_saved = {"flow": Game.flow, "parent": Game.scene_parent, "main_path": Game.main_scene_path, "career": Game.career,
			"career_path": Game.career_path, "checkpoints": Game.checkpoints, "checkpoints_path": Game.checkpoints_path}
	Game.flow = GameFlow.new()
	Game.career = Career.new()
	Game.career_path = career_file
	Game.checkpoints = {}
	Game.checkpoints_path = checkpoints_file
	DirAccess.remove_absolute(career_file)
	DirAccess.remove_absolute(checkpoints_file)
	holder = Node.new()
	add_child_autofree(holder)
	Game.scene_parent = holder


func after_each() -> void:
	get_tree().paused = false
	DebugConsole.flags.invulnerable = false
	Game.flow = _saved["flow"]
	Game.scene_parent = _saved["parent"]
	Game.main_scene_path = _saved["main_path"]
	Game.career = _saved["career"]
	Game.career_path = _saved["career_path"]
	Game.checkpoints = _saved["checkpoints"]
	Game.checkpoints_path = _saved["checkpoints_path"]
	DirAccess.remove_absolute(career_file)
	DirAccess.remove_absolute(checkpoints_file)


# --- flying it -------------------------------------------------------------------------------------------------------------


## Starts mission `id` in the real Main on `seed_value`; `input` stands in for the pad (the shared `source` when null) and
## `checkpoint` is what a debrief's restart hands over.
func fly(id: StringName, seed_value: int, input: InputSource = null, checkpoint: Dictionary = {}) -> void:
	Game.flow.enter_directly(GameFlow.make_request(&"mission", id, false, seed_value))
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = input if input != null else source
	_flown = flown_path(id)
	_run = {"id": id, "seed": seed_value}
	main.scenario_path = _flown
	main.scenario_seed = seed_value
	main.mission_checkpoint = checkpoint
	_last_api = null
	holder.add_child(main)
	await _ticks(2)
	main.mission.debrief_delay_s = BEAT_S


## The checkpoint of the running mission as its file has it, as a restart after the game was closed reads it.
func checkpoint_on_disk(step: StringName = &"") -> Dictionary:
	var kept: Array = checkpoints_on_disk()
	for entry: Dictionary in kept:
		if CheckpointStore.step_of(entry) == step:
			return entry["checkpoint"]
	return kept.back()["checkpoint"] if step.is_empty() and not kept.is_empty() else {}


## Every entry the file has of the run's mission, in the order of its steps.
func checkpoints_on_disk() -> Array:
	return CheckpointStore.load_file(checkpoints_file).get(String(_run["id"]), [])


## Flies the same run again from `checkpoint`, in a new Main, up to its step.
func refly(checkpoint: Dictionary) -> void:
	main.free()
	main = null
	Game.flow = GameFlow.new()
	await fly(_run["id"], _run["seed"], null, checkpoint)
	if checkpoint.is_empty():
		return
	await wait_for("the checkpoint's step", func() -> bool: return str(api().step_name()) == str(checkpoint["step"]) \
			and not api().is_skipping(), 900)


## Where `body` is, in meters from the scenario's origin, as a checkpoint keeps it.
func place_of(body: Node3D) -> Vector3:
	return UniversePos.new(0.0, 0.0, 0.0, main.world.origin.system_id).offset_to(main.world.to_universe(body.global_position))


## `ship` is within `within_m` of the place `kept` (`[x, y, z, nose x, y, z]`) and points along its nose.
func assert_at_kept(ship: Node3D, kept: Array, within_m: float, what: String) -> void:
	assert_almost_eq(place_of(ship).distance_to(Vector3(kept[0], kept[1], kept[2])), 0.0, within_m, "%s: the place" % what)
	assert_gt((-ship.global_basis.z).dot(Vector3(kept[3], kept[4], kept[5])), 0.99, "%s: the nose" % what)


## The running mission's API; once Main has handed over to the debrief, the one it ended with.
func api() -> MissionApi:
	if is_instance_valid(main) and main.mission != null:
		_last_api = main.mission.api
	return _last_api


## One console line, its result.
func run(line: String) -> ConsoleResult:
	return DebugConsole.registry.execute(line)[0]


## Waits for a state of the run (lines and shots hold on sim time), failing clearly if it never comes.
func wait_for(what: String, reached: Callable, max_ticks: int = 1500) -> void:
	var waited: int = 0
	while not bool(reached.call()) and waited < max_ticks:
		await _ticks(1)
		waited += 1
	assert_true(bool(reached.call()), "waited %d ticks for: %s" % [waited, what])


## Skips every step before `step` and waits until it runs.
func goto(step: StringName, max_ticks: int = STEP_TICKS) -> void:
	assert_true(run("mission goto %s" % step).ok, "mission goto %s" % step)
	await wait_for("step %s" % step, func() -> bool: return api().step_name() == step and not api().is_skipping(), max_ticks)


## Skips the whole mission, its last step too, and waits for the debrief screen.
func skip_to_end() -> void:
	await goto(_script_of(ScenarioLoader.load(_flown)).steps().back())
	assert_true(run("mission skip").ok, "mission skip")
	await wait_for("the debrief screen", func() -> bool: return debrief() != null, DEBRIEF_TICKS)


## Whether the mission's journal has an entry starting with `entry`.
func journal_has(entry: String) -> bool:
	for line: String in api().journal:
		if line.begins_with(entry):
			return true
	return false


## The mission has ended as `success` says; with `reason`, for that reason.
func assert_ended(success: bool, reason: String = "") -> void:
	assert_true(api().has_ended(), "the mission has ended")
	assert_eq(bool(api().result.get("success", false)), success, str(api().result))
	if not reason.is_empty():
		assert_eq(String(api().result.get("reason", "")), reason)


## The debrief screen, once the mission has handed over to it.
func debrief() -> DebriefScreen:
	return holder.get_child(0) as DebriefScreen if holder.get_child_count() == 1 else null


# --- without the game --------------------------------------------------------------------------------------------------------


## The scenario file of mission `id`: the game's, else a template's (as `scripts/mission_check.sh <id>` picks; the lint refuses
## a template sharing a shipped id).
static func scenario_path(id: StringName) -> String:
	var shipped: String = GameFlow.scenario_path(id)
	return shipped if FileAccess.file_exists(shipped) else TEMPLATE_DIR.path_join(String(id)).path_join("%s.json" % id)


## The scenario this test flies for mission `id`: a template's own test (in the template's folder) flies its template by path,
## so a shipped mission under the same id is never tested in its place; any other test flies `scenario_path(id)`.
func flown_path(id: StringName) -> String:
	var template: String = TEMPLATE_DIR.path_join(String(id)).path_join("%s.json" % id)
	var own: String = (get_script() as Script).resource_path
	return template if own.get_base_dir() == template.get_base_dir() else scenario_path(id)


## The templates' mission ids, sorted.
static func template_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	var dirs: PackedStringArray = DirAccess.get_directories_at(TEMPLATE_DIR)
	dirs.sort()
	for dir: String in dirs:
		if FileAccess.file_exists(TEMPLATE_DIR.path_join(dir).path_join("%s.json" % dir)):
			out.append(StringName(dir))
	return out


## Plays mission `id`'s script on a `MissionWorld` snapshot alone, as the runner sets it up but with no stage: every step is
## skipped, the last too, and the result comes back on the returned API.
func dry_run(id: StringName, seed_value: int = 1) -> MissionApi:
	var scenario: Dictionary = ScenarioLoader.load(scenario_path(id))
	assert_true(bool(scenario.get("ok", false)), "%s loads: %s" % [id, scenario.get("error", "")])
	ScenarioLoader.resolve_random_civilian(scenario, seed_value)
	var block: Dictionary = scenario.get("mission", {})
	var world := MissionWorld.new()
	world.system_id = scenario.get("system_id", &"local")
	var book := ObjectiveBook.new()
	assert_eq(book.declare(block.get("objectives", []), world.system_id), "", "%s: objectives" % id)
	var m := MissionApi.new(world, book)
	m.scenario_id = id
	m.title = String(block.get("title", ""))
	m.placeholders = scenario.get("placeholders", {})
	m.closing_lines = block.get("closing_lines", {})
	assert_eq(m.load_cinematics(scenario.get("cinematics", {})), "", "%s: cinematics" % id)
	var dialog_path: String = String(block.get("dialog", ""))
	if not dialog_path.is_empty():
		var made: Dictionary = DialogBook.load_file(dialog_path)
		assert_true(bool(made["ok"]), "%s: dialog %s" % [id, made.get("error", "")])
		m.dialog_book = made["book"]
		m.dialog_book.fill(m.placeholders)
		m.dialog_book.fill(MissionRunner._callsigns(m.dialog_book))
	m.check_book = ControlCheckBook.load_file()["book"]
	var script: MissionScript = _script_of(scenario)
	assert_eq(m.begin(script), "", "%s begins" % id)
	assert_eq(m.goto(script.steps().back()), "", "%s: goto the last step" % id)
	if not m.has_ended():
		assert_eq(m.skip(), "", "%s: skip the last step" % id)
	var ticks: int = 0
	while not m.has_ended() and ticks < STEP_TICKS:
		m.tick(1.0 / Engine.physics_ticks_per_second, {})
		ticks += 1
	return m


static func _script_of(scenario: Dictionary) -> MissionScript:
	var path: String = String((scenario.get("mission", {}) as Dictionary).get("script", ""))
	return (load(path) as GDScript).new() as MissionScript
