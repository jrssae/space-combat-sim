extends Node
## Game autoload (architecture §18, D50): takes the player from the front end through the loading screen into Main, and
## carries the request (what to play, encounters, seed) across those scene changes. The pure `GameFlow` says which move
## is allowed; this node only changes scenes and answers the console (`menu`, `play`, provider `game`). It never reads
## Input.
##
## Boot (`src/frontend/boot.tscn`, the project's main scene) calls `boot` once. A scripted run (headless, a console
## script, `--scenario=<id>`, `skip_front_end`) goes straight to Main exactly as before the front end existed, so tools,
## benchmarks and tests start as they always did.

const SettingsScript := preload("res://src/autoload/settings.gd")
const DebugConsoleScript := preload("res://src/autoload/debug_console.gd")

const FRONT_END_SCENE: String = "res://src/frontend/front_end.tscn"
const LOADING_SCENE: String = "res://src/frontend/loading_screen.tscn"
const MAIN_SCENE: String = "res://src/game/main.tscn"
const DEBRIEF_SCENE: String = "res://src/frontend/debrief_screen.tscn"
const SEED_MAX: int = 2147483647

var flow: GameFlow = GameFlow.new()

# Injection points, read when the node enters the tree. The defaults are what the autoload uses; tests point them
# at a scratch Settings, a registry of their own, a light stand-in for Main and a node to hold the scenes.
var settings: SettingsScript = null  ## null: /root/Settings
var registry: ConsoleRegistry = null  ## null: the registry of /root/DebugConsole
var main_scene_path: String = MAIN_SCENE
## Where scenes go. null: the tree's root, as its current scene.
var scene_parent: Node = null
## The pilot's standing (M8 D79), read from `career_path` at start and saved when a mission earns a rank.
var career: Career = Career.new()
var career_path: String = CareerStore.DEFAULT_PATH
## The checkpoints reached in each mission not won since (`CheckpointStore`): mission id -> its entries, in the order of its steps.
var checkpoints: Dictionary = {}
var checkpoints_path: String = CheckpointStore.DEFAULT_PATH
## The views behind the main menu: the first is drawn at launch, and they go on in turn from one visit to the menu to the next.
var menu_turns := MenuViewTurns.new(MenuViewPick.HALL_ALPHA)

# The menu's shaders are built once a run: coming back to it finds them ready.
var _menu_warmed: bool = false
# The career and the checkpoints as the last mission's end found them.
var _before_end: Dictionary = {}
# The page the next front end opens on, and its option in focus.
var _menu_page: StringName = &""
var _menu_focus: StringName = &""


func _ready() -> void:
	if settings == null:
		settings = get_node_or_null(^"/root/Settings") as SettingsScript
	if registry == null:
		var console: DebugConsoleScript = get_node_or_null(^"/root/DebugConsole") as DebugConsoleScript
		if console != null:
			registry = console.registry
	HudText.follow()
	career = CareerStore.load_file(career_path)
	checkpoints = CheckpointStore.load_file(checkpoints_path)
	_register_console()


func _exit_tree() -> void:
	if registry != null:
		registry.unregister_owner(self)


## Boot's one decision: the front end for a normal launch, straight to Main for every scripted run.
func boot(engine_args: PackedStringArray, user_args: PackedStringArray, headless: bool) -> void:
	AppIdentity.apply(get_window())
	var skip: bool = settings != null and bool(settings.get_value(&"skip_front_end"))
	var route: Dictionary = GameFlow.boot_route(engine_args, user_args, headless, skip)
	if not route["straight"]:
		menu_turns = MenuViewTurns.at_launch(user_args)
		show_front_end()
		return
	var wanted: String = route["scenario"]
	if not wanted.is_empty() and settings != null and settings.set_value(&"scenario", StringName(wanted)) != OK:
		push_error("Game: --scenario=%s: %s" % [wanted, settings.get_last_error()])
	var scenario_id := StringName(settings.get_value(&"scenario") if settings != null \
			else SettingsSchema.new().get_default(&"scenario"))
	if not flow.enter_directly(GameFlow.make_request(GameFlow.kind_for(scenario_id), scenario_id)):
		push_error("Game: %s" % flow.error)
		return
	# Main reads Settings.scenario itself, as it always has.
	_show_scene.call_deferred(main_scene_path)


## Back to the front end from anywhere: the `menu` command, the pause menu and the debrief. `page` opens one of its pages (a main
## menu choice's id) with `focus` the option in focus there.
func show_front_end(page: StringName = &"", focus: StringName = &"") -> void:
	_menu_page = page
	_menu_focus = focus
	flow.open_menu()
	_show_scene.call_deferred(FRONT_END_SCENE)


## Starts `request` through the loading screen, as the menu does, or from `checkpoint` when one is given. Returns why it was
## refused, or "" when it was not.
func play(request: Dictionary, checkpoint: Dictionary = {}) -> String:
	var problem: String = GameFlow.validate_request(request)
	if problem.is_empty() and not FileAccess.file_exists(GameFlow.scenario_path(request["scenario_id"])):
		problem = "no scenario '%s' in %s" % [request["scenario_id"], GameFlow.SCENARIO_DIR]
	if problem.is_empty() and not flow.start_loading(request, checkpoint):
		problem = flow.error
	if not problem.is_empty():
		return problem
	_before_end = {}
	_show_scene.call_deferred(LOADING_SCENE)
	return ""


## Plays the current run again (the pause menu's Restart), from its start or from `checkpoint`: the request that started it, else
## the scenario the setting names. Returns why it was refused, or "".
func restart(checkpoint: Dictionary = {}) -> String:
	if not flow.request.is_empty():
		return play(flow.request, checkpoint)
	var scenario_id := StringName(settings.get_value(&"scenario") if settings != null \
			else SettingsSchema.new().get_default(&"scenario"))
	return play(GameFlow.make_request(GameFlow.kind_for(scenario_id), scenario_id), checkpoint)


## Keeps `checkpoint` of the running mission `mission_id`, here and on disk, so the mission's page can continue from it. A run the
## flow did not start as that mission (a test's Main, the `scenario` command's reload) keeps none. Returns "" or why it is not saved.
func keep_checkpoint(mission_id: StringName, checkpoint: Dictionary) -> String:
	if flow.state != GameFlow.State.IN_SPACE or not GameFlow.is_mission(flow.request) or StringName(flow.request["scenario_id"]) != mission_id:
		return "no run of '%s' to continue" % mission_id
	var request: Dictionary = flow.request.duplicate(true)
	request.erase("checkpoint")
	checkpoints[String(mission_id)] = CheckpointStore.with_entry(checkpoints.get(String(mission_id), []), CheckpointStore.entry(request, checkpoint))
	return _save_checkpoints()


## Plays mission `mission_id` on from the checkpoint of `step`; the others it has stay on offer. Returns why it was refused, or "".
func continue_mission(mission_id: StringName, step: StringName) -> String:
	for saved: Dictionary in checkpoints.get(String(mission_id), []):
		if CheckpointStore.step_of(saved) == step:
			return play(saved["request"], saved["checkpoint"])
	return "no checkpoint '%s' of '%s'" % [step, mission_id]


func _save_checkpoints() -> String:
	var problem: String = CheckpointStore.save_file(checkpoints, checkpoints_path)
	if not problem.is_empty():
		push_warning("Game: checkpoints not saved: %s" % problem)
	return problem


## The loading screen has Main's scene: build it for the request and put it in place. Building it here, while the
## loading screen is still the last frame drawn, keeps the pool-filling hitch behind that screen.
func finish_loading(packed: PackedScene) -> void:
	if flow.state != GameFlow.State.LOADING:
		return  # the player left the loading screen meanwhile
	if packed == null:
		fail_loading("could not load %s" % main_scene_path)
		return
	var main: Node = packed.instantiate()
	if main == null:
		fail_loading("could not build %s" % main_scene_path)
		return
	# Set by name, so this autoload does not compile Main and everything it uses at start-up.
	main.set(&"scenario_path", GameFlow.scenario_path(flow.request["scenario_id"]))
	main.set(&"scenario_seed", int(flow.request["seed"]))
	main.set(&"encounters", bool(flow.request.get("encounters", false)))
	main.set(&"player_ship", StringName(flow.request.get("ship", &"")))
	main.set(&"fleet_choice", flow.request.get("fleets", {}))
	main.set(&"start_by_hull", StringName(str(flow.request.get("kind", ""))) == &"free_flight")
	main.set(&"mission_checkpoint", flow.request.get("checkpoint", {}))
	# Its shaders compile behind this screen (M9-T22).
	main.set(&"warm_up", _wants_warm_up())
	main.set(&"behind_screen", true)
	flow.finish_loading()
	_show.call_deferred(main)


## Loading went wrong: say so and go back to the front end.
func fail_loading(reason: String) -> void:
	push_error("Game: %s; back to the front end" % reason)
	show_front_end()


## A mission is over (M5-T05): its result, with the player's counters, is kept for the debrief. For a mission the flow
## started, the flow moves to `DEBRIEF` and this returns true: the caller (the mission runner) shows the debrief after its
## beat with `show_debrief`, and Main stays in space meanwhile. A run the flow did not start as a mission (a test's Main, the
## `scenario` command's reload, free flight) only keeps the result, and nothing is shown.
func end_mission(result: Dictionary) -> bool:
	if GameFlow.is_mission(flow.request) and flow.end_run(result):
		if result.has(GameFlow.STATION_LOST):
			_take_back_win()
			return true
		_before_end = {"career": career.to_dict(), "checkpoints": checkpoints.duplicate(true)}
		if bool(result.get("success", false)) and checkpoints.erase(String(flow.request["scenario_id"])):
			_save_checkpoints()  # won: nothing left to continue
		_keep_win(result)
		earn(StringName(str(result.get("rank", ""))), StringName(str((result.get("notes", {}) as Dictionary).get("course", ""))))
		return true
	flow.keep_result(result)
	return false


# The station went in the moments after the win: the mission counts as lost, and its checkpoints are there again.
func _take_back_win() -> void:
	if _before_end.is_empty():
		return
	career = Career.from_dict(_before_end["career"])
	checkpoints = _before_end["checkpoints"]
	_before_end = {}
	save_career()
	_save_checkpoints()


## Babylon 5 is destroyed and its last pictures have played: the run is over, and the screen that says so takes Main's place, after a
## mission (which `end_mission` ended) and after a free flight. Returns why not, or "".
func show_station_lost(result: Dictionary) -> String:
	if not GameFlow.is_mission(flow.request):
		if flow.request.is_empty() or not flow.end_run(result):
			return "no run to end"
	return show_debrief()


# A mission won joins the career with the objectives done in it; one the console skipped a part of does not.
func _keep_win(result: Dictionary) -> void:
	if not bool(result.get("success", false)) or bool(result.get("shortened", false)):
		return
	var done := PackedStringArray()
	for objective: Dictionary in result.get("objectives", []):
		if StringName(objective["state"]) == ObjectiveBook.DONE:
			done.append(String(objective["id"]))
	if career.win(StringName(flow.request["scenario_id"]), done):
		save_career()


## Replaces Main with the debrief screen. Returns why it was refused, or "": it needs the flow in `DEBRIEF` with a
## mission's result (a debrief with no mission must not happen).
func show_debrief() -> String:
	var problem: String = flow.debrief_problem()
	if problem.is_empty():
		_show_scene.call_deferred(DEBRIEF_SCENE)
	return problem


## A mission earned `rank` (and flew the buoy course to `course`): the career keeps the better of each and is saved.
func earn(rank: StringName, course: StringName = &"") -> void:
	var changed: bool = career.award(rank)
	var ratings: Array[StringName] = TutorialRules.RATINGS
	if ratings.has(course) and (career.course == &"" or ratings.find(course) < ratings.find(career.course)):
		career.course = course
		changed = true
	if changed:
		save_career()


func save_career() -> void:
	var problem: String = CareerStore.save_file(career, career_path)
	if not problem.is_empty():
		push_warning("Game: career not saved: %s" % problem)


## From the debrief, the same scenario and seed again through the loading screen: from the start, or from the lost mission's
## checkpoint. Returns why it was refused, or "".
func retry(from_checkpoint: bool = false) -> String:
	if not flow.retry(from_checkpoint):
		return flow.error
	_before_end = {}
	_show_scene.call_deferred(LOADING_SCENE)
	return ""


## Every scenario file `play` can start, by id.
func scenario_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	for file: String in DirAccess.get_files_at(GameFlow.SCENARIO_DIR):
		if file.get_extension() == "json":
			ids.append(file.get_basename())
	ids.sort()
	return ids


func _wants_warm_up() -> bool:
	return settings == null or bool(settings.get_value(&"shader_warmup"))


func _show_scene(path: String) -> void:
	var first_menu: bool = path == FRONT_END_SCENE and not _menu_warmed and _wants_warm_up()
	var plate := ShaderPlate.new()
	if first_menu and RenderStatus.renderer() != RenderStatus.RENDERER_HEADLESS and ShaderLedger.is_first(ShaderLedger.MENU):
		# The first launch: building the menu takes seconds too, so the window says what it waits for before that starts.
		plate.draw(get_window(), 0.0, ShaderPlate.STARTING)
		RenderingServer.force_draw(true, 0.0)
	var packed: PackedScene = load(path) as PackedScene
	var node: Node = packed.instantiate() if packed != null else null
	if node == null:
		plate.close()
		push_error("Game: could not build %s" % path)
		return
	if &"game" in node:
		node.set(&"game", self)
	if path == FRONT_END_SCENE:
		node.set(&"open_page", _menu_page)
		node.set(&"open_focus", _menu_focus)
	if &"menu_turns" in node:
		node.set(&"menu_turns", menu_turns)
	if first_menu:
		node.set(&"warm_up", true)
		node.set(&"plate", plate)
		_menu_warmed = true
	_show(node)


# Replaces the current scene with `next`. The tree's pause and the mouse capture belong to the scene being left.
func _show(next: Node) -> void:
	var tree: SceneTree = get_tree()
	var leaving: Array[Node] = []
	if scene_parent != null:
		leaving.assign(scene_parent.get_children())
	elif tree.current_scene != null:
		leaving.append(tree.current_scene)
	for node: Node in leaving:
		node.get_parent().remove_child(node)
		node.queue_free()
	tree.paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if scene_parent != null:
		scene_parent.add_child(next)
	else:
		tree.root.add_child(next)
		tree.current_scene = next


# --- Console -----------------------------------------------------------------------------------------------------


func _register_console() -> void:
	if registry == null:
		return
	registry.register_command(ConsoleCommand.new(&"menu", "Back to the front end", [] as Array[ConsoleArg]),
			_cmd_menu, self)
	registry.register_command(ConsoleCommand.new(&"play",
			"Play a scenario through the loading screen, as the menu does; the same seed plays the same run; free flight takes the hull to fly (play free_flight 0 narn_frazi)",
			[ConsoleArg.enum_required(&"scenario_id", scenario_ids), ConsoleArg.int_optional(&"seed", 0, 0, SEED_MAX),
			ConsoleArg.enum_optional(&"ship", func() -> Array[StringName]: return FreeFlightShips.types())]),
			_cmd_play, self)
	registry.register_command(ConsoleCommand.new(&"retry",
			"From the debrief, play the same mission again (same scenario and seed) through the loading screen; retry checkpoint restarts a lost mission from its checkpoint",
			[ConsoleArg.enum_optional(&"from", [&"start", &"checkpoint"] as Array[StringName], &"start")]), _cmd_retry, self)
	registry.register_command(ConsoleCommand.new(&"career",
			"The pilot's rank, saved beside the settings: career (shows it), career set <rank>, career reset",
			[ConsoleArg.enum_optional(&"action", [&"status", &"set", &"reset"] as Array[StringName], &"status"),
			ConsoleArg.enum_optional(&"rank", Career.RANKS)]), _cmd_career, self)
	registry.register_provider(&"career", ConsoleVars.new({
		&"rank": {"get": func() -> String: return String(career.rank), "doc": "unassigned, squadron_pilot or squadron_leader"},
		&"course": {"get": func() -> String: return String(career.course) if career.course != &"" else "none",
				"doc": "The best buoy-course rating flown: exemplary, par, below_par, buoy_struck, buoy_destroyed, or none"},
		&"won": {"get": func() -> Dictionary: return career.won,
				"doc": "The missions won, each with the objectives done in any run that won it"},
	}), self)
	registry.register_provider(&"debrief", _debrief_provider(), self)
	registry.register_provider(&"game", ConsoleVars.new({
		&"state": {"get": func() -> String: return GameFlow.state_name(flow.state),
				"doc": "front_end, loading, in_space or debrief"},
		&"request": {"get": func() -> String: return GameFlow.describe_request(flow.request),
				"doc": "What is being played: scenario (kind), encounters, seed; none before anything was asked for"},
		&"last_result": {"get": func() -> String: return GameFlow.describe_result(flow.last_result),
				"doc": "How the last run ended (success or failure and why); none until one ends"},
	}), self)


# The last mission's debrief, one value per key; "none" until a mission ends.
func _debrief_provider() -> ConsoleVars:
	var keys: Dictionary = {}
	var docs: Dictionary = {
		&"result": "success or failure", &"reason": "Why the mission ended that way",
		&"time": "Mission time (sim time), m:ss", &"kills": "Raiders the player destroyed", &"assists": "Raiders someone else destroyed after the player fired at them",
		&"wing_losses": "Wingmen lost", &"shots_fired": "Bolts the player's cannon fired", &"shots_hit": "Of them, the bolts that hit",
		&"accuracy": "Hits over shots, whole percent", &"objectives": "Each objective and its state",
		&"options": "The debrief's choices: mission_list, retry, front_end after a win, and checkpoint for a lost mission that left one",
		&"notes": "The lines the mission added to the debrief",
	}
	for key: StringName in docs:
		keys[key] = {"get": func() -> String: return _debrief_value(key), "doc": docs[key]}
	return ConsoleVars.new(keys)


func _debrief_value(key: StringName) -> String:
	var model: DebriefModel = DebriefModel.from_result(flow.last_result)
	return "none" if model == null else str(model.summary()[str(key)])


func _cmd_career(args: Dictionary) -> ConsoleResult:
	match StringName(args[&"action"]):
		&"set":
			if args[&"rank"] == null:
				return ConsoleResult.failure("career set <%s>" % "|".join(PackedStringArray(Career.RANKS)))
			career.set_rank(StringName(args[&"rank"]))
			save_career()
		&"reset":
			career = Career.new()
			save_career()
	return ConsoleResult.line("career: %s" % career.describe())


func _cmd_retry(args: Dictionary) -> ConsoleResult:
	var problem: String = retry(StringName(args[&"from"]) == &"checkpoint")
	if not problem.is_empty():
		return ConsoleResult.failure(problem)
	return ConsoleResult.line("loading %s" % GameFlow.describe_request(flow.request))


func _cmd_menu(_args: Dictionary) -> String:
	show_front_end()
	return "front end"


func _cmd_play(args: Dictionary) -> ConsoleResult:
	var scenario_id := StringName(args[&"scenario_id"])
	var ship: StringName = StringName(args[&"ship"]) if args[&"ship"] != null else &""
	var problem: String = play(GameFlow.make_request(GameFlow.kind_for(scenario_id), scenario_id, false,
			int(args[&"seed"]), ship))
	if not problem.is_empty():
		return ConsoleResult.failure(problem)
	return ConsoleResult.line("loading %s" % GameFlow.describe_request(flow.request))
