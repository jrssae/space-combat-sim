class_name DebriefScreen
extends Control
## The debrief (architecture §18.7): the sky behind a `MenuFrame` with one page (`DebriefPage`) that says how the mission went and
## offers what comes next (`DebriefModel.options`): the mission list, the same scenario and seed again, the main menu, or a lost
## mission's checkpoint. `Game.show_debrief` puts it up after a mission; it is pad-first like every menu.
##
## When Babylon 5 was destroyed, in a mission or in free flight, the sky stays black and the page tells of that alone.
##
## B does nothing here: the debrief is not something to skip by accident.

const GameScript := preload("res://src/autoload/game.gd")

## A is fire in flight, so a tap as the screen opens (the fight that just ended may still be under the thumb) must not pick
## a choice; presses this soon after the screen appears are ignored.
const INPUT_GUARD_S: float = 0.7

var game: GameScript = null  ## null: /root/Game
## The mission's result. Empty: the flow's `last_result`.
var result: Dictionary = {}
var input_guard_s: float = INPUT_GUARD_S
var model: DebriefModel = null

var _age_s: float = 0.0

@onready var _frame: MenuFrame = %Frame
@onready var _camera: Camera3D = %Camera
@onready var _sky: Node3D = $Sky
@onready var _dark: ColorRect = %Dark
@onready var _audio: AudioDirector = %Audio


func _ready() -> void:
	if game == null:
		game = get_node_or_null(^"/root/Game") as GameScript
	if result.is_empty() and game != null:
		result = game.flow.last_result
	model = DebriefModel.from_result(result)
	_frame.audio = _audio
	_camera.basis = FrontEnd.drift_basis(0.0)
	if model == null:
		# A debrief with no mission must not happen: say so and go back.
		push_error("DebriefScreen: no mission result to show; back to the front end")
		if game != null:
			game.show_front_end()
		return
	if model.station_lost:
		_sky.visible = false
		_dark.visible = true
	_frame.set_root(_page())


func _process(delta: float) -> void:
	_age_s += delta
	_camera.basis = FrontEnd.drift_basis(_age_s)


func frame() -> MenuFrame:
	return _frame


func _page() -> MenuScreen:
	var page := DebriefPage.new()
	page.setup_debrief(model)
	page.chosen.connect(_on_chosen)
	return page


func _on_chosen(id: StringName) -> void:
	if _age_s < input_guard_s or game == null:
		return
	match id:
		&"retry", &"checkpoint":
			var problem: String = game.retry(id == &"checkpoint")
			if not problem.is_empty():
				_frame.show_message(problem)
		&"mission_list":
			game.show_front_end(&"new_game", model.scenario_id)
		&"front_end":
			game.show_front_end()
