class_name StationLoss
extends Node
## Babylon 5 is destroyed: every mission is lost at once, whatever its objectives say, and so is a free flight near it. The pilot's view
## gives way to the destruction's camera shot (`StationDeathDirector`), the picture goes black, and `Game` puts up the screen that says so
## (`DebriefPage`); the cockpit never comes back. Farther off than `SCENE_WITHIN_M` a free flight goes on, with the break-up in the distance.
##
## The loss outranks everything else that ends a run: a win or the pilot's own death in the same moment, or while it plays, changes nothing.

## How near a free flight must be for the loss to end it, m. A first value, open to tuning.
const SCENE_WITHIN_M: float = 100000.0
## How long the picture takes to go black, s; the shot runs on under it.
const FADE_S: float = 0.9
## Above every line, prompt and menu in flight, below the console.
const LAYER: int = 60

var services: GameServices = null
## The run is over and its last pictures play.
var on: bool = false

var _fading: bool = false
var _black: float = 0.0
var _shown: bool = false
var _curtain: ColorRect = null
var _prompt: SkipPrompt = null


func _init() -> void:
	name = "StationLoss"
	process_mode = Node.PROCESS_MODE_PAUSABLE
	process_physics_priority = MissionRunner.PRIORITY + 1  # a death in this very tick is known by now


func _ready() -> void:
	services.station_death.lost.connect(_on_lost)
	var layer := CanvasLayer.new()
	layer.layer = LAYER
	add_child(layer)
	_curtain = ColorRect.new()
	_curtain.color = Color(0.0, 0.0, 0.0, 0.0)
	_curtain.visible = false
	_curtain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_curtain.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_curtain)
	_prompt = SkipPrompt.new()
	add_child(_prompt)


## Whether losing the station `away_m` off ends the run: always in a mission.
static func ends_run(in_mission: bool, away_m: float) -> bool:
	return in_mission or away_m <= SCENE_WITHIN_M


## The pilot skips the shot: the picture goes black at once. Whether there was anything to skip.
func skip() -> bool:
	if not on:
		return false
	_fading = true
	return true


## How black the picture is, 0 to 1.
func black() -> float:
	return _black


func _on_lost(station: Station) -> void:
	if on or not is_instance_valid(station):
		return
	var away_m: float = services.ship.global_position.distance_to(station.global_position) if services.ship != null else 0.0
	if not ends_run(services.mission != null, away_m):
		return
	on = true
	if services.comms != null and services.comms.is_open():
		services.comms.close()
	services.director.cancel_respawn()
	services.station_death.film()


func _physics_process(delta: float) -> void:
	if not on or _shown:
		return
	services.director.cancel_respawn()  # the pilot may die while it plays
	var rig: CameraRig = services.camera_rig
	var shot: CinematicShot = rig.playing_shot() if rig.last_shot else null
	if shot == null:
		_fading = true
		_black = 1.0  # nothing to film it with: the cockpit is not seen again
	elif rig.shot_time_s() >= shot.duration_s - FADE_S:
		_fading = true
	if _fading:
		_black = move_toward(_black, 1.0, delta / FADE_S)
	_prompt.text = "" if _fading else "%s: %s" % [services.control_mark(InputAdapter.FIRE), SkipPrompt.LABEL]
	if _black >= 1.0:
		_shown = true
		_end_run()


func _process(_delta: float) -> void:
	_curtain.visible = _black > 0.0
	_curtain.color.a = _black


# The black stands: the screen that tells of the loss takes over.
func _end_run() -> void:
	var game: Node = get_node_or_null(^"/root/Game")
	var problem: String = str(game.call(&"show_station_lost", result())) if game != null and game.has_method(&"show_station_lost") else "no Game"
	if problem.is_empty():
		return
	# A run no menu started (a test's, the console's): nothing to go to, so the flight goes on.
	print("[station] lost; %s" % problem)
	on = false
	_shown = false
	_fading = false
	_black = 0.0
	services.camera_rig.last_shot = false
	services.camera_rig.stop_shot()


## How the run ended: the mission's own result, or free flight's.
func result() -> Dictionary:
	if services.mission != null and services.mission.api != null and services.mission.api.has_ended():
		return services.mission.api.result
	return {"success": false, "reason": GameFlow.STATION_LOST_REASON, GameFlow.STATION_LOST: true}
