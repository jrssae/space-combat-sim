class_name RepairAutopilot
extends RefCounted
## Brings the capital ship the player flies to her repair berth and holds her still there (`StationRepairs`), flown by the `RepairHelm` that
## brings the allied ones in. Offered near the berth on the hold that stops the other autopilots (`AutopilotAbort`); the same hold gives the
## helm back, and then it is offered again. It ends with the repairs, with her last engine, and when anything else moves her.

const NOTICE_S: float = 4.0

var services: GameServices = null
var repairs: StationRepairs = null
## Why it let go by itself, for a few seconds.
var notice: String = ""

var _helm: RepairHelm = null
var _seat: FlownCapital = null
var _assist: bool = true
var _notice_s: float = 0.0


func _init(p_services: GameServices, p_repairs: StationRepairs) -> void:
	services = p_services
	repairs = p_repairs


func flies() -> bool:
	return _helm != null


## What a hold of X does with it now, an `AutopilotAbort` kind; &"" for nothing.
func offered() -> StringName:
	if flies():
		return AutopilotAbort.BERTH_HOLD if repairs.state == StationRepairs.State.WORKING else AutopilotAbort.BERTH_WAY
	return AutopilotAbort.BERTH if _may_start() else &""


## The hold of X. "" or why it did nothing.
func take_hold() -> String:
	if flies():
		end()
		return ""
	if not _may_start():
		return "no repair berth near enough"
	_seat = repairs.ship.pilot
	_assist = _seat.assist_on
	_seat.assist_on = true
	_seat.helm_flies = true
	_helm = RepairHelm.take_flown(repairs.ship, services.world, float(repairs.rule["cruise_mps"]), services.station_commands.station())
	notice = ""
	return ""


func _may_start() -> bool:
	var ship: CapitalShip = repairs.ship
	return repairs.is_on() and repairs.helm == null and is_instance_valid(ship) and is_instance_valid(ship.pilot) and ship.pilot == services.ship \
			and repairs.distance_m() <= float(repairs.rule["autopilot_m"]) and not StationRepairs.is_adrift(ship) and not ship.in_shock \
			and not services.controls_locked() and services.interactions.offer() == null  # a selected gate or jump point goes first


## Gives the helm back, the ship as fast as she is. `why` when the pilot did not ask for it.
func end(why: String = "") -> void:
	if not flies():
		return
	if is_instance_valid(_seat):
		_seat.helm_flies = false
		_seat.assist_on = _assist
	_helm.let_go()
	_helm = null
	_seat = null
	if not why.is_empty():
		notice = "AUTOPILOT OFF: %s" % why
		_notice_s = NOTICE_S


## One tick, after the repairs' own.
func step(delta: float) -> void:
	_notice_s -= delta
	if _notice_s <= 0.0:
		notice = ""
	if not flies():
		return
	var ship: CapitalShip = repairs.ship
	if not is_instance_valid(ship) or ship.pilot != services.ship or services.station_commands.station() == null:
		end()
	elif StationRepairs.is_adrift(ship):
		end("NO ENGINE LEFT")
	elif services.controls_locked():
		end()  # another autopilot or a mission has her
	elif not _helm.steer_flown(services.station_commands.station().global_transform, repairs.berth, repairs.state == StationRepairs.State.WORKING, delta):
		end("SHE HAS ANOTHER COURSE")


## The pilot's command while it flies: none, for the helm's own stands in the flight step. Null while it does not.
func step_player() -> FlightCommand:
	return FlightCommand.new() if flies() else null


## Where the camera looks meanwhile: ahead, until the pilot looks round.
func look_point() -> Variant:
	return AutopilotLook.ahead_of(services.ship) if flies() else null
