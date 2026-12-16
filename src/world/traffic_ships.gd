class_name TrafficShips
extends RefCounted
## The station traffic's own ships (`StationTraffic`): one entry each, taken from the pools and given back, the station and
## its docking plan they fly by, and what the rest of the traffic asks about them.

## One entry a ship: {combatant, brain, kind, state, cargo, loading, cargo_state} (the last three for freighters). Never
## reassigned: every part of the traffic holds this one.
var own: Array[Dictionary] = []
var plan: DockingPlan = null
var last_event: String = "none"
var spawned: int = 0
var undocked_count: int = 0
var freighters_done: int = 0

var _services: GameServices = null
var _undocked: Signal
var _freighter_left: Signal


func _init(services: GameServices, undocked: Signal, freighter_left: Signal) -> void:
	_services = services
	_undocked = undocked
	_freighter_left = freighter_left


func station() -> Station:
	if _services == null or _services.far_props == null:
		return null
	var s: Station = _services.far_props.station
	return s if s != null and is_instance_valid(s) and s.hardpoints != null else null


## The station's docking plan, made on first use; "" or why there is none.
func ready_plan() -> String:
	var s: Station = station()
	if s == null:
		return "no station in this scenario"
	if not s.has_power():
		return "%s has no power" % Station.DISPLAY_NAME  # no civilian docks at a hulk or a wreck
	if plan == null or not plan.valid:
		plan = DockingPlan.build(s.hardpoints, s.drum_origin)
	return "" if plan.valid else plan.error


func gate() -> Jumpgate:
	return _services.gates.gate() if _services.gates != null else null


func airlock() -> StationAirlock:
	var s: Station = station()
	return s.airlock if s != null else null


## Whether the docking bay's inner doors stand shut, or it has none: a ship is loaded behind them only then.
func doors_shut() -> bool:
	var lock: StationAirlock = airlock()
	return lock == null or lock.doors.is_shut()


## The traffic's ships in play, and those of one kind.
func alive_count() -> int:
	return own.size()


func alive_of(kind: StringName) -> int:
	var n: int = 0
	for entry: Dictionary in own:
		n += 1 if entry["kind"] == kind else 0
	return n


## Of them, ships inside the station now (in the docking bay's black void, unavailable to everyone outside).
func inside_count() -> int:
	var n: int = 0
	for entry: Dictionary in own:
		var c: Combatant = entry["combatant"]
		n += 1 if is_instance_valid(c.ship) and c.ship.inside_station else 0
	return n


## Of them, ships an encounter's traffic event sent onto the run: they count against the encounters' cap.
func encounter_count() -> int:
	var n: int = 0
	for entry: Dictionary in own:
		n += 1 if bool(entry.get("encounter", false)) else 0
	return n


## The last ship started, or null.
func last_ship() -> Combatant:
	return own[own.size() - 1]["combatant"] if not own.is_empty() else null


## The traffic's ships in play, in the order they started; with `flow_only`, the run's own (those still to come out of the
## gate are not in play yet).
func ships(flow_only: bool = false) -> Array[Combatant]:
	var out: Array[Combatant] = []
	for entry: Dictionary in own:
		if not flow_only or bool(entry.get("flow", false)):
			out.append(entry["combatant"])
	return out


## The traffic state of `c` (`transit`, `lane`, `airlock`, `leave`; &"" for a ship that is not traffic's).
func state_of(c: Combatant) -> StringName:
	for entry: Dictionary in own:
		if entry["combatant"] == c:
			return entry["state"]
	return &""


## What `c` is here for (`dock`, `undock`, `freighter`, `raid`), or &"" when it is not the traffic's.
func kind_of(c: Combatant) -> StringName:
	for entry: Dictionary in own:
		if entry["combatant"] == c:
			return entry["kind"]
	return &""


## The next free waiting place for an arrival bound for the docking bay: one past every docking ship still on its way in.
func queue_slot() -> int:
	var n: int = 0
	for entry: Dictionary in own:
		n += 1 if entry["kind"] == &"dock" and entry["state"] == &"transit" else 0
	return n


## Whether a civilian may not take the lane now: a ship is on it, in the tunnel or the void (docking or undocking), or a fighter
## is cleared to dock. The bay takes one at a time, and fighters first.
func lane_busy() -> bool:
	for entry: Dictionary in own:
		if (entry["kind"] == &"dock" and entry["state"] == &"lane") \
				or (entry["kind"] == &"undock" and (entry["state"] == &"airlock" or entry["state"] == &"lane")):
			return true
	return fighters_claim()


## The player's cargo visit has the cargo bay, or its ship still lies on the cargo lane.
func player_at_cargo_bay() -> bool:
	return _services != null and _services.cargo_bay != null and _services.cargo_bay.holds_bay()


## A fighter is cleared to dock (`DockingDirector.claims_bay`).
func fighters_claim() -> bool:
	return _services != null and _services.docking != null and _services.docking.claims_bay()


## Grows `type`'s pool until `count` of it are free (a hitch when it builds: `reserve_pools` does it at load).
func ensure_free(type: StringName, count: int) -> void:
	_services.ensure_free(type, count)


## Takes a ship of `type` out of the pool at `at` (World) flying `route`; null when the pool has none.
func take(type: StringName, route: Route, at: Vector3, basis: Basis, velocity: Vector3, kind: StringName, state: StringName,
		extra: Dictionary = {}) -> Combatant:
	ensure_free(type, 1)
	var made: Dictionary = BrainFactory.from_behaviour(ShipCatalog.civilian_behaviour(type), _services.world.to_universe(at),
			hash([_services.scenario_seed, "traffic", spawned]))
	if not bool(made["ok"]):
		push_error("StationTraffic: %s" % made["error"])
		return null
	var brain: PilotBrain = made["brain"]
	BehaviourFollowPath.attach(brain as AiPilot, route)
	var callsign: String = _services.ships.name_for(type, hash([_services.scenario_seed, "traffic name", spawned]),
			EncounterDirector.civilian_callsign(type))
	var c: Combatant = _services.ships.acquire(callsign, _services.world.to_universe(at), basis, velocity, brain, type)
	if c == null:
		return null
	spawned += 1
	c.ship.tier_exempt = true  # a lane is flown in full, wherever the player is
	c.targetable.broadcast_range_m = ShipPool.CIVILIAN_BROADCAST_RANGE_M
	var entry: Dictionary = entry_of(c, brain, kind, state, extra)
	# A freighter come to load arrives without its pods.
	if kind == &"freighter" and bool(entry["loading"]):
		entry["cargo"] = FreighterCargo.attach(c.ship, false)
		StationCall.record_loaded(c.ship, false)
	own.append(entry)
	last_event = "%s %s" % [kind, callsign]
	return c


## What the traffic keeps about one of its ships.
func entry_of(c: Combatant, brain: PilotBrain, kind: StringName, state: StringName, extra: Dictionary) -> Dictionary:
	var entry: Dictionary = {"combatant": c, "brain": brain, "kind": kind, "state": state, "cargo": null, "loading": false,
			"cargo_state": &"", "hold_index": plan.freighter_hold_index if plan != null else -1}
	entry.merge(extra, true)
	return entry


## The entry's ship asks the gate's traffic control to leave, a group of one; it is let go once through the departure vortex.
func watch_departure(entry: Dictionary, through: Jumpgate) -> void:
	var c: Combatant = entry["combatant"]
	var brain: PilotBrain = entry["brain"]
	through.traffic.ask_departure([c.ship] as Array[Node3D], func(_ship: Node3D) -> void:
		for k: int in own.size():
			if own[k]["combatant"] == c and own[k]["brain"] == brain:
				finish(k)
				return, {}, c.display_name)


## A ship that left (through the gate or far out) is counted and goes back to its pool.
func finish(i: int) -> void:
	var entry: Dictionary = own[i]
	var c: Combatant = entry["combatant"]
	if entry["kind"] == &"freighter":
		freighters_done += 1
		_freighter_left.emit(c.display_name)
	else:
		undocked_count += 1
		_undocked.emit(c.display_name)
	release(i)


## Gives the entry's ship back to its pool, its pods, doors and wings as they were.
func release(i: int) -> void:
	var entry: Dictionary = own[i]
	var c: Combatant = entry["combatant"]
	own.remove_at(i)
	drop_pods(entry)
	let_doors_go(entry)
	spread(entry)
	var through: Jumpgate = gate()
	if through != null:
		through.cancel_departure(c.ship)
	c.ship.tier_exempt = false
	c.targetable.broadcast_range_m = 0.0
	_services.ships.release(c)
	_services.audio.reallocate_engines()


## Asks the inner doors open for the entry's ship.
func ask_doors(entry: Dictionary) -> void:
	var lock: StationAirlock = airlock()
	if lock == null:
		return
	var c: Combatant = entry["combatant"]
	if not entry.has("reach"):
		entry["reach"] = StationAirlock.hull_reach(c.ship)
	entry["airlock_key"] = c.ship.get_instance_id()
	lock.doors.ask(entry["airlock_key"])


func let_doors_go(entry: Dictionary) -> void:
	var lock: StationAirlock = airlock()
	if lock != null and entry.has("airlock_key"):
		lock.doors.release(entry["airlock_key"])


## A ship that goes back to its pool goes with its wings spread.
static func spread(entry: Dictionary) -> void:
	var fold: Variant = entry.get("fold")
	if fold is WingFoldNode and is_instance_valid(fold):
		(fold as WingFoldNode).snap(false)


static func drop_pods(entry: Dictionary) -> void:
	var cargo: Variant = entry.get("cargo")
	if cargo is FreighterCargo and is_instance_valid(cargo) and not (cargo as FreighterCargo).restored:
		(cargo as FreighterCargo).restore()
	entry["cargo"] = null


## Whether the entry's ship still flies for the traffic (a destroyed one went back to its pool and may fly for someone else).
static func still_ours(entry: Dictionary) -> bool:
	var c: Combatant = entry["combatant"]
	return is_instance_valid(c.ship) and c.driver != null and c.driver.brain == entry["brain"]
