class_name FrontEnd
extends Control
## The front end (architecture §18, D57): one of the main menu's views (`MenuViews`, §20.8: the Cobra hall or the station flyby;
## the sky with a slow camera drift when the station is not generated) behind a `MenuFrame` whose root page is the main
## menu (M5-T45: Campaign, Load game (greyed out until saves exist), Free flight, Test scenarios, Settings, Quit). Campaign (the
## missions), Test scenarios (every other scenario but free flight) and Free flight start a run through `Game.play` (the loading
## screen); Settings opens the shared pages in the frame; Quit leaves. Everything is reachable and usable with the pad alone.
##
## Console: `freeflight` and `fleetsandbox` (the Free flight and Fleet sandbox pages, for captures and tests).

const GameScript := preload("res://src/autoload/game.gd")
const JoypadsScript := preload("res://src/autoload/joypads.gd")
const FREE_FLIGHT_STEPS: Array[StringName] = [&"open", &"list", &"next", &"start"]
const FLEET_SANDBOX_STEPS: Array[StringName] = [&"open", &"own", &"enemy", &"range", &"arrive", &"mines", &"ship", &"start"]

## The sky's drift (without a view): the camera sways about the view that has the nebula in it, never turning to the empty side.
const DRIFT_YAW_DEG: float = 30.0
const DRIFT_YAW_RATE: float = 0.035  # rad/s: one sway in about three minutes
const DRIFT_PITCH_DEG: float = 6.0
const DRIFT_PITCH_RATE: float = 0.021

## The "no gamepad" notice stands along the window's bottom under the main menu's list, this far from the sides and the bottom. The
## pages over the main menu need that room for their own text, so it does not show with them.
const NOTICE_SIDE: float = 66.0
const NOTICE_BOTTOM: float = 40.0

const MAIN_ENTRIES: Array[Dictionary] = [
	{"id": &"new_game", "text": NewGameSelect.TITLE},
	{"id": &"load_game", "text": "Load game", "enabled": false},  # until saves exist (M5-T45)
	{"id": &"free_flight", "text": "Free flight"},
	{"id": &"test_scenarios", "text": "Test scenarios"},
	{"id": &"settings", "text": "Settings"},
	{"id": &"quit", "text": "Quit"},
]

var game: GameScript = null  ## null: /root/Game
var joypads: JoypadsScript = null  ## null: /root/Joypads
## A Callable returning the missions to list (`MissionCatalog.entries`). Unset: the scenarios in `data/scenarios/`.
var mission_entries: Callable = Callable()
## A Callable returning the test scenarios to list (`MissionCatalog.test_scenarios`). Unset: the scenarios in `data/scenarios/`.
var test_scenario_entries: Callable = Callable()
## Called by Quit. Unset: quits the game.
var quit_game: Callable = Callable()
## Whether the menu's shaders are built before it shows, and the plate already up for it: set by `Game` the first time.
var warm_up: bool = false
var plate: ShaderPlate = null
## A main menu choice to open at once, and its option in focus: the debrief's way to the mission just played.
var open_page: StringName = &""
var open_focus: StringName = &""
## Which view stands behind the menu and which come next: `Game`'s, which outlives this menu.
var menu_turns := MenuViewTurns.new(MenuViewPick.HALL_ALPHA)

var _built: bool = false
var _elapsed_s: float = 0.0
var _joypad_notice: Label = null
var _notice_strip: VBoxContainer = null

@onready var _frame: MenuFrame = %Frame
@onready var _camera: Camera3D = %Camera
## What the camera takes in of the drifting sky; a view behind the menu has its own.
@onready var _sky_fov_deg: float = _camera.fov
@onready var _audio: AudioDirector = %Audio
@onready var _backdrop: MenuViews = %Backdrop
## Black between the picture and the menu, for the fades from one view to the next.
@onready var _dark: ColorRect = %Dark


func _ready() -> void:
	if game == null:
		game = get_node_or_null(^"/root/Game") as GameScript
	_frame.audio = _audio
	_frame.set_root(_main_menu())
	if not open_page.is_empty():
		_on_main_chosen(open_page)
		var page := _frame.current_page() as ChoiceListScreen
		if page != null and not open_focus.is_empty():
			page.focus_option(open_focus)
	if game == null:
		push_error("FrontEnd: no Game autoload; nothing can be started")
		_frame.show_message("The game cannot start a flight.")
	_add_joypad_notice()
	DebugConsole.registry.register_command(ConsoleCommand.new(&"freeflight",
			"The Free flight page: open it, open its ship list (`list`), choose the next ship (`next`) or press Start",
			[ConsoleArg.enum_optional(&"step", FREE_FLIGHT_STEPS, &"open")]), _cmd_free_flight, self)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"fleetsandbox",
			"The Fleet sandbox page: open it, set a row (own, enemy, range in km, arrive, mines on or off, ship) or press Start",
			[ConsoleArg.enum_optional(&"step", FLEET_SANDBOX_STEPS, &"open"), ConsoleArg.string_optional(&"value", "")]),
			_cmd_fleet_sandbox, self)
	var space := $Sky/SpaceEnvironment as SpaceEnvironment
	_backdrop.environment = space
	_backdrop.cut.connect(space.post_effects.note_cut)
	if _backdrop.open(menu_turns):
		_backdrop.drive(_camera, 0.0)
	else:
		_camera.basis = drift_basis(0.0)
	_finish_build.call_deferred()  # after what the children deferred


# The shaders, when asked for, with everything the menu shows built.
func _finish_build() -> void:
	if warm_up:
		var warmup := ShaderWarmup.new()
		warmup.name = "ShaderWarmup"
		if plate != null:
			warmup.plate = plate
		add_child(warmup)
		_warm_up_views(warmup)
	_built = true


# Builds the shaders of the menu with the view it shows and then, the first time on this computer, with each view that will follow,
# so that no change of view has to wait for them. The four bays are drawn with the same shaders, so one stands for them all.
func _warm_up_views(warmup: ShaderWarmup) -> void:
	var shown: StringName = _backdrop.id()
	var later: Array[StringName] = []
	if _backdrop.is_loaded() and not menu_turns.kept:
		later = views_to_warm(shown)
	var runs: float = 1.0 + later.size()
	warmup.bar = Vector2(0.0, 1.0 / runs)
	if warmup.run(self, ShaderLedger.MENU) != "done" or not _backdrop.is_loaded():
		return
	ShaderLedger.mark_built(_ledger_part(shown))
	for k: int in later.size():
		warmup.bar = Vector2(k + 1.0, k + 2.0) / runs
		if _backdrop.show_view(later[k]):
			_backdrop.drive(_camera, 0.0)
		if warmup.run(self, _ledger_part(later[k])) != "done":
			return  # the player quit
	if not later.is_empty() and _backdrop.show_view(shown):
		_backdrop.drive(_camera, 0.0)


## One view for each kind of picture that has not been built on this computer, but for the kind of `shown`.
static func views_to_warm(shown: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	var parts: Array[StringName] = [_ledger_part(shown)]
	for id: StringName in MenuViewPick.IDS:
		var part: StringName = _ledger_part(id)
		if not parts.has(part) and ShaderLedger.is_first(part):
			out.append(id)
		parts.append(part)
	return out


static func _ledger_part(view_id: StringName) -> StringName:
	return StringName(ShaderLedger.MENU_VIEW + (MenuViewPick.HALL if MenuViewPick.is_bay(view_id) else view_id))


## The menu is built: the next frame shows it (`LoadWatch`).
func loading_done() -> bool:
	return _built


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


func _process(delta: float) -> void:
	_elapsed_s += delta
	if _notice_strip != null:
		_notice_strip.visible = _frame.depth() <= 1
	if _backdrop.is_running():
		_backdrop.drive(_camera, delta)
	else:
		_camera.transform = Transform3D(drift_basis(_elapsed_s), Vector3.ZERO)
		_camera.fov = _sky_fov_deg
	_dark.color.a = _backdrop.darkness()
	_dark.visible = _dark.color.a > 0.0


## The views behind the menu.
func backdrop() -> MenuViews:
	return _backdrop


## The camera's orientation `elapsed_s` into the drift. Pure, so the sway is tested without a sky.
static func drift_basis(elapsed_s: float) -> Basis:
	var yaw: float = deg_to_rad(DRIFT_YAW_DEG) * sin(elapsed_s * DRIFT_YAW_RATE)
	var pitch: float = deg_to_rad(DRIFT_PITCH_DEG) * sin(elapsed_s * DRIFT_PITCH_RATE)
	return Basis.from_euler(Vector3(pitch, yaw, 0.0))


func frame() -> MenuFrame:
	return _frame


## The line that says no gamepad is connected (M8-T22), "" while one is.
func joypad_notice() -> String:
	return _joypad_notice.text if _joypad_notice != null and (_joypad_notice.get_parent() as Control).visible else ""


# A player whose pad is off or asleep sees why the menu ignores it, and that the keyboard still works (D88).
func _add_joypad_notice() -> void:
	if joypads == null:
		joypads = get_node_or_null(^"/root/Joypads") as JoypadsScript
	if joypads == null:
		return
	_joypad_notice = Label.new()
	_joypad_notice.name = "JoypadNotice"
	_joypad_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_joypad_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notice_strip = VBoxContainer.new()  # it gives the line its width before its height, whatever the window did before
	_notice_strip.alignment = BoxContainer.ALIGNMENT_END
	_notice_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notice_strip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_notice_strip.offset_left = NOTICE_SIDE
	_notice_strip.offset_right = -NOTICE_SIDE
	_notice_strip.offset_bottom = -NOTICE_BOTTOM
	var plate := PanelContainer.new()  # whatever is behind it, the line can be read
	plate.theme = _frame.theme
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(_joypad_notice)
	_notice_strip.add_child(plate)
	add_child(_notice_strip)
	joypads.changed.connect(_refresh_joypad_notice)
	_refresh_joypad_notice()


func _refresh_joypad_notice() -> void:
	_joypad_notice.text = joypads.none_notice()
	(_joypad_notice.get_parent() as Control).visible = not _joypad_notice.text.is_empty()


## A fresh seed for each free flight or mission the menu starts, so its encounters (M5-T17) or its civilian (T30) differ;
## a restart keeps the run's request, and with it the seed.
static func session_seed() -> int:
	return randi_range(1, 2147483647)  # the console's `play` seed range


func _main_menu() -> MenuScreen:
	var page := ChoiceListScreen.new()
	page.setup(AppIdentity.DISPLAY_NAME, MAIN_ENTRIES)
	page.button_of(&"load_game").tooltip_text = "No saved games yet."
	page.show_pad = false  # only the options on the start screen
	page.show_right = false
	page.compact = true
	page.chosen.connect(_on_main_chosen)
	return page


func _on_main_chosen(id: StringName) -> void:
	match id:
		&"new_game":
			var entries: Array[Dictionary] = []
			entries.assign(mission_entries.call() if mission_entries.is_valid() else MissionCatalog.entries())
			var page := NewGameSelect.new()
			page.setup_new_game(entries, game.career.won if game != null else {})
			page.chosen.connect(func(picked: StringName) -> void: _on_mission_chosen(page, picked))
			_frame.push_screen(page)
		&"test_scenarios":
			var scenarios: Array[Dictionary] = []
			scenarios.assign(test_scenario_entries.call() if test_scenario_entries.is_valid() else MissionCatalog.test_scenarios())
			var page := TestScenarioSelect.new()
			page.setup_test_scenarios(scenarios)
			page.chosen.connect(func(picked: StringName) -> void:
				if picked == FleetSandbox.SCENARIO:
					open_fleet_sandbox()
				else:
					_start(GameFlow.make_request(&"sandbox", picked)))
			_frame.push_screen(page)
		&"free_flight":
			open_free_flight()
		&"settings":
			_frame.push_screen(MenuScreens.settings())
		&"quit":
			if quit_game.is_valid():
				quit_game.call()
			else:
				AppQuit.request()


## Pushes the Free flight page; its Start asks for a free flight in the chosen ship.
func open_free_flight() -> FreeFlightSelect:
	var page := FreeFlightSelect.new()
	page.setup_free_flight()
	page.show_pad = false
	page.start_requested.connect(func(encounters: bool) -> void:
		_start(GameFlow.make_request(&"free_flight", &"free_flight", encounters, session_seed(), page.chosen_ship())))
	_frame.push_screen(page)
	return page


func _cmd_free_flight(args: Dictionary) -> ConsoleResult:
	var page := _frame.current_page() as FreeFlightSelect
	var list := _frame.current_page() as ShipListScreen
	if list != null and _frame.depth() >= 2:
		page = _frame.pages()[-2] as FreeFlightSelect  # the page under its ship list
	match StringName(args[&"step"]):
		&"open":
			if page == null:
				page = open_free_flight()
		&"list":
			if page == null:
				return ConsoleResult.failure("the Free flight page is not open (freeflight open)")
			if list == null:
				page.open_ship_list()
			return ConsoleResult.line("ship list open on the %s" % FreeFlightShips.display_name(page.chosen_ship()))
		&"next":
			if page == null:
				return ConsoleResult.failure("the Free flight page is not open (freeflight open)")
			page.choose(FreeFlightShips.next(page.chosen_ship()))
		&"start":
			if page == null:
				return ConsoleResult.failure("the Free flight page is not open (freeflight open)")
			page.start_requested.emit(page.any_on())
			return ConsoleResult.line("starting free flight in the %s" % FreeFlightShips.display_name(page.chosen_ship()))
	return ConsoleResult.line("Free flight page, ship: %s" % FreeFlightShips.display_name(page.chosen_ship()))


## Pushes the Fleet sandbox page; its Start asks for the chosen fight in the chosen ship.
func open_fleet_sandbox() -> FleetSandboxScreen:
	var page := FleetSandboxScreen.new()
	page.setup_fleet_sandbox()
	page.start_requested.connect(func(choice: Dictionary) -> void:
		_start(GameFlow.make_request(&"sandbox", FleetSandbox.SCENARIO, false, session_seed(), page.ship, choice)))
	_frame.push_screen(page)
	return page


func _cmd_fleet_sandbox(args: Dictionary) -> ConsoleResult:
	var page := _frame.current_page() as FleetSandboxScreen
	var value: String = str(args[&"value"])
	var step := StringName(args[&"step"])
	if page == null and step == &"open":
		page = open_fleet_sandbox()
	if page == null:
		return ConsoleResult.failure("the Fleet sandbox page is not open (fleetsandbox open)")
	var why: String = ""
	match step:
		&"own", &"enemy", &"arrive":
			why = page.choose(step, StringName(value))
		&"range":
			why = page.choose(&"range_m", value.to_float() * 1000.0)
		&"mines":
			why = page.choose(step, value == "on") if value in ["on", "off"] else "mines on or off"
		&"ship":
			if FreeFlightShips.has(StringName(value)):
				page.choose_ship(StringName(value))
			else:
				why = "no ship '%s'" % value
		&"start":
			page.start_requested.emit(page.choice.duplicate())
	return ConsoleResult.line(page.describe()) if why.is_empty() else ConsoleResult.failure(why)


# A mission that was won, or has checkpoints reached, opens a page of its own; any other starts at once.
func _on_mission_chosen(page: NewGameSelect, id: StringName) -> void:
	var reached: Array = game.checkpoints.get(String(id), []) if game != null else []
	var won: Dictionary = game.career.won if game != null else {}
	if reached.is_empty() and not won.has(String(id)):
		_start(GameFlow.make_request(&"mission", id, false, session_seed()))
		return
	var where := MissionStartSelect.new()
	where.setup_mission_start(page.mission_of(id), reached, won)
	where.chosen.connect(func(picked: StringName) -> void:
		if picked == MissionStartSelect.START_OVER:
			_start(GameFlow.make_request(&"mission", id, false, session_seed()))
		else:
			_say_refusal(game.continue_mission(id, where.step_of(picked))))
	_frame.push_screen(where)


func _start(request: Dictionary) -> void:
	if game != null:
		_say_refusal(game.play(request))


func _say_refusal(problem: String) -> void:
	if not problem.is_empty():
		_frame.show_message(problem)
