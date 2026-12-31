class_name OwnFade
extends Node
## The capital the player flies fades out and comes back (`PhaseTransit`), where another hull has its own jump point (`OwnJumpPoint`).
## `OwnShipOrders`' child, on any hull that fades; the rules are the computer's ships'.
##
## - **Called** (`out`): a ship that waits for its fighters calls them first, and goes on once `CarrierLeave.verdict` says so or when asked
##   again. A battlecrab waits for none (`LeaveAtOnce`) and goes on at once.
## - **Getting away**: it fades once it moves away from the nearest enemy warship fast enough, or after a while in any case. The pilot
##   flies all that time, and may still `stay`.
## - **Fading**: nothing stops it, and nobody flies it. The fighters near it go along, aboard once it is gone; the others fly on.
## - **Back**, as by the own jump point: a moment of black, then it fades in where it went, facing the other way.

## What the pilot is told.
signal said(line: String)
## The ship is gone, and here again.
signal went_through(ship: CapitalShip)
signal came_back(ship: CapitalShip)

enum Stage { HERE, CALLED, LEAVING, FADING, AWAY, ARRIVING }
const STAGE_NAMES: Array[String] = ["here", "called", "getting away", "fading to hyperspace", "away", "fading in"]
const CALL_EVERY_S: float = 0.5
## Something stands where it went: it comes back this many of its own heights further up, at most `STEPS_UP` times.
const STEP_UP_HEIGHTS: float = 2.5
const STEPS_UP: int = 8

var services: GameServices = null
var stage: Stage = Stage.HERE
## Seconds in the stage.
var stage_s: float = 0.0
## The ship that leaves, null with none.
var ship: CapitalShip = null
## Times it went and came back, and the fighters that came along the last time.
var fades: int = 0
var came_along: int = 0

var _leave: CarrierLeave = null
var _call_s: float = 0.0


func _ready() -> void:
	name = "OwnFade"


## How it stands for the ship flown, {} for a hull that does not fade: `stage`, `going` (the pilot does not fly it), `phase` (1 here, 0
## gone), `crew` (fighters close enough, fighters out) and `docking`.
func state() -> Dictionary:
	var own: CapitalShip = _flown()
	if own == null or not CapitalData.fades(own.type_id):
		return {}
	var transit: PhaseTransit = PhaseTransit.of(services.world)
	var phase: float = 0.0 if stage == Stage.AWAY else transit.phase_of(own) if transit != null else 1.0
	return {"stage": stage, "going": locks_controls(), "phase": phase,
			"crew": _leave.count() if _leave != null and stage <= Stage.LEAVING else Vector2i.ZERO, "docking": false}


## Whether the fade has the ship's controls.
func locks_controls() -> bool:
	return stage >= Stage.FADING


## Leaves: calls the fighters first; called already, goes now. "" or why not.
func out() -> String:
	var own: CapitalShip = _flown()
	if own == null or not CapitalData.fades(own.type_id):
		return "this ship does not fade"
	if stage > Stage.CALLED:
		return "it is under way"
	if stage == Stage.CALLED:
		_get_away()
		return ""
	if not services.player_alive or services.controls_locked() or own.is_hulk():
		return "not now"
	ship = own
	_call_crew()
	_enter(Stage.CALLED)
	if _is_ready():
		_get_away()
	return ""


## Stays after all; the wings have their earlier orders back. "" or why not.
func stay() -> String:
	if stage == Stage.HERE:
		return "it is not leaving"
	if stage >= Stage.FADING or not PhaseTransit.attach(services.world).call_off(ship):
		return "nothing stops it now"
	_end()
	return ""


## The pilot gave wing `index` (-1: all) an order meanwhile: it comes back to that one.
func wings_ordered(index: int) -> void:
	if _leave != null and stage <= Stage.LEAVING:
		_leave.reordered(index)


## Over at once, whatever it was at (a respawn, another ship): the ship is whole and in sight.
func cancel() -> void:
	if stage == Stage.HERE:
		return
	if is_instance_valid(ship):
		PhaseTransit.attach(services.world).put_back(ship)
		if stage == Stage.AWAY and ship.is_tier_parked() and _flown() == ship:
			services.ship.set_away(false)
	_end()


## One tick of it (`PlayerControls` calls it): what the ship flies while nobody does, or null.
func step_player(delta: float) -> FlightCommand:
	if stage == Stage.HERE:
		return null
	if _flown() != ship or not services.player_alive:
		cancel()
		return null
	stage_s += delta
	match stage:
		Stage.CALLED:
			_step_call(delta)
		Stage.LEAVING:
			_step_leaving()
		Stage.AWAY:
			if stage_s >= GateJump.AWAY_S:
				_come_back()
		Stage.ARRIVING:
			if PhaseTransit.attach(services.world).stage_of(ship) < 0:
				_arrived()
	return FlightCommand.new() if locks_controls() else null


## Where the camera looks while nobody flies the ship, null while the pilot does.
func autopilot_look_point() -> Variant:
	return AutopilotLook.ahead_of(services.ship) if locks_controls() else null


func _step_call(delta: float) -> void:
	_call_s += delta
	if services.controls_locked():
		_end()  # a gate, a dock or a mission has the ship
	elif _call_s >= CALL_EVERY_S:
		_call_s = 0.0
		if _is_ready():
			_get_away()
			said.emit("fade to hyperspace: getting away first")


func _step_leaving() -> void:
	if services.controls_locked():
		stay()
	elif PhaseTransit.attach(services.world).stage_of(ship) == PhaseTransit.Stage.OUT:
		_enter(Stage.FADING)
		said.emit("fading to hyperspace")


func _is_ready() -> bool:
	return _leave == null or _leave.verdict(PhaseTransit.exit_s(), false) != CarrierLeave.WAITS


func _get_away() -> void:
	if _leave != null:
		_leave.go()
	_enter(Stage.LEAVING)
	PhaseTransit.attach(services.world).leave(ship, _on_gone)


# The fighters out form up beside the ship, whatever their orders; they stay its own all the way.
func _call_crew() -> void:
	_leave = null
	if ship.hangar == null or CapitalBrains.of(services.world) == null:
		return
	var hangar: CapitalHangar = ship.hangar
	_leave = CapitalBrains.of(services.world).call_up(ship)
	_leave.comes_back = true
	_leave.on_followed = func(craft: Ship) -> void: hangar.take_aboard(craft)
	_leave.on_stayed = func(_craft: Ship) -> void: pass
	_leave.form_up()


func _on_gone(gone: CapitalShip) -> void:
	came_along = _leave.followed if _leave != null else 0
	services.ship.set_away(true)
	services.gates.cover = 1.0
	_enter(Stage.AWAY)
	went_through.emit(gone)


# Here again where it went, the other way round.
func _come_back() -> void:
	var seat := services.ship as FlownCapital
	var at := Transform3D(seat.global_basis.rotated(seat.global_basis.y.normalized(), PI), seat.global_position)
	services.gates.cover = 0.0
	seat.set_away(false)
	for k: int in STEPS_UP:
		seat.reset_to(at.translated(at.basis.y * float(k) * STEP_UP_HEIGHTS * 2.0 * ship.half_extents().y))
		if seat.has_room():
			break
	ship.linear_velocity = services.world.rest_velocity() - at.basis.z.normalized() * JumpPassageRules.SETTLE_MPS
	PhaseTransit.attach(services.world).arrive(ship)
	_enter(Stage.ARRIVING)
	services.camera_rig.snap_chase()


func _arrived() -> void:
	var here: CapitalShip = ship
	fades += 1
	_end()
	came_back.emit(here)


func _end() -> void:
	var brains: CapitalBrains = CapitalBrains.of(services.world)
	if brains != null and _leave != null and is_instance_valid(ship):
		brains.call_off(ship)
	if locks_controls() and is_instance_valid(services.ship):
		services.gates.cover = 0.0
		services.adapter.resync_edges(services.input_source)
	_leave = null
	ship = null
	_enter(Stage.HERE)


func _enter(next: Stage) -> void:
	stage = next
	stage_s = 0.0


func _flown() -> CapitalShip:
	return services.own_ship.flown() if services != null and services.own_ship != null else null
