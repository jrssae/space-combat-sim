class_name JumpLaunchStop
extends Node
## A jump of the player's stops the launches of the player's wings, from the order to jump until the ship is through or the jump is called
## off. `is_jumping` is the one place that says so, for the gate, the ship's own point and its fade. The ship flown, and Babylon 5 for the
## wing the player leads and those launched on the player's word, keep aboard whoever has not left a bay yet, and take no new launch order.
## The station's own defense goes on launching, and so does an allied carrier: that one stops for a jump of its own (`LaunchStop`).
## The wing's HUD row says so for a moment, and the side that was launching says it on the radio, once a jump. Child of `OwnShipOrders`.

## A wing's launch was stopped: the HUD's rows are to be read again.
signal told

const SHOWN_S: float = 6.0
## What a wing's state gets for the HUD (`CapitalStatus`).
const KEY: String = "canceled"

var services: GameServices = null

var _was_jumping: bool = false
var _said: bool = false  # on the radio, for this jump
var _shown: Dictionary[int, Dictionary] = {}  # a ship's instance id, 0 the station -> {until_s, wings}
var _allies: Dictionary[int, CapitalShip] = {}  # allied carriers that launch on the player's word


func _ready() -> void:
	name = "JumpLaunchStop"


func _physics_process(_delta: float) -> void:
	var now: bool = is_jumping()
	if not now:
		_said = false
	elif not _was_jumping:
		_stop_station()
	_was_jumping = now
	_step_own(now)
	_watch_allies()


## Whether a jump of the player's is on: through the gate, by the ship's own point from the call on, or its fade. Not while a point stands
## open that the pilot turned back from.
func is_jumping() -> bool:
	var own: OwnShipOrders = services.own_ship if services != null else null
	if own == null:
		return false
	return (services.gates != null and services.gates.jump.is_active()) or own.fade.stage != OwnFade.Stage.HERE \
			or (own.jump.stage != OwnJumpPoint.Stage.SHUT and own.jump.stage != OwnJumpPoint.Stage.OPEN)


## Whether an order to launch `ship`'s wing `index` is refused now.
func refuses(ship: CapitalShip, index: int) -> bool:
	if not is_jumping():
		return false
	LaunchStop.of(ship).note(index)
	return true


## Whether Babylon 5 refuses to launch `wing` (or "all"), which has some ready, for the player now.
func refuses_station(wing: String) -> bool:
	if not is_jumping():
		return false
	var ready: Array = Array(LaunchDirector.WINGS).filter(func(w: String) -> bool:
		return wing in [w, StationCommands.LAUNCH_ALL] and services.launches != null and services.launches.wings.left(w) > 0)
	_tell_station(ready)
	return not ready.is_empty()


## Whether fighter `c`, repaired aboard the station, stays there: the player who leads it is jumping.
func keeps_aboard(c: Combatant) -> bool:
	var wing: Wing = services.docking.passage.wing_of(c)
	return wing != null and wing.leader != null and wing.leader.is_player and is_jumping()


## `states` (`WingPage.states`) of the side `id` (0: the station), those marked whose launch was just stopped.
func marked(id: int, states: Array[Dictionary]) -> Array[Dictionary]:
	var wings: Array = _wings_shown(id)
	for state: Dictionary in states if not wings.is_empty() else ([] as Array[Dictionary]):
		if wings.has(state.get("index", state["callsign"])) or wings.has(WingPage.ALL):
			state[KEY] = true
	return states


## Adds the wings just stopped to `called`, the station's and allied ships' wings with a row of their own.
func add_rows(called: Dictionary[String, Array]) -> void:
	for id: int in _shown:
		var ally: CapitalShip = _allies[id] if is_instance_valid(_allies.get(id)) else null
		if id == 0 and services.station_commands != null:
			_add(called, Station.DISPLAY_NAME, marked(0, services.station_commands.wing_states()))
		elif ally != null and ally.targetable != null:
			_add(called, ally.targetable.display_name, marked(id, WingPage.states(ally)))


static func _add(called: Dictionary[String, Array], side: String, states: Array[Dictionary]) -> void:
	var stopped: Array = states.filter(func(w: Dictionary) -> bool: return w.has(KEY))
	if stopped.is_empty():
		return
	var names: Array = stopped.map(func(w: Dictionary) -> String: return w["callsign"])
	called[side] = (called.get(side, []) as Array).filter(func(w: Dictionary) -> bool: return not names.has(w["callsign"])) + stopped


func _wings_shown(id: int) -> Array:
	return _shown[id]["wings"] if _shown.has(id) and SimClock.now() < float(_shown[id]["until_s"]) else []


func _show(id: int, wings: Array) -> void:
	_shown[id] = {"until_s": SimClock.now() + SHOWN_S, "wings": wings}
	told.emit()


# The ship flown, whatever jump it is, with fighters out or none.
func _step_own(now: bool) -> void:
	var ship: CapitalShip = services.own_ship.flown() if services != null and services.own_ship != null else null
	var stop: LaunchStop = LaunchStop.of(ship)
	if stop == null:
		return
	if now and not stop.held:
		LaunchStop.clear(ship)
	stop.held = now
	var wings: Array[int] = stop.take()
	if wings.is_empty() or _said:
		return
	_said = now
	_show(ship.get_instance_id(), wings)
	if services.capital_orders != null:
		services.capital_orders.cancel_launch(ship)


# An allied carrier that leaves while it launches on the player's word.
func _watch_allies() -> void:
	var carriers: Array[CapitalShip] = services.capital_orders.carriers() if services != null and services.capital_orders != null else ([] as Array[CapitalShip])
	for ship: CapitalShip in carriers:
		if not _allies.has(ship.get_instance_id()):
			_allies[ship.get_instance_id()] = ship
			LaunchStop.of(ship).take()
	for id: int in _allies.keys():
		var ship: CapitalShip = _allies[id] if is_instance_valid(_allies[id]) else null
		var wings: Array[int] = LaunchStop.of(ship).take() if ship != null else ([] as Array[int])
		if not wings.is_empty():
			_show(id, wings)
			services.capital_orders.cancel_launch(ship)
		elif ship == null or (not carriers.has(ship) and _wings_shown(id).is_empty()):
			_allies.erase(id)
			_shown.erase(id)


# Babylon 5's launches for the player: whoever is not on the rail yet stays.
func _stop_station() -> void:
	var launches: LaunchDirector = services.launches
	var wings: Array = []
	for launch: Dictionary in launches.launches if launches != null else ([] as Array[Dictionary]):
		var his: bool = bool(launch.get("ordered", false)) or launches.wings.led_by_player(String(launch["wing"]).to_upper()) != null
		if his and launches.wings.call_off(launch) > 0:
			wings.append(launch["wing"])
	_tell_station(wings)


func _tell_station(wings: Array) -> void:
	if wings.is_empty() or _said:
		return
	_said = true
	_show(0, wings)
	services.station_commands.cancel_launch(wings)
