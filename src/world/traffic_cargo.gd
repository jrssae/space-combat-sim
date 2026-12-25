class_name TrafficCargo
extends RefCounted
## The freighters at the station's cargo bay (`StationTraffic`): any of the five Saturns flies to the cargo bay's lane, turns
## short of the hold point, backs in (stern and pods to the bay), waits while the station's cargo pods carry its cargo blocks
## or tanks into the bay one by one (or, loading, out of the bay onto it; `FreighterCargo`), and leaves nose first when they
## are done. The player's cargo visit goes first: a freighter still positioning gives way to it.

## A freighter at its hold point is at rest below this speed, m/s, or this long after it got there, s.
const REST_MPS: float = 0.03
const REST_LIMIT_S: float = 25.0

## Freighters' cargo blocks the cargo pods carried into the cargo bay, and onto freighters.
var pods_in: int = 0
var pods_out: int = 0
## Times a freighter still positioning at the cargo bay gave way to the player's cargo visit.
var gave_way_count: int = 0

var _services: GameServices = null
var _ships: TrafficShips = null
var _loading: Signal
var _unloading: Signal


func _init(services: GameServices, ships: TrafficShips, loading: Signal, unloading: Signal) -> void:
	_services = services
	_ships = ships
	_loading = loading
	_unloading = unloading


## The player's cargo visit goes first (`CargoTraffic`): every freighter still positioning on the cargo lane gives way, flies
## to the waiting spot beside it and comes in after the player. Returns how many gave way.
func give_way_at_cargo_bay() -> int:
	var n: int = 0
	for entry: Dictionary in _ships.own:
		if entry["kind"] == &"freighter" and entry["state"] == &"lane" and entry["cargo_state"] == &"" \
				and TrafficShips.still_ours(entry):
			_give_way(entry)
			n += 1
	return n


## Each freighter at the cargo bay or on its way there: its hull, unloading or loading, and what it does.
func cargo_text() -> String:
	var parts := PackedStringArray()
	for entry: Dictionary in _ships.own:
		if entry["kind"] != &"freighter":
			continue
		var c: Combatant = entry["combatant"]
		var cargo: Variant = entry.get("cargo")
		var carried: String = ""
		if cargo is FreighterCargo and is_instance_valid(cargo):
			carried = ", %d of %d pods" % [(cargo as FreighterCargo).pods_done(), (cargo as FreighterCargo).pod_count()]
		var doing: String = "giving way" if entry["state"] == &"give_way" \
				else String(entry["cargo_state"]) if entry["cargo_state"] != &"" else "on its way"
		parts.append("%s %s %s (%s%s)" % [c.display_name, _services.ships.type_of(c), "loading" if bool(entry["loading"]) else "unloading",
				doing, carried])
	return "; ".join(parts) if not parts.is_empty() else "none"


## The cargo bay's waiting spot in the station's frame (`CargoTraffic.spot`): off the cargo lane, away from the docking lane.
func cargo_wait_spot() -> Vector3:
	var s: Station = _ships.station()
	if s == null or s.hardpoints.cargo_bay.is_empty() or not _ships.ready_plan().is_empty():
		return Vector3.ZERO
	var hold: Vector3 = s.hardpoints.cargo_bay["cargo_bay_hold"]
	var toward: Vector3 = (s.hardpoints.cargo_bay["cargo_bay_hold_forward"] as Vector3).normalized()
	return CargoTraffic.spot(hold, toward, CargoTraffic.to_dock_lane(_ships.plan, hold - toward * CargoTraffic.SPOT_OUT_M))


## A freighter on its lane this tick: its cargo is carried once it holds at the bay, and it leaves when the pods are done.
func step(entry: Dictionary, path: BehaviourFollowPath) -> void:
	var holding_at_bay: bool = path != null and path.phase == BehaviourFollowPath.Phase.HOLD \
			and path.index == int(entry["hold_index"])
	if not holding_at_bay:
		entry.erase("held_since_s")
	if entry["cargo_state"] == &"" and holding_at_bay:
		start(entry, not _at_rest(entry))
	elif entry["cargo_state"] == &"working" and holding_at_bay and not bool(entry.get("berthed", true)) and _at_rest(entry):
		entry["berthed"] = true
		(entry["cargo"] as FreighterCargo).berth(_ships.station())
	if entry["cargo_state"] == &"done":
		_depart(entry)


# Whether a freighter at its hold point lies still: it glides on some meters after it gets there, and the pods take its blocks from
# where it lies. One that never comes to rest is taken as it is after `REST_LIMIT_S`.
func _at_rest(entry: Dictionary) -> bool:
	var since: float = entry.get_or_add("held_since_s", SimClock.now())
	var speed: Vector3 = (entry["combatant"] as Combatant).ship.linear_velocity - _services.world.rest_velocity()
	return speed.length() < REST_MPS or SimClock.now() - since > REST_LIMIT_S


## The cargo pods come for a freighter's cargo now it holds at the bay (or, `early`, while it backs in: they wait for it to stop); with
## no cargo pods (or no plan) it just goes on.
func start(entry: Dictionary, early: bool = false) -> void:
	var c: Combatant = entry["combatant"]
	var loading: bool = entry["loading"]
	entry["cargo_state"] = &"working"
	var cargo := entry["cargo"] as FreighterCargo
	if cargo == null:
		cargo = FreighterCargo.attach(c.ship, true)
		entry["cargo"] = cargo
	var why: String = "no cargo chunks" if cargo == null else cargo.start(_ships.station(), early)
	entry["berthed"] = not early
	if not why.is_empty():
		push_warning("StationTraffic: %s's cargo stays put: %s" % [c.display_name, why])
		entry["cargo_state"] = &"done"
		return
	cargo.pod_done.connect(func(_pod: String) -> void:
		if loading:
			pods_out += 1
		else:
			pods_in += 1)
	cargo.finished.connect(func() -> void:
		entry["cargo_state"] = &"done"
		StationCall.record_loaded(c.ship, loading))
	if loading:
		_loading.emit(c.display_name)
	else:
		_unloading.emit(c.display_name)


## A freighter that stands off for the shelter ends its visit as an aborted cargo visit: the blocks already moved stay, one in
## a grip goes back where it came from.
static func abort(entry: Dictionary) -> void:
	var cargo: Variant = entry.get("cargo")
	if entry["cargo_state"] == &"working" and cargo is FreighterCargo and is_instance_valid(cargo) \
			and not (cargo as FreighterCargo).restored:
		StationCall.record_blocks((entry["combatant"] as Combatant).ship, (cargo as FreighterCargo).abort())
	entry["cargo_state"] = &"gone"


## The station went dark: a freighter on its lane is not worked any more and goes out along it, once.
func break_off(entry: Dictionary) -> void:
	if entry["cargo_state"] != &"gone":
		abort(entry)
		_depart(entry)


## The player's visit is over and its ship off the lane: the freighter that gave way comes in from the turning point, as at first.
func resume_lane(entry: Dictionary) -> void:
	var plan: DockingPlan = _ships.plan
	var lane: Array[Dictionary] = plan.freighter.slice(1)
	entry["hold_index"] = plan.freighter_hold_index - 1
	BehaviourFollowPath.attach(entry["brain"] as AiPilot, TrafficPlaces.lane_route(_ships.station(), _services.world, &"freighter", lane))
	entry["state"] = &"lane"
	_ships.last_event = "%s back on the cargo lane" % (entry["combatant"] as Combatant).display_name


# A freighter not yet worked leaves the cargo lane for the waiting spot beside it, and holds there.
func _give_way(entry: Dictionary) -> void:
	var s: Station = _ships.station()
	var c: Combatant = entry["combatant"]
	BehaviourFollowPath.attach(entry["brain"] as AiPilot, TrafficPlaces.leg_route(_services.world, "GIVING WAY",
			c.ship.global_position, s.global_transform * cargo_wait_spot(), 1.0e9, DockingPlan.FREIGHTER_CRUISE_MPS))
	entry["state"] = &"give_way"
	gave_way_count += 1
	_ships.last_event = "%s gives the cargo bay to the player" % c.display_name


# The cargo pods are done: the freighter leaves its hold point now, out along its lane.
func _depart(entry: Dictionary) -> void:
	entry["cargo_state"] = &"gone"
	var plan: DockingPlan = _ships.plan
	var lane: Array[Dictionary] = [plan.freighter[plan.freighter.size() - 1]]
	BehaviourFollowPath.attach(entry["brain"] as AiPilot, TrafficPlaces.lane_route(_ships.station(), _services.world, &"freighter", lane))
