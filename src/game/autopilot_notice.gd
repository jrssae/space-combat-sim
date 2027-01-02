class_name AutopilotNotice
extends CanvasLayer
## Tells the pilot why the controls are dead: `AUTOPILOT ENGAGED` at the top of the screen while an autopilot flies the player's ship
## (a launch from any bay, the engines' burn after it, a gate or jump point, a docking, a cargo visit), with the seconds until the
## controls come back wherever the autopilot's own plan says when, then `YOU HAVE CONTROL` for a moment. The one place that says so:
## the autopilots' own lines only say what they are doing. Its own layer over the HUD, as the skip prompt's.
##
## Only in the pilot's own views, the cockpit and the chase camera: a filmed shot (or the pause menu's moving camera) shows none of it.
## The seconds run on meanwhile, so the view that takes over from a shot has the time that is left, and control that comes back in a shot
## is told once the pilot sees the ship again.
##
## Console: provider `autopilot_notice`.

const NODE_NAME: String = "AutopilotNotice"
const ENGAGED: String = "AUTOPILOT ENGAGED"
const RELEASED: String = "YOU HAVE CONTROL"
## How long `YOU HAVE CONTROL` stays, s.
const RELEASED_S: float = 2.5
## How often the autopilot is asked how long it still needs, s, once it has said (every tick before); the notice counts down in between.
const ASK_EVERY_S: float = 0.25
## A new answer this much later than the count, s, sets it back; a smaller one never makes the seconds run backward.
const LATER_S: float = 0.5

## The scene that knows the player.
var services: GameServices = null
## The notice for the pilot's own view, "" for none and in a filmed shot.
var text: String = ""
## Seconds until the controls come back; INF while that is not known, and while no autopilot flies.
var left_s: float = INF
## The frame drawn last (tests read it).
var frame: HudFrame = HudFrame.new()

var _flown: bool = false  # an autopilot has flown, and the pilot has not been told it is over
var _ask_in_s: float = 0.0
var _released_left_s: float = 0.0
var _canvas: SkipPrompt.PromptCanvas = null


## What the notice says with `seconds` left (INF: not known).
static func engaged_text(seconds: float) -> String:
	return "%s: CONTROL IN %d S" % [ENGAGED, maxi(ceili(seconds), 1)] if is_finite(seconds) else ENGAGED


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # the pause menu's camera takes it off the screen
	layer = SkipPrompt.LAYER
	_canvas = SkipPrompt.PromptCanvas.new()
	_canvas.name = "NoticeCanvas"
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)
	DebugConsole.registry.register_provider(&"autopilot_notice", ConsoleVars.new({
		&"text": {"get": func() -> String: return text, "doc": "The autopilot's notice on screen (\"\" for none)"},
		&"control_in_s": {"get": func() -> Variant: return left_s if is_finite(left_s) else null, "unit": "s",
				"doc": "Seconds until the autopilot gives the controls back; none when no autopilot flies or its plan does not say"},
	}), self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


func _physics_process(delta: float) -> void:
	if get_tree().paused:
		return
	if services == null or not services.player_alive:
		_flown = false
		_released_left_s = 0.0
		_say("", INF)
		return
	var seen: bool = in_pilots_view()
	if flies():
		_flown = true
		_released_left_s = 0.0
		_count(delta)
		_say(engaged_text(left_s) if seen else "", left_s)
		return
	_ask_in_s = 0.0
	if _flown and seen and not services.controls_locked():  # work at the cargo bay or a mission may still hold them
		_flown = false
		_released_left_s = RELEASED_S
	_released_left_s = maxf(_released_left_s - delta, 0.0) if seen else 0.0
	# A pilot who switches the auto-track on has found the controls, and its tag has this row.
	if services.ship.get_flight_output().tracking:
		_released_left_s = 0.0
	_say(RELEASED if _released_left_s > 0.0 else "", INF)


func _process(_delta: float) -> void:
	visible = not text.is_empty() and in_pilots_view() and bool(Settings.get_value(&"show_hud"))
	if not visible:
		return
	frame = HudStatusLayout.notice_frame(get_viewport().get_visible_rect().size, text)
	_canvas.hud_frame = frame
	_canvas.queue_redraw()


## Whether the player looks through the cockpit or the chase camera, not at a filmed shot.
func in_pilots_view() -> bool:
	return services == null or services.camera_rig == null or services.camera_rig.get_mode() != CameraRig.Mode.CINEMATIC


## Whether an autopilot flies the player's ship now. A mission that holds the controls itself is none.
func flies() -> bool:
	return (services.launches != null and services.launches.flies_player()) or (services.gates != null and services.gates.locks_controls()) \
			or (services.docking != null and services.docking.locks_controls()) \
			or (services.ship_docks != null and services.ship_docks.flies_player()) \
			or (services.cargo_bay != null and services.cargo_bay.flies_player()) \
			or (services.own_ship != null and services.own_ship.jump.locks_controls()) \
			or (services.welder != null and services.welder.grapple.state == TenderGrapple.State.APPROACH) \
			or (services.repairs != null and services.repairs.autopilot.flies())


## Seconds until the autopilot flying the ship gives the controls back, by its own plan; INF when that is not known, as on every way
## in, and while a mission holds the controls besides.
func control_in_s() -> float:
	if services.mission != null and services.mission.api != null and services.mission.api.controls_locked:
		return INF
	if services.launches != null and services.launches.flies_player():
		return services.launches.control_in_s()
	if services.docking != null and services.docking.locks_controls():
		return services.docking.control_in_s()
	if services.ship_docks != null and services.ship_docks.flies_player():
		return services.ship_docks.control_in_s()
	return INF


func _count(delta: float) -> void:
	left_s -= delta
	_ask_in_s -= delta
	if _ask_in_s > 0.0:
		return
	var fresh: float = control_in_s()
	_ask_in_s = ASK_EVERY_S if is_finite(fresh) else 0.0
	left_s = minf(left_s, fresh) if is_finite(fresh) and fresh - left_s < LATER_S else fresh


func _say(line: String, seconds: float) -> void:
	text = line
	left_s = seconds
